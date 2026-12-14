import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/food_repository.dart';
import 'catalog_sync_schedule.dart';

enum AnalysisEngine { local, cloud, hybrid }

/// A preference is scoped to the repository owner, never to the device settings.
class AnalysisPreference {
  AnalysisPreference._();
  static final instance = AnalysisPreference._();

  String _key(String uid) => 'food_analysis_engine_$uid';

  Future<AnalysisEngine> read() async {
    final owner = FoodRepository.instance.account;
    final generation = FoodRepository.instance.accountGeneration;
    final prefs = await SharedPreferences.getInstance();
    if (owner.uid != FoodRepository.instance.account.uid ||
        generation != FoodRepository.instance.accountGeneration) {
      throw StateError('Account changed while reading analysis preference.');
    }
    return AnalysisEngine.values.asNameMap()[prefs.getString(_key(owner.uid))] ??
        (owner.isLocalOnly ? AnalysisEngine.local : AnalysisEngine.cloud);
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
    if (owner.uid != FoodRepository.instance.account.uid ||
        generation != FoodRepository.instance.accountGeneration) {
      throw StateError('Account changed while changing analysis preference.');
    }
    if (!await prefs.setString(_key(owner.uid), engine.name)) {
      throw StateError('Analysis preference could not be saved.');
    }
    if (!kIsWeb && Platform.isAndroid) {
      unawaited(CatalogSyncSchedule.instance.setActiveMode(engine.name).catchError((Object error) {
        debugPrint('Catalog schedule mode could not be updated: $error');
      }));
    }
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

  /// A missing catalog limits reference matches, but observed label text still works offline.
  bool get canAnalyzeLocally => engine != AnalysisEngine.cloud && ocrSupported;
  bool get canAnalyzeInCloud => engine != AnalysisEngine.local && connected && sessionVerified && quotaAvailable;
  bool get needsCatalogSetup => engine != AnalysisEngine.cloud && !catalogReady;
  bool get canOfferHybridEnhancement => engine == AnalysisEngine.hybrid && canAnalyzeInCloud;
}
