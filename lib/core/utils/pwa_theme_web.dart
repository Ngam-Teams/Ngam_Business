// =============================================================================
// pwa_theme_web.dart
// Web/WASM implementation — calls window.updatePwaThemeColor via dart:js_interop
// so Android Chrome / Safari PWA status bar matches the active Light/Dark theme.
// =============================================================================

import 'dart:js_interop';

@JS('updatePwaThemeColor')
external void _updatePwaThemeColor(JSBoolean isDark);

void syncPwaThemeColor(bool isDark) {
  try {
    _updatePwaThemeColor(isDark.toJS);
  } catch (_) {}
}
