import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/desktop.dart';
import '../l10n/l10n.dart';
import '../models/profile.dart';
import '../services/food_auth_service.dart';
import '../services/food_account_media.dart';
import '../services/native_google_auth.dart';
import '../services/graphics_mode.dart';
import '../services/alarm_store.dart';
import '../services/auto_backup.dart';
import '../services/backup_zip.dart';
import '../services/home_widget_bridge.dart';
import '../services/notif_sound.dart';
import '../services/rest_alarm.dart';
import '../state/fit_state.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../services/app_icon.dart';
import '../widgets/app_icon_sheet.dart';
import '../widgets/auto_backup_sheet.dart';
import '../widgets/dialogs.dart';
import '../widgets/entrance.dart';
import '../widgets/file_thumb.dart';
import '../widgets/glass.dart';
import '../widgets/health_cards.dart';
import '../widgets/home_cards_panel.dart';
import '../widgets/liquid_notch.dart';
import '../widgets/photo_source_sheet.dart';
import '../widgets/profile_avatar.dart';
import '../widgets/settings_showcase.dart';
import '../widgets/sheet_page.dart';
import '../widgets/steps_card.dart';
import '../widgets/svg_icon.dart';
import '../widgets/ui_kit.dart';
import '../widgets/widget_showcase.dart';
import 'profile_screen.dart';
import '../models/food_contracts.dart';
import '../widgets/allergy_editor.dart';

import '../services/host.dart';
import '../services/file_share.dart';
import '../services/server/server_link.dart';
import '../widgets/server_card.dart';
import 'about_screen.dart';

const _kRepoUrl = 'https://github.com/amitdevx/eatinformed';
const _kBugUrl = 'mailto:support@eatinformed.com?subject=EatInformed%20bug%20report';
const _kFeatureUrl = 'mailto:support@eatinformed.com?subject=EatInformed%20feature%20request';
const _kWebsiteUrl = 'https://eatinformed.amitdevx.tech';
final _settingsGoogleSignInPending = ValueNotifier<bool>(false);

void _reconcileWelcomeLater() {
  unawaited(
    FoodRepository.instance.markWelcome().catchError((Object error) {
      debugPrint('Welcome reconciliation failed: $error');
    }),
  );
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, this.section});

  final String? section;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final id = section;
    WidgetShowcase.warm(context);
    if (id == null && DesktopScope.of(context)) {
      _deskOn = true;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: 400, child: _SettingsHome(screen: this)),
          const SizedBox(width: 30),
          Expanded(
            child: ValueListenableBuilder<String>(
              valueListenable: _desk,
              builder: (context, sec, _) => RiseScope(
                id: 'settings-$sec',
                once: false,
                child: SingleChildScrollView(
                  key: ValueKey(sec),
                  clipBehavior: Clip.none,
                  padding: const EdgeInsets.fromLTRB(0, 112, 32, 48),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsetsDirectional.only(start: 4, bottom: 18),
                        child: Text(
                          titleCase(_sectionTitle(sec)),
                          style: AppTheme.f(24, weight: FontWeight.w800, color: gc.text),
                        ),
                      ),
                      if (sec == 'about')
                        Align(
                          alignment: AlignmentDirectional.topStart,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 720),
                            child: const AboutScreen(embedded: true),
                          ),
                        )
                      else
                        ...riseAll(_sectionBody(context, gc, sec)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }
    if (id == null) {
      _deskOn = false;
      return _SettingsHome(screen: this);
    }
    return RiseScope(
      id: 'settings-$id',
      once: false,
      child: SheetPage(
        title: titleCase(_sectionTitle(id)),
        eyebrow: t.settings,
        onBack: fit.popRoute,
        children: riseAll(_sectionBody(context, gc, id)),
      ),
    );
  }

  List<Widget> _sectionBody(BuildContext context, AppColors gc, String id) {
    switch (id) {
      case 'account':
        final acc = FoodRepository.instance.account;
        return [
          _subhead(gc, 'ACCOUNT PROFILE', top: 6),
          _card(gc, [
            _prefRow(
              gc,
              PhosphorIconsRegular.user,
              'Account Type',
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(
                  acc.state == AccountState.signedOut
                      ? t.foodAccountSignedOut
                      : acc.isGuest
                      ? t.foodAccountGuest
                      : (acc.state == AccountState.offline
                            ? t.foodAccountMemberOffline
                            : t.foodAccountMemberVerified),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: AppTheme.f(13, weight: FontWeight.w600, color: gc.textSecondary),
                ),
              ),
            ),
            if (!acc.isGuest && acc.email.isNotEmpty)
              _prefRow(
                gc,
                PhosphorIconsRegular.envelopeSimple,
                'Email',
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 190),
                  child: Text(
                    acc.email,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: AppTheme.f(13, weight: FontWeight.w600, color: gc.textSecondary),
                  ),
                ),
              ),
            _prefRow(
              gc,
              PhosphorIconsRegular.at,
              'Passport Handle',
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(
                  '@${acc.handle}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: AppTheme.f(13, weight: FontWeight.w600, color: gc.textSecondary),
                ),
              ),
            ),
            if (acc.isGuest || acc.state == AccountState.signedOut)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () async {
                  if (_settingsGoogleSignInPending.value) return;
                  _settingsGoogleSignInPending.value = true;
                  try {
                    final guestToken = acc.isGuest
                        ? await FoodAuthService.instance.createGuestSession()
                        : null;
                    final nonce = await FoodAuthService.instance.createGoogleChallenge(
                      guestToken: guestToken,
                    );
                    final res = await NativeGoogleAuth.instance.signIn(nonce: nonce, forcePicker: true);
                    if (res != null) {
                      final serverAcc = await FoodAuthService.instance.authenticateWithGoogle(
                        res,
                        currentGuestToken: guestToken,
                        nonce: nonce,
                      );
                      await FoodRepository.instance.setAccount(serverAcc);
                      await FoodAccountMedia.switchTo(serverAcc.uid);
                      fit.updateProfile(name: serverAcc.name);
                      if (serverAcc.handle.isNotEmpty) fit.setProfileHandle(serverAcc.handle);
                      _reconcileWelcomeLater();
                      final conflict = FoodAuthService.instance.pendingAllergyConflict;
                      if (conflict != null && context.mounted) {
                        final importGuest = await _promptAllergyConflict(context, gc, conflict);
                        if (importGuest != null) {
                          await FoodAuthService.instance.resolveAllergyConflict(importGuest: importGuest);
                        }
                      }
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: gc.bgRaised,
                            content: Text(
                              'Signed in as ${serverAcc.email}',
                              style: AppTheme.f(13, color: gc.text),
                            ),
                          ),
                        );
                      }
                    }
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: gc.bgRaised,
                          content: Text(
                            'Sign-in failed: ${e.toString().replaceAll('Exception: ', '')}',
                            style: AppTheme.f(13, color: gc.text),
                          ),
                        ),
                      );
                    }
                  } finally {
                    _settingsGoogleSignInPending.value = false;
                  }
                },
                child: ValueListenableBuilder<bool>(
                  valueListenable: _settingsGoogleSignInPending,
                  builder: (context, pending, _) => _prefRow(
                    gc,
                    PhosphorIconsRegular.signIn,
                    pending ? 'Connecting to Google…' : 'Sign In with Google',
                    pending
                        ? SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: gc.accent),
                          )
                        : Icon(PhosphorIconsRegular.caretRight, size: 15, color: gc.accent),
                  ),
                ),
              ),
            if (acc.state == AccountState.signedOut)
              ValueListenableBuilder<bool>(
                valueListenable: _settingsGoogleSignInPending,
                builder: (context, pending, _) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: pending
                      ? null
                      : () async {
                          await FoodRepository.instance.setAccount(FoodAccount.defaultGuest);
                          fit.updateProfile(name: 'Shopper');
                          fit.setProfileHandle('shopper');
                        },
                  child: Opacity(
                    opacity: pending ? 0.45 : 1,
                    child: _prefRow(
                      gc,
                      PhosphorIconsRegular.userCircle,
                      'Continue as guest',
                      Icon(PhosphorIconsRegular.caretRight, size: 15, color: gc.accent),
                    ),
                  ),
                ),
              ),
            if (!acc.isGuest && acc.state != AccountState.signedOut)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () async {
                  if (_settingsGoogleSignInPending.value) return;
                  _settingsGoogleSignInPending.value = true;
                  try {
                    final nonce = await FoodAuthService.instance.createGoogleChallenge();
                    final result = await NativeGoogleAuth.instance.signIn(nonce: nonce, forcePicker: true);
                    if (result == null || !context.mounted) return;
                    final switched = await FoodAuthService.instance.authenticateWithGoogle(
                      result,
                      nonce: nonce,
                    );
                    await FoodRepository.instance.setAccount(switched);
                    await FoodAccountMedia.switchTo(switched.uid);
                    fit.updateProfile(name: switched.name);
                    fit.setProfileHandle(switched.handle);
                    _reconcileWelcomeLater();
                    final conflict = FoodAuthService.instance.pendingAllergyConflict;
                    if (conflict != null && context.mounted) {
                      final importGuest = await _promptAllergyConflict(context, gc, conflict);
                      if (importGuest != null) {
                        await FoodAuthService.instance.resolveAllergyConflict(importGuest: importGuest);
                      }
                    }
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: gc.bgRaised,
                          content: Text(
                            'Switched to ${switched.email}',
                            style: AppTheme.f(13, color: gc.text),
                          ),
                        ),
                      );
                    }
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: gc.bgRaised,
                          content: Text(
                            'Account switch failed: ${e.toString().replaceAll('Exception: ', '')}',
                            style: AppTheme.f(13, color: gc.text),
                          ),
                        ),
                      );
                    }
                  } finally {
                    _settingsGoogleSignInPending.value = false;
                  }
                },
                child: ValueListenableBuilder<bool>(
                  valueListenable: _settingsGoogleSignInPending,
                  builder: (context, pending, _) => _prefRow(
                    gc,
                    PhosphorIconsRegular.arrowsLeftRight,
                    pending ? 'Connecting to Google…' : 'Switch Google Account',
                    pending
                        ? SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: gc.accent),
                          )
                        : Icon(PhosphorIconsRegular.caretRight, size: 15, color: gc.accent),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 20),
          if (acc.state != AccountState.signedOut)
            _card(gc, [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () async {
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      backgroundColor: gc.bgRaised,
                      title: Text(
                        acc.isGuest ? 'Reset Guest Profile' : 'Sign Out',
                        style: AppTheme.f(17, weight: FontWeight.w700, color: gc.text),
                      ),
                      content: Text(
                        acc.isGuest
                            ? 'This clears this device’s guest profile, saved allergy preferences, cached scans, and media. Server scan records are not deleted.'
                            : 'Sign out from ${acc.email} on this device? The session will be cleared. This account’s saved local results will remain separate.',
                        style: AppTheme.f(14, color: gc.textSecondary),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(false),
                          child: Text('Cancel', style: AppTheme.f(14, color: gc.textSecondary)),
                        ),
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(true),
                          child: Text(
                            acc.isGuest ? 'Reset' : 'Sign Out',
                            style: AppTheme.f(14, weight: FontWeight.w700, color: gc.danger),
                          ),
                        ),
                      ],
                    ),
                  );
                  if (confirmed == true && context.mounted) {
                    try {
                      if (acc.isGuest) {
                        await FoodAuthService.instance.resetGuestProfile();
                      } else {
                        await FoodAuthService.instance.signOut();
                        await FoodAccountMedia.switchTo('signed-out');
                      }
                      fit.updateProfile(name: 'Shopper');
                      fit.setProfileHandle('shopper');
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: gc.bgRaised,
                            content: Text(
                              acc.isGuest
                                  ? 'Guest profile & scan cache reset.'
                                  : 'Signed out successfully. Local session cleared.',
                              style: AppTheme.f(13, color: gc.text),
                            ),
                          ),
                        );
                      }
                    } catch (_) {
                      if (context.mounted)
                        _snack(context, 'Could not finish this account action. Please retry.');
                    }
                  }
                },
                child: _prefRow(
                  gc,
                  PhosphorIconsRegular.signOut,
                  acc.isGuest ? 'Reset Guest Profile' : 'Sign Out',
                  Icon(PhosphorIconsRegular.caretRight, size: 15, color: gc.danger),
                ),
              ),
            ]),
        ];
      case 'general':
        return [
          _card(gc, [
            _choiceRow(
              context,
              gc,
              PhosphorIconsRegular.moon,
              t.theme,
              [
                ('system', t.themeAuto, PhosphorIconsRegular.circleHalf),
                ('dark', t.darkTheme, PhosphorIconsRegular.moon),
                ('amoled', t.amoledTheme, PhosphorIconsRegular.moonStars),
                ('light', t.lightTheme, PhosphorIconsRegular.sun),
              ],
              () => fit.themePref,
              fit.setThemePref,
              hint: t.themeAutoHint,
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _editLanguage(context),
              child: _prefRow(
                gc,
                PhosphorIconsRegular.translate,
                t.languageLabel,
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      languageNameOf(fit.language),
                      style: AppTheme.f(13, weight: FontWeight.w600, color: gc.textSecondary),
                    ),
                    const SizedBox(width: 6),
                    Icon(PhosphorIconsRegular.caretRight, size: 15, color: gc.textTertiary),
                  ],
                ),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _editBackground(context),
              child: _prefRow(
                gc,
                PhosphorIconsRegular.image,
                t.background,
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _bgName(fit.bgPattern),
                      style: AppTheme.f(13, weight: FontWeight.w600, color: gc.textSecondary),
                    ),
                    const SizedBox(width: 6),
                    Icon(PhosphorIconsRegular.caretRight, size: 15, color: gc.textTertiary),
                  ],
                ),
              ),
            ),
            if (AppIcon.available)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => showAppIconSheet(context),
                child: _prefRow(
                  gc,
                  PhosphorIconsRegular.appWindow,
                  t.appIcon,
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ValueListenableBuilder<String>(
                        valueListenable: AppIcon.current,
                        builder: (_, _, _) => AppIconThumb(AppIcon.style, size: 26),
                      ),
                      const SizedBox(width: 8),
                      Icon(PhosphorIconsRegular.caretRight, size: 15, color: gc.textTertiary),
                    ],
                  ),
                ),
              ),

            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _performanceSheet(context),
              child: _prefRow(
                gc,
                PhosphorIconsRegular.lightning,
                t.perfSetting,
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 128),
                      child: Text(
                        _perfName(fit.perfLevel),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: AppTheme.f(13, weight: FontWeight.w600, color: gc.textSecondary),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(PhosphorIconsRegular.caretRight, size: 15, color: gc.textTertiary),
                  ],
                ),
              ),
            ),
            _choiceRow(
              context,
              gc,
              PhosphorIconsRegular.textAa,
              t.textSizeSetting,
              [
                ('small', t.textSizeSmall, PhosphorIconsRegular.textAa),
                ('normal', t.textSizeNormal, PhosphorIconsRegular.textAa),
                ('large', t.textSizeLarge, PhosphorIconsRegular.textAa),
              ],
              () => fit.textSize,
              fit.setTextSize,
              hint: t.textSizeHint,
            ),
          ]),
          const SizedBox(height: 22),
          const LookShowcase(),
        ];
      case 'training':
        return [
          _subhead(gc, 'SAVED ALLERGEN PREFERENCES', top: 6),
          _card(gc, [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _editAllergiesSheet(context),
              child: _prefRow(
                gc,
                PhosphorIconsRegular.shieldCheck,
                'Manage My Allergies & Intolerances',
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${FoodRepository.instance.allergies.items.length} active',
                      style: AppTheme.f(13, weight: FontWeight.w600, color: gc.textSecondary),
                    ),
                    const SizedBox(width: 6),
                    Icon(PhosphorIconsRegular.caretRight, size: 15, color: gc.textTertiary),
                  ],
                ),
                hint: 'Manage ingredients that the scan service checks against readable label text.',
              ),
            ),
          ]),
        ];
      case 'alerts':
        return [
          _card(gc, [
            if (!kIsWeb)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _editTrainReminder(context),
                child: _prefRow(
                  gc,
                  PhosphorIconsRegular.bellSimple,
                  t.trainReminder,
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          _reminderValue(context),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: AppTheme.f(13, weight: FontWeight.w600, color: gc.textSecondary),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(PhosphorIconsRegular.caretRight, size: 15, color: gc.textTertiary),
                    ],
                  ),
                  hint: t.trainReminderRowHint,
                ),
              ),
            if (onAndroid)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => showAppSheet<void>(
                  context: context,
                  backgroundColor: Colors.transparent,
                  builder: (_) => const _NotifSoundSheet(),
                ),
                child: _prefRow(
                  gc,
                  PhosphorIconsRegular.musicNotes,
                  t.notifSoundSetting,
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        NotifSound.uris.isEmpty ? t.notifSoundNormal : t.perfCustom,
                        style: AppTheme.f(13, weight: FontWeight.w600, color: gc.textSecondary),
                      ),
                      const SizedBox(width: 6),
                      Icon(PhosphorIconsRegular.caretRight, size: 15, color: gc.textTertiary),
                    ],
                  ),
                  hint: t.notifSoundRowHint,
                ),
              ),
            if (!kIsWeb)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _editAlarmSound(context),
                child: _prefRow(
                  gc,
                  PhosphorIconsRegular.speakerHigh,
                  t.alarmSound,
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 128),
                        child: Text(
                          fit.alarmSoundName ?? t.alarmDefaultName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: AppTheme.f(13, weight: FontWeight.w600, color: gc.textSecondary),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(PhosphorIconsRegular.caretRight, size: 15, color: gc.textTertiary),
                    ],
                  ),
                  hint: t.alarmSoundRowHint,
                ),
              ),
            _choiceRow(
              context,
              gc,
              PhosphorIconsRegular.vibrate,
              t.alarmStyleTitle,
              [
                ('loud', t.alarmStyleLoud, PhosphorIconsRegular.bellRinging),
                ('quiet', t.alarmStyleQuiet, PhosphorIconsRegular.bellSimpleSlash),
                ('vibrate', t.alarmStyleVibrate, PhosphorIconsRegular.vibrate),
              ],
              () => fit.alarmStyle,
              fit.setAlarmStyle,
              hint: t.alarmStyleHint,
              rowHint: t.alarmStyleRowHint,
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: fit.toggleToastSound,
              child: _prefRow(
                gc,
                PhosphorIconsRegular.bellSimple,
                t.toastSoundSetting,
                TinySwitch(on: fit.toastSound),
                hint: t.toastSoundHint,
              ),
            ),
            if (!kIsWeb && !fit.alarmAllowed) ...[
              const SizedBox(height: 14),
              _alarmWarning(context, gc),
              const SizedBox(height: 14),
            ],
          ]),
          const SizedBox(height: 22),
          const AlertsShowcase(),
        ];
      case 'home':
        return [
          HomeCardsPanel(
            onSteps: () async {
              if (await fit.setStepsOn(!fit.stepsOn) || !context.mounted) return;
              showStepsSheet(context);
            },
          ),
          const SizedBox(height: 22),
          _card(gc, [
            if (fit.stepsAvailable)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => showHealthPicker(context),
                child: _prefRow(
                  gc,
                  PhosphorIconsRegular.heartbeat,
                  t.healthSetting,
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (fit.healthShown.isNotEmpty || fit.stepsOn)
                        Text(
                          '${fit.healthShown.length + (fit.stepsOn ? 1 : 0)}',
                          style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.textSecondary),
                        ),
                      const SizedBox(width: 6),
                      Icon(PhosphorIconsBold.caretRight, size: 14, color: gc.textTertiary),
                    ],
                  ),
                  hint: health(t.healthSettingHint),
                ),
              ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: fit.toggleGamification,
              child: _prefRow(
                gc,
                PhosphorIconsRegular.medal,
                t.gamificationSetting,
                TinySwitch(on: fit.gamification),
                hint: t.gamificationHint,
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: fit.togglePass,
              child: _prefRow(
                gc,
                PhosphorIconsRegular.qrCode,
                t.gymPass,
                TinySwitch(on: fit.passOn),
                hint: t.gymPassSettingHint,
              ),
            ),
          ]),
          const SizedBox(height: 22),
          const HomeExtrasShowcase(),
        ];
      case 'beta':
        return [
          _card(gc, [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => fit.setNutritionBeta(!fit.nutritionBeta),
              child: _prefRow(
                gc,
                PhosphorIconsRegular.forkKnife,
                t.nutritionBeta,
                TinySwitch(on: fit.nutritionBeta),
                hint: t.nutritionBetaHint,
                badge: BetaTag(t.sectionBeta, small: true),
              ),
            ),
          ]),
          const SizedBox(height: 28),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 0, 12),
            child: Text(
              t.nutritionAboutTitle.toUpperCase(),
              style: AppTheme.f(10.5, weight: FontWeight.w700, color: gc.textTertiary, letterSpacing: 1.4),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
            decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(26)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: (() {
                final items = <Widget>[];
                for (final (icon, title, body) in [
                  (PhosphorIconsRegular.leaf, t.nutritionAboutWhatTitle, t.nutritionAboutWhat),
                  (PhosphorIconsRegular.shieldCheck, t.nutritionAboutScanTitle, t.nutritionAboutScan),
                  (PhosphorIconsRegular.deviceMobile, t.nutritionAboutLocalTitle, t.nutritionAboutLocal),
                  (PhosphorIconsRegular.flask, t.nutritionAboutBetaTitle, t.nutritionAboutBeta),
                ]) {
                  items.add(
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _rowIcon(gc, icon),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 2),
                                Text(
                                  title,
                                  style: AppTheme.f(14.5, weight: FontWeight.w700, color: gc.text),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  body,
                                  style: AppTheme.f(
                                    13,
                                    weight: FontWeight.w500,
                                    color: gc.textSecondary,
                                    height: 1.45,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                return items;
              })(),
            ),
          ),
          const SizedBox(height: 12),
          _linkGroup(gc, [
            (
              PhosphorIconsRegular.githubLogo,
              t.nutritionAboutSuggest,
              () => _open(context, '$_kRepoUrl/issues'),
            ),
          ]),
        ];
      case 'widgets':
        return [
          _linkGroup(
            gc,
            [
              (
                PhosphorIconsRegular.squaresFour,
                t.addActivityWidget,
                () => _addWidget(context, 'HeatmapWidgetProvider'),
              ),
              (
                PhosphorIconsRegular.chartBar,
                t.addStatsWidget,
                () => _addWidget(context, 'StatsWidgetProvider'),
              ),
              (PhosphorIconsRegular.person, t.addBodyWidget, () => _addWidget(context, 'BodyWidgetProvider')),
              (
                PhosphorIconsRegular.checkCircle,
                t.addTodayWidget,
                () => _addWidget(context, 'TodayWidgetProvider'),
              ),
              (
                PhosphorIconsRegular.calendarCheck,
                t.addWeekWidget,
                () => _addWidget(context, 'WeekWidgetProvider'),
              ),
            ],
            hints: [
              t.widgetHintActivity,
              t.widgetHintStats,
              t.widgetHintBody,
              t.widgetHintToday,
              t.widgetHintWeek,
            ],
          ),
          const SizedBox(height: 22),
          const WidgetShowcase(),
        ];
      case 'data':
        final acc = FoodRepository.instance.account;
        return [
          if (kIsWeb && ServerLink.instance.available) ...[const ServerCard(), const SizedBox(height: 12)],
          _linkGroup(gc, [
            (PhosphorIconsRegular.fileZip, t.exportBackup, () => _exportBackup(context)),
            (PhosphorIconsRegular.downloadSimple, t.importBackup, () => _importBackup(context)),
            if (AutoBackup.instance.supported)
              (PhosphorIconsRegular.clockCounterClockwise, t.autoBackup, () => showAutoBackupSheet(context)),
            (PhosphorIconsRegular.trash, t.resetData, () => _resetAll(context)),
          ], danger: AutoBackup.instance.supported ? 3 : 2),
          if (!acc.isGuest) ...[
            const SizedBox(height: 22),
            _linkGroup(
              gc,
              [
                (PhosphorIconsRegular.fileArrowUp, 'Export Account Data', () => _exportAccount(context)),
                (PhosphorIconsRegular.trash, 'Delete Account', () => _deleteAccount(context)),
              ],
              danger: 2,
              hints: [
                'Download profile, scans, allergies, and milestones as JSON',
                'Permanently delete account and all associated data',
              ],
            ),
          ],
        ];
      default:
        return [
          _linkGroup(
            gc,
            [
              (PhosphorIconsRegular.globe, 'Official Website', () => _open(context, _kWebsiteUrl)),
              (
                PhosphorIconsRegular.envelopeSimple,
                'Support & Feedback',
                () => _open(context, 'mailto:support@eatinformed.com'),
              ),
              (PhosphorIconsRegular.bug, t.reportBug, () => _open(context, _kBugUrl)),
              (PhosphorIconsRegular.lightbulb, t.requestFeature, () => _open(context, _kFeatureUrl)),
            ],
            hints: [
              'Visit eatinformed.com',
              'Get help or share feedback',
              'Report an issue or bug',
              'Suggest an idea or feature',
            ],
          ),
          const SizedBox(height: 28),
          Center(
            child: ExcludeSemantics(
              child: Image.asset(
                'assets/img/support-cat.png',
                width: 300,
                filterQuality: FilterQuality.medium,
              ),
            ),
          ),
          const SizedBox(height: 22),
          Text(
            'Thank you for choosing EatInformed 🤍',
            textAlign: TextAlign.center,
            style: AppTheme.f(22, weight: FontWeight.w800, color: gc.text, height: 1.2),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'EatInformed helps you review food labels. Photos you submit are sent to our analysis service; check the original package for allergen and cross-contact details.',
              textAlign: TextAlign.center,
              style: AppTheme.f(14, weight: FontWeight.w500, color: gc.textSecondary, height: 1.45),
            ),
          ),
          const SizedBox(height: 22),
        ];
    }
  }

  Widget _subhead(AppColors gc, String label, {double top = 18}) => Padding(
    padding: EdgeInsets.fromLTRB(6, top, 0, 10),
    child: Text(
      label.toUpperCase(),
      style: AppTheme.f(10.5, weight: FontWeight.w700, color: gc.textTertiary, letterSpacing: 1.4),
    ),
  );

  Widget _card(AppColors gc, List<Widget> rows) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(26)),
    child: Column(children: rows),
  );

  static String _sectionTitle(String id) => switch (id) {
    'account' => 'Account & Identity',
    'general' => t.sectionGeneral,
    'training' => 'Food Scanner & Allergens',
    'alerts' => t.sectionAlerts,
    'home' => t.sectionHome,
    'widgets' => t.sectionWidgets,
    'beta' => t.sectionBeta,
    'data' => t.sectionData,
    'about' => 'About EatInformed',
    _ => titleCase(t.support),
  };

  static String sectionTitleOf(String id) => _sectionTitle(id);

  List<_Category> _categories() {
    const r = PhosphorIconsRegular.gearSix;
    return [
      _Category('account', PhosphorIconsRegular.user, 'Account & Identity', [
        ('Account Status', PhosphorIconsRegular.user),
        if (FoodRepository.instance.account.isGuest)
          ('Sign In with Google', PhosphorIconsRegular.signIn)
        else
          ('Switch Google Account', PhosphorIconsRegular.arrowsLeftRight),
        if (FoodRepository.instance.account.state != AccountState.signedOut)
          (
            FoodRepository.instance.account.isGuest ? 'Reset Guest Profile' : 'Sign Out',
            PhosphorIconsRegular.signOut,
          ),
      ]),
      _Category('general', PhosphorIconsRegular.slidersHorizontal, _sectionTitle('general'), [
        (t.theme, PhosphorIconsRegular.moon),
        (t.languageLabel, PhosphorIconsRegular.translate),
        (t.background, PhosphorIconsRegular.image),
        if (AppIcon.available) (t.appIcon, PhosphorIconsRegular.appWindow),
        (t.perfSetting, PhosphorIconsRegular.lightning),
        (t.textSizeSetting, PhosphorIconsRegular.textAa),
      ]),
      _Category('training', PhosphorIconsRegular.shieldCheck, 'Food Scanner & Allergens', [
        ('Manage My Allergens', PhosphorIconsRegular.shieldCheck),
      ]),
      _Category('data', PhosphorIconsRegular.database, _sectionTitle('data'), [
        (t.exportBackup, PhosphorIconsRegular.fileZip),
        (t.importBackup, PhosphorIconsRegular.downloadSimple),
        if (AutoBackup.instance.supported) (t.autoBackup, PhosphorIconsRegular.clockCounterClockwise),
        (t.resetData, PhosphorIconsRegular.trash),
      ]),
      _Category('support', PhosphorIconsRegular.heart, _sectionTitle('support'), [
        ('Official Website', PhosphorIconsRegular.globe),
        ('Support & Feedback', PhosphorIconsRegular.envelopeSimple),
        (t.reportBug, PhosphorIconsRegular.bug),
        (t.requestFeature, PhosphorIconsRegular.lightbulb),
      ]),
      _Category('about', PhosphorIconsRegular.info, 'About EatInformed', [('About EatInformed', r)]),
    ];
  }

  static final ValueNotifier<String> _desk = ValueNotifier('general');
  static bool _deskOn = false;

  static void _openCategory(String id) {
    if (_deskOn) {
      _desk.value = id;
    } else if (id == 'about') {
      fit.goAbout();
    } else {
      fit.pushRoute('preferences/$id');
    }
  }

  Widget _prefRow(AppColors gc, IconData icon, String label, Widget control, {String? hint, Widget? badge}) {
    if (hint == null) {
      return _Flash(
        label: label,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                _rowIcon(gc, icon),
                Expanded(
                  child: Text(
                    label,
                    style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.text),
                  ),
                ),
                const SizedBox(width: 12),
                Flexible(
                  fit: FlexFit.loose,
                  child: Align(alignment: AlignmentDirectional.centerEnd, child: control),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return _Flash(
      label: label,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              _rowIcon(gc, icon),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (badge == null)
                      Text(
                        label,
                        style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.text),
                      )
                    else
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              label,
                              style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.text),
                            ),
                          ),
                          const SizedBox(width: 7),
                          badge,
                        ],
                      ),
                    const SizedBox(height: 3),
                    Text(
                      hint,
                      style: AppTheme.f(11.5, weight: FontWeight.w500, color: gc.textSecondary, height: 1.3),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              control,
            ],
          ),
        ),
      ),
    );
  }

  Widget _choiceRow(
    BuildContext context,
    AppColors gc,
    IconData icon,
    String label,
    List<(String, String, IconData)> options,
    String Function() current,
    void Function(String) onPick, {
    String? hint,
    String? rowHint,
  }) {
    final now = current();
    final shown = options.firstWhere((o) => o.$1 == now, orElse: () => options.first);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _choiceSheet(context, label, options, current, onPick, hint: hint),
      child: _prefRow(
        gc,
        icon,
        label,
        hint: rowHint,
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 148),
              child: Text(
                shown.$2,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: AppTheme.f(13, weight: FontWeight.w600, color: gc.textSecondary),
              ),
            ),
            const SizedBox(width: 6),
            Icon(PhosphorIconsRegular.caretRight, size: 15, color: gc.textTertiary),
          ],
        ),
      ),
    );
  }

  void _choiceSheet(
    BuildContext context,
    String title,
    List<(String, String, IconData)> options,
    String Function() current,
    void Function(String) onPick, {
    String? hint,
  }) {
    showAppSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheet) => AnimatedBuilder(
        animation: fit,
        builder: (sheet, _) {
          final gc = sheet.gc;
          final now = current();
          return Container(
            padding: sheetPad(sheet),
            decoration: sheetDecoration(gc),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SheetHandle(),
                  const SizedBox(height: 16),
                  SheetTitle(title),
                  const SizedBox(height: 14),
                  OptionGroup([
                    for (final o in options)
                      OptionItem(
                        o.$2,
                        icon: o.$3,
                        selected: now == o.$1,
                        onTap: () {
                          onPick(o.$1);
                          Navigator.of(sheet).pop();
                        },
                      ),
                  ]),
                  if (hint != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      hint,
                      textAlign: TextAlign.center,
                      style: AppTheme.f(11.5, weight: FontWeight.w500, color: gc.textTertiary, height: 1.4),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  static String _perfName(String level) => switch (level) {
    'lite' => t.perfLite,
    'balanced' => t.perfBalanced,
    'max' => t.perfMax,
    _ => t.perfCustom,
  };

  Future<void> _switchGraphics(BuildContext context) async {
    final ok = await askConfirm(
      context,
      title: t.gfxRestartTitle,
      body: t.gfxRestartBody,
      confirmLabel: t.gfxRestart,
    );
    if (!ok) return;
    fit.persistNow();
    await GraphicsMode.restartWith(!GraphicsMode.compat);
  }

  void _performanceSheet(BuildContext context) {
    fit.readDisplay();
    showAppSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheet) => AnimatedBuilder(
        animation: fit,
        builder: (sheet, _) {
          final gc = sheet.gc;
          final level = fit.perfLevel;
          final hz = fit.maxRefresh.round();
          Widget toggle(IconData icon, String label, String hint, bool on, VoidCallback flip) =>
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  flip();
                },
                child: _prefRow(gc, icon, label, TinySwitch(on: on), hint: hint),
              );
          return AppSheet(
            children: [
              SheetTitle(t.perfSetting, subtitle: t.perfSheetHint),
              const SizedBox(height: 16),
              OptionGroup([
                for (final l in SettingsState.perfLevels)
                  OptionItem(
                    _perfName(l),
                    icon: switch (l) {
                      'lite' => PhosphorIconsRegular.leaf,
                      'balanced' => PhosphorIconsRegular.scales,
                      _ => PhosphorIconsRegular.lightning,
                    },
                    detail: switch (l) {
                      'lite' => t.perfLiteHint,
                      'balanced' => t.perfBalancedHint,
                      _ => fit.canHighRefresh ? t.perfMaxHint(hz) : t.perfMaxHintNoHz,
                    },
                    selected: level == l,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      fit.setPerfLevel(l);
                    },
                  ),
              ]),
              _subhead(gc, t.perfTweak, top: 22),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                decoration: BoxDecoration(color: gc.bgRaised2, borderRadius: BorderRadius.circular(22)),
                child: Column(
                  children: [
                    toggle(
                      PhosphorIconsRegular.drop,
                      t.blurSetting,
                      t.blurSettingHint,
                      fit.blurOn,
                      () => fit.setBlur(!fit.blurOn),
                    ),
                    if (fit.blurOn)
                      toggle(
                        PhosphorIconsRegular.dropHalf,
                        t.perfFine,
                        t.perfFineHint,
                        fit.fineOn,
                        () => fit.setFine(!fit.fineOn),
                      ),
                    if (fit.canHighRefresh)
                      toggle(
                        PhosphorIconsRegular.deviceMobile,
                        t.perfHz(hz),
                        t.perfHzHint,
                        fit.highRefresh,
                        () => fit.setHighRefresh(!fit.highRefresh),
                      ),
                    toggle(
                      PhosphorIconsRegular.waveSine,
                      t.calmMotionSetting,
                      t.calmMotionHint,
                      fit.calmMotion,
                      () => fit.setCalmMotion(!fit.calmMotion),
                    ),
                    if (GraphicsMode.available)
                      toggle(
                        PhosphorIconsRegular.textAa,
                        t.gfxCompat,
                        t.gfxCompatHint,
                        GraphicsMode.compat,
                        () => _switchGraphics(sheet),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _rowIcon(AppColors gc, IconData icon, {Color? color}) => Padding(
    padding: const EdgeInsetsDirectional.only(end: 14),
    child: Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(color: (color ?? gc.text).withValues(alpha: 0.09), shape: BoxShape.circle),
      child: Icon(icon, size: 17, color: color ?? gc.text),
    ),
  );

  Widget _linkGroup(
    AppColors gc,
    List<(IconData, String, VoidCallback)> items, {
    int? danger,
    List<String>? hints,
  }) {
    return Container(
      decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(26)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (int i = 0; i < items.length; i++)
            _Flash(
              label: items[i].$2,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: items[i].$3,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 52),
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: hints == null ? 0 : 13),
                  decoration: BoxDecoration(
                    border: i < items.length - 1
                        ? Border(bottom: BorderSide(color: gc.border.withValues(alpha: 0.6)))
                        : null,
                  ),
                  child: Row(
                    children: [
                      _rowIcon(gc, items[i].$1, color: danger != null && i >= danger ? gc.danger : null),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              items[i].$2,
                              style: AppTheme.f(
                                14.5,
                                weight: FontWeight.w500,
                                color: danger != null && i >= danger ? gc.danger : gc.text,
                              ),
                            ),
                            if (hints != null && i < hints.length) ...[
                              const SizedBox(height: 2),
                              Text(
                                hints[i],
                                style: AppTheme.f(
                                  12,
                                  weight: FontWeight.w500,
                                  color: gc.textTertiary,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Icon(PhosphorIconsRegular.caretRight, size: 15, color: gc.textTertiary),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _resetAll(BuildContext context) async {
    final ok = await askConfirm(
      context,
      title: t.resetTitle,
      body:
          'This clears this device’s app settings, guest cache, and saved media, then signs out. Completed scan records stored by the account service are not deleted.',
      confirmLabel: t.resetConfirm,
    );
    if (!ok) return;
    fit.resetAllData();
    await FoodRepository.instance.reset();
    await FoodAccountMedia.clearCurrent();
    await FoodAuthService.instance.signOut();
    if (context.mounted) _snack(context, t.resetDone);
  }

  Future<void> _exportBackup(BuildContext context) async {
    try {
      final stamp = DateTime.now().toIso8601String().split('T').first;
      final zip = await buildBackupZip();
      if (!context.mounted) return;
      await shareFile(
        'eatinformed-backup-$stamp.zip',
        zip,
        mime: 'application/zip',
        subject: 'EatInformed backup',
      );
    } catch (_) {
      if (context.mounted) _snack(context, t.backupFailed);
    }
  }

  Future<void> _exportAccount(BuildContext context) async {
    final acc = FoodRepository.instance.account;
    if (acc.isGuest) {
      _snack(context, 'Account export is only available for signed-in accounts.');
      return;
    }
    final ok = await askConfirm(
      context,
      title: 'Export Account Data',
      body:
          'This will download a JSON file containing your profile, scan history, allergies, and milestones.',
      confirmLabel: 'Export',
    );
    if (!ok) return;
    try {
      final token = await FoodAuthService.instance.getSessionToken();
      if (token == null) {
        _snack(context, 'Session expired. Please sign in again.');
        return;
      }
      final response = await http.post(
        Uri.parse('${FoodAuthService.defaultApiOrigin}/api/profile'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({}),
      );
      if (response.statusCode != 200) throw Exception('Export failed: ${response.statusCode}');
      final stamp = DateTime.now().toIso8601String().split('T').first;
      await shareFile(
        'eatinformed-account-export-$stamp.json',
        utf8.encode(response.body),
        mime: 'application/json',
        subject: 'EatInformed account export',
      );
      if (context.mounted) _snack(context, 'Account data exported');
    } catch (e) {
      if (context.mounted) _snack(context, 'Export failed: $e');
    }
  }

  Future<void> _deleteAccount(BuildContext context) async {
    final acc = FoodRepository.instance.account;
    if (acc.isGuest) {
      _snack(context, 'Account deletion is only available for signed-in accounts.');
      return;
    }
    final ok = await askConfirm(
      context,
      title: 'Delete Account',
      body:
          'This permanently deletes your account, profile, scan history, allergies, and all associated data. This action cannot be undone.',
      confirmLabel: 'Delete Permanently',
    );
    if (!ok) return;
    final confirmOk = await askConfirm(
      context,
      title: 'Confirm Deletion',
      body: 'Are you absolutely sure? All your data will be permanently deleted.',
      confirmLabel: 'Yes, Delete My Account',
    );
    if (!confirmOk) return;
    try {
      final token = await FoodAuthService.instance.getSessionToken();
      if (token == null) {
        _snack(context, 'Session expired. Please sign in again.');
        return;
      }
      final response = await http.delete(
        Uri.parse('${FoodAuthService.defaultApiOrigin}/api/profile'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) throw Exception('Deletion failed: ${response.statusCode}');
      await FoodAuthService.instance.signOut();
      await FoodRepository.instance.reset();
      await FoodAccountMedia.clearCurrent();
      fit.resetAllData();
      if (context.mounted) _snack(context, 'Account deleted');
    } catch (e) {
      if (context.mounted) _snack(context, 'Deletion failed: $e');
    }
  }

  Future<void> _importBackup(BuildContext context) async {
    final ok = await askConfirm(
      context,
      title: t.importBackup,
      body: t.importHint,
      confirmLabel: t.chooseFile,
    );
    if (!ok) return;

    Uint8List? bytes;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['zip', 'json'],
        withData: true,
      );
      if (result == null) return;
      final picked = result.files.single;
      bytes = picked.bytes ?? (picked.path == null ? null : await File(picked.path!).readAsBytes());
    } catch (_) {
      bytes = null;
    }

    if (!context.mounted) return;
    if (bytes == null) {
      _snack(context, t.backupFailed);
      return;
    }
    bool success = false;
    try {
      success = looksLikeZip(bytes)
          ? await restoreBackupZip(bytes)
          : fit.importJson(utf8.decode(bytes, allowMalformed: true));
    } catch (_) {
      success = false;
    }
    if (context.mounted) {
      _snack(context, success ? t.backupImported : t.backupFailed);
    }
  }

  Widget _alarmWarning(BuildContext context, AppColors gc) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: fit.openNotificationSettings,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: gc.accentSoft,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: gc.accent.withValues(alpha: .3)),
        ),
        child: Row(
          children: [
            Icon(PhosphorIconsRegular.bellSlash, size: 18, color: gc.accent),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.alarmBlockedTitle,
                    style: AppTheme.f(13, weight: FontWeight.w600, color: gc.text),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    t.alarmBlockedBody,
                    style: AppTheme.f(11.5, weight: FontWeight.w500, color: gc.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              t.alarmBlockedAction,
              style: AppTheme.f(12, weight: FontWeight.w700, color: gc.accent, letterSpacing: 1),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context, String url) async {
    var ok = false;
    try {
      ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!ok && context.mounted) _snack(context, t.cantOpenLink);
  }

  Future<void> _addWidget(BuildContext context, String provider) async {
    await HomeWidgetBridge.updateNow(provider: provider);
    try {
      final supported = await HomeWidget.isRequestPinWidgetSupported() ?? false;
      if (!supported) {
        if (context.mounted) _snack(context, t.pinUnsupported);
        return;
      }
      await HomeWidget.requestPinWidget(qualifiedAndroidName: 'com.eatinformed.app.$provider');
    } catch (_) {
      if (context.mounted) _snack(context, t.pinUnsupported);
    }
  }

  String _clockLabel(BuildContext context, int minuteOfDay) =>
      TimeOfDay(hour: minuteOfDay ~/ 60, minute: minuteOfDay % 60).format(context);

  String _reminderValue(BuildContext context) {
    if (fit.trainReminderMin == null) return t.photoEveryOff;
    if (!fit.smartReminder) return _clockLabel(context, fit.trainReminderMin!);
    return _habitLabel(context) ?? t.reminderSmart;
  }

  String? _habitLabel(BuildContext context) {
    final days = fit.usualWeekdays;
    final at = fit.usualStartMinute;
    if (days.isEmpty || at == null) return null;
    final initials = days.map(t.weekdayInitial).join(' ');
    return '$initials · ${_clockLabel(context, at)}';
  }

  void _editTrainReminder(BuildContext context) {
    final gc = context.gc;
    var minutes = fit.trainReminderMin ?? 19 * 60;
    var smart = fit.smartReminder;
    var again = fit.trainAgainMin;
    showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) => Container(
          padding: sheetPad(sheet),
          decoration: sheetDecoration(gc),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetHandle(),
              const SizedBox(height: 16),
              Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  const SizedBox(height: 36, width: double.infinity),
                  SheetTitle(t.trainReminder),
                  if (!smart)
                    Positioned(
                      left: 0,
                      child: RoundAction(
                        label: t.reminderExactTime,
                        onTap: () async {
                          final picked = await showTimePicker(
                            context: sheet,
                            initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
                            initialEntryMode: TimePickerEntryMode.inputOnly,
                            helpText: t.reminderExactTime,
                          );
                          if (picked != null) setSheet(() => minutes = picked.hour * 60 + picked.minute);
                        },
                        child: Icon(PhosphorIconsRegular.pencilSimple, size: 16, color: gc.text),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Center(
                child: SegToggle([
                  SegOption(t.reminderFixed, !smart, () => setSheet(() => smart = false)),
                  SegOption(t.reminderSmart, smart, () => setSheet(() => smart = true)),
                ]),
              ),
              const SizedBox(height: 18),
              if (smart) ...[
                Text(
                  _habitLabel(sheet) ?? t.reminderSmartEmpty,
                  textAlign: TextAlign.center,
                  style: _habitLabel(sheet) == null
                      ? AppTheme.f(12.5, weight: FontWeight.w500, color: gc.textSecondary)
                      : AppTheme.f(22, weight: FontWeight.w700, color: gc.ember),
                ),
                const SizedBox(height: 12),
                Text(
                  t.reminderSmartHint,
                  textAlign: TextAlign.center,
                  style: AppTheme.f(12, weight: FontWeight.w500, color: gc.textSecondary, height: 1.4),
                ),
              ] else ...[
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      StepperControl(
                        value: (minutes ~/ 60).toString().padLeft(2, '0'),
                        minWidth: 34,
                        btnSize: 30,
                        gap: 10,
                        fontSize: 22,
                        onDec: () => setSheet(() => minutes = (minutes - 60 + 1440) % 1440),
                        onInc: () => setSheet(() => minutes = (minutes + 60) % 1440),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                          ':',
                          style: AppTheme.f(22, weight: FontWeight.w700, color: gc.textTertiary),
                        ),
                      ),
                      StepperControl(
                        value: (minutes % 60).toString().padLeft(2, '0'),
                        minWidth: 34,
                        btnSize: 30,
                        gap: 10,
                        fontSize: 22,
                        onDec: () => setSheet(() => minutes = (minutes - 15 + 1440) % 1440),
                        onInc: () => setSheet(() => minutes = (minutes + 15) % 1440),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _clockLabel(sheet, minutes),
                  textAlign: TextAlign.center,
                  style: AppTheme.f(12.5, weight: FontWeight.w600, color: gc.ember),
                ),
                const SizedBox(height: 14),
                Text(
                  t.trainReminderHint,
                  textAlign: TextAlign.center,
                  style: AppTheme.f(12, weight: FontWeight.w500, color: gc.textSecondary, height: 1.4),
                ),
              ],
              const SizedBox(height: 20),
              Container(height: 1, color: gc.border),
              const SizedBox(height: 16),
              Text(
                t.trainAgainLabel,
                textAlign: TextAlign.center,
                style: AppTheme.f(13, weight: FontWeight.w700, color: gc.text),
              ),
              const SizedBox(height: 10),
              Center(
                child: SegToggle([
                  for (final m in SettingsState.trainAgainOptions)
                    SegOption(
                      m == 0 ? t.trainAgainOff : t.trainAgainAfter(m ~/ 60),
                      again == m,
                      () => setSheet(() => again = m),
                    ),
                ]),
              ),
              const SizedBox(height: 8),
              Text(
                t.trainAgainHint,
                textAlign: TextAlign.center,
                style: AppTheme.f(11.5, weight: FontWeight.w500, color: gc.textTertiary, height: 1.4),
              ),
              const SizedBox(height: 18),
              PrimaryButton(
                label: t.save,
                onTap: () {
                  fit.setSmartReminder(smart);
                  fit.setTrainAgain(again);
                  fit.setTrainReminder(minutes);
                  fit.askAlarmPermission(force: true);
                  Navigator.of(sheet).pop();
                },
              ),
              const SizedBox(height: 6),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  fit.setTrainReminder(null);
                  Navigator.of(sheet).pop();
                },
                child: Container(
                  height: 46,
                  alignment: Alignment.center,
                  child: Text(
                    t.photoEveryOff,
                    style: AppTheme.f(13, weight: FontWeight.w600, color: gc.textSecondary, letterSpacing: 1),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _bgName(String pattern) => switch (pattern) {
    'none' => t.bgNone,
    'grid' => t.bgGrid,
    'photo' => t.bgPhoto,
    _ => t.bgDots,
  };

  void _editBackground(BuildContext context) {
    final gc = context.gc;
    showAppSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) {
          final photo = fit.bgPhotoPath;
          return Container(
            padding: sheetPad(sheet),
            decoration: sheetDecoration(gc),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SheetHandle(),
                  const SizedBox(height: 16),
                  SheetTitle(t.background),
                  const SizedBox(height: 14),
                  OptionGroup([
                    for (final (pattern, icon) in const [
                      ('none', PhosphorIconsRegular.square),
                      ('dots', PhosphorIconsRegular.dotsNine),
                      ('grid', PhosphorIconsRegular.gridFour),
                    ])
                      OptionItem(
                        _bgName(pattern),
                        icon: icon,
                        selected: fit.bgPattern == pattern,
                        onTap: () => setSheet(() => fit.setBgPattern(pattern)),
                      ),
                    if (photo != null)
                      OptionItem(
                        t.bgPhoto,
                        selected: fit.bgPattern == 'photo',
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: FileThumb(
                            photo,
                            width: 26,
                            height: 20,
                            errorBuilder: (_, _, _) => const SizedBox(width: 26, height: 20),
                          ),
                        ),
                        onTap: () => setSheet(() => fit.setBgPattern('photo')),
                      ),
                  ]),
                  const SizedBox(height: 16),
                  if (photo != null) ...[
                    Text(
                      t.bgDim,
                      style: AppTheme.f(
                        10,
                        weight: FontWeight.w700,
                        color: gc.textTertiary,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: SegToggle([
                        SegOption(t.dimSoft, fit.bgDim < 0.5, () => setSheet(() => fit.setBgDim(0.4))),
                        SegOption(
                          t.dimMedium,
                          fit.bgDim >= 0.5 && fit.bgDim < 0.65,
                          () => setSheet(() => fit.setBgDim(0.55)),
                        ),
                        SegOption(t.dimStrong, fit.bgDim >= 0.65, () => setSheet(() => fit.setBgDim(0.72))),
                      ]),
                    ),
                    const SizedBox(height: 14),
                  ],
                  GhostButton(
                    label: photo == null ? t.bgPhotoPick : t.bgPhotoChange,
                    icon: PhosphorIconsRegular.image,
                    onTap: () async {
                      await _pickBackground();
                      setSheet(() {});
                    },
                  ),
                  if (photo != null) ...[
                    const SizedBox(height: 6),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setSheet(fit.clearBgPhoto),
                      child: Container(
                        height: 44,
                        alignment: Alignment.center,
                        child: Text(
                          t.bgPhotoRemove,
                          style: AppTheme.f(13, weight: FontWeight.w600, color: gc.accent),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    t.bgPhotoHint,
                    textAlign: TextAlign.center,
                    style: AppTheme.f(11.5, weight: FontWeight.w500, color: gc.textTertiary, height: 1.4),
                  ),
                  const SizedBox(height: 16),
                  PrimaryButton(label: t.done, onTap: () => Navigator.of(sheet).pop()),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _pickBackground() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.image);
      final path = result?.files.single.path;
      if (path != null) await fit.setBgPhoto(path);
    } catch (_) {}
  }

  Future<bool?> _promptAllergyConflict(
    BuildContext context,
    AppColors gc,
    PendingAllergyConflict conflict,
  ) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: gc.bgRaised,
        title: Text(
          'Existing Account Allergies',
          style: AppTheme.f(17, weight: FontWeight.w700, color: gc.text),
        ),
        content: Text(
          'Your previous guest session had unsynced allergies (${conflict.guestAllergies.items.join(', ')}). '
          'Keep your Google account allergies or merge the guest selections into this account?',
          style: AppTheme.f(14, color: gc.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Keep Account', style: AppTheme.f(14, color: gc.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('Import Guest', style: AppTheme.f(14, weight: FontWeight.w700, color: gc.accent)),
          ),
        ],
      ),
    );
  }

  void _editAllergiesSheet(BuildContext context) {
    final gc = context.gc;
    var saving = false;
    String? syncError;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Container(
          decoration: BoxDecoration(
            color: gc.bgRaised,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border.all(color: gc.border),
          ),
          padding: EdgeInsets.fromLTRB(24, 20, 24, MediaQuery.of(ctx).viewInsets.bottom + 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(color: gc.border, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'FOOD ALLERGIES & INTOLERANCES',
                style: AppTheme.f(11, weight: FontWeight.w700, color: gc.textTertiary, letterSpacing: 1),
              ),
              const SizedBox(height: 6),
              Text(
                'Configure Allergens',
                style: AppTheme.f(20, weight: FontWeight.w800, color: gc.text),
              ),
              const SizedBox(height: 6),
              Text(
                FoodRepository.instance.allergiesEdited
                    ? 'Pending cloud sync · Saved on this device.'
                    : 'Synced with your current account.',
                style: AppTheme.f(12, color: gc.textSecondary, height: 1.4),
              ),
              if (syncError != null) ...[
                const SizedBox(height: 6),
                Text(syncError!, style: AppTheme.f(12, color: gc.danger)),
              ],
              const SizedBox(height: 14),
              AllergyEditor(
                allergies: FoodRepository.instance.allergies,
                onChanged: (updated) {
                  FoodRepository.instance.setAllergies(updated);
                  setSheetState(() => syncError = null);
                },
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: saving
                      ? null
                      : () async {
                          final buttonContext = ctx;
                          setSheetState(() {
                            saving = true;
                            syncError = null;
                          });
                          try {
                            final token = await FoodAuthService.instance.getSessionToken();
                            if (token != null) {
                              await FoodAuthService.instance.syncAllergiesBeforeScan(token);
                            }
                            if (buttonContext.mounted) Navigator.of(buttonContext).pop();
                          } catch (error) {
                            if (buttonContext.mounted) {
                              setSheetState(() {
                                saving = false;
                                syncError = 'Could not sync yet. Saved locally: $error';
                              });
                            }
                          }
                        },
                  child: Text(saving ? 'Syncing…' : 'Save changes'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _editLanguage(BuildContext context) {
    showAppSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _LanguageSheet(),
    );
  }

  void _editAlarmSound(BuildContext context) {
    showAppSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _AlarmSoundSheet(
        onPreview: () => RestAlarm.instance.preview(),
        onChoose: () async {
          Navigator.of(context).pop();
          await _pickAlarmSound(context);
        },
        onReset: fit.alarmSound == null
            ? null
            : () async {
                Navigator.of(context).pop();
                await fit.clearAlarmSound();
                if (context.mounted) _snack(context, t.alarmChangedDefault);
              },
      ),
    );
  }

  Future<void> _pickAlarmSound(BuildContext context) async {
    String? path;
    String? name;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: AlarmStore.audioExtensions,
      );
      if (result == null) return;
      final picked = result.files.single;
      path = picked.path;
      name = picked.name;
    } catch (_) {
      path = null;
    }
    if (!context.mounted) return;
    if (path == null) {
      _snack(context, t.alarmInvalid);
      return;
    }

    final dur = await RestAlarm.instance.probeDuration(path);
    if (!context.mounted) return;
    if (dur == null) {
      _snack(context, t.alarmInvalid);
      return;
    }
    if (dur > AlarmStore.maxDuration) {
      _snack(context, t.alarmTooLong);
      return;
    }
    final basename = await AlarmStore.importSound(path);
    if (!context.mounted) return;
    if (basename == null) {
      _snack(context, t.alarmInvalid);
      return;
    }
    final display = _prettyName(name ?? basename);
    fit.setAlarmSound(basename, display);
    _snack(context, t.alarmChanged(display));
  }

  String _prettyName(String fileName) {
    final slash = fileName.replaceAll('\\', '/');
    final base = slash.contains('/') ? slash.substring(slash.lastIndexOf('/') + 1) : slash;
    final dot = base.lastIndexOf('.');
    final noExt = dot > 0 ? base.substring(0, dot) : base;
    return noExt.length > 28 ? '${noExt.substring(0, 27)}…' : noExt;
  }

  void _snack(BuildContext context, String msg) {
    showNotchToast(context, msg, icon: PhosphorIconsFill.checkCircle, accent: context.gc.sage);
  }
}

class _NotifSoundSheet extends StatelessWidget {
  const _NotifSoundSheet();

  Future<void> _phone(BuildContext context, SoundGroup g) async {
    final sounds = await NotifSound.phoneSounds();
    if (!context.mounted) return;
    if (sounds.isEmpty) return _system(g);
    await showAppSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _PhoneSoundSheet(group: g, sounds: sounds, onMore: () => _system(g)),
    );
    await NotifSound.stopPreview();
  }

  Future<void> _system(SoundGroup g) async {
    final picked = await NotifSound.pick(NotifSound.uriOf(g));
    if (picked == null) return;
    await fit.setNotifSound(g, picked.uri, name: picked.name);
  }

  Widget _group(BuildContext context, AppColors gc, SoundGroup g, IconData icon, String title) {
    final uri = NotifSound.uriOf(g);
    final phone = uri.isNotEmpty && uri != NotifSound.silent;
    final name = fit.notifSoundNames[g] ?? '';
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: gc.bgRaised2, borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 19, color: gc.textSecondary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.f(15, weight: FontWeight.w800, color: gc.text),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SegToggle([
            SegOption(t.notifSoundNormal, uri.isEmpty, () => fit.setNotifSound(g, '')),
            SegOption(t.notifSoundPhone, phone, () => _phone(context, g)),
            SegOption(
              t.notifSoundSilent,
              uri == NotifSound.silent,
              () => fit.setNotifSound(g, NotifSound.silent),
            ),
          ]),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !phone
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Pressable(
                      onTap: () => _phone(context, g),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 44),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: gc.bgRaised,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          children: [
                            Icon(PhosphorIconsRegular.musicNote, size: 16, color: gc.accent),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                name.isEmpty ? t.notifSoundPhone : name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text),
                              ),
                            ),
                            Text(
                              t.notifSoundChange,
                              style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.accent),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return AnimatedBuilder(
      animation: fit,
      builder: (context, _) => Container(
        padding: sheetPad(context),
        decoration: sheetDecoration(gc),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetHandle(),
              const SizedBox(height: 16),
              SheetTitle(t.notifSoundSetting, subtitle: t.notifSoundHint),
              const SizedBox(height: 16),
              _group(context, gc, SoundGroup.train, PhosphorIconsRegular.barbell, t.notifSoundTrain),
              if (fit.nutritionBeta) ...[
                const SizedBox(height: 10),
                _group(context, gc, SoundGroup.food, PhosphorIconsRegular.forkKnife, t.notifSoundFood),
              ],
              const SizedBox(height: 10),
              _group(context, gc, SoundGroup.other, PhosphorIconsRegular.camera, t.notifSoundOther),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhoneSoundSheet extends StatefulWidget {
  const _PhoneSoundSheet({required this.group, required this.sounds, required this.onMore});

  final SoundGroup group;
  final List<({String uri, String name})> sounds;
  final Future<void> Function() onMore;

  @override
  State<_PhoneSoundSheet> createState() => _PhoneSoundSheetState();
}

class _PhoneSoundSheetState extends State<_PhoneSoundSheet> {
  late String _uri = NotifSound.uriOf(widget.group);

  void _choose(({String uri, String name}) s) {
    setState(() => _uri = s.uri);
    NotifSound.preview(s.uri);
    fit.setNotifSound(widget.group, s.uri, name: s.name);
  }

  Future<void> _more() async {
    await NotifSound.stopPreview();
    await widget.onMore();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.72),
      padding: sheetPad(context),
      decoration: sheetDecoration(gc),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHandle(),
          const SizedBox(height: 16),
          SheetTitle(t.notifSoundPhone, subtitle: t.notifSoundPhoneHint),
          const SizedBox(height: 14),
          Flexible(
            child: OptionGroup(scroll: true, [
              for (final s in widget.sounds)
                OptionItem(
                  s.name,
                  icon: s.uri == _uri ? PhosphorIconsRegular.speakerHigh : PhosphorIconsRegular.musicNote,
                  selected: s.uri == _uri,
                  onTap: () => _choose(s),
                ),
              OptionItem(t.notifSoundMore, icon: PhosphorIconsRegular.folderOpen, onTap: _more),
            ]),
          ),
        ],
      ),
    );
  }
}

class _LanguageSheet extends StatelessWidget {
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
                  selected: fit.language == code,
                  onTap: () {
                    fit.setLanguage(code);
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

class _AlarmSoundSheet extends StatelessWidget {
  const _AlarmSoundSheet({required this.onPreview, required this.onChoose, this.onReset});

  final VoidCallback onPreview;
  final VoidCallback onChoose;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    final current = fit.alarmSoundName ?? t.alarmDefaultName;
    return Container(
      padding: sheetPad(context),
      decoration: sheetDecoration(context.gc),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHandle(),
          const SizedBox(height: 16),
          SheetTitle(t.alarmSound, subtitle: '$current · ${t.alarmSoundHint}'),
          const SizedBox(height: 14),
          OptionGroup([
            OptionItem(t.alarmPreview, icon: PhosphorIconsRegular.play, onTap: onPreview),
            OptionItem(t.alarmChoose, icon: PhosphorIconsRegular.uploadSimple, onTap: onChoose),
            if (onReset != null)
              OptionItem(t.alarmReset, icon: PhosphorIconsRegular.arrowCounterClockwise, onTap: onReset!),
          ]),
        ],
      ),
    );
  }
}

void showProfileSheet(BuildContext context) {
  showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _ProfileSheet(),
  );
}

class _ProfileSheet extends StatefulWidget {
  const _ProfileSheet();
  @override
  State<_ProfileSheet> createState() => _ProfileSheetState();
}

class _ProfileSheetState extends State<_ProfileSheet> {
  late final TextEditingController _name = TextEditingController(text: fit.profile.name);
  late final TextEditingController _handle = TextEditingController(
    text: FoodRepository.instance.account.handle != 'shopper'
        ? FoodRepository.instance.account.handle
        : fit.profileHandle,
  );
  bool _saving = false;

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
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    hintText: kDefaultName,
                    hintStyle: AppTheme.f(15.5, weight: FontWeight.w600, color: gc.textTertiary),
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
                        decoration: InputDecoration(
                          isCollapsed: true,
                          border: InputBorder.none,
                          hintText: fit.profileHandle,
                          hintStyle: AppTheme.f(15.5, weight: FontWeight.w600, color: gc.textTertiary),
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
      fit.updateProfile(name: account.name);
      fit.setProfileHandle(account.handle);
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
    final banner = fit.profileBanner;
    final photo = fit.profilePhoto != null;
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
                    child: ProfileAvatar(size: 82),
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
                if (photo) remove(t.removePhoto, () => _up(fit.clearProfilePhoto)),
                if (photo && banner != null) Text('  ·  ', style: AppTheme.f(12, color: gc.textTertiary)),
                if (banner != null) remove(t.removeCover, () => _up(fit.clearProfileBanner)),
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
    final source = await pickPhotoSource(context);
    if (source == null) return;

    final shot = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1600,
      maxHeight: 900,
      imageQuality: 82,
    );
    if (shot == null) return;
    final bytes = await shot.readAsBytes();
    if (!mounted) return;
    _up(() => fit.setProfileBanner(bytes));
  }

  Future<void> _pickPhoto() async {
    final source = await pickPhotoSource(context);
    if (source == null) return;

    final shot = await ImagePicker().pickImage(
      source: source,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 80,
    );
    if (shot == null) return;
    final bytes = await shot.readAsBytes();
    if (!mounted) return;
    _up(() => fit.setProfilePhoto(bytes));
  }

  Widget _badgeDots(AppColors gc) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final id in kProfileBadges) ...[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _up(() => fit.setProfileBadge(id)),
            child: Semantics(
              button: true,
              selected: fit.profile.badge == id,
              label: t.badgeName(id),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Icon(
                  PhosphorIconsFill.sealCheck,
                  textDirection: TextDirection.ltr,
                  size: fit.profile.badge == id ? 26 : 22,
                  color: fit.profile.badge == id ? badgeColor(id) : badgeColor(id).withValues(alpha: 0.32),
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

class _Category {
  _Category(this.id, this.icon, this.title, this.rows);

  final String id;
  final IconData icon;
  final String title;
  final List<(String, IconData)> rows;
}

String? _flashPending;

class _Flash extends StatefulWidget {
  const _Flash({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  State<_Flash> createState() => _FlashState();
}

class _FlashState extends State<_Flash> with SingleTickerProviderStateMixin {
  late final _glow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    reverseDuration: const Duration(milliseconds: 900),
  );
  Timer? _off;

  @override
  void initState() {
    super.initState();
    if (_flashPending != widget.label) return;
    _flashPending = null;
    _off = Timer(const Duration(milliseconds: 320), () async {
      if (!mounted) return;
      await Scrollable.ensureVisible(
        context,
        alignment: 0.4,
        duration: const Duration(milliseconds: 480),
        curve: Curves.easeOutCubic,
      );
      if (!mounted) return;
      await _glow.forward();
      if (mounted) _glow.reverse();
    });
  }

  @override
  void dispose() {
    _off?.cancel();
    _glow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return AnimatedBuilder(
      animation: _glow,
      child: widget.child,
      builder: (context, child) {
        final v = _glow.value;
        if (v <= 0) return child!;
        return Stack(
          children: [
            Positioned(
              left: -8,
              right: -8,
              top: 4,
              bottom: 4,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: gc.text.withValues(alpha: 0.05 * v),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: gc.text.withValues(alpha: 0.7 * v), width: 1.5),
                ),
              ),
            ),
            child!,
          ],
        );
      },
    );
  }
}

class _SettingsHome extends StatefulWidget {
  const _SettingsHome({required this.screen});

  final SettingsScreen screen;

  @override
  State<_SettingsHome> createState() => _SettingsHomeState();
}

class _SettingsHomeState extends State<_SettingsHome> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  static const _span = 96.0;
  static const _back = 36.0;
  static const _pill = 52.0;
  static const _titleSize = 32.0;
  static const _small = 0.56;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  double get _folded {
    if (!_scroll.hasClients) return 0;
    final v = (_scroll.offset / _span).clamp(0.0, 1.0);
    return Curves.easeInOut.transform(v);
  }

  Future<void> _openSearch() async {
    HapticFeedback.selectionClick();
    if (_scroll.hasClients && _scroll.offset > 0) {
      await _scroll.animateTo(0, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
    }
    if (mounted) _focus.requestFocus();
  }

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  static String _plain(String s) => s
      .toLowerCase()
      .replaceAll(RegExp('[áàä]'), 'a')
      .replaceAll(RegExp('[éèë]'), 'e')
      .replaceAll(RegExp('[íìï]'), 'i')
      .replaceAll(RegExp('[óòö]'), 'o')
      .replaceAll(RegExp('[úùü]'), 'u');

  void _go(_Category c, String? row) {
    _focus.unfocus();
    _flashPending = row;
    SettingsScreen._openCategory(c.id);
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final cats = widget.screen._categories();
    final q = _plain(_query.text.trim());
    final searching = q.isNotEmpty || _focus.hasFocus;
    final hits = <(_Category, String, IconData)>[
      if (q.isNotEmpty)
        for (final c in cats)
          for (final r in c.rows)
            if (_plain(r.$1).contains(q) || _plain(c.title).contains(q)) (c, r.$1, r.$2),
    ];

    final pad = MediaQuery.paddingOf(context).top;
    final titleTop = pad + 12 + _back + 18;
    final pillTop = titleTop + _titleSize * 1.05 + 18;

    return RiseScope(
      id: 'settings',
      once: false,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _focus.unfocus,
        child: Stack(
          children: [
            SingleChildScrollView(
              key: const PageStorageKey('settings-home'),
              controller: _scroll,
              clipBehavior: Clip.none,
              padding: EdgeInsets.fromLTRB(20, pillTop + _pill + 18, 20, 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: riseAll([
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(
                        position: Tween(begin: const Offset(0, 0.02), end: Offset.zero).animate(a),
                        child: child,
                      ),
                    ),
                    child: searching
                        ? _results(gc, hits, q.isEmpty)
                        : Column(
                            key: const ValueKey('cats'),
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final (g, label) in [
                                (const {'account', 'training', 'general'}, t.settingsGroupApp),
                                (const {'data', 'support', 'about'}, t.settingsGroupData),
                              ]) ...[
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(4, 6, 0, 10),
                                  child: Text(
                                    label.toUpperCase(),
                                    style: AppTheme.f(
                                      10.5,
                                      weight: FontWeight.w700,
                                      color: gc.textTertiary,
                                      letterSpacing: 1.4,
                                    ),
                                  ),
                                ),
                                for (final c in cats.where((c) => g.contains(c.id))) ...[
                                  Rise(index: cats.indexOf(c) + 2, child: _bubble(gc, c)),
                                  const SizedBox(height: 10),
                                ],
                                const SizedBox(height: 12),
                              ],
                            ],
                          ),
                  ),
                ]),
              ),
            ),
            Positioned.fill(child: IgnorePointer(child: _bar(pad))),
            _header(gc, pad, titleTop, pillTop),
          ],
        ),
      ),
    );
  }

  Widget _bar(double pad) {
    final blur = EdgeBlur(height: pad + 64, sigma: 14);
    return AnimatedBuilder(
      animation: _scroll,
      builder: (context, _) {
        final p = _folded;
        if (p <= 0.001) return const SizedBox.shrink();
        return Align(
          alignment: Alignment.topCenter,
          child: Opacity(opacity: p, child: blur),
        );
      },
    );
  }

  Widget _header(AppColors gc, double pad, double titleTop, double pillTop) {
    return Positioned.fill(
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          return AnimatedBuilder(
            animation: _scroll,
            builder: (context, _) {
              final p = _folded;
              final blur = math.sin(p * math.pi) * 5;
              final scale = 1 - (1 - _small) * p;
              final titleH = _titleSize * 1.05;
              final small = pad + 12 + _back / 2 - titleH * _small / 2;
              final pillX = 20 + (w - 20 - _back - 20) * p;
              final pillY = pillTop + (pad + 12 - pillTop) * p;
              final pillW = (w - 40) + (_back - (w - 40)) * p;
              final pillH = _pill + (_back - _pill) * p;
              return Stack(
                children: [
                  Positioned(
                    left: 20,
                    top: pad + 12,
                    child: RoundBtn(icon: Ic.chevronLeft, onTap: fit.backFromPreferences),
                  ),
                  Positioned(
                    left: 20 + (_back + 12) * p,
                    top: titleTop + (small - titleTop) * p,
                    child: IgnorePointer(
                      child: Transform.scale(
                        scale: scale,
                        alignment: Alignment.topLeft,
                        child: ImageFiltered(
                          enabled: blur > 0.3,
                          imageFilter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                          child: Text(
                            titleCase(t.settings),
                            style: AppTheme.f(
                              _titleSize,
                              weight: FontWeight.w800,
                              color: gc.text,
                              letterSpacing: -0.9,
                              height: 1.05,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: pillX,
                    top: pillY,
                    width: pillW,
                    height: pillH,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      decoration: BoxDecoration(
                        color: gc.bgRaised,
                        borderRadius: BorderRadius.circular(pillH / 2),
                        border: Border.all(color: gc.text.withValues(alpha: _focus.hasFocus ? 0.16 : 0)),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        children: [
                          IgnorePointer(
                            ignoring: p > 0.5,
                            child: Opacity(
                              opacity: (1 - p / 0.6).clamp(0.0, 1.0),
                              child: OverflowBox(
                                alignment: Alignment.centerLeft,
                                minWidth: w - 40,
                                maxWidth: w - 40,
                                child: _search(gc),
                              ),
                            ),
                          ),
                          if (p > 0.45)
                            Positioned.fill(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: _openSearch,
                                child: Opacity(
                                  opacity: ((p - 0.45) / 0.55).clamp(0.0, 1.0),
                                  child: Icon(PhosphorIconsRegular.magnifyingGlass, size: 16, color: gc.text),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _circle(AppColors gc, IconData icon, {double size = 40}) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: gc.text.withValues(alpha: 0.09), shape: BoxShape.circle),
    child: Icon(icon, size: size * 0.48, color: gc.text),
  );

  Widget _search(AppColors gc) {
    final on = _focus.hasFocus;
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: [
          Icon(PhosphorIconsRegular.magnifyingGlass, size: 18, color: on ? gc.text : gc.textTertiary),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: _query,
              focusNode: _focus,
              onChanged: (_) => setState(() {}),
              textInputAction: TextInputAction.search,
              style: AppTheme.f(16, weight: FontWeight.w500, color: gc.text),
              cursorColor: gc.text,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: t.settingsSearch,
                hintStyle: AppTheme.f(16, weight: FontWeight.w500, color: gc.textTertiary),
              ),
            ),
          ),
          AnimatedScale(
            scale: _query.text.isEmpty ? 0 : 1,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutBack,
            child: GestureDetector(
              onTap: () => setState(_query.clear),
              child: Icon(PhosphorIconsRegular.xCircle, size: 20, color: gc.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bubble(AppColors gc, _Category c) {
    return ValueListenableBuilder<String>(
      valueListenable: SettingsScreen._desk,
      builder: (context, sec, _) => _bubbleBody(gc, c, SettingsScreen._deskOn && sec == c.id),
    );
  }

  Widget _bubbleBody(AppColors gc, _Category c, bool on) {
    return Pressable(
      onTap: () => _go(c, null),
      scale: 0.975,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: gc.bgRaised,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: on ? gc.text.withValues(alpha: 0.55) : Colors.transparent, width: 1.4),
        ),
        child: Row(
          children: [
            _circle(gc, c.icon),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                c.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.f(16, weight: FontWeight.w600, color: gc.text),
              ),
            ),
            Icon(PhosphorIconsRegular.caretRight, size: 16, color: gc.textTertiary),
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }

  Widget _results(AppColors gc, List<(_Category, String, IconData)> hits, bool empty) {
    if (empty) return const SizedBox(key: ValueKey('blank'), height: 200);
    if (hits.isEmpty) {
      return Padding(
        key: const ValueKey('none'),
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 12),
        child: Text(
          t.settingsNoResults,
          style: AppTheme.f(15, weight: FontWeight.w500, color: gc.textSecondary),
        ),
      );
    }
    return Column(
      key: ValueKey('hits${hits.length}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < hits.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          Pressable(
            onTap: () => _go(hits[i].$1, hits[i].$2),
            scale: 0.975,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(20)),
              child: Row(
                children: [
                  _circle(gc, hits[i].$3, size: 38),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          hits[i].$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.f(16, weight: FontWeight.w600, color: gc.text),
                        ),
                        Text(
                          hits[i].$1.title,
                          style: AppTheme.f(12, weight: FontWeight.w500, color: gc.textTertiary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
