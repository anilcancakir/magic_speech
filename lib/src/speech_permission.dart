/// What `Speech.prepare` found.
enum SpeechPermission {
  /// The microphone and speech recognition are allowed.
  granted,

  /// One of them is refused.
  denied,

  /// There was nothing to allow or refuse: the phone has no speech recogniser
  /// to ask for, a restriction on the phone (Screen Time, a managed device)
  /// rules speech recognition out on iOS, Android cancelled the prompt before
  /// it was answered, or the platform is not Android or iOS.
  unavailable,
}
