import 'package:material_ui/material_ui.dart';

import 'spring_menu.dart';

/// One choice in a [SortMenuButton] menu.
class SortOption<T> {
  const SortOption({required this.value, required this.label});

  final T value;
  final String label;
}

/// The 38×38 glass sort button that sits at the right end of a search row.
/// Opens the same glass menu as row actions, single-choice: the active option
/// carries a check and accent text.
class SortMenuButton<T> extends StatelessWidget {
  const SortMenuButton({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final T value;
  final List<SortOption<T>> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return SpringMenuButton(
      tooltip: '排序',
      icon: Icons.swap_vert_rounded,
      buttonSize: 38,
      items: [
        for (final option in options)
          SpringMenuItem(
            label: option.label,
            selected: option.value == value,
            onTap: () => onChanged(option.value),
          ),
      ],
    );
  }
}
