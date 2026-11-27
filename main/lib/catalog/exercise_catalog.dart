import '../models/exercise.dart';

const List<Exercise> kExercises = [
  // --- PRESERVATIVES (E200–E299) ---
  Exercise(
    id: 'e211',
    name: 'Sodium Benzoate (E211)',
    primary: 'preservatives',
    secondary: ['beverages', 'condiments'],
    equipment: 'Synthetic Chemical',
    difficulty: 'Intermediate',
    art: 'bottle',
    steps: [
      'Antimicrobial preservative widely added to soft drinks, fruit juices, salad dressings, and pickles.',
      'When combined with Vitamin C (ascorbic acid) under heat or light, it can form benzene, a recognized human carcinogen.',
      'Restricted in high-quality organic foods. Clean Swap: Foods preserved with citric acid or sterile bottling.',
    ],
  ),
  Exercise(
    id: 'e202',
    name: 'Potassium Sorbate (E202)',
    primary: 'preservatives',
    secondary: ['cheese', 'wine', 'bakery'],
    equipment: 'Synthetic Chemical',
    difficulty: 'Beginner',
    art: 'jar',
    steps: [
      'Inhibits mold and yeast in cheeses, yogurt, wine, dips, and baked goods.',
      'Generally recognized as safe (GRAS), though it can trigger contact dermatitis or migraines in sensitive individuals.',
      'Clean Swap: Fermented cultures, salt preservation, or fresh unpreserved dairy.',
    ],
  ),
  Exercise(
    id: 'e250',
    name: 'Sodium Nitrite (E250)',
    primary: 'preservatives',
    secondary: ['cured_meats', 'bacon', 'sausages'],
    equipment: 'Synthetic Chemical',
    difficulty: 'Advanced',
    art: 'meat',
    steps: [
      'Color-fixing preservative used in bacon, hot dogs, ham, and deli meats to prevent botulism.',
      'Forms carcinogenic nitrosamines when heated at high cooking temperatures or exposed to stomach acid.',
      'WHO classifies processed meats with nitrites as Group 1 carcinogens. Clean Swap: Uncured celery-powder meats or fresh cuts.',
    ],
  ),
  Exercise(
    id: 'e223',
    name: 'Sodium Metabisulfite (E223)',
    primary: 'preservatives',
    secondary: ['dried_fruit', 'wine', 'cider'],
    equipment: 'Synthetic Chemical',
    difficulty: 'Intermediate',
    art: 'fruit',
    steps: [
      'Sulfiting agent used to prevent browning in dried fruits (apricots, raisins) and preserve wine and cider.',
      'Triggers severe bronchospasm, asthma attacks, and hives in sulfite-sensitive individuals.',
      'Clean Swap: Naturally sun-dried unsulfured organic fruits (brown apricots, dark raisins).',
    ],
  ),
  Exercise(
    id: 'e282',
    name: 'Calcium Propionate (E282)',
    primary: 'preservatives',
    secondary: ['bread', 'tortillas', 'pastries'],
    equipment: 'Synthetic Chemical',
    difficulty: 'Intermediate',
    art: 'bread',
    steps: [
      'Mold and bacteria inhibitor standard in commercial sliced sandwich breads and fast food buns.',
      'Linked in pediatric clinical trials to irritability, restlessness, inattention, and sleep disruption in children.',
      'Clean Swap: Sourdough bread naturally preserved by lactic acid bacteria or frozen whole grain loaves.',
    ],
  ),
  Exercise(
    id: 'e621',
    name: 'Monosodium Glutamate (MSG / E621)',
    primary: 'preservatives',
    secondary: ['chips', 'instant_noodles', 'seasonings'],
    equipment: 'Refined Extract',
    difficulty: 'Beginner',
    art: 'seasoning',
    steps: [
      'Flavor enhancer that strongly stimulates the umami taste receptors on the tongue.',
      'Some individuals experience MSG symptom complex (transient headaches, flushing, numbness, sweating).',
      'Clean Swap: Nutritional yeast, aged parmesan, dried shiitake powder, or bone broth.',
    ],
  ),
  Exercise(
    id: 'e319',
    name: 'TBHQ (Tertiary Butylhydroquinone / E319)',
    primary: 'preservatives',
    secondary: ['chips', 'crackers', 'fast_food_oils'],
    equipment: 'Petroleum Derived',
    difficulty: 'Advanced',
    art: 'chemical',
    steps: [
      'Synthetic antioxidant derived from butane used to prevent rancidity in processed frying oils and snack fats.',
      'Animal toxicology studies associate chronic exposure with immune system impairment and cellular DNA damage.',
      'Clean Swap: Snacks cooked in cold-pressed coconut oil or extra virgin olive oil with rosemary extract.',
    ],
  ),
  Exercise(
    id: 'e310',
    name: 'Propyl Gallate (E310)',
    primary: 'preservatives',
    secondary: ['meat_products', 'mayonnaise', 'gum'],
    equipment: 'Synthetic Chemical',
    difficulty: 'Intermediate',
    art: 'chemical',
    steps: [
      'Antioxidant preservative used in edible fats, microwave popcorn, and packaged breakfast sausages.',
      'Suspected endocrine disruptor with estrogenic activity; can provoke allergic reactions in asthmatics.',
      'Clean Swap: Natural Vitamin E (mixed tocopherols) or green tea extract.',
    ],
  ),

  // --- ARTIFICIAL DYES (PETROLEUM DERIVED) ---
  Exercise(
    id: 'red40',
    name: 'Red 40 (Allura Red AC / E129)',
    primary: 'artificial_dyes',
    secondary: ['candy', 'cereals', 'soda', 'sports_drinks'],
    equipment: 'Petroleum Derived',
    difficulty: 'Advanced',
    art: 'dye',
    steps: [
      'Synthetic coal-tar and petroleum azo dye added to give bright red coloration to candy, snacks, and juices.',
      'Requires a mandatory health warning label in the European Union: "May have an adverse effect on activity and attention in children."',
      'Clean Swap: Beetroot powder, black carrot juice, elderberry extract, or paprika oleoresin.',
    ],
  ),
  Exercise(
    id: 'yellow5',
    name: 'Yellow 5 (Tartrazine / E102)',
    primary: 'artificial_dyes',
    secondary: ['pickles', 'chips', 'mac_and_cheese'],
    equipment: 'Petroleum Derived',
    difficulty: 'Advanced',
    art: 'dye',
    steps: [
      'Bright yellow azo dye standard in packaged macaroni and cheese, flavored chips, mountain-type sodas, and gelatin.',
      'Strongly correlated with urticaria (hives) and asthma in aspirin-sensitive consumers; linked to behavioral issues in kids.',
      'Clean Swap: Ground organic turmeric (curcumin), annatto seed extract, or saffron.',
    ],
  ),
  Exercise(
    id: 'yellow6',
    name: 'Yellow 6 (Sunset Yellow FCF / E110)',
    primary: 'artificial_dyes',
    secondary: ['bakery', 'cereals', 'sausage_casings'],
    equipment: 'Petroleum Derived',
    difficulty: 'Advanced',
    art: 'dye',
    steps: [
      'Petroleum dye imparting an orange-yellow shade to processed cheese snacks, confectionery, and orange sodas.',
      'Subject to severe restrictions in Scandinavia; can cause allergic symptoms and hyperactivity.',
      'Clean Swap: Natural beta-carotene, carrot concentrate, or pumpkin puree.',
    ],
  ),
  Exercise(
    id: 'blue1',
    name: 'Blue 1 (Brilliant Blue FCF / E133)',
    primary: 'artificial_dyes',
    secondary: ['frosting', 'ice_cream', 'sports_beverages'],
    equipment: 'Petroleum Derived',
    difficulty: 'Intermediate',
    art: 'dye',
    steps: [
      'Synthetic triarylmethane dye used to create vibrant blues and greens in sports drinks, candies, and syrups.',
      'May cross the blood-brain barrier in high concentrations and is banned in several European nations for pediatric foods.',
      'Clean Swap: Natural spirulina (blue-green algae) extract or butterfly pea flower.',
    ],
  ),
  Exercise(
    id: 'blue2',
    name: 'Blue 2 (Indigo Carmine / E132)',
    primary: 'artificial_dyes',
    secondary: ['candies', 'baked_treats', 'pet_food'],
    equipment: 'Petroleum Derived',
    difficulty: 'Intermediate',
    art: 'dye',
    steps: [
      'Dark blue synthetic food coloring synthesized from indigo coal-tar precursors.',
      'Associated in animal feeding trials with brain gliomas and allergic respiratory reactions.',
      'Clean Swap: Organic blueberry juice concentrate or purple sweet potato extract.',
    ],
  ),
  Exercise(
    id: 'red3',
    name: 'Red 3 (Erythrosine / E127)',
    primary: 'artificial_dyes',
    secondary: ['maraschino_cherries', 'popsicles', 'cake_decor'],
    equipment: 'Petroleum Derived',
    difficulty: 'Advanced',
    art: 'dye',
    steps: [
      'Fluorone-based cherry pink synthetic dye used in glazed cherries, sausage casings, and cake frostings.',
      'Recognized animal thyroid carcinogen; banned by the FDA in cosmetics and externally applied drugs, but still permitted in foods.',
      'Clean Swap: Pomegranate extract, hibiscus flower concentrate, or red cabbage juice.',
    ],
  ),
  Exercise(
    id: 'caramel_iv',
    name: 'Caramel Color IV (Ammonia Sulfite / E150d)',
    primary: 'artificial_dyes',
    secondary: ['colas', 'gravies', 'dark_beers'],
    equipment: 'Synthetic Chemical',
    difficulty: 'Intermediate',
    art: 'dye',
    steps: [
      'Manufactured by heating carbohydrates with ammonia and sulfite compounds under high pressure.',
      'Produces chemical byproducts 4-MEI (4-methylimidazole), classified as a possible human carcinogen by IARC.',
      'Clean Swap: Uncolored craft sodas, roasted malt, or blackstrap molasses.',
    ],
  ),

  // --- ARTIFICIAL SWEETENERS ---
  Exercise(
    id: 'aspartame',
    name: 'Aspartame (NutraSweet / E951)',
    primary: 'sweeteners',
    secondary: ['diet_soda', 'sugar_free_gum', 'yogurt'],
    equipment: 'Synthetic Chemical',
    difficulty: 'Advanced',
    art: 'sweetener',
    steps: [
      'Dipeptide artificial sweetener ~200x sweeter than table sugar, common in diet drinks and zero-sugar snacks.',
      'Classified by the WHO / IARC as "possibly carcinogenic to humans" (Group 2B). Metabolizes into methanol and phenylalanine.',
      'Dangerous for patients with phenylketonuria (PKU). Clean Swap: 100% Monk fruit extract or organic Stevia leaf.',
    ],
  ),
  Exercise(
    id: 'sucralose',
    name: 'Sucralose (Splenda / E955)',
    primary: 'sweeteners',
    secondary: ['protein_powders', 'energy_drinks', 'syrups'],
    equipment: 'Synthetic Chemical',
    difficulty: 'Intermediate',
    art: 'sweetener',
    steps: [
      'Chlorinated sucrose derivative that cannot be broken down by human digestive enzymes.',
      'Clinical studies show it can disrupt the gut microbiome balance and form genotoxic chloropropanols when baked.',
      'Clean Swap: Allulose, erythritol (non-GMO), or small amounts of raw honey.',
    ],
  ),
  Exercise(
    id: 'ace_k',
    name: 'Acesulfame Potassium (Ace-K / E950)',
    primary: 'sweeteners',
    secondary: ['zero_sugar_beverages', 'tabletop_sweeteners'],
    equipment: 'Synthetic Chemical',
    difficulty: 'Advanced',
    art: 'sweetener',
    steps: [
      'Calorie-free sweetener often combined with aspartame or sucralose to mask metallic bitter aftertastes.',
      'Synthesized using methylene chloride, a known carcinogen; associated with altered neuro-metabolic signaling.',
      'Clean Swap: Pure organic maple syrup or date syrup.',
    ],
  ),
  Exercise(
    id: 'hfcs',
    name: 'High-Fructose Corn Syrup (HFCS 55/42)',
    primary: 'sweeteners',
    secondary: ['sodas', 'barbecue_sauce', 'breads', 'cereals'],
    equipment: 'Processed Sugar',
    difficulty: 'Advanced',
    art: 'sweetener',
    steps: [
      'Industrial liquid sweetener produced by enzymatically converting corn glucose into free fructose.',
      'Directly metabolized by hepatic pathways, contributing to non-alcoholic fatty liver disease (NAFLD) and insulin resistance.',
      'Clean Swap: Whole fruit sweetening, coconut sugar, or unsweetened alternatives.',
    ],
  ),
  Exercise(
    id: 'saccharin',
    name: 'Saccharin (Sweet\'N Low / E954)',
    primary: 'sweeteners',
    secondary: ['diet_products', 'canned_fruit', 'medicines'],
    equipment: 'Synthetic Chemical',
    difficulty: 'Intermediate',
    art: 'sweetener',
    steps: [
      'Oldest synthetic sweetener (derived from coal tar), 300–400x sweeter than sugar.',
      'Previously carried an FDA warning label for bladder tumors in rodents; still flagged for crossing placental barriers.',
      'Clean Swap: Ripe banana puree, applesauce, or raw stevia leaf infusion.',
    ],
  ),
  Exercise(
    id: 'maltitol',
    name: 'Maltitol & Maltitol Syrup (E965)',
    primary: 'sweeteners',
    secondary: ['keto_bars', 'sugar_free_chocolates', 'gummies'],
    equipment: 'Processed Sugar',
    difficulty: 'Intermediate',
    art: 'sweetener',
    steps: [
      'Hydrogenated disaccharide polyol with a high glycemic index (GI 35-52) despite "sugar-free" marketing.',
      'Ferments rapidly in the colon, causing significant bloating, gas, abdominal cramping, and laxative effects.',
      'Clean Swap: Dark chocolate (85%+ cacao) sweetened with coconut sugar or monk fruit.',
    ],
  ),

  // --- EMULSIFIERS & GUMS ---
  Exercise(
    id: 'carrageenan',
    name: 'Carrageenan (E407)',
    primary: 'emulsifiers',
    secondary: ['almond_milk', 'heavy_cream', 'deli_turkey'],
    equipment: 'Refined Extract',
    difficulty: 'Intermediate',
    art: 'emulsifier',
    steps: [
      'Polysaccharide extract from red seaweed used to thicken and suspend plant milks, creams, and lunch meats.',
      'Degraded forms (poligeenan) induce intestinal ulcerations, systemic inflammation, and leaky gut in animal models.',
      'Clean Swap: Gum-free plant milks (almonds + water + sea salt) or organic heavy cream without additives.',
    ],
  ),
  Exercise(
    id: 'polysorbate80',
    name: 'Polysorbate 80 (Tween 80 / E433)',
    primary: 'emulsifiers',
    secondary: ['salad_dressings', 'ice_cream', 'sauces'],
    equipment: 'Synthetic Chemical',
    difficulty: 'Advanced',
    art: 'emulsifier',
    steps: [
      'Synthetic non-ionic surfactant used to keep oils smoothly emulsified in dressings and frozen desserts.',
      'Proven in clinical research to degrade the protective colonic mucosal layer, triggering colitis and metabolic syndrome.',
      'Clean Swap: Dressings emulsified naturally with Dijon mustard, egg yolk, or avocado.',
    ],
  ),
  Exercise(
    id: 'cmc',
    name: 'Carboxymethylcellulose (CMC / E466)',
    primary: 'emulsifiers',
    secondary: ['diet_dressings', 'frozen_meals', 'frostings'],
    equipment: 'Synthetic Chemical',
    difficulty: 'Intermediate',
    art: 'emulsifier',
    steps: [
      'Chemically modified cellulose gum used as a bulking agent, stabilizer, and thickener.',
      'Shown in human dietary trials to alter gut microbiome species and reduce gut barrier integrity.',
      'Clean Swap: Arrowroot starch, organic tapioca flour, or organic chia gel.',
    ],
  ),
  Exercise(
    id: 'mono_diglycerides',
    name: 'Mono- & Diglycerides (E471)',
    primary: 'emulsifiers',
    secondary: ['bakery_loaves', 'peanut_butter', 'ice_cream'],
    equipment: 'Synthetic Chemical',
    difficulty: 'Intermediate',
    art: 'emulsifier',
    steps: [
      'Emulsifying fats that prevent oil separation in commercial peanut butter and extend soft crumb in bread.',
      'Exempt from FDA trans fat reporting rules, meaning products with 0g trans fat on the label can still contain them.',
      'Clean Swap: 100% single-ingredient peanut butter (peanuts and salt only).',
    ],
  ),
  Exercise(
    id: 'soy_lecithin',
    name: 'Soy Lecithin (Industrial / E322)',
    primary: 'emulsifiers',
    secondary: ['chocolates', 'protein_bars', 'cooking_sprays'],
    equipment: 'Industrial Solvent',
    difficulty: 'Beginner',
    art: 'emulsifier',
    steps: [
      'Byproduct of crude soybean oil refining, extracted using chemical hexane solvent.',
      'Generally well-tolerated, but poses trace soy allergen issues and is almost universally genetically modified (GMO).',
      'Clean Swap: Non-GMO Sunflower lecithin or lecithin-free artisanal chocolate.',
    ],
  ),

  // --- REFINED SEED OILS ---
  Exercise(
    id: 'palm_oil',
    name: 'Refined Palm Oil',
    primary: 'seed_oils',
    secondary: ['pastries', 'hazelnut_spreads', 'crackers'],
    equipment: 'Industrial Solvent',
    difficulty: 'Intermediate',
    art: 'oil',
    steps: [
      'High-palmitic tropical vegetable oil bleached and deodorized under intense industrial heat (>200°C).',
      'High heat refining generates process contaminants glycidyl esters (GE) and 3-MCPD, which EFSA flags for organ toxicity.',
      'Clean Swap: Extra virgin olive oil, cold-pressed avocado oil, or pasture-raised butter.',
    ],
  ),
  Exercise(
    id: 'soybean_oil',
    name: 'Refined Soybean Oil',
    primary: 'seed_oils',
    secondary: ['mayonnaise', 'dressings', 'chips', 'fried_foods'],
    equipment: 'Industrial Solvent',
    difficulty: 'Intermediate',
    art: 'oil',
    steps: [
      'Heavily processed oil extracted via petroleum-derived hexane solvent and bleached.',
      'Extremely high in linoleic acid (omega-6 PUFA), driving pro-inflammatory oxylipin pathways and oxidative stress.',
      'Clean Swap: Cold-pressed olive oil, cold-pressed avocado oil, or grass-fed beef tallow.',
    ],
  ),
  Exercise(
    id: 'canola_oil',
    name: 'Refined Canola Oil (Rapeseed)',
    primary: 'seed_oils',
    secondary: ['packaged_snacks', 'granola', 'restaurant_fries'],
    equipment: 'Industrial Solvent',
    difficulty: 'Intermediate',
    art: 'oil',
    steps: [
      'Extracted from genetically bred low-erucic acid rapeseed using high pressure, solvents, and acid washes.',
      'Easily oxidizes when heated, creating dangerous lipid peroxides and aldehydes that damage vascular walls.',
      'Clean Swap: Virgin coconut oil, cold-pressed macadamia oil, or organic ghee.',
    ],
  ),
  Exercise(
    id: 'cottonseed_oil',
    name: 'Hydrogenated Cottonseed Oil',
    primary: 'seed_oils',
    secondary: ['shortening', 'margarine', 'convenience_snacks'],
    equipment: 'Industrial Solvent',
    difficulty: 'Advanced',
    art: 'oil',
    steps: [
      'Byproduct of commercial cotton farming, frequently exposed to intense agricultural pesticides.',
      'Hydrogenation process produces industrial trans fatty acids, which elevate LDL and lower protective HDL cholesterol.',
      'Clean Swap: Pure grass-fed butter, duck fat, or unrefined extra virgin olive oil.',
    ],
  ),

  // --- BANNED IN EU (DANGEROUS RESTRICTED CHEMICALS) ---
  Exercise(
    id: 'titanium_dioxide',
    name: 'Titanium Dioxide (E171)',
    primary: 'banned_eu',
    secondary: ['candy', 'frostings', 'white_chewing_gum'],
    equipment: 'Synthetic Chemical',
    difficulty: 'Advanced',
    art: 'banned',
    steps: [
      'Nanoparticle mineral pigment added to provide an intense, opaque white luster to sweets and bakery frostings.',
      'Officially BANNED in the European Union (2022) after EFSA concluded it can no longer be considered safe due to genotoxicity.',
      'Clean Swap: Unbleached, uncolored confections or natural rice starch opacity.',
    ],
  ),
  Exercise(
    id: 'potassium_bromate',
    name: 'Potassium Bromate (E924)',
    primary: 'banned_eu',
    secondary: ['commercial_white_bread', 'pizza_crusts', 'rolls'],
    equipment: 'Synthetic Chemical',
    difficulty: 'Advanced',
    art: 'banned',
    steps: [
      'Chemical oxidizing agent used to strengthen bread dough and yield high, fluffy rises.',
      'Recognized by IARC as a category 2B kidney and thyroid carcinogen. Banned in EU, Canada, UK, China, and Brazil, but legal in US.',
      'Clean Swap: Breads made with certified unbromated flour, organic sprouted grain, or sourdough.',
    ],
  ),
  Exercise(
    id: 'azodicarbonamide',
    name: 'Azodicarbonamide (ADA / E927a)',
    primary: 'banned_eu',
    secondary: ['fast_food_buns', 'tortillas', 'bagels'],
    equipment: 'Synthetic Chemical',
    difficulty: 'Advanced',
    art: 'banned',
    steps: [
      'Chemical blowing agent and flour bleach (also used to manufacture yoga mats and synthetic rubber soles).',
      'Breaks down into semicarbazide and urethane during baking. Strictly banned in EU food products with criminal penalties.',
      'Clean Swap: Artisan bakery breads using only flour, water, yeast, and salt.',
    ],
  ),
  Exercise(
    id: 'bha_bht',
    name: 'BHA & BHT (E320 / E321)',
    primary: 'banned_eu',
    secondary: ['cereals', 'cured_meats', 'chips', 'chewing_gum'],
    equipment: 'Petroleum Derived',
    difficulty: 'Advanced',
    art: 'banned',
    steps: [
      'Synthetic coal-tar antioxidants added to packaging wax and fatty foods to prevent rancidity.',
      'BHA is classified as a human carcinogen under California Prop 65 and an endocrine disruptor. Severely restricted in EU infant foods.',
      'Clean Swap: Natural rosemary extract (E392) or Vitamin C (ascorbyl palmitate).',
    ],
  ),
  Exercise(
    id: 'propylparaben',
    name: 'Propylparaben (E216)',
    primary: 'banned_eu',
    secondary: ['tortillas', 'muffins', 'trail_mix'],
    equipment: 'Synthetic Chemical',
    difficulty: 'Advanced',
    art: 'banned',
    steps: [
      'Preservative from the paraben chemical family used to prevent microbial growth in baked goods and food dyes.',
      'Proven endocrine-disrupting chemical that mimics estrogen and reduces sperm counts in male animal studies. Banned in EU foods.',
      'Clean Swap: Freshly baked items or refrigeration/freezer preservation.',
    ],
  ),

  // --- COMMON ALLERGENS (TOP 9) ---
  Exercise(
    id: 'peanuts',
    name: 'Peanuts & Peanut Derivatives',
    primary: 'allergens',
    secondary: ['confectionery', 'protein_bars', 'baking'],
    equipment: 'Common Allergen',
    difficulty: 'Advanced',
    art: 'allergen',
    steps: [
      'One of the most potent food allergens; can trigger severe IgE-mediated systemic anaphylactic shock in minutes.',
      'Susceptible to aflatoxin fungal toxins when stored under warm, humid conditions.',
      'Safe Alternative: Sunflower seed butter, pumpkin seed butter, or allergen-free certified spreads.',
    ],
  ),
  Exercise(
    id: 'wheat_gluten',
    name: 'Wheat Gluten (Gliadin)',
    primary: 'allergens',
    secondary: ['breads', 'pasta', 'cereals', 'soy_sauce'],
    equipment: 'Common Allergen',
    difficulty: 'Intermediate',
    art: 'allergen',
    steps: [
      'Major structural protein in wheat, barley, rye, and triticale grains.',
      'Triggers autoimmune destruction of small intestine villi in Celiac Disease; causes inflammatory distress in NCGS.',
      'Safe Alternative: 100% certified gluten-free rolled oats, quinoa, buckwheat, or cassava flour.',
    ],
  ),
  Exercise(
    id: 'dairy_casein',
    name: 'Cow Milk Casein & Whey',
    primary: 'allergens',
    secondary: ['milk', 'cheese', 'protein_powders', 'baked_goods'],
    equipment: 'Common Allergen',
    difficulty: 'Intermediate',
    art: 'allergen',
    steps: [
      'Bovine dairy proteins (casein and whey) and disaccharide lactose sugar.',
      'Frequent cause of pediatric food allergy and adult hypolactasia (lactose intolerance, gas, cramps, diarrhea).',
      'Safe Alternative: Coconut milk yogurt, almond milk, or organic brown rice protein.',
    ],
  ),
  Exercise(
    id: 'soy_protein',
    name: 'Soy Protein & Soybeans',
    primary: 'allergens',
    secondary: ['meat_analogs', 'protein_bars', 'tofu'],
    equipment: 'Common Allergen',
    difficulty: 'Intermediate',
    art: 'allergen',
    steps: [
      'Top allergen protein found in edamame, soy protein isolate, soy milk, and texturized vegetable protein.',
      'Contains phytoestrogens (isoflavones) and enzyme inhibitors that interfere with protein digestion if unfermented.',
      'Safe Alternative: Pea protein isolate, hemp seeds, or pumpkin seed protein.',
    ],
  ),
  Exercise(
    id: 'eggs',
    name: 'Egg Protein (Ovalbumin)',
    primary: 'allergens',
    secondary: ['mayonnaise', 'pastries', 'pasta'],
    equipment: 'Common Allergen',
    difficulty: 'Intermediate',
    art: 'allergen',
    steps: [
      'Major food allergen concentrated primarily in egg whites (ovalbumin, ovomucoid).',
      'Can cause hives, eczema flare-ups, and respiratory reactions in sensitive children and adults.',
      'Safe Alternative: Aquafaba (chickpea broth), ground flaxseed gel, or applesauce in baking.',
    ],
  ),
  Exercise(
    id: 'tree_nuts',
    name: 'Tree Nuts (Almonds, Walnuts, Cashews)',
    primary: 'allergens',
    secondary: ['nut_milks', 'granola', 'baked_goods'],
    equipment: 'Common Allergen',
    difficulty: 'Advanced',
    art: 'allergen',
    steps: [
      'Distinct from peanuts; includes walnuts, almonds, hazelnuts, cashews, pistachios, and pecans.',
      'High risk of cross-contact in packaging plants; severe allergen that typically persists for life.',
      'Safe Alternative: Roasted pumpkin seeds, watermelon seeds, or organic hemp hearts.',
    ],
  ),

  // --- CLEAN INGREDIENTS & WHOLE FOODS (NOVA GROUP 1) ---
  Exercise(
    id: 'rolled_oats',
    name: 'Organic Rolled Oats',
    primary: 'clean_ingredients',
    secondary: ['breakfast', 'baking', 'granola'],
    equipment: 'Whole Food',
    difficulty: 'Beginner',
    art: 'clean',
    steps: [
      '100% minimally processed whole oat groats steamed and rolled flat with zero chemical preservatives.',
      'Rich in beta-glucan soluble dietary fiber, which clinical research demonstrates lowers LDL blood cholesterol.',
      'Dietary Quality: 100% Clean Whole Food · NOVA Group 1 (Unprocessed).',
    ],
  ),
  Exercise(
    id: 'olive_oil',
    name: 'Extra Virgin Olive Oil',
    primary: 'clean_ingredients',
    secondary: ['salad_dressings', 'cooking', 'drizzling'],
    equipment: 'Whole Food',
    difficulty: 'Beginner',
    art: 'clean',
    steps: [
      'First cold-pressed unrefined oil derived entirely from mechanical olive fruit pressing without heat or chemicals.',
      'Loaded with oleic acid (monounsaturated fat) and oleocanthal polyphenols providing potent systemic anti-inflammatory benefits.',
      'Dietary Quality: 100% Clean Whole Food · NOVA Group 2 (Minimally Processed Culinary Ingredient).',
    ],
  ),
  Exercise(
    id: 'wild_salmon',
    name: 'Wild Alaskan Sockeye Salmon',
    primary: 'clean_ingredients',
    secondary: ['entrees', 'protein', 'omega3'],
    equipment: 'Whole Food',
    difficulty: 'Beginner',
    art: 'clean',
    steps: [
      'Wild-caught ocean fish free from synthetic coloring dyes (astaxanthin) commonly fed to farmed salmon.',
      'Supreme natural source of long-chain EPA and DHA omega-3 fatty acids for cardiovascular and neurological resilience.',
      'Dietary Quality: 100% Clean Whole Food · NOVA Group 1.',
    ],
  ),
  Exercise(
    id: 'raw_honey',
    name: 'Raw Unfiltered Honey',
    primary: 'clean_ingredients',
    secondary: ['natural_sweetener', 'beverages'],
    equipment: 'Whole Food',
    difficulty: 'Beginner',
    art: 'clean',
    steps: [
      'Unpasteurized, unheated honey preserving active bee pollen, beneficial digestive enzymes, and antioxidant flavonoids.',
      'Provides natural sweetness without triggering the extreme glycemic crashes associated with refined corn syrups.',
      'Dietary Quality: Natural Minimally Processed Whole Food.',
    ],
  ),
  Exercise(
    id: 'chia_seeds',
    name: 'Organic Chia Seeds',
    primary: 'clean_ingredients',
    secondary: ['puddings', 'smoothies', 'baking'],
    equipment: 'Whole Food',
    difficulty: 'Beginner',
    art: 'clean',
    steps: [
      'Ancient Mayan seed containing 10g of dietary fiber and 5g of plant-based ALA omega-3 per ounce.',
      'Forms a soothing hydrophilic prebiotic gel that nurtures probiotic gut bacteria and stabilizes postprandial glucose.',
      'Dietary Quality: 100% Clean Whole Superfood · NOVA Group 1.',
    ],
  ),
  Exercise(
    id: 'avocado',
    name: 'Fresh Hass Avocado',
    primary: 'clean_ingredients',
    secondary: ['salads', 'dips', 'spreads'],
    equipment: 'Whole Food',
    difficulty: 'Beginner',
    art: 'clean',
    steps: [
      'Fresh fruit exceptionally high in heart-healthy monounsaturated fats, potassium, and lutein.',
      'Enhances the bioavailability and absorption of fat-soluble vitamins (A, D, E, K) when eaten with meals.',
      'Dietary Quality: 100% Clean Whole Produce · NOVA Group 1.',
    ],
  ),
];

const List<ToolMeta> kToolMeta = [
  ToolMeta('nova', 'NOVA Level', 'Food processing classification'),
  ToolMeta('glycemic', 'Glycemic Load', 'Blood sugar impact calculator'),
  ToolMeta('sodium', 'Sodium & Salt', 'Daily heart health gauge'),
  ToolMeta('shelf_life', 'Shelf Life', 'Open food safety & freshness tracker'),
  ToolMeta('bmi', 'BMI', 'Body mass index'),
  ToolMeta('cal', 'Calories', 'Calories & macros'),
  ToolMeta('bf', 'Body Fat', 'Body fat percentage'),
  ToolMeta('ffmi', 'FFMI', 'Fat-free mass index'),
  ToolMeta('protein', 'Protein', 'Daily protein'),
  ToolMeta('water', 'Water', 'Daily water'),
];

const List<String> kFilterMuscles = [
  'preservatives',
  'artificial_dyes',
  'sweeteners',
  'emulsifiers',
  'seed_oils',
  'banned_eu',
  'allergens',
  'clean_ingredients',
];

const Map<String, List<String>> kBodyZones = {
  'Preservatives': ['preservatives'],
  'Artificial Dyes': ['artificial_dyes'],
  'Sweeteners': ['sweeteners'],
  'Emulsifiers': ['emulsifiers'],
  'Seed Oils': ['seed_oils'],
  'Banned in EU': ['banned_eu'],
  'Allergens': ['allergens'],
  'Clean Whole Foods': ['clean_ingredients'],
};

const List<String> kDifficulties = ['Beginner', 'Intermediate', 'Advanced'];

const List<String> kEquipment = [
  'Synthetic Chemical',
  'Petroleum Derived',
  'Industrial Solvent',
  'Processed Sugar',
  'Refined Extract',
  'Whole Food',
  'Common Allergen',
  'Other',
];

const List<String> kFilterEquipment = [
  'Synthetic Chemical',
  'Petroleum Derived',
  'Industrial Solvent',
  'Processed Sugar',
  'Refined Extract',
  'Whole Food',
  'Common Allergen',
  'Other',
];

const Set<String> kNeedsKit = {};

const List<String> kWarmupIds = [];

const Set<String> kStretchIds = {};

const Set<String> kCalisthenicsEquipment = {'Whole Food', 'Other'};

const Map<String, String> kSportIcons = {};

const Set<String> kCardioExtras = {};

const List<List<String>> kProgressions = [];

const Set<String> kSlowReps = {};

String? nextStepOf(String id) {
  for (final chain in kProgressions) {
    final at = chain.indexOf(id);
    if (at >= 0 && at + 1 < chain.length) return chain[at + 1];
  }
  return null;
}

bool isNoKit(Exercise ex) => !kNeedsKit.contains(ex.id);

const Map<String, String> kExerciseModes = {};
