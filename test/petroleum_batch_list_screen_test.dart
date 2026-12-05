import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/presentation/industry_specific/gas/screens/petroleum_batch_list_screen.dart';

void main() {
  testWidgets(
      'batch list identifies product, time, quantity, source and supplier',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PetroleumBatchListScreen(
          initialBatches: const [
            {
              'id': 'batch-id-123',
              'badge_code': 'DELIVERY-PETROL-001',
              'product_id': 'petrol-id',
              'product_name': 'Petrol',
              'unit': 'L',
              'received_quantity': 800,
              'remaining_quantity': 625.5,
              'allocated_quantity': 174.5,
              'source_type': 'procurement',
              'created_at': '2026-11-10T10:00:00.000Z',
              'supplier_name': 'Verified Supplier',
              'reference': 'INV-2048',
              'created_by_name': 'Manager',
              'last_movement_type': 'sale',
              'last_movement_quantity': -25,
              'last_movement_at': '2026-11-11T10:00:00.000Z',
            },
          ],
        ),
      ),
    );

    expect(find.text('Fuel stock batches'), findsOneWidget);
    expect(find.textContaining('Petrol ·'), findsOneWidget);
    expect(find.textContaining('625.500 L remaining'), findsOneWidget);

    await tester.tap(find.text('DELIVERY-PETROL-001'));
    await tester.pumpAndSettle();

    expect(find.text('Received'), findsOneWidget);
    expect(find.text('800.000 L'), findsOneWidget);
    expect(find.text('Allocated to sales'), findsOneWidget);
    expect(find.text('Delivery / procurement'), findsOneWidget);
    expect(find.textContaining('Verified Supplier'), findsOneWidget);
    expect(find.textContaining('INV-2048'), findsOneWidget);
    expect(find.textContaining('batch-id-123'), findsOneWidget);
    expect(find.textContaining('Last movement'), findsOneWidget);
  });
}
