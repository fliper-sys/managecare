import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:business_manager/core/utils/datetime_utils.dart';
import 'package:business_manager/services/business_reminder_service.dart';
import 'package:business_manager/services/whatsapp_service.dart';
import 'package:business_manager/services/managecare_api_client.dart';
import 'dart:convert';
import '../../../../data/local/database_helper.dart';
import '../../../../core/utils/connectivity_helper.dart';

// ==================== MODELS ====================

class BarberShopService {
  final String id;
  final String name;
  final String description;
  final double price;
  final int durationMinutes;
  final String category; // haircut, beard, shaving, coloring, styling
  final String? imageUrl;
  final bool isActive;
  final DateTime createdAt;

  BarberShopService({
    required this.id,
    required this.name,
    required this.description,
    required this.price,
    required this.durationMinutes,
    required this.category,
    this.imageUrl,
    this.isActive = true,
    required this.createdAt,
  });

  BarberShopService.fromJson(Map<String, dynamic> json)
      : id = json['id'] ?? '',
        name = json['name'] ?? '',
        description = json['description'] ?? '',
        price = (json['price'] ?? 0).toDouble(),
        durationMinutes = json['durationMinutes'] ?? 30,
        category = json['category'] ?? 'haircut',
        imageUrl = json['imageUrl'],
        isActive = json['isActive'] ?? true,
        createdAt = parseTimestamp(json['createdAt']);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'price': price,
        'durationMinutes': durationMinutes,
        'category': category,
        'imageUrl': imageUrl,
        'isActive': isActive,
        'createdAt': Timestamp.fromDate(createdAt),
      };

  BarberShopService copyWith({
    String? name,
    String? description,
    double? price,
    int? durationMinutes,
    String? category,
    String? imageUrl,
    bool? isActive,
  }) =>
      BarberShopService(
        id: id,
        name: name ?? this.name,
        description: description ?? this.description,
        price: price ?? this.price,
        durationMinutes: durationMinutes ?? this.durationMinutes,
        category: category ?? this.category,
        imageUrl: imageUrl ?? this.imageUrl,
        isActive: isActive ?? this.isActive,
        createdAt: createdAt,
      );
}

class BarberShopAppointment {
  final String id;
  final String clientName;
  final String clientPhone;
  final String serviceId;
  final String serviceName;
  final double servicePrice;
  final String barberId;
  final String barberName;
  final DateTime appointmentTime;
  final int durationMinutes;
  final String status; // pending, confirmed, completed, cancelled
  final String? notes;
  final double? amountPaid;
  final String? paymentMethod;
  final DateTime createdAt;

  BarberShopAppointment({
    required this.id,
    required this.clientName,
    required this.clientPhone,
    required this.serviceId,
    required this.serviceName,
    required this.servicePrice,
    required this.barberId,
    required this.barberName,
    required this.appointmentTime,
    required this.durationMinutes,
    required this.status,
    this.notes,
    this.amountPaid,
    this.paymentMethod,
    required this.createdAt,
  });

  BarberShopAppointment.fromJson(Map<String, dynamic> json)
      : id = json['id'] ?? '',
        clientName = json['clientName'] ?? '',
        clientPhone = json['clientPhone'] ?? '',
        serviceId = json['serviceId'] ?? '',
        serviceName = json['serviceName'] ?? '',
        servicePrice = (json['servicePrice'] ?? 0).toDouble(),
        barberId = json['barberId'] ?? '',
        barberName = json['barberName'] ?? '',
        appointmentTime = parseTimestamp(json['appointmentTime']).toLocal(),
        durationMinutes = json['durationMinutes'] ?? 30,
        status = json['status'] ?? 'pending',
        notes = json['notes'],
        amountPaid = json['amountPaid']?.toDouble(),
        paymentMethod = json['paymentMethod'],
        createdAt = (json['createdAt'] == null)
            ? DateTime.now().toLocal()
            : parseTimestamp(json['createdAt']).toLocal();

  Map<String, dynamic> toJson() => {
        'id': id,
        'clientName': clientName,
        'clientPhone': clientPhone,
        'serviceId': serviceId,
        'serviceName': serviceName,
        'servicePrice': servicePrice,
        'barberId': barberId,
        'barberName': barberName,
        'appointmentTime': Timestamp.fromDate(appointmentTime),
        'durationMinutes': durationMinutes,
        'status': status,
        'notes': notes,
        'amountPaid': amountPaid,
        'paymentMethod': paymentMethod,
        'createdAt': Timestamp.fromDate(createdAt),
      };

  BarberShopAppointment copyWith({
    String? status,
    double? amountPaid,
    String? paymentMethod,
  }) =>
      BarberShopAppointment(
        id: id,
        clientName: clientName,
        clientPhone: clientPhone,
        serviceId: serviceId,
        serviceName: serviceName,
        servicePrice: servicePrice,
        barberId: barberId,
        barberName: barberName,
        appointmentTime: appointmentTime,
        durationMinutes: durationMinutes,
        status: status ?? this.status,
        notes: notes,
        amountPaid: amountPaid ?? this.amountPaid,
        paymentMethod: paymentMethod ?? this.paymentMethod,
        createdAt: createdAt,
      );
}

class Barber {
  final String id;
  final String name;
  final String email;
  final String? phone;
  final String specialization; // general, senior, master
  final List<String> serviceIds;
  final double? commissionPercentage;
  final bool isActive;
  final DateTime createdAt;

  Barber({
    required this.id,
    required this.name,
    required this.email,
    this.phone,
    required this.specialization,
    required this.serviceIds,
    this.commissionPercentage,
    this.isActive = true,
    required this.createdAt,
  });

  Barber.fromJson(Map<String, dynamic> json)
      : id = json['id'] ?? '',
        name = json['name'] ?? '',
        email = json['email'] ?? '',
        phone = json['phone'],
        specialization = json['specialization'] ?? 'general',
        serviceIds = List<String>.from(json['serviceIds'] ?? []),
        commissionPercentage = (json['commissionPercentage'] ?? 0).toDouble(),
        isActive = json['isActive'] ?? true,
        createdAt = parseTimestamp(json['createdAt']);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'phone': phone,
        'specialization': specialization,
        'serviceIds': serviceIds,
        'commissionPercentage': commissionPercentage,
        'isActive': isActive,
        'createdAt': Timestamp.fromDate(createdAt),
      };
}

class BarberShopSale {
  final String id;
  final String appointmentId;
  final String clientName;
  final List<Map<String, dynamic>> services;
  final double subtotal;
  final double tax;
  final double total;
  final List<Map<String, dynamic>>? payments;
  final String paymentMethod;
  final String barberId;
  final String barberName;
  final DateTime saleDate;

  BarberShopSale({
    required this.id,
    required this.appointmentId,
    required this.clientName,
    required this.services,
    required this.subtotal,
    required this.tax,
    required this.total,
    this.payments,
    required this.paymentMethod,
    required this.barberId,
    required this.barberName,
    required this.saleDate,
  });

  BarberShopSale.fromJson(Map<String, dynamic> json)
      : id = json['id'] ?? '',
        appointmentId = json['appointmentId'] ?? '',
        clientName = json['clientName'] ?? '',
        services = List<Map<String, dynamic>>.from(json['services'] ?? []),
        subtotal = (json['subtotal'] ?? 0).toDouble(),
        tax = (json['tax'] ?? 0).toDouble(),
        total = (json['total'] ?? 0).toDouble(),
        payments = (json['payments'] as List<dynamic>?)
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .toList(),
        paymentMethod = json['paymentMethod'] ?? (json['payments'] != null && (json['payments'] as List).isNotEmpty ? (json['payments'][0]['method'] ?? 'cash') : 'cash'),
        barberId = json['barberId'] ?? '',
        barberName = json['barberName'] ?? '',
        saleDate = parseTimestamp(json['saleDate']).toLocal();

  Map<String, dynamic> toJson() => {
        'id': id,
        'appointmentId': appointmentId,
        'clientName': clientName,
        'services': services,
        'subtotal': subtotal,
        'tax': tax,
        'total': total,
        'payments': payments,
        'paymentMethod': paymentMethod,
        'barberId': barberId,
        'barberName': barberName,
        'saleDate': Timestamp.fromDate(saleDate),
      };
}

// ==================== PROVIDER ====================

double _num(dynamic v) => double.tryParse('${v ?? 0}') ?? 0;

DateTime _date(dynamic v) =>
    DateTime.tryParse('${v ?? ''}')?.toLocal() ?? DateTime.now();

BarberShopService _serviceFromApi(Map<String, dynamic> j) => BarberShopService(
      id: '${j['id'] ?? ''}',
      name: '${j['name'] ?? ''}',
      description: '${j['description'] ?? ''}',
      price: _num(j['price']),
      durationMinutes: (j['duration_minutes'] as num?)?.toInt() ?? 30,
      category: '${j['category'] ?? 'haircut'}',
      imageUrl: j['image_url'] as String?,
      isActive: j['is_active'] as bool? ?? true,
      createdAt: _date(j['created_at']),
    );

Barber _barberFromApi(Map<String, dynamic> j) => Barber(
      id: '${j['id'] ?? ''}',
      name: '${j['name'] ?? ''}',
      email: '${j['email'] ?? ''}',
      phone: j['phone'] as String?,
      specialization: '${j['specialization'] ?? 'general'}',
      serviceIds: List<String>.from((j['service_ids'] as List?) ?? const []),
      commissionPercentage: _num(j['commission_percentage']),
      isActive: j['is_active'] as bool? ?? true,
      createdAt: _date(j['created_at']),
    );

BarberShopAppointment _appointmentFromApi(Map<String, dynamic> j) =>
    BarberShopAppointment(
      id: '${j['id'] ?? ''}',
      clientName: '${j['client_name'] ?? ''}',
      clientPhone: '${j['client_phone'] ?? ''}',
      serviceId: '${j['service_id'] ?? ''}',
      serviceName: '${j['service_name'] ?? ''}',
      servicePrice: _num(j['service_price']),
      barberId: '${j['staff_id'] ?? ''}',
      barberName: '${j['staff_name'] ?? ''}',
      appointmentTime: _date(j['appointment_time']),
      durationMinutes: (j['duration_minutes'] as num?)?.toInt() ?? 30,
      status: '${j['status'] ?? 'pending'}',
      notes: j['notes'] as String?,
      amountPaid: j['amount_paid'] == null ? null : _num(j['amount_paid']),
      paymentMethod: j['payment_method'] as String?,
      createdAt: _date(j['created_at']),
    );

class BarberShopProvider extends ChangeNotifier {
  final ManagecareApiClient _api = ManagecareApiClient.instance;
  final FirebaseFirestore? _firestore;
  String? _businessId;

  BarberShopProvider({FirebaseFirestore? firestore}) : _firestore = firestore;

  FirebaseFirestore get _fs => _firestore ?? FirebaseFirestore.instance;

  List<BarberShopService> _services = [];
  List<BarberShopAppointment> _appointments = [];
  List<Barber> _barbers = [];
  List<BarberShopSale> _sales = [];
  String? _errorMessage;

  // Getters
  List<BarberShopService> get services => _services;
  List<BarberShopAppointment> get appointments => _appointments;
  List<Barber> get barbers => _barbers;
  List<BarberShopSale> get sales => _sales;
  String? get errorMessage => _errorMessage;
  bool get hasBusinessContext => _businessId != null && _businessId!.isNotEmpty;

  void setBusinessId(String businessId) {
    if (_businessId != null && _businessId == businessId) return;
    _businessId = businessId;
    // Load relevant data for this business context
    loadServices();
    loadBarbers();
    loadAppointments();
    loadSales();
    notifyListeners();
  }

  // ==================== SERVICES ====================

  Future<void> loadServices() async {
    if (!hasBusinessContext) return;
    try {
      final rows = await _api.get('/api/appointments/$_businessId/services');
      _services = (rows as List)
          .map((r) => _serviceFromApi(Map<String, dynamic>.from(r as Map)))
          .toList();
      _errorMessage = null;
    } catch (e) {
      _errorMessage = e.toString();
    }
    notifyListeners();
  }

  Map<String, dynamic> _serviceBody(BarberShopService s) => {
        'name': s.name,
        'description': s.description,
        'price': s.price,
        'duration_minutes': s.durationMinutes,
        'category': s.category,
        if (s.imageUrl != null) 'image_url': s.imageUrl,
        'is_active': s.isActive,
      };

  Future<void> addService(BarberShopService service) async {
    if (!hasBusinessContext) {
      _errorMessage = 'No business selected';
      notifyListeners();
      return;
    }
    try {
      // The server assigns the id; the client-generated one is ignored.
      await _api.post('/api/appointments/$_businessId/services',
          body: _serviceBody(service));
      await loadServices();
      return;
    } catch (e) {
      _errorMessage = e.toString();
    }
    notifyListeners();
  }

  Future<void> updateService(BarberShopService service) async {
    if (!hasBusinessContext) return;
    try {
      await _api.put('/api/appointments/$_businessId/services/${service.id}',
          body: _serviceBody(service));
      final index = _services.indexWhere((s) => s.id == service.id);
      if (index >= 0) _services[index] = service;
      _errorMessage = null;
    } catch (e) {
      _errorMessage = e.toString();
    }
    notifyListeners();
  }

  Future<void> deleteService(String serviceId) async {
    if (!hasBusinessContext) return;
    try {
      await _api.delete('/api/appointments/$_businessId/services/$serviceId');
      _services.removeWhere((s) => s.id == serviceId);
      _errorMessage = null;
    } catch (e) {
      _errorMessage = e.toString();
    }
    notifyListeners();
  }

  // ==================== APPOINTMENTS ====================

  Future<void> loadAppointments() async {
    if (!hasBusinessContext) return;
    try {
      final rows = await _api.get('/api/appointments/$_businessId');
      _appointments = (rows as List)
          .map((r) => _appointmentFromApi(Map<String, dynamic>.from(r as Map)))
          .toList()
        ..sort((a, b) => b.appointmentTime.compareTo(a.appointmentTime));
      _errorMessage = null;
    } catch (e) {
      _errorMessage = e.toString();
    }
    notifyListeners();
  }

  Future<bool> createAppointment(BarberShopAppointment appointment) async {
    if (_businessId == null || _businessId!.isEmpty) {
      _errorMessage = 'No business selected';
      notifyListeners();
      return false;
    }

    try {
      // Price, service name and duration come from the catalogue on the
      // server. A barber who is already booked then is rejected (409).
      final row = await _api.post('/api/appointments/$_businessId', body: {
        'client_name': appointment.clientName,
        'client_phone': appointment.clientPhone,
        'service_id': appointment.serviceId,
        if (appointment.barberId.isNotEmpty) 'staff_id': appointment.barberId,
        'appointment_time':
            appointment.appointmentTime.toUtc().toIso8601String(),
        'duration_minutes': appointment.durationMinutes,
        if (appointment.notes != null && appointment.notes!.isNotEmpty)
          'notes': appointment.notes,
      });
      final saved = _appointmentFromApi(Map<String, dynamic>.from(row as Map));
      await loadAppointments();

      // Schedule a fuller reminder set for operational follow-up.
      try {
        await _scheduleAppointmentReminders(saved);
      } catch (_) {}
      _errorMessage = null;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<void> _scheduleAppointmentReminders(BarberShopAppointment appointment) async {
    if (_businessId == null) return;
    await BusinessReminderService.instance.scheduleBarberBookingReminders(
      businessId: _businessId!,
      appointmentId: appointment.id,
      clientName: appointment.clientName,
      serviceName: appointment.serviceName,
      barberName: appointment.barberName,
      appointmentTime: appointment.appointmentTime,
    );
  }

  /// Build and return per-customer messages for pending barber bookings.
  List<Map<String, String>> buildPendingBookingMessages() {
    final now = DateTime.now();
    final targets = <Map<String, String>>[];
    for (final a in _appointments) {
      if ((a.status == 'pending' || a.status == 'confirmed') && a.appointmentTime.isAfter(now)) {
        final when = a.appointmentTime.toLocal().toString().split('.').first;
        final msg = 'Hello ${a.clientName}, reminder: your appointment for ${a.serviceName} with ${a.barberName} is on $when. Reply to confirm or contact us to reschedule.';
        if (a.clientPhone.trim().isNotEmpty) {
          targets.add({'phone': a.clientPhone.trim(), 'message': msg});
        }
      }
    }
    return targets;
  }

  Future<bool> sendWhatsAppToPendingBookings() async {
    if (_businessId == null) return false;
    final targets = buildPendingBookingMessages();
    final phones = targets.map((t) => t['phone']!).toList();
    if (phones.isEmpty) return false;
    final uniquePhones = phones.toSet().toList();
    final sample = targets.firstWhere((t) => t['phone'] == uniquePhones.first)['message'] ?? '';
    final svc = WhatsAppService();
    return await svc.sendTextToNumbers(businessId: _businessId!, toNumbers: uniquePhones, message: sample);
  }

  String buildDailyCompletedBookingsReport({DateTime? date}) {
    final d = date ?? DateTime.now();
    final start = DateTime(d.year, d.month, d.day);
    final end = start.add(Duration(days: 1));
    final completed = _appointments.where((a) => a.status == 'completed' && a.appointmentTime.isAfter(start) && a.appointmentTime.isBefore(end)).toList();
    final lines = <String>[];
    for (var i = 0; i < completed.length; i++) {
      final a = completed[i];
      final when = a.appointmentTime.toLocal().toString().split('.').first;
      lines.add(
        '${i + 1}. ${a.clientName} - ${a.serviceName} - ${a.barberName} - $when - NGN ${(a.amountPaid ?? 0).toStringAsFixed(2)}',
      );
    }
    final header = 'Completed bookings for ${start.toLocal().toIso8601String().split('T').first}: ${completed.length}';
    return [header, ...lines].join('\n');
  }

  Future<bool> sendDailyCompletedBookingsReportViaWhatsApp({required String businessOwnerNumber, DateTime? date}) async {
    if (_businessId == null) return false;
    final report = buildDailyCompletedBookingsReport(date: date);
    final svc = WhatsAppService();
    return await svc.sendTextToNumbers(businessId: _businessId!, toNumbers: [businessOwnerNumber], message: report);
  }

  /// Send the daily completed bookings report to configured business owner(s).
  Future<bool> sendDailyCompletedBookingsReportToOwners({DateTime? date}) async {
    if (_businessId == null) return false;
    final report = buildDailyCompletedBookingsReport(date: date);
    final svc = WhatsAppService();
    return await svc.sendTextToOwners(businessId: _businessId!, message: report);
  }

  Future<void> updateAppointmentStatus(
      String appointmentId, String newStatus) async {
    try {
      if (!hasBusinessContext) {
        _errorMessage = 'No business selected';
        notifyListeners();
        return;
      }
      await _api.patch('/api/appointments/$_businessId/$appointmentId',
          body: {'status': newStatus});

      final index = _appointments.indexWhere((a) => a.id == appointmentId);
      if (index >= 0) {
        _appointments[index] = _appointments[index].copyWith(status: newStatus);
      }
      _errorMessage = null;
      notifyListeners();
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
    }
  }

  Future<void> completeAppointment(
      String appointmentId, double amountPaid, String paymentMethod, {List<Map<String, dynamic>>? payments}) async {
    try {
      if (!hasBusinessContext) {
        _errorMessage = 'No business selected';
        notifyListeners();
        return;
      }
      await _api.patch('/api/appointments/$_businessId/$appointmentId', body: {
        'status': 'completed',
        'amount_paid': amountPaid,
        'payment_method': paymentMethod,
      });

      final index = _appointments.indexWhere((a) => a.id == appointmentId);
      if (index >= 0) {
        _appointments[index] = _appointments[index].copyWith(
          status: 'completed',
          amountPaid: amountPaid,
          paymentMethod: paymentMethod,
        );
      }
      // create a sale record for the completed appointment so payments and reports can use it
      try {
        final appt = _appointments.firstWhere((a) => a.id == appointmentId);
        final calculatedTotal = (payments != null && payments.isNotEmpty)
            ? payments.fold<double>(0.0, (s, p) => s + ((p['amount'] as num?)?.toDouble() ?? 0.0))
            : amountPaid;

        final sale = BarberShopSale(
          id: appointmentId + '-sale',
          appointmentId: appointmentId,
          clientName: appt.clientName,
          services: [
            {
              'serviceId': appt.serviceId,
              'serviceName': appt.serviceName,
              'price': appt.servicePrice,
            }
          ],
          subtotal: appt.servicePrice,
          tax: 0.0,
          total: calculatedTotal,
          payments: payments,
          paymentMethod: paymentMethod,
          barberId: appt.barberId,
          barberName: appt.barberName,
          saleDate: DateTime.now(),
        );

        await recordSale(sale);
      } catch (_) {
        // best-effort: don't fail the appointment completion if sale creation fails
      }

      _errorMessage = null;
      notifyListeners();
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
    }
  }

  // ==================== BARBERS ====================

  Future<void> loadBarbers() async {
    if (!hasBusinessContext) return;
    try {
      final rows = await _api.get('/api/appointments/$_businessId/staff');
      _barbers = (rows as List)
          .map((r) => _barberFromApi(Map<String, dynamic>.from(r as Map)))
          .where((b) => b.isActive)
          .toList();
      _errorMessage = null;
    } catch (e) {
      _errorMessage = e.toString();
    }
    notifyListeners();
  }

  Map<String, dynamic> _barberBody(Barber b) => {
        'name': b.name,
        if (b.email.isNotEmpty) 'email': b.email,
        if (b.phone != null && b.phone!.isNotEmpty) 'phone': b.phone,
        'specialization': b.specialization,
        'service_ids': b.serviceIds,
        'commission_percentage': b.commissionPercentage ?? 0,
        'is_active': b.isActive,
      };

  Future<void> addBarber(Barber barber) async {
    if (!hasBusinessContext) {
      _errorMessage = 'No business selected';
      notifyListeners();
      return;
    }
    try {
      await _api.post('/api/appointments/$_businessId/staff',
          body: _barberBody(barber));
      await loadBarbers();
      return;
    } catch (e) {
      _errorMessage = e.toString();
    }
    notifyListeners();
  }

  Future<void> updateBarber(Barber barber) async {
    if (!hasBusinessContext) {
      _errorMessage = 'No business selected';
      notifyListeners();
      return;
    }
    try {
      await _api.put('/api/appointments/$_businessId/staff/${barber.id}',
          body: _barberBody(barber));
      final index = _barbers.indexWhere((b) => b.id == barber.id);
      if (index >= 0) {
        _barbers[index] = barber;
      } else {
        _barbers.add(barber);
      }
      _errorMessage = null;
    } catch (e) {
      _errorMessage = e.toString();
    }
    notifyListeners();
  }

  /// Soft delete: keeps past appointments linked to the barber.
  Future<void> deleteBarber(String barberId) async {
    if (!hasBusinessContext) {
      _errorMessage = 'No business selected';
      notifyListeners();
      return;
    }
    try {
      await _api.put('/api/appointments/$_businessId/staff/$barberId',
          body: {'is_active': false});
      _barbers.removeWhere((b) => b.id == barberId);
      _errorMessage = null;
    } catch (e) {
      _errorMessage = e.toString();
    }
    notifyListeners();
  }

  // ==================== SALES ====================

  Future<void> loadSales() async {
    if (!hasBusinessContext) {
      _sales = [];
      notifyListeners();
      return;
    }
    try {
      final snapshot = await _fs
          .collection('businesses')
          .doc(_businessId)
          .collection('sales')
          .orderBy('saleDate', descending: true)
          .get();

      _sales = snapshot.docs
          .map((doc) => BarberShopSale.fromJson({...doc.data(), 'id': doc.id}))
          .toList();

      // Merge local DB sales for offline records that may not be in Firestore yet
      try {
        DatabaseHelper? db;
        try {
          db = DatabaseHelper.instance;
        } catch (_) {
          db = null;
        }

        if (db != null) {
          final rows = await db.query('sales', where: 'businessId = ?', whereArgs: [_businessId], orderBy: 'createdAt DESC');
          for (final r in rows) {
            final id = r['id'] as String;
            if (_sales.any((s) => s.id == id)) continue;

            // build services from sale_items
            final items = await db.query('sale_items', where: 'saleId = ?', whereArgs: [id]);
            final services = items.map((it) => {
              'serviceId': it['productId'],
              'serviceName': it['productName'],
              'price': (it['unitPrice'] as num).toDouble()
            }).toList();

            final notesRaw = r['notes'] as String?;
            Map<String, dynamic> notes = {};
            try {
              if (notesRaw != null) notes = Map<String, dynamic>.from(jsonDecode(notesRaw));
            } catch (_) {}

            final payments = (notes['payments'] is List) ? List<Map<String, dynamic>>.from(notes['payments']) : null;
            final barberId = notes['barberId'] as String? ?? '';

            final sale = BarberShopSale(
              id: id,
              appointmentId: '',
              clientName: r['customerId'] ?? '',
              services: services,
              subtotal: (r['finalAmount'] as num?)?.toDouble() ?? (services.fold<double>(0.0, (s, e) => s + ((e['price'] ?? 0) as num).toDouble())),
              tax: (r['taxAmount'] as num?)?.toDouble() ?? 0.0,
              total: (r['finalAmount'] as num?)?.toDouble() ?? (r['totalAmount'] as num?)?.toDouble() ?? 0.0,
              payments: payments,
              paymentMethod: r['paymentMethod'] as String? ?? 'unknown',
              barberId: barberId,
              barberName: '',
              saleDate: DateTime.tryParse(r['createdAt'] as String? ?? '') ?? DateTime.now(),
            );

            _sales.insert(0, sale);
          }
        }
      } catch (_) {}

      _errorMessage = null;
      notifyListeners();
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
    }
  }

  /// Records a completed barber shop sale. Returns true if the sale had to
  /// be stored offline (queued for sync), false when it uploaded to
  /// Firestore immediately.
  Future<bool> recordSale(BarberShopSale sale) async {
    if (!hasBusinessContext) {
      _errorMessage = 'No business selected';
      notifyListeners();
      return false;
    }

    // Check connectivity up front rather than relying on the Firestore
    // write to throw — with offline persistence enabled, writes resolve
    // locally without an exception even with no network, which previously
    // meant this method never noticed it was offline: the sale looked
    // "recorded" but silently sat in Firestore's local cache with no
    // pending-sync indicator and no local queue entry.
    final hasNetwork = await ConnectivityHelper.hasInternetConnection();
    if (!hasNetwork) {
      debugPrint('[BarberShopProvider] No network detected, saving sale offline');
      return await _saveSaleOffline(sale);
    }

    try {
      final data = {
        ...sale.toJson(),
        'businessId': _businessId,
        'status': 'completed',
        'customerName': sale.clientName,
        'category': 'Barber Shop',
        'industry': 'barber_shop',
        'totalAmount': sale.total,
        'finalAmount': sale.total,
        'createdAt': Timestamp.fromDate(sale.saleDate),
      };

      await _fs
          .collection('businesses')
          .doc(_businessId)
          .collection('sales')
          .doc(sale.id)
          .set(data);

      // Also write top-level mirror for easier lookup by id (best-effort)
      try {
        await _fs.collection('sales').doc(sale.id).set({...data, 'businessId': _businessId});
      } catch (_) {}

      _sales.insert(0, sale);
      await _persistSaleLocally(sale, syncStatus: 'synced');

      _errorMessage = null;
      notifyListeners();
      return false; // uploaded successfully
    } catch (e) {
      debugPrint('[BarberShopProvider] Firestore write failed, saving locally: $e');
      return await _saveSaleOffline(sale);
    }
  }

  /// Persists a sale to the local database and queues it for sync when
  /// connectivity returns. Used both when we already know we're offline and
  /// as a fallback if a Firestore write unexpectedly fails.
  Future<bool> _saveSaleOffline(BarberShopSale sale) async {
    final persisted = await _persistSaleLocally(sale, syncStatus: 'pending');
    if (!persisted) {
      // Neither Firestore nor the local DB captured this sale — it isn't
      // recorded anywhere. Surface that clearly instead of reporting
      // "saved offline" for a sale that was actually lost.
      _errorMessage = 'Failed to save sale — please retry.';
      notifyListeners();
      throw Exception(_errorMessage);
    }
    try {
      final db = DatabaseHelper.instance;
      await db.addToSyncQueue(entityType: 'sale', entityId: sale.id, action: 'create', data: {...sale.toJson(), 'id': sale.id});
    } catch (_) {}

    _sales.insert(0, sale);
    _errorMessage = null;
    notifyListeners();
    return true; // saved offline
  }

  /// Returns true if the sale row (and all of its service line items) was
  /// written successfully. On a partial failure (sale row written but items
  /// didn't finish), rolls back the sale row too rather than leave a
  /// half-written record that would sync with missing services.
  Future<bool> _persistSaleLocally(BarberShopSale sale, {required String syncStatus}) async {
    DatabaseHelper? db;
    try {
      db = DatabaseHelper.instance;
    } catch (_) {
      db = null;
    }
    if (db == null) return false;

    final local = {
      'id': sale.id,
      'businessId': _businessId,
      'customerId': null,
      'totalAmount': sale.total,
      'discountAmount': 0.0,
      'taxAmount': sale.tax,
      'finalAmount': sale.total,
      'paymentMethod': sale.paymentMethod,
      'status': 'completed',
      'notes': jsonEncode({'barberId': sale.barberId, 'payments': sale.payments}),
      'createdBy': '',
      'createdAt': sale.saleDate.toIso8601String(),
      'syncStatus': syncStatus,
    };

    try {
      await db.insert('sales', local);
    } catch (e) {
      debugPrint('[BarberShopProvider] Failed to persist sale locally: $e');
      return false;
    }

    try {
      // insert sale items for services
      for (final sv in sale.services) {
        final itemId = '${sale.id}-${sv['serviceId']}';
        final itemData = {
          'id': itemId,
          'saleId': sale.id,
          'productId': sv['serviceId'],
          'productName': sv['serviceName'],
          'quantity': 1,
          'unitPrice': sv['price'],
          'discount': 0.0,
          'total': sv['price'],
        };
        await db.insert('sale_items', itemData);
      }
      return true;
    } catch (e) {
      debugPrint('[BarberShopProvider] Failed to persist sale items, rolling back sale ${sale.id}: $e');
      try {
        await db.delete('sale_items', where: 'saleId = ?', whereArgs: [sale.id]);
        await db.delete('sales', where: 'id = ?', whereArgs: [sale.id]);
      } catch (_) {}
      return false;
    }
  }

  /// Get sales by payment method within date range
  Future<List<BarberShopSale>> getSalesByPaymentMethod(String method, DateTime start, DateTime end) async {
    try {
      final snapshot = await _fs
          .collection('businesses')
          .doc(_businessId)
          .collection('sales')
          .where('paymentMethod', isEqualTo: method)
          .where('saleDate', isGreaterThanOrEqualTo: start)
          .where('saleDate', isLessThanOrEqualTo: end)
          .get();

      return snapshot.docs.map((d) => BarberShopSale.fromJson(d.data())).toList();
    } catch (e) {
      return [];
    }
  }

  /// Get sales grouped by barber (simple list) for reporting
  Future<List<BarberShopSale>> getSalesByBarber(String barberId, DateTime start, DateTime end) async {
    try {
      final snapshot = await _fs
          .collection('businesses')
          .doc(_businessId)
          .collection('sales')
          .where('barberId', isEqualTo: barberId)
          .where('saleDate', isGreaterThanOrEqualTo: start)
          .where('saleDate', isLessThanOrEqualTo: end)
          .get();

      return snapshot.docs.map((d) => BarberShopSale.fromJson(d.data())).toList();
    } catch (e) {
      return [];
    }
  }

  // ==================== UTILITIES ====================

  List<BarberShopAppointment> getUpcomingAppointments() {
    return _appointments
        .where((a) =>
            a.status != 'cancelled' &&
            a.appointmentTime.isAfter(DateTime.now()))
        .toList();
  }

  List<BarberShopAppointment> getTodayAppointments() {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    final end = start.add(const Duration(days: 1));
    return _appointments.where((a) {
      final t = a.appointmentTime.toLocal();
      final inRange = (t.isAtSameMomentAs(start) || (t.isAfter(start) && t.isBefore(end)));
      return inRange && a.status != 'cancelled';
    }).toList();
  }

  double getTodayRevenue() {
    return _sales.where((s) {
      final now = DateTime.now();
      return s.saleDate.day == now.day &&
          s.saleDate.month == now.month &&
          s.saleDate.year == now.year;
    }).fold(0, (sum, sale) => sum + sale.total);
  }

  double getMonthlyRevenue() {
    final now = DateTime.now();
    return _sales
        .where(
            (s) => s.saleDate.month == now.month && s.saleDate.year == now.year)
        .fold(0, (sum, sale) => sum + sale.total);
  }

  int getTotalAppointments() => _appointments.length;

  int getCompletedAppointments() =>
      _appointments.where((a) => a.status == 'completed').length;

  double getAverageServicePrice() {
    if (_services.isEmpty) return 0;
    return _services.fold(0.0, (sum, s) => sum + s.price) / _services.length;
  }

  /// Test helper to set appointments list directly (used by unit tests)
  @visibleForTesting
  void setAppointmentsForTesting(List<BarberShopAppointment> appts) {
    _appointments = appts;
    notifyListeners();
  }

  /// Commission helpers
  double getBarberCommissionTotal(String barberId) {
    try {
      final barber = _barbers.firstWhere((b) => b.id == barberId);
      final pct = barber.commissionPercentage ?? 0.0;
      if (pct <= 0.0) return 0.0;
      final total = _sales
          .where((s) => s.barberId == barberId)
          .fold(0.0, (sum, sale) {
            final saleBase = sale.payments != null && sale.payments!.isNotEmpty
                ? sale.payments!.fold<double>(
                    0.0,
                    (s, p) => s + ((p['amount'] as num?)?.toDouble() ?? 0.0),
                  )
                : sale.total;
            return sum + (saleBase * (pct / 100.0));
          });
      return total;
    } catch (e) {
      return 0.0;
    }
  }

  double getTotalCommissionOwed() {
    double total = 0.0;
    for (final b in _barbers) {
      total += getBarberCommissionTotal(b.id);
    }
    return total;
  }

  int getBarberCompletedAppointmentsCount(String barberId) {
    return _appointments
        .where((a) => a.barberId == barberId && a.status == 'completed')
        .length;
  }

  double getBarberRevenueTotal(String barberId) {
    return _sales
        .where((s) => s.barberId == barberId)
        .fold(0.0, (sum, sale) => sum + sale.total);
  }
}

extension BarberCopyWith on Barber {
  Barber copyWith({
    String? name,
    String? email,
    String? phone,
    String? specialization,
    List<String>? serviceIds,
    double? commissionPercentage,
    bool? isActive,
  }) =>
      Barber(
        id: id,
        name: name ?? this.name,
        email: email ?? this.email,
        phone: phone ?? this.phone,
        specialization: specialization ?? this.specialization,
        serviceIds: serviceIds ?? this.serviceIds,
        commissionPercentage: commissionPercentage ?? this.commissionPercentage,
        isActive: isActive ?? this.isActive,
        createdAt: createdAt,
      );
}

/// Get today's sales total from Firestore sales collection
extension BarberShopProviderSales on BarberShopProvider {
  Future<double> getTodaysSalesTotal() async {
    try {
      if (_businessId == null || _businessId!.isEmpty) return 0.0;

      final now = DateTime.now();
      final startOfDay = DateTime(now.year, now.month, now.day);
      final endOfDay = DateTime(now.year, now.month, now.day, 23, 59, 59);

      double sumSales(QuerySnapshot<Map<String, dynamic>> snapshot) {
        var totalSales = 0.0;
        for (final doc in snapshot.docs) {
          final data = doc.data();
          if ((data['status'] as String?)?.toLowerCase() != 'completed') continue;
          final amount =
              (data['finalAmount'] as num?)?.toDouble() ??
              (data['totalAmount'] as num?)?.toDouble() ??
              (data['total'] as num?)?.toDouble() ??
              0.0;
          totalSales += amount;
        }
        return totalSales;
      }

      try {
        final snapshot = await _fs
            .collection('businesses')
            .doc(_businessId)
            .collection('sales')
            .where('saleDate', isGreaterThanOrEqualTo: Timestamp.fromDate(startOfDay))
            .where('saleDate', isLessThanOrEqualTo: Timestamp.fromDate(endOfDay))
            .where('status', isEqualTo: 'completed')
            .get();

        final totalSales = sumSales(snapshot);
        debugPrint("[BarberShopProvider] Today's sales total: NGN $totalSales");
        return totalSales;
      } catch (e) {
        final msg = e.toString();
        if (msg.contains('requires an index') || msg.contains('FAILED_PRECONDITION')) {
          try {
            debugPrint("[BarberShopProvider] Composite index required; falling back to createdAt/date-only query for today's sales");
            final fallback = await _fs
                .collection('businesses')
                .doc(_businessId)
                .collection('sales')
                .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(startOfDay))
                .where('createdAt', isLessThanOrEqualTo: Timestamp.fromDate(endOfDay))
                .get();

            final totalSales = sumSales(fallback);
            debugPrint("[BarberShopProvider] Today's sales total (fallback): NGN $totalSales");
            return totalSales;
          } catch (e2) {
            debugPrint("[BarberShopProvider] Fallback date-only query failed: $e2");
            return 0.0;
          }
        }

        debugPrint("[BarberShopProvider] Error fetching today's sales: $e");
        return 0.0;
      }
    } catch (e) {
      debugPrint("[BarberShopProvider] Error fetching today's sales: $e");
      return 0.0;
    }
  }
}


