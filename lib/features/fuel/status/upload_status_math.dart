const uploadStatuses = ['pending_review', 'approved', 'declined', 'faulty'];

/// Filter tabs: label and the status they keep (null keeps all).
const uploadFilters = <(String, String?)>[
  ('All', null),
  ('Waiting', 'pending_review'),
  ('Approved', 'approved'),
  ('Declined', 'declined'),
  ('Faulty', 'faulty'),
];

String uploadStatusLabel(String status) {
  switch (status) {
    case 'pending_review':
      return 'Waiting for review';
    case 'approved':
      return 'Approved';
    case 'faulty':
      return 'Marked faulty';
    case 'declined':
      return 'Declined';
  }
  return status.isEmpty ? 'Declined' : status.replaceAll('_', ' ');
}

/// Declined and faulty uploads can be registered again.
bool canReregisterUpload(String status) => status == 'declined' || status == 'faulty';

const _managers = ['owner', 'admin', 'sub_admin', 'manager', 'fuel_manager'];

/// Pump operators and station managers can see upload status.
bool canViewUploadStatus({required String role, required bool isOwner}) => isOwner || role == 'pump_operator' || _managers.contains(role);

/// Newest review (or upload) first.
List<Map<String, dynamic>> sortUploadsNewestFirst(Iterable<Map<String, dynamic>> rows) {
  String key(Map<String, dynamic> r) => '${r['reviewedAt'] ?? r['uploadedAt'] ?? ''}';
  return rows.toList()..sort((a, b) => key(b).compareTo(key(a)));
}

List<Map<String, dynamic>> filterUploads(List<Map<String, dynamic>> rows, String? status) => status == null ? rows : [for (final r in rows) if ('${r['status'] ?? 'declined'}' == status) r];

/// Counts per status, for the filter chips.
Map<String, int> uploadCounts(Iterable<Map<String, dynamic>> rows) {
  final out = {for (final s in uploadStatuses) s: 0};
  for (final r in rows) {
    final s = '${r['status'] ?? 'declined'}';
    out[s] = (out[s] ?? 0) + 1;
  }
  return out;
}
