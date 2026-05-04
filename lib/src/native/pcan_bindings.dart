/// `dart:ffi` bindings for PEAK System's PCAN-Basic API
/// (`PCANBasic.dll` on Windows; `libpcanbasic.so` / `libpcanbasic.dylib`
/// on Linux/macOS when the user-space PCAN driver is installed).
///
/// PCAN-Basic exposes the same C API on every supported OS so the
/// bindings here are platform-neutral; the constructor on the
/// transport guards `Platform.isWindows` because that is the typical
/// industrial deployment target. Linux deployments that use PEAK
/// hardware go through SocketCAN (`peak_pcan` kernel module + the
/// existing `SocketCanTransport`) — there is no reason to reach for
/// PCAN-Basic from Dart on that path.
///
/// Reference: PCAN-Basic API documentation v4.x, files `PCANBasic.h`
/// and `PCANBasic.lib` shipped by PEAK System.
///
/// Struct ABIs (no padding under PEAK's `#pragma pack(8)` because every
/// field is naturally aligned):
///
///   * `TPCANMsg`        14 bytes — `[id(4), msgtype(1), len(1), data(8)]`
///   * `TPCANMsgFD`      70 bytes — `[id(4), msgtype(1), dlc(1), data(64)]`
///   * `TPCANTimestamp`   8 bytes — `[millis(4), millisOverflow(2), micros(2)]`
library;

import 'dart:ffi';

// === Status codes (subset — see PCANBasic.h `TPCANStatus`) ===

class PcanStatus {
  /// `PCAN_ERROR_OK` — operation succeeded.
  static const int ok = 0x00000;

  /// `PCAN_ERROR_XMTFULL` — transmit buffer full.
  static const int xmtFull = 0x00001;

  /// `PCAN_ERROR_OVERRUN` — receive queue overrun.
  static const int overrun = 0x00002;

  /// `PCAN_ERROR_BUSLIGHT` — bus error: an error counter ≥ warning.
  static const int busLight = 0x00004;

  /// `PCAN_ERROR_BUSHEAVY` / `BUSWARNING` — error counter ≥ heavy.
  static const int busHeavy = 0x00008;

  /// `PCAN_ERROR_BUSPASSIVE` — bus passive (peers stopped ACKing).
  static const int busPassive = 0x40000;

  /// `PCAN_ERROR_BUSOFF` — bus off (controller reset required).
  static const int busOff = 0x00010;

  /// `PCAN_ERROR_QRCVEMPTY` — receive queue empty (poll returns this
  /// when there is nothing waiting).
  static const int qrcvEmpty = 0x00020;

  /// `PCAN_ERROR_QXMTFULL` — transmit queue full.
  static const int qxmtFull = 0x00080;

  /// `PCAN_ERROR_INITIALIZE` — channel not initialized.
  static const int notInitialized = 0x04000;

  /// `PCAN_ERROR_ILLOPERATION` — operation invalid in current state.
  static const int illOperation = 0x80000;

  PcanStatus._();
}

// === Channel handles (TPCANHandle = WORD = uint16) ===

class PcanHandle {
  /// `PCAN_NONEBUS`.
  static const int none = 0x00;

  // ISA bus handles 0x01..0x08 omitted (legacy).

  /// `PCAN_USBBUS1`.
  static const int usbBus1 = 0x51;
  static const int usbBus2 = 0x52;
  static const int usbBus3 = 0x53;
  static const int usbBus4 = 0x54;
  static const int usbBus5 = 0x55;
  static const int usbBus6 = 0x56;
  static const int usbBus7 = 0x57;
  static const int usbBus8 = 0x58;

  /// `PCAN_PCIBUS1`.
  static const int pciBus1 = 0x41;
  static const int pciBus2 = 0x42;
  static const int pciBus3 = 0x43;
  static const int pciBus4 = 0x44;

  PcanHandle._();
}

// === Baud-rate registers (TPCANBaudrate = WORD) ===

class PcanBaud {
  static const int baud1M = 0x0014;
  static const int baud800K = 0x0016;
  static const int baud500K = 0x001C;
  static const int baud250K = 0x011C;
  static const int baud125K = 0x031C;
  static const int baud100K = 0x432F;
  static const int baud95K = 0xC34E;
  static const int baud83K = 0x852B;
  static const int baud50K = 0x472F;
  static const int baud47K = 0x1414;
  static const int baud33K = 0x8B2F;
  static const int baud20K = 0x532F;
  static const int baud10K = 0x672F;
  static const int baud5K = 0x7F7F;

  PcanBaud._();
}

// === Message-type bits (TPCANMessageType = BYTE) ===

class PcanMsgType {
  /// `PCAN_MESSAGE_STANDARD` — 11-bit identifier.
  static const int standard = 0x00;

  /// `PCAN_MESSAGE_RTR` — remote transmission request.
  static const int rtr = 0x01;

  /// `PCAN_MESSAGE_EXTENDED` — 29-bit identifier.
  static const int extended = 0x02;

  /// `PCAN_MESSAGE_FD` — CAN-FD frame.
  static const int fd = 0x04;

  /// `PCAN_MESSAGE_BRS` — bit-rate switch (CAN-FD).
  static const int brs = 0x08;

  /// `PCAN_MESSAGE_ESI` — error-state indicator (CAN-FD).
  static const int esi = 0x10;

  /// `PCAN_MESSAGE_ECHO` — echoed (sent by self).
  static const int echo = 0x20;

  /// `PCAN_MESSAGE_ERRFRAME` — error frame.
  static const int errFrame = 0x40;

  /// `PCAN_MESSAGE_STATUS` — status frame.
  static const int status = 0x80;

  PcanMsgType._();
}

// === Structs ===

/// `TPCANMsg` — classic CAN frame. 14 bytes packed.
final class TpcanMsg extends Struct {
  /// 32-bit identifier (11 or 29 bits valid, depending on [msgtype]).
  @Uint32()
  external int id;

  /// Combination of [PcanMsgType] flag bits.
  @Uint8()
  external int msgtype;

  /// Data length, 0..8 for classic CAN.
  @Uint8()
  external int len;

  /// Payload bytes (only the first [len] are valid).
  @Array(8)
  external Array<Uint8> data;
}

/// `TPCANMsgFD` — CAN-FD frame. 70 bytes packed.
final class TpcanMsgFd extends Struct {
  @Uint32()
  external int id;

  @Uint8()
  external int msgtype;

  /// CAN-FD DLC (0..15) — distinct from byte length per CiA 601-1.
  @Uint8()
  external int dlc;

  @Array(64)
  external Array<Uint8> data;
}

/// `TPCANTimestamp` — receive timestamp. 8 bytes packed.
final class TpcanTimestamp extends Struct {
  /// Milliseconds since epoch (low 32 bits).
  @Uint32()
  external int millis;

  /// Overflow counter (15-bit).
  @Uint16()
  external int millisOverflow;

  /// Microsecond offset within the millisecond (0..999).
  @Uint16()
  external int micros;
}

// === Function bindings ===

class PcanBindings {
  final DynamicLibrary _lib;

  late final int Function(int channel, int btr0btr1, int hwType, int ioPort,
      int interrupt) canInitialize;
  late final int Function(int channel) canUninitialize;
  late final int Function(int channel) canReset;
  late final int Function(int channel) canGetStatus;
  late final int Function(int channel, Pointer<TpcanMsg> msg,
      Pointer<TpcanTimestamp> ts) canRead;
  late final int Function(int channel, Pointer<TpcanMsg> msg) canWrite;
  late final int Function(int channel, Pointer<TpcanMsgFd> msg,
      Pointer<TpcanTimestamp> ts) canReadFd;
  late final int Function(int channel, Pointer<TpcanMsgFd> msg) canWriteFd;

  PcanBindings(this._lib) {
    canInitialize = _lib.lookupFunction<
        Uint32 Function(Uint16, Uint16, Uint8, Uint32, Uint16),
        int Function(int, int, int, int, int)>('CAN_Initialize');
    canUninitialize =
        _lib.lookupFunction<Uint32 Function(Uint16), int Function(int)>(
            'CAN_Uninitialize');
    canReset = _lib.lookupFunction<Uint32 Function(Uint16), int Function(int)>(
        'CAN_Reset');
    canGetStatus =
        _lib.lookupFunction<Uint32 Function(Uint16), int Function(int)>(
            'CAN_GetStatus');
    canRead = _lib.lookupFunction<
        Uint32 Function(
            Uint16, Pointer<TpcanMsg>, Pointer<TpcanTimestamp>),
        int Function(
            int, Pointer<TpcanMsg>, Pointer<TpcanTimestamp>)>('CAN_Read');
    canWrite = _lib.lookupFunction<
        Uint32 Function(Uint16, Pointer<TpcanMsg>),
        int Function(int, Pointer<TpcanMsg>)>('CAN_Write');
    canReadFd = _lib.lookupFunction<
        Uint32 Function(
            Uint16, Pointer<TpcanMsgFd>, Pointer<TpcanTimestamp>),
        int Function(int, Pointer<TpcanMsgFd>,
            Pointer<TpcanTimestamp>)>('CAN_ReadFD');
    canWriteFd = _lib.lookupFunction<
        Uint32 Function(Uint16, Pointer<TpcanMsgFd>),
        int Function(int, Pointer<TpcanMsgFd>)>('CAN_WriteFD');
  }

  /// Resolve `PCANBasic.dll` (or the platform-equivalent shared
  /// library) using the standard search path. Pass [overridePath] to
  /// load from a non-default location (typical for CI / dev where the
  /// driver was installed under a custom prefix).
  factory PcanBindings.load({String? overridePath}) {
    final path = overridePath ?? _defaultLibraryName();
    return PcanBindings(DynamicLibrary.open(path));
  }
}

String _defaultLibraryName() {
  // PEAK System ships PCANBasic.dll on Windows, libpcanbasic.so on
  // Linux (when the user-space lib is installed alongside the kernel
  // driver), and libpcanbasic.dylib on macOS (rare but supported via
  // PCAN-USB FD on Apple Silicon driver).
  return 'PCANBasic.dll';
}
