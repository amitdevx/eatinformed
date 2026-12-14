import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/desktop.dart';
import '../l10n/l10n.dart';
import '../models/food_contracts.dart';
import '../services/app_icon.dart';
import '../services/analysis_capabilities.dart';
import '../services/backup_zip.dart';
import '../services/catalog_lookup.dart';
import '../services/eatinformed_urls.dart';
import '../services/file_share.dart';
import '../services/food_account_media.dart';
import '../services/food_auth_service.dart';
import '../services/graphics_mode.dart';
import '../services/native_google_auth.dart';
import '../services/server/server_link.dart';
import '../state/app_settings.dart';
import '../state/moments_store.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/allergy_editor.dart';
import '../widgets/app_icon_sheet.dart';
import '../widgets/dialogs.dart';
import '../widgets/email_auth_dialog.dart';
import '../widgets/entrance.dart';
import '../widgets/file_thumb.dart';
import '../widgets/glass.dart';
import '../widgets/server_card.dart';
import '../widgets/settings_showcase.dart';
import '../widgets/sheet_page.dart';
import '../widgets/svg_icon.dart';
import '../widgets/ui_kit.dart';
import 'about_screen.dart';
import 'settings/settings_profile_sheet.dart';
import 'settings/catalog_settings_sheets.dart';

export 'settings/settings_profile_sheet.dart' show showProfileSheet;

const _kBugUrl = 'mailto:support@eatinformed.com?subject=EatInformed%20bug%20report';
const _kFeatureUrl = 'mailto:support@eatinformed.com?subject=EatInformed%20feature%20request';
const _kWebsiteUrl = EatInformedUrls.website;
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

  bool get _showCatalogSync => !kIsWeb &&
      (AnalysisPreference.instance.cachedForCurrentOwner == AnalysisEngine.local ||
          AnalysisPreference.instance.cachedForCurrentOwner == AnalysisEngine.hybrid ||
          CatalogLookup.instance.installed.value == true);

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final id = section;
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
                child: ListenableBuilder(
                  listenable: Listenable.merge([appSettings, FoodRepository.instance,
                    AnalysisPreference.instance.activeMode, CatalogLookup.instance.installed]),
                  builder: (context, _) => SingleChildScrollView(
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
      child: ListenableBuilder(
        listenable: Listenable.merge([appSettings, FoodRepository.instance,
          AnalysisPreference.instance.activeMode, CatalogLookup.instance.installed]),
        builder: (context, _) => SheetPage(
          title: titleCase(_sectionTitle(id)),
          eyebrow: t.settings,
          onBack: appSettings.popRoute,
          children: riseAll(_sectionBody(context, gc, id)),
        ),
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
              flashId: 'account.type',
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
            if (acc.isGuest || acc.state == AccountState.signedOut)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () async {
                  if (_settingsGoogleSignInPending.value) return;
                  _settingsGoogleSignInPending.value = true;
                  try {
                    final repo = FoodRepository.instance;
                    final generation = repo.accountGeneration;
                    final guestToken = acc.isGuest && acc.uid != 'guest-local' && !acc.isLocalOnly
                        ? await FoodAuthService.instance.getSessionToken()
                        : null;
                    if (!context.mounted || repo.accountGeneration != generation) return;
                    final nonce = await FoodAuthService.instance.createGoogleChallenge(
                      guestToken: guestToken,
                    );
                    if (!context.mounted || repo.accountGeneration != generation) return;
                    final res = await NativeGoogleAuth.instance.signIn(nonce: nonce, forcePicker: true);
                    if (res != null && context.mounted && repo.accountGeneration == generation) {
                      final serverAcc = await FoodAuthService.instance.authenticateWithGoogle(
                        res,
                        currentGuestToken: guestToken,
                        nonce: nonce,
                      );
                      await FoodAccountMedia.switchTo(serverAcc.uid);
                      appSettings.updateProfile(name: serverAcc.name);
                      if (serverAcc.handle.isNotEmpty) appSettings.setProfileHandle(serverAcc.handle);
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
                    flashId: 'account.google',
                  ),
                ),
              ),
            if (acc.isGuest || acc.state == AccountState.signedOut)
              ValueListenableBuilder<bool>(
                valueListenable: _settingsGoogleSignInPending,
                builder: (context, pending, _) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: pending
                      ? null
                      : () async {
                          final prevIsGuest = acc.isGuest;
                          final switched = await showEmailAuthDialog(context);
                          if (switched == null || !context.mounted) return;
                          await FoodAccountMedia.switchTo(switched.uid);
                          appSettings.updateProfile(name: switched.name);
                          appSettings.setProfileHandle(switched.handle);
                          _reconcileWelcomeLater();
                          final conflict = FoodAuthService.instance.pendingAllergyConflict;
                          if (conflict != null && context.mounted) {
                            final importGuest = await _promptAllergyConflict(context, gc, conflict);
                            if (importGuest != null) {
                              await FoodAuthService.instance.resolveAllergyConflict(importGuest: importGuest);
                            }
                          }
                          if (context.mounted) {
                            _snack(
                              context,
                              prevIsGuest
                                  ? 'Signed in as ${switched.email}. Separate guest data was left unchanged.'
                                  : 'Signed in as ${switched.email}',
                            );
                          }
                        },
                  child: Opacity(
                    opacity: pending ? 0.45 : 1,
                    child: _prefRow(
                      gc,
                      PhosphorIconsRegular.envelopeSimple,
                      'Sign In with Email',
                      Icon(PhosphorIconsRegular.caretRight, size: 15, color: gc.accent),
                      flashId: 'account.email',
                    ),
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
                          await FoodAuthService.instance.startLocalGuestSession();
                          appSettings.updateProfile(name: 'Shopper');
                          appSettings.setProfileHandle('shopper');
                        },
                  child: Opacity(
                    opacity: pending ? 0.45 : 1,
                    child: _prefRow(
                      gc,
                      PhosphorIconsRegular.userCircle,
                      'Continue as guest',
                      Icon(PhosphorIconsRegular.caretRight, size: 15, color: gc.accent),
                      flashId: 'account.guest',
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
                    appSettings.updateProfile(name: switched.name);
                    appSettings.setProfileHandle(switched.handle);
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
                    flashId: 'account.switch_google',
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
                      appSettings.clearProfileForSignOut();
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
                      if (context.mounted) {
                        _snack(context, 'Could not finish this account action. Please retry.');
                      }
                    }
                  }
                },
                child: _prefRow(
                  gc,
                  PhosphorIconsRegular.signOut,
                  acc.isGuest ? 'Reset Guest Profile' : 'Sign Out',
                  Icon(PhosphorIconsRegular.caretRight, size: 15, color: gc.danger),
                  flashId: 'account.sign_out',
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
              () => appSettings.themePref,
              appSettings.setThemePref,
              hint: t.themeAutoHint,
              flashId: 'general.theme',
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
                      languageNameOf(appSettings.language),
                      style: AppTheme.f(13, weight: FontWeight.w600, color: gc.textSecondary),
                    ),
                    const SizedBox(width: 6),
                    Icon(PhosphorIconsRegular.caretRight, size: 15, color: gc.textTertiary),
                  ],
                ),
                flashId: 'general.language',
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
                      _bgName(appSettings.bgPattern),
                      style: AppTheme.f(13, weight: FontWeight.w600, color: gc.textSecondary),
                    ),
                    const SizedBox(width: 6),
                    Icon(PhosphorIconsRegular.caretRight, size: 15, color: gc.textTertiary),
                  ],
                ),
                flashId: 'general.background',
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
                  flashId: 'general.app_icon',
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
                        _perfName(appSettings.perfLevel),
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
                flashId: 'general.perf',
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
              () => appSettings.textSize,
              appSettings.setTextSize,
              hint: t.textSizeHint,
              flashId: 'general.text_size',
            ),
          ]),
          const SizedBox(height: 22),
          const LookShowcase(),
        ];
      case 'training':
        return [
          _subhead(gc, 'ANALYSIS', top: 6),
          _linkGroup(gc, [
            (PhosphorIconsRegular.arrowsLeftRight, 'Analysis mode', () => showAnalysisModeSheet(context), 'training.analysis_mode'),
          ]),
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
                flashId: 'training.allergies',
              ),
            ),
          ]),
        ];
      case 'data':
        final acc = FoodRepository.instance.account;
        final canRemoteAccount = acc.isSignedInMember || (acc.isGuest && acc.uid != 'guest-local' && !acc.isLocalOnly);
        return [
          if (kIsWeb && ServerLink.instance.available) ...[const ServerCard(), const SizedBox(height: 12)],
          _linkGroup(gc, [
            (
              PhosphorIconsRegular.fileZip,
              t.exportBackup,
              () => _exportBackup(context),
              'data.export_backup',
            ),
            (
              PhosphorIconsRegular.downloadSimple,
              t.importBackup,
              () => _importBackup(context),
              'data.import_backup',
            ),
            if (_showCatalogSync)
              (PhosphorIconsRegular.database, 'Catalog sync', () => showCatalogSyncSheet(context), 'data.catalog_sync'),
            (PhosphorIconsRegular.trash, t.resetData, () => _resetAll(context), 'data.reset_device'),
          ], dangerIds: const {'data.reset_device'}),
          if (canRemoteAccount) ...[
            const SizedBox(height: 22),
            _linkGroup(
              gc,
              [
                (
                  PhosphorIconsRegular.fileArrowUp,
                  'Export Account Data',
                  () => _exportAccount(context),
                  'data.export_account',
                ),
                (
                  PhosphorIconsRegular.trash,
                  'Delete Account',
                  () => _deleteAccount(context),
                  'data.delete_account',
                ),
              ],
              dangerIds: const {'data.delete_account'},
              hints: [
                'Download profile, scans, allergies, and milestones as JSON',
                'Permanently delete your server account and all associated data',
              ],
            ),
          ],
        ];
      default:
        return [
          _linkGroup(
            gc,
            [
              (
                PhosphorIconsRegular.globe,
                'Official Website',
                () => _open(context, _kWebsiteUrl),
                'support.website',
              ),
              (
                PhosphorIconsRegular.envelopeSimple,
                'Support & Feedback',
                () => _open(context, 'mailto:support@eatinformed.com'),
                'support.feedback',
              ),
              (PhosphorIconsRegular.bug, t.reportBug, () => _open(context, _kBugUrl), 'support.bug'),
              (
                PhosphorIconsRegular.lightbulb,
                t.requestFeature,
                () => _open(context, _kFeatureUrl),
                'support.feature',
              ),
            ],
            hints: [
              'Visit ${EatInformedUrls.host}',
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
    'data' => t.sectionData,
    'about' => 'About EatInformed',
    _ => titleCase(t.support),
  };

  static String sectionTitleOf(String id) => _sectionTitle(id);

  List<_Category> _categories() {
    const r = PhosphorIconsRegular.gearSix;
    final acc = FoodRepository.instance.account;
    final canRemoteAccount = acc.isSignedInMember || (acc.isGuest && acc.uid != 'guest-local' && !acc.isLocalOnly);
    return [
      _Category('account', PhosphorIconsRegular.user, 'Account & Identity', [
        (id: 'account.type', label: 'Account Type', icon: PhosphorIconsRegular.user),
        if (acc.isGuest || acc.state == AccountState.signedOut) ...[
          (id: 'account.google', label: 'Sign In with Google', icon: PhosphorIconsRegular.signIn),
          (id: 'account.email', label: 'Sign In with Email', icon: PhosphorIconsRegular.envelopeSimple),
        ] else
          (
            id: 'account.switch_google',
            label: 'Switch Google Account',
            icon: PhosphorIconsRegular.arrowsLeftRight,
          ),
        if (acc.state == AccountState.signedOut)
          (id: 'account.guest', label: 'Continue as guest', icon: PhosphorIconsRegular.userCircle),
        if (acc.state != AccountState.signedOut)
          (
            id: 'account.sign_out',
            label: acc.isGuest ? 'Reset Guest Profile' : 'Sign Out',
            icon: PhosphorIconsRegular.signOut,
          ),
      ]),
      _Category('general', PhosphorIconsRegular.slidersHorizontal, _sectionTitle('general'), [
        (id: 'general.theme', label: t.theme, icon: PhosphorIconsRegular.moon),
        (id: 'general.language', label: t.languageLabel, icon: PhosphorIconsRegular.translate),
        (id: 'general.background', label: t.background, icon: PhosphorIconsRegular.image),
        if (AppIcon.available)
          (id: 'general.app_icon', label: t.appIcon, icon: PhosphorIconsRegular.appWindow),
        (id: 'general.perf', label: t.perfSetting, icon: PhosphorIconsRegular.lightning),
        (id: 'performance.blur', label: t.blurSetting, icon: PhosphorIconsRegular.drop),
        if (appSettings.blurOn)
          (id: 'performance.fine', label: t.perfFine, icon: PhosphorIconsRegular.dropHalf),
        if (appSettings.canHighRefresh)
          (
            id: 'performance.refresh',
            label: t.perfHz(appSettings.maxRefresh.round()),
            icon: PhosphorIconsRegular.deviceMobile,
          ),
        (id: 'performance.motion', label: t.calmMotionSetting, icon: PhosphorIconsRegular.waveSine),
        if (GraphicsMode.available)
          (id: 'performance.graphics', label: t.gfxCompat, icon: PhosphorIconsRegular.textAa),
        (id: 'general.text_size', label: t.textSizeSetting, icon: PhosphorIconsRegular.textAa),
      ]),
      _Category('training', PhosphorIconsRegular.shieldCheck, 'Food Scanner & Allergens', [
        (id: 'training.analysis_mode', label: 'Analysis mode', icon: PhosphorIconsRegular.arrowsLeftRight),
        (
          id: 'training.allergies',
          label: 'Manage My Allergies & Intolerances',
          icon: PhosphorIconsRegular.shieldCheck,
        ),
      ]),
      _Category('data', PhosphorIconsRegular.database, _sectionTitle('data'), [
        (id: 'data.export_backup', label: t.exportBackup, icon: PhosphorIconsRegular.fileZip),
        (id: 'data.import_backup', label: t.importBackup, icon: PhosphorIconsRegular.downloadSimple),
        if (_showCatalogSync)
          (id: 'data.catalog_sync', label: 'Catalog sync', icon: PhosphorIconsRegular.database),
        (id: 'data.reset_device', label: t.resetData, icon: PhosphorIconsRegular.trash),
        if (canRemoteAccount) ...[
          (id: 'data.export_account', label: 'Export Account Data', icon: PhosphorIconsRegular.fileArrowUp),
          (id: 'data.delete_account', label: 'Delete Account', icon: PhosphorIconsRegular.trash),
        ],
      ]),
      _Category('support', PhosphorIconsRegular.heart, _sectionTitle('support'), [
        (id: 'support.website', label: 'Official Website', icon: PhosphorIconsRegular.globe),
        (id: 'support.feedback', label: 'Support & Feedback', icon: PhosphorIconsRegular.envelopeSimple),
        (id: 'support.bug', label: t.reportBug, icon: PhosphorIconsRegular.bug),
        (id: 'support.feature', label: t.requestFeature, icon: PhosphorIconsRegular.lightbulb),
      ]),
      _Category('about', PhosphorIconsRegular.info, 'About EatInformed', [
        (id: 'about.about', label: 'About EatInformed', icon: r),
      ]),
    ];
  }

  static final ValueNotifier<String> _desk = ValueNotifier('general');
  static bool _deskOn = false;

  static void _openCategory(String id) {
    if (_deskOn) {
      _desk.value = id;
    } else if (id == 'about') {
      appSettings.goAbout();
    } else {
      appSettings.pushRoute('preferences/$id');
    }
  }

  Widget _prefRow(
    AppColors gc,
    IconData icon,
    String label,
    Widget control, {
    String? hint,
    String? flashId,
  }) {
    if (hint == null) {
      return _Flash(
        id: flashId ?? label,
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
      id: flashId ?? label,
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
                    Text(
                      label,
                      style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.text),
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
    String? flashId,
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
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 148),
              child: Text(
                shown.$2,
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
        flashId: flashId,
      ),
    );
  }

  void _choiceSheet(
    BuildContext context,
    String label,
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
        animation: appSettings,
        builder: (sheet, _) {
          final gc = sheet.gc;
          final now = current();
          return Container(
            padding: sheetPad(sheet),
            decoration: sheetDecoration(gc),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SheetHandle(),
                const SizedBox(height: 16),
                SheetTitle(label),
                const SizedBox(height: 14),
                OptionGroup([
                  for (final o in options)
                    OptionItem(
                      o.$2,
                      icon: o.$3,
                      selected: o.$1 == now,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        onPick(o.$1);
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
    await appSettings.persistIfDirty();
    await GraphicsMode.restartWith(!GraphicsMode.compat);
  }

  void _performanceSheet(BuildContext context, {String? flashId}) {
    if (flashId != null) {
      _flashPending = flashId;
      _flashSeq.value++;
    }
    appSettings.readDisplay();
    showAppSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheet) => AnimatedBuilder(
        animation: appSettings,
        builder: (sheet, _) {
          final gc = sheet.gc;
          final level = appSettings.perfLevel;
          final hz = appSettings.maxRefresh.round();
          Widget toggle(String id, IconData icon, String label, String hint, bool on, VoidCallback flip) =>
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  flip();
                },
                child: _prefRow(
                  gc,
                  icon,
                  label,
                  TinySwitch(on: on),
                  hint: hint,
                  flashId: id,
                ),
              );
          return AppSheet(
            children: [
              SheetTitle(t.perfSetting, subtitle: t.perfSheetHint),
              const SizedBox(height: 16),
              OptionGroup([
                for (final l in AppSettings.perfLevels)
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
                      _ => appSettings.canHighRefresh ? t.perfMaxHint(hz) : t.perfMaxHintNoHz,
                    },
                    selected: level == l,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      appSettings.setPerfLevel(l);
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
                      'performance.blur',
                      PhosphorIconsRegular.drop,
                      t.blurSetting,
                      t.blurSettingHint,
                      appSettings.blurOn,
                      () => appSettings.setBlur(!appSettings.blurOn),
                    ),
                    if (appSettings.blurOn)
                      toggle(
                        'performance.fine',
                        PhosphorIconsRegular.dropHalf,
                        t.perfFine,
                        t.perfFineHint,
                        appSettings.fineOn,
                        () => appSettings.setFine(!appSettings.fineOn),
                      ),
                    if (appSettings.canHighRefresh)
                      toggle(
                        'performance.refresh',
                        PhosphorIconsRegular.deviceMobile,
                        t.perfHz(hz),
                        t.perfHzHint,
                        appSettings.highRefresh,
                        () => appSettings.setHighRefresh(!appSettings.highRefresh),
                      ),
                    toggle(
                      'performance.motion',
                      PhosphorIconsRegular.waveSine,
                      t.calmMotionSetting,
                      t.calmMotionHint,
                      appSettings.calmMotion,
                      () => appSettings.setCalmMotion(!appSettings.calmMotion),
                    ),
                    if (GraphicsMode.available)
                      toggle(
                        'performance.graphics',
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
    List<(IconData, String, VoidCallback, String)> items, {
    Set<String> dangerIds = const {},
    List<String>? hints,
  }) {
    return Container(
      decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(26)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (int i = 0; i < items.length; i++)
            _Flash(
              id: items[i].$4,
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
                      _rowIcon(gc, items[i].$1, color: dangerIds.contains(items[i].$4) ? gc.danger : null),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              items[i].$2,
                              style: AppTheme.f(
                                14.5,
                                weight: FontWeight.w500,
                                color: dangerIds.contains(items[i].$4) ? gc.danger : gc.text,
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
    final repo = FoodRepository.instance;
    final owner = repo.account.uid;
    final generation = repo.accountGeneration;
    final ok = await askConfirm(
      context,
      title: t.resetTitle,
      body:
          'This resets device settings, clears the current account’s local data and media, and signs out. Server scan records are kept.',
      confirmLabel: t.resetConfirm,
    );
    if (!ok || !context.mounted || generation != repo.accountGeneration) return;
    try {
      await FoodAuthService.instance.signOut();
      await repo.purgeUid(owner);
      await momentsStore.purgeOwner(owner);
      await FoodAccountMedia.clearUid(owner);
      if (repo.account.isSignedOut) {
        appSettings.resetAllData();
        await appSettings.persistIfDirty();
      }
      if (context.mounted) _snack(context, t.resetDone);
    } catch (_) {
      if (context.mounted) _snack(context, 'Could not finish resetting this device.');
    }
  }

  Future<void> _exportBackup(BuildContext context) async {
    final generation = FoodRepository.instance.accountGeneration;
    try {
      final stamp = DateTime.now().toIso8601String().split('T').first;
      final zip = await buildBackupZip();
      if (!context.mounted || generation != FoodRepository.instance.accountGeneration) return;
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
    final generation = FoodRepository.instance.accountGeneration;
    final acc = FoodRepository.instance.account;
    if (acc.isSignedOut || acc.isLocalOnly || (acc.isGuest && acc.uid == 'guest-local')) {
      _snack(context, 'Account export is only available after a remote session exists.');
      return;
    }
    final ok = await askConfirm(
      context,
      title: 'Export Account Data',
      body:
          'This will download a JSON file containing your profile, paginated scan history, allergies, and milestones.',
      confirmLabel: 'Export',
    );
    if (!ok || !context.mounted || generation != FoodRepository.instance.accountGeneration) return;
    try {
      final exported = await FoodAuthService.instance.exportServerAccountData();
      if (!context.mounted || generation != FoodRepository.instance.accountGeneration) return;
      final stamp = DateTime.now().toIso8601String().split('T').first;
      await shareFile(
        'eatinformed-account-export-$stamp.json',
        utf8.encode(jsonEncode(exported)),
        mime: 'application/json',
        subject: 'EatInformed account export',
      );
      if (context.mounted) _snack(context, 'Account data exported');
    } on MobileAuthHttpException catch (e) {
      if (context.mounted) {
        _snack(
          context,
          e.statusCode == 401 ? 'Session expired. Please sign in again.' : 'Export failed: ${e.message}',
        );
      }
    } catch (e) {
      if (context.mounted) _snack(context, 'Export failed: ${e.toString().replaceFirst('Exception: ', '')}');
    }
  }

  Future<void> _deleteAccount(BuildContext context) async {
    final acc = FoodRepository.instance.account;
    final generation = FoodRepository.instance.accountGeneration;
    final pendingReceipt = await FoodAuthService.instance.getPendingDeletionReceipt();
    if (!context.mounted) return;
    if (pendingReceipt == null && (acc.isSignedOut || acc.isLocalOnly || (acc.isGuest && acc.uid == 'guest-local'))) {
      _snack(
        context,
        acc.isGuest
            ? 'Use Reset Guest Profile in Account to clear this local guest.'
            : 'Sign in first before deleting an account.',
      );
      return;
    }
    final ok = await askConfirm(
      context,
      title: pendingReceipt != null ? 'Resume Account Deletion' : 'Delete Account',
      body: pendingReceipt != null
          ? 'A previous deletion is still pending cleanup on the server. Resume permanent deletion now?'
          : acc.isGuest
          ? 'This permanently deletes your guest server account, profile, scan history, and cached media.'
          : 'This permanently deletes your account, profile, scan history, allergies, and all associated data. This action cannot be undone.',
      confirmLabel: pendingReceipt != null ? 'Resume Deletion' : 'Delete Permanently',
    );
    if (!ok || !context.mounted) return;
    if (pendingReceipt == null) {
      final confirmOk = await askConfirm(
        context,
        title: 'Confirm Deletion',
        body: 'Are you absolutely sure? All your data will be permanently deleted.',
        confirmLabel: 'Yes, Delete My Account',
      );
      if (!confirmOk || !context.mounted) return;
    }
    if (generation != FoodRepository.instance.accountGeneration) return;
    try {
      await FoodAuthService.instance.deleteAccountOnServer();
      if (!FoodRepository.instance.account.isActiveSession) {
        appSettings.clearProfileForSignOut();
      }
      if (context.mounted) _snack(context, 'Account permanently deleted');
    } on MobileAuthHttpException catch (e) {
      if (!context.mounted) return;
      if (e.isRecentLoginRequired) {
        _snack(context, 'For security, sign in again right before deleting your account.');
      } else if (e.isDeletionIncomplete) {
        _snack(context, 'Deletion is pending. Use Resume account deletion to finish.');
      } else {
        _snack(context, 'Deletion failed: ${e.message}');
      }
    } catch (e) {
      if (context.mounted) {
        _snack(context, 'Deletion failed: ${e.toString().replaceFirst('Exception: ', '')}');
      }
    }
  }

  Future<void> _importBackup(BuildContext context) async {
    final generation = FoodRepository.instance.accountGeneration;
    final ok = await askConfirm(
      context,
      title: t.importBackup,
      body: t.importHint,
      confirmLabel: t.chooseFile,
    );
    if (!ok || !context.mounted || generation != FoodRepository.instance.accountGeneration) return;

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

    if (!context.mounted || generation != FoodRepository.instance.accountGeneration) return;
    if (bytes == null) {
      _snack(context, t.backupFailed);
      return;
    }
    var success = false;
    try {
      success = looksLikeZip(bytes)
          ? await restoreBackupZip(bytes)
          : await importBackupJson(utf8.decode(bytes, allowMalformed: true));
    } catch (_) {
      success = false;
    }
    if (context.mounted) {
      _snack(context, success ? t.backupImported : t.backupFailed);
    }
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
          final photo = appSettings.bgPhotoPath;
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
                        selected: appSettings.bgPattern == pattern,
                        onTap: () => setSheet(() => appSettings.setBgPattern(pattern)),
                      ),
                    if (photo != null)
                      OptionItem(
                        t.bgPhoto,
                        selected: appSettings.bgPattern == 'photo',
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: FileThumb(
                            photo,
                            width: 26,
                            height: 20,
                            errorBuilder: (_, _, _) => const SizedBox(width: 26, height: 20),
                          ),
                        ),
                        onTap: () => setSheet(() => appSettings.setBgPattern('photo')),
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
                        SegOption(
                          t.dimSoft,
                          appSettings.bgDim < 0.5,
                          () => setSheet(() => appSettings.setBgDim(0.4)),
                        ),
                        SegOption(
                          t.dimMedium,
                          appSettings.bgDim >= 0.5 && appSettings.bgDim < 0.65,
                          () => setSheet(() => appSettings.setBgDim(0.55)),
                        ),
                        SegOption(
                          t.dimStrong,
                          appSettings.bgDim >= 0.65,
                          () => setSheet(() => appSettings.setBgDim(0.72)),
                        ),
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
                      onTap: () => setSheet(appSettings.clearBgPhoto),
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
      if (path != null) await appSettings.setBgPhoto(path);
    } catch (_) {}
  }

  Future<bool?> _promptAllergyConflict(BuildContext context, AppColors gc, PendingAllergyConflict conflict) {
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
            child: Text(
              'Import Guest',
              style: AppTheme.f(14, weight: FontWeight.w700, color: gc.accent),
            ),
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
      builder: (_) => const LanguagePickerSheet(),
    );
  }

  void _snack(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}

class _Category {
  _Category(this.id, this.icon, this.title, this.rows);

  final String id;
  final IconData icon;
  final String title;
  final List<({String id, String label, IconData icon})> rows;
}

String? _flashPending;
final ValueNotifier<int> _flashSeq = ValueNotifier<int>(0);

class _Flash extends StatefulWidget {
  const _Flash({required this.id, required this.child});

  final String id;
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
  int _trigger = 0;

  void _triggerIfMatched() {
    if (_flashPending != widget.id) return;
    _flashPending = null;
    final trigger = ++_trigger;
    final sequence = _flashSeq.value;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || trigger != _trigger || sequence != _flashSeq.value) return;
      await Scrollable.ensureVisible(
        context,
        alignment: 0.4,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
      if (!mounted || trigger != _trigger || sequence != _flashSeq.value) return;
      await _glow.forward(from: 0);
      if (mounted) _glow.reverse();
    });
  }

  @override
  void initState() {
    super.initState();
    _flashSeq.addListener(_triggerIfMatched);
    _triggerIfMatched();
  }

  @override
  void didUpdateWidget(covariant _Flash oldWidget) {
    super.didUpdateWidget(oldWidget);
    _triggerIfMatched();
  }

  @override
  void dispose() {
    _flashSeq.removeListener(_triggerIfMatched);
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
    unawaited(AnalysisPreference.instance.read().catchError((Object _) => AnalysisEngine.cloud));
    if (!kIsWeb) {
      unawaited(CatalogLookup.instance.ready.catchError((Object _) => false));
    }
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

  static const _searchAliases = {
    'account.sign_out': 'logout log out sign out',
    'data.export_account': 'export download account data history',
    'data.delete_account': 'delete erase account',
    'general.theme': 'dark light amoled appearance',
    'performance.blur': 'blur glass transparency',
    'performance.motion': 'calm motion reduce animation',
    'performance.graphics': 'graphics rendering compatibility',
    'training.allergies': 'allergies allergens intolerance',
  };

  void _go(_Category c, String? rowId) {
    _focus.unfocus();
    if (rowId != null && rowId.startsWith('performance.')) {
      widget.screen._performanceSheet(context, flashId: rowId);
      return;
    }
    _flashPending = rowId;
    _flashSeq.value++;
    SettingsScreen._openCategory(c.id);
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return ListenableBuilder(
      listenable: Listenable.merge([FoodRepository.instance,
        AnalysisPreference.instance.activeMode, CatalogLookup.instance.installed]),
      builder: (context, _) {
        final cats = widget.screen._categories();
        final terms = _plain(_query.text.trim()).split(RegExp(r'\s+'));
        // Keep section cards visible while search bar is focused with empty query (MF-007).
        final searching = terms.first.isNotEmpty;
        final hits = <(_Category, ({String id, String label, IconData icon}))>[
          if (searching)
            for (final c in cats)
              for (final r in c.rows)
                if (terms.every(
                  (term) => _plain('${r.label} ${c.title} ${_searchAliases[r.id] ?? ''}').contains(term),
                ))
                  (c, r),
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
                            ? _results(gc, hits, false)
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
      },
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
                    child: RoundBtn(icon: Ic.chevronLeft, onTap: appSettings.backFromPreferences),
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
              decoration: AppTheme.embeddedInputDecoration(
                hintText: t.settingsSearch,
                hintStyle: AppTheme.f(16, weight: FontWeight.w500, color: gc.textTertiary),
                isCollapsed: true,
              ),
            ),
          ),
          AnimatedScale(
            scale: _query.text.isEmpty ? 0 : 1,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutBack,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _query.text.isEmpty ? null : () => setState(_query.clear),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(PhosphorIconsRegular.xCircle, size: 20, color: gc.textSecondary),
              ),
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

  Widget _results(
    AppColors gc,
    List<(_Category, ({String id, String label, IconData icon}))> hits,
    bool empty,
  ) {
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
            onTap: () => _go(hits[i].$1, hits[i].$2.id),
            scale: 0.975,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(20)),
              child: Row(
                children: [
                  _circle(gc, hits[i].$2.icon, size: 38),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          hits[i].$2.label,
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
