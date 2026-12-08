import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../l10n/l10n.dart';
import '../../models/food_contracts.dart';
import '../../models/profile.dart';
import '../../services/food_auth_service.dart';
import '../../state/app_settings.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/allergy_editor.dart';
import '../../widgets/glass.dart';
import '../../widgets/photo_source_sheet.dart';
import '../../widgets/profile_avatar.dart';
import '../../widgets/ui_kit.dart';
import '../profile_screen.dart';

void showProfileSheet(BuildContext context) {
  showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _ProfileSheet(),
  );
}

class LanguagePickerSheet extends StatelessWidget {
  const LanguagePickerSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.66),
      padding: sheetPad(context),
      decoration: sheetDecoration(context.gc),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHandle(),
          const SizedBox(height: 16),
          SheetTitle(t.languageLabel),
          const SizedBox(height: 14),
          Flexible(
            child: OptionGroup(scroll: true, [
              for (final code in appLanguages)
                OptionItem(
                  languageNameOf(code),
                  selected: appSettings.language == code,
                  onTap: () {
                    appSettings.setLanguage(code);
                    Navigator.of(context).pop();
                  },
                ),
            ]),
          ),
        ],
      ),
    );
  }
}

class _ProfileSheet extends StatefulWidget {
  const _ProfileSheet();

  @override
  State<_ProfileSheet> createState() => _ProfileSheetState();
}

class _ProfileSheetState extends State<_ProfileSheet> {
  late final TextEditingController _name = TextEditingController(text: appSettings.profile.name);
  late final TextEditingController _handle = TextEditingController(
    text: FoodRepository.instance.account.handle != 'shopper'
        ? FoodRepository.instance.account.handle
        : appSettings.profileHandle,
  );
  bool _saving = false;
  bool _pickingMedia = false;

  @override
  void dispose() {
    _name.dispose();
    _handle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final sheet = gc.bgRaised;
    return Container(
      padding: sheetPad(context, bottom: 16).add(
        EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      ),
      decoration: sheetDecoration(gc),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            const SizedBox(height: 20),
            Text(
              sentenceCase(t.yourProfile),
              style: AppTheme.f(24, weight: FontWeight.w800, color: gc.text, letterSpacing: -0.4),
            ),
            const SizedBox(height: 3),
            Text(
              'Used for your food passport and shopping insights',
              style: AppTheme.f(13, weight: FontWeight.w500, color: gc.textSecondary),
            ),
            const SizedBox(height: 18),
            _top(gc, sheet),
            const SizedBox(height: 16),
            _group(gc, [
              _field(
                gc,
                t.nameLabel,
                TextField(
                  controller: _name,
                  style: AppTheme.f(15.5, weight: FontWeight.w600, color: gc.text),
                  cursorColor: gc.accent,
                  textCapitalization: TextCapitalization.words,
                  decoration: AppTheme.embeddedInputDecoration(
                    hintText: kDefaultName,
                    hintStyle: AppTheme.f(15.5, weight: FontWeight.w600, color: gc.textTertiary),
                    isCollapsed: true,
                  ),
                ),
              ),
              _field(
                gc,
                t.handleLabel,
                Row(
                  children: [
                    Text(
                      '@',
                      style: AppTheme.f(15.5, weight: FontWeight.w700, color: gc.textTertiary),
                    ),
                    const SizedBox(width: 3),
                    Expanded(
                      child: TextField(
                        controller: _handle,
                        style: AppTheme.f(15.5, weight: FontWeight.w600, color: gc.text),
                        cursorColor: gc.accent,
                        decoration: AppTheme.embeddedInputDecoration(
                          hintText: appSettings.profileHandle,
                          hintStyle: AppTheme.f(15.5, weight: FontWeight.w600, color: gc.textTertiary),
                          isCollapsed: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              _row(gc, t.pickBadge, _badgeDots(gc)),
            ]),
            const SizedBox(height: 20),
            Text(
              'ALLERGIES & INTOLERANCES',
              style: AppTheme.f(10.5, weight: FontWeight.w700, color: gc.textTertiary, letterSpacing: 1.2),
            ),
            const SizedBox(height: 10),
            AllergyEditor(
              allergies: FoodRepository.instance.allergies,
              onChanged: (updated) {
                FoodRepository.instance.setAllergies(updated);
                setState(() {});
              },
            ),
            const SizedBox(height: 24),
            PrimaryButton(label: _saving ? 'Saving…' : t.done, onTap: _saving ? null : _save),
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final account = await FoodAuthService.instance.saveProfile(name: _name.text, handle: _handle.text);
      if (!mounted) return;
      appSettings.updateProfile(name: account.name);
      appSettings.setProfileHandle(account.handle);
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _up(VoidCallback action) {
    action();
    setState(() {});
  }

  Widget _top(AppColors gc, Color sheet) {
    final banner = appSettings.profileBanner;
    final photo = appSettings.profilePhoto != null;
    Widget chip(IconData icon) => Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.5),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Icon(icon, size: 14, color: Colors.white),
    );
    Widget remove(String label, VoidCallback onTap) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(
          label,
          style: AppTheme.f(12, weight: FontWeight.w600, color: gc.textSecondary),
        ),
      ),
    );
    return SizedBox(
      height: 168,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 120,
            child: GestureDetector(
              onTap: _pickBanner,
              child: Container(
                decoration: BoxDecoration(
                  color: gc.bgRaised2,
                  borderRadius: BorderRadius.circular(24),
                  image: DecorationImage(
                    image: banner == null ? kDefaultBanner : MemoryImage(banner),
                    fit: BoxFit.cover,
                  ),
                ),
                alignment: Alignment.topRight,
                padding: const EdgeInsets.all(10),
                child: chip(PhosphorIconsRegular.image),
              ),
            ),
          ),
          Positioned(
            left: 14,
            top: 74,
            child: GestureDetector(
              onTap: _pickPhoto,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(color: sheet, shape: BoxShape.circle),
                    child: const ProfileAvatar(size: 82),
                  ),
                  Positioned(right: 0, bottom: 2, child: chip(PhosphorIconsRegular.camera)),
                ],
              ),
            ),
          ),
          Positioned(
            left: 118,
            right: 0,
            top: 128,
            child: Row(
              children: [
                if (photo) remove(t.removePhoto, () => _up(appSettings.clearProfilePhoto)),
                if (photo && banner != null) Text('  ·  ', style: AppTheme.f(12, color: gc.textTertiary)),
                if (banner != null) remove(t.removeCover, () => _up(appSettings.clearProfileBanner)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _group(AppColors gc, List<Widget> rows) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(22)),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Container(height: 1, color: gc.text.withValues(alpha: 0.06)),
            rows[i],
          ],
        ],
      ),
    );
  }

  Widget _field(AppColors gc, String label, Widget input) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [_label(gc, label), const SizedBox(height: 6), input],
      ),
    );
  }

  Future<void> _pickBanner() async {
    if (_pickingMedia || _saving) return;
    _pickingMedia = true;
    try {
      final source = await pickPhotoSource(context);
      if (source == null || !mounted) return;
      final shot = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 900,
        imageQuality: 82,
      );
      if (shot == null || !mounted) return;
      final bytes = await shot.readAsBytes();
      if (!mounted) return;
      _up(() => appSettings.setProfileBanner(bytes));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not load cover photo: $e')));
      }
    } finally {
      _pickingMedia = false;
    }
  }

  Future<void> _pickPhoto() async {
    if (_pickingMedia || _saving) return;
    _pickingMedia = true;
    try {
      final source = await pickPhotoSource(context);
      if (source == null || !mounted) return;
      final shot = await ImagePicker().pickImage(
        source: source,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 80,
      );
      if (shot == null || !mounted) return;
      final bytes = await shot.readAsBytes();
      if (!mounted) return;
      _up(() => appSettings.setProfilePhoto(bytes));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not load profile photo: $e')));
      }
    } finally {
      _pickingMedia = false;
    }
  }

  Widget _badgeDots(AppColors gc) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final id in kProfileBadges) ...[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _up(() => appSettings.setProfileBadge(id)),
            child: Semantics(
              button: true,
              selected: appSettings.profile.badge == id,
              label: t.badgeName(id),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Icon(
                  PhosphorIconsFill.sealCheck,
                  textDirection: TextDirection.ltr,
                  size: appSettings.profile.badge == id ? 26 : 22,
                  color: appSettings.profile.badge == id
                      ? badgeColor(id)
                      : badgeColor(id).withValues(alpha: 0.32),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _label(AppColors gc, String t) => Text(
    t.toUpperCase(),
    style: AppTheme.f(10.5, weight: FontWeight.w700, color: gc.textTertiary, letterSpacing: 1.4),
  );

  Widget _row(AppColors gc, String label, Widget control) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(
        children: [
          Expanded(
            child: Text(
              sentenceCase(label),
              style: AppTheme.f(14.5, weight: FontWeight.w600, color: gc.text),
            ),
          ),
          control,
        ],
      ),
    );
  }
}
