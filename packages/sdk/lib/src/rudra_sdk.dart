import 'dart:async';

import 'package:rudra_communication/rudra_communication.dart'
    show ConnectionParams;

import 'client/client_connection.dart';

import 'filesystem/filesystem_service.dart';
import 'messaging/standard_messaging_modules.dart';

import 'state/messaging/read/state_read_request.dart';
import 'state/messaging/serialization/state_slice_codec.dart';
import 'state/observation/remote_state_observer.dart';
import 'state/observation/state_synchronization_status.dart';
import 'state/rudra_state.dart';
import 'state/slices/state_slice.dart';

import 'workflow/services/workflow_service.dart';
import 'workflow/workflow_runtime.dart';

/// Public application facade for Rudra's shared SDK.
///
/// All application operations execute through one authenticated
/// host connection owned by this SDK.
///
/// The connected host owns the filesystem target for application operations.
///
/// Construction retains configuration without acquiring external
/// resources or executing application operations.
///
/// Example:
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
///
/// Future<void> main() async {
///   final sdk = RudraSdk(); // returns: RudraSdk
///
///   try {
///     await sdk.connect();
///
///     final listing = await sdk.filesystem.list(
///       directory: TargetPath('/workspace'),
///     ); // returns: DirectoryListing
///
///     final state = await sdk.read_state(); // returns: RudraState
///
///     print(listing.is_complete); // prints: whether the target directory was fully inspected
///     print(state.workflows.current_workflow);
///     // prints: the retained workflow snapshot or null
///   } finally {
///     await sdk.close();
///   }
/// }
/// ```
final class RudraSdk {
  /// Creates an SDK with inactive application services.
  ///
  /// [workflow_runtime] optionally supplies application messaging
  /// serialization configuration. The standard runtime is selected
  /// when omitted.
  ///
  /// [additional_state_codecs] declares required feature codecs in addition to
  /// workflows. The connected host must compose the same wire contracts.
  ///
  /// [communication_factory] optionally substitutes default
  /// communication construction.
  ///
  /// Application messaging configuration failures propagate.
  ///
  /// Construction does not acquire external resources.
  RudraSdk({
    WorkflowRuntime? workflow_runtime,
    Iterable<StateSliceCodec<StateSlice>> additional_state_codecs = const [],
    ClientCommunicationFactory? communication_factory,
  }) {
    _connection = ClientConnection(
      messaging_modules: standard_messaging_modules(
        state_codec: standard_state_codec(
          workflow_runtime: workflow_runtime,
          additional_state_codecs: additional_state_codecs,
        ),
      ),
      communication_factory: communication_factory,
      register_handlers: _state_observer.register_handlers,
      on_session_available: _state_observer.attach_session,
      on_session_unavailable: _state_observer.detach_session,
    );

    filesystem = FilesystemService(connection: _connection);
    workflows = WorkflowService(connection: _connection);
  }

  /// Provides host-backed read-only filesystem operations.
  ///
  /// Its identity remains stable across communication replacement.
  late final FilesystemService filesystem;

  /// Provides host-backed workflow application operations.
  ///
  /// Its identity remains stable across communication replacement.
  late final WorkflowService workflows;

  /// Shared authenticated application connection owned by this SDK.
  late final ClientConnection _connection;

  /// Remote state observation owned by this SDK.
  ///
  /// Borrows authenticated sessions from the shared connection owner
  /// and distributes verified state to independent local listeners.
  final RemoteStateObserver _state_observer = RemoteStateObserver();

  /// Whether an authenticated host connection is available.
  bool get is_connected => _connection.is_connected;

  /// Whether owned communication resources have been released.
  bool get resources_released => _connection.resources_released;

  /// Establishes an authenticated host connection using [params].
  /// Omitting parameters selects the native local transport.
  ///
  /// Returns after successful connection establishment.
  ///
  /// Throws [StateError] when already connected, permanently closed
  /// or a connection lifecycle operation is executing.
  ///
  /// Configuration, authentication and connection failures propagate.
  /// Connecting does not start or install a host service.
  ///
  /// Run with a reachable Rudra host and a frontend identity permitted to
  /// connect.
  ///
  /// ```dart
  /// import 'package:rudra_sdk/rudra_sdk.dart';
  ///
  /// Future<void> main() async {
  ///   final sdk = RudraSdk(); // returns: RudraSdk
  ///   try {
  ///     await sdk.connect();
  ///   } finally {
  ///     await sdk.close();
  ///   }
  /// }
  /// ```
  Future<void> connect([
    ConnectionParams params = const ConnectionParams(),
  ]) async {
    await _connection.connect(params);
  }

  /// Replaces the current host communication lifecycle.
  ///
  /// Omitted [params] reuse the previous attempt's selection. An explicit
  /// empty [ConnectionParams] restores native local connectivity.
  ///
  /// Returns after previous resources have been released and an
  /// independent authenticated connection has been established.
  ///
  /// Throws [StateError] when permanently closed or a connection
  /// lifecycle operation is executing.
  ///
  /// Connection and resource disposal failures propagate.
  /// Previously submitted application requests are not repeated.
  Future<void> reconnect([ConnectionParams? params]) async {
    await _connection.reconnect(params);
  }

  /// Reads the latest verified composite application state.
  ///
  /// Returns an authoritative [RudraState]. A null current workflow
  /// represents verified absence of an unfinished workflow.
  ///
  /// Each invocation performs an independent authoritative query.
  ///
  /// Throws [StateError] when authenticated connectivity is unavailable.
  /// Communication, restoration and remote execution failures propagate.
  ///
  /// Reading does not initialize absent workflow persistence.
  ///
  /// Run with a reachable Rudra host and a frontend identity permitted to
  /// connect.
  ///
  /// ```dart
  /// import 'package:rudra_sdk/rudra_sdk.dart';
  ///
  /// Future<void> main() async {
  ///   final sdk = RudraSdk(); // returns: RudraSdk
  ///   await sdk.connect();
  ///   try {
  ///     final state = await sdk.read_state(); // returns: RudraState
  ///     print(state.workflows.current_workflow);
  ///     // prints: the current workflow snapshot or null
  ///   } finally {
  ///     await sdk.close();
  ///   }
  /// }
  /// ```
  Future<RudraState> read_state() async {
    final response = await _connection.request(const StateReadRequest());

    return response.state;
  }

  /// Current availability of authoritative application-state observation.
  ///
  /// Independent of domain workflow state and connection availability.
  StateSynchronizationStatus get synchronization_status =>
      _state_observer.status;

  /// Observes initial and subsequent verified application state.
  ///
  /// Returns an independent local observation stream sharing the SDK's
  /// remote subscription. Rapid publications may be coalesced.
  ///
  /// Communication and synchronization failures terminate affected
  /// observations with an error.
  ///
  /// Following reconnection, consumers establish fresh observations.
  /// Cancelling the last listener retires the remote subscription.
  ///
  /// Run with a reachable Rudra host and a frontend identity permitted to
  /// connect.
  ///
  /// ```dart
  /// import 'package:rudra_sdk/rudra_sdk.dart';
  ///
  /// Future<void> main() async {
  ///   final sdk = RudraSdk(); // returns: RudraSdk
  ///   await sdk.connect();
  ///   try {
  ///     final subscription = sdk.observe_state().listen((state) {
  ///       print(state.workflows.current_workflow);
  ///       // prints: the current workflow snapshot or null for each state received
  ///     }); // returns: StreamSubscription<RudraState>
  ///
  ///     await subscription.cancel();
  ///   } finally {
  ///     await sdk.close();
  ///   }
  /// }
  /// ```
  Stream<RudraState> observe_state() {
    return _state_observer.observe();
  }

  /// Observes current and subsequent synchronization availability.
  ///
  /// Returns an independent local status stream. Intermediate status
  /// changes may be coalesced for slow or paused listeners.
  ///
  /// Status observation remains available across connection
  /// replacement and terminates upon permanent SDK closure.
  ///
  /// Run with a reachable Rudra host and a frontend identity permitted to
  /// connect.
  ///
  /// ```dart
  /// import 'package:rudra_sdk/rudra_sdk.dart';
  ///
  /// Future<void> main() async {
  ///   final sdk = RudraSdk(); // returns: RudraSdk
  ///   await sdk.connect();
  ///   try {
  ///     final subscription = sdk.observe_synchronization_status().listen((status) {
  ///       print(status.name); // prints: each observed synchronization status name
  ///     }); // returns: StreamSubscription<StateSynchronizationStatus>
  ///
  ///     await subscription.cancel();
  ///   } finally {
  ///     await sdk.close();
  ///   }
  /// }
  /// ```
  Stream<StateSynchronizationStatus> observe_synchronization_status() {
    return _state_observer.observe_status();
  }

  /// Permanently closes owned host communication resources.
  ///
  /// Returns after communication and admitted application handlers
  /// have drained and local observation has terminated.
  ///
  /// Paused frontend listeners do not delay resource disposal.
  /// Repeated successful closure has no additional effect.
  ///
  /// Resource disposal failures propagate.
  /// Closing a frontend connection does not terminate RudraHost.
  Future<void> close() async {
    await _connection.close();

    _state_observer.close();
  }
}
