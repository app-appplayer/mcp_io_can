/// CanAdapter — `AdapterBase` implementation for classic CAN bus I/O.
///
/// URI convention:
///   URI path:       `can/{id}`         (decimal identifier)
///                   `can/0x{hex}`      (hexadecimal identifier)
///                   `can/ext/{id}`     (extended 29-bit identifier)
/// Wildcards (in `TopicSpec.uri` for subscribe):
///   `can/#` delivers every frame on the bus regardless of identifier.
///
/// Command actions:
///   - `send` (target=can/{id}, args={data: `List<int>`, extended?: bool,
///     rtr?: bool, dlcHint?: int}) — transmit a frame.
library;

import 'dart:async';

import 'package:mcp_bundle/mcp_bundle.dart';
import 'package:mcp_io/mcp_io.dart';

import 'can_frame.dart';
import 'can_transport.dart';

class CanAdapter extends AdapterBase {
  final String deviceId;
  final CanTransport _transport;

  IoConnectionState _state = IoConnectionState.disconnected;

  CanAdapter({
    required this.deviceId,
    required CanTransport transport,
    AdapterManifest? manifest,
  })  : _transport = transport,
        super(manifest: manifest ?? _defaultManifest);

  static final AdapterManifest _defaultManifest = AdapterManifest(
    adapterId: 'mcp_io_can',
    adapterVersion: '0.1.0',
    contractVersionRange: '>=0.1.0 <1.0.0',
    displayName: 'CAN Bus Adapter',
    description: 'Classic CAN 2.0A/B adapter (SocketCAN frame layout).',
  );

  // === Lifecycle ===

  @override
  Future<void> connect() async {
    await _transport.open();
    _state = IoConnectionState.connected;
  }

  @override
  Future<void> disconnect() async {
    await _transport.close();
    _state = IoConnectionState.disconnected;
  }

  @override
  Future<List<DeviceDescriptor>> probe(dynamic transport) async => const [];

  // === 4-Primitive Contract ===

  @override
  Future<DeviceDescriptor> describe() async {
    return DeviceDescriptor(
      deviceId: deviceId,
      manufacturer: 'CAN',
      model: 'CAN bus',
      transport: 'can',
      connectionState: _state,
    );
  }

  /// CAN is inherently event-driven; synchronous read is not supported.
  @override
  Future<ReadResult> read(ReadSpec spec) async {
    final now = DateTime.now();
    return ReadResult(
      items: [
        for (final t in spec.targets)
          ReadResultItem(
            uri: t,
            error: IoError(
              code: 'device.unsupported',
              message: 'CAN read is event-based; use subscribe()',
              timestamp: now,
            ),
          ),
      ],
    );
  }

  @override
  Future<CommandResult> execute(Command command) async {
    try {
      switch (command.action) {
        case 'send':
          final spec = _parseTargetIdSpec(command.target);
          final rawData = (command.args['data'] as List?)?.cast<int>() ?? const [];
          final extended = (command.args['extended'] as bool?) ?? spec.extended;
          final rtr = (command.args['rtr'] as bool?) ?? false;
          final dlcHint = command.args['dlcHint'] as int?;
          final frame = CanFrame.build(
            id: spec.id,
            extended: extended,
            rtr: rtr,
            data: rawData,
            dlcHint: dlcHint,
          );
          await _transport.send(frame);
          return CommandResult(
            status: CommandStatus.completed,
            result: {
              'id': spec.id,
              'extended': extended,
              'bytes': rawData.length,
            },
          );
        default:
          return CommandResult(
            status: CommandStatus.rejected,
            error: IoError(
              code: 'exec.unknown_action',
              message: 'Unknown action: ${command.action}',
              timestamp: DateTime.now(),
            ),
          );
      }
    } catch (e) {
      return CommandResult(
        status: CommandStatus.failed,
        error: AdapterBase.mapException(e),
      );
    }
  }

  /// Subscribe to incoming frames, optionally filtered by the URI target.
  ///
  /// `TopicSpec.uri` values:
  ///   - `can/#`             — all frames.
  ///   - `can/{id}`          — exact standard id match.
  ///   - `can/ext/{id}`      — exact extended id match.
  @override
  Stream<PayloadEnvelope> subscribe(TopicSpec spec) {
    final filter = _parseFilter(spec.uri);
    return _transport.incoming
        .where(filter.matches)
        .map((frame) => _toEnvelope(frame));
  }

  /// CAN bus has no adapter-level emergency stop; callers should publish a
  /// device-specific frame (e.g., vehicle immobilizer).
  @override
  Future<EmergencyStopResult> emergencyStop(EmergencyStopRequest request) async {
    return EmergencyStopResult(
      success: false,
      error: IoError(
        code: 'device.unsupported',
        message: 'CAN adapter has no generic emergency stop',
        timestamp: DateTime.now(),
      ),
    );
  }

  // === Internal helpers ===

  _FrameFilter _parseFilter(String uri) {
    final segments = _canonicalSegments(uri);
    if (segments.isEmpty) {
      throw CanFrameError('empty CAN subscribe URI');
    }
    if (segments.first != 'can') {
      throw CanFrameError('CAN URI must start with "can/": $uri');
    }
    if (segments.length == 2 && segments[1] == '#') {
      return _FrameFilter.all();
    }
    // can/ext/{id}
    if (segments.length == 3 && segments[1] == 'ext') {
      final id = _parseIdLiteral(segments[2]);
      return _FrameFilter.byId(id: id, extended: true);
    }
    // can/{id}
    if (segments.length == 2) {
      final id = _parseIdLiteral(segments[1]);
      return _FrameFilter.byId(id: id, extended: false);
    }
    throw CanFrameError('unrecognized CAN URI: $uri');
  }

  _TargetIdSpec _parseTargetIdSpec(String target) {
    final segments = _canonicalSegments(target);
    if (segments.isEmpty || segments.first != 'can') {
      throw CanFrameError('target must start with "can/": $target');
    }
    if (segments.length == 3 && segments[1] == 'ext') {
      return _TargetIdSpec(id: _parseIdLiteral(segments[2]), extended: true);
    }
    if (segments.length == 2) {
      return _TargetIdSpec(id: _parseIdLiteral(segments[1]), extended: false);
    }
    throw CanFrameError('invalid CAN target: $target');
  }

  int _parseIdLiteral(String s) {
    final trimmed = s.trim();
    if (trimmed.startsWith('0x') || trimmed.startsWith('0X')) {
      final v = int.tryParse(trimmed.substring(2), radix: 16);
      if (v == null) throw CanFrameError('invalid hex id: $s');
      return v;
    }
    final v = int.tryParse(trimmed);
    if (v == null) throw CanFrameError('invalid id literal: $s');
    return v;
  }

  List<String> _canonicalSegments(String uri) {
    final stripped = uri.startsWith('/') ? uri.substring(1) : uri;
    return stripped.split('/').where((s) => s.isNotEmpty).toList();
  }

  PayloadEnvelope _toEnvelope(CanFrame frame) {
    final uri = frame.extended
        ? 'can/ext/${frame.id}'
        : 'can/${frame.id}';
    return PayloadEnvelope(
      uri: uri,
      kind: PayloadKind.read,
      payload: TypedPayload(
        type: PayloadType.blob,
        value: List<int>.unmodifiable(frame.data),
        timestamp: DateTime.now(),
      ),
      meta: EnvelopeMeta(
        capturedAt: DateTime.now(),
        sourceAddress: uri,
      ),
    );
  }
}

class _TargetIdSpec {
  final int id;
  final bool extended;
  const _TargetIdSpec({required this.id, required this.extended});
}

class _FrameFilter {
  final bool matchAll;
  final int? id;
  final bool? extended;

  const _FrameFilter._({required this.matchAll, this.id, this.extended});

  factory _FrameFilter.all() => const _FrameFilter._(matchAll: true);

  factory _FrameFilter.byId({required int id, required bool extended}) =>
      _FrameFilter._(matchAll: false, id: id, extended: extended);

  bool matches(CanFrame frame) {
    if (matchAll) return true;
    return frame.id == id && frame.extended == extended;
  }
}
