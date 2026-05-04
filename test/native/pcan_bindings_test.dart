/// Compile-only / struct-layout tests for the PEAK PCAN-Basic
/// bindings. The Dart FFI struct layout is checked against PEAK's
/// `PCANBasic.h` definitions. Real driver loading requires
/// `PCANBasic.dll` (Windows-only); we explicitly verify the platform
/// guard kicks in on non-Windows.
@TestOn('vm')
library;

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:mcp_io_can/native.dart';
import 'package:test/test.dart';

void main() {
  group('PCAN-Basic struct ABI', () {
    test('TC-PCAN-001 TPCANMsg = 16 bytes (4 + 1 + 1 + 8 + 2 trailing pad)',
        () {
      // PEAK ships PCANBasic.h with `#pragma pack(8)`. With DWORD (4)
      // as the largest member and trailing BYTE[8], the C compiler
      // rounds up to 4-byte alignment → sizeof = 16. Matches Dart's
      // native ABI here.
      expect(sizeOf<TpcanMsg>(), 16);
    });

    test('TC-PCAN-002 TPCANMsgFD = 72 bytes (4 + 1 + 1 + 64 + 2 pad)', () {
      // Same alignment rule: 70 rounded up to 4 = 72.
      expect(sizeOf<TpcanMsgFd>(), 72);
    });

    test('TC-PCAN-003 TPCANTimestamp = 8 bytes (4 + 2 + 2)', () {
      expect(sizeOf<TpcanTimestamp>(), 8);
    });

    test('TC-PCAN-004 TPCANMsg fields read/write correctly via Pointer',
        () {
      final p = malloc<TpcanMsg>();
      try {
        p.ref.id = 0x12345678;
        p.ref.msgtype = PcanMsgType.extended | PcanMsgType.rtr;
        p.ref.len = 4;
        p.ref.data[0] = 0xDE;
        p.ref.data[1] = 0xAD;
        p.ref.data[2] = 0xBE;
        p.ref.data[3] = 0xEF;
        expect(p.ref.id, 0x12345678);
        expect(p.ref.msgtype, 0x03); // extended | rtr
        expect(p.ref.len, 4);
        expect(p.ref.data[0], 0xDE);
        expect(p.ref.data[3], 0xEF);
      } finally {
        malloc.free(p);
      }
    });

    test('TC-PCAN-005 TPCANMsgFD supports 64-byte payload', () {
      final p = malloc<TpcanMsgFd>();
      try {
        p.ref.id = 1;
        p.ref.msgtype = PcanMsgType.fd | PcanMsgType.brs;
        p.ref.dlc = 15;
        for (var i = 0; i < 64; i++) {
          p.ref.data[i] = i & 0xFF;
        }
        expect(p.ref.msgtype & PcanMsgType.fd, PcanMsgType.fd);
        expect(p.ref.msgtype & PcanMsgType.brs, PcanMsgType.brs);
        for (var i = 0; i < 64; i++) {
          expect(p.ref.data[i], i & 0xFF);
        }
      } finally {
        malloc.free(p);
      }
    });
  });

  group('PCAN-Basic constants', () {
    test('TC-PCAN-006 status code values match PCANBasic.h', () {
      expect(PcanStatus.ok, 0x00000);
      expect(PcanStatus.xmtFull, 0x00001);
      expect(PcanStatus.qrcvEmpty, 0x00020);
      expect(PcanStatus.busOff, 0x00010);
    });

    test('TC-PCAN-007 channel handles', () {
      expect(PcanHandle.usbBus1, 0x51);
      expect(PcanHandle.usbBus8, 0x58);
      expect(PcanHandle.pciBus1, 0x41);
    });

    test('TC-PCAN-008 baud-rate registers', () {
      expect(PcanBaud.baud1M, 0x0014);
      expect(PcanBaud.baud500K, 0x001C);
      expect(PcanBaud.baud250K, 0x011C);
      expect(PcanBaud.baud125K, 0x031C);
    });

    test('TC-PCAN-009 message-type bits', () {
      expect(PcanMsgType.standard, 0x00);
      expect(PcanMsgType.rtr, 0x01);
      expect(PcanMsgType.extended, 0x02);
      expect(PcanMsgType.fd, 0x04);
      expect(PcanMsgType.brs, 0x08);
    });
  });

  group('PcanCanTransport platform guard', () {
    test('TC-PCAN-010 non-Windows open() throws UnsupportedError', () async {
      if (Platform.isWindows) {
        // On Windows the call would hit DynamicLibrary.open(PCANBasic.dll);
        // skip the negative case there.
        return;
      }
      final t = PcanCanTransport(
        channel: PcanHandle.usbBus1,
        baudrate: PcanBaud.baud500K,
      );
      await expectLater(t.open(), throwsA(isA<UnsupportedError>()));
      await t.close();
    });

    test('TC-PCAN-011 enableFd without bitrateFd is rejected at construction',
        () {
      expect(
        () => PcanCanTransport(
          channel: PcanHandle.usbBus1,
          baudrate: PcanBaud.baud500K,
          enableFd: true,
        ),
        throwsArgumentError,
      );
    });
  });
}
