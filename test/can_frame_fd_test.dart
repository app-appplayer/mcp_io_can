import 'package:mcp_io_can/mcp_io_can.dart';
import 'package:test/test.dart';

void main() {
  group('CanFrame.encodeFd / decodeFd — 72-byte canfd_frame layout', () {
    test('TC-FD-001 8-byte payload roundtrips', () {
      final frame = CanFrame.build(
        id: 0x123, fd: true,
        data: [for (var i = 0; i < 8; i++) i & 0xFF],
      );
      final bytes = frame.encodeFd();
      expect(bytes.length, 72);
      final back = CanFrame.decodeFd(bytes);
      expect(back.id, 0x123);
      expect(back.fd, isTrue);
      expect(back.data, [0, 1, 2, 3, 4, 5, 6, 7]);
    });

    test('TC-FD-002 64-byte payload roundtrips', () {
      final frame = CanFrame.build(
        id: 0x7FF, fd: true,
        data: [for (var i = 0; i < 64; i++) i & 0xFF],
      );
      final bytes = frame.encodeFd();
      expect(bytes.length, 72);
      final back = CanFrame.decodeFd(bytes);
      expect(back.data.length, 64);
      expect(back.data.last, 63);
    });

    test('TC-FD-003 BRS bit roundtrips through flags byte at offset 5', () {
      final frame = CanFrame.build(
        id: 0x100, fd: true, brs: true,
        data: [0x10, 0x20],
      );
      final bytes = frame.encodeFd();
      // Length is at offset 4, flags at offset 5.
      expect(bytes[4], 2);
      expect(bytes[5] & 0x01, 0x01); // BRS
      final back = CanFrame.decodeFd(bytes);
      expect(back.brs, isTrue);
    });

    test('TC-FD-004 ESI bit roundtrips', () {
      final frame = CanFrame.build(
        id: 0x100, fd: true, esi: true,
        data: const [0x10],
      );
      final bytes = frame.encodeFd();
      expect(bytes[5] & 0x02, 0x02);
      final back = CanFrame.decodeFd(bytes);
      expect(back.esi, isTrue);
    });

    test('TC-FD-005 BRS + ESI both set', () {
      final frame = CanFrame.build(
        id: 0x100, fd: true, brs: true, esi: true,
        data: const [],
      );
      expect(frame.encodeFd()[5] & 0x03, 0x03);
    });

    test('TC-FD-006 extended 29-bit id roundtrips', () {
      final frame = CanFrame.build(
        id: 0x12345678, extended: true, fd: true,
        data: const [0xAA],
      );
      final back = CanFrame.decodeFd(frame.encodeFd());
      expect(back.id, 0x12345678);
      expect(back.extended, isTrue);
    });

    test('TC-FD-007 encodeFd on non-FD frame throws', () {
      final frame = CanFrame.build(id: 1, data: const [0x01]);
      expect(() => frame.encodeFd(), throwsA(isA<CanFrameError>()));
    });

    test('TC-FD-008 decodeFd on truncated buffer throws', () {
      expect(() => CanFrame.decodeFd(List.filled(50, 0)),
          throwsA(isA<CanFrameError>()));
    });

    test('TC-FD-009 decodeFd rejects invalid length byte (e.g. 9)', () {
      // Length 9 is not in validFdDataLengths. Hand-build a fake.
      final bytes = List.filled(72, 0);
      bytes[0] = 0x05; // canId
      bytes[4] = 9;    // invalid length
      expect(() => CanFrame.decodeFd(bytes),
          throwsA(isA<CanFrameError>()));
    });

    test('TC-FD-010 valid CAN-FD lengths are 0..8 + 12/16/20/24/32/48/64', () {
      // Smoke check that the helper exposes the expected set.
      const expected = [0, 1, 2, 3, 4, 5, 6, 7, 8, 12, 16, 20, 24, 32, 48, 64];
      expect(CanFrame.validFdDataLengths, expected);
    });
  });
}
