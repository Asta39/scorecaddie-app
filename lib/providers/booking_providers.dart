import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/config/app_config.dart';
import '../core/database/database.dart' as db;
import 'auth_providers.dart';
import 'database_providers.dart';
import 'reciprocal_providers.dart';

final userBookingsProvider = StreamProvider<List<db.Booking>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value([]);
  return ref.watch(supabaseClientProvider)
      .from('Booking')
      .stream(primaryKey: ['id'])
      .eq('playerId', user.id)
      .order('createdAt', ascending: false)
      .map((list) {
        return list.map((data) => db.Booking(
          id: 0,
          serverId: data['id'],
          playerId: data['playerId'],
          providerId: data['providerId'],
          roundType: data['roundType'] ?? 'EIGHTEEN_HOLES',
          status: data['status'] ?? 'PENDING',
          initiatedVia: data['initiatedVia'] ?? 'CHAT',
          startTime: data['startTime'] != null ? DateTime.tryParse(data['startTime']) : null,
          endTime: data['endTime'] != null ? DateTime.tryParse(data['endTime']) : null,
          durationMinutes: data['durationMinutes'],
          amountPaid: data['amountPaid'] != null ? (data['amountPaid'] is int ? (data['amountPaid'] as int).toDouble() : data['amountPaid']) : null,
          currency: data['currency'] ?? 'KES',
          paymentMethod: data['paymentMethod'],
          createdAt: data['createdAt'] != null ? DateTime.tryParse(data['createdAt']) ?? DateTime.now() : DateTime.now(),
          updatedAt: data['updatedAt'] != null ? DateTime.tryParse(data['updatedAt']) ?? DateTime.now() : DateTime.now(),
        )).toList();
      });
});

final providerBookingsProvider = StreamProvider<List<db.Booking>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value([]);
  return ref.watch(supabaseClientProvider)
      .from('Booking')
      .stream(primaryKey: ['id'])
      .eq('providerId', user.id)
      .order('createdAt', ascending: false)
      .map((list) {
        return list.map((data) => db.Booking(
          id: 0,
          serverId: data['id'],
          playerId: data['playerId'],
          providerId: data['providerId'],
          roundType: data['roundType'] ?? 'EIGHTEEN_HOLES',
          status: data['status'] ?? 'PENDING',
          initiatedVia: data['initiatedVia'] ?? 'CHAT',
          startTime: data['startTime'] != null ? DateTime.tryParse(data['startTime']) : null,
          endTime: data['endTime'] != null ? DateTime.tryParse(data['endTime']) : null,
          durationMinutes: data['durationMinutes'],
          amountPaid: data['amountPaid'] != null ? (data['amountPaid'] is int ? (data['amountPaid'] as int).toDouble() : data['amountPaid']) : null,
          currency: data['currency'] ?? 'KES',
          paymentMethod: data['paymentMethod'],
          createdAt: data['createdAt'] != null ? DateTime.tryParse(data['createdAt']) ?? DateTime.now() : DateTime.now(),
          updatedAt: data['updatedAt'] != null ? DateTime.tryParse(data['updatedAt']) ?? DateTime.now() : DateTime.now(),
        )).toList();
      });
});

final currentBookingProvider = StreamProvider<db.Booking?>((ref) {
  final profile = ref.watch(userProfileProvider).valueOrNull;
  if (profile?.currentBookingId == null) return Stream.value(null);
  
  final database = ref.watch(databaseProvider);
  return database.watchProviderBookings(profile!.uid!).map((list) {
    return list.where((b) => b.serverId == profile.currentBookingId).firstOrNull;
  });
});

final pendingInteractionProvider = StreamProvider.family<db.Interaction?, String>((ref, providerId) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value(null);

  return ref.watch(supabaseClientProvider)
      .from('interactions')
      .stream(primaryKey: ['id'])
      .eq('playerId', user.id)
      .map((list) {
        list = list.where((data) => data['providerId'] == providerId && data['status'] == 'pending').toList();
        if (list.isEmpty) return null;
        final data = list.first;
        return db.Interaction(
          id: data['id'] ?? 0,
          playerId: data['playerId'],
          providerId: data['providerId'],
          type: data['type'],
          status: data['status'] ?? 'pending',
          lastPromptedAt: data['lastPromptedAt'] != null ? DateTime.tryParse(data['lastPromptedAt']) : null,
          timestamp: data['timestamp'] != null ? DateTime.tryParse(data['timestamp']) ?? DateTime.now() : DateTime.now(),
        );
      });
});

final inquiriesProvider = StreamProvider<List<db.Inquiry>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value([]);
  
  return ref.watch(supabaseClientProvider)
      .from('Inquiry')
      .stream(primaryKey: ['id'])
      .eq('providerId', user.id)
      .order('createdAt', ascending: false)
      .map((list) {
        return list.map((data) => db.Inquiry(
          id: 0,
          serverId: data['id'],
          playerId: data['playerId'],
          providerId: data['providerId'],
          initiatedVia: data['initiatedVia'],
          status: data['status'] ?? 'PENDING',
          createdAt: data['createdAt'] != null ? DateTime.tryParse(data['createdAt']) ?? DateTime.now() : DateTime.now(),
        )).toList();
      });
});

/// Someone in a tee-time booking: the golfer who booked, a ScoreCaddie
/// friend, or a guest who isn't on the app.
class TeeTimePlayer {
  const TeeTimePlayer({required this.name, this.userId, this.avatarUrl, this.isGuest = false, this.isYou = false});
  final String name;
  final String? userId;
  final String? avatarUrl;
  final bool isGuest;
  final bool isYou;
}

class CasualTeeTimeBooking {
  final String id;
  final String courseId;
  final String courseName;
  final DateTime bookingDate;
  final String teeTime;
  final String status;
  final String paymentStatus;

  /// Everyone in the group, the booker first. Empty when it couldn't be loaded.
  final List<TeeTimePlayer> players;
  CasualTeeTimeBooking({
    required this.id, required this.courseId, required this.courseName, required this.bookingDate,
    required this.teeTime, required this.status, required this.paymentStatus, this.players = const [],
  });

  bool get isCancelled => status == 'CANCELLED';

  /// When it tees off; tolerates "7:30", "07:30" and "07:30:00".
  DateTime get startsAt {
    final p = teeTime.split(':');
    return DateTime(bookingDate.year, bookingDate.month, bookingDate.day, int.tryParse(p.first) ?? 0, p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0);
  }

  CasualTeeTimeBooking copyWith({String? status}) => CasualTeeTimeBooking(
        id: id, courseId: courseId, courseName: courseName, bookingDate: bookingDate,
        teeTime: teeTime, status: status ?? this.status, paymentStatus: paymentStatus, players: players,
      );
}

/// Demo mode books tee times on this phone only: nothing is written to
/// Supabase, and the live account's own bookings aren't shown or changed.
final demoTeeTimesProvider = StateProvider<List<CasualTeeTimeBooking>>((ref) => const []);

final casualTeeTimeBookingsProvider = FutureProvider.autoDispose<List<CasualTeeTimeBooking>>((ref) async {
  if (AppConfig.demoMode) return ref.watch(demoTeeTimesProvider);
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return [];
  final client = ref.watch(supabaseClientProvider);

  const base = 'id, course_id, booking_date, tee_time, status, payment_status, Course(name)';
  List<dynamic> response;
  try {
    response = await client
        .from('casual_tee_time_bookings')
        .select('$base, casual_tee_time_players(user_id, custom_name, is_guest, created_at, User(name, avatarUrl))')
        .eq('player_id', user.id)
        .order('booking_date', ascending: false)
        .order('tee_time', ascending: false);
  } catch (e) {
    // Without the players if they can't be joined; the booking still shows.
    response = await client
        .from('casual_tee_time_bookings')
        .select(base)
        .eq('player_id', user.id)
        .order('booking_date', ascending: false)
        .order('tee_time', ascending: false);
  }

  return response.map((data) {
    final courseData = data['Course'] as Map<String, dynamic>?;
    final rows = List<Map<String, dynamic>>.from((data['casual_tee_time_players'] as List?) ?? const []);
    rows.sort((a, b) => (a['created_at']?.toString() ?? '').compareTo(b['created_at']?.toString() ?? ''));
    final players = [
      for (final r in rows)
        TeeTimePlayer(
          name: (r['User'] as Map?)?['name']?.toString() ?? r['custom_name']?.toString() ?? 'Guest',
          userId: r['user_id']?.toString(),
          avatarUrl: (r['User'] as Map?)?['avatarUrl']?.toString(),
          isGuest: r['is_guest'] == true,
          isYou: r['user_id']?.toString() == user.id,
        ),
    ]..sort((a, b) => (b.isYou ? 1 : 0) - (a.isYou ? 1 : 0));
    return CasualTeeTimeBooking(
      id: data['id'],
      courseId: data['course_id'],
      courseName: courseData?['name'] ?? 'Unknown Course',
      bookingDate: DateTime.tryParse(data['booking_date']) ?? DateTime.now(),
      teeTime: data['tee_time'],
      status: data['status'] ?? 'CONFIRMED',
      paymentStatus: data['payment_status'] ?? 'PENDING',
      players: players,
    );
  }).toList();
});

/// Cancels one of your bookings (the slot opens for others again), and its
/// reciprocal pass, so the visit no longer counts against the cap.
Future<void> cancelTeeTime(WidgetRef ref, CasualTeeTimeBooking booking) async {
  if (AppConfig.demoMode) {
    final list = ref.read(demoTeeTimesProvider);
    ref.read(demoTeeTimesProvider.notifier).state = [for (final b in list) b.id == booking.id ? b.copyWith(status: 'CANCELLED') : b];
  } else {
    await ref.read(supabaseClientProvider).from('casual_tee_time_bookings').update({'status': 'CANCELLED'}).eq('id', booking.id);
    ref.invalidate(casualTeeTimeBookingsProvider);
  }
  try {
    final repo = ref.read(reciprocalRepositoryProvider);
    final now = DateTime.now();
    for (final p in await repo.myPasses()) {
      if (p.bookingId == booking.id && p.isLive(now)) await repo.cancelPass(p.id);
    }
  } catch (e) {
    debugPrint('Cancel reciprocal pass: $e');
  }
  refreshReciprocal(ref.invalidate);
}
