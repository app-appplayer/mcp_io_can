/// Compile-only / struct-layout tests for the Vector XL Driver
/// Library bindings.
@TestOn('vm')
library;

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:mcp_io_can/native.dart';
import 'package:test/test.dart';

void main() {
  group('Vector XL struct ABI', () {
    test('TC-VXL-001 XLcanMsg = 32 bytes (4+2+2+8+8+8)', () {
      expect(sizeOf<VectorXlCanMsg>(), 32);
    });

    test('TC-VXL-002 XLevent = 48 bytes (8 header + 8 timestamp + 32 data)',
        () {
      expect(sizeOf<VectorXlEvent>(), 48);
    });

    test('TC-VXL-003 XLcanMsg fields read/write', () {
      final p = malloc<VectorXlCanMsg>();
      try {
        p.ref.id = 0x1AB | kVectorXlCanExtMsgId;
        p.ref.flags = VectorXlCanMsgFlag.remoteFrame;
        p.ref.dlc = 4;
        p.ref.data[0] = 0x11;
        p.ref.data[3] = 0x44;
        expect(p.ref.id & kVectorXlCanExtMsgId, kVectorXlCanExtMsgId);
        expect(p.ref.flags, 0x10);
        expect(p.ref.dlc, 4);
        expect(p.ref.data[3], 0x44);
      } finally {
        malloc.free(p);
      }
    });

    test('TC-VXL-004 XLevent canMsg union slot is contiguous after header',
        () {
      final p = malloc<VectorXlEvent>();
      try {
        p.ref.tag = VectorXlEventTag.receiveMsg;
        p.ref.timeStamp = 1234567890;
        p.ref.canMsg.id = 0x42;
        p.ref.canMsg.dlc = 8;
        for (var i = 0; i < 8; i++) {
          p.ref.canMsg.data[i] = (0xA0 + i) & 0xFF;
        }
        expect(p.ref.tag, 0x01);
        expect(p.ref.timeStamp, 1234567890);
        expect(p.ref.canMsg.id, 0x42);
        expect(p.ref.canMsg.data[7], 0xA7);
      } finally {
        malloc.free(p);
      }
    });
  });

  group('Vector XL constants', () {
    test('TC-VXL-005 status codes match vxlapi.h', () {
      expect(VectorXlStatus.success, 0);
      expect(VectorXlStatus.queueIsEmpty, 10);
      expect(VectorXlStatus.queueIsFull, 11);
      expect(VectorXlStatus.invalidChannelMask, 118);
    });

    test('TC-VXL-006 bus types', () {
      expect(VectorXlBusType.can, 0x00000001);
      expect(VectorXlBusType.lin, 0x00000002);
      expect(VectorXlBusType.flexRay, 0x00000004);
    });

    test('TC-VXL-007 message-flag bits', () {
      expect(VectorXlCanMsgFlag.remoteFrame, 0x10);
      expect(VectorXlCanMsgFlag.txCompleted, 0x40);
      expect(VectorXlCanMsgFlag.errorFrame, 0x01);
    });

    test('TC-VXL-008 ext-id flag bit', () {
      expect(kVectorXlCanExtMsgId, 0x80000000);
    });
  });

  group('VectorXlCanTransport platform guard', () {
    test('TC-VXL-009 non-Windows open() throws UnsupportedError', () async {
      if (Platform.isWindows) return;
      final t = VectorXlCanTransport(
        accessMask: 0x01,
        bitrate: 500000,
      );
      await expectLater(t.open(), throwsA(isA<UnsupportedError>()));
      await t.close();
    });
  });
}
