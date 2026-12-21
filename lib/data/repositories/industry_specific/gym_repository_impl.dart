import '../../../services/business_documents.dart';
import 'gym_repository.dart';

/// Gym data stored through the ManageCare API (business documents).
/// Replaces the former Firestore implementation; the interface is unchanged.
class GymRepositoryImpl implements GymRepository {
  final String businessId;

  GymRepositoryImpl({required this.businessId});

  BusinessDocs _c(String name) => BusinessDocs(businessId, name);

  /// Saves with the given id when there is one, otherwise lets the server pick.
  Future<void> _save(String collection, Map<String, dynamic> data) async {
    final docs = _c(collection);
    final id = (data['id'] as String?) ?? '';
    if (id.isNotEmpty) {
      await docs.set(id, data);
    } else {
      await docs.add(data);
    }
  }

  // --- Members ---
  @override
  Future<void> saveMember(Map<String, dynamic> member) async {
    await _c('gym_members').add(member);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchMembers() => _c('gym_members').list();

  @override
  Future<void> updateMember(String id, Map<String, dynamic> data) =>
      _c('gym_members').merge(id, data);

  @override
  Future<void> deleteMember(String id) => _c('gym_members').delete(id);

  // --- Classes and bookings ---
  @override
  Future<void> saveClass(Map<String, dynamic> classData) async {
    await _c('gym_classes').add(classData);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchClasses() => _c('gym_classes').list();

  @override
  Future<void> saveBooking(Map<String, dynamic> booking) async {
    await _c('gym_bookings').add(booking);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchBookings() => _c('gym_bookings').list();

  // --- Trainers ---
  @override
  Future<void> saveTrainer(Map<String, dynamic> trainer) async {
    await _c('gym_trainers').add(trainer);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchTrainers() => _c('gym_trainers').list();

  @override
  Future<void> updateTrainer(String id, Map<String, dynamic> data) =>
      _c('gym_trainers').merge(id, data);

  @override
  Future<void> deleteTrainer(String id) => _c('gym_trainers').delete(id);

  // --- Plans ---
  @override
  Future<void> savePlan(Map<String, dynamic> plan) => _save('gym_plans', plan);

  @override
  Future<List<Map<String, dynamic>>> fetchPlans() =>
      _c('gym_plans').list(orderBy: 'price');

  @override
  Future<void> updatePlan(String id, Map<String, dynamic> data) =>
      _c('gym_plans').merge(id, data);

  @override
  Future<void> deletePlan(String id) => _c('gym_plans').delete(id);

  // --- Payments ---
  @override
  Future<void> savePayment(Map<String, dynamic> payment) async {
    await _c('gym_payments').add(payment);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchPayments() =>
      _c('gym_payments').list(orderBy: 'timestamp', descending: true);

  // --- Equipment ---
  @override
  Future<void> saveEquipment(Map<String, dynamic> equipment) async {
    await _c('gym_equipment').add(equipment);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchEquipment() =>
      _c('gym_equipment').list();

  @override
  Future<void> updateEquipment(String id, Map<String, dynamic> data) =>
      _c('gym_equipment').merge(id, data);

  @override
  Future<void> deleteEquipment(String id) => _c('gym_equipment').delete(id);

  // --- Attendance ---
  @override
  Future<void> saveAttendanceRecord(Map<String, dynamic> record) async {
    await _c('gym_attendance').add(record);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchAttendanceRecords() =>
      _c('gym_attendance').list(orderBy: 'checkInTime', descending: true);

  @override
  Future<void> updateAttendanceRecord(String id, Map<String, dynamic> data) =>
      _c('gym_attendance').merge(id, data);

  @override
  Future<void> deleteAttendanceRecord(String id) =>
      _c('gym_attendance').delete(id);

  // --- Measurements ---
  @override
  Future<void> saveMeasurement(Map<String, dynamic> measurement) async {
    await _c('gym_measurements').add(measurement);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchMeasurements() =>
      _c('gym_measurements').list(orderBy: 'date', descending: true);

  @override
  Future<void> updateMeasurement(String id, Map<String, dynamic> data) =>
      _c('gym_measurements').merge(id, data);

  @override
  Future<void> deleteMeasurement(String id) => _c('gym_measurements').delete(id);

  // --- Goals ---
  @override
  Future<void> saveGoal(Map<String, dynamic> goal) async {
    await _c('gym_goals').add(goal);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchGoals() =>
      _c('gym_goals').list(orderBy: 'createdAt', descending: true);

  @override
  Future<void> updateGoal(String id, Map<String, dynamic> data) =>
      _c('gym_goals').merge(id, data);

  @override
  Future<void> deleteGoal(String id) => _c('gym_goals').delete(id);
}
