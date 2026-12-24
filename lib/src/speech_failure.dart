/// Why a listen ended without finishing.
enum SpeechFailure {
  /// The microphone closed by itself and the phone had recognised no words.
  nothingHeard,

  /// The microphone or the speech recognition permission is refused. iOS never
  /// asks again and Android stops asking after a second refusal: from then on
  /// only the person can change it, in the system settings.
  permissionDenied,

  /// This phone cannot recognise the locale on the device, or a restriction on
  /// it (Screen Time, a managed device) rules speech recognition out. Trying
  /// again does not help: hide the button, as while `Speech.isSupported` is
  /// false.
  unavailable,

  /// The listen could not start this time, or broke off: the recogniser or the
  /// microphone was busy or reported an error, Android cancelled the permission
  /// prompt, or the person left the app before the microphone opened. Keep the
  /// button and offer a retry.
  ///
  /// It is also the answer when the phone does not say what went wrong. When a
  /// retry fails the same way, the language may be missing on Android, and on
  /// iOS Dictation may be off in Settings > General > Keyboard: tell the person.
  interrupted,
}
