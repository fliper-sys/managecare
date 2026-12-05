import 'package:business_manager/features/fuel/upload/upload_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('typed numbers', () {
    expect(uploadText('1,234.5'), 1234.5);
    expect(uploadText(''), 0);
    expect(uploadText('abc'), 0);
    expect(uploadPieces('-3'), 0);
    expect(uploadPieces('4'), 4);
    expect(uploadPieces('2.6'), 3);
  });

  test('cash breakdown totals and ordering', () {
    final e = cashEntries({1000: '2', 500: '3', 5: '10'});
    expect(e.length, uploadDenominations.length);
    expect(e.first.denomination, 1000);
    expect(cashEntriesTotal(e), 2000 + 1500 + 50);
    expect(
        e.first.toJson(), {'denomination': 1000, 'pieces': 2, 'amount': 2000});
  });

  test('breakdown restores from a map or a list', () {
    expect(restoreBreakdown({'500': 4, 'x': 1, '200': '2'}), {500: 4, 200: 2});
    expect(
        restoreBreakdown([
          {'denomination': 100, 'count': 7},
          {'denomination': 50, 'quantity': 1},
          'bad'
        ]),
        {100: 7, 50: 1});
    expect(restoreBreakdown(null), isEmpty);
  });

  test('meter volume and expected amount', () {
    expect(meterVolume(100, 150.5), 50.5);
    expect(meterVolume(200, 100), 0);
    expect(expectedAmount(10, 700), 7000);
    expect(expectedAmount(0, 700), 0);
    expect(expectedAmount(10, 0), 0);
    expect(expectedAmount(3.333, 699.99), 2333.07);
  });

  test('cash derived volume', () {
    expect(cashDerivedVolume(0, 7000, 700), 10);
    expect(cashDerivedVolume(8000, 7000, 700), 0);
    expect(cashDerivedVolume(0, 7000, 0), 0);
    expect(cashDerivedVolume(0, 0.0000001, 700), 0.001);
  });

  test('fingerprint is stable and sensitive to every reading', () {
    String f({double closing = 200, double pos = 0}) => uploadFingerprint(
        pumpId: 'p',
        productId: 'x',
        opening: 100,
        closing: closing,
        analogOpening: 0,
        analogClosing: 0,
        shiftOpeningCash: 0,
        shiftCloseCash: 0,
        cash: 0,
        pos: pos);
    expect(f(), f());
    expect(f(), 'p|x|100.000|200.000|0.000|0.000|0.00|0.00|0.00|0.00');
    expect(f(closing: 201), isNot(f()));
    expect(f(pos: 1), isNot(f()));
  });

  test('photos', () {
    final none = <UploadPhoto, PhotoRef>{};
    expect(allPhotosTaken(none), isFalse);
    final all = {
      for (final p in UploadPhoto.values) p: const PhotoRef(url: 'u')
    };
    expect(allPhotosTaken(all), isTrue);
    expect(photosTaken(all), 4);
    final web = {
      for (final p in UploadPhoto.values) p: const PhotoRef(path: '/x')
    };
    expect(allPhotosTaken(web), isTrue);
    expect(photosTaken({UploadPhoto.opening: const PhotoRef(url: 'u')}), 1);
    expect(const PhotoRef(url: '').has, isFalse);
  });

  test('blockers and prefill', () {
    expect(uploadBlocker(photosOk: false, opening: 1, closing: 2),
        contains('images'));
    expect(uploadBlocker(photosOk: true, opening: 5, closing: 5),
        contains('greater'));
    expect(uploadBlocker(photosOk: true, opening: 5, closing: 6), isNull);
    expect(prefillNumber(0), '');
    expect(prefillNumber(null), '');
    expect(prefillNumber(12), '12');
    expect(prefillNumber('1,200.5'), '1200.5');
    expect(openingCashDiff(current: 900, previousClose: 1000), -100);
    expect(openingCashDiff(current: 900, previousClose: null), isNull);
  });

  test('offline entries', () {
    final e = {
      'queuedId': 'Q1',
      'queuedAt': '2026-12-02T10:00:00.000Z',
      'body': {
        'pump_number': '3',
        'product_name': 'PMS',
        'opening_volume': 100,
        'closing_volume': 160.5,
        'total_paid': 5000,
        'opening_photo_url': 'u'
      },
      'photoPaths': {
        'closing_photo_url': '/p',
        'shift_close_cash_photo_url': ''
      },
    };
    final l = offlineLine(e);
    expect(l.queuedId, 'Q1');
    expect(l.pump, '3');
    expect(l.volume, 60.5);
    expect(l.paid, 5000);
    expect(l.photosOnDevice, 1);
    expect(l.photosMissing, 2);
    expect(l.queuedAt, isNotNull);
    final p = offlinePrefill(e);
    expect(p['queuedId'], 'Q1');
    expect(p['closingPhotoPath'], '/p');
    expect(offlineLine({}).queuedId, '');
  });
}
