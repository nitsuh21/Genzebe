import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:genzeb/app/providers.dart';
import 'package:genzeb/features/account/presentation/profile_screen.dart';
import 'package:genzeb/features/alerts/presentation/in_app_alert_host.dart';
import 'package:genzeb/features/budget/presentation/budget_screen.dart';
import 'package:genzeb/features/reports/presentation/reports_screen.dart';
import 'package:genzeb/features/transactions/presentation/dashboard_screen.dart';
import 'package:genzeb/features/transactions/presentation/transactions_screen.dart';

class HomeShell extends ConsumerWidget {
  const HomeShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final index = ref.watch(homeTabProvider);
    final pendingReview =
        ref.watch(reviewQueueProvider).valueOrNull?.length ?? 0;

    return Scaffold(
      // IndexedStack keeps every tab alive, so filters and scroll positions
      // survive switching tabs instead of resetting on each visit. The alert
      // host keeps the ledger synced and shows money in/out banners.
      body: InAppAlertHost(
        child: SafeArea(
          top: true,
          bottom: false,
          child: IndexedStack(
            index: index,
            children: const [
              DashboardScreen(),
              TransactionsScreen(),
              BudgetScreen(),
              ReportsScreen(),
              ProfileScreen(),
            ],
          ),
        ),
      ),
      // NavigationBar keeps its own items above the system nav bar; no outer
      // SafeArea, so its background runs under the system buttons too.
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) =>
            ref.read(homeTabProvider.notifier).state = i,
        destinations: [
          NavigationDestination(
              icon: const Icon(Icons.home_outlined), label: strings.navHome),
          NavigationDestination(
              icon: const Icon(Icons.swap_horiz), label: strings.navLedger),
          NavigationDestination(
              icon: const Icon(Icons.savings_outlined),
              label: strings.navBudget),
          NavigationDestination(
              icon: const Icon(Icons.bar_chart), label: strings.navReports),
          NavigationDestination(
            icon: Badge.count(
              count: pendingReview,
              isLabelVisible: pendingReview > 0,
              child: const Icon(Icons.person_outline_rounded),
            ),
            label: strings.navProfile,
          ),
        ],
      ),
    );
  }
}
