import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../providers/auth_providers.dart';
import '../../providers/competition_providers.dart' show competitionsForClubProvider;
import '../config/app_config.dart';
import '../demo/demo_club.dart';

class ClubPost {
  final String id;
  final String title;
  final String content;
  final String postType;
  final String? imageUrl;
  final DateTime createdAt;
  final String authorName;

  ClubPost({
    required this.id,
    required this.title,
    required this.content,
    required this.postType,
    this.imageUrl,
    required this.createdAt,
    required this.authorName,
  });

  factory ClubPost.fromJson(Map<String, dynamic> json) {
    return ClubPost(
      id: json['id'],
      title: json['title'],
      content: json['content'],
      postType: json['post_type'],
      imageUrl: json['image_url'],
      createdAt: DateTime.parse(json['created_at']),
      authorName: (json['author_name'] as String?) ?? json['profiles']?['name'] ?? 'Club office',
    );
  }
}

final clubPostsProvider = FutureProvider.autoDispose.family<List<ClubPost>, String>((ref, clubId) async {
  if (AppConfig.demoMode && clubId == DemoClub.id) return DemoClub.posts();
  final supabase = Supabase.instance.client;
  
  final response = await supabase
      .from('club_posts')
      .select('id, title, content, post_type, image_url, created_at, author_name, profiles:User(name)')
      .eq('club_id', clubId)
      .order('created_at', ascending: false);

  return (response as List).map((post) => ClubPost.fromJson(post)).toList();
});

final aggregatedClubPostsProvider = FutureProvider.autoDispose<List<ClubPost>>((ref) async {
  if (AppConfig.demoMode) return _demoFeed(ref);
  final memberships = await ref.watch(userClubMembershipsProvider.future);
  if (memberships.isEmpty) return [];

  final clubIds = memberships.map((m) => m.clubId).toList();
  // Competitions are keyed on the clubs id, which has no foreign key to
  // "Course" to embed through, so the name comes from the membership.
  final clubNames = {for (final m in memberships) m.clubId: m.clubName};
  final supabase = Supabase.instance.client;
  
  final postsResponse = await supabase
      .from('club_posts')
      .select('id, title, content, post_type, image_url, created_at, author_name, profiles:User(name)')
      .filter('club_id', 'in', clubIds)
      .order('created_at', ascending: false);

  final compsResponse = await supabase
      .from('competitions')
      .select('id, name, description, created_at, poster_url, club_id')
      .filter('club_id', 'in', clubIds)
      .eq('is_template', false)
      .order('created_at', ascending: false);

  final posts = (postsResponse as List).map((post) => ClubPost.fromJson(post)).toList();

  final comps = (compsResponse as List).map((comp) {
    final clubName = clubNames[comp['club_id']] ?? 'Club Admin';
    return ClubPost(
      id: comp['id'],
      title: comp['name'] ?? 'Competition',
      content: comp['description'] ?? 'Join the upcoming competition!',
      postType: 'competition',
      imageUrl: comp['poster_url'],
      createdAt: DateTime.parse(comp['created_at']),
      authorName: clubName,
    );
  }).toList();

  final allPosts = [...posts, ...comps];
  allPosts.sort((a, b) => b.createdAt.compareTo(a.createdAt));

  return allPosts;
});

/// The demo club's news plus its competitions, as the live feed merges them.
Future<List<ClubPost>> _demoFeed(Ref ref) async {
  final comps = await ref.watch(competitionsForClubProvider(DemoClub.id).future);
  return [
    ...DemoClub.posts(),
    for (final c in comps)
      ClubPost(id: c.id, title: c.name, content: c.description ?? '', postType: 'competition', imageUrl: c.posterUrl, createdAt: c.createdAt, authorName: DemoClub.name),
  ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
}

class ClubMember {
  final String id;
  final String playerId;
  final String name;
  final String status;
  final double? handicap;
  final String? avatarUrl;
  final String privacyLevel;

  ClubMember({
    required this.id,
    required this.playerId,
    required this.name,
    required this.status,
    this.handicap,
    this.avatarUrl,
    required this.privacyLevel,
  });

  factory ClubMember.fromJson(Map<String, dynamic> json) {
    return ClubMember(
      id: json['id'],
      playerId: json['player_id'],
      name: json['user_profiles']?['name'] ?? 'Unknown',
      status: json['status'],
      handicap: json['user_profiles']?['handicap']?.toDouble(),
      avatarUrl: json['user_profiles']?['avatar_url'],
      privacyLevel: json['user_profiles']?['privacyLevel'] ?? 'Private',
    );
  }
}

final clubMembersProvider = FutureProvider.autoDispose.family<List<ClubMember>, String>((ref, clubId) async {
  if (AppConfig.demoMode && clubId == DemoClub.id) return DemoClub.members;
  final supabase = Supabase.instance.client;
  
  final response = await supabase
      .from('player_club_memberships')
      .select('id, player_id, status, user_profiles:User!player_club_memberships_player_id_fkey(name, handicap:handicapIndex, avatar_url:avatarUrl, privacyLevel)')
      .eq('club_id', clubId);

  return (response as List).map((m) => ClubMember.fromJson(m)).toList();
});

final aggregatedClubMembersProvider = FutureProvider.autoDispose<List<ClubMember>>((ref) async {
  if (AppConfig.demoMode) return DemoClub.members;
  final memberships = await ref.watch(userClubMembershipsProvider.future);
  if (memberships.isEmpty) return [];

  final clubIds = memberships.map((m) => m.clubId).toList();
  final supabase = Supabase.instance.client;
  
  final response = await supabase
      .from('player_club_memberships')
      .select('id, player_id, status, user_profiles:User!player_club_memberships_player_id_fkey(name, handicap:handicapIndex, avatar_url:avatarUrl, privacyLevel)')
      .filter('club_id', 'in', clubIds);

  return (response as List).map((m) => ClubMember.fromJson(m)).toList();
});

class UserClubMembership {
  final String id;
  final String clubId;
  final String status;
  final bool isHomeClub;
  final String clubName;
  final String? membershipNumber;
  final DateTime? renewalDate;

  /// full, social, junior, guest or honorary.
  final String? membershipType;
  final DateTime? joinedAt;

  UserClubMembership({
    required this.id,
    required this.clubId,
    required this.status,
    required this.isHomeClub,
    required this.clubName,
    this.membershipNumber,
    this.renewalDate,
    this.membershipType,
    this.joinedAt,
  });
}

final userClubMembershipsProvider = FutureProvider.autoDispose<List<UserClubMembership>>((ref) async {
  if (AppConfig.demoMode) return [DemoClub.membership];
  final supabase = Supabase.instance.client;
  final userId = supabase.auth.currentUser?.id;
  if (userId == null) return [];

  // Step 1: Fetch memberships (with new optional columns)
  List membershipResponse;
  try {
    membershipResponse = await supabase
        .from('player_club_memberships')
        .select('id, club_id, status, is_home_club, membership_number, renewal_date, membership_type, joined_at')
        .eq('player_id', userId);
  } catch (_) {
    // Fallback without new columns if migration hasn't run yet
    membershipResponse = await supabase
        .from('player_club_memberships')
        .select('id, club_id, status, is_home_club')
        .eq('player_id', userId);
  }

  if (membershipResponse.isEmpty) return [];

  // Step 2: Fetch club names separately (avoids nested join RLS issues)
  final clubIds = membershipResponse.map((m) => m['club_id'] as String).toList();
  final clubsResponse = await supabase
      .from('clubs')
      .select('id, name')
      .inFilter('id', clubIds);

  final clubsMap = {
    for (var c in (clubsResponse as List)) c['id']: c['name'] as String
  };

  return membershipResponse.map<UserClubMembership>((m) {
    final renewalStr = m['renewal_date'] as String?;
    return UserClubMembership(
      id: m['id'],
      clubId: m['club_id'],
      status: m['status'],
      isHomeClub: m['is_home_club'] ?? false,
      clubName: clubsMap[m['club_id']] ?? 'Unknown Club',
      membershipNumber: m['membership_number'] as String?,
      renewalDate: renewalStr != null ? DateTime.tryParse(renewalStr) : null,
      membershipType: m['membership_type'] as String?,
      joinedAt: DateTime.tryParse('${m['joined_at'] ?? ''}'),
    );
  }).toList();
});

final availableClubsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final supabase = Supabase.instance.client;
  final response = await supabase.from('clubs').select('id, name, location').eq('status', 'active').order('name');
  return [if (AppConfig.demoMode) DemoClub.club, ...List<Map<String, dynamic>>.from(response)];
});

final activeClubIdProvider = StateProvider<String?>((ref) => null);

final activeClubProvider = Provider<UserClubMembership?>((ref) {
  final membershipsAsync = ref.watch(userClubMembershipsProvider);
  final activeId = ref.watch(activeClubIdProvider);
  
  if (membershipsAsync.valueOrNull == null || membershipsAsync.valueOrNull!.isEmpty) return null;
  final memberships = membershipsAsync.valueOrNull!;
  
  if (activeId != null) {
    try {
      return memberships.firstWhere((m) => m.clubId == activeId);
    } catch (_) {}
  }
  
  try {
    return memberships.firstWhere((m) => m.isHomeClub);
  } catch (_) {
    return memberships.first;
  }
});

final activeClubFeedProvider = FutureProvider.autoDispose<List<ClubPost>>((ref) async {
  final activeClub = ref.watch(activeClubProvider);
  if (activeClub == null) return [];
  if (AppConfig.demoMode && activeClub.clubId == DemoClub.id) return _demoFeed(ref);

  final supabase = Supabase.instance.client;
  
  final postsResponse = await supabase
      .from('club_posts')
      .select('id, title, content, post_type, image_url, created_at, author_name, profiles:User(name)')
      .eq('club_id', activeClub.clubId)
      .order('created_at', ascending: false);

  final compsResponse = await supabase
      .from('competitions')
      .select('id, name, description, created_at, poster_url, club_id')
      .eq('club_id', activeClub.clubId)
      .eq('is_template', false)
      .order('created_at', ascending: false);

  final posts = (postsResponse as List).map((post) => ClubPost.fromJson(post)).toList();

  final comps = (compsResponse as List).map((comp) {
    final clubName = activeClub.clubName;
    return ClubPost(
      id: comp['id'],
      title: comp['name'] ?? 'Competition',
      content: comp['description'] ?? 'Join the upcoming competition!',
      postType: 'competition',
      imageUrl: comp['poster_url'],
      createdAt: DateTime.parse(comp['created_at']),
      authorName: clubName,
    );
  }).toList();

  final allPosts = [...posts, ...comps];
  allPosts.sort((a, b) => b.createdAt.compareTo(a.createdAt));

  return allPosts;
});

final activeClubMembersListProvider = FutureProvider.autoDispose<List<ClubMember>>((ref) async {
  final activeClub = ref.watch(activeClubProvider);
  if (activeClub == null) return [];
  if (AppConfig.demoMode && activeClub.clubId == DemoClub.id) return DemoClub.members;

  final supabase = Supabase.instance.client;
  
  final response = await supabase
      .from('player_club_memberships')
      .select('id, player_id, status, user_profiles:User!player_club_memberships_player_id_fkey(name, handicap:handicapIndex, avatar_url:avatarUrl)')
      .eq('club_id', activeClub.clubId);

  return (response as List).map((m) => ClubMember.fromJson(m)).toList();
});

/// The player's home club name for display. The approved home-club
/// membership wins over the profile's own field, which older accounts never
/// filled in (so You said "Not set" while Club showed Nyeri as home).
final homeClubNameProvider = Provider<String?>((ref) {
  final memberships = ref.watch(userClubMembershipsProvider).valueOrNull ?? const <UserClubMembership>[];
  final home = memberships.where((m) => m.isHomeClub && m.status != 'pending').firstOrNull;
  if (home != null && home.clubName.isNotEmpty) return home.clubName;
  final name = ref.watch(userProfileProvider).valueOrNull?.homeCourseName;
  return (name == null || name.isEmpty) ? null : name;
});
