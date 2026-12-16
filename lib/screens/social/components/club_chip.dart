import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../widgets/folio/folio.dart';
import '../../onboarding/ob_style.dart';

/// The club a page is about, top right: its crest and short name. Tap to
/// switch clubs.
class ClubChip extends StatelessWidget {
  const ClubChip(this.name, {super.key, required this.onTap});
  final String name;
  final VoidCallback onTap;

  String get _short => shortClubName(name);

  @override
  Widget build(BuildContext context) => FoPress(
        onTap: onTap,
        label: '$name. Change club',
        child: Container(
          height: 44,
          padding: const EdgeInsets.only(left: 6, right: 12),
          decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            FoCrest(name, size: 32, radius: 16),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Text(_short, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(15, weight: FontWeight.w600)),
            ),
            const SizedBox(width: 4),
            Icon(LucideIcons.chevronDown, size: 16, color: Fo.sec),
          ]),
        ),
      );
}

/// "Karen Country Club" → "Karen CC".
String shortClubName(String name) {
  final words = name.split(' ');
  if (words.length >= 3 && words.last.toLowerCase() == 'club') {
    return '${words.take(words.length - 2).join(' ')} ${words[words.length - 2][0]}C';
  }
  return name;
}
