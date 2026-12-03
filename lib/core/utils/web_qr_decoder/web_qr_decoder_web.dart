import 'dart:js_interop';
import 'dart:typed_data';

@JS('ngamDecodeQrFromBytes')
external JSPromise<JSString?>? _jsDecodeQrFromBytes(JSUint8Array bytes);

/// Decodes a QR/barcode from image bytes on Flutter Web using browser BarcodeDetector
/// with automatic jsQR fallback (defined in web/index.html).
Future<String?> decodeQrFromImageBytesWeb(Uint8List bytes) async {
  try {
    final promise = _jsDecodeQrFromBytes(bytes.toJS);
    if (promise == null) return null;
    final JSString? result = await promise.toDart;
    final String? value = result?.toDart.trim();
    return (value != null && value.isNotEmpty) ? value : null;
  } catch (_) {
    return null;
  }
}
