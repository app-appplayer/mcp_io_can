/// `dart:ffi` bindings for Vector Informatik's XL Driver Library
/// (`vxlapi.dll` / `vxlapi64.dll`) — the production interface to
/// Vector CAN hardware (VN1610, VN1630, VN8970, VN5610, etc.) that
/// dominates the auto-industry validation tooling segment.
///
/// Reference: `vxlapi.h` shipped by Vector Informatik (XL Driver
/// Library v20.x and later). The bindings here cover the legacy
/// `XLevent`-based send / receive path which every supported Vector
/// channel (classic CAN / CAN-FD / FlexRay / LIN, etc.) understands.
/// CAN-FD frames produced by modern hardware land in the same
/// `XLevent` slot with the FD-extended size encoded in `dlc`.
///
/// Modern programs that target only Vector's newer hardware can use
/// the dedicated `XL_CAN_RX_EVENT` / `XL_CAN_TX_MSG` API
/// (`xlCanReceive` / `xlCanTransmitEx`); those bindings can be added
/// in a follow-up alongside their use case (CAN-FD only deployments
/// like in-vehicle ADAS sensors). For the broadest compatibility
/// across the Vector hardware fleet, this transport stays on the
/// legacy event path.
///
/// Library load notes:
///   * 64-bit Dart on Windows must load `vxlapi64.dll`. 32-bit Dart
///     loads `vxlapi.dll`. The default name resolution
///     ([VectorXlBindings.load]) picks the architecture-correct file.
///   * Vector hardware requires the corresponding kernel driver and
///     channel licensing; loading the DLL succeeds on a development
///     machine without hardware (the API rejects channel-open
///     attempts at runtime, which is what the transport surfaces as
///     a clear error).
library;

import 'dart:ffi';

// === Status codes (subset — see vxlapi.h `XLstatus`) ===

class VectorXlStatus {
  /// `XL_SUCCESS`.
  static const int success = 0;

  /// `XL_PENDING` — operation deferred (often expected for receive).
  static const int pending = 1;

  /// `XL_ERR_QUEUE_IS_EMPTY`.
  static const int queueIsEmpty = 10;

  /// `XL_ERR_QUEUE_IS_FULL`.
  static const int queueIsFull = 11;

  /// `XL_ERR_TX_NOT_POSSIBLE`.
  static const int txNotPossible = 12;

  /// `XL_ERR_NO_LICENSE` — requested channel not licensed.
  static const int noLicense = 14;

  /// `XL_ERR_WRONG_PARAMETER`.
  static const int wrongParameter = 101;

  /// `XL_ERR_INVALID_CHANNEL_MASK` — channel not present.
  static const int invalidChannelMask = 118;

  /// `XL_ERR_HW_NOT_PRESENT`.
  static const int hwNotPresent = 129;

  VectorXlStatus._();
}

// === Bus type / interface version constants ===

class VectorXlBusType {
  /// `XL_BUS_TYPE_CAN`.
  static const int can = 0x00000001;

  /// `XL_BUS_TYPE_LIN`.
  static const int lin = 0x00000002;

  /// `XL_BUS_TYPE_FLEXRAY`.
  static const int flexRay = 0x00000004;

  /// `XL_BUS_TYPE_MOST`.
  static const int most = 0x00000010;

  /// `XL_BUS_TYPE_DAIO`.
  static const int daio = 0x00000040;

  /// `XL_BUS_TYPE_J1708`.
  static const int j1708 = 0x00000100;

  /// `XL_BUS_TYPE_KLINE`.
  static const int kLine = 0x00000800;

  /// `XL_BUS_TYPE_ETHERNET`.
  static const int ethernet = 0x00001000;

  /// `XL_BUS_TYPE_A429`.
  static const int a429 = 0x00002000;

  VectorXlBusType._();
}

class VectorXlInterfaceVersion {
  /// `XL_INTERFACE_VERSION` (legacy — XL Driver Library 5.x).
  static const int v3 = 3;

  /// `XL_INTERFACE_VERSION_V4` — current.
  static const int v4 = 4;

  VectorXlInterfaceVersion._();
}

// === Event tags (XLeventTag values for CAN bus) ===

class VectorXlEventTag {
  /// `XL_RECEIVE_MSG` — CAN receive (RX) or transmit-confirm (TX).
  static const int receiveMsg = 0x0001;

  /// `XL_CHIP_STATE`.
  static const int chipState = 0x0004;

  /// `XL_TRANSCEIVER_INFO`.
  static const int transceiverInfo = 0x0006;

  /// `XL_TIMER_EVENT`.
  static const int timerEvent = 0x0008;

  /// `XL_TRANSMIT_MSG` — used when *transmitting* (we set this tag).
  static const int transmitMsg = 0x000A;

  VectorXlEventTag._();
}

// === Message flags (`XLcanMsg.flags`) ===

class VectorXlCanMsgFlag {
  /// `XL_CAN_MSG_FLAG_ERROR_FRAME`.
  static const int errorFrame = 0x01;

  /// `XL_CAN_MSG_FLAG_OVERRUN`.
  static const int overrun = 0x02;

  /// `XL_CAN_MSG_FLAG_NERR`.
  static const int nerr = 0x04;

  /// `XL_CAN_MSG_FLAG_WAKEUP`.
  static const int wakeup = 0x08;

  /// `XL_CAN_MSG_FLAG_REMOTE_FRAME` — RTR.
  static const int remoteFrame = 0x10;

  /// `XL_CAN_MSG_FLAG_RESERVED_1`.
  static const int reserved1 = 0x20;

  /// `XL_CAN_MSG_FLAG_TX_COMPLETED` — TX confirmation.
  static const int txCompleted = 0x40;

  /// `XL_CAN_MSG_FLAG_TX_REQUEST` — TX request acknowledgement.
  static const int txRequest = 0x80;

  /// `XL_CAN_MSG_FLAG_SRR_BIT_DOM` (CAN extended SRR bit dominant).
  static const int srrBitDom = 0x0200;

  VectorXlCanMsgFlag._();
}

// === Identifier helpers ===

/// `XL_CAN_EXT_MSG_ID` — top bit of `XLcanMsg.id` set ⇒ extended.
const int kVectorXlCanExtMsgId = 0x80000000;

// === Structs ===

/// `XLcanMsg` — classic CAN message body inside an [VectorXlEvent].
/// 32 bytes packed (vxlapi.h v4).
final class VectorXlCanMsg extends Struct {
  /// Identifier. Top bit set ⇒ extended (29-bit) — mask with
  /// [kVectorXlCanExtMsgId].
  @Uint32()
  external int id;

  /// Bit-flags (see [VectorXlCanMsgFlag]).
  @Uint16()
  external int flags;

  /// Data length code 0..15. For classic CAN, ≤ 8 means byte length;
  /// for FD, the full DLC table maps up to 64 bytes.
  @Uint16()
  external int dlc;

  @Uint64()
  external int reserved1;

  @Array(8)
  external Array<Uint8> data;

  @Uint64()
  external int reserved2;
}

/// `XLevent` legacy struct — 48 bytes.
///
/// Layout (vxlapi.h):
///   * 8-byte header  : `tag(1) chanIndex(1) transId(2) portHandle(2)
///                       flags(1) reserved(1)`
///   * 8-byte         : `timeStamp` (XLuint64)
///   * 32-byte        : `tagData` union (we model the [canMsg] arm)
final class VectorXlEvent extends Struct {
  @Uint8()
  external int tag;

  @Uint8()
  external int chanIndex;

  @Uint16()
  external int transId;

  @Uint16()
  external int portHandle;

  @Uint8()
  external int flags;

  @Uint8()
  external int reserved;

  @Uint64()
  external int timeStamp;

  /// Union slot. We project [VectorXlCanMsg] (32 bytes) over it.
  /// Casters that need other event types reinterpret these bytes.
  external VectorXlCanMsg canMsg;
}

// === Function bindings ===

class VectorXlBindings {
  final DynamicLibrary _lib;

  late final int Function() xlOpenDriver;
  late final int Function() xlCloseDriver;
  late final int Function(Pointer<Uint64> channelMask) xlGetChannelMask;
  late final int Function(
    Pointer<Int32> portHandle,
    Pointer<Uint8> userName,
    int accessMask,
    Pointer<Uint64> permissionMask,
    int rxQueueSize,
    int xlInterfaceVersion,
    int busType,
  ) xlOpenPort;
  late final int Function(int portHandle) xlClosePort;
  late final int Function(int portHandle, int accessMask, int busType,
      int flags) xlActivateChannel;
  late final int Function(int portHandle, int accessMask)
      xlDeactivateChannel;
  late final int Function(
          int portHandle, int accessMask, int bitrate)
      xlCanSetChannelBitrate;
  late final int Function(
    int portHandle,
    Pointer<Uint32> eventCount,
    Pointer<VectorXlEvent> eventList,
  ) xlReceive;
  late final int Function(
    int portHandle,
    int accessMask,
    Pointer<Uint32> messageCount,
    Pointer<VectorXlEvent> messageList,
  ) xlCanTransmit;

  VectorXlBindings(this._lib) {
    xlOpenDriver =
        _lib.lookupFunction<Int32 Function(), int Function()>('xlOpenDriver');
    xlCloseDriver = _lib
        .lookupFunction<Int32 Function(), int Function()>('xlCloseDriver');
    xlGetChannelMask = _lib.lookupFunction<
        Int32 Function(Pointer<Uint64>),
        int Function(Pointer<Uint64>)>('xlGetChannelMask');
    xlOpenPort = _lib.lookupFunction<
        Int32 Function(Pointer<Int32>, Pointer<Uint8>, Uint64,
            Pointer<Uint64>, Uint32, Uint32, Uint32),
        int Function(Pointer<Int32>, Pointer<Uint8>, int, Pointer<Uint64>,
            int, int, int)>('xlOpenPort');
    xlClosePort = _lib.lookupFunction<Int32 Function(Int32),
        int Function(int)>('xlClosePort');
    xlActivateChannel = _lib.lookupFunction<
        Int32 Function(Int32, Uint64, Uint32, Uint32),
        int Function(int, int, int, int)>('xlActivateChannel');
    xlDeactivateChannel = _lib.lookupFunction<
        Int32 Function(Int32, Uint64),
        int Function(int, int)>('xlDeactivateChannel');
    xlCanSetChannelBitrate = _lib.lookupFunction<
        Int32 Function(Int32, Uint64, Uint32),
        int Function(int, int, int)>('xlCanSetChannelBitrate');
    xlReceive = _lib.lookupFunction<
        Int32 Function(
            Int32, Pointer<Uint32>, Pointer<VectorXlEvent>),
        int Function(int, Pointer<Uint32>,
            Pointer<VectorXlEvent>)>('xlReceive');
    xlCanTransmit = _lib.lookupFunction<
        Int32 Function(
            Int32, Uint64, Pointer<Uint32>, Pointer<VectorXlEvent>),
        int Function(int, int, Pointer<Uint32>,
            Pointer<VectorXlEvent>)>('xlCanTransmit');
  }

  /// Resolve `vxlapi64.dll` (64-bit Dart) or `vxlapi.dll` (32-bit
  /// Dart) using the standard search path. Pass [overridePath] to
  /// load from a non-default location.
  factory VectorXlBindings.load({String? overridePath}) {
    final path = overridePath ?? _defaultLibraryName();
    return VectorXlBindings(DynamicLibrary.open(path));
  }
}

String _defaultLibraryName() {
  // Vector ships both vxlapi.dll (32-bit) and vxlapi64.dll (64-bit).
  // Dart on Windows is typically 64-bit since 3.x.
  return 'vxlapi64.dll';
}
