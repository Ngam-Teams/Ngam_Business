// =============================================================================
// modal_back_web.dart
// Web/PWA (WASM-safe dart:js_interop) implementation that intercepts
// browser/Android-Chrome Back gestures in capture phase so open BottomSheets
// & Dialogs close BEFORE GoRouter navigates away from the underlying page.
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

bool _listenerRegistered = false;
int _ignoreNextPopStates = 0;
bool Function()? _onBrowserBackCallback;

int? _readCurrentSentinelId() {
  try {
    final state = _history.getProperty('state'.toJS);
    if (state != null && state.isA<JSObject>()) {
      final raw = (state as JSObject).getProperty(_kModalStateKey.toJS);
      if (raw != null && raw.isA<JSNumber>()) {
        return (raw as JSNumber).toDartInt;
      }
    }
  } catch (_) {}
  return null;
}

void registerWebModalBackListener(bool Function() onBrowserBack) {
  _onBrowserBackCallback = onBrowserBack;
  if (_listenerRegistered) return;
  _listenerRegistered = true;

  // Use capture phase (useCapture: true) so we run BEFORE Flutter's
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
      // Stop GoRouter from navigating the background page!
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
    final href = (_location.getProperty('href'.toJS) as JSString?) ?? ''.toJS;
    _history.callMethod('pushState'.toJS, stateObj, ''.toJS, href);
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
