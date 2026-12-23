import 'package:bluebubbles/helpers/ui/reaction_helpers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/svg.dart';

/// One of the six named tapbacks, filled top to bottom with its iMessage colours.
class TapbackIcon extends StatelessWidget {
  const TapbackIcon(this.type, {super.key});
  final String type;

  static String asset(String type) => 'assets/reactions/$type.svg';

  /// Moves each icon, by a share of its size, halfway from where its edges are centered to where its weight is, so they
  /// look centered: a thumbs up is heavier at the bottom, the rest at the top.
  static const _centering = {
    ReactionTypes.LOVE: Offset(0, 0.035),
    ReactionTypes.LIKE: Offset(0, -0.042),
    ReactionTypes.DISLIKE: Offset(0, 0.053),
    ReactionTypes.LAUGH: Offset(0, 0.012),
    // Also drawn right of center
    ReactionTypes.EMPHASIZE: Offset(-0.047, 0.053),
    ReactionTypes.QUESTION: Offset(-0.006, 0.045),
  };

  @override
  Widget build(BuildContext context) =>
      FractionalTranslation(translation: _centering[type] ?? Offset.zero, child: SvgPicture.asset(asset(type)));
}
