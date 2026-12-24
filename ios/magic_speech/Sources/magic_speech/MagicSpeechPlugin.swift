import AVFoundation
import Flutter
import Speech

/// Speech's iOS half, on the `magic_speech` channel.
///
/// It opens one microphone at a time and reports what it hears as `words` and
/// `end`, each with the id of the listen. When a listen ends, and with which
/// words, is decided in Dart.
public final class MagicSpeechPlugin: NSObject, FlutterPlugin {
  private let channel: FlutterMethodChannel
  private var current: Listen?

  private init(channel: FlutterMethodChannel) {
    self.channel = channel
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "magic_speech",
      binaryMessenger: registrar.messenger()
    )
    let plugin = MagicSpeechPlugin(channel: channel)
    registrar.addMethodCallDelegate(plugin, channel: channel)

    // Only a published plugin is told that its engine goes away.
    registrar.publish(plugin)
  }

  public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
    close()
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "reset":
      close()
      result(nil)
    case "isSupported":
      result(Listen.recognizer(for: call.arguments as! String) != nil)
    case "hasPermission":
      result(
        SFSpeechRecognizer.authorizationStatus() == .authorized
          && AVAudioSession.sharedInstance().recordPermission == .granted)
    case "prepare":
      prepare(result)
    case "listen":
      let arguments = call.arguments as! [String: Any]
      listen(
        id: arguments["id"] as! Int,
        localeId: arguments["localeId"] as! String,
        milliseconds: arguments["listenFor"] as! Int,
        result)
    case "stop":
      if current?.id == call.arguments as? Int { current?.stop() }
      result(nil)
    case "cancel":
      if current?.id == call.arguments as? Int { close() }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Asks for speech recognition, then for the microphone. iOS shows a prompt
  /// for the one the person has not answered yet, and repeats the answer to the
  /// other. Speech recognition that a restriction on the phone rules out is
  /// nothing the person refused, or could allow in the app's settings.
  private func prepare(_ result: @escaping FlutterResult) {
    SFSpeechRecognizer.requestAuthorization { status in
      DispatchQueue.main.async {
        guard status == .authorized else {
          result(status == .restricted ? "unavailable" : "denied")
          return
        }

        AVAudioSession.sharedInstance().requestRecordPermission { isGranted in
          DispatchQueue.main.async { result(isGranted ? "granted" : "denied") }
        }
      }
    }
  }

  private func listen(
    id: Int, localeId: String, milliseconds: Int, _ result: @escaping FlutterResult
  ) {
    close()

    guard let listen = Listen(id: id, localeId: localeId) else {
      result(refusal("unavailable", "The phone does not recognise this language on the device."))
      return
    }

    listen.onWords = { [weak self] words, isFinal in
      self?.report(
        id, "words", ["id": id, "words": words, "isFinal": isFinal], isLast: isFinal)
    }
    listen.onEnd = { [weak self] failure in
      self?.report(id, "end", ["id": id, "failure": failure as Any], isLast: true)
    }

    do {
      try listen.start(for: .milliseconds(milliseconds))
    } catch {
      result(refusal("interrupted", error.localizedDescription))
      return
    }

    current = listen
    result(nil)
  }

  private func refusal(_ code: String, _ message: String) -> FlutterError {
    FlutterError(code: code, message: message, details: nil)
  }

  /// Passes on what the listen `id` says, unless it is no longer the current one.
  private func report(_ id: Int, _ method: String, _ arguments: [String: Any], isLast: Bool) {
    guard current?.id == id else { return }

    if isLast { close() }
    channel.invokeMethod(method, arguments: arguments)
  }

  private func close() {
    current?.cancel()
    current = nil
  }
}
