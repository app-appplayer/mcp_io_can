import 'package:mcp_bundle/mcp_bundle.dart';
import 'package:mcp_io_can/mcp_io_can.dart';
import 'package:test/test.dart';

void main() {
  group('CanAdapter — execute send', () {
    test('send puts a matching CanFrame on the transport', () async {
      final transport = InMemoryCanTransport.loopback();
      final adapter = CanAdapter(
        deviceId: 'bus', transport: transport,
      );
      await adapter.connect();
      final res = await adapter.execute(const Command(
        action: 'send', target: 'can/291',
        args: {'data': [0x01, 0x02]},
      ));
      expect(res.status, CommandStatus.completed);
      expect(transport.sent, hasLength(1));
      expect(transport.sent.first.id, 291);
      expect(transport.sent.first.data, [0x01, 0x02]);
    });

    test('send accepts 0x-prefixed hex ids', () async {
      final transport = InMemoryCanTransport.loopback();
      final adapter = CanAdapter(deviceId: 'bus', transport: transport);
      await adapter.connect();
      await adapter.execute(const Command(
        action: 'send', target: 'can/0x1A',
        args: {'data': [0xFF]},
      ));
      expect(transport.sent.first.id, 0x1A);
    });

    test('send can/ext/{id} produces an extended frame', () async {
      final transport = InMemoryCanTransport.loopback();
      final adapter = CanAdapter(deviceId: 'bus', transport: transport);
      await adapter.connect();
      await adapter.execute(const Command(
        action: 'send', target: 'can/ext/0x1ABCDE',
        args: {'data': [0x00]},
      ));
      expect(transport.sent.first.extended, isTrue);
      expect(transport.sent.first.id, 0x1ABCDE);
    });

    test('send rtr frame carries no data', () async {
      final transport = InMemoryCanTransport.loopback();
      final adapter = CanAdapter(deviceId: 'bus', transport: transport);
      await adapter.connect();
      await adapter.execute(const Command(
        action: 'send', target: 'can/0x100',
        args: {'rtr': true, 'dlcHint': 4},
      ));
      expect(transport.sent.first.rtr, isTrue);
      expect(transport.sent.first.data, isEmpty);
      expect(transport.sent.first.dlcHint, 4);
    });

    test('invalid id in target → CanFrameError → failed', () async {
      final transport = InMemoryCanTransport.loopback();
      final adapter = CanAdapter(deviceId: 'bus', transport: transport);
      await adapter.connect();
      final res = await adapter.execute(const Command(
        action: 'send', target: 'can/0x800',
        args: {'data': [0]},
      ));
      expect(res.status, CommandStatus.failed);
    });

    test('unknown action → rejected', () async {
      final transport = InMemoryCanTransport.loopback();
      final adapter = CanAdapter(deviceId: 'bus', transport: transport);
      await adapter.connect();
      final res = await adapter.execute(const Command(
        action: 'bogus', target: 'can/1',
      ));
      expect(res.status, CommandStatus.rejected);
    });
  });

  group('CanAdapter — subscribe filtering', () {
    test('can/# delivers every frame', () async {
      final transport = InMemoryCanTransport.paired();
      final other = InMemoryCanTransport.paired()..pairWith(transport);
      final adapter = CanAdapter(deviceId: 'bus', transport: transport);
      await adapter.connect();
      await other.open();

      final received = <int>[];
      final sub = adapter.subscribe(const TopicSpec(
        uri: 'can/#', mode: TopicMode.onChange,
      )).listen((env) => received.add((env.payload.value as List).length));

      await other.send(CanFrame.build(id: 0x100, data: [1]));
      await other.send(CanFrame.build(id: 0x200, data: [1, 2]));
      await Future<void>.delayed(Duration.zero);
      expect(received, [1, 2]);
      await sub.cancel();
    });

    test('can/{id} filters to exact standard id', () async {
      final transport = InMemoryCanTransport.paired();
      final other = InMemoryCanTransport.paired()..pairWith(transport);
      final adapter = CanAdapter(deviceId: 'bus', transport: transport);
      await adapter.connect();
      await other.open();

      final received = <int>[];
      final sub = adapter.subscribe(const TopicSpec(
        uri: 'can/196', mode: TopicMode.onChange,
      )).listen((env) {
        // env.uri is canonical canonical.
        received.add((env.payload.value as List).length);
      });
      await other.send(CanFrame.build(id: 100, data: [1]));
      await other.send(CanFrame.build(id: 196, data: [1, 2, 3]));
      await other.send(CanFrame.build(id: 196, extended: true, data: [9]),);
      await Future<void>.delayed(Duration.zero);
      expect(received, [3], reason: 'only standard id 196 matches');
      await sub.cancel();
    });

    test('can/ext/{id} filters to extended id', () async {
      final transport = InMemoryCanTransport.paired();
      final other = InMemoryCanTransport.paired()..pairWith(transport);
      final adapter = CanAdapter(deviceId: 'bus', transport: transport);
      await adapter.connect();
      await other.open();

      final received = <String>[];
      final sub = adapter.subscribe(const TopicSpec(
        uri: 'can/ext/0x1ABC', mode: TopicMode.onChange,
      )).listen((env) => received.add(env.uri));
      await other.send(CanFrame.build(id: 0x1ABC, extended: true));
      // Non-matching: same numeric id as standard (smaller value so it fits
      // in 11 bits) should not count.
      await other.send(CanFrame.build(id: 0x1AB, extended: false, data: [1]));
      await Future<void>.delayed(Duration.zero);
      expect(received, ['can/ext/6844']);
      await sub.cancel();
    });

    test('malformed subscribe URI → error on listen (throws)', () {
      final transport = InMemoryCanTransport.loopback();
      final adapter = CanAdapter(deviceId: 'bus', transport: transport);
      expect(
        () => adapter.subscribe(const TopicSpec(
          uri: 'not-can/1', mode: TopicMode.onChange,
        )),
        throwsA(isA<CanFrameError>()),
      );
    });
  });

  group('CanAdapter — read / lifecycle / emergency', () {
    test('read returns device.unsupported for every target', () async {
      final adapter = CanAdapter(
        deviceId: 'bus', transport: InMemoryCanTransport.loopback(),
      );
      final res = await adapter.read(const ReadSpec(targets: ['can/1']));
      expect(res.items.single.envelope, isNull);
      expect(res.items.single.error?.code, 'device.unsupported');
    });

    test('connect opens transport; disconnect closes', () async {
      final transport = InMemoryCanTransport.loopback();
      final adapter = CanAdapter(deviceId: 'bus', transport: transport);
      await adapter.connect();
      expect(transport.isOpen, isTrue);
      expect((await adapter.describe()).connectionState,
        IoConnectionState.connected);
      await adapter.disconnect();
      expect(transport.isClosed, isTrue);
    });

    test('emergencyStop returns device.unsupported', () async {
      final adapter = CanAdapter(
        deviceId: 'bus', transport: InMemoryCanTransport.loopback(),
      );
      final r = await adapter.emergencyStop(const EmergencyStopRequest(
        reason: 'test', actorId: 'op',
      ));
      expect(r.success, isFalse);
      expect(r.error?.code, 'device.unsupported');
    });

    test('probe returns empty', () async {
      final adapter = CanAdapter(
        deviceId: 'bus', transport: InMemoryCanTransport.loopback(),
      );
      expect(await adapter.probe(null), isEmpty);
    });
  });

  group('loopback transport round-trip', () {
    test('send on loopback appears on incoming stream', () async {
      final transport = InMemoryCanTransport.loopback();
      await transport.open();
      final received = <CanFrame>[];
      final sub = transport.incoming.listen(received.add);
      await transport.send(CanFrame.build(id: 0x001, data: [0xAB]));
      await Future<void>.delayed(Duration.zero);
      expect(received, hasLength(1));
      expect(received.first.id, 0x001);
      await sub.cancel();
      await transport.close();
    });

    test('paired transports deliver to each other', () async {
      final a = InMemoryCanTransport.paired();
      final b = InMemoryCanTransport.paired()..pairWith(a);
      await a.open();
      await b.open();
      final rxA = <CanFrame>[];
      final rxB = <CanFrame>[];
      final subA = a.incoming.listen(rxA.add);
      final subB = b.incoming.listen(rxB.add);
      await a.send(CanFrame.build(id: 1, data: [0xA]));
      await b.send(CanFrame.build(id: 2, data: [0xB]));
      await Future<void>.delayed(Duration.zero);
      expect(rxA.map((f) => f.id), [2]);
      expect(rxB.map((f) => f.id), [1]);
      await subA.cancel();
      await subB.cancel();
      await a.close();
      await b.close();
    });
  });

  group('CanAdapter — capability dispatch (0.2.0)', () {
    test('can.send_frame routes to send path', () async {
      final transport = InMemoryCanTransport.loopback();
      final adapter = CanAdapter(deviceId: 'bus', transport: transport);
      await adapter.connect();
      final r = await adapter.execute(const Command(
        action: 'can.send_frame', target: 'can/100',
        args: {'data': [0x10, 0x20]},
      ));
      expect(r.status, CommandStatus.completed);
      expect(transport.sent.first.id, 100);
    });

    test('can.subscribe_frames validates filter URI', () async {
      final transport = InMemoryCanTransport.loopback();
      final adapter = CanAdapter(deviceId: 'bus', transport: transport);
      final ok = await adapter.execute(const Command(
        action: 'can.subscribe_frames', target: 'can/#',
      ));
      expect(ok.status, CommandStatus.completed);
      final bad = await adapter.execute(const Command(
        action: 'can.subscribe_frames', target: '',
      ));
      expect(bad.status, CommandStatus.rejected);
    });

    test('canopen.sdo_read sends 0x40 + index/sub on 0x600+nodeId; '
        'matches response on 0x580+nodeId', () async {
      final a = InMemoryCanTransport.paired();
      final b = InMemoryCanTransport.paired();
      a.pairWith(b);
      await a.open();
      await b.open();
      final adapter = CanAdapter(deviceId: 'bus', transport: a);
      // Stub server: when receiving on 0x602, reply on 0x582.
      b.incoming.listen((f) async {
        if (f.id == 0x602) {
          await b.send(CanFrame.build(
            id: 0x582, extended: false,
            data: [0x43, f.data[1], f.data[2], f.data[3], 0x12, 0x34, 0x56, 0x78],
          ));
        }
      });
      final r = await adapter.execute(const Command(
        action: 'canopen.sdo_read', target: '',
        args: {'nodeId': 2, 'index': 0x1018, 'subIndex': 1},
      ));
      expect(r.status, CommandStatus.completed);
      expect(r.result?['response'], [0x43, 0x18, 0x10, 0x01, 0x12, 0x34, 0x56, 0x78]);
    });

    test('canopen.sdo_read times out when no response', () async {
      final transport = InMemoryCanTransport.loopback();
      final adapter = CanAdapter(deviceId: 'bus', transport: transport);
      await adapter.connect();
      final r = await adapter.execute(const Command(
        action: 'canopen.sdo_read', target: '',
        args: {'nodeId': 5, 'index': 0x1000, 'timeoutMs': 30},
      ));
      expect(r.status, CommandStatus.failed);
      expect(r.error?.code, 'timeout');
    });

    test('canopen.sdo_write encodes expedited 4-byte download', () async {
      final transport = InMemoryCanTransport.loopback();
      final adapter = CanAdapter(deviceId: 'bus', transport: transport);
      await adapter.connect();
      final r = await adapter.execute(const Command(
        action: 'canopen.sdo_write', target: '',
        args: {
          'nodeId': 3, 'index': 0x6040, 'subIndex': 0,
          'value': [0x06, 0x00], 'timeoutMs': 30,
        },
      ));
      // Loopback delivers our request as the response on 0x583 — we don't
      // inject one, so this times out. Verify the request frame anyway.
      expect(r.status, CommandStatus.failed); // timeout
      expect(transport.sent.first.id, 0x603);
      // 2-byte value: n=2, cmd=0x23 | (2<<2) = 0x2B
      expect(transport.sent.first.data[0], 0x2B);
      expect(transport.sent.first.data[1], 0x40);
      expect(transport.sent.first.data[2], 0x60);
    });

    test('canopen.nmt sends [cs, nodeId] on COB-ID 0x000', () async {
      final transport = InMemoryCanTransport.loopback();
      final adapter = CanAdapter(deviceId: 'bus', transport: transport);
      await adapter.connect();
      final r = await adapter.execute(const Command(
        action: 'canopen.nmt', target: '',
        args: {'cs': 0x01, 'nodeId': 7},
      ));
      expect(r.status, CommandStatus.completed);
      expect(transport.sent.first.id, 0x000);
      expect(transport.sent.first.data, [0x01, 0x07]);
    });

    test('j1939.send_pgn (PDU2) builds 29-bit ID with PGN low byte as PS',
        () async {
      final transport = InMemoryCanTransport.loopback();
      final adapter = CanAdapter(deviceId: 'bus', transport: transport);
      await adapter.connect();
      // PGN 0xFEF1 → PF=0xFE (≥240, PDU2), PS=0xF1.
      final r = await adapter.execute(const Command(
        action: 'j1939.send_pgn', target: '',
        args: {
          'pgn': 0xFEF1, 'priority': 6, 'sa': 0x00,
          'data': [0,0,0,0,0,0,0,0],
        },
      ));
      expect(r.status, CommandStatus.completed);
      final frame = transport.sent.first;
      expect(frame.extended, isTrue);
      expect(frame.id, (6 << 26) | (0xFE << 16) | (0xF1 << 8) | 0x00);
    });

    test('j1939.subscribe_pgn validates pgn argument', () async {
      final transport = InMemoryCanTransport.loopback();
      final adapter = CanAdapter(deviceId: 'bus', transport: transport);
      final bad = await adapter.execute(const Command(
        action: 'j1939.subscribe_pgn', target: '',
      ));
      expect(bad.status, CommandStatus.rejected);
      final ok = await adapter.execute(const Command(
        action: 'j1939.subscribe_pgn', target: '',
        args: {'pgn': 0x00FE40},
      ));
      expect(ok.status, CommandStatus.completed);
    });
  });
}
