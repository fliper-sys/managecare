import 'package:flutter/material.dart';

import 'admin_destinations.dart';
import 'admin_theme.dart';

/// App admin chrome: a slim top bar with a menu button that drops an open menu
/// of sections down over the page, replacing the old bottom tab bar.
/// [pages] lines up with [destinations]; only the open page is built, as with
/// the old tab bar, so each visit refreshes its data.
class AdminTopMenuShell extends StatefulWidget {
  final List<AdminDestination> destinations;
  final List<Widget> pages;
  final int initialIndex;

  /// Extra menu rows under the sections (for example Change password, Log out).
  final List<AdminMenuAction> actions;

  /// Asked when back is pressed with the menu closed; return true to leave.
  final Future<bool> Function()? onBack;

  const AdminTopMenuShell({
    super.key,
    required this.destinations,
    required this.pages,
    this.initialIndex = 0,
    this.actions = const [],
    this.onBack,
  }) : assert(destinations.length == pages.length);

  @override
  State<AdminTopMenuShell> createState() => _AdminTopMenuShellState();
}

class AdminMenuAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const AdminMenuAction(this.icon, this.label, this.onTap);
}

/// Tiles per row by width: 2 on phones, 3 on tablets, 4 on wide screens.
class AdminTopMenuColumns {
  static int forWidth(double width) => width >= 900 ? 4 : (width >= 600 ? 3 : 2);
}

class _AdminTopMenuShellState extends State<AdminTopMenuShell> with SingleTickerProviderStateMixin {
  late int _index;
  late final AnimationController _ctl;
  late final Animation<double> _curve;

  bool get _open => _ctl.status == AnimationStatus.forward || _ctl.status == AnimationStatus.completed;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.pages.length - 1).toInt();
    _ctl = AnimationController(vsync: this, duration: const Duration(milliseconds: 260), reverseDuration: const Duration(milliseconds: 200));
    _curve = CurvedAnimation(parent: _ctl, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _toggle() => _open ? _ctl.reverse() : _ctl.forward();

  void _select(int i) {
    setState(() => _index = i);
    _ctl.reverse();
  }

  @override
  Widget build(BuildContext context) {
    final dest = widget.destinations;
    final stack = Stack(children: [
      Column(children: [
        _Bar(title: dest[_index].label, controller: _ctl, onTap: _toggle),
        Expanded(child: KeyedSubtree(key: ValueKey(_index), child: widget.pages[_index])),
      ]),
      // Scrim + panel, anchored under the bar.
      AnimatedBuilder(
        animation: _curve,
        builder: (context, _) {
          if (_ctl.isDismissed) return const SizedBox.shrink();
          return Positioned.fill(
            top: _Bar.height + MediaQuery.paddingOf(context).top,
            child: Stack(children: [
              Positioned.fill(
                child: GestureDetector(
                  onTap: () => _ctl.reverse(),
                  child: ColoredBox(color: Colors.black.withOpacity(0.38 * _curve.value)),
                ),
              ),
              Align(
                alignment: Alignment.topCenter,
                child: ClipRect(
                  child: Align(
                    alignment: Alignment.topCenter,
                    heightFactor: _curve.value,
                    child: Opacity(opacity: _curve.value.clamp(0.0, 1.0), child: _Panel(destinations: dest, selected: _index, actions: widget.actions, onSelect: _select, onAction: (a) { _ctl.reverse(); a.onTap(); })),
                  ),
                ),
              ),
            ]),
          );
        },
      ),
    ]);
    return WillPopScope(
      onWillPop: () async {
        if (!_ctl.isDismissed) {
          _ctl.reverse();
          return false;
        }
        return widget.onBack == null ? true : await widget.onBack!();
      },
      child: Scaffold(
        backgroundColor: context.adminBackground,
        body: SafeArea(bottom: false, child: stack),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  static const double height = 56;
  final String title;
  final AnimationController controller;
  final VoidCallback onTap;
  const _Bar({required this.title, required this.controller, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(color: context.adminSurface, border: Border(bottom: BorderSide(color: context.adminBorder))),
      child: Row(children: [
        IconButton(
          tooltip: 'Menu',
          onPressed: onTap,
          icon: AnimatedIcon(icon: AnimatedIcons.menu_close, progress: controller, color: context.adminTextPrimary),
        ),
        const SizedBox(width: 4),
        Expanded(child: AnimatedSwitcher(duration: const Duration(milliseconds: 180), child: Text(title, key: ValueKey(title), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: context.adminTextPrimary)))),
      ]),
    );
  }
}

class _Panel extends StatelessWidget {
  final List<AdminDestination> destinations;
  final int selected;
  final List<AdminMenuAction> actions;
  final ValueChanged<int> onSelect;
  final ValueChanged<AdminMenuAction> onAction;
  const _Panel({required this.destinations, required this.selected, required this.actions, required this.onSelect, required this.onAction});

  /// Tiles per row by width: 2 on phones, 3 on tablets, 4 on wide screens.
  static int columnsFor(double width) => AdminTopMenuColumns.forWidth(width);

  @override
  Widget build(BuildContext context) {
    final scheme = context.adminScheme;
    return Material(
      color: context.adminSurface,
      elevation: 6,
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
      child: LayoutBuilder(builder: (context, c) {
        final cols = columnsFor(c.maxWidth);
        const gap = 8.0;
        final tileW = (c.maxWidth - 16 * 2 - gap * (cols - 1)) / cols;
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: gap, runSpacing: gap, children: [
                for (var i = 0; i < destinations.length; i++)
                  SizedBox(
                    width: tileW,
                    child: _Tile(
                      icon: i == selected ? destinations[i].selectedIcon : destinations[i].icon,
                      label: destinations[i].label,
                      on: i == selected,
                      onTap: () => onSelect(i),
                    ),
                  ),
              ]),
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 12),
                Divider(height: 1, color: context.adminBorder),
                for (final a in actions)
                  ListTile(contentPadding: EdgeInsets.zero, dense: true, leading: Icon(a.icon, color: scheme.onSurfaceVariant), title: Text(a.label), onTap: () => onAction(a)),
              ],
            ]),
          ),
        );
      }),
    );
  }
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;
  const _Tile({required this.icon, required this.label, required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = context.adminScheme;
    return Semantics(
      button: true,
      selected: on,
      label: label,
      child: Material(
        color: on ? scheme.primary.withOpacity(0.14) : context.adminSurfaceAlt,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: on ? scheme.primary : context.adminBorder)),
            child: Row(children: [
              Icon(icon, size: 22, color: on ? scheme.primary : context.adminTextSecondary),
              const SizedBox(width: 10),
              Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: on ? FontWeight.w800 : FontWeight.w600, color: context.adminTextPrimary))),
            ]),
          ),
        ),
      ),
    );
  }
}
