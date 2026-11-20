String pinCooldownMessage(Duration retryAfter) {
  final seconds = (retryAfter.inMilliseconds / 1000).ceil();
  return 'محاولات كثيرة. أعد المحاولة بعد $seconds ثانية.';
}
