import 'dart:typed_data';

import 'package:mcp_io_can/mcp_io_can.dart';
import 'package:test/test.dart';

void main() {
  group('CanFrame - CAN-FD', () {
    test('TC-FD-001 fd frame with 12-byte payload (DLC 9)', () {
      final f = CanFrame.build(
        id: 0x100,
        fd: true,
        data: List<int>.filled(12, 0xAA),
      );
      expect(f.fd, isTrue);
      expect(f.data.length, 12);
    });

    test('TC-FD-002 fd 64-byte payload (DLC 15)', () {
      final f = CanFrame.build(
        id: 0x100,
        fd: true,
        data: List<int>.filled(64, 0x55),
        brs: true,
      );
      expect(f.brs, isTrue);
      expect(f.data.length, 64);
    });

    test('TC-FD-003 fd invalid length 9 (between valid)', () {
      expect(
        () => CanFrame.build(
            id: 0x100, fd: true, data: List<int>.filled(9, 0)),
        throwsA(isA<CanFrameError>()),
      );
    });

    test('TC-FD-004 BRS without fd throws', () {
      expect(
        () => CanFrame.build(id: 0x100, brs: true),
        throwsA(isA<CanFrameError>()),
      );
    });

    test('TC-FD-005 RTR + fd is invalid', () {
      expect(
        () => CanFrame.build(id: 0x100, fd: true, rtr: true),
        throwsA(isA<CanFrameError>()),
      );
    });

    test('TC-FD-006 dlcToLength + lengthToDlc roundtrip', () {
      for (final length in CanFrame.validFdDataLengths) {
        final dlc = CanFrame.fdLengthToDlc(length);
        expect(CanFrame.fdDlcToLength(dlc), length);
      }
    });

    test('TC-FD-007 invalid DLC throws', () {
      expect(() => CanFrame.fdDlcToLength(16), throwsA(isA<CanFrameError>()));
      expect(() => CanFrame.fdDlcToLength(-1), throwsA(isA<CanFrameError>()));
    });

    test('TC-FD-008 invalid length-to-dlc throws', () {
      expect(
          () => CanFrame.fdLengthToDlc(13), throwsA(isA<CanFrameError>()));
      expect(
          () => CanFrame.fdLengthToDlc(100), throwsA(isA<CanFrameError>()));
    });
  });

  group('AcceptanceFilter', () {
    test('TC-FILT-001 std id matches by mask', () {
      const f = AcceptanceFilter(code: 0x180, mask: 0x780);
      expect(
          f.matches(CanFrame(id: 0x181, data: Uint8List(0))), isTrue);
      expect(
          f.matches(CanFrame(id: 0x18F, data: Uint8List(0))), isTrue);
      expect(
          f.matches(CanFrame(id: 0x200, data: Uint8List(0))), isFalse);
    });

    test('TC-FILT-002 ext flag must match', () {
      const f = AcceptanceFilter(code: 0x100, mask: 0x7FF, extended: true);
      expect(
          f.matches(CanFrame(id: 0x100, data: Uint8List(0))), isFalse);
      expect(
          f.matches(
              CanFrame(id: 0x100, extended: true, data: Uint8List(0))),
          isTrue);
    });

    test('TC-FILT-003 inverted', () {
      const f = AcceptanceFilter(
          code: 0x180, mask: 0x780, inverted: true);
      expect(
          f.matches(CanFrame(id: 0x181, data: Uint8List(0))), isFalse);
      expect(
          f.matches(CanFrame(id: 0x200, data: Uint8List(0))), isTrue);
    });
  });

  group('IdListFilter / IdRangeFilter / AnyOfFilter', () {
    test('TC-FILT-010 id list match', () {
      final f = IdListFilter(ids: const [0x100, 0x200]);
      expect(f.matches(CanFrame(id: 0x100, data: Uint8List(0))), isTrue);
      expect(f.matches(CanFrame(id: 0x300, data: Uint8List(0))), isFalse);
    });

    test('TC-FILT-011 range match', () {
      const f = IdRangeFilter(min: 0x100, max: 0x10F);
      expect(f.matches(CanFrame(id: 0x100, data: Uint8List(0))), isTrue);
      expect(f.matches(CanFrame(id: 0x10F, data: Uint8List(0))), isTrue);
      expect(f.matches(CanFrame(id: 0x110, data: Uint8List(0))), isFalse);
    });

    test('TC-FILT-012 anyOf compose', () {
      final f = AnyOfFilter([
        const IdRangeFilter(min: 0x100, max: 0x10F),
        IdListFilter(ids: const [0x500]),
      ]);
      expect(f.matches(CanFrame(id: 0x105, data: Uint8List(0))), isTrue);
      expect(f.matches(CanFrame(id: 0x500, data: Uint8List(0))), isTrue);
      expect(f.matches(CanFrame(id: 0x600, data: Uint8List(0))), isFalse);
    });
  });
}
