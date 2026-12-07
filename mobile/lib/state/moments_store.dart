import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/media_store.dart';

/// Saved user photo moment with capture date and optional note.
class Moment {
  const Moment(this.date, this.file, {this.note = ''});

  final DateTime date;
  final String file;
  final String note;

  Map<String, dynamic> toJson() => {
    'd': date.toIso8601String(),
    'f': file,
    if (note.isNotEmpty) 'n': note,
  };

  factory Moment.fromJson(Map<String, dynamic> j) => Moment(
    DateTime.tryParse((j['d'] as String?) ?? '') ?? DateTime.now(),
    (j['f'] as String?) ?? '',
    note: (j['n'] as String?) ?? '',
  );
}

/// Scoped, lazily loaded photo moments store kept separate from cold-start settings.
class MomentsStore extends ChangeNotifier {
  MomentsStore._();
  static final MomentsStore instance = MomentsStore._();

  static const storageKey = 'eatinformed_moments_v1';

  final List<Moment> moments = [];
  final Set<String> momentPicks = {};
  bool _loaded = false;
  int _revision = 0;
  List<Moment>? _sortedCache;
  int _sortedRevision = -1;

  int get revision => _revision;
  bool get isLoaded => _loaded;
  int get momentCount => moments.length;

  List<Moment> get momentsNewest {
    if (_sortedCache != null && _sortedRevision == _revision) {
      return _sortedCache!;
    }
    final out = [...moments]..sort((a, b) => b.date.compareTo(a.date));
    _sortedCache = List.unmodifiable(out);
    _sortedRevision = _revision;
    return _sortedCache!;
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(storageKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          loadFromList(decoded, notify: false);
        }
      } catch (_) {}
    }
    _loaded = true;
    notifyListeners();
  }

  void loadFromList(List<dynamic>? rawList, {bool notify = true}) {
    moments
      ..clear()
      ..addAll([
        for (final item in rawList ?? const [])
          if (item is Map) Moment.fromJson(item.cast<String, dynamic>()),
      ]);
    momentPicks.clear();
    _loaded = true;
    _revision++;
    if (notify) notifyListeners();
  }

  List<Map<String, dynamic>> toJsonList() => [for (final m in moments) m.toJson()];

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(storageKey, jsonEncode(toJsonList()));
    } catch (_) {}
  }

  Future<bool> addMoment(String srcPath, {String note = '', DateTime? date}) async {
    await ensureLoaded();
    final saved = await MediaStore.importFor('moment', srcPath);
    if (saved == null) return false;
    moments.add(Moment(date ?? DateTime.now(), saved, note: note));
    _revision++;
    await _persist();
    notifyListeners();
    return true;
  }

  void deleteMoment(Moment moment) {
    moments.removeWhere((m) => m.file == moment.file);
    MediaStore.delete(moment.file);
    _revision++;
    _persist();
    notifyListeners();
  }

  void deleteMoments(Iterable<String> files) {
    final gone = files.toSet();
    moments.removeWhere((m) => gone.contains(m.file));
    gone.forEach(MediaStore.delete);
    momentPicks.removeAll(gone);
    _revision++;
    _persist();
    notifyListeners();
  }

  void toggleMomentPick(String file) {
    if (!momentPicks.remove(file)) momentPicks.add(file);
    notifyListeners();
  }

  void clearMomentPicks() {
    if (momentPicks.isEmpty) return;
    momentPicks.clear();
    notifyListeners();
  }

  void reset({bool notify = true}) {
    moments.clear();
    momentPicks.clear();
    _sortedCache = null;
    _loaded = true;
    _revision++;
    _persist();
    if (notify) notifyListeners();
  }

  @visibleForTesting
  void resetForTest() {
    moments.clear();
    momentPicks.clear();
    _sortedCache = null;
    _loaded = false;
    _revision = 0;
  }
}

final MomentsStore momentsStore = MomentsStore.instance;
