import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import 'motion.dart';

// Skeletons: grey shapes where a list or a number is about to be, so a page has its layout from the first frame and
// the data settles into it, instead of a spinner and then a jump. They breathe gently while they wait; with reduce
// motion on they stand still. Screen readers hear one "Loading" for the whole skeleton.

/// Breathes [child] (a tree of [Bone]s) while its data loads.
class Skeleton extends StatefulWidget {
  const Skeleton({required this.child, super.key});

  final Widget child;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final Animation<double> _opacity = Tween<double>(begin: 1, end: 0.45).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading'.tr,
    liveRegion: true,
    child: ExcludeSemantics(
      child: FadeTransition(opacity: _opacity, child: widget.child),
    ),
  );
}

/// One grey shape of a skeleton: a line of text, an avatar or a number.
class Bone extends StatelessWidget {
  const Bone({this.width, this.height = 14, this.radius = 8, super.key});

  /// A round bone, the size of a [CircleAvatar].
  const Bone.circle({double size = 40, super.key}) : width = size, height = size, radius = size / 2;

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(radius)),
  );
}

/// The skeleton of a list row: an avatar, a title and a subtitle, like the [ListTile]s it stands in for.
class BoneTile extends StatelessWidget {
  const BoneTile({this.avatar = true, this.trailing = false, super.key});

  final bool avatar;
  final bool trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 14),
    child: Row(
      children: [
        if (avatar) ...[const Bone.circle(), const SizedBox(width: 16)],
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FractionallySizedBox(widthFactor: 0.55, child: Bone()),
              SizedBox(height: 8),
              FractionallySizedBox(widthFactor: 0.35, child: Bone(height: 10)),
            ],
          ),
        ),
        if (trailing) ...[const SizedBox(width: 16), const Bone(width: 64, height: 22, radius: 11)],
      ],
    ),
  );
}
