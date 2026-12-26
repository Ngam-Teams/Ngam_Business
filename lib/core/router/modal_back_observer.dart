// =============================================================================
// modal_back_observer.dart
// Tracks active ModalBottomSheetRoute, DialogRoute, and imperative PageRoutes
// (pushed via Navigator.push rather than GoRouter) globally on rootNavigatorKey
// so pressing Back (Android, iOS, or Web/Chrome PWA) always closes the topmost
// overlay/page first, unwinds tab history cleanly, and never exits the PWA.
// =============================================================================

import 'package:flutter/material.dart';

import 'modal_back_web_stub.dart'
    if (dart.library.js_interop) 'modal_back_web.dart';

class ModalBackNavigatorObserver extends NavigatorObserver {
  ModalBackNavigatorObserver._() {
    registerWebModalBackListener(
      _handleWebBrowserBack,
      isAtRoot: () =>
          _activeModals.isEmpty && !(_canRouterPopCallback?.call() ?? false),
    );
  }

  static final ModalBackNavigatorObserver instance =
      ModalBackNavigatorObserver._();

  int _nextModalId = 1;
  int _nextTabStepId = 1;
  bool _dismissingViaBrowserBack = false;
  final List<({Route<dynamic> route, int id})> _activeModals = [];

  bool Function()? _canRouterPopCallback;
  VoidCallback? _rootShellBackHandler;

  bool get hasActiveModal => _activeModals.isNotEmpty;

  void setCanRouterPop(bool Function() canPop) {
    _canRouterPopCallback = canPop;
  }

  void setRootShellBackHandler(VoidCallback? handler) {
    _rootShellBackHandler = handler;
  }

  void recordWebTabChange() {
    pushWebTabSentinel(_nextTabStepId++);
  }

  bool _isTrackedRoute(Route<dynamic> route) {
    if (route is ModalBottomSheetRoute ||
        route is DialogRoute ||
        route is RawDialogRoute) {
      return true;
    }
    // Imperative Navigator.push(MaterialPageRoute(...)) routes are NOT backed
    // by a GoRouter Page (whose settings is always a Page subclass).
    if (route is PageRoute && route.settings is! Page) {
      return true;
    }
    return false;
  }

  /// Dismisses the topmost active modal or imperative page if any is open.
  /// Returns `true` if dismissal was triggered.
  bool dismissTopModal() {
    if (_activeModals.isEmpty) return false;
    final nav = navigator;
    if (nav == null) return false;
    nav.maybePop();
    return true;
  }

  bool _handleWebBrowserBack() {
    // 1. Always close open modals/dialogs/imperative Navigator.push pages first
    if (_activeModals.isNotEmpty) {
      final nav = navigator;
      if (nav == null) return false;

      final topEntry = _activeModals.last;
      _dismissingViaBrowserBack = true;
      nav.maybePop().then((didPop) {
        _dismissingViaBrowserBack = false;
        // If a non-dismissible dialog/sheet blocked the pop, re-push its sentinel
        // so the next Back press still won't navigate the background page.
        if (!didPop && _activeModals.any((e) => e.id == topEntry.id)) {
          pushWebModalHistorySentinel(topEntry.id);
        }
      }).catchError((_) {
        _dismissingViaBrowserBack = false;
      });
      return true;
    }

    // 2. If GoRouter has stacked routes (e.g. context.push('/product-catalogue')),
    // let GoRouter handle popstate naturally so it pops back to the previous page.
    if (_canRouterPopCallback?.call() ?? false) {
      return false;
    }

    // 3. At shell root (no pushed GoRouter routes): intercept popstate so Chrome
    // never exits the PWA, unwind tab history via _AppShell, and track root guard.
    if (_rootShellBackHandler != null) {
      _rootShellBackHandler!.call();
      onWebRootPopConsumed();
      return true;
    }

    return false;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    if (previousRoute != null && _isTrackedRoute(route)) {
      final id = _nextModalId++;
      _activeModals.add((route: route, id: id));
      pushWebModalHistorySentinel(id);
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    if (oldRoute == null || newRoute == null) return;
    final idx = _activeModals.lastIndexWhere((e) => e.route == oldRoute);
    if (idx >= 0) {
      final existingId = _activeModals[idx].id;
      _activeModals[idx] = (route: newRoute, id: existingId);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    final idx = _activeModals.lastIndexWhere((e) => e.route == route);
    if (idx >= 0) {
      final entry = _activeModals.removeAt(idx);
      if (!_dismissingViaBrowserBack) {
        popWebModalHistorySentinelIfTop(entry.id);
      }
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    final idx = _activeModals.lastIndexWhere((e) => e.route == route);
    if (idx >= 0) {
      final entry = _activeModals.removeAt(idx);
      if (!_dismissingViaBrowserBack) {
        popWebModalHistorySentinelIfTop(entry.id);
      }
    }
  }
}
