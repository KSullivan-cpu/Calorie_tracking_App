import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/features/attention/needs_attention.dart';
import 'package:calorie_tracking_app/features/dashboard/dashboard_screen.dart';
import 'package:calorie_tracking_app/features/entry/entry_screen.dart';
import 'package:calorie_tracking_app/features/quicklog/quick_log_screen.dart';
import 'package:calorie_tracking_app/features/settings/settings_screen.dart';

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
          const _HistoryPlaceholder(),
          const _TrendsTab(),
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

/// Stage 4 builds History (FSD §3.5).
class _HistoryPlaceholder extends StatelessWidget {
  const _HistoryPlaceholder();

  @override
  Widget build(BuildContext context) =>
      const _Placeholder('History — coming in Slice 4 Stage 4');
}

/// Trends with Week | Month sub-tabs (FSD §3.1). Content = Stage 5.
class _TrendsTab extends StatelessWidget {
  const _TrendsTab();

  @override
  Widget build(BuildContext context) {
    return const DefaultTabController(
      length: 2,
      child: Column(
        children: [
          TabBar(tabs: [Tab(text: 'Week'), Tab(text: 'Month')]),
          Expanded(
            child: TabBarView(
              children: [
                _Placeholder('Week — coming in Slice 4 Stage 5'),
                _Placeholder('Month — coming in Slice 4 Stage 5'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  final String text;
  const _Placeholder(this.text);

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(text, textAlign: TextAlign.center),
        ),
      );
}
