import 'package:material_ui/material_ui.dart';

import '../models/lane_guide.dart';

// Valores de bitmask según la documentación de Valhalla (turn_lanes).
const _through = 2;
const _sharpLeft = 4;
const _left = 8;
const _slightLeft = 16;
const _slightRight = 32;
const _right = 64;
const _sharpRight = 128;
const _reverse = 256;

const _directionIcons = <int, IconData>{
  _sharpLeft: Icons.turn_sharp_left_rounded,
  _left: Icons.turn_left_rounded,
  _slightLeft: Icons.turn_slight_left_rounded,
  _through: Icons.straight_rounded,
  _slightRight: Icons.turn_slight_right_rounded,
  _right: Icons.turn_right_rounded,
  _sharpRight: Icons.turn_sharp_right_rounded,
  _reverse: Icons.u_turn_left_rounded,
};

/// Antes de un cruce con varios carriles, muestra cuál(es) tomar —
/// usando el tag `turn:lanes` de OpenStreetMap (vía Valhalla). El carril
/// recomendado se resalta; los demás se ven apagados.
class LaneGuideBar extends StatelessWidget {
  const LaneGuideBar({super.key, required this.lanes});

  final List<LaneGuide> lanes;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: .center,
      children: [
        for (final lane in lanes)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: (lane.active ?? 0) != 0
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: .min,
                children: [
                  for (final entry in _directionIcons.entries)
                    if (lane.directions & entry.key != 0)
                      Icon(
                        entry.value,
                        size: 22,
                        color: (lane.active ?? 0) != 0
                            ? colorScheme.primary
                            : ((lane.valid ?? 0) != 0
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.5)),
                      ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
