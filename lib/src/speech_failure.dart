/// Why a listen ended without finishing.
enum SpeechFailure {
  /// The microphone closed by itself and the phone had recognised no words.
  nothingHeard,

  /// The microphone or the speech recognition permission is refused. iOS never
  /// asks again and Android stops asking after a second refusal: from then on
  /// only the person can change it, in the system settings.
  permissionDenied,

  /// The phone cannot recognise the locale on the device, or its recogniser
  /// could not run or broke off.
  unavailable,
}
