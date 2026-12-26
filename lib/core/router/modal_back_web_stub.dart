// =============================================================================
// modal_back_web_stub.dart
// Non-web stub for modal, imperative route & shell-root back interception.
// =============================================================================

void registerWebModalBackListener(
  bool Function() onBrowserBack, {
  bool Function()? isAtRoot,
}) {}

void pushWebModalHistorySentinel(int modalId) {}

void popWebModalHistorySentinelIfTop(int modalId) {}

void pushWebTabSentinel(int tabStepId) {}

void onWebRootPopConsumed() {}
