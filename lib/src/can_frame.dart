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

/// SocketCAN `struct canfd_frame` byte size — Linux include/uapi/linux/can.h.
/// `[canId(4), len(1), flags(1), __res0(1), __res1(1), data[64]]`.
const int socketCanFdFrameSize = 72;

/// CAN-FD flag bit positions inside the 1-byte `flags` field of
/// `struct canfd_frame` (Linux include/uapi/linux/can.h).
const int canFdFlagBrs = 0x01;
const int canFdFlagEsi = 0x02;
const int canFdFlagFdf = 0x04; // CAN-FD format indicator (some kernels)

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

  /// Payload data. Classic CAN: 0..8 bytes. CAN-FD: 0..64 bytes (mapped
  /// to DLC 9~15 per CiA DLC table).
  final Uint8List data;

  /// When non-null and this is an RTR frame, encoded on the wire in place of
  /// the data length code. For data frames this is ignored (data.length is
  /// used instead).
  final int? dlcHint;

  /// CAN-FD frame (`fd=true` enables 0..64 byte payloads + BRS/ESI flags).
  final bool fd;

  /// Bit Rate Switch — data phase uses faster bitrate (FD only).
  final bool brs;

  /// Error State Indicator — set by transmitter when in error_passive
  /// state (FD only, read-only on receive).
  final bool esi;

  CanFrame({
    required this.id,
    this.extended = false,
    this.rtr = false,
    this.isError = false,
    Uint8List? data,
    this.dlcHint,
    this.fd = false,
    this.brs = false,
    this.esi = false,
  }) : data = data ?? Uint8List(0);

  /// Build a frame and validate ID range + payload length.
  factory CanFrame.build({
    required int id,
    bool extended = false,
    bool rtr = false,
    bool isError = false,
    List<int> data = const [],
    int? dlcHint,
    bool fd = false,
    bool brs = false,
    bool esi = false,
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
    if (rtr && fd) {
      throw const CanFrameError('CAN-FD frames must not be RTR');
    }
    if (!fd && data.length > 8) {
      throw CanFrameError(
          'data length exceeds classic CAN max (8): ${data.length}');
    }
    if (fd) {
      if (!validFdDataLengths.contains(data.length)) {
        throw CanFrameError(
            'CAN-FD data length must be one of $validFdDataLengths: ${data.length}');
      }
    }
    if (brs && !fd) {
      throw const CanFrameError('BRS requires fd=true');
    }
    if (esi && !fd) {
      throw const CanFrameError('ESI requires fd=true');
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
      fd: fd,
      brs: brs,
      esi: esi,
    );
  }

  /// CAN-FD valid byte counts (DLC 0..15 mapped per CiA spec).
  static const List<int> validFdDataLengths = [
    0, 1, 2, 3, 4, 5, 6, 7, 8, 12, 16, 20, 24, 32, 48, 64,
  ];

  /// Convert CAN-FD DLC (4-bit) to byte length.
  static int fdDlcToLength(int dlc) {
    if (dlc < 0 || dlc > 15) {
      throw CanFrameError('CAN-FD DLC out of range: $dlc');
    }
    return validFdDataLengths[dlc];
  }

  /// Convert byte length to CAN-FD DLC (closest fit; throws on invalid
  /// length).
  static int fdLengthToDlc(int length) {
    final idx = validFdDataLengths.indexOf(length);
    if (idx < 0) {
      throw CanFrameError('not a valid CAN-FD payload length: $length');
    }
    return idx;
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

  /// Encode to the 72-byte SocketCAN `struct canfd_frame` layout.
  /// Throws when [fd] is `false` — callers should call [encode] for
  /// classic CAN.
  Uint8List encodeFd() {
    if (!fd) {
      throw const CanFrameError('encodeFd requires fd=true');
    }
    final bytes = Uint8List(socketCanFdFrameSize);
    final view = ByteData.sublistView(bytes);
    var canId = id;
    if (extended) canId |= canEffFlag;
    if (isError) canId |= canErrFlag;
    view.setUint32(0, canId, Endian.little);
    view.setUint8(4, data.length);
    var flags = 0;
    if (brs) flags |= canFdFlagBrs;
    if (esi) flags |= canFdFlagEsi;
    view.setUint8(5, flags);
    // bytes[6..7] are reserved (zero).
    for (var i = 0; i < data.length; i++) {
      bytes[8 + i] = data[i];
    }
    return bytes;
  }

  /// Decode a 72-byte SocketCAN `struct canfd_frame`.
  factory CanFrame.decodeFd(List<int> bytes) {
    if (bytes.length < socketCanFdFrameSize) {
      throw CanFrameError('CAN-FD frame too short: ${bytes.length}');
    }
    final view = ByteData.sublistView(Uint8List.fromList(bytes));
    final rawId = view.getUint32(0, Endian.little);
    final extended = (rawId & canEffFlag) != 0;
    final isError = (rawId & canErrFlag) != 0;
    final id = rawId & (extended ? canExtIdMask : canStdIdMask);
    final length = view.getUint8(4);
    if (!validFdDataLengths.contains(length)) {
      throw CanFrameError('invalid CAN-FD length: $length');
    }
    final flagBits = view.getUint8(5);
    final brs = (flagBits & canFdFlagBrs) != 0;
    final esi = (flagBits & canFdFlagEsi) != 0;
    final data = Uint8List.fromList(bytes.sublist(8, 8 + length));
    return CanFrame(
      id: id, extended: extended, isError: isError,
      data: data,
      fd: true,
      brs: brs,
      esi: esi,
    );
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

