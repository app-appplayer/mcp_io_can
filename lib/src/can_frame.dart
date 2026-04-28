/// CAN frame model + SocketCAN wire-format codec.
///
/// Uses the Linux SocketCAN `struct can_frame` binary layout:
///   offset 0..3 : can_id (little-endian u32), with flags in the top bits:
///                 - 0x80000000  EFF_FLAG  (extended 29-bit identifier)
///                 - 0x40000000  RTR_FLAG  (remote transmission request)
///                 - 0x20000000  ERR_FLAG  (error frame)
///                 - 0x1FFFFFFF  effective mask for extended id
///                 - 0x000007FF  mask for 11-bit standard id
///   offset 4    : can_dlc (data length 0..8 for classic CAN)
///   offset 5..7 : padding (zero)
///   offset 8..15: data bytes (trailing bytes are zero when dlc < 8)
library;

import 'dart:typed_data';

// Flag constants in the can_id field (SocketCAN).
const int canEffFlag = 0x80000000;
const int canRtrFlag = 0x40000000;
const int canErrFlag = 0x20000000;
const int canExtIdMask = 0x1FFFFFFF;
const int canStdIdMask = 0x000007FF;

/// Size of a SocketCAN classic frame on the wire.
const int socketCanFrameSize = 16;

class CanFrameError implements Exception {
  final String message;
  const CanFrameError(this.message);
  @override
  String toString() => 'CanFrameError: $message';
}

class CanFrame {
  /// Identifier without flag bits (0..0x7FF for std, 0..0x1FFFFFFF for ext).
  final int id;

  /// Extended 29-bit identifier when true; 11-bit standard otherwise.
  final bool extended;

  /// Remote Transmission Request (no data payload is sent).
  final bool rtr;

  /// Error frame marker (rare; emitted by controllers on bus-off, etc).
  final bool isError;

  /// Payload data, 0..8 bytes for classic CAN. For RTR frames this must be
  /// empty; the wire format reserves the dlc field to advertise the
  /// expected response length, which the caller can encode via [dlcHint].
  final Uint8List data;

  /// When non-null and this is an RTR frame, encoded on the wire in place of
  /// the data length code. For data frames this is ignored (data.length is
  /// used instead).
  final int? dlcHint;

  CanFrame({
    required this.id,
    this.extended = false,
    this.rtr = false,
    this.isError = false,
    Uint8List? data,
    this.dlcHint,
  }) : data = data ?? Uint8List(0);

  /// Build a frame and validate ID range + payload length.
  factory CanFrame.build({
    required int id,
    bool extended = false,
    bool rtr = false,
    bool isError = false,
    List<int> data = const [],
    int? dlcHint,
  }) {
    if (id < 0) {
      throw CanFrameError('id must be non-negative: $id');
    }
    if (extended && id > canExtIdMask) {
      throw CanFrameError('extended id out of range: $id');
    }
    if (!extended && id > canStdIdMask) {
      throw CanFrameError('standard id out of range: $id');
    }
    if (rtr && data.isNotEmpty) {
      throw const CanFrameError('RTR frame must carry no data');
    }
    if (data.length > 8) {
      throw CanFrameError('data length exceeds classic CAN max (8): ${data.length}');
    }
    if (dlcHint != null && (dlcHint < 0 || dlcHint > 8)) {
      throw CanFrameError('dlcHint out of range: $dlcHint');
    }
    return CanFrame(
      id: id,
      extended: extended,
      rtr: rtr,
      isError: isError,
      data: Uint8List.fromList(data),
      dlcHint: dlcHint,
    );
  }

  /// Encode to the 16-byte SocketCAN classic frame layout.
  Uint8List encode() {
    final bytes = Uint8List(socketCanFrameSize);
    final view = ByteData.sublistView(bytes);
    var canId = id;
    if (extended) canId |= canEffFlag;
    if (rtr) canId |= canRtrFlag;
    if (isError) canId |= canErrFlag;
    view.setUint32(0, canId, Endian.little);
    final dlc = rtr ? (dlcHint ?? 0) : data.length;
    view.setUint8(4, dlc);
    // pad[5..7] already zero.
    for (var i = 0; i < data.length; i++) {
      bytes[8 + i] = data[i];
    }
    return bytes;
  }

  /// Decode a 16-byte SocketCAN classic frame.
  factory CanFrame.decode(List<int> bytes) {
    if (bytes.length < socketCanFrameSize) {
      throw CanFrameError('frame too short: ${bytes.length}');
    }
    final view = ByteData.sublistView(Uint8List.fromList(bytes));
    final rawId = view.getUint32(0, Endian.little);
    final extended = (rawId & canEffFlag) != 0;
    final rtr = (rawId & canRtrFlag) != 0;
    final isError = (rawId & canErrFlag) != 0;
    final id = rawId & (extended ? canExtIdMask : canStdIdMask);
    final dlc = view.getUint8(4);
    if (dlc > 8) {
      throw CanFrameError('invalid classic CAN dlc: $dlc');
    }
    final data = rtr
        ? Uint8List(0)
        : Uint8List.fromList(bytes.sublist(8, 8 + dlc));
    return CanFrame(
      id: id, extended: extended, rtr: rtr, isError: isError,
      data: data,
      dlcHint: rtr ? dlc : null,
    );
  }

  @override
  String toString() {
    final idStr = extended
        ? '0x${id.toRadixString(16).padLeft(8, '0')} (ext)'
        : '0x${id.toRadixString(16).padLeft(3, '0')}';
    if (rtr) return 'CanFrame(RTR id=$idStr dlc=${dlcHint ?? 0})';
    if (isError) return 'CanFrame(ERR id=$idStr)';
    return 'CanFrame(id=$idStr data=$data)';
  }
}

