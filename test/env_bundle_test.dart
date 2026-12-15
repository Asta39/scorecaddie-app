import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `.env` is a Flutter asset (pubspec.yaml), so every key in it ships inside
/// the APK and IPA where anyone can read it. Only values that are public by
/// design may live there. Server secrets go in supabase/functions/.env.
const _publicKeys = {'SUPABASE_URL', 'SUPABASE_ANON_KEY', 'ONESIGNAL_APP_ID'};

void main() {
  test('bundled .env holds only public keys', () {
    final file = File('.env');
    if (!file.existsSync()) return; // CI has no .env; nothing ships.

    final keys = file
        .readAsLinesSync()
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('#') && l.contains('='))
        .map((l) => l.substring(0, l.indexOf('=')).trim());

    expect(keys.where((k) => !_publicKeys.contains(k)), isEmpty,
        reason: 'Move server secrets to supabase/functions/.env');
  });
}
