// =============================================================================
// modal_back_web.dart
// Web/PWA (WASM-safe dart:js_interop) implementation that intercepts
// browser/Android-Chrome Back gestures in capture phase so:
//   1. Open BottomSheets, Dialogs, and imperative Navigator.push pages close
//      BEFORE GoRouter navigates away from the underlying page.
//   2. GoRouter subpages pop back cleanly to the previous page.
//   3. At the shell root, tab history unwinds cleanly to Home and NEVER closes
//      the PWA abruptly on single or double Back swipe.
// =============================================================================

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('window')
external JSObject get _window;

@JS('window.history')
external JSObject get _history;

@JS('window.location')
external JSObject get _location;

const String _kModalStateKey = 'ngam_modal_id';
const String _kTabSentinelKey = 'ngam_biz_tab_step';
const String _kRootGuardKey = 'ngam_biz_root_guard';

bool _listenerRegistered = false;
int _rootGuardCount = 0;
int _tabSentinelCount = 0;
int _ignoreNextPopStates = 0;
bool Function()? _onBrowserBackCallback;
bool Function()? _isAtRootCallback;

JSObject? _readCurrentState() {
  try {
    final state = _history.getProperty('state'.toJS);
    if (state != null && state.isA<JSObject>()) {
      return state as JSObject;
    }
  } catch (_) {}
  return null;
}

int? _readCurrentSentinelId() {
  final state = _readCurrentState();
  if (state == null) return null;
  try {
    final raw = state.getProperty(_kModalStateKey.toJS);
    if (raw != null && raw.isA<JSNumber>()) {
      return (raw as JSNumber).toDartInt;
    }
  } catch (_) {}
  return null;
}

String _currentHref() {
  try {
    final href = _location.getProperty('href'.toJS);
    if (href != null && href.isA<JSString>()) {
      return (href as JSString).toDart;
    }
  } catch (_) {}
  return '/';
}

void _pushRootGuardState() {
  try {
    final stateObj = JSObject();
    stateObj.setProperty(_kRootGuardKey.toJS, true.toJS);
    _history.callMethod('pushState'.toJS, stateObj, ''.toJS, _currentHref().toJS);
  } catch (_) {}
}

void onWebRootPopConsumed() {
  if (_tabSentinelCount > 0) {
    _tabSentinelCount--;
  } else if (_rootGuardCount > 0) {
    _rootGuardCount--;
  }
  // Only push a fallback non-gesture guard when all gesture-backed entries are
  // exhausted (leaving _rootGuardCount = 0 so the next tap re-arms 2 genuine
  // gesture-backed guards).
  if (_tabSentinelCount == 0 && _rootGuardCount == 0) {
    _pushRootGuardState();
  }
}

void registerWebModalBackListener(
  bool Function() onBrowserBack, {
  bool Function()? isAtRoot,
}) {
  _onBrowserBackCallback = onBrowserBack;
  _isAtRootCallback = isAtRoot;
  if (_listenerRegistered) return;
  _listenerRegistered = true;

  // Arm up to 2 user-gesture-activated root guards ONLY while at the shell root
  // (never on top of a pushed GoRouter subpage or open modal) so Chrome's
  // History Manipulation Intervention never skips them and rapid double-back
  // never exits the PWA.
  final gestureArm = ((JSAny? _) {
    if (!(_isAtRootCallback?.call() ?? false)) return;
    if (_rootGuardCount >= 2) return;
    _pushRootGuardState();
    _rootGuardCount++;
  }).toJS;

  try {
    _window.callMethod('addEventListener'.toJS, 'pointerdown'.toJS, gestureArm, true.toJS);
    _window.callMethod('addEventListener'.toJS, 'keydown'.toJS, gestureArm, true.toJS);
  } catch (_) {}

  // Capture phase (useCapture: true) so we run BEFORE Flutter's
  // BrowserHistory / GoRouter popstate listener.
  final listener = ((JSAny? event) {
    if (_ignoreNextPopStates > 0) {
      _ignoreNextPopStates--;
      if (event != null && event.isA<JSObject>()) {
        (event as JSObject).callMethod('stopImmediatePropagation'.toJS);
      }
      return;
    }

    final handled = _onBrowserBackCallback?.call() ?? false;
    if (handled && event != null && event.isA<JSObject>()) {
      // Stop GoRouter from navigating the background page or exiting!
      (event as JSObject).callMethod('stopImmediatePropagation'.toJS);
    }
  }).toJS;

  try {
    _window.callMethod('addEventListener'.toJS, 'popstate'.toJS, listener, true.toJS);
  } catch (_) {}
}

void pushWebModalHistorySentinel(int modalId) {
  try {
    final stateObj = JSObject();
    stateObj.setProperty(_kModalStateKey.toJS, modalId.toJS);
    _history.callMethod('pushState'.toJS, stateObj, ''.toJS, _currentHref().toJS);
  } catch (_) {}
}

void popWebModalHistorySentinelIfTop(int modalId) {
  // Run in microtask so if the same tap handler also called context.push/go,
  // window.history.state will already belong to the new route and we won't
  // accidentally pop the new route.
  Future.microtask(() {
    try {
      if (_readCurrentSentinelId() == modalId) {
        _ignoreNextPopStates++;
        _history.callMethod('back'.toJS);
      }
    } catch (_) {}
  });
}

void pushWebTabSentinel(int tabStepId) {
  try {
    if (_rootGuardCount == 0) {
      _pushRootGuardState();
      _rootGuardCount = 1;
    }
    final stateObj = JSObject();
    stateObj.setProperty(_kTabSentinelKey.toJS, tabStepId.toJS);
    _history.callMethod('pushState'.toJS, stateObj, ''.toJS, _currentHref().toJS);
    _tabSentinelCount++;
  } catch (_) {}
}
