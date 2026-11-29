import '../../../core/utils/worker_permissions.dart';
import '../../../providers/auth_provider.dart';

/// Who may refund or delete a sale on the v2 Retail screens: owners and
/// managers (and the full-access admin roles). Everyone else can still see
/// sales and print receipts.
bool canRefundOrDeleteSales(AuthProvider auth) =>
    auth.isOwnerUser || WorkerPermissions.canRefundOrDeleteSales(auth.currentUser?.role ?? '');

const String managersOnlyHint = 'Managers and owners only';
