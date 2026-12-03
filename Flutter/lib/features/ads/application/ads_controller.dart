import 'package:broken_veil_protocol/features/ads/data/ads_consent_gateway.dart';
import 'package:broken_veil_protocol/features/ads/domain/ads_config.dart';
import 'package:flutter/foundation.dart';

enum AdsAudience { under13, age13to15, age16plus }

class AdsController extends ChangeNotifier {
  AdsController({this.config = const AdsConfig(), AdsConsentGateway? gateway})
    : _gateway = gateway ?? GoogleAdsConsentGateway();

  final AdsConfig config;
  final AdsConsentGateway _gateway;
  Future<void>? _pending;
  bool _checked = false;
  bool _adsInitialized = false;
  bool _disposed = false;
  bool canRequestAds = false;
  bool privacyOptionsRequired = false;
  int generation = 0;
  String? error;
  String? _userKey;
  AdsAudience? audience;
  bool _startupComplete = false;

  bool get audienceAllowsAds => audience == AdsAudience.age16plus;
  bool get startupComplete => !config.isConfigured || _startupComplete;

  void finishStartup() {
    if (_disposed || _startupComplete || audience == AdsAudience.under13) {
      return;
    }
    _startupComplete = true;
    notifyListeners();
  }

  void setUser(String? key) {
    if (_userKey == key) return;
    // The person who just completed the anonymous startup flow is now signing
    // in. Keep that session's age choice instead of asking a second time.
    final firstSignIn = _userKey == null && key != null && _startupComplete;
    _userKey = key;
    if (firstSignIn) return;
    _resetAudience();
    audience = null;
    _startupComplete = false;
    if (!_disposed) notifyListeners();
  }

  void _resetAudience() {
    _checked = false;
    canRequestAds = false;
    privacyOptionsRequired = false;
    error = null;
    generation++;
  }

  Future<void> selectAudience(AdsAudience value) async {
    if (_disposed) return;
    _resetAudience();
    audience = value;
    notifyListeners();
    // Finish an older consent operation before starting another UMP form.
    await _pending;
    if (!_disposed) await initialize();
  }

  Future<void> initialize() {
    if (!config.isConfigured || !audienceAllowsAds || _checked || _disposed) {
      return Future.value();
    }
    return _pending ??= _initialize(
      generation,
    ).whenComplete(() => _pending = null);
  }

  bool _isCurrent(int epoch) =>
      !_disposed && epoch == generation && audienceAllowsAds;

  Future<void> _initialize(int epoch) async {
    try {
      await _gateway.updateConsent();
      if (!_isCurrent(epoch)) return;
      await _gateway.showConsentIfRequired();
      if (!_isCurrent(epoch)) return;
      await _refreshEligibility(epoch);
      if (!_isCurrent(epoch)) return;
      _checked = true;
      error = null;
    } catch (_) {
      if (!_isCurrent(epoch)) return;
      // A consent failure must never start the ads SDK or block the game.
      canRequestAds = false;
      error = 'Les publicités sont momentanément indisponibles.';
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> _refreshEligibility(int epoch) async {
    final required = await _gateway.privacyOptionsRequired();
    if (!_isCurrent(epoch)) return;
    final allowed = await _gateway.canRequestAds();
    if (!_isCurrent(epoch)) return;
    privacyOptionsRequired = required;
    if (allowed && !_adsInitialized) {
      await _gateway.initializeAds();
      _adsInitialized = true;
    }
    if (!_isCurrent(epoch)) return;
    canRequestAds = allowed;
  }

  Future<void> showPrivacyOptions() async {
    if (_disposed ||
        !audienceAllowsAds ||
        _pending != null ||
        !privacyOptionsRequired) {
      return;
    }
    _pending = _showPrivacyOptions();
    try {
      await _pending;
    } finally {
      _pending = null;
    }
  }

  Future<void> _showPrivacyOptions() async {
    canRequestAds = false;
    generation++;
    final epoch = generation;
    notifyListeners();
    try {
      await _gateway.showPrivacyOptions();
      if (!_isCurrent(epoch)) return;
      await _refreshEligibility(epoch);
      if (!_isCurrent(epoch)) return;
      error = null;
    } catch (_) {
      if (!_isCurrent(epoch)) return;
      canRequestAds = false;
      error =
          'Impossible d’ouvrir les choix publicitaires. Réessayez plus tard.';
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
