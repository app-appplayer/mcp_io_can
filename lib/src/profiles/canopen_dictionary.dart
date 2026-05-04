/// CANopen object-dictionary helpers (CiA-301 + selected device
/// profiles).
///
/// The CANopen object dictionary is a 16-bit `index` + 8-bit `subIndex`
/// address space. Standard entries (Communication Profile, CiA-301)
/// occupy `0x1000..0x1FFF`; Device Profile entries (CiA-401/402/...)
/// occupy `0x6000..0x9FFF`; Manufacturer-specific entries
/// `0x2000..0x5FFF`.
///
/// This module ships:
///   - constants for the most-used CiA-301 objects (Device Type, Error
///     Register, Heartbeat producer time, etc.)
///   - a `CanOpenObject` value type that bundles index + subIndex +
///     a human-readable name and access intent
///   - dictionaries for the most common device profiles
library;

/// Access intent flag for an object-dictionary entry.
enum CanOpenAccess { ro, wo, rw, rww, rwr }

/// Standard data types per CiA-301 §7.4.7.1.
enum CanOpenDataType {
  boolean(0x0001),
  int8(0x0002),
  int16(0x0003),
  int32(0x0004),
  uint8(0x0005),
  uint16(0x0006),
  uint32(0x0007),
  real32(0x0008),
  visibleString(0x0009),
  octetString(0x000A),
  domain(0x000F),
  int64(0x0015),
  uint64(0x001B),
  real64(0x0011);

  const CanOpenDataType(this.id);
  final int id;
}

class CanOpenObject {
  final int index;
  final int subIndex;
  final String name;
  final CanOpenAccess access;
  final CanOpenDataType? dataType;

  const CanOpenObject({
    required this.index,
    required this.subIndex,
    required this.name,
    required this.access,
    this.dataType,
  });

  /// `0x1018sub0` → string form.
  String toStandardString() {
    final ix = index.toRadixString(16).padLeft(4, '0').toUpperCase();
    final sub = subIndex.toRadixString(16).padLeft(2, '0').toUpperCase();
    return '0x$ix:$sub';
  }
}

/// CiA-301 Communication Profile constants (§7.5).
class CiA301 {
  CiA301._();

  /// Device type — `(profile << 16) | additionalInfo`.
  static const deviceType = CanOpenObject(
    index: 0x1000, subIndex: 0,
    name: 'Device Type',
    access: CanOpenAccess.ro,
    dataType: CanOpenDataType.uint32,
  );

  /// Error Register (DS-301 §7.5.2.2). Bit 0 = generic error, bit 1 =
  /// current, bit 2 = voltage, bit 3 = temperature, ...
  static const errorRegister = CanOpenObject(
    index: 0x1001, subIndex: 0,
    name: 'Error Register',
    access: CanOpenAccess.ro,
    dataType: CanOpenDataType.uint8,
  );

  /// Manufacturer Status Register (32-bit).
  static const manufacturerStatusRegister = CanOpenObject(
    index: 0x1002, subIndex: 0,
    name: 'Manufacturer Status Register',
    access: CanOpenAccess.ro,
    dataType: CanOpenDataType.uint32,
  );

  /// Predefined error field (subindex 0 = error count, 1..N = entries).
  static const predefinedErrorFieldCount = CanOpenObject(
    index: 0x1003, subIndex: 0,
    name: 'Predefined Error Field — count',
    access: CanOpenAccess.rw,
    dataType: CanOpenDataType.uint8,
  );

  /// Heartbeat producer time (ms). 0 = disabled.
  static const heartbeatProducerTime = CanOpenObject(
    index: 0x1017, subIndex: 0,
    name: 'Producer Heartbeat Time',
    access: CanOpenAccess.rw,
    dataType: CanOpenDataType.uint16,
  );

  /// Identity object (subIndex 0 = number of entries; 1 = vendor id;
  /// 2 = product code; 3 = revision; 4 = serial number).
  static CanOpenObject identityVendorId = const CanOpenObject(
    index: 0x1018, subIndex: 1,
    name: 'Identity — Vendor ID',
    access: CanOpenAccess.ro,
    dataType: CanOpenDataType.uint32,
  );

  static const identityProductCode = CanOpenObject(
    index: 0x1018, subIndex: 2,
    name: 'Identity — Product Code',
    access: CanOpenAccess.ro,
    dataType: CanOpenDataType.uint32,
  );

  static const identityRevisionNumber = CanOpenObject(
    index: 0x1018, subIndex: 3,
    name: 'Identity — Revision',
    access: CanOpenAccess.ro,
    dataType: CanOpenDataType.uint32,
  );

  static const identitySerialNumber = CanOpenObject(
    index: 0x1018, subIndex: 4,
    name: 'Identity — Serial Number',
    access: CanOpenAccess.ro,
    dataType: CanOpenDataType.uint32,
  );

  /// Receive PDO communication parameters (range 0x1400..0x15FF —
  /// helper to compute the index for PDO #n, n = 1..512).
  static int rxPdoCommParam(int pdoNumber) {
    if (pdoNumber < 1 || pdoNumber > 512) {
      throw ArgumentError.value(pdoNumber, 'pdoNumber', '1..512');
    }
    return 0x1400 + pdoNumber - 1;
  }

  /// Transmit PDO communication parameters (0x1800..0x19FF).
  static int txPdoCommParam(int pdoNumber) {
    if (pdoNumber < 1 || pdoNumber > 512) {
      throw ArgumentError.value(pdoNumber, 'pdoNumber', '1..512');
    }
    return 0x1800 + pdoNumber - 1;
  }
}

/// CiA-401 Generic I/O device profile (§3.2 — Digital and Analog I/O
/// modules). Subset focused on the most-queried entries.
class CiA401 {
  CiA401._();

  /// 8-bit digital input array — read-only.
  static const readDigitalInput8Bit = CanOpenObject(
    index: 0x6000, subIndex: 0,
    name: 'Digital Input 8-bit count',
    access: CanOpenAccess.ro,
    dataType: CanOpenDataType.uint8,
  );

  /// 8-bit digital output array.
  static const writeDigitalOutput8Bit = CanOpenObject(
    index: 0x6200, subIndex: 0,
    name: 'Digital Output 8-bit count',
    access: CanOpenAccess.rw,
    dataType: CanOpenDataType.uint8,
  );

  /// 16-bit analog inputs (SDO subscript = channel #, e.g. 0x6401:01
  /// = analog input 1).
  static const readAnalogInput16Bit = CanOpenObject(
    index: 0x6401, subIndex: 0,
    name: 'Analog Input 16-bit count',
    access: CanOpenAccess.ro,
    dataType: CanOpenDataType.uint8,
  );

  /// 16-bit analog outputs (subindex = channel).
  static const writeAnalogOutput16Bit = CanOpenObject(
    index: 0x6411, subIndex: 0,
    name: 'Analog Output 16-bit count',
    access: CanOpenAccess.rw,
    dataType: CanOpenDataType.uint8,
  );
}

/// CiA-402 Drives and Motion Control profile — subset of the most
/// commonly accessed objects on servo drives.
class CiA402 {
  CiA402._();

  /// Controlword — 16-bit bitmap commanding state machine transitions
  /// (Switch on, Disable voltage, Quick stop, Enable operation, ...).
  static const controlword = CanOpenObject(
    index: 0x6040, subIndex: 0,
    name: 'Controlword',
    access: CanOpenAccess.rw,
    dataType: CanOpenDataType.uint16,
  );

  /// Statusword — 16-bit bitmap reporting the drive state.
  static const statusword = CanOpenObject(
    index: 0x6041, subIndex: 0,
    name: 'Statusword',
    access: CanOpenAccess.ro,
    dataType: CanOpenDataType.uint16,
  );

  /// Modes of operation (Profile Position, Velocity, Torque, Homing,
  /// Cyclic Sync Position, ...).
  static const modesOfOperation = CanOpenObject(
    index: 0x6060, subIndex: 0,
    name: 'Modes of Operation',
    access: CanOpenAccess.rw,
    dataType: CanOpenDataType.int8,
  );

  /// Modes of operation display (server-actual mode).
  static const modesOfOperationDisplay = CanOpenObject(
    index: 0x6061, subIndex: 0,
    name: 'Modes of Operation Display',
    access: CanOpenAccess.ro,
    dataType: CanOpenDataType.int8,
  );

  /// Position actual value (encoder counts, internal units).
  static const positionActualValue = CanOpenObject(
    index: 0x6064, subIndex: 0,
    name: 'Position Actual Value',
    access: CanOpenAccess.ro,
    dataType: CanOpenDataType.int32,
  );

  /// Target position (Profile Position mode, Cyclic Sync Position).
  static const targetPosition = CanOpenObject(
    index: 0x607A, subIndex: 0,
    name: 'Target Position',
    access: CanOpenAccess.rw,
    dataType: CanOpenDataType.int32,
  );

  /// Target velocity (Profile Velocity mode).
  static const targetVelocity = CanOpenObject(
    index: 0x60FF, subIndex: 0,
    name: 'Target Velocity',
    access: CanOpenAccess.rw,
    dataType: CanOpenDataType.int32,
  );

  /// Velocity actual value.
  static const velocityActualValue = CanOpenObject(
    index: 0x606C, subIndex: 0,
    name: 'Velocity Actual Value',
    access: CanOpenAccess.ro,
    dataType: CanOpenDataType.int32,
  );

  /// Target torque in per-mille of rated torque.
  static const targetTorque = CanOpenObject(
    index: 0x6071, subIndex: 0,
    name: 'Target Torque',
    access: CanOpenAccess.rw,
    dataType: CanOpenDataType.int16,
  );

  /// Torque actual value (per-mille of rated torque).
  static const torqueActualValue = CanOpenObject(
    index: 0x6077, subIndex: 0,
    name: 'Torque Actual Value',
    access: CanOpenAccess.ro,
    dataType: CanOpenDataType.int16,
  );
}
