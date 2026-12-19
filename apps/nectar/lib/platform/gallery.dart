// A copy of each bill photo taken in Nectar goes into the phone's gallery
// (Pictures/Nectar), so the photo is never only inside the app.

import 'dart:io';

import 'package:flutter/services.dart';

import '../state/app_state.dart';

const _channel = MethodChannel('nectar/photo');

/// Saves [bytes] to Pictures/Nectar on an Android phone, when the setting
/// is on (it is unless turned off). True if it was saved.
Future<bool> keepInGallery(AppState s, Uint8List bytes, {String? ext}) async {
  if (!Platform.isAndroid || !s.galleryCopy) return false;
  final now = s.clock();
  String two(int n) => n.toString().padLeft(2, '0');
  final name =
      'Nectar bill ${now.year}-${two(now.month)}-${two(now.day)} '
      '${two(now.hour)}${two(now.minute)}${two(now.second)}.${ext ?? 'jpg'}';
  try {
    return await _channel.invokeMethod<bool>('saveToGallery', {
          'bytes': bytes,
          'name': name,
        }) ??
        false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}
