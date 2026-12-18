import 'dart:async';
import 'package:flutter/services.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:cryptography/cryptography.dart';
import 'package:bonsoir/bonsoir.dart';
import 'package:flutter_ble_peripheral/flutter_ble_peripheral.dart';
import 'engine.dart';

Future<bool> validPass(MapJson cert, String key, String uid, int now) async {
  try {
    final bytes = decode(cert['payload']);
    final ok = await Ed25519().verify(bytes,
        signature: Signature(decode(cert['signature']),
            publicKey:
                SimplePublicKey(decode(key), type: KeyPairType.ed25519)));
    if (!ok) {
      return false;
    }
    final MapJson p = jsonDecode(utf8.decode(bytes));
    return p['userId'] == uid &&
        p['tier'] == 'host' &&
        p['issuedAt'] <= now &&
        p['expiresAt'] > now &&
        p['expiresAt'] - p['issuedAt'] <= 604800;
  } catch (_) {
    return false;
  }
}

class LocalHost {
  final _rng = Random.secure();
  late final pin = (100000 + _rng.nextInt(900000)).toString();
  final sockets = <int, WebSocket>{};
  final _joining = <int>{};
  final tickets = <String, int>{};
  HttpServer? server;
  BonsoirBroadcast? broadcast;
  FlutterBlePeripheral? ble;
  final clock = Stopwatch();
  static const uuid = '6E400001-B5A3-F393-E0A9-E50E24DCCA9E';
  Future<Uri> start(
      {required MapJson cert,
      required String key,
      required String uid,
      required String ip,
      required String game,
      required int players,
      required Future<void> Function() stopMedia,
      bool advertise = true}) async {
    if (!await validPass(
        cert, key, uid, DateTime.now().millisecondsSinceEpoch ~/ 1000)) {
      throw StateError('PASS_REQUIRED');
    }
    await stopMedia();
    final initial = engine({
      'game': game,
      'players': players,
      'seed': _rng.nextInt(1 << 32),
      'player': 0
    });
    if (initial.containsKey('error')) {
      throw StateError('GAME');
    }
    server = await HttpServer.bind(ip, 49152);
    clock.start();
    server!.listen((r) async {
      if (r.uri.path != '/table' ||
          r.uri.queryParameters['pin'] != pin ||
          !WebSocketTransformer.isUpgradeRequest(r)) {
        r.response.statusCode = 403;
        await r.response.close();
        return;
      }
      final ticket = r.uri.queryParameters['ticket'];
      if (ticket != null && !tickets.containsKey(ticket)) {
        r.response.statusCode = 403;
        await r.response.close();
        return;
      }
      final seat = tickets[ticket] ??
          List.generate(players, (i) => i).firstWhere(
              (i) => !tickets.containsValue(i),
              orElse: () => players);
      if (seat >= players || sockets.containsKey(seat) || !_joining.add(seat)) {
        r.response.statusCode = 409;
        await r.response.close();
        return;
      }
      final token = tickets.containsKey(ticket)
          ? ticket!
          : encode(List.generate(16, (_) => _rng.nextInt(256)));
      tickets[token] = seat;
      late WebSocket ws;
      try {
        ws = await WebSocketTransformer.upgrade(r);
        ws.pingInterval = const Duration(seconds: 10);
        sockets[seat] = ws;
      } catch (_) {
        if (ticket == null) tickets.remove(token);
        return;
      } finally {
        _joining.remove(seat);
      }
      void sync(int p, WebSocket s) {
        final view = engine({'player': p});
        s.add(jsonEncode({
          'type': 'STATE_SYNC',
          'payload': view,
          'seq': view['seq'],
          'ticket': tickets.keys.firstWhere((k) => tickets[k] == p)
        }));
      }

      sync(seat, ws);
      try {
        await for (final msg in ws) {
          if (msg is! String || msg.length > 2048) {
            throw const FormatException();
          }
          final MapJson e = jsonDecode(msg);
          if (e['type'] != 'PLAYER_ACTION' ||
              e.length != 3 ||
              e['seq'] != engine({'player': seat})['seq'] ||
              e['payload'] == null) {
            throw const FormatException();
          }
          final res = engine({
            'player': seat,
            'action': e['payload'],
            'elapsed': clock.elapsedMilliseconds
          });
          if (res['error'] != null) {
            throw const FormatException();
          }
          clock.reset();
          sockets.forEach(sync);
        }
      } catch (_) {
        await ws.close(4003, '4003_CHAT_DISABLED');
      } finally {
        sockets.remove(seat);
      }
    });
    if (advertise) {
      broadcast = BonsoirBroadcast(
          service: BonsoirService(
              name: 'Majlis $pin',
              type: '_majlis._tcp',
              port: 49152,
              attributes: {
            'roomPin': pin,
            'ip': ip,
            'hostName': 'Majlis',
            'gameId': game,
            'playersCount': '1',
            'maxPlayers': '$players',
            'appVer': '2.0.0'
          }));
      try {
        await broadcast!.ready;
        await broadcast!.start();
      } catch (_) {
        broadcast = null;
      }
      try {
        if (Platform.isIOS ||
            await beacon.invokeMethod<bool>('permissions') == true) {
          final n = int.parse(pin);
          final suffix = int.parse(ip.split('.').last);
          ble = FlutterBlePeripheral();
          await ble!.start(
              advertiseData: AdvertiseData(
                  serviceUuid: uuid,
                  localName: '$pin-$suffix',
                  manufacturerId: Platform.isAndroid ? 65535 : null,
                  manufacturerData: Platform.isAndroid
                      ? Uint8List.fromList([n >> 16, n >> 8, n, suffix])
                      : null));
        }
      } catch (_) {
        ble = null;
      }
    }
    return Uri(
        scheme: 'majlis',
        host: 'local',
        queryParameters: {'ip': ip, 'port': '49152', 'pin': pin, 'game': game});
  }

  Future<void> close() async {
    await server?.close(force: true);
    for (final ws in sockets.values.toList()) {
      await ws.close();
    }
    await broadcast?.stop();
    await ble?.stop();
    clock.stop();
  }
}

bool privateAddress(String ip) {
  final addr = InternetAddress.tryParse(ip);
  if (addr == null || addr.type != InternetAddressType.IPv4) {
    return false;
  }
  final b = addr.rawAddress;
  return b[0] == 10 ||
      b[0] == 192 && b[1] == 168 ||
      b[0] == 172 && b[1] >= 16 && b[1] <= 31;
}

bool validInvite(Uri invite, {bool loopback = false}) {
  final ip = invite.queryParameters['ip'] ?? '';
  return invite.scheme == 'majlis' &&
      invite.host == 'local' &&
      invite.userInfo.isEmpty &&
      (privateAddress(ip) || loopback && ip == '127.0.0.1') &&
      RegExp(r'^[1-9][0-9]{5}$').hasMatch(invite.queryParameters['pin'] ?? '');
}

Future<WebSocket> connectLocal(Uri invite, {String? ticket}) {
  if (!validInvite(invite, loopback: true)) {
    throw const FormatException();
  }
  return WebSocket.connect(Uri(
      scheme: 'ws',
      host: invite.queryParameters['ip'],
      port: 49152,
      path: '/table',
      queryParameters: {
        'pin': invite.queryParameters['pin'],
        if (ticket != null) 'ticket': ticket
      }).toString());
}

const beacon = MethodChannel('majlis/ble');

class Radar {
  bool closed = false;
  Future<void> stop() async {
    closed = true;
    beacon.setMethodCallHandler(null);
    try {
      await beacon.invokeMethod('stop');
    } on PlatformException catch (_) {}
    try {
      await scan.stop();
    } catch (_) {}
  }

  Future<void> bluetooth(void Function(Uri) found) async {
    try {
      final ips = (await NetworkInterface.list(type: InternetAddressType.IPv4))
          .expand((n) => n.addresses)
          .map((a) => a.address)
          .where(privateAddress);
      if (closed) {
        return;
      }
      beacon.setMethodCallHandler((call) async {
        if (call.method != 'found' || closed) {
          return;
        }
        final parts = RegExp(r'^([1-9][0-9]{5})-([0-9]{1,3})$')
            .firstMatch(call.arguments as String);
        if (parts == null || int.parse(parts[2]!) > 254) {
          return;
        }
        for (final ip in ips) {
          final host = ip.substring(0, ip.lastIndexOf('.') + 1) + parts[2]!;
          found(Uri(
              scheme: 'majlis',
              host: 'local',
              queryParameters: {'ip': host, 'pin': parts[1]!}));
        }
      });
      if ((Platform.isIOS ||
              await beacon.invokeMethod<bool>('permissions') == true) &&
          !closed) {
        await beacon.invokeMethod('scan');
      }
    } on PlatformException catch (_) {}
  }

  final scan = BonsoirDiscovery(type: '_majlis._tcp');
  Future<void> start(void Function(Uri) found) async {
    unawaited(bluetooth(found));
    await scan.ready;
    if (closed) {
      return;
    }
    scan.eventStream!.listen((event) {
      final s = event.service;
      if (s == null) {
        return;
      }
      if (event.type == BonsoirDiscoveryEventType.discoveryServiceFound) {
        s.resolve(scan.serviceResolver);
      }
      if (event.type == BonsoirDiscoveryEventType.discoveryServiceResolved) {
        final a = s.attributes;
        if (a.containsKey('ip') && a.containsKey('roomPin')) {
          found(Uri(
              scheme: 'majlis',
              host: 'local',
              queryParameters: {'ip': a['ip']!, 'pin': a['roomPin']!}));
        }
      }
    });
    await scan.start();
  }
}
