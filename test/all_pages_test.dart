// Opens every page of the offices app at phone size against the local trial server; saves a picture of each and fails on layout errors.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:rowadplus/screens/auth/forgot_password_screen.dart';
import 'package:rowadplus/screens/auth/login_screen.dart';
import 'package:rowadplus/screens/auth/register_screen.dart';
import 'package:rowadplus/screens/bus_supervisor/attendance_screen.dart';
import 'package:rowadplus/screens/bus_supervisor/bus_supervisor_home.dart';
import 'package:rowadplus/screens/bus_supervisor/bus_supervisor_trips.dart';
import 'package:rowadplus/screens/company/bank_info_screen.dart';
import 'package:rowadplus/screens/company/branches_screen.dart';
import 'package:rowadplus/screens/company/company_screen.dart';
import 'package:rowadplus/screens/dashboard/bookings_screen.dart';
import 'package:rowadplus/screens/dashboard/home_dashboard.dart';
import 'package:rowadplus/screens/dashboard/ticket_edit_screen.dart';
import 'package:rowadplus/screens/hotel_manager/hotel_manager_home.dart';
import 'package:rowadplus/screens/hotel_manager/hotel_manager_trips.dart';
import 'package:rowadplus/screens/hotel_manager/room_assign_screen.dart';
import 'package:rowadplus/screens/hotels/hotels_screen.dart';
import 'package:rowadplus/screens/notifications/notifications_screen.dart';
import 'package:rowadplus/screens/profile/account_screen.dart';
import 'package:rowadplus/screens/profile/change_password_screen.dart';
import 'package:rowadplus/screens/profile/profile_screen.dart';
import 'package:rowadplus/screens/profile/sessions_screen.dart';
import 'package:rowadplus/screens/reports/reports_screen.dart';
import 'package:rowadplus/screens/root_shell.dart';
import 'package:rowadplus/screens/subscription/subscription_screen.dart';
import 'package:rowadplus/screens/transport/transport_screen.dart';
import 'package:rowadplus/screens/travelers/travelers_screen.dart';
import 'package:rowadplus/screens/trips/bus_assign_screen.dart';
import 'package:rowadplus/screens/trips/hotel_assign_screen.dart';
import 'package:rowadplus/screens/trips/supervisor_assign_screen.dart';
import 'package:rowadplus/screens/trips/trip_days_screen.dart';
import 'package:rowadplus/screens/trips/trip_detail_screen.dart';
import 'package:rowadplus/screens/trips/trips_screen.dart';
import 'package:rowadplus/screens/users/users_screen.dart';
import 'package:rowadplus/screens/wallet/tickets_screen.dart';
import 'package:rowadplus/screens/wallet/wallet_screen.dart';
import 'package:rowadplus/screens/wizard/trip_wizard_screen.dart';
import 'package:rowadplus/state/app_state.dart';
import 'package:rowadplus/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tokens = String.fromEnvironment('TOKENS'), _shots = String.fromEnvironment('SHOTS'), _part = int.fromEnvironment('PART'), _booking = int.fromEnvironment('BOOKING');

void main() {
  testWidgets('every page', (t) async {
    HttpOverrides.global = null;
    final tmp = Directory.systemTemp.createTempSync('pages');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => tmp.path); // font cache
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
    });
    final trip = s.apiTrips.first;
    final pages = <String, Widget>{
      'shell': RootShell(onLogout: () {}),
      'home': const HomeDashboard(),
      'bookings': const BookingsScreen(),
      'trip-bookings': TripBookingsScreen(trip: trip),
      'ticket-edit': const TicketEditScreen(bookingId: _booking),
      'trips': const TripsScreen(),
      'trip-detail': TripDetailScreen(trip: trip),
      'trip-days': TripDaysScreen(trip: trip),
      'bus-assign': BusAssignScreen(trip: trip),
      'hotel-assign': HotelAssignScreen(trip: trip),
      'supervisor-assign': SupervisorAssignScreen(trip: trip),
      'old-form': const TripWizardScreen(),
      'hotels': const HotelsScreen(),
      'rooms': RoomAssignScreen(trip: trip),
      'hotel-manager': const HotelManagerHome(),
      'hotel-manager-trips': const HotelManagerTrips(),
      'bus-supervisor': const BusSupervisorHome(),
      'bus-supervisor-trips': const BusSupervisorTrips(),
      'attendance': AttendanceScreen(trip: trip),
      'transport': const TransportScreen(),
      'travelers': const TravelersScreen(),
      'users': const UsersScreen(),
      'reports': const ReportsScreen(),
      'notifications': const NotificationsScreen(),
      'wallet': const WalletScreen(),
      'support-tickets': const TicketsScreen(),
      'subscription': const SubscriptionScreen(),
      'company': const CompanyScreen(),
      'bank': const BankInfoScreen(),
      'branches': const BranchesScreen(),
      'profile': ProfileScreen(onLogout: () {}),
      'account': const AccountScreen(),
      'password': const ChangePasswordScreen(),
      'sessions': const SessionsScreen(),
      'login': LoginScreen(onLoggedIn: () {}),
      'register': const RegisterScreen(),
      'forgot': const ForgotPasswordScreen(),
    };
    final bad = <String>[];
    final old = FlutterError.onError;
    var now = '';
    FlutterError.onError = (e) {
      bad.add('$now: ${e.exceptionAsString().split('\n').first}');
    };
    var n = 0;
    for (final p in pages.entries) {
      if (n++ % 3 != _part) continue;
      now = p.key;
      await t.pumpWidget(RepaintBoundary(
        key: const Key('shot'),
        child: ChangeNotifierProvider.value(
          value: s,
          child: MaterialApp(
            key: ValueKey(p.key),
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            builder: (_, c) => Directionality(textDirection: TextDirection.rtl, child: c!),
            home: p.value is Scaffold ? p.value : Material(color: AppColors.bg, child: p.value),
          ),
        ),
      ));
      for (var i = 0; i < 60; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump(const Duration(milliseconds: 50));
        if (i > 12 && find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
      }
      final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
      await t.runAsync(() async {
        final img = await b.toImage(pixelRatio: 1);
        File('$_shots/page-${p.key}.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });
    }
    await t.pumpWidget(const SizedBox());
    for (final x in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      t.binding.handleAppLifecycleStateChanged(x); // stops the app's refresh timer
    }
    await t.pump(const Duration(minutes: 2));
    FlutterError.onError = old;
    expect(bad.toSet().toList(), isEmpty);
  }, skip: !const String.fromEnvironment('API_BASE').startsWith('http://127.0.0.1'));
}
