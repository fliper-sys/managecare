import 'package:flutter/material.dart';
import '../../../../data/repositories/sales_repository_supabase.dart';
import 'package:provider/provider.dart';
import '../../../../providers/business_provider.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/datetime_utils.dart';
import '../../../../core/constants/routes.dart';

class PharmacySalesHistoryScreen extends StatelessWidget {
  const PharmacySalesHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final businessId = context.read<BusinessProvider>().currentBusiness?.id;
    if (businessId == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Sales History'), backgroundColor: AppColors.pharmacy),
        body: const Center(child: Text('No business selected')),
      );
    }

    final salesFuture = SalesRepositorySupabase().getSales(businessId).then((rows) {
      final list = rows
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      list.sort((a, b) => parseTimestamp(b['created_at'] ?? b['createdAt'])
          .compareTo(parseTimestamp(a['created_at'] ?? a['createdAt'])));
      return list;
    });

    return Scaffold(
      appBar: AppBar(title: const Text('Sales History'), backgroundColor: AppColors.pharmacy),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: salesFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Center(child: Text('Error loading sales'));
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());

          final docs = snapshot.data!;
          if (docs.isEmpty) return const Center(child: Text('No sales recorded yet'));

          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: docs.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final data = docs[index];
              final total = double.tryParse((data['total_amount'] ?? data['totalAmount'] ?? data['final_amount'] ?? data['finalAmount'] ?? data['total'] ?? data['amount'] ?? 0).toString()) ?? 0.0;
              final createdAt = parseTimestamp(data['created_at'] ?? data['createdAt']);
              final items = (data['items'] as List<dynamic>?) ?? [];

              return Card(
                child: ListTile(
                  title: Text('₦${total.toStringAsFixed(2)}'),
                  subtitle: Text('${items.length} item(s) • ${createdAt.toLocal().toString().split('.')[0]}'),
                  trailing: TextButton(
                    onPressed: () {
                      Navigator.pushNamed(context, Routes.salesReceipt, arguments: {'saleId': data['id']?.toString() ?? ''});
                    },
                    child: const Text('View'),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
