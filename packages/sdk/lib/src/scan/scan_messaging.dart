part of 'scan_service.dart';

/// Registers the connected scan operations in the standard SDK and host.
///
/// Each request is authorized against the host's trusted owner. Further
/// operations require the admitting session and server-generated identity.
///
/// Example:
/// ```dart
/// final registry = MessageCodecRegistry();
/// const ScanMessagingModule().register_codecs(registry);
/// registry.freeze();
/// ```
final class ScanMessagingModule implements ApplicationRequestHandlerModule {
  /// Creates the scan messaging contribution without acquiring resources.
  const ScanMessagingModule({this.capture_schema});

  /// Additional feature-owned representations for opted-in scan batches.
  final ScanCaptureSchema? capture_schema;

  /// Stable scan contribution identifier.
  @override
  String get module_id => 'rudra.scan.messaging';

  /// Registers versioned scan codecs before registry finalization.
  @override
  void register_codecs(MessageCodecRegistry registry) {
    registry
      ..register_request<_ScanResponse, _ScanRequest>(const _ScanRequestCodec())
      ..register_response<_ScanResponse>(const _ScanResponseCodec())
      ..register_request<_ScanResponse, _CaptureStart>(
        const _CaptureStartCodec(),
      )
      ..register_request<_CaptureBatch, _CaptureRead>(const _CaptureReadCodec())
      ..register_response<_CaptureBatch>(
        _CaptureBatchCodec(capture_schema ?? ScanCaptureSchema.standard),
      );
  }

  /// Binds authoritative handlers to the host's optional scan application.
  @override
  void register_handlers(
    RequestHandlerRegistry registry,
    ApplicationRequestContext context,
  ) {
    final captures = Expando<_SessionCaptures>('session-owned scan captures');
    const unavailable = _ScanResponse(
      ScanSnapshot(status: ScanStatus.unavailable),
    );

    Future<_ScanResponse> admit(
      String base,
      MessageSession session, {
      _CaptureStart? capture,
    }) async {
      context.require_authorized_peer(session);
      final scans = context.scans;
      if (scans == null) return unavailable;
      var owner = captures[session];
      if (owner == null) {
        final created = owner = _SessionCaptures();
        captures[session] = created;
        session.done.whenComplete(() {
          created.close();
          return scans.disconnect(session);
        }).ignore();
      }
      if (owner.is_closed) return unavailable;
      final path = TargetPath(base);
      final response = capture == null
          ? await scans.start(path, session)
          : await owner.start(
              scans,
              path,
              session,
              capture.capture_id,
              capture.types,
              capture_schema ?? ScanCaptureSchema.standard,
            );
      if (owner.is_closed) await scans.disconnect(session);
      return _ScanResponse(response);
    }

    registry.register<_CaptureBatch, _CaptureRead>((request, session) async {
      context.require_authorized_peer(session);
      return captures[session]?.read(request) ??
          const _CaptureBatch(_BatchStatus.unavailable);
    });
    registry.register<_ScanResponse, _CaptureStart>(
      (request, session) => admit(request.base, session, capture: request),
    );
    registry.register<_ScanResponse, _ScanRequest>((request, session) async {
      if (request.action == _ScanAction.start)
        return admit(request.argument, session);
      context.require_authorized_peer(session);
      final scans = context.scans;
      if (scans == null) return unavailable;
      return _ScanResponse(
        request.action == _ScanAction.cancel
            ? scans.cancel(request.argument, session)
            : scans.read(request.argument, session),
      );
    });
  }
}

/// Operations on one session's transient scan slot.
enum _ScanAction { start, read, cancel }

/// Private correlated request carrying a base path or admitted scan ID.
final class _ScanRequest implements Request<_ScanResponse> {
  /// Creates a request whose argument is interpreted according to [action].
  const _ScanRequest(this.action, this.argument);

  /// Requested admission, status or cancellation.
  final _ScanAction action;

  /// Target path or admitted identity.
  final String argument;
}

/// Private envelope for a typed latest snapshot.
final class _ScanResponse implements Response {
  /// Wraps an application snapshot for transmission.
  const _ScanResponse(this.snapshot);

  /// Latest view associated with the request.
  final ScanSnapshot snapshot;
}

/// Serializes the scan request and validates its operation and argument.
final class _ScanRequestCodec implements MessageCodec<_ScanRequest> {
  /// Creates the stateless request codec.
  const _ScanRequestCodec();

  /// Stable request wire identity.
  @override
  String get type_id => 'rudra.scan.request.v1';

  /// Encodes the action and its argument in wire order.
  @override
  Object encode(_ScanRequest message) => [
    message.action.name,
    message.argument,
  ];

  /// Decodes a nonempty argument bounded by the native path limit margin.
  @override
  _ScanRequest decode(Object? payload) {
    if (payload case [String action, String argument]
        when _valid_scan_argument(argument)) {
      try {
        return _ScanRequest(_ScanAction.values.byName(action), argument);
      } on ArgumentError {
        throw const FormatException('Unknown scan action.');
      }
    }
    throw const FormatException('Invalid scan request.');
  }
}

// Allow room for native path spellings while bounding admission frames.
const _maximum_scan_argument_length = 4096;
bool _valid_scan_argument(String argument) =>
    argument.isNotEmpty &&
    argument.length <= _maximum_scan_argument_length &&
    !argument.contains('\u0000');

/// Serializes snapshots with existing telemetry, diagnostics and entry codecs.
final class _ScanResponseCodec implements MessageCodec<_ScanResponse> {
  /// Creates the stateless response codec.
  const _ScanResponseCodec();

  /// Stable response wire identity.
  @override
  String get type_id => 'rudra.scan.response.v1';

  /// Encodes current observations and any finalized report.
  @override
  Object encode(_ScanResponse message) {
    final view = message.snapshot;
    return [
      view.status.name,
      view.id,
      const TelemetryStateCodec().encode(view.telemetry),
      const InspectionDiagnosticsStateCodec().encode(view.diagnostics),
      if (view.report case final report?) _encode_report(report) else null,
      if (view.failure case final issue?)
        const InspectionIssueCodec().encode(issue)
      else
        null,
    ];
  }

  /// Decodes typed snapshots, rejecting malformed response payloads.
  @override
  _ScanResponse decode(Object? payload) {
    if (payload case [
      String status,
      final String? id,
      final telemetry,
      final diagnostics,
      final report,
      final failure,
    ]) {
      try {
        return _ScanResponse(
          ScanSnapshot(
            status: ScanStatus.values.byName(status),
            id: id,
            telemetry: const TelemetryStateCodec().decode(telemetry),
            diagnostics: const InspectionDiagnosticsStateCodec().decode(
              diagnostics,
            ),
            report: report == null ? null : _decode_report(report),
            failure: failure == null
                ? null
                : const InspectionIssueCodec().decode(failure),
          ),
        );
      } on ArgumentError {
        throw const FormatException('Invalid scan response values.');
      }
    }
    throw const FormatException('Invalid scan response.');
  }

  /// Encodes bounded coverage details and preserves the analyzer's order.
  Object _encode_report(ScanReport report) {
    final coverage = report.coverage;
    final ranking = report.largest_files;
    return {
      'target': report.target_id,
      'requested': report.requested_base.value,
      'established': report.established_base?.value,
      'finished': coverage.finished,
      'entries': coverage.observed_entries,
      'directories': coverage.enumerated_directories,
      'issues': coverage.issue_counts.map(
        (key, count) => MapEntry(key.name, count),
      ),
      'exclusions': coverage.exclusion_counts.map(
        (key, count) => MapEntry(key.name, count),
      ),
      'issue_samples': coverage.issue_samples
          .map(const InspectionIssueCodec().encode)
          .toList(),
      'exclusion_samples': [
        for (final sample in coverage.exclusion_samples)
          [sample.path.value, sample.reason.name],
      ],
      'limit': ranking.limit,
      'missing': ranking.missing_logical_size_count,
      'files': [
        for (final file in ranking.files)
          const FilesystemEntryCodec().encode(
            FilesystemEntry(
              path: file.path,
              kind: FilesystemEntryKind.regularFile,
              metadata:
                  file.observed_metadata ??
                  FilesystemMetadata(
                    identity: file.identity,
                    logical_size_bytes: file.logical_size_bytes,
                    allocated_size_bytes: file.allocated_size_bytes,
                  ),
            ),
          ),
      ],
    };
  }

  /// Reconstructs immutable coverage and the historical ranking.
  ScanReport _decode_report(Object? payload) {
    if (payload is! Map<String, Object?>) {
      throw const FormatException('Invalid scan report.');
    }
    try {
      final established = payload['established'] as String?;
      return ScanReport(
        target_id: payload['target'] as String,
        requested_base: TargetPath(payload['requested'] as String),
        established_base: established == null ? null : TargetPath(established),
        coverage: TraversalCoverage(
          finished: payload['finished'] as bool,
          observed_entries: payload['entries'] as int,
          enumerated_directories: payload['directories'] as int,
          issue_counts: (payload['issues'] as Map<String, Object?>).map(
            (key, value) => MapEntry(
              TargetInspectionErrorCode.values.byName(key),
              value as int,
            ),
          ),
          exclusion_counts: (payload['exclusions'] as Map<String, Object?>).map(
            (key, value) => MapEntry(
              TraversalExclusionReason.values.byName(key),
              value as int,
            ),
          ),
          issue_samples: (payload['issue_samples'] as List<Object?>).map(
            const InspectionIssueCodec().decode,
          ),
          exclusion_samples: (payload['exclusion_samples'] as List<Object?>)
              .map(_decode_exclusion),
        ),
        largest_files: LargestFilesArtifact(
          limit: payload['limit'] as int,
          missing_logical_size_count: payload['missing'] as int,
          files: (payload['files'] as List<Object?>).map(_decode_rank),
        ),
      );
    } on TypeError {
      throw const FormatException('Invalid scan report fields.');
    }
  }

  /// Decodes one retained expected exclusion.
  TraversalExclusion _decode_exclusion(Object? payload) {
    if (payload case [String path, String reason]) {
      return TraversalExclusion(
        path: TargetPath(path),
        reason: TraversalExclusionReason.values.byName(reason),
      );
    }
    throw const FormatException('Invalid scan exclusion.');
  }

  /// Reconstitutes one ranked observation without re-ranking.
  RankedFile _decode_rank(Object? payload) {
    final entry = const FilesystemEntryCodec().decode(payload);
    final metadata = entry.metadata;
    final size = metadata.logical_size_bytes;
    if (entry.kind != FilesystemEntryKind.regularFile || size == null) {
      throw const FormatException('Invalid ranked file observation.');
    }
    return RankedFile(
      path: entry.path,
      identity: metadata.identity,
      logical_size_bytes: size,
      allocated_size_bytes: metadata.allocated_size_bytes,
      observed_metadata: metadata,
    );
  }
}
