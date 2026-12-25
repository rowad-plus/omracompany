// Who paid and who did not, in the offices app, against the local trial server.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:rowadplus/screens/dashboard/bookings_screen.dart';
import 'package:rowadplus/state/app_state.dart';
import 'package:rowadplus/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tokens = String.fromEnvironment('TOKENS'), _shots = String.fromEnvironment('SHOTS');

void main() {
  testWidgets('payment shows in the list, the filter and the booking', (t) async {
    HttpOverrides.global = null;
    final tmp = Directory.systemTemp.createTempSync('pay');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => tmp.path);
    for (final f in ['Regular', 'SemiBold', 'Bold']) {
      await (FontLoader(AppTheme.font)..addFont(rootBundle.load('assets/fonts/IBMPlexSansArabic-$f.ttf'))).load();
    }
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({'provider_api_token': (jsonDecode(File(_tokens).readAsStringSync()) as Map)['sa'] as String});
    late AppState s;
    await t.runAsync(() async {
      s = AppState();
      await s.restoreSession();
      await s.fetchApiTrips();
      await s.fetchBookings();
    });
    final trip = s.apiTrips.firstWhere((x) => x.id == 3244);
    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(
        key: key,
        child: ChangeNotifierProvider.value(
            value: s,
            child: MaterialApp(
                theme: AppTheme.light(),
                debugShowCheckedModeBanner: false,
                home: Directionality(textDirection: TextDirection.rtl, child: TripBookingsScreen(trip: trip)),
                builder: (_, c) => Directionality(textDirection: TextDirection.rtl, child: c!)))));
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
        await t.pump(const Duration(milliseconds: 200));
      }
    }

    Future<void> shot(String n) async {
      await settle();
      await t.runAsync(() async {
        final img = await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: 1.4);
        File('$_shots/$n.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });
    }

    await shot('pay-list');
    expect(find.textContaining('المتبقي على العملاء'), findsOneWidget);
    await t.tap(find.text('عليه باقي').first);
    await shot('pay-part');
    expect(find.text('دفع الجدية'), findsOneWidget);
    expect(find.text('BK-09051', findRichText: true), findsNothing);
    await t.tap(find.text('دفع الجدية'));
    await shot('pay-sheet');
    expect(find.textContaining('الباقي عليه 270 ريال عند الباص'), findsNWidgets(2));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  }, skip: _tokens.isEmpty);
}
