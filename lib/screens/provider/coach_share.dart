import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database.dart' as db;
import '../../providers/app_providers.dart';
import '../../widgets/folio/folio.dart';

/// Who a coach's share card is from: the footer and the ask.
class CoachShareInfo {
  const CoachShareInfo({required this.name, required this.role, this.avatarUrl, this.club});

  /// The coach's name, or "Your coach" when the profile isn't there.
  final String name;

  /// "Golf coach · Karen Country Club".
  final String role;
  final String? avatarUrl;
  final String? club;

  static const _unknown = 'Your coach';

  /// First name, for "Book a lesson with Amani"; null when unknown.
  String? get firstName => name == _unknown ? null : name.split(RegExp(r'\s+')).first;
}

/// The signed-in coach, waiting briefly for the profile to load.
Future<CoachShareInfo> loadCoachShareInfo(WidgetRef ref) async {
  db.Provider? coach;
  try {
    coach = await ref.read(currentProviderProvider.future).timeout(const Duration(seconds: 3));
  } catch (_) {
    coach = ref.read(currentProviderProvider).valueOrNull;
  }
  String? club;
  try {
    final courses = jsonDecode(coach?.coursesJson ?? '[]');
    if (courses is List && courses.isNotEmpty) club = '${courses.first}';
  } catch (_) {}
  final name = coach?.name.trim() ?? '';
  return CoachShareInfo(name: name.isEmpty ? CoachShareInfo._unknown : name, role: ['Golf coach', ?club].join(' · '), avatarUrl: coach?.avatarUrl, club: club);
}

/// The ask at the bottom of a coach's card, on the card's colour.
class CoachAskCard extends StatelessWidget {
  const CoachAskCard({super.key, required this.tone, required this.title, required this.line});

  static const height = 76.0;

  final FoTone tone;
  final String title, line;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(gradient: tone.gradient, borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Fo.t(17, weight: FontWeight.w700, color: Colors.white, height: 22 / 17),
          ),
          const SizedBox(height: 2),
          Text(
            line,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Fo.t(15, color: Colors.white.withValues(alpha: .92), height: 20 / 15),
          ),
        ],
      ),
    );
  }
}

/// The small label on the photo, e.g. "Putting drill" or "Clinic".
class CoachShareChip extends StatelessWidget {
  const CoachShareChip({super.key, required this.tone, required this.icon, required this.label});

  final FoTone tone;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 28,
      padding: const EdgeInsets.fromLTRB(4, 0, 12, 0),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .28), borderRadius: BorderRadius.circular(14)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(shape: BoxShape.circle, gradient: tone.gradient),
            child: Icon(icon, size: 12, color: Colors.white),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: Fo.t(13, weight: FontWeight.w600, color: Fo.onPhoto),
          ),
        ],
      ),
    );
  }
}
