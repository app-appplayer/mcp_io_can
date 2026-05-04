/// SAE J1939 Parameter Group Number (PGN) dictionary.
///
/// J1939 (heavy-duty vehicle CAN protocol) names every broadcast
/// message by an 18-bit Parameter Group Number that combines the
/// PDU Format byte (PF) and PDU Specific byte (PS). PGNs in the
/// PDU2 range (PF >= 240) are broadcast; PDU1 PGNs (PF < 240) are
/// peer-to-peer and the PS field carries the destination address.
///
/// This dictionary covers the most commonly accessed engine,
/// transmission, vehicle, and diagnostic PGNs from J1939-71 (the
/// vehicle application layer). It is **not** complete — the full
/// SAE J1939-71 specification lists hundreds of PGNs. New PGNs
/// can be added by integrators with `J1939Pgn(pgn: 0x..., name: ...)`.
library;

class J1939Pgn {
  /// 18-bit PGN number — combine of (DP << 16) | (PF << 8) | PS where
  /// PS is 0 for PDU2 (broadcast) PGNs.
  final int pgn;

  /// Human-readable acronym used in the J1939-71 spec
  /// (e.g. "EEC1" — Electronic Engine Controller 1).
  final String acronym;

  final String description;

  /// Default repetition rate in milliseconds (0 if event-driven).
  final int defaultRateMs;

  const J1939Pgn({
    required this.pgn,
    required this.acronym,
    required this.description,
    this.defaultRateMs = 0,
  });

  /// PDU Format byte (high byte of the PGN below the data page bit).
  int get pf => (pgn >> 8) & 0xFF;

  /// PDU Specific byte. For PDU1 PGNs (pf < 240) this is the
  /// destination address. For PDU2 PGNs it is part of the PGN.
  int get ps => pgn & 0xFF;

  /// True when this PGN is broadcast (PF ≥ 240).
  bool get isBroadcast => pf >= 240;

  @override
  String toString() => '0x${pgn.toRadixString(16).padLeft(5, '0')} $acronym';
}

/// Curated catalog covering the commonly-used vehicle PGNs.
class J1939Pgns {
  J1939Pgns._();

  // === Engine ===

  /// Electronic Engine Controller 1 — torque, speed.
  static const eec1 = J1939Pgn(
    pgn: 0xF004, acronym: 'EEC1',
    description: 'Electronic Engine Controller 1',
    defaultRateMs: 50,
  );

  /// Electronic Engine Controller 2 — accelerator pedal, road speed.
  static const eec2 = J1939Pgn(
    pgn: 0xF003, acronym: 'EEC2',
    description: 'Electronic Engine Controller 2',
    defaultRateMs: 50,
  );

  /// Engine Temperature 1 — coolant, fuel temperatures.
  static const et1 = J1939Pgn(
    pgn: 0xFEEE, acronym: 'ET1',
    description: 'Engine Temperature 1',
    defaultRateMs: 1000,
  );

  /// Engine Hours, Revolutions.
  static const hours = J1939Pgn(
    pgn: 0xFEE5, acronym: 'HOURS',
    description: 'Engine Hours / Revolutions',
    defaultRateMs: 0, // on request
  );

  /// Engine fluid level/pressure 1 — oil pressure, coolant level.
  static const efl1 = J1939Pgn(
    pgn: 0xFEEF, acronym: 'EFL/P1',
    description: 'Engine Fluid Level / Pressure 1',
    defaultRateMs: 500,
  );

  // === Transmission ===

  /// Transmission Fluids 1.
  static const trf1 = J1939Pgn(
    pgn: 0xFEF8, acronym: 'TRF1',
    description: 'Transmission Fluids 1',
    defaultRateMs: 1000,
  );

  /// Electronic Transmission Controller 1 — torque, output speed.
  static const etc1 = J1939Pgn(
    pgn: 0xF002, acronym: 'ETC1',
    description: 'Electronic Transmission Controller 1',
    defaultRateMs: 100,
  );

  /// Electronic Transmission Controller 2 — selected/current gear.
  static const etc2 = J1939Pgn(
    pgn: 0xF005, acronym: 'ETC2',
    description: 'Electronic Transmission Controller 2',
    defaultRateMs: 100,
  );

  // === Vehicle ===

  /// Cruise Control / Vehicle Speed 1.
  static const ccvs1 = J1939Pgn(
    pgn: 0xFEF1, acronym: 'CCVS1',
    description: 'Cruise Control / Vehicle Speed',
    defaultRateMs: 100,
  );

  /// Vehicle Distance — total, trip distance.
  static const vd = J1939Pgn(
    pgn: 0xFEC1, acronym: 'VD',
    description: 'Vehicle Distance',
    defaultRateMs: 1000,
  );

  /// Vehicle Identification Number.
  static const vehId = J1939Pgn(
    pgn: 0xFEEC, acronym: 'VI',
    description: 'Vehicle Identification',
    defaultRateMs: 0,
  );

  /// Driver's Demand Engine Torque / Speed Limit (PDU1 PGN — peer).
  static const dd = J1939Pgn(
    pgn: 0x00F0, acronym: 'DD',
    description: 'Driver Demand',
    defaultRateMs: 100,
  );

  // === Fuel & Power ===

  /// Fuel Economy (Liquid).
  static const lfe1 = J1939Pgn(
    pgn: 0xFEF2, acronym: 'LFE1',
    description: 'Fuel Economy (Liquid) 1',
    defaultRateMs: 100,
  );

  /// Fuel Consumption (Liquid).
  static const lfc = J1939Pgn(
    pgn: 0xFEE9, acronym: 'LFC',
    description: 'Fuel Consumption (Liquid)',
    defaultRateMs: 1000,
  );

  /// Battery (DC) Power Status — bus voltage.
  static const dc1 = J1939Pgn(
    pgn: 0xFEF7, acronym: 'VEP1',
    description: 'Vehicle Electrical Power 1',
    defaultRateMs: 1000,
  );

  // === Diagnostics ===

  /// Active diagnostic trouble codes — DM1.
  static const dm1 = J1939Pgn(
    pgn: 0xFECA, acronym: 'DM1',
    description: 'Active DTCs (DM1)',
    defaultRateMs: 1000,
  );

  /// Previously active DTCs — DM2.
  static const dm2 = J1939Pgn(
    pgn: 0xFECB, acronym: 'DM2',
    description: 'Previously Active DTCs (DM2)',
    defaultRateMs: 0,
  );

  /// Request to broadcast DTCs.
  static const dm3 = J1939Pgn(
    pgn: 0xFECC, acronym: 'DM3',
    description: 'Diagnostic Data Clear (DM3)',
    defaultRateMs: 0,
  );

  /// All known PGNs — useful for catalog UIs / dropdowns.
  static const List<J1939Pgn> all = [
    eec1, eec2, et1, hours, efl1,
    trf1, etc1, etc2,
    ccvs1, vd, vehId, dd,
    lfe1, lfc, dc1,
    dm1, dm2, dm3,
  ];

  /// Look up a PGN by its number. `null` when not in the catalog.
  static J1939Pgn? byNumber(int pgnNumber) {
    for (final p in all) {
      if (p.pgn == pgnNumber) return p;
    }
    return null;
  }

  /// Look up by acronym (case-insensitive).
  static J1939Pgn? byAcronym(String acronym) {
    final upper = acronym.toUpperCase();
    for (final p in all) {
      if (p.acronym.toUpperCase() == upper) return p;
    }
    return null;
  }
}
