import 'package:mcp_io_can/mcp_io_can.dart';
import 'package:test/test.dart';

void main() {
  group('CiA-301 Communication Profile constants', () {
    test('TC-COD-001 deviceType is 0x1000:00', () {
      expect(CiA301.deviceType.index, 0x1000);
      expect(CiA301.deviceType.subIndex, 0);
      expect(CiA301.deviceType.access, CanOpenAccess.ro);
    });

    test('TC-COD-002 errorRegister is 0x1001:00 uint8', () {
      expect(CiA301.errorRegister.index, 0x1001);
      expect(CiA301.errorRegister.dataType, CanOpenDataType.uint8);
    });

    test('TC-COD-003 identity sub-objects are 0x1018:01..04', () {
      expect(CiA301.identityVendorId.index, 0x1018);
      expect(CiA301.identityVendorId.subIndex, 1);
      expect(CiA301.identityProductCode.subIndex, 2);
      expect(CiA301.identityRevisionNumber.subIndex, 3);
      expect(CiA301.identitySerialNumber.subIndex, 4);
    });

    test('TC-COD-004 PDO comm-param indices map onto 0x1400.. / 0x1800..',
        () {
      expect(CiA301.rxPdoCommParam(1), 0x1400);
      expect(CiA301.rxPdoCommParam(4), 0x1403);
      expect(CiA301.txPdoCommParam(1), 0x1800);
      expect(CiA301.txPdoCommParam(4), 0x1803);
    });

    test('TC-COD-005 PDO number out of range throws', () {
      expect(() => CiA301.rxPdoCommParam(0), throwsArgumentError);
      expect(() => CiA301.txPdoCommParam(513), throwsArgumentError);
    });

    test('TC-COD-006 toStandardString format', () {
      expect(CiA301.heartbeatProducerTime.toStandardString(), '0x1017:00');
      expect(CiA301.identityVendorId.toStandardString(), '0x1018:01');
    });
  });

  group('CiA-401 Generic I/O profile', () {
    test('TC-COD-401-001 digital input array at 0x6000', () {
      expect(CiA401.readDigitalInput8Bit.index, 0x6000);
    });

    test('TC-COD-401-002 analog output write at 0x6411', () {
      expect(CiA401.writeAnalogOutput16Bit.index, 0x6411);
      expect(CiA401.writeAnalogOutput16Bit.access, CanOpenAccess.rw);
    });
  });

  group('CiA-402 Drives & Motion profile', () {
    test('TC-COD-402-001 controlword at 0x6040, statusword at 0x6041', () {
      expect(CiA402.controlword.index, 0x6040);
      expect(CiA402.controlword.access, CanOpenAccess.rw);
      expect(CiA402.statusword.index, 0x6041);
      expect(CiA402.statusword.access, CanOpenAccess.ro);
    });

    test('TC-COD-402-002 modes-of-operation pair at 0x6060/0x6061', () {
      expect(CiA402.modesOfOperation.index, 0x6060);
      expect(CiA402.modesOfOperationDisplay.index, 0x6061);
    });

    test('TC-COD-402-003 position/velocity/torque entries match standard',
        () {
      expect(CiA402.positionActualValue.index, 0x6064);
      expect(CiA402.targetPosition.index, 0x607A);
      expect(CiA402.targetVelocity.index, 0x60FF);
      expect(CiA402.velocityActualValue.index, 0x606C);
      expect(CiA402.targetTorque.index, 0x6071);
      expect(CiA402.torqueActualValue.index, 0x6077);
    });
  });

  group('CanOpenDataType ids', () {
    test('TC-COD-DT-001 standard ids match CiA-301 §7.4.7.1', () {
      expect(CanOpenDataType.boolean.id, 0x0001);
      expect(CanOpenDataType.int16.id, 0x0003);
      expect(CanOpenDataType.uint32.id, 0x0007);
      expect(CanOpenDataType.real32.id, 0x0008);
      expect(CanOpenDataType.real64.id, 0x0011);
    });
  });
}
