import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../providers/app_providers.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/top_notification.dart';
import 'setup_kit.dart';

/// Opened from a password-reset email: the link signs the golfer in for
/// this one step, and they choose a new password.
class NewPasswordScreen extends ConsumerStatefulWidget {
  const NewPasswordScreen({super.key});

  @override
  ConsumerState<NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends ConsumerState<NewPasswordScreen> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _obscure = true;
  bool _saving = false;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final p = _password.text;
    if (p.length < 6) {
      TopNotification.showError(context, 'Use at least 6 characters');
      return;
    }
    if (p != _confirm.text) {
      TopNotification.showError(context, 'The two passwords don’t match');
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(supabaseAuthServiceProvider).updatePassword(p);
      if (!mounted) return;
      TopNotification.showSuccess(context, 'Password changed');
      context.go('/');
    } catch (e) {
      if (mounted) TopNotification.showError(context, '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final eye = IconButton(
      tooltip: _obscure ? 'Show passwords' : 'Hide passwords',
      onPressed: () => setState(() => _obscure = !_obscure),
      icon: Icon(_obscure ? LucideIcons.eye : LucideIcons.eyeOff, size: 18, color: Fo.sec),
    );
    return SetupPage(
      title: 'Set a new password',
      subtitle: 'You’ll use it next time you sign in with your email.',
      button: SetupButton('Save password', busy: _saving, onTap: _saving ? null : _save),
      children: [
        AutofillGroup(
          child: SetupCard(children: [
            SetupField(
              controller: _password,
              label: 'New password',
              hint: 'At least 6 characters',
              obscure: _obscure,
              autofill: const [AutofillHints.newPassword],
              action: TextInputAction.next,
              suffix: eye,
            ),
            SetupField(
              controller: _confirm,
              label: 'Type it again',
              hint: 'The same password',
              obscure: _obscure,
              autofill: const [AutofillHints.newPassword],
              onSubmitted: (_) => _save(),
            ),
          ]),
        ),
      ],
    );
  }
}
