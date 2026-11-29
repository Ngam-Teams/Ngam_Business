import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

/// Global Web/PWA image recovery service for Ngam Business.
///
/// On Android Chrome (Flutter Web CanvasKit), backgrounding the tab or switching
/// apps can evict WebGL GPU textures while [PaintingBinding.instance.imageCache]
/// still holds stale handles to dead textures, causing images to render blank.
///
/// Calling [notifyAppResumed] purges both image caches, bumps [resumeEpoch],
/// and walks the active [Element] tree to re-resolve EVERY mounted [Image] and
/// [DecoratedBox] image across the entire app without resetting scroll or forms.
class WebImageRecovery {
  WebImageRecovery._();

  static final ValueNotifier<int> resumeEpoch = ValueNotifier<int>(0);
  static DateTime? _lastResumeAt;

  static void notifyAppResumed() {
    if (!kIsWeb) return;
    final now = DateTime.now();
    if (_lastResumeAt != null &&
        now.difference(_lastResumeAt!).inMilliseconds < 400) {
      return;
    }
    _lastResumeAt = now;

    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    resumeEpoch.value = resumeEpoch.value + 1;

    // Re-resolve every mounted Image & DecorationImage across the entire app
    // so zero screens are left with dead WebGL textures (no scroll/form reset).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final root = WidgetsBinding.instance.rootElement;
      if (root == null) return;
      _refreshImageElements(root);
    });
  }

  static void _refreshImageElements(Element element) {
    final widget = element.widget;
    if (widget is Image) {
      element.didChangeDependencies();
    } else if (widget is DecoratedBox) {
      final dec = widget.decoration;
      if (dec is BoxDecoration && dec.image != null) {
        element.markNeedsBuild();
      }
    }
    element.visitChildren(_refreshImageElements);
  }
}
