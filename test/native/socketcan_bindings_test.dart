/// Pure-Dart tests for the SocketCAN FFI surface.
///
/// Verifies:
///   - linux/can.h ABI constants match what the kernel headers define.
///   - `struct ifreq` / `struct sockaddr_can` byte layout helpers
///     produce the expected wire bytes.
///
/// Real-syscall tests live in the integrator's CI matrix (Linux with
/// `vcan0` configured); skipped here to keep the package portable.
@TestOn('vm')
library;

import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:mcp_io_can/native.dart';
import 'package:test/test.dart';

void main() {
  group('SocketCAN ABI constants', () {
    test('TC-SCB-001 PF_CAN / AF_CAN = 29', () {
      expect(kAfCan, 29);
      expect(kPfCan, 29);
    });

    test('TC-SCB-002 SOCK_RAW=3, CAN_RAW=1', () {
      expect(kSockRaw, 3);
      expect(kCanRaw, 1);
    });

    test('TC-SCB-003 SIOCGIFINDEX=0x8933 (Linux x86/x86_64)', () {
      expect(kSiocgIfIndex, 0x8933);
    });

    test('TC-SCB-004 IFNAMSIZ=16, ifreq=40, sockaddr_can=16, can_frame=16',
        () {
      expect(kIfNameSize, 16);
      expect(kIfReqSize, 40);
      expect(kSockAddrCanSize, 16);
      expect(kCanFrameSize, 16);
    });

    test('TC-SCB-009 CAN-FD constants — frame=72, SOL_CAN_RAW=101, '
        'CAN_RAW_FD_FRAMES=5', () {
      expect(kCanFdFrameSize, 72);
      expect(kSolCanRaw, 101);
      expect(kCanRawFdFrames, 5);
    });
  });

  group('allocIfReq + readIfReqIfIndex', () {
    test('TC-SCB-005 ifr_name copies into the leading 16 bytes (NUL-padded)',
        () {
      final p = allocIfReq('vcan0');
      try {
        final view = p.asTypedList(kIfReqSize);
        expect(view[0], 'v'.codeUnitAt(0));
        expect(view[1], 'c'.codeUnitAt(0));
        expect(view[2], 'a'.codeUnitAt(0));
        expect(view[3], 'n'.codeUnitAt(0));
        expect(view[4], '0'.codeUnitAt(0));
        // remaining bytes 5..39 are NUL.
        for (var i = 5; i < kIfReqSize; i++) {
          expect(view[i], 0);
        }
      } finally {
        calloc.free(p);
      }
    });

    test('TC-SCB-006 readIfReqIfIndex decodes ifr_ifindex at offset 16', () {
      final p = allocIfReq('can0');
      try {
        final view = p.asTypedList(kIfReqSize);
        // Simulate a kernel response: ifr_ifindex = 0x12345678 (LE).
        view[16] = 0x78;
        view[17] = 0x56;
        view[18] = 0x34;
        view[19] = 0x12;
        expect(readIfReqIfIndex(p), 0x12345678);
      } finally {
        calloc.free(p);
      }
    });

    test('TC-SCB-007 oversize interface name throws', () {
      // 16 chars exceeds IFNAMSIZ-1 = 15.
      expect(() => allocIfReq('a' * 16), throwsArgumentError);
    });
  });

  group('allocSockaddrCan', () {
    test('TC-SCB-008 sa_family=AF_CAN at offset 0; ifindex at offset 4', () {
      final p = allocSockaddrCan(7);
      try {
        final view = p.asTypedList(kSockAddrCanSize);
        // can_family (sa_family_t = uint16 LE) — AF_CAN (29).
        expect(view[0] | (view[1] << 8), kAfCan);
        // ifindex at offset 4.
        expect(
          view[4] | (view[5] << 8) | (view[6] << 16) | (view[7] << 24),
          7,
        );
      } finally {
        calloc.free(p);
      }
    });
  });
}
