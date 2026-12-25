// Trips page + daily program against the local trial server.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rowadplus/screens/trips/trip_days_screen.dart';
import 'package:rowadplus/screens/trips/trips_screen.dart';
import 'package:rowadplus/state/app_state.dart';

const _tokens = String.fromEnvironment('TOKENS'), _shots = String.fromEnvironment('SHOTS');

void main() {
  testWidgets('trips page, daily program', (t) async {
    HttpOverrides.global = null;
    for (final f in ['Regular', 'SemiBold', 'Bold']) {
      await (FontLoader('IBMPlexSansArabic')..addFont(rootBundle.load('assets/fonts/IBMPlexSansArabic-$f.ttf'))).load();
    }
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    t.view.physicalSize = const Size(780, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({'provider_api_token': (jsonDecode(File(_tokens).readAsStringSync()) as Map)['eg'] as String});
    late AppState s;
    await t.runAsync(() async {
      s = AppState();
      await s.restoreSession();
      await s.fetchApiTrips();
    });
    Future<void> until(bool Function() ok) async {
      for (var i = 0; i < 300 && !ok(); i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(ok(), true);
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> shot(String n) async {
      final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
      await t.runAsync(() async {
        final img = await b.toImage(pixelRatio: 1.5);
        File('$_shots/$n.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });
    }

    await t.pumpWidget(RepaintBoundary(
      key: const Key('shot'),
      child: ChangeNotifierProvider.value(value: s, child: MaterialApp(debugShowCheckedModeBanner: false, theme: ThemeData(useMaterial3: true, fontFamily: 'IBMPlexSansArabic'), locale: const Locale('ar'), builder: (_, c) => Directionality(textDirection: TextDirection.rtl, child: c!), home: const TripsScreen())),
    ));
    await until(() => find.text('البرنامج اليومي').evaluate().isNotEmpty && !s.apiTripsLoading);
    await shot('trips');
    final id = s.apiTrips.first.id;
    Map<String, dynamic>? before, after;
    await t.runAsync(() async => before = await s.fetchTripEditData(id));

    Future<void> open() async {
      await t.tap(find.text('البرنامج اليومي').first);
      await until(() => find.text('اليوم الأول').evaluate().isNotEmpty);
    }

    await open();
    final had = (before!['programs'] as List).length;
    expect(had, 0, reason: 'the trial trip starts without a program');
    await t.enterText(find.byType(TextField).at(1), 'من القاهرة');
    await t.tap(find.text('حفظ البرنامج'));
    await t.pumpAndSettle();
    expect(find.text('اكتب عنوان اليوم الأول'), findsOneWidget);
    await t.enterText(find.byType(TextField).at(0), 'التحرك إلى مكة');
    await t.enterText(find.byType(TextField).at(1), 'من القاهرة\nوصول جدة');
    await t.pump();
    expect(find.text('اكتب عنوان اليوم الأول'), findsNothing);
    await t.tap(find.text('+ اليوم الثاني'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).at(2), 'أداء العمرة');
    await t.pumpAndSettle();
    await shot('program');
    await t.tap(find.text('حفظ البرنامج'));
    await until(() => find.byType(TripDaysScreen).evaluate().isEmpty);
    expect(find.text('تم حفظ البرنامج'), findsOneWidget);
    await t.runAsync(() async => after = await s.fetchTripEditData(id));
    expect([for (final p in after!['programs'] as List) p['title']], ['التحرك إلى مكة', 'أداء العمرة']);
    expect((after!['programs'] as List)[0]['steps'], ['من القاهرة', 'وصول جدة']);
    expect(jsonEncode({...after!}..remove('programs')), jsonEncode({...before!}..remove('programs')));

    await open(); // comes back filled; remove both, save = no program again
    expect(find.text('اليوم الثاني'), findsOneWidget);
    await t.tap(find.text('حذف اليوم').first);
    await t.pumpAndSettle();
    expect(find.text('أداء العمرة'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('الخروج بدون حفظ البرنامج؟'), findsOneWidget);
    await t.tap(find.text('متابعة الكتابة'));
    await t.pumpAndSettle();
    await t.tap(find.text('حذف اليوم').first);
    await t.pumpAndSettle();
    await t.tap(find.text('حفظ البرنامج'));
    await until(() => find.byType(TripDaysScreen).evaluate().isEmpty);
    await t.runAsync(() async => after = await s.fetchTripEditData(id));
    expect(after!['programs'], isEmpty);
  }, skip: !const String.fromEnvironment('API_BASE').startsWith('http://127.0.0.1'));
}
