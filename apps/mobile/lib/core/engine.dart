import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';

typedef MapJson = Map<String, dynamic>;
final _lib = Platform.isIOS
    ? DynamicLibrary.process()
    : DynamicLibrary.open(Platform.isLinux
        ? '../../target/debug/libmajlis_engine.so'
        : 'libmajlis_engine.so');
final _call = _lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
    Pointer<Utf8> Function(Pointer<Utf8>)>('majlis_call');
final _free = _lib.lookupFunction<Void Function(Pointer<Utf8>),
    void Function(Pointer<Utf8>)>('majlis_free');
MapJson engine(MapJson request) {
  final input = jsonEncode(request).toNativeUtf8();
  try {
    final result = _call(input);
    try {
      return jsonDecode(result.toDartString());
    } finally {
      _free(result);
    }
  } finally {
    malloc.free(input);
  }
}

String encode(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
List<int> decode(String raw) => base64Url.decode(base64Url.normalize(raw));
