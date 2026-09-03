import 'package:flutter/material.dart';

import 'package:control_core/control_core.dart';


import '../theme/leon_theme.dart';

/// Horizontal branch picker for the owner: "All branches" plus one chip per
/// branch that has synced. Hidden for single-branch businesses. Sets the
/// shared [CloudApi.branchFilter] and calls [onChanged] to reload the screen.
class BranchSelector extends StatefulWidget {
  final VoidCallback onChanged;
  const BranchSelector({super.key, required this.onChanged});

  @override
  State<BranchSelector> createState() => _BranchSelectorState();
}

class _BranchSelectorState extends State<BranchSelector> {
  List<({String id, String name})> _branches = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final b = await CloudApi.instance.branches();
      if (mounted) setState(() => _branches = b);
    } catch (_) {
      // Ignore — the screen itself surfaces connection errors.
    }
  }

  @override
  Widget build(BuildContext context) {
    // One (or no) branch: nothing to choose between.
    if (_branches.length < 2) return const SizedBox.shrink();
    final options = <({String? id, String name})>[
      (id: null, name: 'All branches'),
      for (final b in _branches) (id: b.id, name: b.name),
    ];
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: options.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final o = options[i];
          final selected = CloudApi.branchFilter == o.id;
          return ChoiceChip(
            label: Text(o.name),
            selected: selected,
            showCheckmark: false,
            labelStyle: LeonTypography.mono(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : LeonColors.accent),
            selectedColor: LeonColors.accent,
            onSelected: (_) {
              CloudApi.branchFilter = o.id;
              setState(() {});
              widget.onChanged();
            },
          );
        },
      ),
    );
  }
}
