const String kDefaultName = 'Shopper';
const String kDefaultHandle = 'shopper';

/// EatInformed account profile (display & badge metadata without synthetic fitness defaults).
class Profile {
  Profile({
    this.name = kDefaultName,
    this.sex,
    this.age,
    this.heightCm,
    this.weightKg,
    this.activity,
    this.weeklyGoal,
    this.photo = '',
    this.handle = '',
    this.badge = 'blue',
    this.banner = '',
    this.since,
    List<String>? medals,
  }) : medals = medals ?? [];

  String name;
  String? sex;
  int? age;
  double? heightCm;
  double? weightKg;
  double? activity;
  int? weeklyGoal;
  String photo;
  String handle;
  String badge;
  String banner;
  DateTime? since;
  List<String> medals;

  Map<String, dynamic> toJson({bool includeMedia = true}) => {
        'name': name,
        if (sex != null) 'sex': sex,
        if (age != null) 'age': age,
        if (heightCm != null) 'h': heightCm,
        if (weightKg != null) 'w': weightKg,
        if (activity != null) 'act': activity,
        if (weeklyGoal != null) 'goal': weeklyGoal,
        if (includeMedia && photo.isNotEmpty) 'photo': photo,
        if (handle.isNotEmpty) 'handle': handle,
        'badge': badge,
        if (includeMedia && banner.isNotEmpty) 'banner': banner,
        if (since != null) 'since': since!.toIso8601String(),
        if (medals.isNotEmpty) 'medals': medals,
      };
  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
        name: (j['name'] as String?) ?? kDefaultName,
        sex: j['sex'] as String?,
        age: (j['age'] as num?)?.toInt(),
        heightCm: (j['h'] as num?)?.toDouble(),
        weightKg: (j['w'] as num?)?.toDouble(),
        activity: (j['act'] as num?)?.toDouble(),
        weeklyGoal: (j['goal'] as num?)?.toInt(),
        photo: (j['photo'] as String?) ?? '',
        handle: (j['handle'] as String?) ?? '',
        badge: (j['badge'] as String?) ?? 'blue',
        banner: (j['banner'] as String?) ?? '',
        since: DateTime.tryParse((j['since'] as String?) ?? ''),
        medals: [for (final m in (j['medals'] as List?) ?? const []) '$m'],
      );
}
