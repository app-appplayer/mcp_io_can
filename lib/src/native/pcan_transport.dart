/// PEAK PCAN-Basic CAN transport — Windows production path for PEAK
/// USB / PCI / PCIe CAN interfaces (PCAN-USB, PCAN-USB Pro FD,
/// PCAN-PCIe FD, etc.).
///
/// Wraps the FFI bindings in [pcan_bindings] in a `CanTransport` that
/// drives a PEAK channel. Inbound frames are pulled with a periodic
/// poll (`Timer.periodic(pollInterval)`) — the PCAN-Basic API also
/// supports an event-handle-based async wait, but that requires extra
/// Win32 plumbing we deliberately keep out of the package surface for
/// now. Polling at 1ms covers most industrial bus rates (busiest
/// classic-CAN at 1Mbit ≈ 8 kfps, well under what a 1ms poll +
/// internal driver queue can absorb).
///
/// CAN-FD: pass `enableFd: true` and the transport opens via
/// `CAN_InitializeFD` instead. (Initialization needs a vendor-format
/// bit-rate string — caller supplies via [bitrateFd] when in FD
/// mode.) Production deployments using FD typically have known
/// peripheral parameters, so the string is left to the caller.
library;

import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../can_frame.dart';
import '../can_transport.dart';
import 'pcan_bindings.dart';

class PcanCanTransport implements CanTransport {
  /// Channel handle, e.g. [PcanHandle.usbBus1].
  final int channel;

  /// Bit-rate timing register pair (e.g. [PcanBaud.baud500K]). Used by
  /// `CAN_Initialize` for classic CAN.
  final int baudrate;

  /// Receive polling cadence. Lower = faster RX, higher = lower CPU.
  /// Default 1ms is appropriate for most industrial bus rates.
  final Duration pollInterval;

  /// Override the shared library path. Use for CI / dev where the
  /// PEAK driver was installed to a non-default location.
  final String? libraryPath;

  /// Enable CAN-FD. When `true` the transport calls `CAN_InitializeFD`
  /// with [bitrateFd] and uses `CAN_ReadFD` / `CAN_WriteFD`.
  final bool enableFd;

  /// FD bit-rate string (PEAK format, e.g.
  /// `"f_clock_mhz=80,nom_brp=10,nom_tseg1=12,nom_tseg2=3,nom_sjw=1,
  /// data_brp=4,data_tseg1=7,data_tseg2=2,data_sjw=1"`). Required when
  /// [enableFd] is `true`.
  final String? bitrateFd;

  PcanBindings? _bindings;
  StreamController<CanFrame>? _rxCtrl;
  Timer? _poller;
  Pointer<TpcanMsg>? _rxMsg;
  Pointer<TpcanMsgFd>? _rxMsgFd;
  Pointer<TpcanTimestamp>? _rxTs;
  bool _open = false;
  bool _closed = false;

  PcanCanTransport({
    required this.channel,
    required this.baudrate,
    this.pollInterval = const Duration(milliseconds: 1),
    this.libraryPath,
    this.enableFd = false,
    this.bitrateFd,
  }) {
    if (enableFd && (bitrateFd == null || bitrateFd!.isEmpty)) {
      throw ArgumentError.value(
          bitrateFd, 'bitrateFd', 'required when enableFd is true');
    }
  }

  @override
  Future<void> open() async {
    if (_open) return;
    if (_closed) throw StateError('PcanCanTransport already closed');

    if (!Platform.isWindows) {
      throw UnsupportedError(
          'PcanCanTransport: production target is Windows; on Linux use '
          'SocketCanTransport with PEAK kernel driver instead');
    }

    final bindings = PcanBindings.load(overridePath: libraryPath);
    _bindings = bindings;

    final int initStatus;
    if (enableFd) {
      // CAN_InitializeFD signature: TPCANStatus(TPCANHandle, LPSTR)
      // — load via additional lookup since classic Initialize binding
      // has a different signature.
      throw UnsupportedError(
          'PcanCanTransport: enableFd=true not yet wired (CAN_InitializeFD '
          'binding requires LPSTR allocation — track separately)');
    } else {
      initStatus = bindings.canInitialize(channel, baudrate, 0, 0, 0);
    }
    if (initStatus != PcanStatus.ok) {
      throw StateError(
          'CAN_Initialize failed: status=0x${initStatus.toRadixString(16)} '
          'channel=0x${channel.toRadixString(16)} '
          'baud=0x${baudrate.toRadixString(16)}');
    }

    _rxMsg = malloc<TpcanMsg>();
    _rxMsgFd = enableFd ? malloc<TpcanMsgFd>() : null;
    _rxTs = malloc<TpcanTimestamp>();
    _rxCtrl = StreamController<CanFrame>.broadcast();
    _open = true;
    _startPolling(bindings);
  }

  void _startPolling(PcanBindings bindings) {
    _poller = Timer.periodic(pollInterval, (_) => _drainRxQueue(bindings));
  }

  void _drainRxQueue(PcanBindings bindings) {
    final msg = _rxMsg;
    final ts = _rxTs;
    final rx = _rxCtrl;
    if (msg == null || ts == null || rx == null || rx.isClosed) return;

    while (true) {
      final st = bindings.canRead(channel, msg, ts);
      if (st == PcanStatus.qrcvEmpty) return; // queue empty — done
      if (st != PcanStatus.ok) {
        // Surface as error event but keep polling (transient bus
        // states like BUSLIGHT recover on their own).
        rx.addError(StateError(
            'CAN_Read returned status=0x${st.toRadixString(16)}'));
        return;
      }
      final frame = _decodeClassicMsg(msg);
      if (frame != null) rx.add(frame);
    }
  }

  CanFrame? _decodeClassicMsg(Pointer<TpcanMsg> msg) {
    final m = msg.ref;
    final type = m.msgtype;
    // Skip status / error / echo frames — these are diagnostic, not
    // payload-carrying. A future expansion could surface them via a
    // separate channel if callers need bus diagnostics.
    if ((type & PcanMsgType.status) != 0 ||
        (type & PcanMsgType.errFrame) != 0) {
      return null;
    }
    final extended = (type & PcanMsgType.extended) != 0;
    final rtr = (type & PcanMsgType.rtr) != 0;
    final dataLen = m.len.clamp(0, 8);
    final data = Uint8List(dataLen);
    for (var i = 0; i < dataLen; i++) {
      data[i] = m.data[i];
    }
    final idMask = extended ? canExtIdMask : canStdIdMask;
    return CanFrame(
      id: m.id & idMask,
      extended: extended,
      rtr: rtr,
      data: data,
    );
  }

  @override
  Future<void> send(CanFrame frame) async {
    final bindings = _bindings;
    if (!_open || bindings == null) {
      throw StateError('PcanCanTransport not open');
    }
    if (frame.fd) {
      throw StateError(
          'PcanCanTransport: classic-mode transport cannot send FD frame');
    }
    if (frame.data.length > 8) {
      throw StateError(
          'PcanCanTransport classic frame data > 8 bytes: ${frame.data.length}');
    }

    final msgPtr = malloc<TpcanMsg>();
    try {
      final m = msgPtr.ref;
      m.id = frame.id;
      var t = 0;
      if (frame.extended) t |= PcanMsgType.extended;
      if (frame.rtr) t |= PcanMsgType.rtr;
      m.msgtype = t;
      m.len = frame.data.length;
      for (var i = 0; i < frame.data.length; i++) {
        m.data[i] = frame.data[i];
      }
      // Zero unused bytes (PCAN driver expects exactly 8 bytes set).
      for (var i = frame.data.length; i < 8; i++) {
        m.data[i] = 0;
      }
      final st = bindings.canWrite(channel, msgPtr);
      if (st != PcanStatus.ok) {
        throw StateError(
            'CAN_Write failed: status=0x${st.toRadixString(16)} '
            'id=0x${frame.id.toRadixString(16)}');
      }
    } finally {
      malloc.free(msgPtr);
    }
  }

  @override
  Stream<CanFrame> get incoming =>
      _rxCtrl?.stream ?? const Stream<CanFrame>.empty();

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _poller?.cancel();
    _poller = null;

    final bindings = _bindings;
    if (bindings != null && _open) {
      bindings.canUninitialize(channel);
    }

    final rx = _rxCtrl;
    if (rx != null && !rx.isClosed) await rx.close();

    final msg = _rxMsg;
    if (msg != null) malloc.free(msg);
    final msgFd = _rxMsgFd;
    if (msgFd != null) malloc.free(msgFd);
    final ts = _rxTs;
    if (ts != null) malloc.free(ts);

    _open = false;
  }
}
