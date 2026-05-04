import 'package:mcp_io_can/mcp_io_can.dart';
import 'package:test/test.dart';

void main() {
  group('J1939Pgn properties', () {
    test('TC-J19-001 PDU2 PGN — pf >= 240, isBroadcast', () {
      expect(J1939Pgns.eec1.pf, 0xF0);
      expect(J1939Pgns.eec1.isBroadcast, isTrue);
    });

    test('TC-J19-002 PDU1 PGN — pf < 240, peer-addressed', () {
      // DD has PF 0x00 which is < 240 → PDU1.
      expect(J1939Pgns.dd.pf, 0x00);
      expect(J1939Pgns.dd.isBroadcast, isFalse);
    });

    test('TC-J19-003 toString prints zero-padded hex pgn + acronym', () {
      // 0xF004 → 0x0f004 (5-digit pad)
      expect(J1939Pgns.eec1.toString(), '0x0f004 EEC1');
    });
  });

  group('J1939Pgns curated catalog values', () {
    test('TC-J19-CAT-001 EEC1=0xF004, EEC2=0xF003, ET1=0xFEEE', () {
      expect(J1939Pgns.eec1.pgn, 0xF004);
      expect(J1939Pgns.eec2.pgn, 0xF003);
      expect(J1939Pgns.et1.pgn, 0xFEEE);
    });

    test('TC-J19-CAT-002 ETC1/ETC2 transmission PGNs', () {
      expect(J1939Pgns.etc1.pgn, 0xF002);
      expect(J1939Pgns.etc2.pgn, 0xF005);
    });

    test('TC-J19-CAT-003 CCVS1 vehicle speed = 0xFEF1', () {
      expect(J1939Pgns.ccvs1.pgn, 0xFEF1);
    });

    test('TC-J19-CAT-004 DM1/DM2 diagnostics PGNs', () {
      expect(J1939Pgns.dm1.pgn, 0xFECA);
      expect(J1939Pgns.dm2.pgn, 0xFECB);
    });

    test('TC-J19-CAT-005 default rates non-zero on broadcast PGNs', () {
      expect(J1939Pgns.eec1.defaultRateMs, 50);
      expect(J1939Pgns.ccvs1.defaultRateMs, 100);
      expect(J1939Pgns.dm1.defaultRateMs, 1000);
    });
  });

  group('Lookups', () {
    test('TC-J19-L-001 byNumber finds the catalog entry', () {
      expect(J1939Pgns.byNumber(0xF004)?.acronym, 'EEC1');
      expect(J1939Pgns.byNumber(0xFECA)?.acronym, 'DM1');
    });

    test('TC-J19-L-002 byNumber returns null for unknown', () {
      expect(J1939Pgns.byNumber(0x12345), isNull);
    });

    test('TC-J19-L-003 byAcronym is case-insensitive', () {
      expect(J1939Pgns.byAcronym('eec1')?.pgn, 0xF004);
      expect(J1939Pgns.byAcronym('CCVS1')?.pgn, 0xFEF1);
      expect(J1939Pgns.byAcronym('XYZ'), isNull);
    });

    test('TC-J19-L-004 all list contains every named PGN', () {
      expect(J1939Pgns.all, contains(J1939Pgns.eec1));
      expect(J1939Pgns.all, contains(J1939Pgns.dm3));
      expect(J1939Pgns.all.length, greaterThanOrEqualTo(15));
    });
  });
}
