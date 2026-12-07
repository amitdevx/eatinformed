import 'dart:async';
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;

import '../models/profile.dart';
import '../services/legacy_migration.dart';
import '../services/local_store.dart';
import 'app_settings.dart';
import 'moments_store.dart';

/// Legacy GymMane award enum kept for compatibility with archived award views & tests.
enum AwardId {
  firstStep,
  firstWorkout,
  firstRoutine,
  firstRecord,
  streak3,
  streak7,
  workouts10,
  tonne1,
  sets100,
  hours10,
  workouts50,
  tonnes10,
  hours50,
  streak30,
  sets1000,
  workouts100,
  hours100,
  streak100,
  tonnes100,
  workouts365,
}

/// Lightweight compatibility facade delegating active EatInformed settings,
/// navigation, profile, and moments to scoped controllers (`AppSettings`, `MomentsStore`).
class FitState extends ChangeNotifier {
  FitState() {
    appSettings.addListener(notifyListeners);
    momentsStore.addListener(notifyListeners);
  }

  Object? session;
  bool get isSessionActive => false;
  List<dynamic> get sessions => const [];
  List<dynamic> get places => const [];
  List<dynamic> get routines => const [];
  final Set<AwardId> pendingAwards = {};
  Map<String, dynamic> _archivedLive = {};

  bool hasAward(AwardId id) => false;
  DateTime? awardWonAt(AwardId id) => null;

  // Navigation & route delegation.
  String get route => appSettings.route;
  set route(String r) => appSettings.resetRoute(r);
  bool get showNav => appSettings.showNav;
  int get routeDepth => appSettings.routeDepth;

  void goHome() => appSettings.goHome();
  void goScanHistory() => appSettings.goScanHistory();
  void goAdditives() => appSettings.goAdditives();
  void goPassport() => appSettings.goPassport();
  void goProgress() => appSettings.goScanHistory();
  void goExercises() => appSettings.goAdditives();
  void goSettings() => appSettings.goSettings();
  void goPreferences() => appSettings.goPreferences();
  void goAwards() => appSettings.goAwards();
  void goMoments() => appSettings.goMoments();
  void goAbout() => appSettings.goAbout();
  void backFromPreferences() => appSettings.backFromPreferences();
  void backFromAwards() => appSettings.backFromAwards();
  void backFromMoments() => appSettings.backFromMoments();
  void backFromAbout() => appSettings.backFromAbout();
  void pushRoute(String r) => appSettings.pushRoute(r);
  void popRoute({String fallback = 'home'}) => appSettings.popRoute(fallback: fallback);
  void resetRoute(String r) => appSettings.resetRoute(r);
  bool handleBack() => appSettings.handleBack();

  // Settings & visual preferences delegation.
  String get themePref => appSettings.themePref;
  bool get dark => appSettings.dark;
  ThemeMode get themeMode => appSettings.themeMode;
  String get language => appSettings.language;
  Locale get locale => appSettings.locale;
  String get bgPattern => appSettings.bgPattern;
  double get bgDim => appSettings.bgDim;
  String? get bgPhotoPath => appSettings.bgPhotoPath;
  bool get blurOn => appSettings.blurOn;
  String get textSize => appSettings.textSize;
  double get textFactor => appSettings.textFactor;
  bool get calmMotion => appSettings.calmMotion;
  bool get fineOn => appSettings.fineOn;
  bool get highRefresh => appSettings.highRefresh;
  double get maxRefresh => appSettings.maxRefresh;
  bool get canHighRefresh => appSettings.canHighRefresh;
  String get perfLevel => appSettings.perfLevel;
  bool get lowEndAsked => appSettings.lowEndAsked;
  set lowEndAsked(bool value) => appSettings.lowEndAsked = value;
  bool get onboarded => appSettings.onboarded;
  set onboarded(bool value) => appSettings.onboarded = value;
  bool get gamification => appSettings.gamification;
  bool get hideShots => appSettings.hideShots;
  bool get toastSound => appSettings.toastSound;

  void setThemePref(String pref) => appSettings.setThemePref(pref);
  void setThemeDark() => appSettings.setThemePref('dark');
  void setThemeLight() => appSettings.setThemePref('light');
  void systemBrightnessChanged() => appSettings.systemBrightnessChanged();
  void setLanguage(String code) => appSettings.setLanguage(code);
  void setTextSize(String size) => appSettings.setTextSize(size);
  void setCalmMotion(bool on) => appSettings.setCalmMotion(on);
  void setBlur(bool on) => appSettings.setBlur(on);
  void setPerfLevel(String level) => appSettings.setPerfLevel(level);
  void setFine(bool on) => appSettings.setFine(on);
  void setHighRefresh(bool on) => appSettings.setHighRefresh(on);
  Future<void> readDisplay() => appSettings.readDisplay();
  void markLowEndAsked() => appSettings.markLowEndAsked();
  void completeOnboarding() => appSettings.completeOnboarding();
  void setBgPattern(String v) => appSettings.setBgPattern(v);
  Future<void> setBgPhoto(String srcPath) => appSettings.setBgPhoto(srcPath);
  void clearBgPhoto() => appSettings.clearBgPhoto();
  void setBgDim(double v) => appSettings.setBgDim(v);
  void toggleGamification() => appSettings.toggleGamification();
  void toggleHideShots() => appSettings.toggleHideShots();
  void toggleToastSound() => appSettings.toggleToastSound();

  // Profile & account media delegation.
  Profile get profile => appSettings.profile;
  set profile(Profile p) => appSettings.profile = p;
  Uint8List? get profilePhoto => appSettings.profilePhoto;
  Uint8List? get profileBanner => appSettings.profileBanner;
  bool get hasOwnIdentity => appSettings.hasOwnIdentity;
  String get displayName => appSettings.displayName;
  String get profileHandle => appSettings.profileHandle;
  DateTime get memberSince => appSettings.memberSince;

  void setProfilePhoto(Uint8List bytes) => appSettings.setProfilePhoto(bytes);
  void clearProfilePhoto() => appSettings.clearProfilePhoto();
  void setProfileBanner(Uint8List bytes) => appSettings.setProfileBanner(bytes);
  void clearProfileBanner() => appSettings.clearProfileBanner();
  void updateProfile({String? name}) => appSettings.updateProfile(name: name);
  void setProfileHandle(String handle) => appSettings.setProfileHandle(handle);
  void setProfileBadge(String badge) => appSettings.setProfileBadge(badge);

  // Moments delegation.
  List<Moment> get moments => momentsStore.moments;
  List<Moment> get momentsNewest => momentsStore.momentsNewest;
  int get momentCount => momentsStore.momentCount;
  Set<String> get momentPicks => momentsStore.momentPicks;
  Future<bool> addMoment(String srcPath, {String note = '', DateTime? date}) =>
      momentsStore.addMoment(srcPath, note: note, date: date);
  void deleteMoment(Moment moment) => momentsStore.deleteMoment(moment);
  void deleteMoments(Iterable<String> files) => momentsStore.deleteMoments(files);
  void toggleMomentPick(String file) => momentsStore.toggleMomentPick(file);
  void clearMomentPicks() => momentsStore.clearMomentPicks();

  void loadFromStore({bool restoreFitnessSession = true}) {
    final data = Store.instance.load();
    appSettings.applyFromMap(data, notify: false);
    final rawMoments = data['moments'];
    if (rawMoments is List) {
      momentsStore.loadFromList(rawMoments, notify: false);
    }
    _archivedLive = {};
    if (!restoreFitnessSession && data['live'] is Map) {
      for (final key in const ['live', 'liveStart', 'liveElapsed', 'livePaused']) {
        if (data.containsKey(key)) _archivedLive[key] = data[key];
      }
    }
    notifyListeners();
  }

  void persistNow() => appSettings.persistNow();

  Map<String, dynamic> toJson() => {
    ...appSettings.toJson(),
    if (momentsStore.moments.isNotEmpty) 'moments': momentsStore.toJsonList(),
    if (session == null) ..._archivedLive,
  };

  void resetAllData() {
    session = null;
    pendingAwards.clear();
    _archivedLive = {};
    unawaited(LegacyMigration.saveLegacyArchive({}));
    appSettings.resetAllData();
  }
}

final fit = FitState();
