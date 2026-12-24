import '../recognisers/device_recogniser.dart';
import '../recognisers/speech_recogniser.dart';
import '../speech_failure.dart';
import '../speech_options.dart';
import '../speech_permission.dart';
import '../wake/wake_handlers.dart';
import '../wake/wake_listen.dart';
import '../wake/wake_options.dart';
import '../wake/wake_request.dart';
import 'fake_speech.dart';

/// Turns speech into text on the phone itself: for dictation into a text field
/// with [listen], and hands-free after the app's own phrase with [wake].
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

  /// The options every [listen] and [wake] of the app starts from.
  ///
  /// A field left null here has the value of [SpeechOptions.builtIn], and what
  /// the call itself sets wins over both. [fake] and [unfake] leave it as it
  /// is.
  static SpeechOptions defaults = const SpeechOptions();

  /// Whether the phone recognises speech in [localeId] (`tr_TR`, `en_US`) on
  /// the device itself. Asks for no permission.
  ///
  /// iOS and macOS answer for the language and do not compare the region. Android 13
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

  /// Asks for the microphone, and on iOS and macOS for speech recognition too,
  /// unless the person has already answered. Android asks once more after a
  /// refusal.
  ///
  /// On iOS and macOS the app must carry `NSMicrophoneUsageDescription` and
  /// `NSSpeechRecognitionUsageDescription` in its `Info.plist`, or the system
  /// ends the app here. A sandboxed macOS app also needs the
  /// `com.apple.security.device.audio-input` entitlement.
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
  /// and so do a phone call on iOS and a changed microphone on iOS and macOS. The
  /// words so far are then the final ones; without any the listen fails with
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
    options: _resolved(options),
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

  /// Whether the phone can wait for a phrase in [localeId] on the device
  /// itself. Asks for no permission.
  ///
  /// A phone may support a [listen] and no [wake]: Android needs version 13 and
  /// the language installed for its on-device recogniser. Always false on the
  /// web, on tvOS and on every platform but Android, iOS and macOS.
  static Future<bool> isWakeSupported(String localeId) =>
      _recogniser.isWakeSupported(localeId);

  /// Waits for one of [phrases] while the app is on screen, and hands over what
  /// is said after it.
  ///
  /// Completes once the microphone is open or the attempt failed: the state is
  /// then [WakeState.ended], and [onFailure] ran. It asks for the permission as
  /// a [listen] does. Where [isWakeSupported] is false it fails with
  /// [SpeechFailure.unavailable].
  ///
  /// ```dart
  /// final WakeListen wake = await Speech.wake(
  ///   phrases: ['Hey Kalem'],
  ///   localeId: 'tr_TR',
  ///   onWake: (match) => orb.light(),
  ///   onCommand: (command) => ask(command.words),
  ///   onDismiss: () => orb.dim(),
  ///   onFailure: (failure) => print(failure.name),
  /// );
  /// ```
  ///
  /// There is one microphone. A [listen] pauses the wake and gives it back when
  /// it ended; [stop] and [cancel] are about the [listen] only. A second [wake]
  /// ends the first without a callback. A wake that is started while a [listen]
  /// runs, or while the app is not on screen, completes paused and opens after
  /// that.
  ///
  /// Leaving the app pauses the wake and coming back resumes it, unless the app
  /// had paused it itself. A microphone that closes for a passing reason, a
  /// phone call for one, opens again: the wake is [WakeState.opening] and tries
  /// after a second, then less often, at least every eight seconds.
  ///
  /// - [phrases] work best with an opener and a name of two syllables or more
  ///   ("Hey Kalem"). An empty list, or a phrase without a letter or digit,
  ///   throws an [ArgumentError].
  /// - [onWake] runs as soon as a phrase was heard, before it is certain.
  /// - [onWords] gets the command so far, each time it changed.
  /// - [onCommand] gets the whole command after the silence that ends it, with
  ///   empty words when the phrase stood alone.
  /// - [onDismiss] runs instead when it was not the phrase after all.
  /// - [onLevel] gets how loud the microphone is, as in [listen].
  /// - [onFailure] runs at most once, when the wake ended by itself.
  /// - [speech] wins over [defaults], field by field. Its `listenFor`,
  ///   `pauseFor` and `endOnSilence` have no meaning for a wake.
  ///
  /// A call that is cut off by a pause, by a [listen], by leaving the app or by
  /// a microphone that closed gets neither [onCommand] nor [onDismiss]: follow
  /// [WakeListen.state], which leaves [WakeState.woken] in every case.
  static Future<WakeListen> wake({
    required List<String> phrases,
    required String localeId,
    required void Function(WakeMatch match) onWake,
    required void Function(WakeCommand command) onCommand,
    required void Function(SpeechFailure failure) onFailure,
    void Function(String words)? onWords,
    void Function()? onDismiss,
    void Function(double level)? onLevel,
    WakeOptions options = const WakeOptions(),
    SpeechOptions? speech,
  }) => _recogniser.wake(
    request: WakeRequest(
      phrases: phrases,
      localeId: localeId,
      options: options,
      speech: _resolved(speech),
    ),
    handlers: WakeHandlers(
      onWake: onWake,
      onCommand: onCommand,
      onFailure: onFailure,
      onWords: onWords,
      onDismiss: onDismiss,
      onLevel: onLevel,
    ),
  );

  static SpeechOptions _resolved(SpeechOptions? options) =>
      SpeechOptions.builtIn.mergedWith(defaults).mergedWith(options);

  /// Replaces the phone in a test and returns the [FakeSpeech] to drive and to
  /// assert on, until [unfake].
  ///
  /// [supported] is what [isSupported] answers, [wakeSupported] what
  /// [isWakeSupported] does, and [permission] what [prepare] does. [granted] is
  /// what [hasPermission] answers before [prepare]; left out, it follows
  /// [permission].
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
    bool wakeSupported = true,
    SpeechPermission permission = SpeechPermission.granted,
    bool? granted,
  }) => _fake = FakeSpeech(
    supported: supported,
    wakeSupported: wakeSupported,
    permission: permission,
    granted: granted,
  );

  /// Puts the phone back after [fake].
  static void unfake() => _fake = null;
}
