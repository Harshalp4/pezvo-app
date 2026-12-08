import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/widgets/pezvo_ui.dart';

class FacilityShellScreen extends StatelessWidget {
  final StatefulNavigationShell navigationShell;

  const FacilityShellScreen({super.key, required this.navigationShell});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: PezvoTokens.surface,
          border: Border(top: BorderSide(color: PezvoTokens.border)),
        ),
        child: SafeArea(
          top: false,
          child: Align(
            alignment: Alignment.center,
            heightFactor: 1.0,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                  maxWidth: PezvoBreakpoints.bodyMaxWidth(context)),
              child: NavigationBarTheme(
                data: NavigationBarThemeData(
                  height: 68,
                  backgroundColor: PezvoTokens.surface,
                  surfaceTintColor: Colors.transparent,
                  elevation: 0,
                  // Selected tab: teal icon on a light-teal pill indicator,
                  // teal bold label — clearly visible on white.
                  indicatorColor: PezvoTokens.primary.withValues(alpha: .12),
                  indicatorShape: const StadiumBorder(),
                  labelBehavior:
                      NavigationDestinationLabelBehavior.alwaysShow,
                  iconTheme: WidgetStateProperty.resolveWith(
                    (states) => IconThemeData(
                      size: 24,
                      color: states.contains(WidgetState.selected)
                          ? PezvoTokens.primary
                          : PezvoTokens.textSecondary,
                    ),
                  ),
                  labelTextStyle: WidgetStateProperty.resolveWith(
                    (states) {
                      final selected = states.contains(WidgetState.selected);
                      return TextStyle(
                        fontSize: 13,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected
                            ? PezvoTokens.primary
                            : PezvoTokens.textSecondary,
                      );
                    },
                  ),
                ),
                child: NavigationBar(
                  selectedIndex: navigationShell.currentIndex,
                  onDestinationSelected: (index) => navigationShell.goBranch(
                    index,
                    initialLocation: index == navigationShell.currentIndex,
                  ),
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.inventory_2_outlined),
                      selectedIcon: Icon(Icons.inventory_2),
                      label: 'Orders',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.qr_code_scanner),
                      selectedIcon: Icon(Icons.qr_code_scanner),
                      label: 'Scan',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.local_shipping_outlined),
                      selectedIcon: Icon(Icons.local_shipping),
                      label: 'Drop-offs',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.person_outline),
                      selectedIcon: Icon(Icons.person),
                      label: 'Account',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
