import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/pwa_theme_bridge.dart';

/// Persisted Dark / Light / System ThemeMode controller for Ngam Business.
/// Syncs the PWA/mobile status bar overlay immediately on every change.
class BusinessThemeController extends ValueNotifier<ThemeMode> {
  BusinessThemeController._() : super(ThemeMode.dark);

  static final BusinessThemeController instance = BusinessThemeController._();
  static const String _prefKey = 'ngam_biz_theme_mode';

  bool get isDarkEffective {
    if (value == ThemeMode.dark) return true;
    if (value == ThemeMode.light) return false;
    return ui.PlatformDispatcher.instance.platformBrightness == Brightness.dark;
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefKey);
      switch (saved) {
        case 'light':
          value = ThemeMode.light;
          break;
        case 'system':
          value = ThemeMode.system;
          break;
        default:
          value = ThemeMode.dark;
      }
    } catch (_) {
      value = ThemeMode.dark;
    }
    applyAppThemeOverlay(isDarkEffective);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (value == mode) return;
    value = mode;
    applyAppThemeOverlay(isDarkEffective);
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = mode == ThemeMode.light
          ? 'light'
          : (mode == ThemeMode.system ? 'system' : 'dark');
      await prefs.setString(_prefKey, raw);
    } catch (_) {}
  }

  void syncSystemOverlay() {
    applyAppThemeOverlay(isDarkEffective);
  }
}
