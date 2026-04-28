import 'dart:typed_data';

import 'package:mcp_io_can/src/can_frame.dart';
import 'package:test/test.dart';

void main() {
  group('CanFrame.build — validation', () {
    test('accepts standard 11-bit id up to 0x7FF', () {
      final f = CanFrame.build(id: 0x7FF, data: [1, 2, 3]);
      expect(f.id, 0x7FF);
      expect(f.extended, isFalse);
    });

    test('rejects standard id above 0x7FF', () {
      expect(
        () => CanFrame.build(id: 0x800),
        throwsA(isA<CanFrameError>()),
      );
    });

    test('accepts extended 29-bit id up to 0x1FFFFFFF', () {
      final f = CanFrame.build(id: 0x1FFFFFFF, extended: true);
      expect(f.id, 0x1FFFFFFF);
      expect(f.extended, isTrue);
    });

    test('rejects extended id above 0x1FFFFFFF', () {
      expect(
        () => CanFrame.build(id: 0x20000000, extended: true),
        throwsA(isA<CanFrameError>()),
      );
    });

    test('rejects negative id', () {
      expect(
        () => CanFrame.build(id: -1),
        throwsA(isA<CanFrameError>()),
      );
    });

    test('rejects data length > 8 (classic CAN)', () {
      expect(
        () => CanFrame.build(id: 1, data: List.filled(9, 0)),
        throwsA(isA<CanFrameError>()),
      );
    });

    test('rejects RTR frame carrying data', () {
      expect(
        () => CanFrame.build(id: 1, rtr: true, data: [0x01]),
        throwsA(isA<CanFrameError>()),
      );
    });

    test('rejects dlcHint outside 0..8', () {
      expect(
        () => CanFrame.build(id: 1, rtr: true, dlcHint: 9),
        throwsA(isA<CanFrameError>()),
      );
    });
  });

  group('SocketCAN wire-format round-trip', () {
    test('standard data frame round-trip', () {
      final f = CanFrame.build(id: 0x123, data: [0xDE, 0xAD, 0xBE, 0xEF]);
      final encoded = f.encode();
      expect(encoded, hasLength(socketCanFrameSize));
      final decoded = CanFrame.decode(encoded);
      expect(decoded.id, 0x123);
      expect(decoded.extended, isFalse);
      expect(decoded.rtr, isFalse);
      expect(decoded.isError, isFalse);
      expect(decoded.data, [0xDE, 0xAD, 0xBE, 0xEF]);
    });

    test('extended data frame preserves EFF flag and full id', () {
      final f = CanFrame.build(
        id: 0x1ABCDEF0, extended: true, data: [0x01, 0x02],
      );
      final decoded = CanFrame.decode(f.encode());
      expect(decoded.extended, isTrue);
      expect(decoded.id, 0x1ABCDEF0);
      expect(decoded.data, [0x01, 0x02]);
    });

    test('RTR frame preserves RTR flag and dlcHint', () {
      final f = CanFrame.build(id: 0x0AB, rtr: true, dlcHint: 4);
      final decoded = CanFrame.decode(f.encode());
      expect(decoded.rtr, isTrue);
      expect(decoded.data, isEmpty);
      expect(decoded.dlcHint, 4);
    });

    test('error frame preserves ERR flag', () {
      // Error frames typically have id=0 and the ERR bit; build directly.
      final f = CanFrame(id: 0, isError: true, data: Uint8List(0));
      final decoded = CanFrame.decode(f.encode());
      expect(decoded.isError, isTrue);
    });

    test('decode rejects frame shorter than 16 bytes', () {
      expect(
        () => CanFrame.decode(Uint8List(8)),
        throwsA(isA<CanFrameError>()),
      );
    });

    test('decode rejects dlc > 8', () {
      final bytes = Uint8List(16);
      bytes[0] = 0x01;   // can_id low byte = 1
      bytes[4] = 9;      // invalid dlc
      expect(
        () => CanFrame.decode(bytes),
        throwsA(isA<CanFrameError>()),
      );
    });
  });

  group('bit-level layout verification', () {
    test('EFF flag at bit 31', () {
      final f = CanFrame.build(id: 0x1, extended: true);
      final bytes = f.encode();
      // can_id is LE; byte[3] holds the top octet.
      expect(bytes[3] & 0x80, 0x80);
    });

    test('RTR flag at bit 30 (no EFF)', () {
      final f = CanFrame.build(id: 0x1, rtr: true);
      final bytes = f.encode();
      expect(bytes[3] & 0x40, 0x40);
      expect(bytes[3] & 0x80, 0x00);
    });

    test('data bytes occupy offset 8 onward', () {
      final f = CanFrame.build(id: 1, data: [0xAA, 0xBB]);
      final bytes = f.encode();
      expect(bytes[8], 0xAA);
      expect(bytes[9], 0xBB);
      // Trailing bytes must be zero.
      for (var i = 10; i < 16; i++) {
        expect(bytes[i], 0);
      }
    });
  });
}
