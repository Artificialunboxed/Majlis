import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:livekit_client/livekit_client.dart';

class Media {
  Room? room;
  int _cameraRequest = 0;
  Future<void> stopCapture(int avatar) async {
    try {
      await Future.wait(
          [talk(false), camera(enable: false, blur: true, avatar: avatar)]);
    } catch (_) {
      await leave();
    }
  }

  LocalVideoTrack? video;
  bool talking = false;
  Future<void> _pending = Future.value();
  Future<void> join(String mode, String token) async {
    if (mode != 'private') {
      throw StateError('MEDIA_DISABLED_FOR_MODE');
    }
    await leave();
    final r = Room();
    room = r;
    await r.connect(
        const String.fromEnvironment('LIVEKIT',
            defaultValue: 'ws://10.0.2.2:7880'),
        token);
    await r.localParticipant!.setMicrophoneEnabled(false);
  }

  Future<void> talk(bool down) {
    talking = down;
    return _pending = _pending.catchError((_) {}).then((_) async {
      final p = room?.localParticipant;
      if (p == null) {
        return;
      }
      await p.setMicrophoneEnabled(talking);
      if (!talking) {
        await p.setMicrophoneEnabled(false);
      }
    });
  }

  Future<void> camera(
      {required bool enable, required bool blur, required int avatar}) async {
    final p = room?.localParticipant;
    if (p == null) {
      return;
    }
    final id = ++_cameraRequest;
    final old = await p.setCameraEnabled(false);
    if (old != null) {
      await p.removePublishedTrack(old.sid);
    }
    if (id != _cameraRequest || room?.localParticipant != p) return;
    await video?.stop();
    video = null;
    if (id != _cameraRequest || room?.localParticipant != p) return;
    if (!enable) {
      p.setMetadata(jsonEncode({'privacyMode': 'avatar', 'avatarId': avatar}));
      return;
    }
    final track = await LocalVideoTrack.createCameraTrack();
    try {
      if (blur) {
        final ok = await const MethodChannel('majlis/privacy')
            .invokeMethod<bool>('blur', track.mediaStreamTrack.id);
        if (ok != true) {
          throw StateError('BLUR_UNAVAILABLE');
        }
      }
      if (id != _cameraRequest || room?.localParticipant != p) {
        throw StateError('DISCONNECTED');
      }
      await p.publishVideoTrack(track);
      if (id != _cameraRequest || room?.localParticipant != p) {
        await track.stop();
        return;
      }
      video = track;
    } catch (_) {
      await track.stop();
      rethrow;
    }
  }

  Future<void> leave() async {
    _cameraRequest++;
    final r = room;
    room = null;
    talking = false;
    try {
      await video?.stop();
      video = null;
    } finally {
      await r?.disconnect();
      await r?.dispose();
    }
  }
}
