import 'package:flutter/material.dart';
import '../models/food_contracts.dart';

/// Decorative food milestone art. Achievement state comes from the model.
class FoodMedalArt extends StatelessWidget {
  const FoodMedalArt(this.milestone, {super.key, required this.size, required this.fallbackColor});
  final FoodMilestone milestone;
  final double size;
  final Color fallbackColor;

  @override
  Widget build(BuildContext context) {
    final state = milestone.isEarned ? 'earned' : 'locked';
    return Image.asset(
      'assets/img/food-${milestone.id}-$state.webp',
      width: size, height: size, fit: BoxFit.contain,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => Icon(milestone.icon, size: size * .55, color: fallbackColor),
    );
  }
}
