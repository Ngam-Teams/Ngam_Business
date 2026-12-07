import 'dart:typed_data';

class ThermalPrinterBridge {
  static Future<String> printReceiptImage({
    required Uint8List pngBytes,
    required int paperWidthMm,
    String title = 'Resit Ngam',
  }) async {
    return 'error:Gunakan aplikasi Web/PWA atau muat turun resit PNG untuk mencetak.';
  }

  static Future<String> printRawBt(String escPosBase64) async {
    return 'error:Mod RawBT hanya disokong pada Android Chrome/PWA.';
  }

  static bool isBluetoothSupported() => false;

  static String getConnectedBluetoothName() => '';

  static Future<String> connectBluetooth() async {
    return 'error:Web Bluetooth hanya disokong pada Chrome (Android/Desktop).';
  }

  static Future<String> printBluetooth(String escPosBase64) async {
    return 'error:Tiada pencetak Bluetooth BLE disambungkan.';
  }
}
