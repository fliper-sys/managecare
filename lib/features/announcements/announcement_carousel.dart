import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../design/app_tokens.dart';
import '../../design/app_type.dart';
import '../../design/components/components.dart';
import '../../providers/business_provider.dart';
import 'announcement_math.dart';
import 'announcement_service.dart';

/// News and messages from the admin, as a swipeable carousel for the top of a
/// dashboard. It shows nothing (and takes no space) when nothing is live.
///
/// - Items leave on their own the moment they run out: a timer is set for the
///   next change, measured on the server's clock (the device clock can be off).
/// - Auto-advances every 6 seconds with a progress pill; touching pauses it,
///   and it stays still when the dashboard is covered by another screen or the
///   device asks for reduced motion.
/// - Refreshes every 5 minutes while visible and when the app resumes.
/// - A user can dismiss a card; that is remembered on the device.
class AnnouncementCarousel extends StatefulWidget {
  const AnnouncementCarousel({super.key});
  @override
  State<AnnouncementCarousel> createState() => _State();
}

class _State extends State<AnnouncementCarousel> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _slide = Duration(seconds: 6);
  static const _poll = Duration(minutes: 5);

  final _service = AnnouncementService();
  late final AnimationController _progress = AnimationController(vsync: this, duration: _slide);
  final PageController _page = PageController(viewportFraction: 0.92);
  Timer? _pollTimer;
  Timer? _changeTimer;
  List<Announcement> _all = AnnouncementService.cached?.items ?? [];
  Duration _skew = AnnouncementService.cached?.skew ?? Duration.zero;
  Set<String> _dismissed = {};
  int _index = 0;
  bool _held = false;

  DateTime get _now => DateTime.now().add(_skew);
  bool get _visible => mounted && (ModalRoute.of(context)?.isCurrent ?? true) && WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _progress.addStatusListener((s) {
      if (s == AnimationStatus.completed) _advance();
    });
    _service.dismissed().then((d) {
      if (mounted) setState(() => _dismissed = d);
    });
    // Without a business in scope (a bare widget test, say) there is nothing
    // to fetch, so start no timers either.
    if (_businessType() == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    _pollTimer = Timer.periodic(_poll, (_) {
      if (_visible) _load();
    });
    _scheduleChange();
  }

  String? _businessType() {
    try {
      return context.read<BusinessProvider>().currentBusiness?.businessType ?? '';
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _changeTimer?.cancel();
    _progress.dispose();
    _page.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _load();
      _restart();
    } else {
      _progress.stop();
    }
  }

  Future<void> _load() async {
    final type = _businessType();
    if (type == null) return;
    try {
      final r = await _service.fetchActive(type);
      if (!mounted) return;
      setState(() {
        _all = r.items;
        _skew = r.skew;
      });
      _scheduleChange();
      _restart();
    } catch (_) {
      // Keep showing what we have; the next poll tries again.
    }
  }

  /// One timer for the next moment something runs out or starts.
  void _scheduleChange() {
    _changeTimer?.cancel();
    final next = nextChange(_all, _now);
    if (next == null) return;
    // Wake a little after the moment, and cap so a far-off date never overflows a timer.
    final wait = next.difference(_now) + const Duration(milliseconds: 300);
    _changeTimer = Timer(wait > const Duration(hours: 12) ? const Duration(hours: 12) : wait, () {
      if (!mounted) return;
      setState(() {});
      _scheduleChange();
      _restart();
    });
  }

  List<Announcement> get _items => carouselItems(_all, _now, dismissed: _dismissed);

  bool get _reduceMotion => MediaQuery.maybeOf(context)?.disableAnimations ?? false;

  void _restart() {
    if (!mounted) return;
    _progress.stop();
    if (_items.length > 1 && !_held && !_reduceMotion) _progress.forward(from: 0);
  }

  void _advance() {
    final items = _items;
    if (!mounted || items.length < 2) return;
    if (_visible && !_held) {
      final next = nextPage(_index, items.length);
      _page.animateToPage(next, duration: const Duration(milliseconds: 520), curve: Curves.easeInOutCubic);
    }
    _progress.forward(from: 0);
  }

  Future<void> _dismiss(Announcement a) async {
    setState(() => _dismissed = {..._dismissed, a.id});
    await _service.dismiss(a.id);
    if (!mounted) return;
    final n = _items.length;
    if (_index >= n && n > 0) {
      _index = n - 1;
      _page.jumpToPage(_index);
    }
    _restart();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final t = AppTokens.of(context);
    final now = _now;
    return AnimatedSize(
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: items.isEmpty
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(bottom: AppTokens.s12),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Listener(
                  onPointerDown: (_) {
                    _held = true;
                    _progress.stop();
                  },
                  onPointerUp: (_) {
                    _held = false;
                    _restart();
                  },
                  onPointerCancel: (_) {
                    _held = false;
                    _restart();
                  },
                  child: SizedBox(
                    height: 148,
                    child: PageView.builder(
                      controller: _page,
                      itemCount: items.length,
                      onPageChanged: (i) {
                        setState(() => _index = i);
                        _restart();
                      },
                      itemBuilder: (context, i) => AnimatedBuilder(
                        animation: _page,
                        builder: (context, child) {
                          var offset = 0.0;
                          if (_page.hasClients && _page.position.haveDimensions) offset = (_page.page ?? _index.toDouble()) - i;
                          final d = offset.abs().clamp(0.0, 1.0);
                          return Transform.scale(scale: 1 - 0.06 * d, child: Opacity(opacity: 1 - 0.45 * d, child: AnnouncementCard(item: items[i], now: now, parallax: offset, onDismiss: () => _dismiss(items[i]))));
                        },
                      ),
                    ),
                  ),
                ),
                if (items.length > 1) ...[
                  const SizedBox(height: AppTokens.s8),
                  _Dots(count: items.length, index: _index.clamp(0, items.length - 1), progress: _progress, color: t.brand, track: t.line, onTap: (i) => _page.animateToPage(i, duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic)),
                ],
              ]),
            ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.index, required this.progress, required this.color, required this.track, required this.onTap});
  final int count, index;
  final Animation<double> progress;
  final Color color, track;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      for (var i = 0; i < count; i++)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onTap(i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              width: i == index ? 28 : 7,
              height: 7,
              decoration: BoxDecoration(color: track, borderRadius: BorderRadius.circular(4)),
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.centerLeft,
              child: i == index
                  ? AnimatedBuilder(animation: progress, builder: (_, __) => FractionallySizedBox(widthFactor: progress.isAnimating || progress.value > 0 ? progress.value : 1, child: ColoredBox(color: color)))
                  : null,
            ),
          ),
        ),
    ]);
  }
}

Color kindColor(AppTokens t, AnnouncementKind k) => switch (k) {
      AnnouncementKind.news => t.info,
      AnnouncementKind.message => t.brand,
      AnnouncementKind.promo => t.success,
      AnnouncementKind.alert => t.danger,
      AnnouncementKind.maintenance => t.warning,
    };

IconData kindIcon(AnnouncementKind k) => switch (k) {
      AnnouncementKind.news => Icons.newspaper_rounded,
      AnnouncementKind.message => Icons.forum_rounded,
      AnnouncementKind.promo => Icons.local_offer_rounded,
      AnnouncementKind.alert => Icons.notification_important_rounded,
      AnnouncementKind.maintenance => Icons.build_circle_rounded,
    };

/// One slide. Also used for the live preview when the admin writes a message.
/// [parallax] shifts the icon as the slide moves; [onDismiss] null hides the close button.
class AnnouncementCard extends StatelessWidget {
  const AnnouncementCard({super.key, required this.item, required this.now, this.parallax = 0, this.onDismiss});
  final Announcement item;
  final DateTime now;
  final double parallax;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final c = kindColor(t, item.kind);
    final left = timeLeftLabel(item.expiresAt, now);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Semantics(
        container: true,
        label: '${item.kind.label}: ${item.title}. ${item.body}',
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTokens.rCard),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [AppTokens.tint(c, amount: 0.24), t.surface]),
            border: Border.all(color: AppTokens.tint(c, amount: 0.4)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(children: [
            // Big soft icon behind the text, drifting a little as the slide moves.
            Positioned(
              right: -14 + parallax * 28,
              bottom: -18,
              child: Icon(kindIcon(item.kind), size: 120, color: c.withOpacity(0.10)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s8, AppTokens.s12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: c.withOpacity(0.16), borderRadius: BorderRadius.circular(20)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(kindIcon(item.kind), size: 14, color: c),
                      const SizedBox(width: 6),
                      Text(item.kind.label.toUpperCase(), style: AppType.sans(size: 10, weight: FontWeight.w800, color: c)),
                    ]),
                  ),
                  if (item.pinned) Padding(padding: const EdgeInsets.only(left: 6), child: Icon(Icons.push_pin_rounded, size: 14, color: t.inkMuted)),
                  const Spacer(),
                  if (left.isNotEmpty) Text(left, style: AppType.sans(size: 11, weight: FontWeight.w600, color: t.inkMuted)),
                  if (onDismiss != null)
                    ManageIconButton(tooltip: 'Dismiss', icon: Icon(Icons.close_rounded, size: 18, color: t.inkMuted), onPressed: onDismiss!)
                  else
                    const SizedBox(width: AppTokens.s8),
                ]),
                const SizedBox(height: AppTokens.s8),
                Padding(
                  padding: const EdgeInsets.only(right: AppTokens.s8),
                  child: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 16, weight: FontWeight.w800, color: t.ink, height: 1.2)),
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: AppTokens.s8),
                    child: Text(item.body, maxLines: 3, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 13, color: t.inkMuted, height: 1.35)),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
