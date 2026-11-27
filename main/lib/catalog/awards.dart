import '../state/fit_state.dart';

String medalAsset(AwardId id) => 'assets/badges/${id.name}.webp';

String medalOffAsset(AwardId id) => 'assets/badges/${id.name}_off.webp';

String medalSpinAsset(AwardId id) => 'assets/badges/spin/${id.name}.webp';

String awardName(AwardId id) => switch (id) {
      AwardId.firstStep => 'First Step',
      AwardId.firstWorkout => 'First Product Scan',
      AwardId.firstRoutine => 'First Shopping List',
      AwardId.firstRecord => 'Clean Choice',
      AwardId.streak3 => '3-Day Clean Streak',
      AwardId.streak7 => 'Clean Week',
      AwardId.workouts10 => '10 Shopping Trips',
      AwardId.tonne1 => '100 Additives Avoided',
      AwardId.sets100 => '100 Foods Verified',
      AwardId.hours10 => '10 Aisle Hours',
      AwardId.workouts50 => '50 Grocery Trips',
      AwardId.tonnes10 => '500 Additives Avoided',
      AwardId.hours50 => '50 Aisle Hours',
      AwardId.streak30 => 'Month of Clean Eating',
      AwardId.sets1000 => '1,000 Foods Verified',
      AwardId.workouts100 => '100 Grocery Trips',
      AwardId.hours100 => 'Master Food Detective',
      AwardId.streak100 => 'Clean Living Master',
      AwardId.tonnes100 => '1,000 Toxic Chemicals Avoided',
      AwardId.workouts365 => 'Year of Clean Foods',
    };

String awardLine(AwardId id) => switch (id) {
      AwardId.firstStep => 'Welcome to EatInformed',
      AwardId.firstWorkout => 'Scanned your first food item',
      AwardId.firstRoutine => 'Created a clean grocery basket',
      AwardId.firstRecord => 'Identified an all-clean NOVA 1 food',
      AwardId.streak3 => '3 consecutive days of food verification',
      AwardId.streak7 => '7 days of mindful eating',
      AwardId.workouts10 => '10 grocery hauls verified',
      AwardId.tonne1 => 'Passed on 100 toxic additives',
      AwardId.sets100 => 'Scanned 100 products',
      AwardId.hours10 => '10 hours of grocery decision time saved',
      AwardId.workouts50 => '50 grocery trips logged',
      AwardId.tonnes10 => 'Shielded from 500 chemical additives',
      AwardId.hours50 => '50 hours of grocery scanning',
      AwardId.streak30 => '30-day clean shopping streak',
      AwardId.sets1000 => 'Scanned 1,000 products',
      AwardId.workouts100 => '100 grocery trips verified',
      AwardId.hours100 => '100 hours of food intelligence',
      AwardId.streak100 => '100 days of mindful shopping',
      AwardId.tonnes100 => 'Avoided 1,000 harmful chemicals',
      AwardId.workouts365 => '365 grocery trips scanned',
    };
