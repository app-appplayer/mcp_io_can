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
}
