import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/routes.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/managecare_api_client.dart';

class NotificationBell extends StatelessWidget {
  const NotificationBell({super.key});

  @override
  Widget build(BuildContext context) {
    final userId = context.watch<AuthProvider>().currentUser?.id;

    if (userId == null || userId.isEmpty) {
      return IconButton(
        icon: const Icon(Icons.notifications),
        onPressed: () => Navigator.pushNamed(context, Routes.notifications),
      );
    }
    return _UnreadBell(userId: userId);
  }
}

/// Polls the unread count every 30 seconds (the old feed was a live
/// live stream).
class _UnreadBell extends StatefulWidget {
  const _UnreadBell({required this.userId});
  final String userId;

  @override
  State<_UnreadBell> createState() => _UnreadBellState();
}

class _UnreadBellState extends State<_UnreadBell> {
  int _unread = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final response = await ManagecareApiClient.instance
          .get('/api/notifications/unread/${widget.userId}', query: {'limit': 25});
      final rows = response is Map ? response['data'] : response;
      final count = rows is List ? rows.length : 0;
      if (mounted && count != _unread) setState(() => _unread = count);
    } catch (_) {
      // Keep the last known count when offline.
    }
  }

  @override
  Widget build(BuildContext context) {
    final unreadCount = _unread;
    return Stack(
      children: [
        IconButton(
          icon: const Icon(Icons.notifications),
          onPressed: () async {
            await Navigator.pushNamed(context, Routes.notifications);
            _refresh();
          },
        ),
        if (unreadCount > 0)
          Positioned(
            right: 0,
            top: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.error,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                unreadCount > 9 ? '9+' : '$unreadCount',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
