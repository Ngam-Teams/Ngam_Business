import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

/// Shared Web/PWA image recovery helper for Ngam Business.
///
/// On Android Chrome (Flutter Web CanvasKit), backgrounding the tab or switching
/// apps can evict WebGL GPU textures while [PaintingBinding.instance.imageCache]
/// still holds stale handles to dead textures, causing images to render blank.
/// Purging both caches and bumping [resumeEpoch] forces a clean instant repaint
/// from the browser's HTTP disk cache.
class WebImageRecovery {
  WebImageRecovery._();

  static final ValueNotifier<int> resumeEpoch = ValueNotifier<int>(0);

  static void notifyAppResumed() {
    if (kIsWeb) {
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      resumeEpoch.value = resumeEpoch.value + 1;
    }
  }
}
