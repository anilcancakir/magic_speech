/// What `Speech.prepare` found.
enum SpeechPermission {
  /// The microphone and speech recognition are allowed.
  granted,

  /// One of them is refused.
  denied,

  /// The phone has no speech recogniser to ask for, or the platform is not
  /// Android or iOS.
  unavailable,
}
