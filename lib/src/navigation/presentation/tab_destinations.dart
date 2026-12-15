import 'package:material_ui/material_ui.dart';

/// Shared tab destinations across all adaptive navigation variants.
const List<NavigationDestination> kTabDestinations = [
  NavigationDestination(
    icon: Icon(Icons.home_outlined),
    selectedIcon: Icon(Icons.home),
    label: 'Inicio',
  ),
  NavigationDestination(
    icon: Icon(Icons.swap_horiz),
    selectedIcon: Icon(Icons.swap_horiz),
    label: 'Movimientos',
  ),
  NavigationDestination(
    icon: Icon(Icons.savings_outlined),
    selectedIcon: Icon(Icons.savings),
    label: 'Metas',
  ),
  NavigationDestination(
    icon: Icon(Icons.bar_chart_outlined),
    selectedIcon: Icon(Icons.bar_chart),
    label: 'Reportes',
  ),
  NavigationDestination(
    icon: Icon(Icons.person_outline),
    selectedIcon: Icon(Icons.person),
    label: 'Perfil',
  ),
];

// ── Bottom Navigation Bar (compact <600) ───────────────────────────────────

class MainShellTabBar extends StatelessWidget {
  const MainShellTabBar({
    required this.selectedIndex,
    required this.onDestinationSelected,
    super.key,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) => NavigationBar(
    selectedIndex: selectedIndex,
    onDestinationSelected: onDestinationSelected,
    destinations: kTabDestinations,
  );
}

// ── Navigation Rail (medium 600–840) ────────────────────────────────────────

class MainShellTabRail extends StatelessWidget {
  const MainShellTabRail({
    required this.selectedIndex,
    required this.onDestinationSelected,
    super.key,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) => NavigationRail(
    selectedIndex: selectedIndex,
    onDestinationSelected: onDestinationSelected,
    labelType: NavigationRailLabelType.all,
    destinations: kTabDestinations.map((dest) {
      return NavigationRailDestination(
        icon: dest.icon,
        selectedIcon: dest.selectedIcon,
        label: Text(dest.label),
      );
    }).toList(),
  );
}

// ── Navigation Drawer (expanded ≥840) ───────────────────────────────────────

class MainShellTabDrawer extends StatelessWidget {
  const MainShellTabDrawer({
    required this.selectedIndex,
    required this.onDestinationSelected,
    super.key,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) => NavigationDrawer(
    selectedIndex: selectedIndex,
    onDestinationSelected: onDestinationSelected,
    children: kTabDestinations.map((dest) {
      return NavigationDrawerDestination(
        icon: dest.icon,
        selectedIcon: dest.selectedIcon,
        label: Text(dest.label),
      );
    }).toList(),
  );
}
