import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/food_contracts.dart' show FoodAccount;
import '../models/food_repository.dart';
import 'catalog_sync_schedule.dart';
import 'catalog_updater.dart';

enum AnalysisEngine { local, cloud, hybrid }

/// A preference is scoped to the repository owner, never to the device settings.
class AnalysisPreference {
  AnalysisPreference._();
  static final instance = AnalysisPreference._();
  final ValueNotifier<AnalysisEngine?> activeMode = ValueNotifier<AnalysisEngine?>(null);
  String? _cachedOwner;

  AnalysisEngine? get cachedForCurrentOwner =>
      _cachedOwner == FoodRepository.instance.account.uid ? activeMode.value : null;

  String _key(String uid) => 'food_analysis_engine_$uid';

  AnalysisEngine _storedOrDefault(SharedPreferences prefs, FoodAccount owner) =>
      AnalysisEngine.values.asNameMap()[prefs.getString(_key(owner.uid))] ??
      (owner.isLocalOnly ? AnalysisEngine.local : AnalysisEngine.cloud);

  Future<AnalysisEngine> read() async {
    final owner = FoodRepository.instance.account;
    final generation = FoodRepository.instance.accountGeneration;
    final prefs = await SharedPreferences.getInstance();
    if (owner.uid != FoodRepository.instance.account.uid ||
        generation != FoodRepository.instance.accountGeneration) {
      throw StateError('Account changed while reading analysis preference.');
    }
    final engine = _storedOrDefault(prefs, owner);
    if (!kIsWeb && Platform.isAndroid && _cachedOwner != owner.uid) {
      try {
        await CatalogSyncSchedule.instance.setActiveMode(engine.name);
      } catch (_) {
        // A scheduler failure cannot prevent reading a saved offline mode.
      }
      if (owner.uid != FoodRepository.instance.account.uid ||
          generation != FoodRepository.instance.accountGeneration) {
        throw StateError('Account changed while reading analysis preference.');
      }
    }
    _cachedOwner = owner.uid;
    activeMode.value = engine;
    return engine;
  }

  Future<void> set(AnalysisEngine engine) async {
    final owner = FoodRepository.instance.account;
    if (owner.uid == 'guest-local') {
      if (engine == AnalysisEngine.local) {
        throw StateError('Create a stable local profile before selecting Local analysis.');
      }
    }
    if (owner.isLocalOnly && engine != AnalysisEngine.local) {
      throw StateError('Connect an account before enabling cloud analysis.');
    }
    final generation = FoodRepository.instance.accountGeneration;
    final prefs = await SharedPreferences.getInstance();
    final previous = prefs.getString(_key(owner.uid));
    if (owner.uid != FoodRepository.instance.account.uid ||
        generation != FoodRepository.instance.accountGeneration) {
      throw StateError('Account changed while changing analysis preference.');
    }
    if (!kIsWeb && Platform.isAndroid) {
      await CatalogUpdater.instance.cancel();
      if (owner.uid != FoodRepository.instance.account.uid ||
          generation != FoodRepository.instance.accountGeneration) {
        throw StateError('Account changed while changing analysis preference.');
      }
    }
    if (!await prefs.setString(_key(owner.uid), engine.name)) {
      throw StateError('Analysis preference could not be saved.');
    }
    if (owner.uid != FoodRepository.instance.account.uid ||
        generation != FoodRepository.instance.accountGeneration) {
      if (previous == null) {
        await prefs.remove(_key(owner.uid));
      } else {
        await prefs.setString(_key(owner.uid), previous);
      }
      throw StateError('Account changed while changing analysis preference.');
    }
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await CatalogSyncSchedule.instance.setActiveMode(engine.name);
      } catch (_) {
        if (owner.uid == FoodRepository.instance.account.uid &&
            generation == FoodRepository.instance.accountGeneration) {
          if (previous == null) {
            await prefs.remove(_key(owner.uid));
          } else {
            await prefs.setString(_key(owner.uid), previous);
          }
          try {
            await CatalogSyncSchedule.instance.setActiveMode(_storedOrDefault(prefs, owner).name);
          } catch (_) {
            // The previous preference remains authoritative if native scheduling is unavailable.
          }
        }
        throw StateError('Analysis mode could not be changed. Your previous choice is still active.');
      }
    }
    if (owner.uid != FoodRepository.instance.account.uid ||
        generation != FoodRepository.instance.accountGeneration) {
      if (previous == null) {
        await prefs.remove(_key(owner.uid));
      } else {
        await prefs.setString(_key(owner.uid), previous);
      }
      if (!kIsWeb && Platform.isAndroid) {
        final current = FoodRepository.instance.account;
        await CatalogSyncSchedule.instance.setActiveMode(_storedOrDefault(prefs, current).name);
      }
      throw StateError('Account changed while changing analysis preference.');
    }
    _cachedOwner = owner.uid;
    activeMode.value = engine;
  }
}

class AnalysisCapabilities {
  const AnalysisCapabilities({
    required this.engine,
    required this.catalogReady,
    required this.ocrSupported,
    required this.connected,
    required this.sessionVerified,
    required this.quotaAvailable,
  });

  final AnalysisEngine engine;
  final bool catalogReady;
  final bool ocrSupported;
  final bool connected;
  final bool sessionVerified;
  final bool quotaAvailable;

  /// Combines the captured owner, selected engine, device support, and a
  /// server-verified quota observation. Resolving Local never calls a server.
  factory AnalysisCapabilities.resolve({
    required AnalysisEngine engine,
    required FoodAccount account,
    required bool catalogReady,
    required bool ocrSupported,
    bool cloudStatusVerified = false,
    bool quotaAvailable = false,
  }) {
    final cloudEligible = account.isActiveSession && !account.isLocalOnly &&
        cloudStatusVerified;
    return AnalysisCapabilities(
      engine: engine,
      catalogReady: catalogReady,
      ocrSupported: ocrSupported,
      connected: cloudEligible,
      sessionVerified: cloudEligible,
      quotaAvailable: cloudEligible && quotaAvailable,
    );
  }

  /// A missing catalog limits reference matches, but observed label text still works offline.
  bool get canAnalyzeLocally => engine != AnalysisEngine.cloud && ocrSupported;
  bool get canAnalyzeInCloud => engine != AnalysisEngine.local && connected && sessionVerified && quotaAvailable;
  bool get needsCatalogSetup => engine != AnalysisEngine.cloud && !catalogReady;
  bool get canOfferHybridEnhancement => engine == AnalysisEngine.hybrid && canAnalyzeInCloud;
}
