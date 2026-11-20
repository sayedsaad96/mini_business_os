class PinTemporarilyBlocked implements Exception {
  const PinTemporarilyBlocked(this.retryAfter);

  final Duration retryAfter;
}
