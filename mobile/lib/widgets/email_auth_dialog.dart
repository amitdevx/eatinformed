import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../models/food_contracts.dart';
import '../services/eatinformed_urls.dart';
import '../services/food_auth_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// Shared email & password sign-in / registration modal used in onboarding and settings (UF-014).
Future<FoodAccount?> showEmailAuthDialog(BuildContext context, {bool initialSignUp = false}) {
  return showDialog<FoodAccount>(
    context: context,
    builder: (ctx) => _EmailAuthDialog(initialSignUp: initialSignUp),
  );
}

class _EmailAuthDialog extends StatefulWidget {
  const _EmailAuthDialog({required this.initialSignUp});

  final bool initialSignUp;

  @override
  State<_EmailAuthDialog> createState() => _EmailAuthDialogState();
}

class _EmailAuthDialogState extends State<_EmailAuthDialog> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  late bool _isSignUp = widget.initialSignUp;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;
    final name = _nameCtrl.text.trim();
    if (!email.contains('@') || !email.contains('.')) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    if (password.length < 6) {
      setState(() => _error = 'Password must be at least 6 characters.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final account = await FoodAuthService.instance.authenticateWithEmail(
        email: email,
        password: password,
        isSignUp: _isSignUp,
        name: name.isEmpty ? null : name,
      );
      if (mounted) Navigator.of(context).pop(account);
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = _safeAuthError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return AlertDialog(
      backgroundColor: gc.bgRaised,
      title: Text(
        _isSignUp ? 'Create Email Account' : 'Sign In with Email',
        style: AppTheme.f(18, weight: FontWeight.w800, color: gc.text),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_isSignUp) ...[
              TextField(
                controller: _nameCtrl,
                enabled: !_submitting,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(hintText: 'Display name (optional)'),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              controller: _emailCtrl,
              enabled: !_submitting,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: const InputDecoration(hintText: 'Email address'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _passwordCtrl,
              enabled: !_submitting,
              obscureText: true,
              decoration: const InputDecoration(hintText: 'Password (6+ characters)'),
              onSubmitted: (_) => _submit(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: AppTheme.f(12.5, weight: FontWeight.w600, color: const Color(0xFFE5563B)),
              ),
            ],
            const SizedBox(height: 8),
            TextButton(
              onPressed: _submitting ? null : () => setState(() {
                _isSignUp = !_isSignUp;
                _error = null;
              }),
              child: Text(
                _isSignUp ? 'Already have an account? Sign In' : 'Need an account? Create one',
                style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.accent),
              ),
            ),
            if (!_isSignUp)
              Text(
                'Need a password reset? Use Forgot password at ${EatInformedUrls.host}/login.',
                style: AppTheme.f(11.5, weight: FontWeight.w500, color: gc.textTertiary),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: Text('Cancel', style: AppTheme.f(14, color: gc.textSecondary)),
        ),
        TextButton(
          onPressed: _submitting ? null : _submit,
          child: Text(
            _submitting ? 'Working...' : (_isSignUp ? 'Create Account' : 'Sign In'),
            style: AppTheme.f(14, weight: FontWeight.w800, color: gc.accent),
          ),
        ),
      ],
    );
  }
}

String _safeAuthError(Object error) {
  if (error is SocketException) {
    return 'Cannot reach EatInformed. Check your connection and run About → Connection diagnostics.';
  }
  if (error is HandshakeException) {
    return 'The secure connection failed. Check your device clock and try again.';
  }
  if (error is TimeoutException) {
    return 'Sign-in timed out. Check your connection and try again.';
  }
  if (error is MobileAuthHttpException) {
    return switch (error.statusCode) {
      400 => 'Check your email and password, then try again.',
      401 => 'Email or password was not accepted.',
      409 => 'An account with this email already exists. Sign in instead.',
      429 => 'Too many attempts. Try again later.',
      _ => 'Sign-in is unavailable right now. Try again later.',
    };
  }
  return 'Sign-in could not finish. Try again.';
}
