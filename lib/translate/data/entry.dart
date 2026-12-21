import 'package:dio/dio.dart';
import 'package:e1547/translate/data/service.dart';
import 'package:e1547/translate/data/translate.dart';
import 'package:flutter/foundation.dart';

enum TranslationStatus { idle, loading, success, error }

/// Per-text translation state shared between the trigger button and the
/// translated-text display.
class TranslationEntry extends ChangeNotifier {
  TranslationEntry({required this.text, this.config});

  final String text;
  TranslationConfig? config;

  TranslationStatus _status = TranslationStatus.idle;
  String? _translation;
  String? _error;
  int? _errorCode;
  String? _errorDetail;
  String? _providerLabel;
  bool _expanded = false;
  bool _autoAttempted = false;
  bool _disposed = false;
  CancelToken? _cancelToken;

  TranslationStatus get status => _status;
  String? get translation => _translation;
  String? get error => _error;
  int? get errorCode => _errorCode;
  String? get errorDetail => _errorDetail;
  String? get providerLabel => _providerLabel;
  bool get expanded => _expanded;
  bool get autoAttempted => _autoAttempted;

  /// Runs (or re-runs) the translation with [config].
  Future<void> translate(
    TranslationConfig config, {
    bool manual = false,
  }) async {
    this.config = config;
    if (_status == TranslationStatus.loading) return;
    if (text.trim().isEmpty) return;
    _cancelToken?.cancel('superseded');
    final CancelToken token = CancelToken();
    _cancelToken = token;
    _status = TranslationStatus.loading;
    _error = null;
    _errorCode = null;
    _errorDetail = null;
    _autoAttempted = true;
    notifyListeners();
    try {
      final result = await TranslationService.instance.translate(
        text: text,
        config: config,
        cancelToken: token,
        bypassCircuit: manual,
      );
      if (_disposed || token.isCancelled) return;
      _translation = result.text;
      _providerLabel = result.providerLabel;
      _status = TranslationStatus.success;
      _expanded = true;
    } on Object catch (error) {
      if (_disposed || token.isCancelled) return;
      if (error is TranslationException) {
        _error = error.message;
        _errorCode = error.code;
        _errorDetail = error.detail;
      } else {
        _error = '$error';
      }
      _status = TranslationStatus.error;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelToken?.cancel('disposed');
    _cancelToken = null;
    super.dispose();
  }

  void expand() {
    if (_translation == null || _expanded) return;
    _expanded = true;
    notifyListeners();
  }

  void collapse() {
    if (!_expanded) return;
    _expanded = false;
    notifyListeners();
  }

  void skipAuto() {
    _autoAttempted = true;
  }
}
