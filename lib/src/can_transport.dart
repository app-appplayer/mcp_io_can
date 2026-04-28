/// CAN bus transport abstraction.
///
/// A transport moves [CanFrame]s between the adapter and a physical bus.
/// Production transports wrap SocketCAN (Linux), USB-CAN adapters, or
/// vendor SDKs via FFI; this package ships a loopback [InMemoryCanTransport]
/// for unit tests and simulation.
library;

import 'dart:async';

import 'can_frame.dart';

abstract class CanTransport {
  /// Open the transport (idempotent).
  Future<void> open();

  /// Transmit a frame. Completes when the frame is handed off to the bus.
  Future<void> send(CanFrame frame);

  /// Stream of received frames. Broadcast so multiple subscribers can
  /// consume the same bus traffic.
  Stream<CanFrame> get incoming;

  /// Close the transport.
  Future<void> close();
}

/// Loopback transport for tests. Frames sent via [send] are delivered on the
/// [incoming] stream either on the same instance (loopback) or paired with
/// another instance via [pairWith]. Incoming frames can also be injected
/// directly with [inject].
class InMemoryCanTransport implements CanTransport {
  final StreamController<CanFrame> _rxCtrl =
      StreamController<CanFrame>.broadcast();
  final List<CanFrame> sent = [];
  InMemoryCanTransport? _peer;
  bool _loopback;
  bool isOpen = false;
  bool isClosed = false;

  InMemoryCanTransport._(this._loopback);

  /// Default constructor produces a loopback (send-to-self) transport.
  factory InMemoryCanTransport.loopback() => InMemoryCanTransport._(true);

  /// Pair-mode constructor: [send] delivers to the peer's [incoming] stream.
  /// Callers must call [pairWith] to link the two instances before use.
  factory InMemoryCanTransport.paired() => InMemoryCanTransport._(false);

  /// Bi-directionally connect two peered transports.
  void pairWith(InMemoryCanTransport other) {
    _peer = other;
    other._peer = this;
  }

  @override
  Future<void> open() async {
    isOpen = true;
  }

  @override
  Future<void> send(CanFrame frame) async {
    if (isClosed) {
      throw StateError('can transport closed');
    }
    sent.add(frame);
    if (_loopback) {
      _rxCtrl.add(frame);
    } else {
      _peer?._deliver(frame);
    }
  }

  void _deliver(CanFrame frame) {
    if (isClosed) return;
    _rxCtrl.add(frame);
  }

  /// Inject a frame onto the incoming stream (simulated bus activity).
  void inject(CanFrame frame) {
    if (isClosed) return;
    _rxCtrl.add(frame);
  }

  @override
  Stream<CanFrame> get incoming => _rxCtrl.stream;

  @override
  Future<void> close() async {
    isClosed = true;
    if (!_rxCtrl.isClosed) {
      await _rxCtrl.close();
    }
  }
}
