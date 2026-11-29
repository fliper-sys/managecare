import '../../../core/utils/worker_permissions.dart';
import '../../../providers/auth_provider.dart';

/// Who may refund or delete a sale on the v2 Retail screens: owners and
/// managers (and the full-access admin roles). Everyone else can still see
/// sales and print receipts.
bool canRefundOrDeleteSales(AuthProvider auth) =>
    auth.isOwnerUser || WorkerPermissions.canRefundOrDeleteSales(auth.currentUser?.role ?? '');

const String managersOnlyHint = 'Managers and owners only';

/// Who may see the credit tracker, take repayments, write off debt and set
/// limits: the same people who may refund. Cashiers can still sell on credit
/// to a customer who has room.
bool canManageCredit(AuthProvider auth) => canRefundOrDeleteSales(auth);
