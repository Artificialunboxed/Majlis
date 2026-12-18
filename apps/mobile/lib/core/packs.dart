import 'dart:io';
import 'package:dio/dio.dart';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' as hash;
import 'package:cryptography/cryptography.dart';
import 'engine.dart';

class Packs {
  Packs(this.root, this.key);
  final Directory root;
  final String key;
  final client = Dio();
  final active = <String, CancelToken>{};
  Directory dir(MapJson item) {
    final id = item['gameId'], version = item['version'];
    if (!RegExp(r'^[a-z0-9_]+$').hasMatch(id) ||
        !RegExp(r'^\d+\.\d+\.\d+$').hasMatch(version)) {
      throw const FormatException();
    }
    return Directory('${root.path}/$id/$version');
  }

  Future<void> uninstall(MapJson item) async {
    final d = dir(item);
    if (await d.exists()) {
      await d.delete(recursive: true);
    }
  }

  Future<void> verify(List<int> bytes, MapJson item) async {
    if (bytes.length != item['sizeBytes'] ||
        hash.sha256.convert(bytes).toString() != item['sha256']) {
      throw const FormatException('SHA-256');
    }
    final valid = await Ed25519().verify(bytes,
        signature: Signature(decode(item['signature']),
            publicKey:
                SimplePublicKey(decode(key), type: KeyPairType.ed25519)));
    if (!valid) {
      throw const FormatException('signature');
    }
  }

  Future<void> download(MapJson item, void Function(double) progress) async {
    final d = dir(item);
    final id = item['gameId'];
    if (active.containsKey(id) || await d.exists()) {
      return;
    }
    final cancel = active[id] = CancelToken();
    final part = File('${d.path}.part');
    final temp = Directory('${d.path}.tmp');
    try {
      await d.parent.create(recursive: true);
      final int size = item['sizeBytes'];
      if (size <= 0 || size > 40000000) {
        throw const FormatException();
      }
      final offset = await part.exists() ? await part.length() : 0;
      if (offset < size) {
        final res = await client.get<ResponseBody>(item['cdnUrl'],
            options: Options(
                responseType: ResponseType.stream,
                headers: {'Range': 'bytes=$offset-'}),
            cancelToken: cancel);
        var received = res.statusCode == 206 ? offset : 0;
        final sink = part.openWrite(
            mode: received == 0 ? FileMode.write : FileMode.append);
        try {
          await for (final chunk in res.data!.stream) {
            received += chunk.length;
            if (received > size) {
              throw const FormatException();
            }
            sink.add(chunk);
            progress(received / size);
          }
        } finally {
          await sink.close();
        }
      }
      final bytes = await part.readAsBytes();
      await verify(bytes, item);
      final archive = ZipDecoder().decodeBytes(bytes, verify: true);
      await temp.create();
      var total = 0;
      for (final file in archive) {
        total += file.size;
        if (total > 80000000 ||
            !file.isFile ||
            file.isSymbolicLink ||
            !RegExp(r'^(meta\.json|(textures/[\w@-]+\.webp|audio/[\w-]+\.(opus|m4a)|data/[\w-]+\.json))$')
                .hasMatch(file.name)) {
          throw const FormatException('asset');
        }
        final target = File('${temp.path}/${file.name}');
        await target.parent.create(recursive: true);
        await target.writeAsBytes(file.content);
      }
      await temp.rename(d.path);
      await part.delete();
    } on FormatException {
      if (await part.exists()) {
        await part.delete();
      }
      rethrow;
    } finally {
      active.remove(id);
      if (await temp.exists()) {
        await temp.delete(recursive: true);
      }
    }
  }
}
