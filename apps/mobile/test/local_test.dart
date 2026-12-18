import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:majlis/core/local.dart';
import 'package:majlis/core/engine.dart';
import 'package:majlis/core/packs.dart';
import 'package:crypto/crypto.dart' as hash;

void main() {
  test('reject corrupted bytes before unpacking', () async {
    final item = {
      'sha256': hash.sha256.convert([1, 2]).toString(),
      'sizeBytes': 2
    };
    await expectLater(Packs(Directory.systemTemp, '').verify([1, 3], item),
        throwsFormatException);
  });
  test('signed offline pass and four independent sockets without media',
      () async {
    final algo = Ed25519();
    final keys = await algo.newKeyPair();
    final pub = encode((await keys.extractPublicKey()).bytes);
    final t = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final bytes = utf8.encode(jsonEncode({
      'userId': 'a',
      'tier': 'host',
      'issuedAt': t,
      'expiresAt': t + 604800
    }));
    final cert = {
      'payload': encode(bytes),
      'signature': encode((await algo.sign(bytes, keyPair: keys)).bytes)
    };
    expect(await validPass(cert, pub, 'a', t + 604800), false);
    expect(await validPass(cert, pub, 'b', t), false);
    expect(
        await validPass(
            {...cert, 'signature': encode(List.filled(64, 0))}, pub, 'a', t),
        false);
    final host = LocalHost();
    var stopped = false;
    final invite = await host.start(
        cert: cert,
        key: pub,
        uid: 'a',
        ip: '127.0.0.1',
        game: 'ludo',
        players: 4,
        advertise: false,
        stopMedia: () async {
          stopped = true;
        });
    expect(stopped, true);
    expect(validInvite(invite), false);
    expect(validInvite(Uri.parse('majlis://local?ip=192.168.1.21&pin=123456')),
        true);
    expect(
        validInvite(Uri.parse('majlis://local?ip=1.2.3.4&pin=123456')), false);
    expect(validInvite(Uri.parse('majlis://local?ip=10.1.1.1&pin=123')), false);
    expect(invite.queryParameters.containsKey('sig'), false);
    await expectLater(connectLocal(invite, ticket: 'invalid'),
        throwsA(isA<WebSocketException>()));
    expect(host.tickets, isEmpty);
    final clients = <WebSocket>[];
    final streams = <StreamIterator<dynamic>>[];
    addTearDown(() async {
      for (final c in clients) {
        await c.close();
      }
      await host.close();
    });
    for (int i = 0; i < 4; i++) {
      final client = await connectLocal(invite);
      clients.add(client);
      final stream = StreamIterator(client);
      streams.add(stream);
      expect(await stream.moveNext(), true);
      expect(jsonDecode(stream.current)['payload']['player'], i);
    }
    clients[0].add(
        jsonEncode({'type': 'PLAYER_ACTION', 'seq': 0, 'payload': 'Roll'}));
    int? roll;
    for (final stream in streams) {
      expect(await stream.moveNext(), true);
      final data = jsonDecode(stream.current);
      expect(data['seq'], 1);
      roll ??= data['payload']['pending'];
      expect(data['payload']['pending'], roll);
      expect(roll, inInclusiveRange(1, 6));
    }

    final ticket = jsonDecode(streams[2].current)['ticket'] as String;
    await clients[2].close();
    await streams[2].moveNext();
    for (int i = 0; i < 50 && host.sockets.containsKey(2); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(host.sockets.containsKey(2), isFalse);
    final restored = await connectLocal(invite, ticket: ticket);
    clients.add(restored);
    final updates = StreamIterator(restored);
    expect(await updates.moveNext(), true);
    final sync = jsonDecode(updates.current);
    expect(sync['ticket'], ticket);
    expect(sync['payload']['player'], 2);
    expect(sync['payload']['pending'], roll);
    expect(sync['seq'], 1);
  });
}
