// «طلبات العمرة الخاصة» against the local trial server: list, form, sending an offer.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:rowadplus/screens/trips/design_requests_screen.dart';
import 'package:rowadplus/state/app_state.dart';
import 'package:rowadplus/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tokens = String.fromEnvironment('TOKENS'), _shots = String.fromEnvironment('SHOTS');

void main() {
  testWidgets('an office sends an offer', (t) async {
    HttpOverrides.global = null;
    final tmp = Directory.systemTemp.createTempSync('dof');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => tmp.path);
    for (final f in ['Regular', 'SemiBold', 'Bold']) {
      await (FontLoader(AppTheme.font)..addFont(rootBundle.load('assets/fonts/IBMPlexSansArabic-$f.ttf'))).load();
    }
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    t.view.physicalSize = const Size(780, 3000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({'provider_api_token': (jsonDecode(File(_tokens).readAsStringSync()) as Map)['office'] as String});
    late AppState s;
    await t.runAsync(() async {
      s = AppState();
      await s.restoreSession();
    });
    final key = GlobalKey();
    Future<void> until(Finder f) async {
      for (var i = 0; i < 50 && f.evaluate().isEmpty; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(f, findsWidgets);
    }

    Future<void> shot(String n) => t.runAsync(() async {
          final img = await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: 1.2);
          File('$_shots/$n.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
        });
    await t.pumpWidget(RepaintBoundary(
        key: key,
        child: ChangeNotifierProvider.value(
            value: s,
            child: MaterialApp(theme: AppTheme.light(), debugShowCheckedModeBanner: false, builder: (_, c) => Directionality(textDirection: TextDirection.rtl, child: c!), home: const DesignRequestsScreen()))));
    await until(find.text('أرسل عرضك'));
    await shot('off1');
    await t.tap(find.text('أرسل عرضك').first);
    await until(find.byKey(const Key('price')));
    await t.pump(const Duration(seconds: 1));
    await t.enterText(find.byKey(const Key('price')), '٩٠٠');
    final names = find.widgetWithText(TextField, 'اسم الفندق');
    await t.enterText(names.at(0), 'فندق الصفوة');
    await t.enterText(names.at(1), 'فندق طيبة');
    await t.pump();
    await shot('off2');
    await t.tap(find.text('أرسل العرض'));
    await until(find.text('عند المراجعة'));
    await t.pump(const Duration(seconds: 1));
    await shot('off3');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    s.dispose();
    await t.pump(const Duration(seconds: 30)); // the message at the bottom has its own timer
  }, skip: _tokens.isEmpty);
}
