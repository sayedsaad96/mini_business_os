import '../../../core/l10n/app_locale_state.dart';

String pinCooldownMessage(Duration retryAfter, {bool? isEnglish}) {
  final seconds = (retryAfter.inMilliseconds / 1000).ceil();
  final en = isEnglish ?? AppLocaleState.isEnglish;
  return en
      ? 'Too many attempts. Try again in $seconds seconds.'
      : 'محاولات كثيرة. أعد المحاولة بعد $seconds ثانية.';
}
