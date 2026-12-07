import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

@JS('ngamThermalPrinter')
external _NgamThermalPrinterJS? get _jsBridge;

extension type _NgamThermalPrinterJS(JSObject _) implements JSObject {
  external JSPromise<JSString> printImage(
    JSString base64Png,
    JSNumber paperWidthMm,
    JSString title,
  );
  external JSString printRawBt(JSString escPosBase64);
  external JSBoolean isBluetoothSupported();
  external JSString getConnectedBluetoothName();
  external JSPromise<JSString> connectBluetooth();
  external JSPromise<JSString> printBluetooth(JSString escPosBase64);
}

class ThermalPrinterBridge {
  static Future<String> printReceiptImage({
    required Uint8List pngBytes,
    required int paperWidthMm,
    String title = 'Resit Ngam',
  }) async {
    final bridge = _jsBridge;
    if (bridge == null) return 'error:Bridge pencetak tidak ditemui.';
    try {
      final b64 = base64Encode(pngBytes);
      final res = await bridge
          .printImage(b64.toJS, paperWidthMm.toJS, title.toJS)
          .toDart;
      return res.toDart;
    } catch (e) {
      return 'error:$e';
    }
  }

  static Future<String> printRawBt(String escPosBase64) async {
    final bridge = _jsBridge;
    if (bridge == null) return 'error:Bridge pencetak tidak ditemui.';
    try {
      return bridge.printRawBt(escPosBase64.toJS).toDart;
    } catch (e) {
      return 'error:$e';
    }
  }

  static bool isBluetoothSupported() {
    final bridge = _jsBridge;
    if (bridge == null) return false;
    try {
      return bridge.isBluetoothSupported().toDart;
    } catch (_) {
      return false;
    }
  }

  static String getConnectedBluetoothName() {
    final bridge = _jsBridge;
    if (bridge == null) return '';
    try {
      return bridge.getConnectedBluetoothName().toDart;
    } catch (_) {
      return '';
    }
  }

  static Future<String> connectBluetooth() async {
    final bridge = _jsBridge;
    if (bridge == null) return 'error:Bridge pencetak tidak ditemui.';
    try {
      final res = await bridge.connectBluetooth().toDart;
      return res.toDart;
    } catch (e) {
      return 'error:$e';
    }
  }

  static Future<String> printBluetooth(String escPosBase64) async {
    final bridge = _jsBridge;
    if (bridge == null) return 'error:Bridge pencetak tidak ditemui.';
    try {
      final res = await bridge.printBluetooth(escPosBase64.toJS).toDart;
      return res.toDart;
    } catch (e) {
      return 'error:$e';
    }
  }
}
