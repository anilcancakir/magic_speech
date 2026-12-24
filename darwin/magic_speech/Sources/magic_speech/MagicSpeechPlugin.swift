import AVFoundation
import Speech

#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif

/// Speech's half on iOS and macOS, on the `magic_speech` channel.
///
/// It opens one microphone at a time, for a listen or for a wake, and reports
/// what it hears with the id of that: `words` for a listen, `phrase` for a wake,
/// `level` and `end` for both. What the reports mean is decided in Dart.
public final class MagicSpeechPlugin: NSObject, FlutterPlugin {
  private let channel: FlutterMethodChannel

  /// Who has the microphone: never both.
  private var listen: Listen?
  private var wake: Wake?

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
    case "isSupported", "isWakeSupported":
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
    case "wake":
      let arguments = call.arguments as! [String: Any]
      wake(
        id: arguments["id"] as! Int,
        localeId: arguments["localeId"] as! String,
        silence: Double(arguments["silence"] as! Int) / 1000,
        settings: SpeechSettings(arguments),
        reportsLevels: arguments["levels"] as! Bool,
        result)
    case "wakeCommand":
      let arguments = call.arguments as! [String: Any]
      if isCurrent(arguments["id"] as! Int) { wake?.takeCommand(arguments["on"] as! Bool) }
      result(nil)
    case "wakeFinish":
      let arguments = call.arguments as! [String: Any]
      if isCurrent(arguments["id"] as! Int) { wake?.finishRound() }
      result(nil)
    case "stop":
      if isCurrent(call.arguments as! Int) {
        listen?.stop()
        wake?.stop()
      }
      result(nil)
    case "cancel":
      if isCurrent(call.arguments as! Int) { close() }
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

    self.listen = listen
    result(nil)
  }

  private func wake(
    id: Int, localeId: String, silence: TimeInterval, settings: SpeechSettings,
    reportsLevels: Bool, _ result: @escaping FlutterResult
  ) {
    close()

    guard
      let wake = Wake(
        id: id, localeId: localeId, silence: silence, settings: settings,
        audio: Microphone(settings: settings))
    else {
      result(refusal("unavailable", "The device does not recognise this language by itself."))
      return
    }

    wake.onPhrase = { [weak self] phrase, round in
      self?.report(
        id, "phrase",
        [
          "id": id, "round": round, "words": phrase.words, "closes": phrase.closes,
          "isFinal": phrase.isFinal,
        ], isLast: false)
    }
    wake.onEnd = { [weak self] failure in
      self?.report(id, "end", ["id": id, "failure": failure as Any], isLast: true)
    }
    if reportsLevels {
      wake.onLevel = { [weak self] level in
        self?.report(id, "level", ["id": id, "level": level], isLast: false)
      }
    }

    do {
      try wake.start()
    } catch {
      result(refusal("interrupted", error.localizedDescription))
      return
    }

    self.wake = wake
    result(nil)
  }

  private func refusal(_ code: String, _ message: String) -> FlutterError {
    FlutterError(code: code, message: message, details: nil)
  }

  private func isCurrent(_ id: Int) -> Bool { id == listen?.id ?? wake?.id }

  /// Passes on what is said about `id`, unless it is no longer the current one.
  private func report(_ id: Int, _ method: String, _ arguments: [String: Any], isLast: Bool) {
    guard isCurrent(id) else { return }

    if isLast { close() }
    channel.invokeMethod(method, arguments: arguments)
  }

  private func close() {
    listen?.cancel()
    listen = nil
    wake?.cancel()
    wake = nil
  }
}
