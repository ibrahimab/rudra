import 'dart:async';

import 'package:rudra_communication/rudra_communication.dart';
import 'package:rudra_events/rudra_state.dart';
import 'package:rudra_telemetry/rudra_telemetry.dart';
import 'package:uuid/uuid.dart';

import '../../filesystem/application/filesystem_application.dart';
import '../../filesystem/messaging/list/filesystem_list_handlers.dart';
import '../../messaging/application_message_codecs.dart';
import '../../messaging/application_request_context.dart';
import '../../messaging/application_request_handler_module.dart';
import '../../messaging/standard_messaging_modules.dart';
import '../../prune/prune_gatekeeper.dart';
import '../../scan/capture/scan_capture_schema.dart';
import '../../scan/scan_application.dart';
import '../../state/coordination/coordinate_state.dart';
import '../../state/coordination/state_slice_source.dart';
import '../../state/messaging/serialization/rudra_state_codec.dart';
import '../../state/publication/state_publication.dart';
import '../../state/rudra_state.dart';
import '../../workflow/application/workflow_application.dart';
import '../../workflow/messaging/serialization/workflows_state_codec.dart';

/// Creates a substitute communication subsystem using host-owned
/// application messaging configuration.
///
/// [codecs] contains the frozen application message codecs.
/// [handlers] contains the frozen application request handlers.
///
/// Returns an unused communication instance retaining the supplied
/// registries. Its execution lifecycle transfers
/// to the host.
///
/// The factory must not bind endpoints or execute application handlers.
///
/// An isolated host test can substitute communication while using exactly the
/// host-provided codec and request registries.
typedef HostCommunicationFactory = Communication Function({
  required MessageCodecRegistry codecs,
  required RequestHandlerRegistry handlers,
});

/// Coordinates one authoritative Rudra host execution lifecycle.
///
/// Retains one workflow application, composite state coordination,
/// authoritative state publication and a communication subsystem.
///
/// The application supplies authoritative operations, trusted ownership
/// and workflow runtime configuration. Feature-owned messaging modules
/// contribute the codecs and handlers required for remote execution.
///
/// The caller retains ownership of the application's persistence resources.
///
/// Host composition supplies the shared workflow `runtime`, owner-scoped
/// `persistence`, `identity_provider`, and `trusted_os_user_id`. Use
/// `target_id`, `inspector`, and `validate_target_root` from the same target
/// configuration. The process lifecycle supplies `shutdown`.
///
/// Example:
/// ```dart
/// final workflow_application = WorkflowApplication(
///   runtime: runtime,
///   persistence: persistence,
///   identity_provider: identity_provider,
///   os_user_id: trusted_os_user_id,
/// );
/// final filesystem_application = FilesystemApplication(
///   target_id: target_id,
///   inspector: inspector,
/// );
/// final host = RudraHost(
///   application: workflow_application,
///   filesystem_application: filesystem_application,
///   validate_start: validate_target_root,
/// );
/// await host.run(shutdown: shutdown);
/// ```
final class RudraHost {
  /// Creates a host bound to the configured [application].
  ///
  /// [validate_start] supplies trusted target-specific validation
  /// for workflow establishment requests.
  ///
  /// [transport_configuration] selects the host's enabled listeners.
  /// [transport_registry] optionally supplies alternative implementations.
  ///
  /// [communication_factory] optionally substitutes the default
  /// communication implementation using the host-owned registries.
  ///
  /// [additional_messaging] contributes application-owned messages to this
  /// host's existing authenticated sessions.
  ///
  /// [additional_state_sources] explicitly adds required owner-scoped state
  /// sources and their feature-owned codecs alongside workflows. The caller
  /// retains source resources until host execution and disposal complete.
  ///
  /// [filesystem_application] supplies authoritative filesystem
  /// inspection against the configured target environment.
  ///
  /// [scans] optionally supplies the host-owned scan execution slot.
  /// [scan_capture_codecs] extends the standard bounded batch representations.
  /// [pruning] optionally supplies the owner-scoped execution gatekeeper.
  ///
  /// Throws [ArgumentError] if listener configuration or a transport registry
  /// is combined with a full communication replacement.
  /// Throws [StateError] for incompatible messaging configuration.
  /// Registration and communication construction failures propagate.
  ///
  /// Construction assembles configuration without binding endpoints,
  /// initializing SQLite or executing application operations.
  factory RudraHost({
    required WorkflowApplication application,
    required FilesystemApplication filesystem_application,
    required WorkflowStartValidator validate_start,
    ScanApplication? scans,
    Iterable<ScanCaptureRecordCodec<TelemetryRecord>> scan_capture_codecs =
        const [],
    PruneGatekeeper? pruning,
    TransportConfiguration? transport_configuration,
    TransportRegistry? transport_registry,
    HostCommunicationFactory? communication_factory,
    Iterable<ApplicationRequestHandlerModule> additional_messaging = const [],
    Iterable<StateSliceSource<StateSlice>> additional_state_sources = const [],
  }) {
    if (communication_factory != null &&
        (transport_configuration != null || transport_registry != null)) {
      throw ArgumentError(
        'Listener configuration requires the default communication subsystem.',
      );
    }

    final workflow_observation = application.create_state_observation();
    final sources = [
      StateSliceSource(
        codec: WorkflowsStateCodec(runtime: application.runtime).slice_codec,
        observe: () => workflow_observation.states,
      ),
      ...additional_state_sources,
    ];

    // The same explicit contributions define readiness and both wire messages.
    final state_codec = RudraStateCodec(
      codecs: sources.map((source) => source.codec),
    );
    final modules = [
      ...standard_messaging_modules(
        state_codec: state_codec,
        scan_capture_schema: ScanCaptureSchema(scan_capture_codecs),
      ),
      ...additional_messaging,
    ];
    final codecs = create_application_message_codecs(modules: modules);

    final publication = StatePublication(
      generation: Uuid().v4(),
      observe_state: () => coordinate_state((inputs) {
        final slices = [for (final source in sources) source.retain(inputs)];
        return () => RudraState(
          required_slices: state_codec.required_slices,
          slices: slices.map((latest) => latest()),
        );
      }),
    );

    final filesystem_handlers = FilesystemListHandlers(
      application: filesystem_application,
    );

    final context = ApplicationRequestContext(
      application: application,
      publication: publication,
      read_state: () async {
        // Explicit queries revalidate workflow evidence on its existing
        // lane, then read the composite accepted by shared publication.
        await workflow_observation.refresh();
        final latest = publication.latest;
        if (latest == null) {
          throw StateError('Authoritative application state is unavailable.');
        }
        return latest.state;
      },
      target_id: filesystem_application.target_id,
      validate_start: validate_start,
      filesystem_handlers: filesystem_handlers,
      scans: scans,
      pruning: pruning,
    );

    final handlers = RequestHandlerRegistry();

    // Feature contributions determine available application handlers.
    // The host remains independent of individual request types.
    for (final module in modules.whereType<ApplicationRequestHandlerModule>()) {
      module.register_handlers(handlers, context);

      if (handlers.is_frozen) {
        throw StateError(
          'Application messaging module prematurely froze '
          'the handler registry: ${module.module_id}',
        );
      }
    }

    handlers.freeze(codecs: codecs);

    final communication = communication_factory == null
        ? Communication(
            codecs: codecs,
            handlers: handlers,
            transport_configuration:
                transport_configuration ??
                const TransportConfiguration.native(),
            transport_registry: transport_registry,
          )
        : communication_factory(codecs: codecs, handlers: handlers);

    return RudraHost._(
      application: application,
      publication: publication,
      filesystem_handlers: filesystem_handlers,
      communication: communication,
      scans: scans,
      pruning: pruning,
    );
  }

  /// Retains the configured application and owned host resources.
  ///
  /// [application] supplies authoritative application execution.
  /// [publication] owns verified application-state observation.
  /// [communication] owns authenticated communication execution.
  /// [filesystem_handlers] owns session-scoped filesystem inspections.
  ///
  /// Configuration has been validated before construction.
  /// [scans] owns optional scan resources. [pruning] owns pruning admission.
  RudraHost._({
    required WorkflowApplication application,
    required StatePublication publication,
    required FilesystemListHandlers filesystem_handlers,
    required this.communication,
    required ScanApplication? scans,
    required PruneGatekeeper? pruning,
  }) : _application = application,
       _publication = publication,
       _filesystem_handlers = filesystem_handlers,
       _scans = scans,
       _pruning = pruning;

  /// Authoritative application retained throughout host execution.
  final WorkflowApplication _application;

  /// Authoritative state publication owned by this host lifecycle.
  final StatePublication _publication;

  /// Authoritative filesystem inspection resources owned by this host.
  ///
  /// Retains active and draining inspections until resource disposal
  /// has been confirmed.
  final FilesystemListHandlers _filesystem_handlers;

  /// Optional authoritative scan execution owner.
  final ScanApplication? _scans;

  /// Optional pruning gatekeeper for startup reconciliation.
  final PruneGatekeeper? _pruning;

  /// Whether publication resource disposal has been confirmed.
  ///
  /// False during execution and following unconfirmed disposal.
  bool _publication_released = true;

  /// Configured communication subsystem owned by this host.
  ///
  /// Exposes lifecycle information to trusted application composition.
  /// [Communication] execution and disposal remain host responsibilities.
  final Communication communication;

  /// Whether all host-owned resources have been successfully released.
  ///
  /// Returns true before execution and after confirmed communication
  /// and publication disposal.
  ///
  /// Trusted composition uses this boundary before releasing
  /// exclusive host ownership.
  bool get resources_released =>
      communication.resources_released &&
      _publication_released &&
      _filesystem_handlers.resources_released &&
      (_scans?.resources_released ?? true);

  /// Whether this host has entered its execution lifecycle.
  bool _has_run = false;

  /// Executes the configured host lifecycle.
  ///
  /// [shutdown] supplies the external termination notification.
  ///
  /// [on_startup] optionally initializes the retained application
  /// before initial authoritative state publication.
  ///
  /// [on_ready] receives the first available verified application
  /// state before client sessions are admitted.
  ///
  /// Application request authorization verifies authenticated peers
  /// against the retained application's trusted operating-system owner.
  ///
  /// Returns after communication disposal, admitted-handler draining
  /// and authoritative publication disposal.
  ///
  /// Throws [StateError] if this host has already been executed.
  /// Application initialization, observation, communication and
  /// resource disposal failures propagate.
  Future<void> run({
    required Future<void> shutdown,
    Future<void> Function(WorkflowApplication)? on_startup,
    void Function(RudraState)? on_ready,
  }) async {
    if (_has_run) {
      throw StateError('Host has already been run.');
    }

    _has_run = true;
    _publication_released = false;

    // Authoritative observation failure terminates the host rather
    // than allowing a generation with unavailable state to persist.
    final termination = Future.any<void>([shutdown, _publication.done]);

    termination.ignore();

    try {
      await communication.run(
        shutdown: termination,
        on_startup: () async {
          await _pruning?.reconcile_interrupted();
          await on_startup?.call(_application);

          await _publication.start();

          final initial = _publication.latest;

          if (initial == null) {
            // Readiness may have been followed immediately by source
            // failure. Preserve its authoritative failure result.
            await _publication.done;

            throw StateError('Authoritative publication is unavailable.');
          }

          on_ready?.call(initial.state);
        },
      );
    } finally {
      // Communication termination prevents additional remote admission.
      // Filesystem inspection and publication resources must both
      // be drained before exclusive host ownership can be released.
      try {
        try {
          await _filesystem_handlers.close();
        } finally {
          await _scans?.close();
        }
      } finally {
        await _publication.close();

        _publication_released = true;
      }
    }

    // Preserve an authoritative failure even when external shutdown
    // completed concurrently with publication invalidation.
    await _publication.done;
  }
}
