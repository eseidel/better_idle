import 'package:material_ui/material_ui.dart';

/// A bold "[label]:" heading over [child], as in "Requires:" and "Grants:".
///
/// Every labelled block in the app uses this, so headings look the same
/// everywhere; don't hand-write a bold `Text('Label:')` instead.
class LabeledSection extends StatelessWidget {
  const LabeledSection({
    required this.label,
    required this.child,
    this.crossAxisAlignment = CrossAxisAlignment.start,
    super.key,
  });

  final String label;
  final Widget child;

  /// How the heading and [child] line up; centered cards pass
  /// [CrossAxisAlignment.center].
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: crossAxisAlignment,
      children: [
        Text('$label:', style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        child,
      ],
    );
  }
}

/// One line of a drop or contents list: "3 x [icon] Bones".
class DropRow extends StatelessWidget {
  const DropRow({
    required this.prefix,
    required this.icon,
    required this.name,
    super.key,
  });

  final String prefix;
  final Widget icon;
  final String name;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 8, bottom: 4),
      child: Row(
        children: [
          Text(prefix),
          const SizedBox(width: 4),
          icon,
          const SizedBox(width: 4),
          Expanded(child: Text(name)),
        ],
      ),
    );
  }
}
