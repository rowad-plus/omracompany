import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:rowadplus/screens/wizard/add_trip_model.dart';

const cities = [(id: 5, name: 'الرياض'), (id: 9, name: 'القاهرة')];

/// The two forms must send the same thing: numbers and their text, null and '' are equal.
Object? norm(Object? x) => x is Map
    ? {for (final k in x.keys.map((k) => '$k').toList()..sort()) k: norm(x[k] ?? x[int.tryParse(k)])}
    : x is List
        ? (x.isEmpty ? <String, dynamic>{} : x.map(norm).toList())
        : x == null
            ? ''
            : num.tryParse('$x')?.toDouble() ?? '$x';

void main() {
  test('typed numbers', () {
    expect([for (final x in ['1,200', '54.000', '99.5', '٣٥٠', '1,200.50', '', '99.00', '۱۲۰']) numOf(x)], [1200, 54000, 99.5, 350, 1200.5, 0, 99, 120]);
    expect(fmtNum(1234567), '1,234,567');
  });

  test('new Saudi trip: one trip per time, computed prices', () {
    final m = SaudiTripModel(cities: cities, defaultCityId: 5, today: '2026-12-25');
    expect(m.check(1), 'اختر يوم الانطلاق.');
    m.days.addAll(['الخميس', 'الجمعة']);
    expect(m.check(1), 'اكتب وقت الانطلاق.');
    m.goT.addAll({'am': '14:00', 'pm': '20:00'});
    m.diffOn = true;
    m.diff.add('الجمعة');
    m.dayT.addAll({'الجمعةam': '08:00', 'الجمعةpm': ''});
    m.dest = 'مكة + مبيت المدينة';
    expect(m.check(1), 'اكتب عدد الليالي في مكة والمدينة.');
    m.v.addAll({'mkn': '1', 'mdn': '1', 'dmk': '0.6', 'p': '120', 'p1': '250', 'p2': '280'});
    expect(m.check(1), '');
    expect(m.check(2), startsWith('أكمل السعر: الغرفة الإضافية'));
    m.v.addAll({'px': '200', 'e1': '60', 'e2': '180'});
    m.own[4] = '350';
    m.seats.addAll(['ذهاب فقط', 'ذهاب وعودة']);
    m.seatP.addAll({'ذهاب فقطam': '70', 'ذهاب وعودةam': '130'});
    expect(m.check(2), 'اختر أيام العودة من مكة.');
    m.backD.add('السبت');
    m.seatT['عودة فقطam'] = '13:00';
    expect(m.check(2), '');
    final p = m.payload(), plan = p['plan'] as Map;
    expect(p['title'], 'عمرة 3 أيام من الرياض');
    expect([for (final f in p['family_prices'] as List) f['price']], [280, 320, 350, 400, 440]);
    expect(p['distance_from_haram'], 600);
    expect([for (final g in plan['groups'] as List) '${g['time']} ${g['by']} ${g['days']}'], ['14:00 time [4]', '08:00 time [5]', '20:00 period [4]']);
    expect(plan['legs'], {
      'go': {'am': {'t': '14:00', 'p': 70}},
      'round': {'am': {'t': '14:00', 'p': 130}},
      'days': [6],
      'back': {'am': '13:00'},
    });
    expect(m.previews.length, 3);

    final again = SaudiTripModel(cities: cities, defaultCityId: 5, today: '2026-12-25')..fromDraft(jsonDecode(jsonEncode(m.toDraft())) as Map<String, dynamic>);
    expect(norm(again.payload()), norm(p));
  });

  test('outside Saudi: fixed dates, draft', () {
    final m = OutsideTripModel(cities: cities, defaultCityId: 9, today: '2026-12-25');
    m.v.addAll({'title': 'عمرة رجب', 'n': '10', 'mkn': '6', 'b4': '30.000', 'b1': '61,500'});
    m.kind = 'مواعيد محددة';
    expect(m.check(2), 'أضف تاريخ السفر.');
    m.fix = '2027-02-01';
    m.end = '2027-02-05';
    expect(m.addFixed(), 'آخر موعد للحجز يجب أن يكون قبل السفر.');
    m.end = '2027-01-20';
    expect(m.addFixed(), '');
    expect(m.firstError(), null);
    final p = m.payload();
    expect([p['price'], p['private_room_price'], (p['trip_dates'] as List).length], [30000, 61500, 1]);
    final again = OutsideTripModel(cities: cities, defaultCityId: 9, today: '2026-12-25')..fromDraft(jsonDecode(jsonEncode(m.toDraft())) as Map<String, dynamic>);
    expect(norm(again.payload()), norm(p));
  });

  test('removing photos keeps a real cover', () {
    final m = SaudiTripModel(cities: cities, trip: {
      'images': [{'id': 1, 'url': 'a'}, {'id': 2, 'url': 'b'}, {'id': 3, 'url': 'c', 'media_type': 'video'}],
      'cover_id': 2,
    });
    expect(m.cover, 1);
    m.removePic(0);
    expect([m.cover, m.removed], [0, [1]]);
  });

  // Files made by deploy/add-trip/parity.php + parity.js from the local copy of the site.
  const dir = 'D:/umra/deploy/add-trip';
  test('same payload, messages and dates as the site form', () {
    final d = jsonDecode(File('$dir/parity-in.json').readAsStringSync()) as Map<String, dynamic>, want = jsonDecode(File('$dir/parity-out.json').readAsStringSync()) as List;
    final bad = <String>[];
    for (final (i, x) in (d['trips'] as List).indexed) {
      final t = Map<String, dynamic>.from(x['trip'] as Map), c = [for (final y in x['cities'] as List) (id: y['id'] as int, name: y['name'] as String)];
      final m = x['saudi'] == true
          ? SaudiTripModel(trip: t, cities: c, today: d['today'] as String)
          : OutsideTripModel(trip: t, cities: c, today: d['today'] as String, currency: x['currency'] as String, hijriMonths: d['hijri'] as List);
      final a = norm(m.payload()) as Map, b = norm(want[i]['payload']) as Map;
      for (final k in {...a.keys, ...b.keys}) {
        final p = jsonEncode(a[k] ?? ''), q = jsonEncode(b[k] ?? '');
        if (p != q && !(p == '{}' && q == '""') && !(p == '""' && q == '{}')) bad.add('${t['id']} $k app=$p site=$q');
      }
      for (var s = 1; s <= 3; s++) {
        if (m.check(s) != want[i]['errors'][s - 1]) bad.add('${t['id']} step $s app=${m.check(s)} site=${want[i]['errors'][s - 1]}');
      }
      if (m is OutsideTripModel) {
        final p = jsonEncode([for (final u in m.upcoming) [u.h, u.g]]), q = jsonEncode([for (final u in want[i]['dates'] as List) [u['h'], u['g']]]);
        if (p != q) bad.add('${t['id']} dates app=$p site=$q');
      }
    }
    expect(bad, isEmpty, reason: '${bad.length}\n${bad.take(25).join('\n')}');
  }, skip: File('$dir/parity-out.json').existsSync() ? false : 'no local site files');
}
