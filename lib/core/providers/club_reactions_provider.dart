import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../providers/auth_providers.dart';
import '../config/app_config.dart';
import '../demo/demo_club.dart';
import 'club_feed_provider.dart';

/// What members can react with, in the order the chips and the picker show
/// them. The server accepts only these (club_post_reactions.emoji check).
const clubReactionEmojis = ['👍', '👏', '❤️', '😂', '🎉', '⛳'];

/// Emoji → who reacted with it.
typedef PostReactions = Map<String, Set<String>>;

/// Reactions on the active club's posts (post id → emoji → player ids).
/// Every member of the club sees the same reactions; the server only lets
/// members of the post's club read them, and each person change their own.
final clubReactionsProvider = AsyncNotifierProvider.autoDispose<ClubReactions, Map<String, PostReactions>>(ClubReactions.new);

class ClubReactions extends AutoDisposeAsyncNotifier<Map<String, PostReactions>> {
  String? get me => ref.read(authStateProvider).valueOrNull?.id ?? Supabase.instance.client.auth.currentUser?.id;

  @override
  Future<Map<String, PostReactions>> build() async {
    final posts = await ref.watch(activeClubFeedProvider.future);
    final ids = [for (final p in posts) if (p.postType != 'competition') p.id];
    if (ids.isEmpty) return {};
    if (AppConfig.demoMode && ids.first.startsWith('demo-')) return DemoClub.reactions(me ?? DemoClub.me);

    final rows = await Supabase.instance.client.from('club_post_reactions').select('post_id, user_id, emoji').inFilter('post_id', ids);
    final out = <String, PostReactions>{};
    for (final r in rows) {
      out.putIfAbsent(r['post_id'] as String, () => {}).putIfAbsent(r['emoji'] as String, () => <String>{}).add(r['user_id'] as String);
    }
    return out;
  }

  /// Adds your [emoji] to [postId], or takes it back if it's already there.
  /// The change shows at once; returns false (and undoes it) if the server
  /// refused.
  Future<bool> toggle(String postId, String emoji) async {
    final me = this.me;
    if (me == null) return false;
    final before = state.valueOrNull ?? const <String, PostReactions>{};
    final post = {for (final e in (before[postId] ?? const <String, Set<String>>{}).entries) e.key: {...e.value}};
    final mine = post[emoji]?.contains(me) ?? false;
    if (mine) {
      post[emoji]!.remove(me);
      if (post[emoji]!.isEmpty) post.remove(emoji);
    } else {
      post.putIfAbsent(emoji, () => <String>{}).add(me);
    }
    final next = {...before, postId: post};
    state = AsyncData(next);

    if (AppConfig.demoMode && postId.startsWith('demo-')) {
      DemoClub.saveReactions(next);
      return true;
    }
    try {
      final table = Supabase.instance.client.from('club_post_reactions');
      if (mine) {
        await table.delete().match({'post_id': postId, 'user_id': me, 'emoji': emoji});
      } else {
        await table.upsert({'post_id': postId, 'user_id': me, 'emoji': emoji}, ignoreDuplicates: true);
      }
      return true;
    } catch (_) {
      state = AsyncData(before);
      return false;
    }
  }
}

/// Names for "who reacted", with your own as "You".
Future<Map<String, String>> clubReactorNames(Set<String> ids, {String? me}) async {
  final out = <String, String>{};
  final rest = <String>{};
  for (final id in ids) {
    if (id == me || id == DemoClub.me) {
      out[id] = 'You';
    } else if (AppConfig.demoMode && DemoClub.names[id] != null) {
      out[id] = DemoClub.names[id]!;
    } else {
      rest.add(id);
    }
  }
  if (rest.isNotEmpty) {
    try {
      final rows = await Supabase.instance.client.from('UserPublic').select('id, name').inFilter('id', rest.toList());
      for (final r in rows) {
        out[r['id'] as String] = (r['name'] as String?)?.trim().isNotEmpty == true ? r['name'] as String : 'A member';
      }
    } catch (_) {}
  }
  for (final id in rest) {
    out.putIfAbsent(id, () => 'A member');
  }
  return out;
}
