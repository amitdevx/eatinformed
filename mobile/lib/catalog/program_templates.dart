class ProgramDay {
  const ProgramDay(this.name, this.exercises, {this.weekday});

  final String name;
  final List<(String, int)> exercises;
  final int? weekday;
}

class ProgramTemplate {
  const ProgramTemplate(this.id, this.name, this.days);

  final String id;
  final String name;
  final List<ProgramDay> days;
}

const List<ProgramTemplate> kProgramTemplates = [
  ProgramTemplate('clean_pantry', 'Clean Whole Foods Basket', [
    ProgramDay('Whole Produce & Grains', [
      ('Organic Rolled Oats', 1),
      ('Organic Chia Seeds', 1),
      ('Fresh Hass Avocado', 1),
      ('Extra Virgin Olive Oil', 1),
      ('Wild Alaskan Sockeye Salmon', 1),
      ('Raw Unfiltered Honey', 1),
    ], weekday: 1),
  ]),
  ProgramTemplate('additive_free', 'Additive-Free Pantry Essentials', [
    ProgramDay('Pantry Essentials', [
      ('Organic Rolled Oats', 1),
      ('Extra Virgin Olive Oil', 1),
      ('Raw Unfiltered Honey', 1),
      ('Organic Chia Seeds', 1),
    ], weekday: 3),
  ]),
  ProgramTemplate('allergen_shield', 'Allergen-Safe Grocery Basket', [
    ProgramDay('Gluten & Dairy Free', [
      ('Organic Rolled Oats', 1),
      ('Fresh Hass Avocado', 1),
      ('Wild Alaskan Sockeye Salmon', 1),
      ('Extra Virgin Olive Oil', 1),
    ], weekday: 5),
  ]),
];
