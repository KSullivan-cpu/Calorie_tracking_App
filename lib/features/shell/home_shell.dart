import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/features/attention/needs_attention.dart';
import 'package:calorie_tracking_app/features/dashboard/dashboard_screen.dart';
import 'package:calorie_tracking_app/features/entry/entry_screen.dart';
import 'package:calorie_tracking_app/features/history/history_screen.dart';
import 'package:calorie_tracking_app/features/quicklog/quick_log_screen.dart';
import 'package:calorie_tracking_app/features/settings/settings_screen.dart';
import 'package:calorie_tracking_app/features/trends/month_screen.dart';
import 'package:calorie_tracking_app/features/trends/week_screen.dart';

/// Slice 4 FSD §3.1 (N1): bottom tab bar Today · History · Trends.
/// The shell owns the app bar actions (Needs-attention badge + Settings, on
/// every tab) and both log buttons (on every tab). Tabs live in an
/// IndexedStack so each keeps its scroll position and streams.
class HomeShell extends StatefulWidget {
  final String userId;
  const HomeShell({super.key, required this.userId});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0; // opens to Today

  /// G7: Trends Month best / worst tap → History jumps to that day.
  final _historyJump = ValueNotifier<DateTime?>(null);

  @override
  void dispose() {
    _historyJump.dispose();
    super.dispose();
  }

  void _openInHistory(DateTime day) {
    setState(() => _tab = 1);
    _historyJump.value = day;
  }

  static const _titles = ['Today', 'History', 'Trends'];

  @override
  Widget build(BuildContext context) {
    final userId = widget.userId;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_tab]),
        actions: [
          NeedsAttentionBadge(userId: userId),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => SettingsScreen(userId: userId),
              ),
            ),
          ),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          DashboardScreen(userId: userId),
          HistoryScreen(userId: userId, jumpTo: _historyJump),
          _TrendsTab(userId: userId, onOpenDay: _openInHistory),
        ],
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          FloatingActionButton.extended(
            heroTag: 'quicklog',
            backgroundColor: scheme.secondaryContainer,
            foregroundColor: scheme.onSecondaryContainer,
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                  builder: (_) => QuickLogScreen(userId: userId)),
            ),
            icon: const Icon(Icons.water_drop_outlined),
            label: const Text('Quick log'),
          ),
          const SizedBox(height: 12),
          FloatingActionButton.extended(
            heroTag: 'food',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => EntryScreen(userId: userId)),
            ),
            icon: const Icon(Icons.add),
            label: const Text('Log food'),
          ),
        ],
      ),
      // NavigationBar applies its own bottom safe-area inset (FSD §3.1:
      // bottom-pinned controls clear the Android nav bar).
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.today_outlined),
            selectedIcon: Icon(Icons.today),
            label: 'Today',
          ),
          NavigationDestination(
            icon: Icon(Icons.history),
            label: 'History',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights),
            label: 'Trends',
          ),
        ],
      ),
    );
  }
}

/// Trends with Week | Month sub-tabs (FSD §3.1, §3.6–§3.7).
class _TrendsTab extends StatelessWidget {
  final String userId;
  final void Function(DateTime day) onOpenDay;
  const _TrendsTab({required this.userId, required this.onOpenDay});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          const TabBar(tabs: [Tab(text: 'Week'), Tab(text: 'Month')]),
          Expanded(
            child: TabBarView(
              children: [
                WeekScreen(userId: userId),
                MonthScreen(userId: userId, onOpenDay: onOpenDay),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
