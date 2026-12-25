// Real run against the local copy of the site (never the live one):
// flutter test test/add_trip_screens_test.dart --dart-define=API_BASE=http://127.0.0.1:8766/api/v1/provider --dart-define=TOKENS=<json file> --dart-define=SHOTS=<folder>
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:rowadplus/screens/wizard/add_trip_model.dart';
import 'package:rowadplus/screens/wizard/add_trip_screen.dart';
import 'package:rowadplus/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tokens = String.fromEnvironment('TOKENS'), _shots = String.fromEnvironment('SHOTS'), _base = String.fromEnvironment('API_BASE');

void main() {
  final skip = !_base.startsWith('http://127.0.0.1');

  setUpAll(() async {
    for (final f in ['Regular', 'SemiBold', 'Bold']) {
      final l = FontLoader('IBMPlexSansArabic')..addFont(rootBundle.load('assets/fonts/IBMPlexSansArabic-$f.ttf'));
      await l.load();
    }
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  Future<void> pumpUntil(WidgetTester t, bool Function() ok) async {
    for (var i = 0; i < 700 && !ok(); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(ok(), true, reason: 'timed out: ${t.widgetList<Text>(find.byType(Text)).map((x) => x.data).join(' | ')}');
  }

  Future<AppState> open(WidgetTester t, String who, {int? edit, Size size = const Size(390, 844)}) async {
    HttpOverrides.global = null;
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({'provider_api_token': (jsonDecode(File(_tokens).readAsStringSync()) as Map)[who] as String});
    late AppState s;
    await t.runAsync(() async {
      s = AppState();
      await s.restoreSession();
    });
    expect(s.isLoggedIn, true);
    await t.pumpWidget(RepaintBoundary(
      key: const Key('shot'),
      child: ChangeNotifierProvider.value(
        value: s,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(useMaterial3: true, fontFamily: 'IBMPlexSansArabic'),
          home: Builder(builder: (c) => Scaffold(body: Center(child: TextButton(onPressed: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => TripFormGate(editingTripId: edit))), child: const Text('open'))))),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pump();
    await pumpUntil(t, () => find.byType(AddTripScreen).evaluate().isNotEmpty);
    await t.pumpAndSettle();
    return s;
  }

  Future<void> shot(WidgetTester t, String name) async {
    await t.pumpAndSettle();
    final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
    await t.runAsync(() async {
      final img = await b.toImage(pixelRatio: 1.5);
      File('$_shots/$name.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    });
  }

  AddTripModel model(WidgetTester t) => t.widget<AddTripScreen>(find.byType(AddTripScreen)).model;
  Future<void> tap(WidgetTester t, String x, {int at = 0}) async {
    final f = find.text(x).at(at);
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> type(WidgetTester t, String id, String x) async {
    final f = find.byKey(ValueKey('0-$id'));
    await t.ensureVisible(f);
    await t.enterText(find.descendant(of: f, matching: find.byType(EditableText)), x);
    await t.pumpAndSettle();
  }

  testWidgets('Saudi office: add a trip, then edit it', (t) async {
    final s = await open(t, 'sa', size: const Size(390, 1500));
    final m = model(t) as SaudiTripModel;
    await tap(t, 'التالي: الأسعار');
    expect(find.text('اختر يوم الانطلاق.'), findsOneWidget);
    await tap(t, 'الخميس');
    await tap(t, 'الجمعة');
    await tap(t, 'اختر الوقت'); // the clock itself
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(m.goT['am'], '14:00');
    m.goT['pm'] = '20:00';
    await tap(t, 'نعم');
    await tap(t, 'الجمعة', at: 1);
    m.dayT.addAll({'الجمعةam': '08:00', 'الجمعةpm': ''});
    await tap(t, 'مكة + مبيت المدينة');
    await type(t, 'mkn', '2');
    await type(t, 'mdn', '1');
    await type(t, 'dmk', '0.6');
    await shot(t, 'sa1');
    await tap(t, 'التالي: الأسعار');
    for (final e in {'p': '120', 'p1': '250', 'p2': '280', 'px': '200', 'e1': '60', 'e2': '180'}.entries) {
      await type(t, e.key, e.value);
    }
    expect(find.text('320'), findsOneWidget); // computed for 3
    await type(t, 'own4', '350');
    // a seat type goes to its own box; pressing it again stays, «إزالة» closes it
    final tall = t.view.physicalSize;
    t.view.physicalSize = const Size(780, 1400);
    await t.pumpAndSettle();
    await tap(t, 'ذهاب وعودة');
    await tap(t, 'عودة فقط');
    await t.pumpAndSettle();
    await shot(t, 'sa-seat');
    expect(t.getTopLeft(find.text('مقعد عودة فقط')).dy, lessThan(330));
    await tap(t, 'عودة فقط');
    expect(find.text('مقعد عودة فقط'), findsOneWidget);
    await shot(t, 'sa-seat');
    await tap(t, 'إزالة', at: 0);
    await tap(t, 'إزالة', at: 0);
    expect(find.textContaining('مقعد '), findsNothing);
    t.view.physicalSize = tall;
    await t.pumpAndSettle();
    await tap(t, 'ذهاب فقط');
    await tap(t, 'ذهاب وعودة');
    await tap(t, 'السبت');
    await type(t, 'seatذهاب فقطam', '70');
    await type(t, 'seatذهاب وعودةam', '130');
    m.seatT['عودة فقطam'] = '13:00';
    await shot(t, 'sa2');
    await tap(t, 'التالي: مراجعة ونشر');
    final png = File('assets/images/omraway_kaaba.png').absolute.path;
    m.pics.addAll([TripPic(file: XFile(png)), TripPic(file: XFile(png))]);
    await tap(t, 'نعم', at: 0);
    await tap(t, 'مسجد قباء');
    await tap(t, 'اجعلها غلافًا');
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await shot(t, 'sa3');
    final title = m.title;
    await tap(t, 'انشر الرحلة');
    await pumpUntil(t, () => find.byType(AddTripScreen).evaluate().isEmpty || find.textContaining('تعذر').evaluate().isNotEmpty);
    expect(find.byType(AddTripScreen), findsNothing);
    await t.runAsync(s.fetchApiTrips);
    final made = s.apiTrips.where((x) => x.title.startsWith(title)).toList()..sort((a, b) => b.id.compareTo(a.id));
    final first = made.take(3).map((x) => x.id).reduce((a, b) => a < b ? a : b);
    final d = (await t.runAsync(() => s.fetchTripEditData(first)))!;
    expect([d['madinah_stay'], d['distance_from_haram'], (d['images'] as List).length, d['ziyarat'], d['extension_per_room']], ['overnight', 600, 2, ['مسجد قباء'], true]);
    expect(d['cover_id'], (d['images'] as List)[1]['id']);

    await t.pump(const Duration(seconds: 16)); // idle connection timer
    await t.pumpWidget(const SizedBox());
    await open(t, 'sa', edit: first, size: const Size(390, 1500));
    final e = model(t) as SaudiTripModel;
    expect([e.goT['am'], e.days, e.seatP['ذهاب فقطam'], e.own, e.cover, e.v['mkn']], ['14:00', ['الخميس'], '70', {4: '350'}, 1, '2']);
    await tap(t, 'التالي: الأسعار');
    await type(t, 'p', '125');
    await tap(t, 'التالي: مراجعة ونشر');
    await tap(t, 'لا', at: 0); // no ziyarat any more
    await tap(t, 'حذف', at: 0);
    await tap(t, 'احفظ التعديل');
    await pumpUntil(t, () => find.byType(AddTripScreen).evaluate().isEmpty || find.textContaining('تعذر').evaluate().isNotEmpty);
    expect(find.byType(AddTripScreen), findsNothing);
    final f = (await t.runAsync(() => s.fetchTripEditData(first)))!;
    expect([num.parse('${f['price']}'), f['ziyarat'], (f['images'] as List).length, f['leg_options'], f['title']], [125, [], 1, d['leg_options'], d['title']]);
    await t.pump(const Duration(seconds: 16));
  }, skip: skip);

  testWidgets('office outside Saudi: add a yearly Hijri trip', (t) async {
    final s = await open(t, 'eg', size: const Size(390, 1300));
    final m = model(t) as OutsideTripModel;
    await type(t, 'title', 'عمرة شعبان تجربة التطبيق');
    await type(t, 'n', '15');
    await type(t, 'mkn', '9');
    await type(t, 'mdn', '5');
    await type(t, 'dmk', '0.8');
    expect(find.text('شركة الطيران'), findsNothing);
    await shot(t, 'eg1');
    await tap(t, 'التالي: المواعيد');
    await tap(t, 'كل سنة');
    await tap(t, 'شعبان');
    await type(t, 'day', '15');
    await shot(t, 'eg2');
    expect(find.text('15 شعبان 1448'), findsOneWidget);
    await tap(t, 'التالي: الأسعار');
    await type(t, 'b6', '54000');
    await type(t, 'b2', '75.500');
    await tap(t, 'التأشيرة');
    await shot(t, 'eg3');
    await tap(t, 'التالي: مراجعة ونشر');
    await shot(t, 'eg4');
    final want = m.nextDates;
    await tap(t, 'انشر الرحلة');
    await pumpUntil(t, () => find.byType(AddTripScreen).evaluate().isEmpty || find.textContaining('تعذر').evaluate().isNotEmpty);
    expect(find.byType(AddTripScreen), findsNothing);
    await t.runAsync(s.fetchApiTrips);
    final id = s.apiTrips.where((x) => x.title.startsWith('عمرة شعبان تجربة')).map((x) => x.id).reduce((a, b) => a > b ? a : b);
    final d = (await t.runAsync(() => s.fetchTripEditData(id)))!;
    expect([for (final x in d['trip_dates'] as List) x['departure_date']], want);
    expect([for (final x in d['bed_options'] as List) '${x['beds']}:${x['price']}'], ['6:54000', '2:75500']);
    expect(d['included_services'], ['تأشيرة العمرة']);
    await t.pump(const Duration(seconds: 16));
  }, skip: skip);

  testWidgets('small phone with large text does not overflow', (t) async {
    final m = SaudiTripModel(cities: const [(id: 5, name: 'المدينة المنورة')], defaultCityId: 5)
      ..days.addAll(weekOrder)
      ..diffOn = true
      ..seats.addAll(seatKinds)
      ..dest = 'مكة + مبيت المدينة';
    m.diff.add('السبت');
    m.goT['am'] = '14:00';
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(320, 640) * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ChangeNotifierProvider(
      create: (_) => AppState(),
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(1.3)), child: w!),
        home: AddTripScreen(model: m),
      ),
    ));
    for (var i = 1; i <= 3; i++) {
      m.step = i;
      t.element(find.byType(AddTripScreen)).markNeedsBuild();
      await t.tap(find.text(m.steps[i - 1]).first);
      await t.pumpAndSettle();
      expect(t.takeException(), null);
    }
  });
}
