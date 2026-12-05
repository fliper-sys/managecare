import 'package:flutter/material.dart';

import '../../design/app_tokens.dart';
import '../../features/announcements/announcement_carousel.dart';
import '../../features/announcements/announcement_math.dart';
import '../../features/announcements/announcement_service.dart';
import '../admin_theme.dart';

/// Business types an announcement can be limited to.
const _audienceTypes = ['retail', 'pharmacy', 'bakery', 'wholesale', 'agriculture', 'auto_repair', 'salon', 'barbershop', 'hotel', 'restaurant', 'bar', 'gas', 'petroleum', 'real_estate', 'apartment', 'gym'];

String _pretty(String s) => s.split('_').map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');

/// News and messages: what the admin writes here feeds the dashboard carousel
/// of every business in the audience, for as long as the admin sets.
class AdminNewsPage extends StatefulWidget {
  const AdminNewsPage({super.key});
  @override
  State<AdminNewsPage> createState() => _State();
}

class _State extends State<AdminNewsPage> {
  final _service = AnnouncementService();
  List<Announcement> _items = [];
  Duration _skew = Duration.zero;
  bool _loading = true;
  String? _error;
  String _filter = 'all';

  DateTime get _now => DateTime.now().add(_skew);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _items.isEmpty;
      _error = null;
    });
    try {
      final r = await _service.adminList();
      if (!mounted) return;
      setState(() {
        _items = r.items;
        _skew = r.skew;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Could not load news and messages';
          _loading = false;
        });
      }
    }
  }

  void _toast(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _act(Future<void> Function() job, String done) async {
    try {
      await job();
      _toast(done);
      await _load();
    } catch (e) {
      _toast('Something went wrong: $e');
    }
  }

  Future<void> _compose([Announcement? existing]) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _Composer(existing: existing, skew: _skew)));
    if (saved == true) {
      _toast(existing == null ? 'Published' : 'Updated');
      _load();
    }
  }

  Future<void> _confirmDelete(Announcement a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this message?'),
        content: Text('"${a.title}" will be removed for good.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) _act(() => _service.delete(a.id), 'Deleted');
  }

  @override
  Widget build(BuildContext context) {
    final now = _now;
    final shown = _items.where((a) => _filter == 'all' || a.statusAt(now).name == _filter).toList();
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _compose(), icon: const Icon(Icons.add_rounded), label: const Text('New message')),
      body: Column(children: [
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            children: [
              for (final f in const ['all', 'live', 'scheduled', 'expired', 'ended'])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(label: Text(f == 'all' ? 'All' : statusLabel(AnnouncementStatus.values.firstWhere((s) => s.name == f))), selected: _filter == f, onSelected: (_) => setState(() => _filter = f)),
                ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text(_error!), TextButton(onPressed: _load, child: const Text('Retry'))]))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: shown.isEmpty
                          ? ListView(children: [
                              const SizedBox(height: 120),
                              Icon(Icons.newspaper_rounded, size: 48, color: context.adminTextSecondary),
                              const SizedBox(height: 12),
                              Center(child: Text(_items.isEmpty ? 'No news or messages yet' : 'Nothing here', style: TextStyle(fontWeight: FontWeight.w700, color: context.adminTextPrimary))),
                              if (_items.isEmpty) Center(child: Padding(padding: const EdgeInsets.all(8), child: Text('Write one and it appears on every dashboard in its audience.', textAlign: TextAlign.center, style: TextStyle(color: context.adminTextSecondary)))),
                            ])
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                              itemCount: shown.length,
                              itemBuilder: (context, i) => Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: _row(shown[i], now))),
                            ),
                    ),
        ),
      ]),
    );
  }

  Widget _row(Announcement a, DateTime now) {
    final t = AppTokens.of(context);
    final status = a.statusAt(now);
    final c = kindColor(t, a.kind);
    final statusColor = switch (status) {
      AnnouncementStatus.live => t.success,
      AnnouncementStatus.scheduled => t.info,
      AnnouncementStatus.expired => t.inkMuted,
      AnnouncementStatus.ended => t.inkMuted,
    };
    final when = switch (status) {
      AnnouncementStatus.live => a.expiresAt == null ? 'Stays until you end it' : timeLeftLabel(a.expiresAt, now),
      AnnouncementStatus.scheduled => 'Starts ${_fmt(a.startsAt)}',
      AnnouncementStatus.expired => 'Ended ${_fmt(a.expiresAt!)}',
      AnnouncementStatus.ended => 'Ended early',
    };
    final audience = a.audience.isEmpty ? 'Everyone' : a.audience.map(_pretty).join(', ');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 8),
      decoration: context.adminCardDecoration(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(kindIcon(a.kind), size: 18, color: c),
          const SizedBox(width: 6),
          Text(a.kind.label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c)),
          if (a.pinned) Padding(padding: const EdgeInsets.only(left: 6), child: Icon(Icons.push_pin_rounded, size: 14, color: context.adminTextSecondary)),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(color: statusColor.withOpacity(0.14), borderRadius: BorderRadius.circular(20)),
            child: Text(statusLabel(status), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: statusColor)),
          ),
          PopupMenuButton<String>(
            tooltip: 'Actions',
            onSelected: (v) {
              switch (v) {
                case 'edit':
                  _compose(a);
                case 'end':
                  _act(() => _service.end(a.id), 'Ended');
                case 'delete':
                  _confirmDelete(a);
                default:
                  final choice = extendChoices.firstWhere((e) => e.label == v);
                  _act(() => _service.extend(a.id, choice.minutes!), 'Time added');
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'edit', child: Text('Edit')),
              if (status == AnnouncementStatus.live || status == AnnouncementStatus.scheduled || status == AnnouncementStatus.expired || status == AnnouncementStatus.ended)
                for (final e in extendChoices) PopupMenuItem(value: e.label, child: Text(status == AnnouncementStatus.live ? 'Add time ${e.label}' : 'Run again ${e.label.substring(1)}')),
              if (status == AnnouncementStatus.live || status == AnnouncementStatus.scheduled) const PopupMenuItem(value: 'end', child: Text('End now')),
              const PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ]),
        Text(a.title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: context.adminTextPrimary)),
        const SizedBox(height: 2),
        Padding(padding: const EdgeInsets.only(right: 8), child: Text(a.body, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: context.adminTextSecondary))),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.only(right: 8, bottom: 4),
          child: Row(children: [
            Icon(Icons.schedule_rounded, size: 14, color: context.adminTextSecondary),
            const SizedBox(width: 4),
            Flexible(child: Text(when, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: context.adminTextSecondary))),
            const SizedBox(width: 10),
            Icon(Icons.groups_2_outlined, size: 14, color: context.adminTextSecondary),
            const SizedBox(width: 4),
            Flexible(child: Text(audience, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: context.adminTextSecondary))),
          ]),
        ),
      ]),
    );
  }
}

String _fmt(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Write or edit one message, with a live preview of how it will look.
class _Composer extends StatefulWidget {
  const _Composer({this.existing, required this.skew});
  final Announcement? existing;
  final Duration skew;
  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final _service = AnnouncementService();
  final _title = TextEditingController();
  final _body = TextEditingController();
  AnnouncementKind _kind = AnnouncementKind.news;
  final Set<String> _audience = {};
  bool _pinned = false;
  bool _saving = false;
  // null choice + keepEnd = leave an existing end time alone while editing.
  DurationChoice? _choice = durationChoices[3];
  bool _keepEnd = false;
  DateTime? _customEnd;
  DateTime? _start; // null = now
  Map<String, String> _errors = {};

  DateTime get _now => DateTime.now().add(widget.skew);

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _title.text = e.title;
      _body.text = e.body;
      _kind = e.kind;
      _audience.addAll(e.audience);
      _pinned = e.pinned;
      _keepEnd = true;
      _choice = null;
      if (e.startsAt.isAfter(_now)) _start = e.startsAt;
    }
    _title.addListener(() => setState(() {}));
    _body.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<DateTime?> _pickDateTime(DateTime initial) async {
    final d = await showDatePicker(context: context, initialDate: initial, firstDate: DateTime.now().subtract(const Duration(days: 1)), lastDate: DateTime.now().add(const Duration(days: 730)));
    if (d == null || !mounted) return null;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(initial));
    if (t == null) return null;
    return DateTime(d.year, d.month, d.day, t.hour, t.minute);
  }

  DateTime? get _end {
    if (_keepEnd) return widget.existing?.expiresAt;
    if (_customEnd != null) return _customEnd;
    return _choice == null ? null : expiryFor(_start ?? _now, _choice!);
  }

  Future<void> _save() async {
    final errs = validateAnnouncement(title: _title.text, body: _body.text, start: _start ?? _now, end: _end);
    if (errs.isNotEmpty) {
      setState(() => _errors = errs);
      return;
    }
    setState(() => _saving = true);
    try {
      await _service.save(
        id: widget.existing?.id,
        title: _title.text,
        body: _body.text,
        kind: _kind,
        audience: _audience.toList(),
        pinned: _pinned,
        priority: widget.existing?.priority ?? 0,
        startsAt: _start,
        expiresAt: _keepEnd ? null : _end,
        untilRemoved: !_keepEnd && _customEnd == null && _choice?.minutes == null,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = Announcement(
      id: 'preview',
      title: _title.text.trim().isEmpty ? 'Your title' : _title.text.trim(),
      body: _body.text.trim().isEmpty ? 'Your message appears here.' : _body.text.trim(),
      kind: _kind,
      pinned: _pinned,
      startsAt: _start ?? _now,
      expiresAt: _end,
    );
    Widget section(String s) => Padding(padding: const EdgeInsets.only(top: 18, bottom: 8), child: Text(s, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: context.adminTextPrimary)));
    return Scaffold(
      backgroundColor: context.adminBackground,
      appBar: AppBar(title: Text(widget.existing == null ? 'New message' : 'Edit message'), backgroundColor: Colors.transparent, elevation: 0),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
              Text('Preview', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: context.adminTextSecondary)),
              const SizedBox(height: 6),
              SizedBox(height: 148, child: AnnouncementCard(item: preview, now: _now)),
              section('Message'),
              TextField(controller: _title, maxLength: maxTitle, decoration: InputDecoration(labelText: 'Title', errorText: _errors['title'], border: const OutlineInputBorder())),
              const SizedBox(height: 10),
              TextField(controller: _body, maxLength: maxBody, minLines: 3, maxLines: 5, decoration: InputDecoration(labelText: 'Message', errorText: _errors['body'], border: const OutlineInputBorder())),
              section('Type'),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final k in AnnouncementKind.values) ChoiceChip(avatar: Icon(kindIcon(k), size: 16), label: Text(k.label), selected: _kind == k, onSelected: (_) => setState(() => _kind = k)),
              ]),
              section('Who sees it'),
              Wrap(spacing: 8, runSpacing: 8, children: [
                ChoiceChip(label: const Text('Everyone'), selected: _audience.isEmpty, onSelected: (_) => setState(_audience.clear)),
                for (final b in _audienceTypes) FilterChip(label: Text(_pretty(b)), selected: _audience.contains(b), onSelected: (on) => setState(() => on ? _audience.add(b) : _audience.remove(b))),
              ]),
              section('How long it stays'),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (widget.existing != null) ChoiceChip(label: Text(widget.existing!.expiresAt == null ? 'Keep as is (until ended)' : 'Keep current end'), selected: _keepEnd, onSelected: (_) => setState(() { _keepEnd = true; _choice = null; _customEnd = null; })),
                for (final c in durationChoices) ChoiceChip(label: Text(c.label), selected: !_keepEnd && _customEnd == null && _choice == c, onSelected: (_) => setState(() { _keepEnd = false; _choice = c; _customEnd = null; })),
                ActionChip(
                  avatar: const Icon(Icons.event_rounded, size: 16),
                  label: Text(_customEnd == null ? 'Pick end date' : _fmt(_customEnd!)),
                  onPressed: () async {
                    final d = await _pickDateTime((_start ?? _now).add(const Duration(days: 1)));
                    if (d != null) setState(() { _keepEnd = false; _customEnd = d; });
                  },
                ),
              ]),
              if (_errors['end'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_errors['end']!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12))),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_end == null ? 'It stays on dashboards until you end or delete it.' : 'It leaves dashboards by itself on ${_fmt(_end!)}.', style: TextStyle(fontSize: 12, color: context.adminTextSecondary)),
              ),
              section('When it starts'),
              Wrap(spacing: 8, runSpacing: 8, children: [
                ChoiceChip(label: const Text('Right away'), selected: _start == null, onSelected: (_) => setState(() => _start = null)),
                ActionChip(
                  avatar: const Icon(Icons.schedule_rounded, size: 16),
                  label: Text(_start == null ? 'Schedule for later' : _fmt(_start!)),
                  onPressed: () async {
                    final d = await _pickDateTime(_start ?? _now.add(const Duration(hours: 1)));
                    if (d != null) setState(() => _start = d);
                  },
                ),
              ]),
              const SizedBox(height: 8),
              SwitchListTile(contentPadding: EdgeInsets.zero, value: _pinned, onChanged: (v) => setState(() => _pinned = v), title: const Text('Pin to the front'), subtitle: const Text('Pinned messages show first in the carousel')),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.campaign_rounded),
                label: Text(widget.existing == null ? 'Publish' : 'Save changes'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
