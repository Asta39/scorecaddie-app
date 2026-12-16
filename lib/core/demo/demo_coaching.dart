import 'package:flutter/material.dart';

import 'dart:convert';

import '../database/database.dart' as db;
import '../models/coaching_model.dart';
import '../models/coaching_summary.dart';
import '../services/coaching_service.dart';

/// A coach's world held entirely on the phone, for screenshots and demos.
///
/// Used in place of [CoachingService] when the app is built with
/// `--dart-define=DEMO_MODE=true --dart-define=DEMO_ROLE=coach`. Every
/// public method is overridden, so nothing here reads from or writes to the
/// server. Changes made in the app (a payment recorded, attendance taken, a
/// note) are kept in memory until the app is closed.
///
/// All names below are made up.
class DemoCoachingService extends CoachingService {
  DemoCoachingService(super.supabase, this.coachId) {
    _build();
  }

  final String coachId;

  static const coachName = 'Amani Odhiambo';

  final _sessions = <CoachingSession>[];
  final _enrollments = <Map<String, dynamic>>[]; // session_enrollments rows
  final _attendance = <String, List<SessionAttendance>>{};
  final _notes = <String, List<Map<String, dynamic>>>{};
  final _drills = <Map<String, dynamic>>[];
  final _steps = <String, List<Map<String, dynamic>>>{};
  final _assignments = <Map<String, dynamic>>[];

  /// Demo students: id → profile, as the public profile view returns it.
  static final students = <String, Map<String, dynamic>>{
    for (final s in _studentSeed)
      s.$1: {
        'id': s.$1,
        'name': s.$2,
        'avatarUrl': null,
        'handicapIndex': s.$3,
        'homeCourse': 'Karen Country Club',
        'phone': s.$4,
      },
  };

  static const _bio = 'PGA-qualified coach at Karen Country Club. I teach juniors, beginners and single-figure golfers, with video on every lesson.';

  /// The coach's own provider row (bio, rate, specialities), as the phone
  /// would hold it after onboarding.
  static db.Provider provider(String uid) => db.Provider(
        id: 0,
        userId: uid,
        role: 'coach',
        name: coachName,
        phone: '+254 712 000 100',
        experience: 9,
        coursesJson: jsonEncode(['Karen Country Club']),
        specializationsJson: jsonEncode(['Short game', 'Juniors', 'Beginners']),
        availabilityJson: '{}',
        price: 3500,
        rating: 4.9,
        totalReviews: 38,
        totalBookings: 120,
        totalCalls: 0,
        isAvailable: true,
        profileComplete: true,
        certificatesJson: '[]',
        bio: _bio,
        coachingLocation: 'Karen Country Club',
        hasCertification: true,
        certificationName: 'PGA Professional',
        views: 412,
        streak: 0,
        createdAt: DateTime(2025, 3, 1),
      );

  /// Reviews from demo students.
  static List<db.Review> reviews(String uid) {
    final now = DateTime.now();
    db.Review r(int id, String student, int rating, String comment, int daysAgo) => db.Review(
          id: id,
          providerId: uid,
          playerId: student,
          playerName: students[student]!['name'] as String,
          rating: rating,
          comment: comment,
          createdAt: now.subtract(Duration(days: daysAgo)),
        );
    return [
      r(1, 'demo-student-03', 5, 'Fixed my chipping in two sessions. Clear and patient.', 4),
      r(2, 'demo-student-01', 5, 'The video breakdowns make it click.', 11),
      r(3, 'demo-student-04', 5, 'My daughter loves the junior academy.', 19),
    ];
  }

  /// Demo students' round stats, as the public stats stream returns them.
  static Map<String, dynamic>? statsFor(String id) {
    final p = students[id];
    if (p == null) return null;
    final hcp = (p['handicapIndex'] as num).toDouble();
    final avg = 72 + hcp + 3;
    return {
      'totalRounds': 8 + (id.hashCode.abs() % 30),
      'avgScore': double.parse(avg.toStringAsFixed(1)),
      'bestScore': (avg - 6).round(),
    };
  }

  static const _studentSeed = <(String, String, double, String)>[
    ('demo-student-01', 'Brian Mwangi', 18.4, '+254 712 000 101'),
    ('demo-student-02', 'Achieng Otieno', 24.1, '+254 712 000 102'),
    ('demo-student-03', 'Kevin Kiprop', 12.7, '+254 712 000 103'),
    ('demo-student-04', 'Wanjiru Kamau', 28.0, '+254 712 000 104'),
    ('demo-student-05', 'Daniel Njoroge', 9.6, '+254 712 000 105'),
    ('demo-student-06', 'Faith Wambui', 31.2, '+254 712 000 106'),
    ('demo-student-07', 'Tom Ochieng', 15.3, '+254 712 000 107'),
    ('demo-student-08', 'Grace Muthoni', 22.8, '+254 712 000 108'),
    ('demo-student-09', 'Joseph Kariuki', 6.1, '+254 712 000 109'),
    ('demo-student-10', 'Mercy Chebet', 26.5, '+254 712 000 110'),
    ('demo-student-11', 'Samuel Mutua', 19.9, '+254 712 000 111'),
    ('demo-student-12', 'Lucy Nyambura', 33.4, '+254 712 000 112'),
  ];

  static const _mpesa = PaymentMethod(type: 'till', number: '5123456', name: 'AMANI ODHIAMBO GOLF');
  static const _cash = PaymentMethod(type: 'cash');

  DateTime get _today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  void _build() {
    final t = _today;
    // Monday of this week, so sessions line up with real weekdays.
    final monday = t.subtract(Duration(days: t.weekday - 1));

    CoachingSession session(String id, String name, String description,
            {required int max,
            required double price,
            required int minutes,
            required String location,
            required String area,
            required List<int> days,
            required String start,
            required DateTime from,
            required int weeks,
            required String status,
            String type = 'Group',
            String level = 'All',
            String terms = 'upfront'}) =>
        CoachingSession(
          id: id,
          coachId: coachId,
          name: name,
          description: description,
          maxPlayers: max,
          pricePerSession: price,
          durationMinutes: minutes,
          location: location,
          daysOfWeek: days,
          startTime: start,
          startDate: from,
          endDate: from.add(Duration(days: weeks * 7)),
          status: status,
          paymentTerms: terms,
          weeks: weeks,
          sessionType: type,
          locationArea: area,
          targetSkillLevel: level,
          prerequisites: '',
          cancellationPolicy: '24h notice required',
          createdAt: from.subtract(const Duration(days: 10)),
          paymentMethods: const [_mpesa, _cash],
        );

    _sessions.addAll([
      session('demo-session-junior', 'Junior academy', 'Grip, stance and fun games for ages 8 to 14. Clubs provided.',
          max: 12, price: 2000, minutes: 90, location: 'Karen Country Club', area: 'Driving Range',
          days: const [6], start: '08:00', from: monday.subtract(const Duration(days: 23)), weeks: 8, status: 'active', level: 'Beginner'),
      session('demo-session-short', 'Short game clinic', 'Chipping, pitching and bunker play. Bring a wedge and a putter.',
          max: 6, price: 2500, minutes: 60, location: 'Karen Country Club', area: 'Short Game Area',
          days: const [2, 4], start: '17:30', from: monday.subtract(const Duration(days: 14)), weeks: 4, status: 'full', level: 'Intermediate'),
      session('demo-session-private', 'Private lesson · Brian', 'One-to-one swing work with video.',
          max: 1, price: 3500, minutes: 60, location: 'Karen Country Club', area: 'Driving Range',
          days: const [3], start: '07:00', from: monday.subtract(const Duration(days: 21)), weeks: 6, status: 'active', type: 'Private', terms: 'per_session'),
      session('demo-session-ladies', "Ladies' beginners", 'Your first steps in golf: from the range to your first nine holes.',
          max: 8, price: 1800, minutes: 75, location: 'Karen Country Club', area: 'Driving Range',
          days: const [7], start: '10:00', from: monday.add(const Duration(days: 6)), weeks: 6, status: 'active', level: 'Beginner'),
      session('demo-session-putting', 'Putting lab', 'Read greens, control pace, hole more putts.',
          max: 6, price: 2000, minutes: 60, location: 'Karen Country Club', area: 'Putting Green',
          days: const [5], start: '16:00', from: monday.subtract(const Duration(days: 70)), weeks: 6, status: 'completed', level: 'All'),
    ]);

    // Who is in what, and how they've paid.
    void enrol(String session, String student, String status, double paid, String? method, int daysAgo) {
      _enrollments.add({
        'id': 'demo-enrol-${_enrollments.length + 1}',
        'session_id': session,
        'player_id': student,
        'enrolled_at': t.subtract(Duration(days: daysAgo)).toIso8601String(),
        'amount_paid': paid,
        'payment_status': status,
        'payment_method': method,
        'status': 'active',
      });
    }

    enrol('demo-session-junior', 'demo-student-02', 'fully_paid', 2000, 'MPESA', 24);
    enrol('demo-session-junior', 'demo-student-04', 'fully_paid', 2000, 'MPESA', 24);
    enrol('demo-session-junior', 'demo-student-06', 'partially_paid', 1000, 'CASH', 22);
    enrol('demo-session-junior', 'demo-student-08', 'fully_paid', 2000, 'MPESA', 20);
    enrol('demo-session-junior', 'demo-student-10', 'pending', 0, null, 18);
    enrol('demo-session-junior', 'demo-student-12', 'fully_paid', 2000, 'CASH', 17);
    enrol('demo-session-junior', 'demo-student-11', 'fully_paid', 2000, 'MPESA', 9);
    enrol('demo-session-junior', 'demo-student-07', 'pending', 0, null, 3);
    enrol('demo-session-short', 'demo-student-03', 'fully_paid', 2500, 'MPESA', 15);
    enrol('demo-session-short', 'demo-student-05', 'fully_paid', 2500, 'MPESA', 15);
    enrol('demo-session-short', 'demo-student-07', 'fully_paid', 2500, 'CASH', 14);
    enrol('demo-session-short', 'demo-student-09', 'fully_paid', 2500, 'MPESA', 12);
    enrol('demo-session-short', 'demo-student-11', 'partially_paid', 1500, 'MPESA', 11);
    enrol('demo-session-short', 'demo-student-01', 'fully_paid', 2500, 'MPESA', 10);
    enrol('demo-session-private', 'demo-student-01', 'fully_paid', 3500, 'MPESA', 21);
    enrol('demo-session-ladies', 'demo-student-04', 'pending', 0, null, 2);
    enrol('demo-session-ladies', 'demo-student-06', 'fully_paid', 1800, 'MPESA', 2);
    enrol('demo-session-ladies', 'demo-student-10', 'fully_paid', 1800, 'MPESA', 1);
    enrol('demo-session-ladies', 'demo-student-12', 'pending', 0, null, 1);
    enrol('demo-session-putting', 'demo-student-03', 'fully_paid', 2000, 'MPESA', 72);
    enrol('demo-session-putting', 'demo-student-09', 'fully_paid', 2000, 'CASH', 71);

    // Drills the coach has written.
    void drill(String id, String name, String description, String category, String difficulty, int minutes,
        List<(String, int)> steps) {
      _drills.add({
        'id': id,
        'creator_id': coachId,
        'name': name,
        'description': description,
        'category': category,
        'difficulty': difficulty,
        'duration_minutes': minutes,
        'icon': 'target',
        'is_template': true,
        'drill_steps': [
          {'count': steps.length}
        ],
      });
      _steps[id] = [
        for (var i = 0; i < steps.length; i++)
          {'id': '$id-step-${i + 1}', 'drill_id': id, 'step_order': i, 'instruction': steps[i].$1, 'balls_required': steps[i].$2},
      ];
    }

    drill('demo-drill-gate', 'Gate putting', 'Two tees just wider than the ball. Roll it through without touching either.',
        'Putting', 'Beginner', 15, const [('Set a gate 1 m from the hole', 10), ('Move it back to 2 m', 10), ('Finish with 10 in a row from 1 m', 10)]);
    drill('demo-drill-ladder', 'Wedge ladder', 'Land wedges at 30, 40, 50 and 60 metres, then back down.',
        'Short game', 'Intermediate', 25, const [('30 m: five balls', 5), ('40 m: five balls', 5), ('50 m: five balls', 5), ('60 m: five balls', 5), ('Back down the ladder', 20)]);
    drill('demo-drill-fairway', 'Fairway finder', 'Pick two flags as a fairway. Score a point for each drive that finishes between them.',
        'Driving', 'Intermediate', 20, const [('Ten drives with your stock shape', 10), ('Five with the other shape', 5), ('Five to a narrower target', 5)]);
    drill('demo-drill-bunker', 'Line in the sand', 'Draw a line, hit the line. Teaches where the club enters the sand.',
        'Bunker', 'Beginner', 15, const [('Ten swings with no ball', 0), ('Ten balls off the line', 10), ('Ten to a target', 10)]);

    void assign(String drillId, String student, int daysAgo) {
      final d = _drills.firstWhere((d) => d['id'] == drillId);
      _assignments.add({
        'id': 'demo-assign-${_assignments.length + 1}',
        'drill_id': drillId,
        'player_id': student,
        'coach_id': coachId,
        'status': 'active',
        'assigned_at': t.subtract(Duration(days: daysAgo)).toIso8601String(),
        'drill': d,
        'player': {'id': student, 'name': students[student]?['name'], 'avatarUrl': null},
      });
    }

    assign('demo-drill-gate', 'demo-student-01', 1);
    assign('demo-drill-ladder', 'demo-student-03', 3);
    assign('demo-drill-fairway', 'demo-student-05', 4);
    assign('demo-drill-bunker', 'demo-student-07', 6);
    assign('demo-drill-gate', 'demo-student-11', 8);

    _notes['demo-student-01'] = [
      {'id': 'demo-note-1', 'author_id': coachId, 'body': 'Ball position drifting forward with the driver. Check it at address before every swing.', 'created_at': t.subtract(const Duration(days: 6)).add(const Duration(hours: 8, minutes: 40)).toIso8601String()},
      {'id': 'demo-note-2', 'author_id': coachId, 'body': 'Great contact with the 7 iron today. Keep the tempo drill going at home.', 'created_at': t.subtract(const Duration(days: 13)).add(const Duration(hours: 8, minutes: 15)).toIso8601String()},
    ];
  }

  Map<String, dynamic>? _person(String id) {
    final p = students[id];
    return p == null ? null : {'id': id, 'name': p['name'], 'avatarUrl': p['avatarUrl']};
  }

  CoachingSession? _session(String id) => _sessions.where((s) => s.id == id).firstOrNull;

  CoachingSession _withCount(CoachingSession s) => CoachingSession.fromJson({
        ...s.toJson(),
        'enrollment_count': _enrollments.where((e) => e['session_id'] == s.id).length,
      });

  // ── reads ────────────────────────────────────────────────────────────────

  @override
  Future<List<CoachingSession>> getCoachSessions([String? coachId]) async => [for (final s in _sessions) _withCount(s)];

  @override
  Future<CoachingSession?> getSessionById(String sessionId) async {
    final s = _session(sessionId);
    return s == null ? null : _withCount(s);
  }

  @override
  Future<List<SessionOccurrence>> getSessionOccurrences(String sessionId) async {
    final s = _session(sessionId);
    if (s == null) return [];
    final out = <SessionOccurrence>[];
    final now = DateTime.now();
    final parts = s.startTime.split(':');
    final h = int.tryParse(parts.first) ?? 0, m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    for (var d = s.startDate; !d.isAfter(s.endDate); d = d.add(const Duration(days: 1))) {
      if (!s.daysOfWeek.contains(d.weekday)) continue;
      final start = DateTime(d.year, d.month, d.day, h, m);
      final end = start.add(Duration(minutes: s.durationMinutes));
      final status = s.status == 'completed' || end.isBefore(now)
          ? 'completed'
          : (start.isBefore(now) ? 'in_progress' : 'upcoming');
      String hhmm(DateTime x) => '${x.hour.toString().padLeft(2, '0')}:${x.minute.toString().padLeft(2, '0')}';
      out.add(SessionOccurrence(
        id: '${s.id}-${d.toIso8601String().split('T').first}',
        sessionId: s.id,
        date: DateTime(d.year, d.month, d.day),
        startTime: hhmm(start),
        endTime: hhmm(end),
        durationRecordedMinutes: status == 'completed' ? s.durationMinutes : null,
        status: status,
      ));
    }
    return out;
  }

  @override
  Future<List<SessionEnrollment>> getSessionEnrollments(String sessionId) async => [
        for (final e in _enrollments.where((e) => e['session_id'] == sessionId))
          SessionEnrollment.fromJson({
            ...e,
            'player_name': students[e['player_id']]?['name'],
            'player_avatar': students[e['player_id']]?['avatarUrl'],
          }),
      ];

  @override
  Future<List<Map<String, dynamic>>> getSessionEnrollmentsWithDetails(String sessionId) async => [
        for (final e in _enrollments.where((e) => e['session_id'] == sessionId)) {...e, 'User': _person(e['player_id'] as String)},
      ];

  @override
  Future<List<Map<String, dynamic>>> getSessionRoster(String sessionId) async => [
        for (final e in _enrollments.where((e) => e['session_id'] == sessionId))
          {'player_id': e['player_id'], 'User': _person(e['player_id'] as String)},
      ];

  @override
  Future<List<Map<String, dynamic>>> getCoachEnrollments(String coachId) async => [
        for (final e in _enrollments)
          {
            ...e,
            'coaching_sessions': {'coach_id': this.coachId, 'name': _session(e['session_id'] as String)?.name},
            'profile': _person(e['player_id'] as String),
          },
      ];

  @override
  Future<List<Map<String, dynamic>>> getPlayerEnrollments(String playerId) async => [];

  @override
  Future<Map<String, dynamic>?> getCoachProfile(String coachId) async => _profile();

  Map<String, dynamic> _profile() => {
        'id': coachId,
        'name': coachName,
        'avatarUrl': null,
        'role': 'coach',
        'bio': 'PGA-qualified coach at Karen Country Club. I teach juniors, beginners and single-figure golfers.',
        'experience': 9,
        'price': 3500,
        'hasCertification': true,
        'certificationName': 'PGA Professional',
        'coachingLocation': 'Karen Country Club',
        'specializations': ['Short game', 'Juniors', 'Beginners'],
        'targetAudience': ['Beginners', 'Juniors', 'Intermediate'],
        'rating': 4.9,
        'totalReviews': 38,
        'views': 412,
        'status': 'AVAILABLE',
        'providerStatus': 'AVAILABLE',
      };

  @override
  Stream<Map<String, dynamic>> watchCoachProfile(String coachId) => Stream.value(_profile());

  @override
  Future<Map<String, dynamic>> getCoachProfileStats(String coachId) async {
    final recent = DateTime.now().subtract(const Duration(days: 30));
    return {
      'rating': 4.9,
      'views': 412,
      'students': _enrollments.map((e) => e['player_id']).toSet().length,
      'activity': _enrollments.where((e) => DateTime.parse(e['enrolled_at'] as String).isAfter(recent)).length,
    };
  }

  @override
  Future<Map<String, double>> getCoachRevenueBreakdown(String coachId) async {
    final out = {'CASH': 0.0, 'MPESA': 0.0, 'BANK': 0.0};
    for (final e in _enrollments) {
      final k = (e['payment_method'] as String?)?.toUpperCase();
      if (k != null && out.containsKey(k)) out[k] = out[k]! + (e['amount_paid'] as num).toDouble();
    }
    return out;
  }

  @override
  Future<List<Map<String, dynamic>>> getCoachAssignments(String coachId) async =>
      [..._assignments]..sort((a, b) => (b['assigned_at'] as String).compareTo(a['assigned_at'] as String));

  @override
  Future<List<Map<String, dynamic>>> getAssignedDrills(String playerId) async =>
      [for (final a in _assignments.where((a) => a['player_id'] == playerId)) {...a, 'coach': {'id': coachId, 'name': coachName, 'avatarUrl': null}}];

  @override
  Future<List<Map<String, dynamic>>> getCoachDrillTemplates(String coachId) async => [..._drills];

  @override
  Future<List<Map<String, dynamic>>> getDrillSteps(String drillId) async => [...?_steps[drillId]];

  @override
  Future<List<SessionAttendance>> getAttendanceForOccurrence(String occurrenceId) async {
    final saved = _attendance[occurrenceId];
    if (saved != null) return saved;
    // Past sessions have attendance taken: everyone came but one.
    final sessionId = _sessions.map((s) => s.id).firstWhere((id) => occurrenceId.startsWith('$id-'), orElse: () => '');
    final occurrences = await getSessionOccurrences(sessionId);
    final occ = occurrences.where((o) => o.id == occurrenceId).firstOrNull;
    if (occ == null || occ.status != 'completed') return [];
    final players = _enrollments.where((e) => e['session_id'] == sessionId).map((e) => e['player_id'] as String).toList();
    return [
      for (var i = 0; i < players.length; i++)
        SessionAttendance(id: '$occurrenceId-$i', occurrenceId: occurrenceId, playerId: players[i], isPresent: i != players.length - 1, createdAt: occ.date),
    ];
  }

  @override
  Future<PlayerCoachingSummary> getPlayerCoachingSummary(String playerId) async => PlayerCoachingSummary.empty();

  @override
  Stream<PlayerCoachingSummary> watchPlayerCoachingSummary(String playerId) => Stream.value(PlayerCoachingSummary.empty());

  @override
  Future<List<Map<String, dynamic>>> getNotes({required String coachId, required String playerId}) async => [...?_notes[playerId]];

  // ── writes: kept in memory, never sent ───────────────────────────────────

  @override
  Future<void> createSession({
    required String name,
    required String description,
    required int maxPlayers,
    required double price,
    required int durationMinutes,
    required String location,
    required Set<int> daysOfWeek,
    required TimeOfDay startTime,
    required int weeks,
    required String paymentTerms,
    required DateTime startDate,
    String sessionType = 'Group',
    String locationArea = 'Driving Range',
    String targetSkillLevel = 'All',
    String prerequisites = '',
    String cancellationPolicy = '24h notice required',
    List<PaymentMethod> paymentMethods = const [],
  }) async {
    _sessions.add(CoachingSession(
      id: 'demo-session-new-${_sessions.length + 1}',
      coachId: coachId,
      name: name,
      description: description,
      maxPlayers: maxPlayers,
      pricePerSession: price,
      durationMinutes: durationMinutes,
      location: location,
      daysOfWeek: daysOfWeek.toList()..sort(),
      startTime: '${startTime.hour.toString().padLeft(2, '0')}:${startTime.minute.toString().padLeft(2, '0')}',
      startDate: startDate,
      endDate: startDate.add(Duration(days: weeks * 7)),
      status: 'active',
      paymentTerms: paymentTerms,
      weeks: weeks,
      sessionType: sessionType,
      locationArea: locationArea,
      targetSkillLevel: targetSkillLevel,
      prerequisites: prerequisites,
      cancellationPolicy: cancellationPolicy,
      createdAt: DateTime.now(),
      paymentMethods: paymentMethods,
    ));
  }

  @override
  Future<void> updateSession({
    required String sessionId,
    required String name,
    required String description,
    required int maxPlayers,
    required double price,
    required int durationMinutes,
    required String location,
    required Set<int> daysOfWeek,
    required TimeOfDay startTime,
    required int weeks,
    required String paymentTerms,
    required DateTime startDate,
    String sessionType = 'Group',
    String locationArea = 'Driving Range',
    String targetSkillLevel = 'All',
    String prerequisites = '',
    String cancellationPolicy = '24h notice required',
    List<PaymentMethod> paymentMethods = const [],
  }) async {
    final i = _sessions.indexWhere((s) => s.id == sessionId);
    if (i < 0) return;
    final old = _sessions[i];
    _sessions[i] = CoachingSession.fromJson({
      ...old.toJson(),
      'name': name,
      'description': description,
      'max_players': maxPlayers,
      'price_per_session': price,
      'duration_minutes': durationMinutes,
      'location': location,
      'days_of_week': daysOfWeek.toList()..sort(),
      'start_time': '${startTime.hour.toString().padLeft(2, '0')}:${startTime.minute.toString().padLeft(2, '0')}',
      'weeks': weeks,
      'payment_terms': paymentTerms,
      'start_date': startDate.toIso8601String().split('T').first,
      'end_date': startDate.add(Duration(days: weeks * 7)).toIso8601String().split('T').first,
      'session_type': sessionType,
      'location_area': locationArea,
      'target_skill_level': targetSkillLevel,
      'prerequisites': prerequisites,
      'cancellation_policy': cancellationPolicy,
      'payment_methods': [for (final m in paymentMethods) m.toJson()],
    });
  }

  @override
  Future<void> setPaymentMethods(String sessionId, List<PaymentMethod> methods) async {}

  @override
  Future<void> cancelSession(String sessionId) async {
    final i = _sessions.indexWhere((s) => s.id == sessionId);
    if (i >= 0) _sessions[i] = CoachingSession.fromJson({..._sessions[i].toJson(), 'status': 'cancelled'});
  }

  @override
  Future<void> recordPayment({
    required String enrollmentId,
    required double amount,
    required String method,
    String? sessionId,
    String? playerId,
    String? reference,
    String? message,
  }) async {
    final e = _enrollments.where((e) => e['id'] == enrollmentId).firstOrNull;
    if (e == null) return;
    final price = _session(e['session_id'] as String)?.pricePerSession ?? 0;
    final paid = (e['amount_paid'] as num).toDouble() + amount;
    e['amount_paid'] = paid;
    e['payment_method'] = method.toUpperCase();
    e['payment_status'] = paid >= price ? 'fully_paid' : 'partially_paid';
  }

  @override
  Future<void> updateOccurrenceStatus(String occurrenceId, String status) async {}

  @override
  Future<void> enrollInSession(String sessionId) async {}

  @override
  Future<String> createDrillTemplate({
    required String name,
    required String description,
    required String category,
    required String difficulty,
    required int durationMinutes,
    required List<Map<String, dynamic>> steps,
    String icon = 'target',
  }) async {
    final id = 'demo-drill-new-${_drills.length + 1}';
    _drills.add({
      'id': id,
      'creator_id': coachId,
      'name': name,
      'description': description,
      'category': category,
      'difficulty': difficulty,
      'duration_minutes': durationMinutes,
      'icon': icon,
      'is_template': true,
      'drill_steps': [
        {'count': steps.length}
      ],
    });
    _steps[id] = [
      for (var i = 0; i < steps.length; i++) _step(id, i, steps[i]),
    ];
    return id;
  }

  @override
  Future<void> updateDrillTemplate({
    required String drillId,
    required String name,
    required String description,
    required String category,
    required String difficulty,
    required int durationMinutes,
    required List<Map<String, dynamic>> steps,
    String icon = 'target',
  }) async {
    final d = _drills.where((d) => d['id'] == drillId).firstOrNull;
    if (d == null) return;
    d.addAll({
      'name': name,
      'description': description,
      'category': category,
      'difficulty': difficulty,
      'duration_minutes': durationMinutes,
      'icon': icon,
      'drill_steps': [
        {'count': steps.length}
      ],
    });
    _steps[drillId] = [
      for (var i = 0; i < steps.length; i++) _step(drillId, i, steps[i]),
    ];
  }

  /// A step as the drill_steps table stores it; the builder sends 'balls'.
  Map<String, dynamic> _step(String drillId, int i, Map<String, dynamic> step) => {
        'id': '$drillId-step-${i + 1}',
        'drill_id': drillId,
        'step_order': i,
        'instruction': step['instruction'],
        'balls_required': step['balls'] ?? 10,
      };

  @override
  Future<void> assignDrillToPlayer({required String drillId, required String playerId, String? notes}) async {
    final d = _drills.where((d) => d['id'] == drillId).firstOrNull;
    if (d == null) return;
    _assignments.add({
      'id': 'demo-assign-${_assignments.length + 1}',
      'drill_id': drillId,
      'player_id': playerId,
      'coach_id': coachId,
      'status': 'active',
      'assigned_at': DateTime.now().toIso8601String(),
      'drill': d,
      'player': _person(playerId),
    });
  }

  @override
  Future<void> saveAttendance({required String occurrenceId, required List<Map<String, dynamic>> attendanceData}) async {
    _attendance[occurrenceId] = [
      for (final a in attendanceData)
        SessionAttendance(
          id: '$occurrenceId-${a['player_id']}',
          occurrenceId: occurrenceId,
          playerId: a['player_id'] as String,
          isPresent: a['is_present'] as bool,
          createdAt: DateTime.now(),
        ),
    ];
  }

  @override
  Future<void> addNote({required String coachId, required String playerId, required String body}) async {
    (_notes[playerId] ??= []).insert(0, {
      'id': 'demo-note-${DateTime.now().microsecondsSinceEpoch}',
      'author_id': coachId,
      'body': body,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<void> deleteNote(String id) async {
    for (final list in _notes.values) {
      list.removeWhere((n) => n['id'] == id);
    }
  }
}

