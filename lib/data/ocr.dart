import 'package:flutter/services.dart';

/// Reads the words in a picture (PNG, JPEG); null where the device cannot.
typedef PictureReader = Future<String?> Function(Uint8List picture);

const _channel = MethodChannel('io.ontola.openmeeting/ocr');

/// The words in [picture], read by the device itself: Apple's Vision on iOS and
/// macOS, the ML Kit model inside the app on Android. The picture does not
/// leave the device. Null on the other platforms.
Future<String?> recognizeText(Uint8List picture) async {
  try {
    return await _channel.invokeMethod<String>('recognize', picture);
  } on MissingPluginException {
    return null;
  }
}

/// Whether [recognizeText] works on this device.
Future<bool> canRecognizeText() async {
  try {
    return await _channel.invokeMethod<bool>('available') ?? false;
  } on MissingPluginException {
    return false;
  }
}
