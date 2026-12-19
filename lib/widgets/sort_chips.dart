/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/gokadzev/Musify
 */

import 'package:material_ui/material_ui.dart';
import 'package:musify/theme/app_typography.dart';
import 'package:musify/theme/liquid_glass.dart';

typedef SortTypeToStringConverter<T> = String Function(T type);
typedef OnSortTypeSelected<T> = void Function(T type);

class SortChips<T extends Enum> extends StatelessWidget {
  const SortChips({
    required this.currentSortType,
    required this.sortTypes,
    required this.sortTypeToString,
    required this.onSelected,
    super.key,
  });

  final T currentSortType;
  final List<T> sortTypes;
  final SortTypeToStringConverter<T> sortTypeToString;
  final OnSortTypeSelected<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    // One fixed row, never scrollable (v5.3.0): every sort option stays
    // visible. Chips share the width proportionally to their label length
    // (plus a fixed allowance for chip padding), so long labels get more
    // room than short ones; the FittedBox is the backstop that scales a
    // label down instead of overflowing on narrow screens (360dp).
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        spacing: 6,
        children: sortTypes.map((type) {
          final isSelected = currentSortType == type;
          final label = sortTypeToString(type);
          return Expanded(
            flex: label.length * 10 + 28,
            child: FilterChip(
              selected: isSelected,
              showCheckmark: false,
              // Center: the chip is stretched to its Expanded width, but
              // its label row would otherwise pack the text to the left.
              label: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontWeight: isSelected
                          ? FontWeight.w700
                          : FontWeight.w600,
                      fontSize: AppType.sizeBodySmall,
                      // Black on the bright accent green stays readable in
                      // both themes; the filled chip marks the active sort.
                      color: isSelected
                          ? Colors.black
                          : colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              backgroundColor: colorScheme.surfaceContainerHigh,
              selectedColor: accentGreen,
              side: BorderSide.none,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              // Tap-Ziel mind. 48dp hoch: mehr Vertikal-Padding,
              // keine compact-Density, padded Tap-Target statt
              // shrinkWrap (vorher nur ca. 31dp hoch).
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
              visualDensity: VisualDensity.standard,
              materialTapTargetSize: MaterialTapTargetSize.padded,
              onSelected: (_) {
                if (currentSortType == type) return;
                onSelected(type);
              },
            ),
          );
        }).toList(),
      ),
    );
  }
}
