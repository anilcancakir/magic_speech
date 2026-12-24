import AVFoundation
import Speech

#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif

/// Speech's half on iOS and macOS, on the `magic_speech` channel.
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
    #if os(iOS)
      let messenger = registrar.messenger()
    #else
      let messenger = registrar.messenger
    #endif
    let channel = FlutterMethodChannel(name: "magic_speech", binaryMessenger: messenger)
    let plugin = MagicSpeechPlugin(channel: channel)
    registrar.addMethodCallDelegate(plugin, channel: channel)

    // Only a published plugin is told that its engine goes away.
    #if os(iOS)
      registrar.publish(plugin)
    #endif
  }

  #if os(iOS)
    public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
      close()
    }
  #else
    /// macOS tells no plugin that its engine goes away, it only lets go of it.
    deinit { close() }
  #endif

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "reset":
      close()
      result(nil)
    case "isSupported":
      result(Listen.recognizer(for: call.arguments as! String) != nil)
    case "hasPermission":
      result(SFSpeechRecognizer.authorizationStatus() == .authorized && mayRecord)
    case "prepare":
      prepare(result)
    case "listen":
      let arguments = call.arguments as! [String: Any]
      listen(
        id: arguments["id"] as! Int,
        localeId: arguments["localeId"] as! String,
        milliseconds: arguments["listenFor"] as! Int,
        settings: SpeechSettings(arguments),
        reportsLevels: arguments["levels"] as! Bool,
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

  /// Asks for speech recognition, then for the microphone. The system shows a prompt
  /// for the one the person has not answered yet, and repeats the answer to the
  /// other. What a restriction on the device rules out is nothing the person
  /// refused, or could allow in the app's settings.
  private func prepare(_ result: @escaping FlutterResult) {
    SFSpeechRecognizer.requestAuthorization { status in
      DispatchQueue.main.async {
        guard status == .authorized else {
          result(status == .restricted ? "unavailable" : "denied")
          return
        }

        self.prepareMicrophone(result)
      }
    }
  }

  #if os(iOS)
    private var mayRecord: Bool { AVAudioSession.sharedInstance().recordPermission == .granted }

    private func prepareMicrophone(_ result: @escaping FlutterResult) {
      AVAudioSession.sharedInstance().requestRecordPermission { isGranted in
        DispatchQueue.main.async { result(isGranted ? "granted" : "denied") }
      }
    }
  #else
    private var mayRecord: Bool {
      AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    private func prepareMicrophone(_ result: @escaping FlutterResult) {
      guard AVCaptureDevice.authorizationStatus(for: .audio) != .restricted else {
        result("unavailable")
        return
      }

      AVCaptureDevice.requestAccess(for: .audio) { isGranted in
        DispatchQueue.main.async { result(isGranted ? "granted" : "denied") }
      }
    }
  #endif

  private func listen(
    id: Int, localeId: String, milliseconds: Int, settings: SpeechSettings, reportsLevels: Bool,
    _ result: @escaping FlutterResult
  ) {
    close()

    guard let listen = Listen(id: id, localeId: localeId, settings: settings) else {
      result(refusal("unavailable", "The device does not recognise this language by itself."))
      return
    }

    listen.onWords = { [weak self] words, isFinal in
      self?.report(
        id, "words", ["id": id, "words": words, "isFinal": isFinal], isLast: isFinal)
    }
    listen.onEnd = { [weak self] failure in
      self?.report(id, "end", ["id": id, "failure": failure as Any], isLast: true)
    }
    if reportsLevels {
      listen.onLevel = { [weak self] level in
        self?.report(id, "level", ["id": id, "level": level], isLast: false)
      }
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
