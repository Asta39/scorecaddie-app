import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';

/// Shown while the router waits on the account (profile loading, role not
/// known yet). Sign out is there in case it never finishes.
class LoadingTransitionScreen extends ConsumerWidget {
  final String message;
  const LoadingTransitionScreen({super.key, this.message = 'Getting your account ready'});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Ob.overlay,
      child: Scaffold(
        backgroundColor: Ob.bg,
        body: SafeArea(
          child: Column(children: [
            const Spacer(),
            Image.asset('assets/images/logo_mark.png', height: 72, excludeFromSemantics: true),
            const SizedBox(height: 24),
            CupertinoActivityIndicator(color: Fo.sec),
            const SizedBox(height: 16),
            Semantics(liveRegion: true, child: Text(message, textAlign: TextAlign.center, style: Fo.t(17, weight: FontWeight.w600))),
            const SizedBox(height: 4),
            Text('This only takes a moment.', style: Fo.t(15, color: Fo.sec)),
            const Spacer(),
            TextButton(
              onPressed: () => ref.read(supabaseAuthServiceProvider).signOut(),
              child: Text('Sign out', style: Fo.t(15, weight: FontWeight.w600, color: Fo.sec)),
            ),
            const SizedBox(height: 12),
          ]),
        ),
      ),
    );
  }
}
