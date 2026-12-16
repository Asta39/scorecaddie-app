import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class AppConfig {
  AppConfig._();

  static final String supabaseUrl = dotenv.get('SUPABASE_URL', fallback: 'https://placeholder.supabase.co');
  static final String supabaseAnonKey = dotenv.get('SUPABASE_ANON_KEY', fallback: 'placeholder_key');
  // Gemini (supabase/functions/ai-generate) and Daniel's Groq/ElevenLabs
  // calls (supabase/functions/voice-coach) run server-side. Never add
  // third-party API keys here: everything in .env ships inside the APK.

  static const bool isDebug = true;

  /// Demo mode, for screenshots and mockups: fills the local database with
  /// sample rounds, practice and a bag for whoever signs in, and stops every
  /// push to Supabase so none of it (or the handicap and stats derived from
  /// it) reaches the live account. Opt in at build time with
  /// `--dart-define=DEMO_MODE=true`; release builds ignore it.
  static const bool demoMode = !kReleaseMode && bool.fromEnvironment('DEMO_MODE');

  /// In demo mode, show the app as this role without changing the account.
  /// `--dart-define=DEMO_ROLE=coach` turns the signed-in account into a
  /// made-up coach on this phone only: coach tabs, and sessions, students,
  /// drills and money from local demo data. `DEMO_ROLE=player` shows a
  /// made-up, fully set-up player over the seeded rounds. Nothing is
  /// written to the server.
  static const String demoRole = demoMode ? String.fromEnvironment('DEMO_ROLE') : '';

  static bool get demoCoach => demoRole == 'coach';

  /// Follow the phone's dark appearance. Off until every screen has been
  /// checked in dark (Home and You are done); turn on with
  /// `--dart-define=DARK_MODE=true`.
  static const bool darkMode = bool.fromEnvironment('DARK_MODE');
}
