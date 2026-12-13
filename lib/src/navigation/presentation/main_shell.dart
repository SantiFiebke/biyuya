import 'dart:async';

import 'package:biyuya/src/core/presentation/widgets/offline_banner.dart';
import 'package:biyuya/src/navigation/presentation/tab_destinations.dart'
    as nav_tabs;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Shell wrapping the app's [StatefulNavigationShell] with adaptive navigation.
///
/// * Compact  (<600): bottom tab bar
/// * Medium   (600–840): left rail
/// * Expanded (≥840):  left drawer
class MainShell extends StatelessWidget {
  const MainShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isCompact = width < 600;
    final isMedium = width >= 600 && width < 840;

    // Shared intent handler for all nav variants.
    void navigate(int index) {
      unawaited(HapticFeedback.selectionClick());
      navigationShell.goBranch(
        index,
        initialLocation: index == navigationShell.currentIndex,
      );
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const OfflineBanner(),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isMedium || !isCompact)
                    Padding(
                      padding: EdgeInsets.only(
                        top: MediaQuery.paddingOf(context).top,
                        bottom: isMedium ? 16 : 0,
                      ),
                      child: _NavVariant(
                        isMedium: isMedium,
                        selectedIndex: navigationShell.currentIndex,
                        onNavigate: navigate,
                      ),
                    )
                  else
                    const SizedBox.shrink(),
                  Expanded(child: navigationShell),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: isCompact
          ? nav_tabs.MainShellTabBar(
              selectedIndex: navigationShell.currentIndex,
              onDestinationSelected: navigate,
            )
          : null,
    );
  }
}

class _NavVariant extends StatelessWidget {
  const _NavVariant({
    required this.isMedium,
    required this.selectedIndex,
    required this.onNavigate,
  });

  final bool isMedium;
  final int selectedIndex;
  final ValueChanged<int> onNavigate;

  @override
  Widget build(BuildContext context) => isMedium
      ? nav_tabs.MainShellTabRail(
          selectedIndex: selectedIndex,
          onDestinationSelected: onNavigate,
        )
      : nav_tabs.MainShellTabDrawer(
          selectedIndex: selectedIndex,
          onDestinationSelected: onNavigate,
        );
}
