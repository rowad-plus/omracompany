// «أرسل رابط الدفع» and «أسعار النقل بالمواسم» against the local trial server.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:rowadplus/screens/dashboard/home_dashboard.dart';
import 'package:rowadplus/screens/trips/pay_link_screen.dart';
import 'package:rowadplus/screens/trips/season_prices_screen.dart';
import 'package:rowadplus/screens/trips/thanks_screen.dart';
import 'package:rowadplus/state/app_state.dart';
import 'package:rowadplus/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _token = String.fromEnvironment('TOKENFILE'), _shots = String.fromEnvironment('SHOTS');

void main() {
  late AppState s;
  final key = GlobalKey();
  Future<void> start(WidgetTester t, Widget home) async {
    HttpOverrides.global = null;
    final tmp = Directory.systemTemp.createTempSync('plk');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => tmp.path);
    for (final f in ['Regular', 'SemiBold', 'Bold']) {
      await (FontLoader(AppTheme.font)..addFont(rootBundle.load('assets/fonts/IBMPlexSansArabic-$f.ttf'))).load();
    }
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({'provider_api_token': File(_token).readAsStringSync().trim()});
    await t.runAsync(() async {
      s = AppState();
      await s.restoreSession();
    });
    await t.pumpWidget(RepaintBoundary(
        key: key,
        child: ChangeNotifierProvider.value(
            value: s, child: MaterialApp(theme: AppTheme.light(), debugShowCheckedModeBanner: false, builder: (_, c) => Directionality(textDirection: TextDirection.rtl, child: c!), home: home))));
  }

  Future<void> until(WidgetTester t, bool Function() ok, String what) async {
    for (var i = 0; i < 60 && !ok(); i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(ok(), isTrue, reason: what);
  }

  bool has(String x) => find.textContaining(x).evaluate().isNotEmpty;
  Future<void> shot(WidgetTester t, String n) => t.runAsync(() async {
        final img = await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: 1.2);
        File('$_shots/$n.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });

  testWidgets('an office books for a pilgrim and copies the link', (t) async {
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.setData') copied = '${(c.arguments as Map)['text']}';
      return null;
    });
    await start(t, const PayLinkScreen());
    await until(t, () => has('حجز جديد لمعتمر'), 'list');
    await shot(t, 'pl1');
    await t.tap(find.text('حجز جديد لمعتمر'));
    await until(t, () => has('تفاصيل الرحلة'), 'form');
    t.view.physicalSize = const Size(780, 3300);
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('أنشئ الحجز وجهّز الرابط'));
    await until(t, () => has('اختر يوم السفر.'), 'asks for the day');
    await t.tap(find.text('اختر اليوم'));
    await until(t, () => find.byType(DatePickerDialog).evaluate().isNotEmpty, 'calendar');
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('حسنًا').evaluate().isNotEmpty ? find.text('حسنًا') : find.text('OK'));
    await until(t, () => !has('اختر اليوم'), 'day chosen');
    await t.tap(find.byTooltip('أكثر').at(1)); // a day in Madinah
    await t.tap(find.byTooltip('أكثر').at(3)); // two people
    await t.enterText(find.byKey(const Key('price')), '٤٥٠');
    await t.enterText(find.byKey(const Key('hotel1')), 'فندق النور');
    await t.enterText(find.byKey(const Key('name')), 'خالد ناصر');
    await t.enterText(find.byKey(const Key('phone')), '0598765432');
    await until(t, () => has('يدفع المعتمر') && !has('…'), 'total');
    await shot(t, 'pl2');
    await t.tap(find.text('أنشئ الحجز وجهّز الرابط'));
    await until(t, () => has('كم يدفع المعتمر الآن؟'), 'link sheet');
    await t.pump(const Duration(seconds: 1));
    await shot(t, 'pl3');
    await t.tap(find.text('نسخ الرسالة والرابط'));
    await until(t, () => has('تم نسخ الرسالة'), 'copied');
    expect(copied, allOf(contains('/ar/p/'), contains('خالد ناصر')));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    s.dispose();
    await t.pump(const Duration(seconds: 16)); // idle connections close
  });

  testWidgets('transport prices for chosen days', (t) async {
    await start(t, const SeasonPricesScreen(transport: true));
    await until(t, () => has('العشر الأوائل من رمضان'), 'ready months');
    await shot(t, 'tr1');
    expect([for (final x in ['النصف الأول من شعبان', 'النصف الثاني من شعبان', 'العشر الأواسط من رمضان', 'العشر الأواخر من رمضان']) has(x)], everyElement(isTrue));
    expect(has('شوال'), isFalse);
    await t.tap(find.text('العشر الأوائل من رمضان'));
    await until(t, () => has('أكتب الأسعار'), 'period');
    await t.pump(const Duration(seconds: 1));
    final money = find.byType(TextField);
    await t.enterText(money.at(0), '١٦٠');
    await t.enterText(money.at(1), '90');
    await t.pump();
    await shot(t, 'tr2');
    await t.tap(find.text('حفظ الأسعار'));
    await until(t, () => has('160 ريال'), 'saved');
    await t.pump(const Duration(seconds: 1));
    await shot(t, 'tr3');
    expect(has('العشر الأوائل من رمضان'), isFalse); // priced now, the other four are still offered
    expect(has('العشر الأواسط من رمضان'), isTrue);
    await t.tap(find.text('حذف'));
    await until(t, () => has('حذف أسعار هذه الفترة؟'), 'confirm');
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('حذف').last);
    await until(t, () => has('ابدأ بأول فترة'), 'deleted');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    s.dispose();
    await t.pump(const Duration(seconds: 16)); // idle connections close
  });

  testWidgets('both buttons are on the home page', (t) async {
    await start(t, const Scaffold(body: HomeDashboard()));
    t.view.physicalSize = const Size(780, 2400);
    await until(t, () => has('أرسل رابط الدفع') && has('أسعار النقل بالمواسم'), 'home buttons');
    await t.pump(const Duration(seconds: 1));
    await shot(t, 'home');
    await t.tap(find.text('أسعار النقل بالمواسم'));
    await until(t, () => has('سعر النقل في أيام تختارها'), 'opens');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    s.dispose();
    await t.pump(const Duration(seconds: 16));
  });

  testWidgets('thanks: publish photos and a video, then delete', (t) async {
    const dir = String.fromEnvironment('FILES');
    await start(t, const ThanksScreen());
    await until(t, () => has('هل شكرك معتمر'), 'page');
    final page = t.state<ThanksScreenState>(find.byType(ThanksScreen));
    final before = page.items.length;
    await t.tap(find.text('انشر'));
    await t.pump();
    expect(has('أضف صورة أو فيديو أولًا'), isTrue);
    page.add([XFile('$dir/t_a.jpg'), XFile('$dir/t_b.jpg'), XFile('$dir/t.mp4')]);
    await until(t, () => find.byType(Image).evaluate().length >= 2, 'previews');
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 600)));
    await t.pump(const Duration(seconds: 1));
    await t.enterText(find.byKey(const Key('text')), 'شكرًا أبو محمد على كلماتك الطيبة');
    page.add([]);
    await t.pump(const Duration(milliseconds: 300));
    await shot(t, 'th1');
    await t.tap(find.text('انشر'));
    await until(t, () => page.items.length == before + 2, 'published');
    expect(page.items.first['text'], 'شكرًا أبو محمد على كلماتك الطيبة');
    await until(t, () => has('ما نشرته'), 'list');
    await t.runAsync(() => Future.delayed(const Duration(seconds: 1)));
    await t.pump(const Duration(seconds: 1));
    await shot(t, 'th2');
    for (var i = 1; i <= 2; i++) {
      await t.ensureVisible(find.byTooltip('حذف').first);
      await t.pump();
      await t.tap(find.byTooltip('حذف').first);
      await until(t, () => has('حذف هذا الشكر؟'), 'confirm');
      await t.pump(const Duration(seconds: 1));
      await t.tap(find.text('حذف'));
      await until(t, () => page.items.length == before + 2 - i, 'deleted');
      await t.pump(const Duration(seconds: 1));
    }
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    s.dispose();
    await t.pump(const Duration(seconds: 16));
  });
}
