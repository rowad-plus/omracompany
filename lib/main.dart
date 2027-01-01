import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'models/models.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';
import 'theme/system_bars.dart';
import 'screens/auth/complete_registration_screen.dart';
import 'screens/auth/login_screen.dart';
import 'screens/root_shell.dart';
import 'screens/notifications/notifications_screen.dart';
import 'screens/wallet/tickets_screen.dart';
import 'screens/wallet/wallet_screen.dart';
import 'screens/trips/design_requests_screen.dart';
import 'services/force_update.dart';
import 'services/live_updates.dart';
import 'services/push_service.dart';
import 'services/chat_backend.dart';

/// مفتاح الـ Navigator عشان نفتح شاشة الإشعارات لما المستخدم يدوس على
/// إشعار وصل للهاتف (من خارج شجرة الـ widgets).
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await PushService.instance.init();
  LiveUpdates.instance.start();
  runApp(const RowadPlusApp());
}

class RowadPlusApp extends StatelessWidget {
  const RowadPlusApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => AppState(),
      child: Consumer<AppState>(
        builder: (context, state, _) {
          final lang = state.language;
          return MaterialApp(
            navigatorKey: navigatorKey,
            title: 'Omraway Business',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            locale: Locale(lang.localeCode),
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: const [
              Locale('ar'),
              Locale('en'),
              Locale('tr'),
              Locale('ur'),
            ],
            builder: (context, child) => Directionality(
              textDirection: lang.isRtl ? TextDirection.rtl : TextDirection.ltr,
              child: ForceUpdateGate(
                appKey: 'business',
                defaultStoreUrls: const {
                  'android': 'https://play.google.com/store/apps/details?id=omraway.office',
                  'ios': 'https://apps.apple.com/app/id6822433163',
                },
                child: safeAppFrame(child!),
              ),
            ),
            home: const AuthGate(),
          );
        },
      ),
    );
  }
}

/// يقرر يعرض شاشة تحميل، تسجيل الدخول، أو الـ Shell الرئيسي — حسب وجود
/// جلسة محفوظة (توكن) من قبل.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  StreamSubscription<Map<String, dynamic>>? _pushTapSub;

  @override
  void initState() {
    super.initState();
    _pushTapSub = PushService.instance.onTap.listen(_openNotifications);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await context.read<AppState>().restoreSession();
      final launch = PushService.instance.pendingLaunchTap;
      if (launch != null) {
        PushService.instance.pendingLaunchTap = null;
        _openNotifications(launch);
      }
    });
  }

  @override
  void dispose() {
    _pushTapSub?.cancel();
    super.dispose();
  }

  /// إشعار رد على تذكرة بيفتح التذكرة، وإشعار تحويل بيفتح الرصيد؛ أي إشعار
  /// تاني (حجز جديد، إلغاء، دفع، تسكين...) بيفتح شاشة الإشعارات.
  void _openNotifications([Map<String, dynamic>? data]) {
    final state = context.read<AppState>();
    if (state.sessionLoading) {
      PushService.instance.pendingLaunchTap = data; // opened once the session is ready
      return;
    }
    if (!state.isLoggedIn) return;
    final type = '${data?['type'] ?? ''}';
    // ticket-chat-20261219: a customer's chat message opens that conversation
    final chatBooking = int.tryParse('${data?['booking_id'] ?? ''}');
    final navCtx = navigatorKey.currentContext;
    if (type == 'chat' && chatBooking != null && navCtx != null) {
      openOfficeChat(navCtx, chatBooking);
      return;
    }
    final ticketId = int.tryParse('${data?['ticket_id'] ?? ''}');
    final Widget screen = type.startsWith('ticket.') && ticketId != null
        ? TicketDetailScreen(ticketId: ticketId)
        : type.startsWith('wallet.')
            ? const WalletScreen()
            : type.startsWith('design_')
            ? const DesignRequestsScreen() // 2027-01-01: a private umrah request opens the requests
            : const NotificationsScreen();
    navigatorKey.currentState?.push(MaterialPageRoute(builder: (_) => screen));
    state.fetchUnreadNotificationsCount();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    if (state.sessionLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!state.isLoggedIn) {
      return LoginScreen(onLoggedIn: () => setState(() {}));
    }
    Future<void> logout() async {
      await context.read<AppState>().logout();
      setState(() {});
    }

    if (state.needsCompanyDetails) {
      return CompleteRegistrationScreen(onLogout: logout);
    }
    return RootShell(onLogout: logout);
  }
}
