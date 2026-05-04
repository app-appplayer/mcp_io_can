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
    adapterVersion: '0.2.0',
    contractVersionRange: '>=0.1.0 <1.0.0',
    displayName: 'CAN Bus Adapter',
    description:
        'CAN 2.0A/B + CAN-FD adapter (SocketCAN frame layout, BRS/ESI flags, '
        'AcceptanceFilter / IdListFilter / IdRangeFilter / AnyOfFilter). '
        'Production transport (SocketCAN / PEAK PCAN / Vector XL) injected via '
        'CanTransport interface; abstract layer ships InMemory loopback.',
    capabilities: const [
      CapabilityDescriptor(action: 'can.send_frame', safetyClass: SafetyClass.guarded),
      CapabilityDescriptor(action: 'can.subscribe_frames', safetyClass: SafetyClass.safe),
      CapabilityDescriptor(action: 'canopen.sdo_read', safetyClass: SafetyClass.safe),
      CapabilityDescriptor(action: 'canopen.sdo_write', safetyClass: SafetyClass.guarded),
      CapabilityDescriptor(action: 'canopen.pdo_subscribe', safetyClass: SafetyClass.safe),
      CapabilityDescriptor(action: 'canopen.nmt', safetyClass: SafetyClass.dangerous),
      CapabilityDescriptor(action: 'j1939.send_pgn', safetyClass: SafetyClass.guarded),
      CapabilityDescriptor(action: 'j1939.subscribe_pgn', safetyClass: SafetyClass.safe),
    ],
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
        // === Legacy + canonical raw frame send ===
        case 'send':
        case 'can.send_frame':
          return await _doSendFrame(command);

        // === Capability validation (actual stream goes through subscribe()) ===
        case 'can.subscribe_frames':
          return _doValidateSubscribe(command);

        // === CANopen ===
        case 'canopen.sdo_read':
          return await _doCanopenSdoRead(command);
        case 'canopen.sdo_write':
          return await _doCanopenSdoWrite(command);
        case 'canopen.pdo_subscribe':
          return _doValidateCobId(command, 'canopen.pdo_subscribe');
        case 'canopen.nmt':
          return await _doCanopenNmt(command);

        // === SAE J1939 ===
        case 'j1939.send_pgn':
          return await _doJ1939SendPgn(command);
        case 'j1939.subscribe_pgn':
          return _doValidatePgn(command);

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

  // === Capability dispatch helpers ===

  Future<CommandResult> _doSendFrame(Command command) async {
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
  }

  /// Confirms that the supplied target (or `args['filter']`) parses as a
  /// valid CAN subscribe URI; the actual delivery stream is obtained via
  /// the [subscribe] primitive.
  CommandResult _doValidateSubscribe(Command command) {
    final filter = (command.args['filter'] as String?) ?? command.target;
    if (filter.isEmpty) {
      return _argError('can.subscribe_frames requires a filter');
    }
    try {
      _parseFilter(filter);
    } on Object catch (e) {
      return _argError('invalid can subscribe filter: $e');
    }
    return CommandResult(
      status: CommandStatus.completed,
      result: {'filter': filter},
    );
  }

  /// CANopen SDO Upload (Read): client sends 0x40 indexLO indexHI subIdx 0 0 0 0
  /// on COB-ID 0x600 + nodeId. Awaits a response on 0x580 + nodeId.
  /// Args: nodeId (1..127), index (0..0xFFFF), subIndex (0..255),
  /// timeoutMs (default 1000).
  /// Returns: when matched, the parsed expedited value (1-4 bytes) plus the
  /// raw response payload.
  Future<CommandResult> _doCanopenSdoRead(Command command) async {
    final nodeId = command.args['nodeId'] as int?;
    final index = command.args['index'] as int?;
    final subIndex = (command.args['subIndex'] as int?) ?? 0;
    if (nodeId == null || nodeId < 1 || nodeId > 127) {
      return _argError('canopen.sdo_read requires nodeId in 1..127');
    }
    if (index == null || index < 0 || index > 0xFFFF) {
      return _argError('canopen.sdo_read requires index in 0..0xFFFF');
    }
    final timeoutMs = (command.args['timeoutMs'] as int?) ?? 1000;
    final reqId = 0x600 + nodeId;
    final respId = 0x580 + nodeId;
    final reqPayload = <int>[
      0x40,
      index & 0xFF, (index >> 8) & 0xFF,
      subIndex & 0xFF,
      0, 0, 0, 0,
    ];
    final waiter = _waitForFrame(respId, false, timeoutMs);
    await _transport.send(CanFrame.build(
      id: reqId, extended: false, data: reqPayload,
    ));
    final response = await waiter;
    if (response == null) {
      return CommandResult(
        status: CommandStatus.failed,
        error: IoError(
          code: 'timeout',
          message: 'canopen.sdo_read timed out waiting for 0x${respId.toRadixString(16)}',
          timestamp: DateTime.now(),
        ),
      );
    }
    return CommandResult(
      status: CommandStatus.completed,
      result: {
        'nodeId': nodeId,
        'index': index,
        'subIndex': subIndex,
        'response': response.data,
      },
    );
  }

  /// CANopen SDO Download (Write, expedited): cmd=0x23/0x27/0x2B/0x2F
  /// for 4/3/2/1 byte values. Args: nodeId, index, subIndex, value
  /// (`List<int>` or `int`), timeoutMs.
  Future<CommandResult> _doCanopenSdoWrite(Command command) async {
    final nodeId = command.args['nodeId'] as int?;
    final index = command.args['index'] as int?;
    final subIndex = (command.args['subIndex'] as int?) ?? 0;
    final valueArg = command.args['value'];
    if (nodeId == null || nodeId < 1 || nodeId > 127) {
      return _argError('canopen.sdo_write requires nodeId in 1..127');
    }
    if (index == null || index < 0 || index > 0xFFFF) {
      return _argError('canopen.sdo_write requires index in 0..0xFFFF');
    }
    List<int> bytes;
    if (valueArg is int) {
      // Encode as 4-byte little-endian by default.
      bytes = [
        valueArg & 0xFF,
        (valueArg >> 8) & 0xFF,
        (valueArg >> 16) & 0xFF,
        (valueArg >> 24) & 0xFF,
      ];
    } else if (valueArg is List<int>) {
      if (valueArg.isEmpty || valueArg.length > 4) {
        return _argError('canopen.sdo_write value must be 1..4 bytes');
      }
      bytes = List<int>.from(valueArg);
    } else {
      return _argError('canopen.sdo_write requires int or List<int> value');
    }
    final n = 4 - bytes.length;             // unused trailing bytes
    final cmd = 0x23 | ((n & 0x03) << 2);   // ccs=1, e=1, s=1
    final padded = <int>[...bytes];
    while (padded.length < 4) {
      padded.add(0);
    }
    final timeoutMs = (command.args['timeoutMs'] as int?) ?? 1000;
    final reqId = 0x600 + nodeId;
    final respId = 0x580 + nodeId;
    final waiter = _waitForFrame(respId, false, timeoutMs);
    await _transport.send(CanFrame.build(
      id: reqId, extended: false,
      data: [
        cmd,
        index & 0xFF, (index >> 8) & 0xFF,
        subIndex & 0xFF,
        ...padded,
      ],
    ));
    final response = await waiter;
    if (response == null) {
      return CommandResult(
        status: CommandStatus.failed,
        error: IoError(
          code: 'timeout',
          message: 'canopen.sdo_write timed out',
          timestamp: DateTime.now(),
        ),
      );
    }
    return CommandResult(
      status: CommandStatus.completed,
      result: {
        'nodeId': nodeId,
        'index': index,
        'subIndex': subIndex,
        'ack': response.data,
      },
    );
  }

  /// CANopen NMT: COB-ID 0x000, payload [cs, nodeId]. nodeId=0 = broadcast.
  /// Args: cs (int), nodeId (int, default 0).
  Future<CommandResult> _doCanopenNmt(Command command) async {
    final cs = command.args['cs'] as int?;
    final nodeId = (command.args['nodeId'] as int?) ?? 0;
    if (cs == null || cs < 0 || cs > 0xFF) {
      return _argError('canopen.nmt requires cs in 0..255');
    }
    if (nodeId < 0 || nodeId > 127) {
      return _argError('canopen.nmt requires nodeId in 0..127 (0 = broadcast)');
    }
    await _transport.send(CanFrame.build(
      id: 0x000, extended: false,
      data: [cs & 0xFF, nodeId & 0xFF],
    ));
    return CommandResult(
      status: CommandStatus.completed,
      result: {'cs': cs, 'nodeId': nodeId},
    );
  }

  /// J1939: encodes a 29-bit ID from priority (0..7), PGN, source address (0..255).
  /// PGN format:
  ///   - PF (PGN >> 8) < 240  → PDU1 (peer-to-peer); PS = destinationAddress arg.
  ///   - PF >= 240            → PDU2 (broadcast); PS = PGN & 0xFF.
  /// Args: pgn (int 0..0x3FFFF), priority (default 6), sa (default 0xFE),
  /// destination (PDU1 only, default 0xFF), data (`List<int>` 0..8 bytes).
  Future<CommandResult> _doJ1939SendPgn(Command command) async {
    final pgn = command.args['pgn'] as int?;
    if (pgn == null || pgn < 0 || pgn > 0x3FFFF) {
      return _argError('j1939.send_pgn requires pgn in 0..0x3FFFF');
    }
    final priority = (command.args['priority'] as int?) ?? 6;
    final sa = (command.args['sa'] as int?) ?? 0xFE;
    final destination = (command.args['destination'] as int?) ?? 0xFF;
    if (priority < 0 || priority > 7) {
      return _argError('j1939.send_pgn priority must be 0..7');
    }
    final pf = (pgn >> 8) & 0xFF;
    final dp = (pgn >> 16) & 0x01;
    final ps = pf < 240 ? destination & 0xFF : pgn & 0xFF;
    final data = (command.args['data'] as List?)?.cast<int>() ?? const [];
    if (data.length > 8) {
      return _argError('j1939.send_pgn data must be 0..8 bytes (TP not handled here)');
    }
    final id = (priority << 26) | (dp << 24) | (pf << 16) | (ps << 8) | sa;
    await _transport.send(CanFrame.build(
      id: id, extended: true, data: data,
    ));
    return CommandResult(
      status: CommandStatus.completed,
      result: {
        'id': id,
        'pgn': pgn,
        'priority': priority,
        'sa': sa,
        if (pf < 240) 'destination': destination,
        'bytes': data.length,
      },
    );
  }

  /// Validates that args contain a numeric PGN; the actual stream is via
  /// the [subscribe] primitive on a `can/ext/{id}` filter.
  CommandResult _doValidatePgn(Command command) {
    final pgn = command.args['pgn'];
    if (pgn is! int || pgn < 0 || pgn > 0x3FFFF) {
      return _argError('j1939.subscribe_pgn requires int pgn in 0..0x3FFFF');
    }
    return CommandResult(
      status: CommandStatus.completed,
      result: {'pgn': pgn},
    );
  }

  /// Validates a CANopen COB-ID args field (0..0x7FF for standard PDOs).
  CommandResult _doValidateCobId(Command command, String label) {
    final cobId = command.args['cobId'];
    if (cobId is! int || cobId < 0 || cobId > 0x7FF) {
      return _argError('$label requires int cobId in 0..0x7FF');
    }
    return CommandResult(
      status: CommandStatus.completed,
      result: {'cobId': cobId},
    );
  }

  /// Single-shot waiter on the incoming stream. Returns the first frame
  /// matching `(id, extended)` within [timeoutMs], or `null` on timeout.
  Future<CanFrame?> _waitForFrame(int id, bool extended, int timeoutMs) async {
    final completer = Completer<CanFrame?>();
    final timer = Timer(Duration(milliseconds: timeoutMs), () {
      if (!completer.isCompleted) completer.complete(null);
    });
    late StreamSubscription<CanFrame> sub;
    sub = _transport.incoming.listen((frame) {
      if (frame.id == id && frame.extended == extended &&
          !completer.isCompleted) {
        completer.complete(frame);
      }
    });
    final r = await completer.future;
    timer.cancel();
    await sub.cancel();
    return r;
  }

  CommandResult _argError(String reason) => CommandResult(
        status: CommandStatus.rejected,
        error: IoError(
          code: 'exec.invalid_args',
          message: reason,
          timestamp: DateTime.now(),
        ),
      );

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
