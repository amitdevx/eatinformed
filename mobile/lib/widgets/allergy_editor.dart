import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../models/food_contracts.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'ui_kit.dart';

class AllergyEditor extends StatefulWidget {
  const AllergyEditor({
    super.key,
    required this.allergies,
    required this.onChanged,
  });

  final FoodAllergies allergies;
  final ValueChanged<FoodAllergies> onChanged;

  @override
  State<AllergyEditor> createState() => _AllergyEditorState();
}

class _AllergyEditorState extends State<AllergyEditor> {
  final TextEditingController _customController = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  void _addCustom() {
    final text = _customController.text.trim();
    if (text.isEmpty) return;
    if (text.length > 40) {
      setState(() => _error = 'Max 40 characters per allergen.');
      return;
    }
    if (widget.allergies.items.length >= 20) {
      setState(() => _error = 'Maximum 20 allergens reached.');
      return;
    }

    final lower = text.toLowerCase();
    if (widget.allergies.items.any((a) => a.trim().toLowerCase() == lower)) {
      setState(() => _error = 'Allergen already added.');
      return;
    }

    setState(() => _error = null);
    _customController.clear();
    widget.onChanged(widget.allergies.withAdded(text));
  }

  void _toggleCommon(String name) {
    final lower = name.toLowerCase();
    final isSelected = widget.allergies.items.any((a) => a.trim().toLowerCase() == lower);
    if (isSelected) {
      setState(() => _error = null);
      widget.onChanged(widget.allergies.withRemoved(name));
    } else {
      if (widget.allergies.items.length >= 20) {
        setState(() => _error = 'Maximum 20 allergens reached.');
        return;
      }
      setState(() => _error = null);
      widget.onChanged(widget.allergies.withAdded(name));
    }
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final selectedSet = widget.allergies.items.map((e) => e.trim().toLowerCase()).toSet();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Common Allergens',
          style: AppTheme.f(13, weight: FontWeight.w700, color: gc.textSecondary),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final allergen in FoodAllergies.commonAllergens)
              _buildAllergenChip(
                gc,
                allergen,
                isSelected: selectedSet.contains(allergen.toLowerCase()),
                onTap: () => _toggleCommon(allergen),
              ),
          ],
        ),
        const SizedBox(height: 20),
        Text(
          'Add Custom Allergen',
          style: AppTheme.f(13, weight: FontWeight.w700, color: gc.textSecondary),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: AppSpacing.minTarget),
                child: Container(
                  decoration: BoxDecoration(
                    color: gc.bgRaised,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _error != null ? gc.danger : gc.border, width: 1.2),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  child: TextField(
                    controller: _customController,
                    style: AppTheme.f(14, weight: FontWeight.w600, color: gc.text),
                    decoration: InputDecoration(
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      hintText: 'e.g. Corn, Casein, MSG',
                      hintStyle: AppTheme.f(14, color: gc.textSecondary),
                    ),
                    onSubmitted: (_) => _addCustom(),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Pressable(
              onTap: _addCustom,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: AppSpacing.minTarget, minWidth: AppSpacing.minTarget),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: gc.accent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    'Add',
                    style: AppTheme.f(14, weight: FontWeight.w700, color: gc.onAccent),
                  ),
                ),
              ),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 6),
          Text(
            _error!,
            style: AppTheme.f(12, weight: FontWeight.w600, color: gc.danger),
          ),
        ],
        if (widget.allergies.items.isNotEmpty) ...[
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Your Active Guard (${widget.allergies.items.length}/20)',
                  style: AppTheme.f(13, weight: FontWeight.w700, color: gc.textSecondary),
                ),
              ),
              GestureDetector(
                onTap: () => widget.onChanged(const FoodAllergies(items: [])),
                child: Text(
                  'Clear all',
                  style: AppTheme.f(12, weight: FontWeight.w600, color: gc.accent),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in widget.allergies.items)
                _buildActivePill(gc, item, onRemove: () => widget.onChanged(widget.allergies.withRemoved(item))),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildAllergenChip(AppColors gc, String name, {required bool isSelected, required VoidCallback onTap}) {
    return Semantics(
      button: true,
      selected: isSelected,
      label: '$name allergen filter',
      child: Pressable(
        onTap: onTap,
        scale: 0.94,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? gc.accent.withValues(alpha: 0.16) : gc.bgRaised,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected ? gc.accent : gc.border,
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isSelected) ...[
                Icon(PhosphorIconsBold.check, size: 13, color: gc.accent),
                const SizedBox(width: 5),
              ],
              Text(
                name,
                style: AppTheme.f(
                  13,
                  weight: isSelected ? FontWeight.w700 : FontWeight.w600,
                  color: isSelected ? gc.accent : gc.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActivePill(AppColors gc, String name, {required VoidCallback onRemove}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      decoration: BoxDecoration(
        color: gc.bgRaised2,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: gc.border, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            name,
            style: AppTheme.f(13, weight: FontWeight.w600, color: gc.text),
          ),
          const SizedBox(width: 4),
          GestureDetector(
            onTap: onRemove,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Icon(PhosphorIconsBold.x, size: 12, color: gc.textTertiary),
            ),
          ),
        ],
      ),
    );
  }
}
