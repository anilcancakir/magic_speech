import '../recognisers/device_recogniser.dart';
import '../recognisers/speech_recogniser.dart';
import '../speech_failure.dart';
import '../speech_options.dart';
import '../speech_permission.dart';
import 'fake_speech.dart';

/// Turns speech into text on the phone itself, for dictation into a text field.
///
/// The audio never leaves the device: where the phone cannot recognise the
/// locale on its own, [isSupported] is false and [listen] refuses. There is no
/// network fallback.
///
/// ```dart
/// if (await Speech.isSupported('en_US')) {
///   await Speech.listen(
///     localeId: 'en_US',
///     onWords: (words, isFinal) => field.text = words,
///     onFailure: (failure) => print(failure.name),
///     onDone: () => print('closed'),
///   );
/// }
/// ```
abstract final class Speech {
  static final SpeechRecogniser _device = DeviceRecogniser();

  static FakeSpeech? _fake;

  static SpeechRecogniser get _recogniser => _fake ?? _device;

  /// The options every listen of the app starts from.
  ///
  /// A field left null here has the value of [SpeechOptions.builtIn], and the
  /// `options` of a [listen] win over both. [fake] and [unfake] leave it as it
  /// is.
  static SpeechOptions defaults = const SpeechOptions();

  /// Whether the phone recognises speech in [localeId] (`tr_TR`, `en_US`) on
  /// the device itself. Asks for no permission.
  ///
  /// iOS answers for the language and does not compare the region. Android 13
  /// and later answers for the languages and regions that are installed.
  /// Android 12, or a recogniser that does not list its languages, answers for
  /// the phone as a whole: a missing language is then only found out by
  /// [listen], which fails with [SpeechFailure.unavailable], or with
  /// [SpeechFailure.interrupted] when the recogniser does not name the language
  /// as the reason. Always false on the web, on tvOS and on every platform but
  /// Android, iOS and macOS.
  static Future<bool> isSupported(String localeId) =>
      _recogniser.isSupported(localeId);

  /// Whether the microphone and speech recognition are already allowed, so
  /// [prepare] would ask nothing. Asks nothing itself.
  static Future<bool> hasPermission() => _recogniser.hasPermission();

  /// Asks for the microphone, and on iOS for speech recognition too, unless the
  /// person has already answered. Android asks once more after a refusal.
  ///
  /// On iOS the app must carry `NSMicrophoneUsageDescription` and
  /// `NSSpeechRecognitionUsageDescription` in its `Info.plist`, or the system
  /// ends the app here.
  static Future<SpeechPermission> prepare() => _recogniser.prepare();

  /// Opens the microphone and recognises [localeId] on the device only.
  ///
  /// The listen ends exactly once, with [onDone] or with [onFailure], unless
  /// [cancel] or another [listen] ends it first: then no callback follows. A
  /// second [listen] cancels the first, a stopped one included. Calls [prepare]
  /// itself, so it asks for a permission the app has not asked for.
  ///
  /// A silence (unless [SpeechOptions.endOnSilence] is false),
  /// [SpeechOptions.listenFor] and leaving the app close the microphone too,
  /// and so do a phone call and a changed microphone on iOS. The words so far
  /// are then the final ones; without any the listen fails with
  /// [SpeechFailure.nothingHeard]. The phone may close it sooner than either
  /// timer.
  ///
  /// On iOS other apps' audio pauses while the microphone is open, unless
  /// [SpeechOptions.otherAudio] says otherwise, and a sound the app itself
  /// plays is stopped and does not resume.
  ///
  /// - [onWords] gets everything heard so far each time, final or not.
  /// - [onDone] runs when the microphone closed. No [onWords] before it means
  ///   that [stop] was called before anything was heard.
  /// - [onOpen] runs once the microphone is open, before any [onWords], and
  ///   never for a listen that did not get that far.
  /// - [onLevel] gets how loud the microphone is, from 0 (quiet) to 1 (loud),
  ///   about ten times a second, and never after the listen ended.
  /// - [options] win over [defaults], field by field.
  static Future<void> listen({
    required String localeId,
    required SpeechWordsListener onWords,
    required void Function(SpeechFailure failure) onFailure,
    required void Function() onDone,
    void Function()? onOpen,
    void Function(double level)? onLevel,
    SpeechOptions? options,
  }) => _recogniser.listen(
    localeId: localeId,
    options: SpeechOptions.builtIn.mergedWith(defaults).mergedWith(options),
    onWords: onWords,
    onFailure: onFailure,
    onDone: onDone,
    onOpen: onOpen,
    onLevel: onLevel,
  );

  /// Closes the microphone. The final words and then `onDone` still arrive,
  /// within two and a half seconds.
  static Future<void> stop() => _recogniser.stop();

  /// Closes the microphone and throws away what was heard: no callback of the
  /// listen follows.
  static Future<void> cancel() => _recogniser.cancel();

  /// Replaces the phone in a test and returns the [FakeSpeech] to drive and to
  /// assert on, until [unfake].
  ///
  /// [supported] is what [isSupported] answers and [permission] what [prepare]
  /// does. [granted] is what [hasPermission] answers before [prepare]; left
  /// out, it follows [permission].
  ///
  /// ```dart
  /// final speech = Speech.fake();
  ///
  /// await tester.tap(find.byKey(const Key('dictate')));
  /// speech.hear('hello', isFinal: true);
  ///
  /// speech.assertListened('en_US');
  /// ```
  static FakeSpeech fake({
    bool supported = true,
    SpeechPermission permission = SpeechPermission.granted,
    bool? granted,
  }) => _fake = FakeSpeech(
    supported: supported,
    permission: permission,
    granted: granted,
  );

  /// Puts the phone back after [fake].
  static void unfake() => _fake = null;
}
