import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Default icon choices offered when creating or editing a category or a goal.
const presetIconChoices = <IconData>[
  Icons.shopping_cart, // supermercado
  Icons.shopping_bag, // compras
  Icons.restaurant, // salidas / delivery
  Icons.directions_bus, // transporte
  Icons.directions_car, // auto
  Icons.local_gas_station, // combustible
  Icons.home, // casa
  Icons.build, // arreglos / reparaciones
  Icons.medical_services, // salud
  Icons.school, // educación
  Icons.fitness_center, // gym
  Icons.spa, // cuidado personal
  Icons.pets, // mascotas
  Icons.child_friendly, // bebé
  Icons.volunteer_activism, // ayudas
  Icons.card_giftcard, // regalos
  Icons.checkroom, // ropa / calzado
  Icons.credit_card, // tarjetas / préstamos
  Icons.receipt_long, // servicios
  Icons.bolt, // servicios (utilities)
  Icons.phone_android, // telefonía
  Icons.wifi, // internet
  Icons.music_note, // ocio
  Icons.sports_esports, // juegos
  Icons.movie, // entretenimiento
  Icons.flight, // viajes
  Icons.savings, // ahorro
  Icons.work, // trabajo
  Icons.category, // otros
];

/// Paged grid of selectable icons (2 filas × 4 columnas por página).
///
/// Dumb widget: icons, selection and the callback come from the caller.
/// A `selectedIcon` outside [icons] is appended so it stays visible.
class IconPickerGrid extends StatefulWidget {
  const new({
    required this.selectedIcon,
    required this.onIconSelected,
    this.icons,
    super.key,
  });

  final IconData? selectedIcon;
  final ValueChanged<IconData?> onIconSelected;

  /// Choices to show. Defaults to [presetIconChoices].
  final List<IconData>? icons;

  @override
  State<IconPickerGrid> createState() => _IconPickerGridState();
}

class _IconPickerGridState extends State<IconPickerGrid> {
  static const int _perPage = 8; // 2 filas × 4 columnas
  static const double _spacing = 8;
  static const double _minTarget = 48;

  late final PageController _pageController;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    final selected = widget.selectedIcon;
    final index = selected == null ? -1 : _icons.indexOf(selected);
    _page = index >= 0 ? index ~/ _perPage : 0;
    _pageController = PageController(initialPage: _page);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  List<IconData> get _icons {
    final base = widget.icons ?? presetIconChoices;
    final selected = widget.selectedIcon;
    return <IconData>[
      ...base,
      if (selected != null && !base.contains(selected)) selected,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final icons = _icons;
    final pages = (icons.length / _perPage).ceil();
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            // shortcut: la grilla mantiene 4 columnas; en anchos <200dp la celda
            // queda más angosta que 48dp (alto sí se fuerza a ≥48).
            final tile = math.max(
              (constraints.maxWidth - 3 * _spacing) / 4,
              _minTarget,
            );
            final pageHeight = tile * 2 + _spacing;
            return SizedBox(
              height: pageHeight,
              child: PageView.builder(
                controller: _pageController,
                itemCount: pages,
                onPageChanged: (page) => setState(() => _page = page),
                itemBuilder: (context, page) {
                  final start = page * _perPage;
                  final end = (start + _perPage).clamp(0, icons.length);
                  final pageIcons = icons.sublist(start, end);
                  return GridView.builder(
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4,
                      mainAxisExtent: tile,
                      mainAxisSpacing: _spacing,
                      crossAxisSpacing: _spacing,
                    ),
                    itemCount: pageIcons.length,
                    itemBuilder: (context, index) {
                      final icon = pageIcons[index];
                      final isSelected = widget.selectedIcon == icon;
                      return _IconTile(
                        icon: icon,
                        position: start + index + 1,
                        isSelected: isSelected,
                        onTap: () =>
                            widget.onIconSelected(isSelected ? null : icon),
                      );
                    },
                  );
                },
              ),
            );
          },
        ),
        if (pages > 1)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(pages, (i) {
                final active = i == _page;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: active ? 10 : 8,
                  height: active ? 10 : 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: active
                        ? colorScheme.primary
                        : colorScheme.outlineVariant,
                  ),
                );
              }),
            ),
          ),
      ],
    );
  }
}

class _IconTile extends StatelessWidget {
  const new({
    required this.icon,
    required this.position,
    required this.isSelected,
    required this.onTap,
  });

  final IconData icon;
  final int position;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: isSelected,
      label: 'Ícono $position',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            decoration: BoxDecoration(
              color: isSelected
                  ? colorScheme.primaryContainer
                  : colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
              border: isSelected
                  ? Border.all(color: colorScheme.primary, width: 2)
                  : null,
            ),
            child: Icon(
              icon,
              color: isSelected
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
