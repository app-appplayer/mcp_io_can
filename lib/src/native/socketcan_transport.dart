/// Linux SocketCAN [CanTransport] backed by direct libc syscalls.
///
/// Frames are exchanged using the kernel's `struct can_frame` ABI (16
/// bytes). The transport polls the socket at [pollInterval]; each
/// non-blocking `read` yields zero or more 16-byte frames which are
/// decoded by [CanFrame.decode] and emitted on [incoming].
library;

import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import '../can_frame.dart';
import '../can_transport.dart';
import 'socketcan_bindings.dart';

class SocketCanTransport implements CanTransport {
  final SocketCanBindings _bindings;

  /// Linux network interface name — e.g. `vcan0`, `can0`.
  final String interfaceName;

  /// How often to poll the socket. 1 ms is appropriate for industrial
  /// 1 Mbps CAN traffic; raise it to amortise overhead on quieter buses.
  final Duration pollInterval;

  /// When `true`, configure the socket via `setsockopt(SOL_CAN_RAW,
  /// CAN_RAW_FD_FRAMES, 1)` so the kernel exchanges 72-byte
  /// `struct canfd_frame`. Outbound `CanFrame` instances with
  /// `fd: true` are encoded via [CanFrame.encodeFd]; inbound buffers
  /// are sized for the FD frame.
  ///
  /// The host must put the underlying interface in CAN-FD mode
  /// (`ip link set up can0 type can bitrate 500000 dbitrate 2000000
  /// fd on`) before opening this transport.
  final bool enableFd;

  int _fd = -1;
  Timer? _pollTimer;
  bool _isOpen = false;
  bool _isClosed = false;

  late final Pointer<Uint8> _readBuf;
  late final int _readBufSize;

  // ignore: close_sinks
  final StreamController<CanFrame> _rxCtrl =
      StreamController<CanFrame>.broadcast();

  SocketCanTransport({
    required this.interfaceName,
    SocketCanBindings? bindings,
    this.pollInterval = const Duration(milliseconds: 1),
    this.enableFd = false,
  }) : _bindings = bindings ?? SocketCanBindings.fromProcess();

  bool get isOpen => _isOpen && !_isClosed;

  @override
  Future<void> open() async {
    if (!Platform.isLinux) {
      throw UnsupportedError('SocketCanTransport requires Linux');
    }
    if (_isClosed) throw StateError('SocketCanTransport already closed');
    if (_isOpen) return;

    _fd = _bindings.socket(kPfCan, kSockRaw, kCanRaw);
    if (_fd < 0) {
      throw StateError(
        'socket(PF_CAN, SOCK_RAW, CAN_RAW) failed (rc=$_fd) — '
        'kernel CAN module not loaded?',
      );
    }

    final ifReq = allocIfReq(interfaceName);
    try {
      final rc = _bindings.ioctl(_fd, kSiocgIfIndex, ifReq.cast<Void>());
      if (rc != 0) {
        throw StateError(
          'ioctl(SIOCGIFINDEX, "$interfaceName") failed (rc=$rc) — '
          'interface does not exist?',
        );
      }
      final ifIndex = readIfReqIfIndex(ifReq);
      final addr = allocSockaddrCan(ifIndex);
      try {
        final br =
            _bindings.bind(_fd, addr.cast<Void>(), kSockAddrCanSize);
        if (br != 0) {
          throw StateError('bind(sockaddr_can) failed (rc=$br)');
        }
      } finally {
        calloc.free(addr);
      }
    } finally {
      calloc.free(ifReq);
    }

    if (enableFd) {
      // Enable CAN-FD frames at the socket level. Failure here is
      // typically a kernel-too-old / interface-not-FD-capable
      // condition — fail loudly so the integrator catches it early.
      final optval = calloc<Uint32>(1);
      try {
        optval.value = 1;
        final rc = _bindings.setsockopt(
          _fd, kSolCanRaw, kCanRawFdFrames,
          optval.cast<Void>(), 4,
        );
        if (rc != 0) {
          throw StateError(
            'setsockopt(SOL_CAN_RAW, CAN_RAW_FD_FRAMES) failed (rc=$rc)',
          );
        }
      } finally {
        calloc.free(optval);
      }
    }

    _readBufSize = enableFd ? kCanFdFrameSize : kCanFrameSize;
    _readBuf = malloc<Uint8>(_readBufSize);
    _isOpen = true;
    _pollTimer = Timer.periodic(pollInterval, (_) => _drainOne());
  }

  @override
  Future<void> send(CanFrame frame) async {
    if (!isOpen) throw StateError('SocketCanTransport not open');
    final bytes = frame.fd ? frame.encodeFd() : frame.encode();
    final size = bytes.length;
    final buf = malloc<Uint8>(size);
    try {
      for (var i = 0; i < size; i++) {
        buf[i] = bytes[i];
      }
      final n = _bindings.write(_fd, buf, size);
      if (n != size) {
        throw StateError(
          'write(${frame.fd ? "canfd_frame" : "can_frame"}) returned $n '
          '(expected $size)',
        );
      }
    } finally {
      malloc.free(buf);
    }
  }

  @override
  Stream<CanFrame> get incoming => _rxCtrl.stream;

  void _drainOne() {
    if (!_isOpen) return;
    final n = _bindings.read(_fd, _readBuf, _readBufSize);
    if (n <= 0) return;
    final bytes = _readBuf.asTypedList(n);
    try {
      // The kernel returns either a 16-byte classic frame or a 72-byte
      // CAN-FD frame on the same socket when CAN_RAW_FD_FRAMES is on.
      // Distinguish by the byte count: 16 → classic, 72 → FD.
      final frame = n == kCanFdFrameSize
          ? CanFrame.decodeFd(bytes)
          : CanFrame.decode(bytes);
      if (!_rxCtrl.isClosed) _rxCtrl.add(frame);
    } on Object catch (e, st) {
      if (!_rxCtrl.isClosed) _rxCtrl.addError(e, st);
    }
  }

  @override
  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    _pollTimer?.cancel();
    _pollTimer = null;
    if (_fd >= 0) {
      _bindings.closeFd(_fd);
      _fd = -1;
    }
    if (_isOpen) {
      malloc.free(_readBuf);
    }
    if (!_rxCtrl.isClosed) {
      await _rxCtrl.close();
    }
  }
}
