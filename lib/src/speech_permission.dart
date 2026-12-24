/// What `Speech.prepare` found.
enum SpeechPermission {
  /// The microphone and speech recognition are allowed.
  granted,

  /// One of them is refused.
  denied,

  /// There is nothing to allow or refuse: the phone has no speech recogniser to
  /// ask for, a restriction on the phone (Screen Time, a managed device) rules
  /// speech recognition out on iOS and macOS, or it is another platform than
  /// Android, iOS and macOS.
  unavailable,

  /// Android closed the prompt before the person answered it, or had no screen
  /// of the app to show it on. Asking again may work.
  interrupted,
}
