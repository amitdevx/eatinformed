import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../app/desktop.dart';
import '../app/onboarding_gate.dart';
import '../l10n/l10n.dart';
import '../models/food_contracts.dart';
import '../services/food_auth_service.dart';
import '../services/analysis_capabilities.dart';
import '../services/catalog_lookup.dart';
import '../services/catalog_updater.dart';
import '../services/graphics_mode.dart';
import '../services/food_account_media.dart';
import '../services/native_google_auth.dart';
import '../state/app_settings.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/allergy_editor.dart';
import '../widgets/catalog_progress.dart';
import '../widgets/app_background.dart';
import '../widgets/email_auth_dialog.dart';
import '../widgets/entrance.dart';
import '../widgets/liquid_notch.dart';
import '../widgets/photo_source_sheet.dart';
import '../widgets/speed_panel.dart';
import '../widgets/ui_kit.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, this.initialStep = 0});

  final int initialStep;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  late final PageController _page = PageController(initialPage: _index, keepPage: false);
  late final TextEditingController _name = TextEditingController();
  late final ValueNotifier<int> _at = ValueNotifier<int>(widget.initialStep.clamp(0, _lastAvailable));
  String? _chosenUid;
  AnalysisEngine? _selectedEngine;
  bool _modeChoiceTouched = false;
  Future<bool>? _catalogReady;
  late final Future<String?> _savedLocalProfile = FoodAuthService.instance.savedLocalProfileUid();
  bool get _hasAccountChoice {
    final repo = FoodRepository.instance;
    return hasOnboardingSession(repo) && repo.account.uid == _chosenUid;
  }

  int get _lastAvailable => _selectedEngine == null ? 1 : (_hasAccountChoice ? _last : 2);

  int get _index => _at.value;
  int get _last => _selectedEngine == AnalysisEngine.cloud ? 6 : 7;
  FoodAllergies _allergies = const FoodAllergies();
  bool _blur = false;
  bool _motion = false;
  bool _fine = false;
  bool _highRefresh = false;
  bool _graphicsCompat = false;
  bool _isSigningIn = false;
  bool _catalogChecking = false;
  bool _wide = false;
  Uint8List? _draftPhoto;
  int _authOpId = 0;
  late Future<({String uid, String receipt})?> _pendingDeletion;
  bool _isResumingDeletion = false;

  @override
  void initState() {
    super.initState();
    _pendingDeletion = FoodAuthService.instance.getPendingDeletionReceipt();
    _blur = appSettings.blurOn;
    _motion = !appSettings.calmMotion;
    _fine = appSettings.fineOn;
    _highRefresh = appSettings.highRefresh;
    _graphicsCompat = GraphicsMode.compat;
    // Hydrate account-scoped allergy draft on both guest and member paths (EI-005).
    _allergies = FoodRepository.instance.allergies;
    final repo = FoodRepository.instance;
    if (widget.initialStep > 0) {
      _selectedEngine = repo.account.isLocalOnly ? AnalysisEngine.local : AnalysisEngine.cloud;
      if (hasOnboardingSession(repo)) {
        final uid = repo.account.uid;
        final generation = repo.accountGeneration;
        unawaited(AnalysisPreference.instance.read().then((engine) {
          if (mounted && !_modeChoiceTouched && repo.account.uid == uid &&
              repo.accountGeneration == generation) {
            setState(() => _selectedEngine = engine);
          }
        }).catchError((Object _) {}));
      }
    }
    if (widget.initialStep == 3 && hasOnboardingSession(repo)) {
      _chosenUid = repo.account.uid;
    }
  }

  @override
  void dispose() {
    _authOpId++;
    _page.dispose();
    _at.dispose();
    _name.dispose();
    super.dispose();
  }

  void _go(int i) {
    if (_isSigningIn || _catalogChecking || i < 0 || !_page.hasClients) return;
    if (i > _lastAvailable) {
      _requireAuthChoice();
      return;
    }
    _page.animateToPage(i, duration: const Duration(milliseconds: 340), curve: Curves.easeOutCubic);
  }

  Future<void> _acceptAccountChoice(String uid) async {
    final repo = FoodRepository.instance;
    if (!hasOnboardingSession(repo) || repo.account.uid != uid) return;
    final generation = repo.accountGeneration;
    final engine = _selectedEngine;
    if (engine == null) return;
    await AnalysisPreference.instance.set(engine);
    if (!mounted || repo.account.uid != uid || repo.accountGeneration != generation) return;
    setState(() {
      _chosenUid = uid;
      _isSigningIn = false;
    });
    if (repo.isCurrentAccountOnboarded) {
      appSettings.completeOnboarding();
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _hasAccountChoice) _go(3);
    });
  }

  Future<void> _continueAsGuest() async {
    if (_isSigningIn || _catalogChecking) return;
    setState(() => _isSigningIn = true);
    try {
      final current = FoodRepository.instance.account;
      if (!current.isGuest || current.uid == 'guest-local') {
        await FoodAuthService.instance.startLocalGuestSession();
      }
      _allergies = FoodRepository.instance.allergies;
      if (mounted) {
        final account = FoodRepository.instance.account;
        if (account.isGuest) await _acceptAccountChoice(account.uid);
      }
    } catch (_) {
      if (mounted) {
        final gc = context.gc;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: gc.bgRaised,
            content: Text(
              'Could not start a guest session. Please retry.',
              style: AppTheme.f(13, color: gc.text),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSigningIn = false);
    }
  }

  Future<void> _continueWithLocalProfile() async {
    if (_isSigningIn || _selectedEngine != AnalysisEngine.local) return;
    setState(() => _isSigningIn = true);
    try {
      final account = await FoodAuthService.instance.startLocalOnlyProfile();
      if (mounted) {
        _allergies = FoodRepository.instance.allergies;
        await _acceptAccountChoice(account.uid);
      }
    } catch (_) {
      if (mounted) {
        showNotchToast(context, 'Could not create a local profile. Please retry.',
            icon: PhosphorIconsFill.warningCircle, accent: context.gc.danger);
      }
    } finally {
      if (mounted) setState(() => _isSigningIn = false);
    }
  }

  Future<void> _resumeLocalProfile() async {
    if (_isSigningIn || _selectedEngine != AnalysisEngine.local) return;
    setState(() => _isSigningIn = true);
    try {
      final account = await FoodAuthService.instance.resumeLocalOnlyProfile();
      if (mounted) await _acceptAccountChoice(account.uid);
    } catch (_) {
      if (mounted) {
        showNotchToast(context, 'Could not reopen the local profile. Please retry.',
            icon: PhosphorIconsFill.warningCircle, accent: context.gc.danger);
      }
    } finally {
      if (mounted) setState(() => _isSigningIn = false);
    }
  }

  Future<void> _handleEmailSignIn(AppColors gc) async {
    if (_isSigningIn) return;
    final opId = ++_authOpId;
    setState(() => _isSigningIn = true);
    try {
      final serverAcc = await showEmailAuthDialog(context);
      if (!mounted || opId != _authOpId || serverAcc == null) return;
      await FoodAccountMedia.switchTo(serverAcc.uid);
      if (!mounted || opId != _authOpId) return;
      final conflict = FoodAuthService.instance.pendingAllergyConflict;
      if (conflict != null) {
        final importGuest = await _promptAllergyConflict(gc, conflict);
        if (importGuest != null) {
          await FoodAuthService.instance.resolveAllergyConflict(importGuest: importGuest);
        }
        if (!mounted || opId != _authOpId) return;
      }
      _allergies = FoodRepository.instance.allergies;
      if (serverAcc.name.isNotEmpty) appSettings.updateProfile(name: serverAcc.name);
      if (serverAcc.handle.isNotEmpty) appSettings.setProfileHandle(serverAcc.handle);
      _name.text = serverAcc.name;
      await _acceptAccountChoice(serverAcc.uid);
    } finally {
      if (mounted) setState(() => _isSigningIn = false);
    }
  }

  void _requireAuthChoice() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: context.gc.bgRaised,
        content: Text(
          'Sign in with Google or Email, or choose Continue as Guest first.',
          style: AppTheme.f(13, color: context.gc.text),
        ),
      ),
    );
  }

  Future<void> _finish() async {
    if (_isSigningIn || _catalogChecking) return;
    if (!_hasAccountChoice) {
      _requireAuthChoice();
      return;
    }
    final selectedEngine = _selectedEngine;
    if (selectedEngine == null) return;
    setState(() => _isSigningIn = true);
    final typed = _name.text.trim();
    try {
      FoodRepository.instance.setAllergies(_allergies);
      final account = FoodRepository.instance.account;
      await AnalysisPreference.instance.set(selectedEngine);
      if (!account.isGuest) {
        final saved = await FoodAuthService.instance.saveProfile(
          name: typed.isEmpty ? account.name : typed,
          handle: account.handle,
        );
        if (saved.name.isNotEmpty) appSettings.updateProfile(name: saved.name);
        appSettings.setProfileHandle(saved.handle);
      } else if (typed.isNotEmpty) {
        final saved = await FoodAuthService.instance.saveProfile(name: typed, handle: account.handle);
        appSettings.updateProfile(name: saved.name);
      }
      appSettings.setBlur(_blur);
      appSettings.setCalmMotion(!_motion);
      appSettings.setFine(_fine);
      appSettings.setHighRefresh(_highRefresh);
      appSettings.markLowEndAsked();
      if (_draftPhoto != null) appSettings.setProfilePhoto(_draftPhoto!);
      await FoodRepository.instance.markAccountOnboarded();
      appSettings.completeOnboarding();
      unawaited(
        FoodRepository.instance
            .markWelcome()
            .then((_) => FoodAuthService.instance.syncCurrentAccountMilestones())
            .catchError((Object e) {
              debugPrint('Welcome milestone persistence deferred: $e');
            }),
      );
      if (GraphicsMode.available && _graphicsCompat != GraphicsMode.compat) {
        await GraphicsMode.restartWith(_graphicsCompat);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: context.gc.bgRaised,
            content: Text(
              'Could not save your profile yet. ${error.toString().replaceFirst('Exception: ', '')}',
              style: AppTheme.f(13, color: context.gc.text),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSigningIn = false);
    }
  }

  Widget _in(int order, Widget child) => Rise(index: order, child: child);

  Future<void> _pickPhoto() async {
    try {
      final source = await pickPhotoSource(context);
      if (source == null) return;
      final shot = await ImagePicker().pickImage(
        source: source,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 80,
      );
      if (shot == null || !mounted) return;
      final bytes = await shot.readAsBytes();
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() => _draftPhoto = bytes);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not load photo: $e')));
      }
    }
  }

  Widget _photo(AppColors gc, {double size = 104}) {
    final bytes = _draftPhoto ?? (appSettings.profile.photo.isEmpty ? null : appSettings.profilePhoto);
    final photoUrl = FoodRepository.instance.account.photoUrl;
    final badge = size * 0.3;
    return Center(
      child: Semantics(
        button: true,
        label: (bytes == null && photoUrl.isEmpty) ? t.onbPhotoAdd : t.onbPhotoChange,
        child: Pressable(
          onTap: _pickPhoto,
          scale: 0.95,
          child: Column(
            children: [
              SizedBox(
                width: size,
                height: size,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: size,
                      height: size,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(color: gc.bgRaised, shape: BoxShape.circle),
                      foregroundDecoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: gc.border, width: 1.5),
                      ),
                      child: bytes != null
                          ? ClipOval(child: Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true))
                          : (photoUrl.isNotEmpty &&
                                (photoUrl.startsWith('http://') || photoUrl.startsWith('https://')))
                          ? ClipOval(
                              child: Image.network(
                                photoUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) =>
                                    Icon(PhosphorIconsRegular.user, size: size * 0.4, color: gc.textTertiary),
                              ),
                            )
                          : Icon(PhosphorIconsRegular.user, size: size * 0.4, color: gc.textTertiary),
                    ),
                    Positioned(
                      right: size * 0.02,
                      bottom: size * 0.03,
                      child: Container(
                        width: badge,
                        height: badge,
                        decoration: BoxDecoration(
                          color: gc.accent,
                          shape: BoxShape.circle,
                          border: Border.all(color: gc.bg, width: 3),
                        ),
                        child: Icon(PhosphorIconsBold.camera, size: badge * 0.44, color: gc.onAccent),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                bytes == null ? t.onbPhotoAdd : t.onbPhotoChange,
                style: AppTheme.f(13, weight: FontWeight.w700, color: gc.accent),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    _wide = DesktopScope.wideFor(MediaQuery.sizeOf(context).width);
    final content = Column(
      children: [
        ValueListenableBuilder<int>(valueListenable: _at, builder: (_, _, _) => _topBar(gc)),
        Expanded(
          child: RepaintBoundary(
            child: PageView(
              controller: _page,
              physics: _isSigningIn || _catalogChecking ? const NeverScrollableScrollPhysics() : null,
              onPageChanged: (i) => _at.value = i,
              children: [
                for (final page in [
                  _welcome(gc),
                  _modeStep(gc),
                  if (_selectedEngine != null) _accountStep(gc),
                  if (_hasAccountChoice) ...[
                    _nameStep(gc),
                    _allergiesStep(gc),
                    _photoStep(gc),
                    _speedStep(gc),
                    if (_selectedEngine != AnalysisEngine.cloud) _catalogStep(gc),
                  ],
                ])
                  RepaintBoundary(child: page),
              ],
            ),
          ),
        ),
        ValueListenableBuilder<int>(valueListenable: _at, builder: (_, _, _) => _bottomBar(gc)),
      ],
    );
    return Scaffold(
      backgroundColor: gc.bg,
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          Positioned.fill(child: RepaintBoundary(child: _Glow(gc))),
          const Positioned.fill(
            child: RepaintBoundary(child: AppBackground(pattern: 'dots')),
          ),
          SafeArea(
            child: _wide
                ? LayoutBuilder(
                    builder: (context, box) => Center(
                      child: Container(
                        width: math.min(1080, box.maxWidth - 64),
                        height: math.min(660, box.maxHeight - 48),
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: gc.bg.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(28),
                        ),
                        child: content,
                      ),
                    ),
                  )
                : content,
          ),
        ],
      ),
    );
  }

  Widget _topBar(AppColors gc) {
    return Padding(
      padding: _wide ? const EdgeInsets.fromLTRB(44, 30, 36, 0) : const EdgeInsets.fromLTRB(24, 16, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                for (int i = 0; i <= _last; i++)
                  Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      margin: const EdgeInsetsDirectional.only(end: 6),
                      height: 3,
                      decoration: BoxDecoration(
                        color: i <= _index ? gc.text : gc.bgRaised2,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _isSigningIn || _catalogChecking ? null : _finish,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              child: Text(
                t.skip2,
                style: AppTheme.f(12.5, weight: FontWeight.w600, color: gc.textTertiary),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomBar(AppColors gc) {
    final next = PrimaryButton(
      label: _index == _last
          ? t.welcomeStart
          : _index == 5 && appSettings.profile.photo.isEmpty
          ? t.onbPhotoLater
          : t.next,
      onTap: _isSigningIn || _catalogChecking
          ? null
          : () {
              if (_index == _last) {
                _finish();
              } else {
                _go(_index + 1);
              }
            },
    );
    return Padding(
      padding: _wide ? const EdgeInsets.fromLTRB(44, 8, 44, 32) : const EdgeInsets.fromLTRB(24, 8, 24, 22),
      child: Row(
        children: [
          if (_index > 0)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _isSigningIn ? null : () => _go(_index - 1),
              child: Container(
                width: 56,
                height: 56,
                margin: const EdgeInsetsDirectional.only(end: 12),
                decoration: BoxDecoration(color: gc.bgRaised, shape: BoxShape.circle),
                child: Icon(PhosphorIconsBold.arrowLeft, size: 18, color: gc.textSecondary),
              ),
            ),
          if (_wide) ...[const Spacer(), SizedBox(width: 240, child: next)] else Expanded(child: next),
        ],
      ),
    );
  }

  Widget _step(
    AppColors gc, {
    required int step,
    required String title,
    required String why,
    required Widget child,
    Widget Function(double height)? hero,
  }) {
    if (_wide) return _split(gc, step: step, title: title, why: why, child: child, hero: hero);
    return LayoutBuilder(
      builder: (context, box) {
        final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + (bottomInset > 0 ? 12 : 0)),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: math.max(0.0, box.maxHeight - 36)),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hero != null) ...[
                  () {
                    final h = (box.maxHeight * 0.3).clamp(120.0, 250.0);
                    return _in(
                      0,
                      SizedBox(
                        height: h,
                        child: Center(child: hero(h)),
                      ),
                    );
                  }(),
                  const SizedBox(height: 22),
                ],
                _in(
                  0,
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 4),
                    child: _label(gc, t.onbStep(step + 1, _last + 1)),
                  ),
                ),
                const SizedBox(height: 10),
                _in(
                  1,
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      title,
                      style: AppTheme.f(30, weight: FontWeight.w800, color: gc.text, height: 1.12),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                _in(
                  2,
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      why,
                      style: AppTheme.f(13.5, weight: FontWeight.w500, color: gc.textSecondary, height: 1.45),
                    ),
                  ),
                ),
                const SizedBox(height: 26),
                _in(3, child),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _split(
    AppColors gc, {
    required int step,
    required String title,
    required String why,
    required Widget child,
    Widget Function(double height)? hero,
  }) {
    return LayoutBuilder(
      builder: (context, box) {
        final h = (box.maxHeight * 0.34).clamp(150.0, 210.0);
        final heroBox = hero == null
            ? null
            : SizedBox(
                height: h,
                child: Center(child: hero(h)),
              );
        return Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(0, 8, 28, 4),
          child: Row(
            children: [
              Expanded(
                flex: 5,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(44, 0, 36, 0),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _in(0, _label(gc, t.onbStep(step + 1, _last + 1))),
                      const SizedBox(height: 14),
                      _in(
                        1,
                        Text(
                          title,
                          style: AppTheme.f(40, weight: FontWeight.w800, color: gc.text, height: 1.08),
                        ),
                      ),
                      const SizedBox(height: 16),
                      _in(
                        2,
                        Text(
                          why,
                          style: AppTheme.f(
                            15.5,
                            weight: FontWeight.w500,
                            color: gc.textSecondary,
                            height: 1.55,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                flex: 6,
                child: Container(
                  decoration: BoxDecoration(
                    color: gc.bgRaised.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(28),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: box.maxHeight - 40 - 56),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (heroBox != null) ...[_in(0, heroBox), const SizedBox(height: 26)],
                              _in(3, child),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _label(AppColors gc, String text) =>
      Text(text.toUpperCase(), style: AppTheme.label(10.5, color: gc.textSecondary, letterSpacing: 1.4));

  Widget _group(AppColors gc, List<Widget> rows) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(20)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 1,
                indent: 16,
                endIndent: 16,
                color: gc.border.withValues(alpha: 0.6),
              ),
            rows[i],
          ],
        ],
      ),
    );
  }

  Widget _rowIcon(AppColors gc, IconData icon, {Color? color}) => Padding(
    padding: const EdgeInsetsDirectional.only(end: 14),
    child: SizedBox(width: 22, child: Icon(icon, size: 19, color: color ?? gc.textSecondary)),
  );

  Widget _welcome(AppColors gc) {
    if (_wide) {
      return Row(
        children: [
          Expanded(
            flex: 5,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(44, 12, 24, 12),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _in(
                    0,
                    Image.asset(
                      'assets/img/eatinformed_logo.png',
                      color: gc.text,
                      height: 170,
                      opacity: const AlwaysStoppedAnimation(0.9),
                    ),
                  ),
                  const SizedBox(height: 22),
                  _in(1, _label(gc, t.welcomeKicker)),
                  const SizedBox(height: 8),
                  _in(
                    2,
                    Text(
                      'EatInformed',
                      style: AppTheme.f(52, weight: FontWeight.w800, color: gc.text, height: 1),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _in(
                    3,
                    Text(
                      'Analyze readable food labels and review the information extracted from them.',
                      style: AppTheme.f(15, weight: FontWeight.w500, color: gc.textSecondary, height: 1.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            flex: 6,
            child: Container(
              margin: const EdgeInsetsDirectional.fromSTEB(0, 8, 28, 4),
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: gc.bgRaised.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: _in(
                    4,
                    _group(gc, [
                      _promise(
                        gc,
                        PhosphorIconsRegular.scan,
                        'Analyze the label',
                        'Capture a label or choose a photo for analysis.',
                      ),
                      _promise(
                        gc,
                        PhosphorIconsRegular.shieldCheck,
                        'Review the evidence',
                        'Always check the original packaging for allergens.',
                      ),
                      _promise(
                        gc,
                        PhosphorIconsRegular.user,
                        'Make it yours',
                        'Your name and photo are optional.',
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + (bottomInset > 0 ? 12 : 0)),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: math.max(0.0, box.maxHeight - 36)),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _in(
                  0,
                  Center(
                    child: Image.asset(
                      'assets/img/eatinformed_logo.png',
                      color: gc.text,
                      height: 196,
                      opacity: const AlwaysStoppedAnimation(0.9),
                    ),
                  ),
                ),
                const SizedBox(height: 26),
                _in(
                  1,
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      t.welcomeKicker.toUpperCase(),
                      style: AppTheme.f(
                        10.5,
                        weight: FontWeight.w700,
                        color: gc.textTertiary,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                _in(
                  2,
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      'EatInformed',
                      style: AppTheme.f(44, weight: FontWeight.w800, color: gc.text, height: 1),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                _in(
                  3,
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      'Analyze readable food labels and review the information extracted from them.',
                      style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.textSecondary, height: 1.5),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                _in(
                  4,
                  _group(gc, [
                    _promise(
                      gc,
                      PhosphorIconsRegular.scan,
                      'Analyze the label',
                      'Capture a label or choose a photo for analysis.',
                    ),
                    _promise(
                      gc,
                      PhosphorIconsRegular.shieldCheck,
                      'Review the evidence',
                      'Always check the original packaging for allergens.',
                    ),
                    _promise(
                      gc,
                      PhosphorIconsRegular.user,
                      'Make it yours',
                      'Your name and photo are optional.',
                    ),
                  ]),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _promise(AppColors gc, IconData icon, String title, String why) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: const EdgeInsets.only(top: 1), child: _rowIcon(gc, icon)),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTheme.f(14.5, weight: FontWeight.w600, color: gc.text),
              ),
              const SizedBox(height: 3),
              Text(
                why,
                style: AppTheme.f(12.5, weight: FontWeight.w500, color: gc.textSecondary, height: 1.4),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Future<void> _handleGoogleSignIn(AppColors gc) async {
    if (_isSigningIn) return;
    final opId = ++_authOpId;
    setState(() => _isSigningIn = true);

    try {
      if (!NativeGoogleAuth.instance.isSupported) {
        throw UnsupportedError('Google Sign-In is only available on Android.');
      }

      final repo = FoodRepository.instance;
      final previous = repo.account;
      final generation = repo.accountGeneration;
      final guestToken = previous.isGuest && previous.uid != 'guest-local'
          ? await FoodAuthService.instance.getSessionToken()
          : null;
      if (!mounted || opId != _authOpId || generation != repo.accountGeneration) return;
      final nonce = await FoodAuthService.instance.createGoogleChallenge(guestToken: guestToken);
      if (!mounted || opId != _authOpId || generation != repo.accountGeneration) return;
      final res = await NativeGoogleAuth.instance.signIn(nonce: nonce, forcePicker: true);
      if (!mounted || opId != _authOpId || generation != repo.accountGeneration) return;
      if (res == null) {
        // User dismissed/canceled the account chooser. Stay on screen.
        return;
      }

      // Perform verified backend token exchange & session persistence
      final serverAcc = await FoodAuthService.instance.authenticateWithGoogle(
        res,
        currentGuestToken: guestToken,
        nonce: nonce,
      );
      if (!mounted || opId != _authOpId) return;

      await FoodAccountMedia.switchTo(serverAcc.uid);
      if (!mounted || opId != _authOpId) return;
      final conflict = FoodAuthService.instance.pendingAllergyConflict;
      if (conflict != null) {
        final importGuest = await _promptAllergyConflict(gc, conflict);
        if (importGuest != null) {
          await FoodAuthService.instance.resolveAllergyConflict(importGuest: importGuest);
        }
        if (!mounted || opId != _authOpId) return;
      }
      _allergies = FoodRepository.instance.allergies;
      if (serverAcc.name.isNotEmpty) {
        appSettings.updateProfile(name: serverAcc.name);
      }
      if (serverAcc.handle.isNotEmpty) {
        appSettings.setProfileHandle(serverAcc.handle);
      }
      _name.text = serverAcc.name;
      await _acceptAccountChoice(serverAcc.uid);
    } on NativeGoogleAuthException catch (e) {
      if (mounted) {
        final message = e.code == 'configuration_error'
            ? 'Google Sign-In configuration error: Please verify SHA-1 and OAuth client ID.'
            : e.code == 'network_error'
            ? 'Network error communicating with Google Play Services.'
            : 'Google Sign-In failed (${e.code}): ${e.message}';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: gc.bgRaised,
            content: Text(message, style: AppTheme.f(13, color: gc.text)),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final detail = e.toString().replaceAll('Exception: ', '').trim();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: gc.bgRaised,
            content: Text(
              detail.isEmpty ? t.foodGoogleSignInFailed : '${t.foodGoogleSignInFailed} ($detail)',
              style: AppTheme.f(13, color: gc.text),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSigningIn = false);
    }
  }

  Future<bool?> _promptAllergyConflict(AppColors gc, PendingAllergyConflict conflict) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: gc.bgRaised,
        title: Text(
          'Existing Account Allergies',
          style: AppTheme.f(17, weight: FontWeight.w700, color: gc.text),
        ),
        content: Text(
          'Your guest session has unsynced allergies (${conflict.guestAllergies.items.join(', ')}). '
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

  Future<void> _resumeAccountDeletion() async {
    setState(() => _isResumingDeletion = true);
    try {
      await FoodAuthService.instance.deleteAccountOnServer();
      if (mounted) {
        final gc = context.gc;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          backgroundColor: gc.bgRaised,
          content: Text('Account permanently deleted',
              style: AppTheme.f(13, color: gc.text)),
        ));
      }
    } catch (_) {
      if (mounted) {
        final gc = context.gc;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          backgroundColor: gc.bgRaised,
          content: Text('Could not confirm account deletion. Try again.',
              style: AppTheme.f(13, color: gc.text)),
        ));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isResumingDeletion = false;
          _pendingDeletion = FoodAuthService.instance.getPendingDeletionReceipt();
        });
      }
    }
  }

  Widget _modeStep(AppColors gc) {
    const choices = <(AnalysisEngine, String, String, IconData)>[
      (AnalysisEngine.local, 'Local', 'Read labels on this device. No food photo is sent to the cloud.', PhosphorIconsRegular.deviceMobile),
      (AnalysisEngine.cloud, 'Cloud', 'Use the existing online analysis and account history.', PhosphorIconsRegular.globe),
      (AnalysisEngine.hybrid, 'Hybrid', 'Read locally first. Ask before optional cloud help.', PhosphorIconsRegular.arrowsLeftRight),
    ];
    return _step(
      gc,
      step: 1,
      title: 'Choose how to analyze',
      why: 'You can change this later in Settings. Local label reading is limited until the catalog is installed.',
      hero: (h) => Container(
        width: h * 0.75,
        height: h * 0.75,
        decoration: BoxDecoration(color: gc.bgRaised, shape: BoxShape.circle,
            border: Border.all(color: gc.border, width: 2)),
        child: Center(child: Icon(PhosphorIconsRegular.arrowsLeftRight,
            size: h * 0.38, color: gc.accent)),
      ),
      child: OptionGroup([
        for (final (engine, title, description, icon) in choices)
          OptionItem(
            title,
            icon: icon,
            detail: description,
            selected: _selectedEngine == engine,
            onTap: () => setState(() {
                _modeChoiceTouched = true;
                _selectedEngine = engine;
            }),
          ),
      ]),
    );
  }

  Widget _catalogStep(AppColors gc) {
    return _step(
      gc,
      step: 7,
      title: 'Offline catalog',
      why: 'The catalog adds product and ingredient references. You can finish setup now and download it later in Settings.',
      hero: (h) => Container(
        width: h * 0.75,
        height: h * 0.75,
        decoration: BoxDecoration(color: gc.bgRaised, shape: BoxShape.circle,
            border: Border.all(color: gc.border, width: 2)),
        child: Center(child: Icon(PhosphorIconsRegular.database,
            size: h * 0.38, color: gc.accent)),
      ),
      child: FutureBuilder<bool>(
        future: _catalogReady ??= CatalogLookup.instance.ready,
        builder: (context, snapshot) => ValueListenableBuilder<CatalogProgress>(
          valueListenable: CatalogUpdater.instance.progress,
          builder: (context, progress, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                snapshot.hasError ? 'Catalog status is unavailable.' :
                    snapshot.data == true ? 'Catalog ready for offline lookups.' :
                    'Catalog not installed. Photo text may still be readable, but product references are unavailable.',
                style: AppTheme.f(13, color: gc.textSecondary),
              ),
              const SizedBox(height: 14),
              CatalogProgressView(progress: progress),
              const SizedBox(height: 16),
              PrimaryButton(
                label: progress.stage == 'failed' ? 'Retry catalog check' : 'Check for catalog',
                iconData: PhosphorIconsRegular.downloadSimple,
                onTap: _isSigningIn || _catalogChecking || progress.isActive ? null : () async {
                  setState(() => _catalogChecking = true);
                  try {
                    await CatalogUpdater.instance.checkAndUpdate();
                    if (mounted) setState(() => _catalogReady = CatalogLookup.instance.ready);
                  } catch (_) {
                    // CatalogProgressView displays the sanitized failure and keeps limited setup available.
                  } finally {
                    if (mounted) setState(() => _catalogChecking = false);
                  }
                },
              ),
              if (_catalogChecking && progress.isActive) ...[
                const SizedBox(height: 8),
                Semantics(
                  button: true,
                  child: Pressable(
                    onTap: () => CatalogUpdater.instance.cancel(),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(t.cancel, textAlign: TextAlign.center,
                          style: AppTheme.f(13, color: gc.textSecondary)),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Text('A connection is needed only to get or update the public catalog.',
                  style: AppTheme.f(12, color: gc.textTertiary)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _accountStep(AppColors gc) {
    return _step(
      gc,
      step: 2,
      title: t.foodSignInSync,
      why: _selectedEngine == AnalysisEngine.local
          ? 'Use a private device profile, or sign in with your existing account. Local analysis stays on this device.'
          : 'Google links your profile and preferences. Guest scans stay tied to a temporary guest session.',
      hero: (h) => Container(
        width: h * 0.75,
        height: h * 0.75,
        decoration: BoxDecoration(
          color: gc.bgRaised,
          shape: BoxShape.circle,
          border: Border.all(color: gc.border, width: 2),
        ),
        child: Center(
          child: Icon(PhosphorIconsRegular.shieldCheck, size: h * 0.38, color: gc.accent),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Pressable(
            onTap: _isSigningIn ? null : () => _handleGoogleSignIn(gc),
            child: Container(
              height: 52,
              decoration: BoxDecoration(
                color: gc.bgRaised,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: gc.border, width: 1.5),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_isSigningIn) ...[
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: gc.accent),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Signing in...',
                      style: AppTheme.f(15, weight: FontWeight.w700, color: gc.text),
                    ),
                  ] else ...[
                    Icon(PhosphorIconsBold.googleLogo, size: 20, color: gc.accent),
                    const SizedBox(width: 10),
                    Text(
                      'Continue with Google',
                      style: AppTheme.f(15, weight: FontWeight.w700, color: gc.text),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Pressable(
            onTap: _isSigningIn ? null : () => _handleEmailSignIn(gc),
            child: Container(
              height: 52,
              decoration: BoxDecoration(
                color: gc.bgRaised,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: gc.border, width: 1.5),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(PhosphorIconsBold.envelopeSimple, size: 20, color: gc.text),
                  const SizedBox(width: 10),
                  Text(
                    'Continue with Email',
                    style: AppTheme.f(15, weight: FontWeight.w700, color: gc.text),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          PrimaryButton(
            label: _selectedEngine == AnalysisEngine.local ? 'Create a local profile' : 'Continue as Guest',
            iconData: PhosphorIconsRegular.user,
            onTap: _isSigningIn ? null : (_selectedEngine == AnalysisEngine.local ? _continueWithLocalProfile : _continueAsGuest),
          ),
          if (_selectedEngine == AnalysisEngine.local)
            FutureBuilder<String?>(
              future: _savedLocalProfile,
              builder: (context, snapshot) => snapshot.data == null
                  ? const SizedBox.shrink()
                  : TextButton(
                      onPressed: _isSigningIn ? null : _resumeLocalProfile,
                      child: const Text('Reopen my saved local profile'),
                    ),
            ),
          FutureBuilder<({String uid, String receipt})?>(
            future: _pendingDeletion,
            builder: (context, pending) {
              if (pending.hasError) return const Text('Could not read pending account deletion.');
              if (!pending.hasData) return const SizedBox.shrink();
              return TextButton(
                onPressed: _isSigningIn || _isResumingDeletion ? null : _resumeAccountDeletion,
                child: Text(_isResumingDeletion ? 'Resuming deletion…' : 'Resume account deletion'),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _nameStep(AppColors gc) {
    return _step(
      gc,
      step: 3,
      title: t.onbNameTitle,
      why: 'Choose a name for your local Food Passport. You can change it later.',
      hero: (h) => ValueListenableBuilder<TextEditingValue>(
        valueListenable: _name,
        builder: (context, value, _) {
          final name = value.text.trim();
          final avatar = h * 0.46;
          final photoUrl = FoodRepository.instance.account.photoUrl;
          final hasPhoto =
              photoUrl.isNotEmpty && (photoUrl.startsWith('http://') || photoUrl.startsWith('https://'));

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                width: avatar,
                height: avatar,
                alignment: Alignment.center,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: name.isEmpty && !hasPhoto ? gc.bgRaised : gc.ember,
                  border: Border.all(color: gc.border, width: 2),
                ),
                child: hasPhoto
                    ? ClipOval(
                        child: Image.network(
                          photoUrl,
                          width: avatar,
                          height: avatar,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) => Text(
                            name.isNotEmpty ? name.characters.first.toUpperCase() : '?',
                            style: AppTheme.f(avatar * 0.44, weight: FontWeight.w800, color: gc.onEmber),
                          ),
                        ),
                      )
                    : AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        transitionBuilder: (child, a) => ScaleTransition(
                          scale: a,
                          child: FadeTransition(opacity: a, child: child),
                        ),
                        child: name.isEmpty
                            ? Icon(
                                PhosphorIconsRegular.user,
                                key: const ValueKey(''),
                                size: avatar * 0.42,
                                color: gc.textTertiary,
                              )
                            : Text(
                                name.characters.first.toUpperCase(),
                                key: ValueKey(name.characters.first.toUpperCase()),
                                style: AppTheme.f(avatar * 0.44, weight: FontWeight.w800, color: gc.onEmber),
                              ),
                      ),
              ),
              SizedBox(height: h * 0.08),
              AnimatedOpacity(
                duration: const Duration(milliseconds: 200),
                opacity: name.isEmpty ? 0.35 : 1,
                child: Text(
                  t.onbHello(name.isEmpty ? '…' : name),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.f(26, weight: FontWeight.w800, color: gc.text),
                ),
              ),
            ],
          );
        },
      ),
      child: _group(gc, [
        Padding(
          padding: const EdgeInsets.only(left: 16, right: 8),
          child: Row(
            children: [
              _rowIcon(gc, PhosphorIconsRegular.userCircle),
              Expanded(
                child: TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  style: AppTheme.f(17, weight: FontWeight.w700, color: gc.text),
                  cursorColor: gc.accent,
                  onSubmitted: (_) => _go(4),
                  decoration: AppTheme.embeddedInputDecoration(
                    hintText: t.onbNameHint,
                    hintStyle: AppTheme.f(17, weight: FontWeight.w600, color: gc.textTertiary),
                    contentPadding: const EdgeInsets.symmetric(vertical: 20),
                  ),
                ),
              ),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _allergiesStep(AppColors gc) {
    return _step(
      gc,
      step: 4,
      title: t.foodAllergies,
      why: 'Select common allergens or add custom ingredients to flag on scanned food labels.',
      hero: (h) => ExcludeSemantics(
        child: Image.asset(
          'assets/img/ux-allergy-profile.webp',
          height: math.min(68.0, h * 0.65),
          fit: BoxFit.contain,
        ),
      ),
      child: AllergyEditor(allergies: _allergies, onChanged: (a) => setState(() => _allergies = a)),
    );
  }

  Widget _photoStep(AppColors gc) {
    return _step(
      gc,
      step: 5,
      title: t.onbPhotoTitle,
      why: t.onbPhotoWhy,
      hero: (h) => _photo(gc, size: h * 0.72),
      child: const SizedBox.shrink(),
    );
  }

  Widget _speedStep(AppColors gc) {
    return _step(
      gc,
      step: 6,
      title: t.onbSpeedTitle,
      why: t.perfTweak,
      child: SpeedPanel(
        footer: t.onbSpeedLater,
        rows: [
          (t.blurSetting, t.onbSpeedBlurHint, _blur, () => setState(() => _blur = !_blur)),
          (t.onbSpeedMotion, t.onbSpeedMotionHint, _motion, () => setState(() => _motion = !_motion)),
          (t.perfFine, t.perfFineHint, _fine, () => setState(() => _fine = !_fine)),
          if (appSettings.canHighRefresh)
            (
              t.perfHz(appSettings.maxRefresh.round()),
              t.perfHzHint,
              _highRefresh,
              () => setState(() => _highRefresh = !_highRefresh),
            ),
          if (GraphicsMode.available)
            (
              t.gfxCompat,
              t.gfxCompatHint,
              _graphicsCompat,
              () => setState(() => _graphicsCompat = !_graphicsCompat),
            ),
        ],
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow(this.gc);

  final AppColors gc;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0.9, -0.85),
          radius: 1.1,
          colors: [gc.ember.withValues(alpha: 0.12), gc.bg.withValues(alpha: 0)],
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.9, 0.9),
            radius: 1.0,
            colors: [gc.brass.withValues(alpha: 0.07), gc.bg.withValues(alpha: 0)],
          ),
        ),
        child: const SizedBox.expand(),
      ),
    ),
  );
}
