/// Vector XL `CanTransport` — Windows production path for Vector
/// CAN hardware.
///
/// Drives a single Vector port (one CAN channel) using the legacy
/// `XLevent`-based API, which is the broadest-compatible path across
/// Vector's hardware fleet. RX is a periodic poll; production-grade
/// deployments could swap to `xlSetNotification` (Win32 event handle
/// signalled by the driver) for sub-millisecond latency, but that
/// requires extra Win32 plumbing — added separately when a use case
/// drives it.
///
/// Channel selection: callers supply [accessMask] (the bit mask of
/// the channel(s) this port owns). Use `VectorXlBindings.xlGetChannelMask`
/// in your bootstrap code to discover available channels and compose
/// the mask.
library;

import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../can_frame.dart';
import '../can_transport.dart';
import 'vector_xl_bindings.dart';

class VectorXlCanTransport implements CanTransport {
  /// Channel access mask — bit-or of the per-channel bits returned by
  /// `xlGetChannelMask`.
  final int accessMask;

  /// Bit-rate in bps (e.g. 500000 for 500 kbit/s classic CAN).
  final int bitrate;

  /// Symbolic application / port name shown in Vector Hardware
  /// Configurator. Defaults to `'mcp_io_can'`.
  final String appName;

  /// Receive queue depth (entries) — rounded up to a multiple of 64
  /// by the driver. Default 8192 covers 1Mbit-saturated bus for tens
  /// of milliseconds of jitter.
  final int rxQueueSize;

  /// Receive polling cadence.
  final Duration pollInterval;

  /// Override library path for CI / non-default install locations.
  final String? libraryPath;

  VectorXlBindings? _bindings;
  int? _portHandle;
  StreamController<CanFrame>? _rxCtrl;
  Timer? _poller;
  Pointer<VectorXlEvent>? _rxEvents;
  Pointer<Uint32>? _rxCount;
  bool _open = false;
  bool _closed = false;

  static const int _kRxBatch = 32;

  VectorXlCanTransport({
    required this.accessMask,
    required this.bitrate,
    this.appName = 'mcp_io_can',
    this.rxQueueSize = 8192,
    this.pollInterval = const Duration(milliseconds: 1),
    this.libraryPath,
  });

  @override
  Future<void> open() async {
    if (_open) return;
    if (_closed) throw StateError('VectorXlCanTransport already closed');

    if (!Platform.isWindows) {
      throw UnsupportedError(
          'VectorXlCanTransport: Vector XL Driver Library is Windows-only');
    }

    final bindings = VectorXlBindings.load(overridePath: libraryPath);
    _bindings = bindings;

    var st = bindings.xlOpenDriver();
    if (st != VectorXlStatus.success) {
      throw StateError('xlOpenDriver failed status=$st');
    }

    final namePtr = appName.toNativeUtf8().cast<Uint8>();
    final portHandlePtr = malloc<Int32>();
    final permPtr = malloc<Uint64>()..value = 0;
    try {
      st = bindings.xlOpenPort(
        portHandlePtr,
        namePtr,
        accessMask,
        permPtr,
        rxQueueSize,
        VectorXlInterfaceVersion.v4,
        VectorXlBusType.can,
      );
      if (st != VectorXlStatus.success) {
        throw StateError(
            'xlOpenPort failed status=$st accessMask=0x${accessMask.toRadixString(16)}');
      }
      _portHandle = portHandlePtr.value;
    } finally {
      malloc.free(namePtr);
      malloc.free(portHandlePtr);
      malloc.free(permPtr);
    }

    final port = _portHandle!;
    st = bindings.xlCanSetChannelBitrate(port, accessMask, bitrate);
    if (st != VectorXlStatus.success) {
      // Roll back the open before throwing.
      bindings.xlClosePort(port);
      bindings.xlCloseDriver();
      _portHandle = null;
      throw StateError('xlCanSetChannelBitrate failed status=$st');
    }

    st = bindings.xlActivateChannel(
        port, accessMask, VectorXlBusType.can, 0);
    if (st != VectorXlStatus.success) {
      bindings.xlClosePort(port);
      bindings.xlCloseDriver();
      _portHandle = null;
      throw StateError('xlActivateChannel failed status=$st');
    }

    _rxEvents = malloc<VectorXlEvent>(_kRxBatch);
    _rxCount = malloc<Uint32>();
    _rxCtrl = StreamController<CanFrame>.broadcast();
    _open = true;
    _startPolling(bindings, port);
  }

  void _startPolling(VectorXlBindings bindings, int port) {
    _poller = Timer.periodic(pollInterval, (_) => _drainRx(bindings, port));
  }

  void _drainRx(VectorXlBindings bindings, int port) {
    final events = _rxEvents;
    final count = _rxCount;
    final rx = _rxCtrl;
    if (events == null || count == null || rx == null || rx.isClosed) {
      return;
    }
    while (true) {
      count.value = _kRxBatch;
      final st = bindings.xlReceive(port, count, events);
      if (st == VectorXlStatus.queueIsEmpty) return;
      if (st != VectorXlStatus.success) {
        rx.addError(StateError('xlReceive returned status=$st'));
        return;
      }
      final n = count.value;
      for (var i = 0; i < n; i++) {
        final ev = (events + i).ref;
        if (ev.tag != VectorXlEventTag.receiveMsg) continue;
        // Skip TX confirmations — only deliver actual RX frames.
        if ((ev.canMsg.flags & VectorXlCanMsgFlag.txCompleted) != 0 ||
            (ev.canMsg.flags & VectorXlCanMsgFlag.txRequest) != 0) {
          continue;
        }
        if ((ev.canMsg.flags & VectorXlCanMsgFlag.errorFrame) != 0) {
          continue;
        }
        final extended = (ev.canMsg.id & kVectorXlCanExtMsgId) != 0;
        final id = extended
            ? ev.canMsg.id & 0x7FFFFFFF // strip ext flag bit
            : ev.canMsg.id & canStdIdMask;
        final rtr = (ev.canMsg.flags & VectorXlCanMsgFlag.remoteFrame) != 0;
        final dataLen = ev.canMsg.dlc.clamp(0, 8);
        final data = Uint8List(dataLen);
        for (var j = 0; j < dataLen; j++) {
          data[j] = ev.canMsg.data[j];
        }
        rx.add(CanFrame(
          id: id,
          extended: extended,
          rtr: rtr,
          data: data,
        ));
      }
    }
  }

  @override
  Future<void> send(CanFrame frame) async {
    final bindings = _bindings;
    final port = _portHandle;
    if (!_open || bindings == null || port == null) {
      throw StateError('VectorXlCanTransport not open');
    }
    if (frame.fd) {
      throw StateError(
          'VectorXlCanTransport (legacy event path) cannot send FD frame');
    }
    if (frame.data.length > 8) {
      throw StateError(
          'VectorXlCanTransport classic frame data > 8 bytes: '
          '${frame.data.length}');
    }

    final eventPtr = malloc<VectorXlEvent>();
    final countPtr = malloc<Uint32>()..value = 1;
    try {
      final ev = eventPtr.ref;
      ev.tag = VectorXlEventTag.transmitMsg;
      ev.chanIndex = 0;
      ev.transId = 0;
      ev.portHandle = 0;
      ev.flags = 0;
      ev.reserved = 0;
      ev.timeStamp = 0;
      ev.canMsg.id = frame.extended
          ? (frame.id | kVectorXlCanExtMsgId)
          : frame.id;
      var fl = 0;
      if (frame.rtr) fl |= VectorXlCanMsgFlag.remoteFrame;
      ev.canMsg.flags = fl;
      ev.canMsg.dlc = frame.data.length;
      ev.canMsg.reserved1 = 0;
      ev.canMsg.reserved2 = 0;
      for (var i = 0; i < frame.data.length; i++) {
        ev.canMsg.data[i] = frame.data[i];
      }
      for (var i = frame.data.length; i < 8; i++) {
        ev.canMsg.data[i] = 0;
      }
      final st =
          bindings.xlCanTransmit(port, accessMask, countPtr, eventPtr);
      if (st != VectorXlStatus.success) {
        throw StateError(
            'xlCanTransmit failed status=$st id=0x${frame.id.toRadixString(16)}');
      }
    } finally {
      malloc.free(eventPtr);
      malloc.free(countPtr);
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
    final port = _portHandle;
    if (bindings != null && port != null) {
      bindings.xlDeactivateChannel(port, accessMask);
      bindings.xlClosePort(port);
      bindings.xlCloseDriver();
    }

    final rx = _rxCtrl;
    if (rx != null && !rx.isClosed) await rx.close();

    final ev = _rxEvents;
    if (ev != null) malloc.free(ev);
    final cnt = _rxCount;
    if (cnt != null) malloc.free(cnt);

    _open = false;
  }
}
