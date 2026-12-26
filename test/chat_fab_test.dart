// chat-fab-20261225: the green chat button over the bottom bar, new bookings by name, «لم يتم» (local trial server).
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:rowadplus/screens/root_shell.dart';
import 'package:rowadplus/services/chat_backend.dart';
import 'package:rowadplus/state/app_state.dart';
import 'package:rowadplus/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tokens = String.fromEnvironment('TOKENS'), _shots = String.fromEnvironment('SHOTS');

void main() {
  testWidgets('chat button', (t) async {
    HttpOverrides.global = null;
    final tmp = Directory.systemTemp.createTempSync('dof');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => tmp.path);
    for (final f in ['Regular', 'SemiBold', 'Bold']) {
      await (FontLoader(AppTheme.font)..addFont(rootBundle.load('assets/fonts/IBMPlexSansArabic-$f.ttf'))).load();
    }
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    for (final c in ['com.llfbandit.record/messages', 'xyz.luan/audioplayers', 'xyz.luan/audioplayers.global', 'com.llfbandit.record/events']) {
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(c), (_) async => null);
    }
    t.view.physicalSize = const Size(780, 1688);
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
            child: MaterialApp(theme: AppTheme.light(), debugShowCheckedModeBanner: false, builder: (_, c) => Directionality(textDirection: TextDirection.rtl, child: c!), home: RootShell(onLogout: () {})))));
    final fab = find.byType(OfficeChatFab);
    await until(fab);
    await until(find.descendant(of: fab, matching: find.text('1')));
    await t.pump(const Duration(seconds: 1));
    expect(t.getCenter(fab).dx, lessThan(100)); // left
    await shot('chat-off-home');
    await t.tap(find.text(s.t('nav_trips')).last);
    await t.pump(const Duration(seconds: 1));
    await until(find.byIcon(Icons.add));
    expect(t.getRect(fab).overlaps(t.getRect(find.widgetWithIcon(FloatingActionButton, Icons.add))), isFalse);
    await shot('chat-off-trips');
    await t.tap(fab);
    await until(find.text('سالم العتيبي'));
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('عبدالرحمن'), findsWidgets);
    expect(find.text('لم يتم'), findsWidgets);
    await shot('chat-off-list');
    await t.tap(find.textContaining('عبدالرحمن').first);
    await until(find.textContaining('لم يدفع بعد'));
    await t.pump(const Duration(seconds: 1));
    await shot('chat-off-talk');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    s.dispose();
    await t.pump(const Duration(seconds: 90));
  }, skip: _tokens.isEmpty);
}
