import 'dart:async';
import 'dart:io';

class ConnectivityService {
  final _controller = StreamController<bool>.broadcast();
  bool? _mockStatus;
  Timer? _pollingTimer;

  ConnectivityService({bool autoStart = true}) {
    if (!autoStart) {
      _mockStatus = true;
    } else {
      _startPolling();
    }
  }

  Stream<bool> get onConnectivityChanged => _controller.stream;

  void setMockStatus(bool? isOnline) {
    _mockStatus = isOnline;
    if (isOnline != null) {
      _controller.add(isOnline);
    }
  }

  Future<bool> checkOnline() async {
    if (_mockStatus != null) {
      return _mockStatus!;
    }

    try {
      final result = await InternetAddress.lookup('example.com')
          .timeout(const Duration(seconds: 3));
      final online = result.isNotEmpty && result[0].rawAddress.isNotEmpty;
      return online;
    } catch (_) {
      return false;
    }
  }

  void _startPolling() {
    _pollingTimer = Timer.periodic(const Duration(seconds: 30), (_) async {
      final online = await checkOnline();
      if (!_controller.isClosed) _controller.add(online);
    });
  }

  void dispose() {
    _pollingTimer?.cancel();
    _controller.close();
  }
}
