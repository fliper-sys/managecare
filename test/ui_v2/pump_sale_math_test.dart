import 'package:business_manager/features/fuel/pump/pump_sale_flow.dart';
import 'package:business_manager/features/fuel/pump/pump_sale_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('by amount gives litres for the money', () {
    final q = quotePumpSale(price: 700, unit: 'L', byAmount: true, entered: 7000);
    expect(q.quantity, 10);
    expect(q.amount, 7000);
    expect(q.isValid, isTrue);
  });

  test('cylinders round down and the charge follows', () {
    final q = quotePumpSale(price: 1500, unit: 'cyl', byAmount: true, entered: 4000);
    expect(q.quantity, 2);
    expect(q.amount, 3000);
    expect(pumpQuantityText(q.quantity, 'cyl'), '2 cyl');
  });

  test('by volume prices the quantity', () {
    final q = quotePumpSale(price: 650, unit: 'L', byAmount: false, entered: 20.5);
    expect(q.amount, closeTo(13325, 0.001));
    expect(quotePumpSale(price: 1500, unit: 'Cylinder', byAmount: false, entered: 2.9).quantity, 2);
  });

  test('bad input gives an empty quote', () {
    expect(quotePumpSale(price: 0, unit: 'L', byAmount: true, entered: 100).isValid, isFalse);
    expect(quotePumpSale(price: 700, unit: 'L', byAmount: true, entered: 0).isValid, isFalse);
    expect(quotePumpSale(price: 700, unit: 'L', byAmount: true, entered: 100).quantity, closeTo(0.142857, 1e-5));
  });

  test('blockers', () {
    const ok = PumpQuote(quantity: 1, amount: 700);
    expect(pumpSaleBlocker(quote: ok, isPumpOperator: false, pumpId: null), isNull);
    expect(pumpSaleBlocker(quote: ok, isPumpOperator: true, pumpId: null), isNotNull);
    expect(pumpSaleBlocker(quote: const PumpQuote(quantity: 0, amount: 0), isPumpOperator: false, pumpId: 'p'), 'Enter a valid amount or volume');
  });

  test('categories and labels', () {
    expect(isPumpCategory(' Diesel '), isTrue);
    expect(isPumpCategory('Food'), isFalse);
    expect(paymentLabel('transfer'), 'Transfer');
    expect(paymentLabel(''), 'Cash');
  });

  test('sale map fills what the backend left out', () {
    final m = buildFuelSaleMap(
      res: {'id': 'abc', 'total': 7000, 'quantity': 10, 'items': [{'name': 'Petrol'}]},
      productName: 'Petrol',
      unit: 'L',
      unitPrice: 700,
      quotedQty: 10,
      quotedAmount: 7000,
      paymentMethod: 'Cash',
      workerName: 'Ada',
      workerId: 'w1',
      businessName: 'Jos Fuels',
      businessAddress: 'Jos',
      pumpId: 'p1',
      pumpNumber: '2',
      pumpName: 'Pump 2',
    );
    expect(m['id'], 'abc');
    expect(m['pumpNumber'], '2');
    expect(m['category'], 'Fuel');
    expect(m['paymentStatus'], 'paid');
    final item = (m['items'] as List).single as Map;
    expect(item['quantity'], 10);
    expect(item['unitPrice'], 700);
    expect(item['unit'], 'L');
    expect(m['workerName'], 'Ada');
  });
}
