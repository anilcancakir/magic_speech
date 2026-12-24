import AVFoundation
import Speech

/// Hands the audio of one tap to one recognition request after the other.
///
/// Its queue owns everything here, so a request ends and the next one begins
/// between two buffers: no sample is lost or given twice. It knows nothing of
/// the engine, so that no block on the queue can be the last to hold that.
/// `test/darwin/feed/main.swift` tests it without a microphone.
final class AudioFeed {
  /// Which sample a request begins with.
  enum Start {
    /// The first one that no request has got yet.
    case unheard

    /// This many seconds before now, whoever heard them already.
    case last(TimeInterval)

    /// The one that the request before it began with, as if that never was.
    case again
  }

  /// How much audio is kept for the next request.
  private static let kept: TimeInterval = 2

  let queue = DispatchQueue(label: "magic_speech.audio", qos: .userInitiated)

  /// The RMS of each buffer in dBFS and its length, on `queue`. Set it before
  /// the first buffer.
  var onLevel: ((Double, TimeInterval) -> Void)?

  private let format: AVAudioFormat
  private var ring: [(start: Int, buffer: AVAudioPCMBuffer)] = []

  /// The samples taken since the tap opened.
  private var taken = 0

  /// The first sample that no request has got yet.
  private var unheard = 0

  /// The first sample that the last request was given.
  private var begun = 0

  private var request: SFSpeechAudioBufferRecognitionRequest?

  init(format: AVAudioFormat) {
    self.format = format
  }

  /// Takes a buffer from the tap, which may use it again once this returns.
  func take(_ buffer: AVAudioPCMBuffer) {
    guard let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength) else {
      return
    }
    copy.append(buffer, from: 0)

    queue.async { self.add(copy) }
  }

  /// Gives the audio from `start` on to `request`, and ends the request before
  /// it. What it missed comes in one piece, which costs the recogniser no time.
  func start(_ request: SFSpeechAudioBufferRecognitionRequest, with start: Start) {
    queue.async {
      self.request?.endAudio()
      self.request = request

      let first: Int
      switch start {
      case .unheard: first = self.unheard
      case .last(let seconds): first = self.taken - self.samples(in: seconds)
      case .again: first = self.begun
      }
      self.begun = first
      if let missed = self.piece(from: first) { request.append(missed) }
      self.unheard = self.taken
    }
  }

  /// Ends the audio of the current request. What follows waits for the next one.
  func finish() {
    queue.async {
      self.request?.endAudio()
      self.request = nil
    }
  }

  private func add(_ buffer: AVAudioPCMBuffer) {
    ring.append((taken, buffer))
    taken += Int(buffer.frameLength)
    let oldest = taken - samples(in: AudioFeed.kept)
    ring.removeAll { $0.start + Int($0.buffer.frameLength) <= oldest }

    if let request = request {
      request.append(buffer)
      unheard = taken
    }

    if let onLevel = onLevel, let level = buffer.decibels {
      onLevel(level, Double(buffer.frameLength) / format.sampleRate)
    }
  }

  /// Everything kept from the sample `first` on, nil when there is nothing.
  private func piece(from first: Int) -> AVAudioPCMBuffer? {
    let first = max(first, ring.first?.start ?? taken)
    guard first < taken,
      let piece = AVAudioPCMBuffer(
        pcmFormat: format, frameCapacity: AVAudioFrameCount(taken - first))
    else { return nil }

    for (start, buffer) in ring where start + Int(buffer.frameLength) > first {
      piece.append(buffer, from: max(first - start, 0))
    }

    return piece
  }

  private func samples(in seconds: TimeInterval) -> Int {
    Int(seconds * format.sampleRate)
  }
}

extension AVAudioPCMBuffer {
  /// Adds the frames of `other` from `first` on, which must fit and have the
  /// same format.
  fileprivate func append(_ other: AVAudioPCMBuffer, from first: Int) {
    let frameSize = Int(format.streamDescription.pointee.mBytesPerFrame)
    let old = Int(frameLength)
    let new = Int(other.frameLength) - first

    // First, because it also sets the byte size of each channel.
    frameLength = AVAudioFrameCount(old + new)
    let sources = UnsafeMutableAudioBufferListPointer(other.mutableAudioBufferList)
    for (target, source) in zip(
      UnsafeMutableAudioBufferListPointer(mutableAudioBufferList), sources)
    {
      guard let target = target.mData, let source = source.mData else { continue }

      memcpy(target + old * frameSize, source + first * frameSize, new * frameSize)
    }
  }

  /// The RMS over all channels in dBFS, nil for samples that are no floats.
  fileprivate var decibels: Double? {
    guard let channels = floatChannelData, frameLength > 0 else { return nil }

    var energy: Float = 0
    for channel in 0..<Int(format.channelCount) {
      for frame in 0..<Int(frameLength) {
        let sample = channels[channel][frame * stride]
        energy += sample * sample
      }
    }

    return 10 * log10(Double(energy) / Double(frameLength) / Double(format.channelCount))
  }
}
