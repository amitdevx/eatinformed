import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/l10n.dart';
import '../models/profile.dart';
import '../services/device_kind.dart';
import '../services/legacy_migration.dart';
import '../services/local_store.dart';
import '../services/media_store.dart';
import '../widgets/glass.dart';
import 'moments_store.dart';

/// Canonical EatInformed destinations separated from legacy compatibility aliases (D7-026, UF-033).
enum AppRoute {
  home,
  history,
  additives,
  passport,
  preferences,
  awards,
  moments,
  about;

  static AppRoute parse(String raw) {
    final normalized = AppSettings.normalizeRoute(raw);
    if (normalized.startsWith('preferences')) return AppRoute.preferences;
    return switch (normalized) {
      'home' => AppRoute.home,
      'history' => AppRoute.history,
      'additives' => AppRoute.additives,
      'passport' => AppRoute.passport,
      'preferences' => AppRoute.preferences,
      'awards' => AppRoute.awards,
      'moments' => AppRoute.moments,
      'about' => AppRoute.about,
      _ => AppRoute.home,
    };
  }
}

/// Scoped EatInformed settings, profile identity, and typed navigation state.
/// Decoupled from legacy fitness tables so cold boot deserializes only ~400B of settings.
class AppSettings extends ChangeNotifier {
  AppSettings._();
  static final AppSettings instance = AppSettings._();

  static const _storageKey = LegacyMigration.settingsKey;

  /// Updated by `FoodAccountMedia` so `toJson` does not duplicate file-backed photos.
  static bool mediaFilesActive = false;

  // Scoped sub-listenables to prevent global rebuild cascades (PC-005, PC-014).
  final ValueNotifier<int> lookRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> navRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> visualRevision = ValueNotifier<int>(0);

  // Navigation state.
  String route = 'home';
  AppRoute get activeRoute => AppRoute.parse(route);
  String? get preferencesSection =>
      route.startsWith('preferences/') ? route.substring('preferences/'.length) : null;
  final List<String> _routeStack = [];
  int get routeDepth => _routeStack.length;

  static const Map<String, String> routeAliases = {
    'progress': 'history',
    'exercises': 'additives',
    'settings': 'passport',
  };

  static String normalizeRoute(String raw) => routeAliases[raw] ?? raw;

  bool get showNav => const {
    AppRoute.home,
    AppRoute.history,
    AppRoute.additives,
    AppRoute.passport,
  }.contains(activeRoute);

  void goHome() => _setRoute('home', reset: true);
  void goScanHistory() => _setRoute('history', reset: true);
  void goAdditives() => _setRoute('additives', reset: true);
  void goPassport() => _setRoute('passport', reset: true);
  @Deprecated('Use goPassport() or goPreferences() instead.')
  void goSettings() => goPassport();
  void goPreferences() => pushRoute('preferences');
  void goAwards() => pushRoute('awards');
  void goMoments() {
    momentsStore.clearMomentPicks();
    pushRoute('moments');
  }

  void goAbout() => pushRoute('about');
  void backFromPreferences() => popRoute(fallback: 'passport');
  void backFromAwards() => popRoute(fallback: 'passport');
  void backFromAbout() => popRoute(fallback: 'passport');
  void backFromMoments() {
    if (momentsStore.momentPicks.isNotEmpty) {
      momentsStore.clearMomentPicks();
      return;
    }
    popRoute(fallback: 'passport');
  }

  void _setRoute(String r, {bool reset = false}) {
    final target = normalizeRoute(r);
    if (reset) _routeStack.clear();
    if (route == target && !reset) return;
    route = target;
    navRevision.value++;
    notifyListeners();
  }

  void pushRoute(String r) {
    final target = normalizeRoute(r);
    if (route != target) _routeStack.add(route);
    route = target;
    navRevision.value++;
    notifyListeners();
  }

  void resetRoute(String r) {
    _routeStack.clear();
    route = normalizeRoute(r);
    navRevision.value++;
  }

  void popRoute({String fallback = 'home'}) {
    while (_routeStack.isNotEmpty) {
      final prev = _routeStack.removeLast();
      if (prev != route) {
        route = prev;
        navRevision.value++;
        notifyListeners();
        return;
      }
    }
    route = fallback == route ? 'home' : normalizeRoute(fallback);
    navRevision.value++;
    notifyListeners();
  }

  bool handleBack() {
    switch (activeRoute) {
      case AppRoute.about:
        backFromAbout();
      case AppRoute.preferences:
        backFromPreferences();
      case AppRoute.moments:
        backFromMoments();
      case AppRoute.awards:
        backFromAwards();
      case AppRoute.history:
      case AppRoute.additives:
      case AppRoute.passport:
        goHome();
      case AppRoute.home:
        return false;
    }
    return true;
  }

  // Profile identity.
  Profile profile = Profile();
  Uint8List? _photoBytes;
  String? _photoCacheKey;
  Uint8List? _bannerBytes;
  String? _bannerCacheKey;

  VoidCallback? onPersistMedia;

  Uint8List? get profilePhoto {
    final raw = profile.photo;
    if (raw.isEmpty) return null;
    if (_photoCacheKey != raw) {
      try {
        _photoBytes = base64Decode(raw);
      } catch (_) {
        _photoBytes = null;
      }
      _photoCacheKey = raw;
    }
    return _photoBytes;
  }

  void setProfilePhoto(Uint8List bytes) {
    profile.photo = base64Encode(bytes);
    _photoBytes = bytes;
    _photoCacheKey = profile.photo;
    if (mediaFilesActive) onPersistMedia?.call();
    _markDirty();
    visualRevision.value++;
    notifyListeners();
  }

  void clearProfilePhoto() {
    profile.photo = '';
    _photoBytes = null;
    _photoCacheKey = null;
    if (mediaFilesActive) onPersistMedia?.call();
    _markDirty();
    visualRevision.value++;
    notifyListeners();
  }

  Uint8List? get profileBanner {
    final raw = profile.banner;
    if (raw.isEmpty) return null;
    if (_bannerCacheKey != raw) {
      try {
        _bannerBytes = base64Decode(raw);
      } catch (_) {
        _bannerBytes = null;
      }
      _bannerCacheKey = raw;
    }
    return _bannerBytes;
  }

  void setProfileBanner(Uint8List bytes) {
    profile.banner = base64Encode(bytes);
    _bannerBytes = bytes;
    _bannerCacheKey = profile.banner;
    if (mediaFilesActive) onPersistMedia?.call();
    _markDirty();
    visualRevision.value++;
    notifyListeners();
  }

  void clearProfileBanner() {
    profile.banner = '';
    _bannerBytes = null;
    _bannerCacheKey = null;
    if (mediaFilesActive) onPersistMedia?.call();
    _markDirty();
    visualRevision.value++;
    notifyListeners();
  }

  void updateProfile({String? name}) {
    if (name == null) return;
    final clean = name.trim();
    if (profile.name == clean) return;
    profile.name = clean;
    _markDirty();
    notifyListeners();
  }

  void setProfileHandle(String handle) {
    final clean = handle.trim().replaceAll(RegExp(r'[^A-Za-z0-9_.]'), '');
    if (profile.handle == clean) return;
    profile.handle = clean;
    _markDirty();
    notifyListeners();
  }

  void setProfileBadge(String badge) {
    final next = profile.badge == badge ? '' : badge;
    if (profile.badge == next) return;
    profile.badge = next;
    _markDirty();
    notifyListeners();
  }

  bool get hasOwnIdentity =>
      profile.handle.isNotEmpty || (profile.name.isNotEmpty && profile.name != kDefaultName);

  String get displayName => profile.name.isEmpty ? kDefaultName : profile.name;

  String get profileHandle {
    final own = profile.handle;
    if (own.isNotEmpty) return own;
    final from = displayName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    return from.isEmpty ? kDefaultHandle : from;
  }

  DateTime get memberSince => profile.since ?? DateTime.now();

  // Preferences & visuals.
  String themePref = 'system';
  String language = 'en';
  String bgPattern = 'dots';
  double bgDim = 0.55;
  String bgPhoto = '';
  bool blurOn = true;
  String textSize = 'normal';
  bool calmMotion = false;
  bool fineOn = false;
  bool highRefresh = false;
  double maxRefresh = 60;
  bool lowEndAsked = false;
  bool onboarded = false;
  bool gamification = true;
  bool hideShots = false;
  bool toastSound = true;
  bool foodHardAllergens = true;
  bool foodAvoidDyes = true;
  bool foodAvoidSweeteners = false;
  bool foodAvoidHfcs = true;
  bool foodAvoidPalmOil = false;

  bool get dark => themePref == 'system'
      ? PlatformDispatcher.instance.platformBrightness == Brightness.dark
      : themePref == 'dark' || themePref == 'amoled';

  ThemeMode get themeMode => switch (themePref) {
    'system' => ThemeMode.system,
    'light' => ThemeMode.light,
    _ => ThemeMode.dark,
  };

  Locale get locale => localeOf(language);

  static const textSizes = ['small', 'normal', 'large'];
  double get textFactor => switch (textSize) {
    'small' => 0.9,
    'large' => 1.12,
    _ => 1.0,
  };

  static const perfLevels = ['lite', 'balanced', 'max'];
  bool get canHighRefresh => maxRefresh > 61;

  String get perfLevel {
    final refresh = highRefresh && canHighRefresh;
    if (!blurOn && !fineOn && !refresh && calmMotion) return 'lite';
    if (blurOn && !fineOn && !refresh && !calmMotion) return 'balanced';
    if (blurOn && fineOn && (refresh || !canHighRefresh) && !calmMotion) return 'max';
    return 'custom';
  }

  String? get bgPhotoPath => MediaStore.pathFor(bgPhoto);

  static const bgPatterns = ['none', 'dots', 'grid', 'photo'];

  // Dirty-only coalesced persistence (PC-022).
  bool _dirty = false;
  bool _loading = false;
  Timer? _saveDebounce;
  int _dataRevision = 0;

  bool get isDirty => _dirty;
  int get dataRevision => _dataRevision;

  void _markDirty() {
    _dataRevision++;
    if (_loading) return;
    _dirty = true;
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 400), persistIfDirty);
  }

  void persistNow() {
    _dirty = true;
    persistIfDirty();
  }

  Future<bool> persistIfDirty() async {
    _saveDebounce?.cancel();
    _saveDebounce = null;
    if (_loading || !_dirty) return true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final ok = await prefs.setString(_storageKey, jsonEncode(Store.finite(toJson())));
      if (ok) _dirty = false;
      return ok;
    } catch (_) {
      return false;
    }
  }

  /// Best-effort pre-frame peek of saved Calm Motion and theme so Launch V3.1
  /// resolves saved reduced-motion before the first reveal tick starts (LA-05, D7-016).
  Future<void> peekStartupCalmMotion() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.isEmpty) return;
      final data = Store.decodeState(raw);
      if (data['calm'] is bool) calmMotion = data['calm'] as bool;
      if (data['theme'] is String && {'system', 'dark', 'amoled', 'light'}.contains(data['theme'])) {
        themePref = data['theme'] as String;
      }
    } catch (_) {}
  }

  /// Fast EatInformed cold-start loader: migrates legacy stores if needed and
  /// reads only `eatinformed_settings_v1` (~400B) without deserializing fitness tables.
  Future<void> loadFastBoot() async {
    final prefs = await SharedPreferences.getInstance();
    await LegacyMigration.migrateIfNeeded(prefs);
    final raw = prefs.getString(_storageKey);
    final data = (raw != null && raw.isNotEmpty) ? Store.decodeState(raw) : <String, dynamic>{};
    applyFromMap(data);
  }

  void applyFromMap(Map<String, dynamic> data, {bool notify = true}) {
    _loading = true;
    try {
      if (data['language'] == null) {
        _applyLanguage(PlatformDispatcher.instance.locale.toLanguageTag());
      } else {
        _applyLanguage(data['language'] as String? ?? 'en');
      }

      if (data.isEmpty) {
        profile = Profile()..since = _today();
        themePref = 'system';
        bgPattern = 'dots';
        bgDim = 0.55;
        bgPhoto = '';
        blurOn = true;
        blurEffects = true;
        textSize = 'normal';
        calmMotion = false;
        fineOn = false;
        fineEffects = false;
        highRefresh = false;
        lowEndAsked = false;
        onboarded = false;
        gamification = true;
        hideShots = false;
        toastSound = true;
        foodHardAllergens = true;
        foodAvoidDyes = true;
        foodAvoidSweeteners = false;
        foodAvoidHfcs = true;
        foodAvoidPalmOil = false;
      } else {
        profile = Profile.fromJson((data['profile'] as Map?)?.cast<String, dynamic>() ?? {});
        if (const {'Athlete', 'Atleta', 'Name'}.contains(profile.name)) {
          profile.name = kDefaultName;
        }
        profile.since ??= _today();

        themePref = _themeFrom(data, fallback: 'system');
        bgPattern = data['bg'] as String? ?? 'dots';
        bgDim = ((data['bgDim'] as num?)?.toDouble() ?? 0.55).clamp(0.3, 0.85);
        final media = data['media'];
        bgPhoto = (data['bgPhoto'] as String?) ??
            (media is Map && media['bg'] is String ? media['bg'] as String : '');
        if (!bgPatterns.contains(bgPattern) || (bgPattern == 'photo' && bgPhoto.isEmpty)) {
          bgPattern = 'dots';
        }
        blurOn = data['blur'] as bool? ?? true;
        blurEffects = blurOn;
        final ts = data['textSize'] as String? ?? 'normal';
        textSize = textSizes.contains(ts) ? ts : 'normal';
        calmMotion = data['calm'] as bool? ?? false;
        fineOn = data['fine'] as bool? ?? false;
        fineEffects = fineOn;
        highRefresh = data['hz'] as bool? ?? false;
        DeviceKind.setHighRefresh(highRefresh);
        lowEndAsked = data['lowEndAsked'] as bool? ?? false;
        onboarded = data['onboarded'] as bool? ?? false;
        gamification = data['gamify'] as bool? ?? true;
        hideShots = data['hideShots'] as bool? ?? false;
        toastSound = data['toastSound'] as bool? ?? true;
        foodHardAllergens = data['foodHardAllergens'] as bool? ?? true;
        foodAvoidDyes = data['foodAvoidDyes'] as bool? ?? true;
        foodAvoidSweeteners = data['foodAvoidSweeteners'] as bool? ?? false;
        foodAvoidHfcs = data['foodAvoidHfcs'] as bool? ?? true;
        foodAvoidPalmOil = data['foodAvoidPalmOil'] as bool? ?? false;
      }
      _photoBytes = null;
      _photoCacheKey = null;
      _bannerBytes = null;
      _bannerCacheKey = null;
      _dirty = false;
    } finally {
      _loading = false;
    }
    lookRevision.value++;
    visualRevision.value++;
    if (notify) notifyListeners();
  }

  static DateTime _today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  static String _themeFrom(Map<String, dynamic> data, {required String fallback}) {
    final pref = data['theme'];
    if (pref is String && const ['system', 'dark', 'amoled', 'light'].contains(pref)) return pref;
    final dark = data['dark'];
    if (dark is bool) return dark ? 'dark' : 'light';
    return fallback;
  }

  void _applyLanguage(String code) {
    setAppLanguage(code);
    language = appLanguage;
  }

  void setThemePref(String pref) {
    if (!const ['system', 'dark', 'amoled', 'light'].contains(pref) || themePref == pref) return;
    themePref = pref;
    _markDirty();
    lookRevision.value++;
    visualRevision.value++;
    notifyListeners();
  }

  void systemBrightnessChanged() {
    if (themePref != 'system') return;
    lookRevision.value++;
    visualRevision.value++;
    notifyListeners();
  }

  void setLanguage(String code) {
    final prev = language;
    _applyLanguage(code);
    if (language == prev) return;
    _markDirty();
    lookRevision.value++;
    visualRevision.value++;
    notifyListeners();
  }

  void setTextSize(String size) {
    if (!textSizes.contains(size) || size == textSize) return;
    textSize = size;
    _markDirty();
    lookRevision.value++;
    notifyListeners();
  }

  void setCalmMotion(bool on) {
    if (calmMotion == on) return;
    calmMotion = on;
    _markDirty();
    lookRevision.value++;
    visualRevision.value++;
    notifyListeners();
  }

  void setBlur(bool on) {
    if (blurOn == on) return;
    blurOn = on;
    blurEffects = on;
    _markDirty();
    visualRevision.value++;
    notifyListeners();
  }

  void setPerfLevel(String level) {
    if (!perfLevels.contains(level)) return;
    final max = level == 'max';
    final nextBlur = level != 'lite';
    final nextCalm = level == 'lite';
    blurOn = nextBlur;
    blurEffects = nextBlur;
    calmMotion = nextCalm;
    fineOn = max;
    fineEffects = max;
    highRefresh = max;
    DeviceKind.setHighRefresh(highRefresh);
    _markDirty();
    lookRevision.value++;
    visualRevision.value++;
    notifyListeners();
  }

  void setFine(bool on) {
    if (fineOn == on) return;
    fineOn = on;
    fineEffects = on;
    _markDirty();
    visualRevision.value++;
    notifyListeners();
  }

  void setHighRefresh(bool on) {
    if (highRefresh == on) return;
    highRefresh = on;
    DeviceKind.setHighRefresh(on);
    _markDirty();
    notifyListeners();
  }

  Future<void> readDisplay() async {
    final hz = await DeviceKind.maxRefresh();
    if (hz == maxRefresh) return;
    maxRefresh = hz;
    notifyListeners();
  }

  void markLowEndAsked() {
    if (lowEndAsked) return;
    lowEndAsked = true;
    _markDirty();
  }

  void completeOnboarding() {
    onboarded = true;
    persistNow();
    notifyListeners();
  }

  void setBgPattern(String v) {
    if (!bgPatterns.contains(v)) return;
    if (v == 'photo' && bgPhoto.isEmpty) return;
    if (bgPattern == v) return;
    bgPattern = v;
    _markDirty();
    visualRevision.value++;
    notifyListeners();
  }

  Future<void> setBgPhoto(String srcPath) async {
    final saved = await MediaStore.importFor('bg', srcPath);
    if (saved == null) return;
    if (bgPhoto.isNotEmpty) {
      await MediaStore.delete(bgPhoto);
    }
    bgPhoto = saved;
    bgPattern = 'photo';
    _markDirty();
    visualRevision.value++;
    notifyListeners();
  }

  void clearBgPhoto() {
    if (bgPhoto.isEmpty && bgPattern != 'photo') return;
    if (bgPhoto.isNotEmpty) {
      MediaStore.delete(bgPhoto);
      bgPhoto = '';
    }
    if (bgPattern == 'photo') bgPattern = 'dots';
    _markDirty();
    visualRevision.value++;
    notifyListeners();
  }

  void setBgDim(double v) {
    final next = v.clamp(0.3, 0.85);
    if (bgDim == next) return;
    bgDim = next;
    _markDirty();
    visualRevision.value++;
    notifyListeners();
  }

  void toggleGamification() {
    gamification = !gamification;
    _markDirty();
    notifyListeners();
  }

  void toggleHideShots() {
    hideShots = !hideShots;
    _markDirty();
    notifyListeners();
  }

  void toggleToastSound() {
    toastSound = !toastSound;
    _markDirty();
    notifyListeners();
  }

  void toggleFoodHardAllergens() {
    foodHardAllergens = !foodHardAllergens;
    _markDirty();
    notifyListeners();
  }

  void toggleFoodAvoidDyes() {
    foodAvoidDyes = !foodAvoidDyes;
    _markDirty();
    notifyListeners();
  }

  void toggleFoodAvoidSweeteners() {
    foodAvoidSweeteners = !foodAvoidSweeteners;
    _markDirty();
    notifyListeners();
  }

  void toggleFoodAvoidHfcs() {
    foodAvoidHfcs = !foodAvoidHfcs;
    _markDirty();
    notifyListeners();
  }

  void toggleFoodAvoidPalmOil() {
    foodAvoidPalmOil = !foodAvoidPalmOil;
    _markDirty();
    notifyListeners();
  }

  Map<String, dynamic> toJson() => {
    'profile': profile.toJson(includeMedia: !mediaFilesActive),
    'dark': dark,
    'theme': themePref,
    'language': language,
    'bg': bgPattern,
    'bgDim': bgDim,
    if (bgPhoto.isNotEmpty) 'bgPhoto': bgPhoto,
    if (!blurOn) 'blur': false,
    if (textSize != 'normal') 'textSize': textSize,
    if (calmMotion) 'calm': true,
    if (fineOn) 'fine': true,
    if (highRefresh) 'hz': true,
    if (lowEndAsked) 'lowEndAsked': true,
    'onboarded': onboarded,
    'gamify': gamification,
    if (hideShots) 'hideShots': true,
    'toastSound': toastSound,
    'foodHardAllergens': foodHardAllergens,
    'foodAvoidDyes': foodAvoidDyes,
    'foodAvoidSweeteners': foodAvoidSweeteners,
    'foodAvoidHfcs': foodAvoidHfcs,
    'foodAvoidPalmOil': foodAvoidPalmOil,
  };

  /// Clear owner-scoped profile identity and route history while preserving device theme/motion settings.
  void clearProfileForSignOut() {
    _saveDebounce?.cancel();
    _saveDebounce = null;
    profile = Profile()..since = _today();
    _photoBytes = null;
    _photoCacheKey = null;
    _bannerBytes = null;
    _bannerCacheKey = null;
    momentsStore.clearInMemoryForSignOut(notify: false);
    _routeStack.clear();
    route = 'home';
    _dirty = true;
    persistIfDirty();
    navRevision.value++;
    visualRevision.value++;
    notifyListeners();
  }

  void resetAllData() {
    _saveDebounce?.cancel();
    _saveDebounce = null;
    profile = Profile()..since = _today();
    _photoBytes = null;
    _photoCacheKey = null;
    _bannerBytes = null;
    _bannerCacheKey = null;
    if (bgPhoto.isNotEmpty) MediaStore.delete(bgPhoto);
    bgPhoto = '';
    bgPattern = 'dots';
    bgDim = 0.55;
    themePref = 'system';
    blurOn = true;
    blurEffects = true;
    textSize = 'normal';
    calmMotion = false;
    fineOn = false;
    fineEffects = false;
    highRefresh = false;
    DeviceKind.setHighRefresh(false);
    gamification = true;
    hideShots = false;
    toastSound = true;
    foodHardAllergens = true;
    foodAvoidDyes = true;
    foodAvoidSweeteners = false;
    foodAvoidHfcs = true;
    foodAvoidPalmOil = false;
    momentsStore.reset(notify: false);
    _routeStack.clear();
    route = 'home';
    onboarded = false;
    _dirty = true;
    persistIfDirty();
    lookRevision.value++;
    navRevision.value++;
    visualRevision.value++;
    notifyListeners();
  }
}

final AppSettings appSettings = AppSettings.instance;
