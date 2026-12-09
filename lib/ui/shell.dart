import 'dart:async';

import 'package:flutter/material.dart';

import '../core/strings.dart';
import 'app_scope.dart';
import 'capture/quick_capture_screen.dart';
import 'habits/habit_editor_screen.dart';
import 'myday/my_day_screen.dart';
import 'tasks/task_editor_screen.dart';
import 'theme.dart';
import 'tools/tools_screen.dart';

/// Three places: «يومي», the add button in the middle, «أدواتي».
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _index = 0; // 0 = my day, 1 = tools
  StreamSubscription<String>? _launchSub;
  StreamSubscription<String>? _shareSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _maybeOnboard();
      if (!mounted) return;
      final app = AppScope.read(context);
      _launchSub = app.native.launchActions.listen(_onLaunchAction);
      _shareSub = app.native.sharedTexts.listen(_onShared);
      final first = await app.native.takeLaunchAction();
      if (first != null) _onLaunchAction(first);
      final shared = await app.native.takeSharedText();
      if (shared != null) _onShared(shared);
    });
  }

  @override
  void dispose() {
    _launchSub?.cancel();
    _shareSub?.cancel();
    super.dispose();
  }

  /// Text shared from another app: understood like typed text, nothing saved without a tap.
  void _onShared(String text) {
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    openQuickCapture(context, text: text);
  }

  /// Buttons on the home-screen widget.
  void _onLaunchAction(String action) {
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    setState(() => _index = 0);
    switch (action) {
      case 'listen':
        openQuickCapture(context, listen: true);
      case 'capture':
        openQuickCapture(context);
    }
  }

  Future<void> _maybeOnboard() async {
    final app = AppScope.read(context);
    if (app.settings.onboardingDone) return;
    final withDemo = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(tr.welcomeTitle),
        content: Text(tr.welcomeBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr.startEmpty)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr.startWithSamples)),
        ],
      ),
    );
    await app.updateSettings((s) => s.onboardingDone = true);
    if (withDemo == true) await app.insertDemoData();
  }

  Future<void> _openAdd() async {
    final p = Palette.of(context);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(tr.quickAddHint, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: p.textMuted)),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _BigButton(
                      icon: Icons.mic,
                      label: tr.speak,
                      filled: true,
                      onTap: () => Navigator.pop(ctx, 'speak'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _BigButton(
                      icon: Icons.keyboard_outlined,
                      label: tr.write,
                      onTap: () => Navigator.pop(ctx, 'type'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () => Navigator.pop(ctx, 'task'),
                      icon: const Icon(Icons.playlist_add_check),
                      label: Text(tr.newTaskFull),
                    ),
                  ),
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () => Navigator.pop(ctx, 'habit'),
                      icon: const Icon(Icons.repeat),
                      label: Text(tr.newHabitShort),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'speak':
        await openQuickCapture(context, listen: true);
      case 'type':
        await openQuickCapture(context);
      case 'task':
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TaskEditorScreen()));
      case 'habit':
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HabitEditorScreen()));
    }
  }

  @override
  Widget build(BuildContext context) {
    AppScope.of(context);
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          MyDayScreen(visible: _index == 0),
          const ToolsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index == 0 ? 0 : 2,
        onDestinationSelected: (i) {
          if (i == 1) {
            _openAdd();
          } else {
            setState(() => _index = i == 0 ? 0 : 1);
          }
        },
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.today_outlined),
            selectedIcon: const Icon(Icons.today),
            label: tr.tabMyDay,
          ),
          NavigationDestination(
            icon: const _AddIcon(),
            label: tr.add,
          ),
          NavigationDestination(
            icon: const Icon(Icons.apps_outlined),
            selectedIcon: const Icon(Icons.apps),
            label: tr.tabTools,
          ),
        ],
      ),
    );
  }
}

class _AddIcon extends StatelessWidget {
  const _AddIcon();

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      width: 52,
      height: 34,
      decoration: BoxDecoration(color: p.accent, borderRadius: BorderRadius.circular(17)),
      child: const Icon(Icons.add, color: Colors.white),
    );
  }
}

class _BigButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool filled;
  final VoidCallback onTap;
  const _BigButton({required this.icon, required this.label, required this.onTap, this.filled = false});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final fg = filled ? Colors.white : p.accent;
    return Material(
      color: filled ? p.accent : p.accentSoft,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Column(
            children: [
              Icon(icon, color: fg, size: 30),
              const SizedBox(height: 6),
              Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 15)),
            ],
          ),
        ),
      ),
    );
  }
}
