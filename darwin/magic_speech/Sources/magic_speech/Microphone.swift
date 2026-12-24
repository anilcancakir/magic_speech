import AVFoundation
import Speech

/// The open microphone: one engine with one tap, whose audio goes to one
/// recognition request at a time.
///
/// It stays open while requests come and go. Everything here runs on the main
/// queue; what the tap hears is the business of `AudioFeed` and its queue.
final class Microphone {
  /// The RMS of each buffer in dBFS and its length. Set it before `open`.
  var onLevel: ((Double, TimeInterval) -> Void)?

  /// Something took the microphone away: a call, or a device that went.
  var onLost: (() -> Void)?

  private let settings: SpeechSettings
  private let engine = AVAudioEngine()

  /// Where the audio goes, once the tap is on the input.
  private var tapped: (input: AVAudioInputNode, feed: AudioFeed)?
  private var observers: [NSObjectProtocol] = []
  private var isOpen = false

  #if os(iOS)
    private let session = AVAudioSession.sharedInstance()

    /// The app's own settings, to be put back.
    private var sessionBefore:
      (
        category: AVAudioSession.Category, mode: AVAudioSession.Mode,
        options: AVAudioSession.CategoryOptions, haptics: Bool
      )?

    /// The inputs the microphone was opened on.
    private var openedInputs: [String] = []
  #endif

  init(settings: SpeechSettings) {
    self.settings = settings
  }

  deinit { close() }

  func open() throws {
    isOpen = true
    do {
      try takeInput()
      try startEngine()
    } catch {
      close()
      throw error
    }

    observe()
  }

  /// Gives the audio from `start` on to `request`, and ends the audio of the
  /// request before it.
  func start(_ request: SFSpeechAudioBufferRecognitionRequest, with start: AudioFeed.Start) {
    tapped?.feed.start(request, with: start)
  }

  /// Ends the audio of the current request, which then says its final words. The
  /// microphone stays open, and keeps what it hears for the next request.
  func finishRequest() {
    tapped?.feed.finish()
  }

  /// Gives the microphone back, and ends the audio of the current request.
  func close() {
    guard isOpen else { return }

    isOpen = false
    observers.forEach(NotificationCenter.default.removeObserver)
    observers = []
    engine.stop()
    tapped?.input.removeTap(onBus: 0)

    // It ends behind the buffers the tap has already handed over.
    tapped?.feed.finish()
    giveInputBack()

    // The engine's notification holds the engine while it is posted, on a queue
    // that the engine waits for when it is deallocated. Outliving the post
    // keeps the last reference, and so the deallocation, on the main queue.
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [engine] in _ = engine }
  }

  private func startEngine() throws {
    // A format without a rate or a channel makes installTap end the app.
    let input = engine.inputNode
    let format = input.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else { throw MicrophoneError.noInput }

    let feed = AudioFeed(format: format)
    if onLevel != nil {
      feed.onLevel = { [weak self] decibels, seconds in
        // Only the main queue may hold this microphone, and so its engine.
        DispatchQueue.main.async {
          guard let self = self, self.isOpen else { return }

          self.onLevel?(decibels, seconds)
        }
      }
    }

    input.installTap(onBus: 0, bufferSize: 1024, format: format) { [feed] buffer, _ in
      feed.take(buffer)
    }
    tapped = (input, feed)
    engine.prepare()
    try engine.start()

    #if os(iOS)
      openedInputs = inputs
    #endif
  }

  // MARK: - What takes the microphone away

  private func observe() {
    // The engine stops itself when the hardware changes under it. On macOS this
    // is also how another input device shows.
    observe(.AVAudioEngineConfigurationChange, from: engine) { [weak self] _ in
      self?.engine.isRunning == false
    }

    #if os(iOS)
      observe(AVAudioSession.interruptionNotification, from: session) { notification in
        notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
          == AVAudioSession.InterruptionType.began.rawValue
      }

      // Opening the microphone changes the route as well, for another reason.
      observe(AVAudioSession.routeChangeNotification, from: session) { [weak self] notification in
        let reason = (notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
          .flatMap(AVAudioSession.RouteChangeReason.init)

        // A headset whose microphone was chosen at the start may only be
        // announced now, and is nothing new then.
        return reason == .oldDeviceUnavailable
          || (reason == .newDeviceAvailable && self?.inputs != self?.openedInputs)
      }
    #endif
  }

  private func observe(
    _ name: Notification.Name, from object: Any, endsWhen isLost: @escaping (Notification) -> Bool
  ) {
    observers.append(
      // No queue: with one, the poster waits for the block, and the engine's
      // own queue would wait for the main one while that closes the engine.
      // Nor may the block take a strong self, which would let this microphone,
      // and its engine, go on the poster's queue.
      NotificationCenter.default.addObserver(forName: name, object: object, queue: nil) {
        [weak self] notification in
        DispatchQueue.main.async {
          if isLost(notification) { self?.onLost?() }
        }
      })
  }
}

// MARK: - The input of the platform

#if os(iOS)
  extension Microphone {
    private var inputs: [String] { session.currentRoute.inputs.map(\.uid) }

    private func takeInput() throws {
      sessionBefore = (
        session.category, session.mode, session.categoryOptions,
        session.allowHapticsAndSystemSoundsDuringRecording
      )

      let headset: AVAudioSession.CategoryOptions = settings.bluetooth ? .allowBluetoothHFP : []
      switch settings.otherAudio {
      case .pause:
        try session.setCategory(.record, mode: .measurement, options: headset)
      case .duck:
        try share([.duckOthers, headset])
      case .mix:
        try share([.mixWithOthers, headset])
      }
      try session.setAllowHapticsAndSystemSoundsDuringRecording(settings.haptics)
      try session.setActive(true, options: .notifyOthersOnDeactivation)
      guard session.isInputAvailable else { throw MicrophoneError.noInput }
    }

    /// Records while other apps play. Measurement would make them quieter, and
    /// without the speaker they would come from the earpiece.
    private func share(_ options: AVAudioSession.CategoryOptions) throws {
      try session.setCategory(
        .playAndRecord, mode: .default, options: options.union(.defaultToSpeaker))
    }

    private func giveInputBack() {
      // This stops a sound the app itself plays. Before iOS 26 it throws then,
      // but the session is deactivated all the same, so there is nothing to do.
      try? session.setActive(false, options: .notifyOthersOnDeactivation)

      guard let before = sessionBefore else { return }

      // The listen is over either way, and these were the app's own settings.
      try? session.setCategory(before.category, mode: before.mode, options: before.options)
      try? session.setAllowHapticsAndSystemSoundsDuringRecording(before.haptics)
    }
  }
#else
  extension Microphone {
    private func takeInput() throws {
      guard AVCaptureDevice.default(for: .audio) != nil else { throw MicrophoneError.noInput }
    }

    /// A Mac has no session that others share, so a stopped engine is all.
    private func giveInputBack() {}
  }
#endif

private enum MicrophoneError: Error {
  case noInput
}
