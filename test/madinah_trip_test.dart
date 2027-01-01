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
import 'package:rowadplus/screens/dashboard/home_dashboard.dart';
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

  Future<AppState> open(WidgetTester t, String who, {int? edit, bool madinah = true, Size size = const Size(390, 844)}) async {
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
          home: Builder(builder: (c) => Scaffold(body: Center(child: TextButton(onPressed: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => TripFormGate(editingTripId: edit, madinah: madinah))), child: const Text('open'))))),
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

  Future<int> publish(WidgetTester t, AppState s) async {
    await tap(t, 'انشر الرحلة');
    await pumpUntil(t, () => find.byType(AddTripScreen).evaluate().isEmpty);
    late int id;
    await t.runAsync(() async {
      final r = await s.api.get('/umrah-trips') as Map<String, dynamic>;
      id = (r['trips'] as List).map((x) => (x['id'] as num).toInt()).reduce((a, b) => a > b ? a : b);
    });
    return id;
  }

  testWidgets('visit: price and days only', (t) async {
    final s = await open(t, 'sa', size: const Size(390, 1400));
    final m = model(t) as MadinahTripModel;
    await tap(t, 'التالي: السعر');
    expect(find.text('اختر يوم الانطلاق.'), findsOneWidget);
    await tap(t, 'الجمعة');
    m.goT['am'] = '08:00';
    await type(t, 'n', '2');
    await shot(t, 'visit1');
    await tap(t, 'التالي: السعر');
    expect(find.text('غرفة خاصة لشخصين'), findsNothing);
    await type(t, 'p', '90');
    await shot(t, 'visit2');
    await tap(t, 'التالي: العنوان والنشر');
    await shot(t, 'visit3');
    final id = await publish(t, s);
    late Map<String, dynamic> d;
    await t.runAsync(() async => d = await s.api.get('/umrah-trips/$id/edit-data') as Map<String, dynamic>);
    expect([d['dest_mode'], d['madinah_stay'], d['duration_days'], num.parse('${d['price']}'), d['private_room_price'], (d['family_prices'] as List).length, d['trip_meta']['kind']],
        ['madinah_only', 'visit', 2, 90, null, 0, 'madinah']);
    expect('${d['title']}'.startsWith('زيارة المدينة المنورة يومين من '), true, reason: '${d['title']}');
    File('$_shots/visit.id').writeAsStringSync('$id');
  }, skip: skip);

  testWidgets('overnight: four prices, own title and details, then edit', (t) async {
    final s = await open(t, 'sa', size: const Size(390, 1500));
    final m = model(t) as MadinahTripModel;
    await tap(t, 'المدينة مبيت');
    await tap(t, 'الخميس');
    m.goT['am'] = '11:00';
    await type(t, 'n', '3');
    await shot(t, 'stay1');
    await tap(t, 'التالي: السعر');
    await tap(t, 'التالي: العنوان والنشر');
    expect(find.text('اكتب سعر الشخص في غرفة مشتركة.'), findsOneWidget);
    for (final e in {'p': '150', 'p1': '400', 'p2': '450', 'p3': '540'}.entries) {
      await type(t, e.key, e.value);
    }
    await shot(t, 'stay2');
    await tap(t, 'التالي: العنوان والنشر');
    await type(t, 'title', 'المدينة مع مبيت قريب من الحرم');
    await type(t, 'notes', 'يشمل زيارة قباء\nوالعودة مساء السبت');
    await shot(t, 'stay3');
    final id = await publish(t, s);
    late Map<String, dynamic> d;
    await t.runAsync(() async => d = await s.api.get('/umrah-trips/$id/edit-data') as Map<String, dynamic>);
    expect([d['madinah_stay'], d['duration_days'], d['madinah_days'], num.parse('${d['private_room_price']}'), d['title']], ['overnight', 3, 3, 400, 'المدينة مع مبيت قريب من الحرم']);
    expect([for (final f in d['family_prices'] as List) '${f['persons_count']}:${num.parse('${f['price']}').round()}'], ['2:450', '3:540']);
    expect('${d['description']}'.contains('زيارة قباء'), true);
    File('$_shots/stay.id').writeAsStringSync('$id');
  }, skip: skip);

  testWidgets('a visit opened from the trips list stays a visit', (t) async {
    final id = int.parse(File('$_shots/visit.id').readAsStringSync());
    final s = await open(t, 'sa', edit: id, madinah: false, size: const Size(390, 1500));
    final m = model(t) as MadinahTripModel;
    expect([m.overnight, m.v['p'], m.v['n'], m.v['title']], [false, '90', '2', '']);
    await tap(t, 'التالي: السعر');
    await type(t, 'p', '95');
    await tap(t, 'التالي: العنوان والنشر');
    await tap(t, 'احفظ التعديل');
    await pumpUntil(t, () => find.byType(AddTripScreen).evaluate().isEmpty);
    late Map<String, dynamic> d;
    await t.runAsync(() async => d = await s.api.get('/umrah-trips/$id/edit-data') as Map<String, dynamic>);
    expect([d['madinah_stay'], d['duration_days'], num.parse('${d['price']}')], ['visit', 2, 95]);
  }, skip: skip);

  for (final who in ['sa', 'eg']) {
    testWidgets('home button: $who', (t) async {
      HttpOverrides.global = null;
      t.view.physicalSize = const Size(780, 2000);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({'provider_api_token': (jsonDecode(File(_tokens).readAsStringSync()) as Map)[who] as String});
      late AppState s;
      await t.runAsync(() async {
        s = AppState();
        await s.restoreSession();
        await s.fetchDashboard();
      });
      await t.pumpWidget(RepaintBoundary(key: const Key('shot'), child: ChangeNotifierProvider.value(value: s, child: MaterialApp(debugShowCheckedModeBanner: false, theme: ThemeData(fontFamily: 'IBMPlexSansArabic'), builder: (_, c) => Directionality(textDirection: TextDirection.rtl, child: c!), home: const Scaffold(body: HomeDashboard())))));
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
        await t.pump(const Duration(milliseconds: 100));
      }
      final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
      await t.runAsync(() async => File('$_shots/home-$who.png').writeAsBytesSync((await (await b.toImage(pixelRatio: 1.5)).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List()));
      expect(find.text('رحلات المدينة'), who == 'sa' ? findsOneWidget : findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 2));
    }, skip: skip);
  }
}
