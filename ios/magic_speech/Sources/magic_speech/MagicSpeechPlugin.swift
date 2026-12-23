import Flutter
import Speech

/// Speech's iOS half: answers `isAvailable` on `magic_speech/on_device` for the
/// locale that comes with the call.
///
/// Creating a recogniser asks for no permission.
public final class MagicSpeechPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "magic_speech/on_device",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(MagicSpeechPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "isAvailable", let localeId = call.arguments as? String else {
      result(FlutterMethodNotImplemented)
      return
    }

    let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeId))
    result(recognizer?.supportsOnDeviceRecognition ?? false)
  }
}
