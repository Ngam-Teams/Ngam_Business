import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:flutter/foundation.dart';

@JS('window')
external JSObject get _window;

@JS('compressVideoWeb')
external void _jsCompressVideoWeb(
  JSString blobUrl,
  JSNumber maxW,
  JSNumber maxH,
  JSNumber bitrate,
  JSFunction onProgress,
  JSFunction onDone,
  JSFunction onError,
);

Future<Uint8List?> compressVideoWeb({
  required String blobUrl,
  required Uint8List originalBytes,
  void Function(double progress)? onProgress,
}) async {
  // If original file is already lightweight (under 6MB), no need to re-encode
  if (originalBytes.lengthInBytes <= 6 * 1024 * 1024) {
    debugPrint('[WebCompress] File is already under 6MB, using original bytes.');
    return originalBytes;
  }

  if (!_window.hasProperty('compressVideoWeb'.toJS).toDart) {
    return originalBytes;
  }

  final completer = Completer<Uint8List?>();

  try {
    final progressCb = ((JSAny? p) {
      if (onProgress != null && p != null && p.isA<JSNumber>()) {
        onProgress((p as JSNumber).toDartDouble);
      }
    }).toJS;

    final doneCb = ((JSAny? bytes, JSAny? mime) {
      if (completer.isCompleted) return;
      if (bytes != null && bytes.isA<JSUint8Array>()) {
        completer.complete((bytes as JSUint8Array).toDart);
      } else {
        completer.complete(originalBytes);
      }
    }).toJS;

    final errorCb = ((JSAny? err) {
      if (completer.isCompleted) return;
      debugPrint('[WebCompress] Transcode error: $err');
      completer.complete(null);
    }).toJS;

    _jsCompressVideoWeb(
      blobUrl.toJS,
      720.toJS,
      1280.toJS,
      1500000.toJS,
      progressCb,
      doneCb,
      errorCb,
    );
  } catch (e) {
    debugPrint('[WebCompress] JS call failed: $e');
    if (!completer.isCompleted) completer.complete(null);
  }

  return completer.future;
}
