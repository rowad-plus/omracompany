import 'dart:io' show SocketException;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../l10n/app_strings.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/media_prep.dart';
import '../services/live_updates.dart';
import '../services/push_service.dart';

/// حالة التطبيق العامة: الدور الحالي، بيانات البرامج التجريبية،
/// تعيينات الباصات، الغرف، والحضور والغياب.
/// (بديل الـ localStorage/متغيرات JS اللي كنا مستخدمينها في نسخة الويب)
class AppState extends ChangeNotifier {
  final ApiClient _api = ApiClient();

  /// للشاشات اللي بتدير حالتها بنفسها (الرصيد، التذاكر).
  ApiClient get api => _api;
  static const _tokenPrefsKey = 'provider_api_token';

  AppState() {
    LiveUpdates.instance.stream.listen((_) => refreshLive());
  }

  bool _notifyQueued = false;

  /// كل الشاشات بتنادي fetchXxx() من initState، ودي بتعمل notifyListeners()
  /// فورًا وFlutter لسه في نص بناء الشاشة. في نسخة الـ release ده بيسيب
  /// الـ Provider "متعلّم إنه محتاج يتبني" من غير ما يتبني فعلًا، فأي تحديث
  /// بعد كده (وصول البيانات) مابيوصلش للشاشة والـ loading بيفضل للأبد.
  /// الحل: لو الإشعار جه أثناء البناء، نأجّله لآخر الفريم.
  @override
  void notifyListeners() {
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      if (_notifyQueued) return;
      _notifyQueued = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _notifyQueued = false;
        super.notifyListeners();
      });
      return;
    }
    super.notifyListeners();
  }

  bool _liveRefreshing = false;

  /// تحديث في اللحظة (من غير رفرش): بيعيد تحميل البيانات اللي الشاشات
  /// معروضة بيها بالفعل — الحجوزات والرحلات والرئيسية والإشعارات — وكل
  /// شاشة بتـ watch الـ AppState بتتحدّث لوحدها. بيتنادى من [LiveUpdates]
  /// (إشعار وصل، التطبيق رجع من الخلفية، أو التحديث الاحتياطي الدوري).
  Future<void> refreshLive() async {
    if (!isLoggedIn || _liveRefreshing) return;
    _liveRefreshing = true;
    try {
      await Future.wait(<Future<void>>[
        fetchUnreadNotificationsCount(),
        if (dashboardData != null) fetchDashboard(),
        if (apiTrips.isNotEmpty) fetchApiTrips(),
        if (bookingsData != null) fetchBookings(),
        if (notifications.isNotEmpty) fetchNotifications(),
      ].map((f) => f.then<void>((_) {}, onError: (_) {})));
    } finally {
      _liveRefreshing = false;
    }
  }

  Set<UserRole> currentRoles = {UserRole.owner};

  /// الدور الأساسي لعرض الهوية (الاسم التجريبي، الأفاتار...) لما يكون عند
  /// المستخدم أكتر من دور — بيرجع أعلى دور حسب ترتيب تعريف الـ enum.
  UserRole get primaryRole => UserRole.values.firstWhere(currentRoles.contains, orElse: () => UserRole.owner);

  void setRoles(Set<UserRole> roles) {
    if (roles.isEmpty) return;
    currentRoles = roles;
    notifyListeners();
  }

  // ------- الجلسة/تسجيل الدخول (Backend حقيقي) -------
  bool sessionLoading = true;
  bool isLoggedIn = false;

  String accountName = '';
  String accountEmail = '';
  String accountPhone = '';
  String? companyName;
  String? companyLogo;
  String? companyStatus;
  String? companyCountryCode;
  bool get companyIsSaudi => companyCountryCode == 'SA';
  Set<String> permissions = {};

  /// Signed up but the company details (step 2) aren't in yet — the app
  /// shows nothing but that form until they are.
  bool get needsCompanyDetails => companyStatus == 'incomplete';

  /// Every company this account works for (a hotel's housing manager can
  /// serve several). [activeCompanyId] is the one the app works on.
  List<Map<String, dynamic>> companies = [];
  int? activeCompanyId;
  static const _companyPrefsKey = 'provider_active_company';

  /// بيحوّل صلاحيات الحساب الفعلية (من الـ API) لمجموعة أدوار العرض القديمة،
  /// عشان نفس منطق التنقل (RootShell) يشتغل من غير أي تغيير. لو الحساب عنده
  /// صلاحيات الفندق والباص مع بعض (زي "مسؤول عام")، بياخد التبويبين مع بعض.
  Set<UserRole> _rolesFromPermissions(String legacyRole, Set<String> perms) {
    if (legacyRole == 'owner') return {UserRole.owner};

    final roles = <UserRole>{};
    if (perms.contains('umrah.manage') || perms.contains('bookings.manage')) {
      roles.add(UserRole.tripManager);
    }
    if (perms.contains('bookings.assign-hotel')) roles.add(UserRole.hotelManager);
    if (perms.contains('bookings.assign-bus') || perms.contains('bookings.attendance')) {
      roles.add(UserRole.busSupervisor);
    }
    if (roles.isEmpty) roles.add(UserRole.departureManager);
    return roles;
  }

  void _applyAccountPayload(Map<String, dynamic> account) {
    accountName = account['name'] as String? ?? '';
    accountEmail = account['email'] as String? ?? '';
    accountPhone = account['phone'] as String? ?? '';
    final company = account['company'] as Map<String, dynamic>?;
    companyName = company?['name'] as String?;
    companyLogo = company?['logo'] as String?;
    companyStatus = company?['status'] as String?;
    companyCountryCode = company?['country_code'] as String?;
    permissions = (account['permissions'] as List<dynamic>? ?? []).cast<String>().toSet();
    currentRoles = _rolesFromPermissions(account['role'] as String? ?? '', permissions);
    companies = (account['companies'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
    activeCompanyId = (account['company_id'] as num?)?.toInt();
    _api.companyId = activeCompanyId;
  }

  /// Work on another of this account's companies: the server answers every
  /// request for that company (X-Company-Id), with this account's role there.
  Future<String?> switchCompany(int companyId) async {
    final prev = _api.companyId;
    _api.companyId = companyId;
    try {
      final account = await _api.get('/me') as Map<String, dynamic>;
      _applyAccountPayload(account);
      (await SharedPreferences.getInstance()).setInt(_companyPrefsKey, companyId);
      // Data of the previous company must not linger on screen.
      bookingsData = null;
      dashboardData = null;
      apiTrips = [];
      notifyListeners();
      fetchBookings();
      fetchApiTrips();
      return null;
    } on ApiException catch (e) {
      _api.companyId = prev;
      return e.message;
    } catch (_) {
      _api.companyId = prev;
      return 'تعذّر تبديل الشركة';
    }
  }

  // ------- مسؤول تسكين الفندق: الباصات القادمة (كل الشركات) -------
  Map<String, dynamic>? arrivals;
  bool arrivalsLoading = false;
  String? arrivalsError;

  Future<void> fetchArrivals() async {
    arrivalsLoading = true;
    arrivalsError = null;
    notifyListeners();
    try {
      arrivals = await _api.get('/hotel/arrivals') as Map<String, dynamic>;
    } on ApiException catch (e) {
      arrivalsError = e.message;
    } catch (_) {
      arrivalsError = 'تعذّر تحميل الباصات القادمة';
    }
    arrivalsLoading = false;
    notifyListeners();
  }

  /// Houses [bookings] (pilgrims of possibly several companies/trips) in a
  /// hotel — [hotelByCompany] maps company → that company's hotel record —
  /// and, when [roomNumber] is given, in that room. One call per
  /// company + trip (a room's companions must share the trip server-side).
  Future<String?> houseArrivals({
    required List<Map<String, dynamic>> bookings,
    required Map<int, int> hotelByCompany,
    String? roomNumber,
  }) async {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final b in bookings) {
      groups.putIfAbsent('${b['company_id']}|${b['trip_id']}', () => []).add(b);
    }
    final people = bookings.fold<int>(0, (n, b) => n + ((b['persons_count'] as num?)?.toInt() ?? 1));
    try {
      for (final g in groups.values) {
        final company = (g.first['company_id'] as num).toInt();
        final hotelId = hotelByCompany[company];
        if (hotelId == null) return 'لم يُحدَّد فندق لشركة ${g.first['company_name'] ?? ''}';
        await _api.patch('/bookings/${g.first['id']}/assign-hotel', {
          'hotel_id': hotelId,
          if (roomNumber != null) 'room_number': roomNumber,
          if (roomNumber != null) 'room_capacity': people.clamp(1, 6),
          'companion_ids': g.skip(1).map((b) => b['id']).toList(),
        }, company);
      }
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر حفظ التسكين';
    } finally {
      await fetchArrivals();
    }
  }

  /// Takes a pilgrim out of its room but keeps it in the hotel.
  Future<String?> removeFromRoom(Map<String, dynamic> b) async {
    try {
      await _api.patch('/bookings/${b['id']}/assign-hotel', {
        'hotel_id': b['hotel_id'],
        'room_number': null,
        'room_capacity': null,
        'companion_ids': [],
      }, (b['company_id'] as num).toInt());
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر الحفظ';
    } finally {
      await fetchArrivals();
    }
  }

  /// Takes a pilgrim out of its hotel (and room).
  Future<String?> removeFromHotel(Map<String, dynamic> b) async {
    try {
      await _api.delete('/bookings/${b['id']}/assign-hotel', null, (b['company_id'] as num).toInt());
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر الحفظ';
    } finally {
      await fetchArrivals();
    }
  }

  /// بيتشيك لو فيه توكن محفوظ من جلسة سابقة ويحاول يسترجع بيانات الحساب.
  /// بيتنادى مرة واحدة عند فتح التطبيق (AuthGate).
  Future<void> restoreSession({DateTime? since}) async {
    final start = since ?? DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_tokenPrefsKey);
    if (token == null) {
      sessionLoading = false;
      notifyListeners();
      return;
    }

    _api.setToken(token);
    // Reopen on the company the account was last working on.
    _api.companyId = prefs.getInt(_companyPrefsKey);
    try {
      Map<String, dynamic> account;
      try {
        account = await _api.get('/me') as Map<String, dynamic>;
      } on ApiException catch (e) {
        // No longer a member of the saved company → home company.
        if (e.statusCode != 403 || _api.companyId == null) rethrow;
        await prefs.remove(_companyPrefsKey);
        _api.companyId = null;
        account = await _api.get('/me') as Map<String, dynamic>;
      }
      _applyAccountPayload(account);
      isLoggedIn = true;
      _registerPush();
    } catch (e) {
      // 2027-01-01: a weak network is not a sign-out. Try again a few times, and keep the saved token for the next start.
      final network = e is ApiException ? e.statusCode == 0 || e.statusCode >= 500 : e is http.ClientException || e is SocketException;
      if (network && DateTime.now().difference(start).inSeconds < 10) {
        await Future<void>.delayed(const Duration(seconds: 2));
        return restoreSession(since: start);
      }
      if (!network) await prefs.remove(_tokenPrefsKey);
      _api.setToken(null);
    }
    sessionLoading = false;
    notifyListeners();
  }

  /// بيسجّل الدخول بالبريد أو برقم الجوال (واحد منهم بس) وكلمة المرور.
  /// بيرجع null لو نجح، أو رسالة الخطأ.
  Future<String?> login({String? email, String? phone, required String password}) async {
    try {
      final res = await _api.post('/login', {
        if (email != null) 'email': email,
        if (phone != null) 'phone': phone,
        'password': password,
      }) as Map<String, dynamic>;
      final token = res['token'] as String;
      final account = res['account'] as Map<String, dynamic>;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_tokenPrefsKey, token);

      _api.setToken(token);
      _applyAccountPayload(account);
      isLoggedIn = true;
      notifyListeners();
      _registerPush();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر الاتصال بالخادم، تحقق من الإنترنت وحاول مجددًا';
    }
  }

  /// تسجيل شركة جديدة (نفس صفحة "انضم كمقدم خدمة" في الموقع): بيانات المالك
  /// بس، وبعدها بيدخل على طول والشركة «غير مكتملة» لحد ما يكمّل بياناتها.
  /// بيرجع null لو نجح، أو رسالة الخطأ.
  Future<String?> register({
    required String fullName,
    String? nationalId,
    String? email,
    required String phone,
    required String password,
  }) async {
    try {
      final res = await _api.post('/register', {
        'full_name': fullName,
        if (nationalId != null && nationalId.isNotEmpty) 'national_id': nationalId,
        if (email != null && email.isNotEmpty) 'email': email,
        'phone': phone,
        'password': password,
        'password_confirmation': password,
      }) as Map<String, dynamic>;
      final token = res['token'] as String;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_tokenPrefsKey, token);

      _api.setToken(token);
      _applyAccountPayload(res['account'] as Map<String, dynamic>);
      isLoggedIn = true;
      notifyListeners();
      _registerPush();
      return null;
    } on ApiException catch (e) {
      return e.statusCode == 429 ? 'محاولات كثيرة، حاول مرة أخرى بعد قليل' : e.message;
    } catch (_) {
      return 'تعذّر الاتصال بالخادم، تحقق من الإنترنت وحاول مجددًا';
    }
  }

  /// الدول والمدن لخطوة بيانات الشركة.
  Future<Map<String, dynamic>> fetchLocations() async => await _api.get('/locations') as Map<String, dynamic>;

  /// الخطوة التانية من التسجيل: بيانات الشركة، وبعدها الشركة «قيد المراجعة».
  Future<String?> completeRegistration({
    required String name,
    required String commercialRegister,
    required int cityId,
    required String address,
    double? lat,
    double? lng,
  }) async {
    try {
      await _api.post('/company/complete', {
        'name': name,
        'commercial_register': commercialRegister,
        'city_id': cityId,
        'address_text': address,
        if (lat != null) 'latitude': lat,
        if (lng != null) 'longitude': lng,
      });
      _applyAccountPayload(await _api.get('/me') as Map<String, dynamic>);
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر الاتصال بالخادم، تحقق من الإنترنت وحاول مجددًا';
    }
  }

  /// يسجّل توكن الجهاز على السيرفر عشان توصل إشعارات الحجوزات للهاتف.
  void _registerPush() {
    PushService.instance.register(
      (token) => _api.post('/device-tokens', {
        'token': token,
        'platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
        'locale': language.localeCode,
      }),
    );
  }

  Future<void> logout() async {
    await PushService.instance.unregister((token) => _api.delete('/device-tokens', {'token': token}));
    try {
      await _api.post('/logout');
    } catch (_) {
      // نتجاهل فشل تسجيل الخروج من السيرفر — بنمسح الجلسة محليًا على أي حال.
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenPrefsKey);
    await prefs.remove(_companyPrefsKey);
    _api.setToken(null);
    _api.companyId = null;
    companies = [];
    activeCompanyId = null;
    arrivals = null;

    isLoggedIn = false;
    accountName = '';
    accountEmail = '';
    accountPhone = '';
    companyName = null;
    companyLogo = null;
    companyStatus = null;
    bankInfo = null;
    permissions = {};
    employees = [];
    companyRoles = [];
    currentRoles = {UserRole.owner};
    notifyListeners();
  }

  // ------- لوحة التحكم (Backend حقيقي) -------
  Map<String, dynamic>? dashboardData;
  bool dashboardLoading = false;

  String? dashboardError;

  Future<void> fetchDashboard() async {
    dashboardLoading = true;
    notifyListeners();
    try {
      dashboardData = await _api.get('/dashboard') as Map<String, dynamic>;
      dashboardError = null;
    } catch (e) {
      dashboardError = loadErrorMessage(e);
    } finally {
      dashboardLoading = false;
      notifyListeners();
    }
    fetchUnreadNotificationsCount();
  }

  Map<String, dynamic>? reportsData;
  bool reportsLoading = false;

  Future<void> fetchReports() async {
    reportsLoading = true;
    notifyListeners();
    try {
      reportsData = await _api.get('/reports') as Map<String, dynamic>;
    } finally {
      reportsLoading = false;
      notifyListeners();
    }
  }

  // ------- برامج العمرة الفعلية (Backend حقيقي) -------
  List<ApiTrip> apiTrips = [];
  List<AssignableHotel> apiHotels = [];
  List<AssignableBus> apiBuses = [];
  List<AssignableEmployee> apiEmployeesForAssign = [];
  bool apiTripsLoading = false;

  /// Last load failure of [fetchApiTrips], shown instead of a misleading
  /// "no trips" — null once a load succeeds.
  String? apiTripsError;

  /// 403 → "no permission", anything else → "check your connection".
  String loadErrorMessage(Object e) =>
      e is ApiException && e.statusCode == 403 ? t('no_permission') : t('load_failed');

  Future<void> fetchApiTrips() async {
    apiTripsLoading = true;
    notifyListeners();
    try {
      final res = await _api.get('/umrah-trips') as Map<String, dynamic>;
      apiTrips = (res['trips'] as List<dynamic>).map((e) => ApiTrip.fromJson(e as Map<String, dynamic>)).toList();
      apiHotels = (res['hotels'] as List<dynamic>).map((e) => AssignableHotel.fromJson(e as Map<String, dynamic>)).toList();
      apiBuses = (res['buses'] as List<dynamic>).map((e) => AssignableBus.fromJson(e as Map<String, dynamic>)).toList();
      apiEmployeesForAssign =
          (res['employees'] as List<dynamic>).map((e) => AssignableEmployee.fromJson(e as Map<String, dynamic>)).toList();
      apiTripsError = null;
    } catch (e) {
      apiTripsError = loadErrorMessage(e);
    } finally {
      apiTripsLoading = false;
      notifyListeners();
    }
  }

  /// 2026-12-04: bus-only prices per trip (go / return / round), edited one leg at a time from the home shortcuts.
  Future<List<Map<String, dynamic>>?> fetchLegPrices() async {
    try {
      final res = await _api.get('/umrah-trips-leg-prices') as Map<String, dynamic>;
      return (res['trips'] as List<dynamic>).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return null;
    }
  }

  /// leg-type-20261204: one price + bus times for EVERY trip of [type] (economy|premium|vip).
  /// Returns (message, error).
  Future<(String?, String?)> saveLegPriceByType(
      String leg, String type, double price, List<String> times, List<String> returnTimes) async {
    try {
      final res = await _api.post('/umrah-trips-leg-prices/bulk', {
        'leg': leg,
        'type': type,
        'price': price,
        'times': times,
        if (leg == 'round') 'return_times': returnTimes,
      }) as Map<String, dynamic>;
      return (res['message']?.toString(), null);
    } on ApiException catch (e) {
      return (null, e.message);
    } catch (_) {
      return (null, t('activity_save_failed'));
    }
  }

  /// [leg] go | return | round; [price] null clears it (the trip stops offering that bus).
  Future<String?> saveLegPrice(int tripId, String leg, double? price) async {
    try {
      await _api.patch('/umrah-trips/$tripId/leg-price', {'leg': leg, 'price': price});
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return t('activity_save_failed');
    }
  }

  Future<String?> toggleApiTrip(int id) async {
    try {
      await _api.patch('/umrah-trips/$id/toggle');
      await fetchApiTrips();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تغيير حالة البرنامج';
    }
  }

  Future<String?> deleteApiTrip(int id) async {
    try {
      await _api.delete('/umrah-trips/$id');
      apiTrips.removeWhere((t) => t.id == id);
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر حذف البرنامج';
    }
  }

  Future<String?> assignTripHotel(int id, Map<String, dynamic> data) async {
    try {
      await _api.post('/umrah-trips/$id/assign-hotel', data);
      await fetchApiTrips();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تسكين الفندق';
    }
  }

  Future<String?> assignTripBuses(int id, List<int> busIds) async {
    try {
      await _api.post('/umrah-trips/$id/assign-buses', {'bus_ids': busIds});
      await fetchApiTrips();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تسكين الباصات';
    }
  }

  Future<String?> assignTripDeparturePoint(int id, {String? location, double? lat, double? lng}) async {
    try {
      await _api.post('/umrah-trips/$id/assign-departure', {
        'departure_location': location,
        'departure_latitude': lat,
        'departure_longitude': lng,
      });
      await fetchApiTrips();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تحديد نقطة الانطلاق';
    }
  }

  Future<String?> assignTripSupervisors(int id, List<int> supervisorIds) async {
    try {
      await _api.post('/umrah-trips/$id/assign-supervisors', {'supervisor_ids': supervisorIds});
      await fetchApiTrips();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تسكين المشرفين';
    }
  }

  // ------- الحجوزات، الحضور والغياب، تسكين الغرف (Backend حقيقي) -------
  Map<String, dynamic>? bookingsData;
  bool bookingsLoading = false;

  List<Map<String, dynamic>> get bookingsList =>
      ((bookingsData?['bookings'] as Map<String, dynamic>?)?['data'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();

  List<AssignableHotel> get bookingHotels =>
      (bookingsData?['hotelsList'] as List<dynamic>? ?? []).map((e) => AssignableHotel.fromJson(e as Map<String, dynamic>)).toList();

  /// الباص بقى بس رقم — مش لازم يتبع شركة نقل عشان تقدر تسكنه لحجز.
  List<AssignableBus> get bookingBuses =>
      (bookingsData?['busesList'] as List<dynamic>? ?? []).map((b) => AssignableBus.fromJson(b as Map<String, dynamic>)).toList();

  /// إضافة فندق سريعة من نفس شاشة تسكين الحجز — بترجع الـ id الجديد عشان
  /// يتحدد تلقائيًا، وبتحدّث بيانات الحجوزات عشان الفندق يظهر في القايمة.
  Future<(int?, String?)> quickAddHotelForBooking({
    required String name,
    required int cityId,
    required int stars,
    required String distanceHaram,
    String? contact,
  }) async {
    try {
      final res = await _api.post('/hotels', {
        'name': name,
        'type': 'umrah',
        'city_id': cityId,
        'stars': stars,
        'distance_haram': distanceHaram,
        'contact': contact,
      }) as Map<String, dynamic>;
      final newId = (res['hotel'] as Map<String, dynamic>)['id'] as int;
      await fetchBookings();
      return (newId, null);
    } on ApiException catch (e) {
      return (null, e.message);
    } catch (_) {
      return (null, 'تعذّر إضافة الفندق');
    }
  }

  /// إضافة باص سريعة — بس رقم الباص، مش لازم شركة نقل.
  Future<(int?, String?)> quickAddBusForBooking({
    required String busNumber,
    String? plateNumber,
    int? capacity,
  }) async {
    try {
      final res = await _api.post('/buses', {
        'bus_number': busNumber,
        'plate_number': plateNumber,
        'capacity': capacity,
      }) as Map<String, dynamic>;
      final newId = (res['bus'] as Map<String, dynamic>)['id'] as int;
      await fetchBookings();
      return (newId, null);
    } on ApiException catch (e) {
      return (null, e.message);
    } catch (_) {
      return (null, 'تعذّر إضافة الباص');
    }
  }

  String? bookingsError;

  /// Every booking of the company in one response (per_page=500) — the
  /// endpoint pages 15 at a time by default, which left housing/attendance
  /// seeing only the newest 15 bookings.
  Future<void> fetchBookings() async {
    bookingsLoading = true;
    notifyListeners();
    try {
      bookingsData = await _api.get('/bookings?per_page=500') as Map<String, dynamic>;
      bookingsError = null;
    } catch (e) {
      bookingsError = loadErrorMessage(e);
    } finally {
      bookingsLoading = false;
      notifyListeners();
    }
  }

  Future<String?> confirmBooking(int id) async {
    try {
      await _api.patch('/bookings/$id/confirm');
      await fetchBookings();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تأكيد الحجز';
    }
  }

  /// "Booking without payment": the company got the money itself → record it
  /// paid and confirm the booking in one step.
  Future<String?> markBookingPaid(int id) async {
    try {
      await _api.patch('/bookings/$id/mark-paid');
      await fetchBookings();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تسجيل الدفع';
    }
  }

  /// booking-ticket-20261209: ticket + office form → Map, or an error message (String).
  Future<Object> fetchTicket(int id) async {
    try {
      final res = await _api.get('/bookings/$id/ticket');
      return (res as Map).cast<String, dynamic>();
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return t('ticket_load_failed');
    }
  }

  /// booking-ticket-20261209: office edit → {message, changed, ticket, form} or an error message.
  Future<Object> updateTicket(int id, Map<String, dynamic> body) async {
    try {
      final res = await _api.patch('/bookings/$id/ticket', body);
      return (res as Map).cast<String, dynamic>();
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return t('activity_save_failed');
    }
  }

  /// office-commission-20261204: the pilgrim says the booking was made with us → approve | reject.
  Future<String?> decideOfficeCheck(int id, String decision) async {
    try {
      await _api.patch('/bookings/$id/office-check', {'decision': decision});
      await fetchBookings();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return t('activity_save_failed');
    }
  }

  /// office-commission-20261204: starts the online payment of all owed commission → checkout URL.
  Future<(String?, String?)> startCommissionPayment() async {
    try {
      final res = await _api.post('/wallet/commission/pay') as Map<String, dynamic>;
      return (res['url'] as String?, null);
    } on ApiException catch (e) {
      return (null, e.message);
    } catch (_) {
      return (null, t('activity_save_failed'));
    }
  }

  /// «تمديد الإقامة» (2026-11-24): action = confirm | reject.
  Future<String?> decideBookingExtension(int bookingId, int extensionId, String action) async {
    try {
      await _api.patch('/bookings/$bookingId/extensions/$extensionId', {'action': action});
      await fetchBookings();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تنفيذ الطلب';
    }
  }

  /// Adds extra room(s) to an existing booking (total + remaining go up).
  Future<String?> addBookingExtraRooms(int id, {required int rooms, required double price}) async {
    try {
      await _api.post('/bookings/$id/extra-rooms', {'rooms': rooms, 'price': price});
      await fetchBookings();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر إضافة الغرفة';
    }
  }

  Future<String?> cancelBooking(int id) async {
    try {
      await _api.patch('/bookings/$id/cancel');
      await fetchBookings();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر إلغاء الحجز';
    }
  }

  Future<List<Map<String, dynamic>>> fetchTripCompanions(int bookingId) async {
    final res = await _api.get('/bookings/$bookingId/trip-companions') as Map<String, dynamic>;
    return (res['companions'] as List<dynamic>).cast<Map<String, dynamic>>();
  }

  /// تسكين الفندق وتسكين الغرفة إجراءان منفصلان في الواجهة، لكن نفس الـ API:
  /// لو [roomNumber]/[roomCapacity] اتبعتوش، الباك إند بيحافظ على أي تسكين
  /// غرفة موجود قبل كده (ومنطقيًا العكس صحيح لو الفندق كان متسكن بالفعل).
  /// Applies a change to the bookings already on screen right away, then
  /// re-syncs with the server in the background — the screen no longer
  /// waits on (or silently misses) the slow full reload.
  void _patchBookings(Iterable<int> ids, Map<String, dynamic> changes) {
    final idSet = ids.toSet();
    for (final b in bookingsList) {
      if (idSet.contains(b['id'])) b.addAll(changes);
    }
    notifyListeners();
    fetchBookings();
  }

  Map<String, dynamic>? _hotelMap(int hotelId) {
    for (final h in bookingHotels) {
      if (h.id == hotelId) return {'id': h.id, 'name': h.name};
    }
    return null;
  }

  Map<String, dynamic>? _busMap(int busId) {
    final list = (bookingsData?['busesList'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
    for (final b in list) {
      if (b['id'] == busId) return {'id': busId, 'bus_number': b['bus_number']};
    }
    return {'id': busId};
  }

  Future<String?> assignBookingHotel({
    required int bookingId,
    required int hotelId,
    String? roomNumber,
    int? roomCapacity,
    List<int> companionIds = const [],
  }) async {
    try {
      await _api.patch('/bookings/$bookingId/assign-hotel', {
        'hotel_id': hotelId,
        if (roomNumber != null) 'room_number': roomNumber,
        if (roomCapacity != null) 'room_capacity': roomCapacity,
        'companion_ids': companionIds,
      });
      _patchBookings([bookingId, ...companionIds], {
        'hotel_id': hotelId,
        'hotel': _hotelMap(hotelId),
        if (roomNumber != null) 'room_number': roomNumber,
        if (roomCapacity != null) 'room_capacity': roomCapacity,
      });
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تسكين الحجز في الفندق';
    }
  }

  Future<String?> clearBookingHotel(int bookingId) async {
    try {
      await _api.delete('/bookings/$bookingId/assign-hotel');
      _patchBookings([bookingId], {'hotel_id': null, 'hotel': null, 'room_number': null, 'room_capacity': null});
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر إلغاء تسكين الفندق';
    }
  }

  Future<String?> assignBookingBus(int bookingId, int busId) async {
    try {
      await _api.patch('/bookings/$bookingId/assign-bus', {'bus_id': busId});
      _patchBookings([bookingId], {'bus_id': busId, 'bus': _busMap(busId)});
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تسكين الحجز في الباص';
    }
  }

  Future<String?> clearBookingBus(int bookingId) async {
    try {
      await _api.delete('/bookings/$bookingId/assign-bus');
      _patchBookings([bookingId], {'bus_id': null, 'bus': null});
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر إلغاء تسكين الباص';
    }
  }

  Future<String?> markAttendance(int bookingId, String status) async {
    try {
      await _api.patch('/bookings/$bookingId/attendance', {'attendance_status': status});
      _patchBookings([bookingId], {'attendance_status': status});
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تسجيل الحضور';
    }
  }

  // ------- الموظفون (Backend حقيقي) -------
  List<Employee> employees = [];
  bool employeesLoading = false;

  Future<void> fetchEmployees() async {
    employeesLoading = true;
    notifyListeners();
    try {
      final res = await _api.get('/employees') as Map<String, dynamic>;
      employees = (res['employees'] as List<dynamic>).map((e) => Employee.fromJson(e as Map<String, dynamic>)).toList();
    } finally {
      employeesLoading = false;
      notifyListeners();
    }
  }

  Future<String?> createEmployee({
    required String name,
    required String email,
    String? phone,
    required int roleId,
    required String password,
  }) async {
    try {
      final res = await _api.post('/employees', {
        'name': name,
        'email': email,
        'phone': phone,
        'role_id': roleId,
        'password': password,
      }) as Map<String, dynamic>;
      employees.add(Employee.fromJson(res['employee'] as Map<String, dynamic>));
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر إضافة الموظف، حاول مجددًا';
    }
  }

  Future<String?> updateEmployee({
    required int id,
    required String name,
    required String email,
    String? phone,
    required int roleId,
    String? password,
  }) async {
    try {
      final res = await _api.put('/employees/$id', {
        'name': name,
        'email': email,
        'phone': phone,
        'role_id': roleId,
        if (password != null && password.isNotEmpty) 'password': password,
      }) as Map<String, dynamic>;
      final updated = Employee.fromJson(res['employee'] as Map<String, dynamic>);
      final idx = employees.indexWhere((e) => e.id == id);
      if (idx != -1) employees[idx] = updated;
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تعديل بيانات الموظف، حاول مجددًا';
    }
  }

  Future<void> toggleEmployee(int id) async {
    final res = await _api.patch('/employees/$id/toggle') as Map<String, dynamic>;
    final idx = employees.indexWhere((e) => e.id == id);
    if (idx != -1) {
      final e = employees[idx];
      employees[idx] = Employee(
        id: e.id,
        name: e.name,
        email: e.email,
        phone: e.phone,
        roleId: e.roleId,
        roleName: e.roleName,
        isActive: res['is_active'] as bool,
        joined: e.joined,
      );
      notifyListeners();
    }
  }

  // ------- الأدوار والصلاحيات (Backend حقيقي) -------
  List<CompanyRole> companyRoles = [];
  Map<String, PermissionGroup> permissionGroups = {};
  bool rolesLoading = false;

  Future<void> fetchRoles() async {
    rolesLoading = true;
    notifyListeners();
    try {
      final res = await _api.get('/roles') as Map<String, dynamic>;
      companyRoles = (res['roles'] as List<dynamic>).map((r) => CompanyRole.fromJson(r as Map<String, dynamic>)).toList();
      final groups = res['permissionGroups'] as Map<String, dynamic>? ?? {};
      permissionGroups = groups.map((k, v) => MapEntry(k, PermissionGroup.fromJson(k, v as Map<String, dynamic>)));
    } finally {
      rolesLoading = false;
      notifyListeners();
    }
  }

  Future<String?> createRole({required String name, required List<String> permissionNames}) async {
    try {
      final res = await _api.post('/roles', {'name': name, 'permissions': permissionNames}) as Map<String, dynamic>;
      companyRoles.add(CompanyRole.fromJson(res['role'] as Map<String, dynamic>));
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر إنشاء الدور، حاول مجددًا';
    }
  }

  Future<String?> updateRole({required int id, required String name, required List<String> permissionNames}) async {
    try {
      final res = await _api.put('/roles/$id', {'name': name, 'permissions': permissionNames}) as Map<String, dynamic>;
      final updated = CompanyRole.fromJson(res['role'] as Map<String, dynamic>);
      final idx = companyRoles.indexWhere((r) => r.id == id);
      if (idx != -1) companyRoles[idx] = updated;
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تعديل الدور، حاول مجددًا';
    }
  }

  Future<String?> deleteRole(int id) async {
    try {
      await _api.delete('/roles/$id');
      companyRoles.removeWhere((r) => r.id == id);
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر حذف الدور، حاول مجددًا';
    }
  }

  AppLanguage language = AppLanguage.ar;

  void setLanguage(AppLanguage lang) {
    language = lang;
    notifyListeners();
  }

  String t(String key) => AppStrings.t(key, language);

  // ------- الإشعارات (Backend حقيقي) -------
  List<AppNotification> notifications = [];
  bool notificationsLoading = false;
  int unreadNotificationsCount = 0;

  Future<void> fetchNotifications() async {
    notificationsLoading = true;
    notifyListeners();
    try {
      final res = await _api.get('/notifications') as Map<String, dynamic>;
      notifications = (res['data'] as List<dynamic>).map((e) => AppNotification.fromJson(e as Map<String, dynamic>)).toList();
      unreadNotificationsCount = res['unread_count'] as int? ?? 0;
    } finally {
      notificationsLoading = false;
      notifyListeners();
    }
  }

  Future<void> fetchUnreadNotificationsCount() async {
    try {
      final res = await _api.get('/notifications/unread-count') as Map<String, dynamic>;
      unreadNotificationsCount = res['unread_count'] as int? ?? 0;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> markNotificationRead(int id) async {
    final index = notifications.indexWhere((n) => n.id == id);
    if (index == -1 || notifications[index].isRead) return;
    try {
      await _api.post('/notifications/$id/read');
      final n = notifications[index];
      notifications[index] = AppNotification(
        id: n.id,
        type: n.type,
        title: n.title,
        body: n.body,
        timeAgo: n.timeAgo,
        isRead: true,
        kind: n.kind,
      );
      if (unreadNotificationsCount > 0) unreadNotificationsCount--;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> markAllNotificationsRead() async {
    try {
      await _api.post('/notifications/read-all');
      notifications = notifications
          .map((n) => AppNotification(
                id: n.id,
                type: n.type,
                title: n.title,
                body: n.body,
                timeAgo: n.timeAgo,
                isRead: true,
                kind: n.kind,
              ))
          .toList();
      unreadNotificationsCount = 0;
      notifyListeners();
    } catch (_) {}
  }

  // ------- الفنادق والإقامة (Backend حقيقي) -------
  List<CompanyHotel> companyHotels = [];
  List<SaudiCity> saudiCities = [];
  bool companyHotelsLoading = false;

  Future<void> fetchCompanyHotels() async {
    companyHotelsLoading = true;
    notifyListeners();
    try {
      final res = await _api.get('/hotels') as Map<String, dynamic>;
      companyHotels = (res['hotels'] as List<dynamic>).map((e) => CompanyHotel.fromJson(e as Map<String, dynamic>)).toList();
      saudiCities = (res['saudiCities'] as List<dynamic>).map((e) => SaudiCity.fromJson(e as Map<String, dynamic>)).toList();
    } finally {
      companyHotelsLoading = false;
      notifyListeners();
    }
  }

  Future<String?> createCompanyHotel({
    required String name,
    required int cityId,
    required int stars,
    required String distanceHaram,
    String? contact,
  }) async {
    try {
      final res = await _api.post('/hotels', {
        'name': name,
        'type': 'umrah',
        'city_id': cityId,
        'stars': stars,
        'distance_haram': distanceHaram,
        'contact': contact,
      }) as Map<String, dynamic>;
      final created = CompanyHotel.fromJson(res['hotel'] as Map<String, dynamic>);
      companyHotels.add(created);
      lastCreatedHotelId = created.id;
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر إضافة الفندق';
    }
  }

  Future<String?> updateCompanyHotel({
    required int id,
    required String name,
    required int cityId,
    required int stars,
    required String distanceHaram,
    String? contact,
  }) async {
    try {
      final res = await _api.put('/hotels/$id', {
        'name': name,
        'type': 'umrah',
        'city_id': cityId,
        'stars': stars,
        'distance_haram': distanceHaram,
        'contact': contact,
      }) as Map<String, dynamic>;
      final updated = CompanyHotel.fromJson(res['hotel'] as Map<String, dynamic>);
      final idx = companyHotels.indexWhere((h) => h.id == id);
      if (idx != -1) companyHotels[idx] = updated;
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تعديل الفندق';
    }
  }

  Future<String?> deleteCompanyHotel(int id) async {
    try {
      await _api.delete('/hotels/$id');
      companyHotels.removeWhere((h) => h.id == id);
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر حذف الفندق';
    }
  }

  // ------- النقل والطيران (Backend حقيقي) -------
  List<CompanyBusCompany> busCompanies = [];
  bool busCompaniesLoading = false;

  List<CompanyBus> unassignedBuses = [];

  Future<void> fetchBusCompanies() async {
    busCompaniesLoading = true;
    notifyListeners();
    try {
      final res = await _api.get('/bus-companies') as Map<String, dynamic>;
      busCompanies =
          (res['busCompanies'] as List<dynamic>).map((e) => CompanyBusCompany.fromJson(e as Map<String, dynamic>)).toList();
      unassignedBuses =
          (res['unassignedBuses'] as List<dynamic>? ?? []).map((e) => CompanyBus.fromJson(e as Map<String, dynamic>)).toList();
    } finally {
      busCompaniesLoading = false;
      notifyListeners();
    }
  }

  Future<String?> createBusCompany({required String name, String? contact}) async {
    try {
      await _api.post('/bus-companies', {'name': name, 'contact': contact});
      await fetchBusCompanies();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر إضافة شركة الأتوبيسات';
    }
  }

  Future<String?> updateBusCompany({required int id, required String name, String? contact}) async {
    try {
      await _api.put('/bus-companies/$id', {'name': name, 'contact': contact});
      await fetchBusCompanies();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تعديل شركة الأتوبيسات';
    }
  }

  // ------- صور وفيديو الفنادق والباصات + فئة الباص (2026-11-27) -------
  int? lastCreatedHotelId;
  int? lastCreatedBusId;
  Map<int, List<CompanyMediaItem>> hotelMedia = {};
  Map<int, List<CompanyMediaItem>> busMedia = {};
  Map<int, String?> busClasses = {};

  Future<void> fetchCompanyMedia() async {
    Map<String, dynamic>? res;
    for (final path in ['/company-media', '/company-media/buses']) {
      try {
        res = await _api.get(path) as Map<String, dynamic>;
        break;
      } catch (_) {}
    }
    if (res == null) return;
    List<CompanyMediaItem> items(dynamic l) =>
        (l as List<dynamic>? ?? []).map((e) => CompanyMediaItem.fromJson(e as Map<String, dynamic>)).toList();
    final h = res['hotels'];
    hotelMedia = {
      if (h is Map) for (final e in h.entries) int.parse('${e.key}'): items(e.value),
    };
    final b = res['buses'];
    busMedia = {};
    busClasses = {};
    if (b is Map) {
      for (final e in b.entries) {
        final id = int.parse('${e.key}');
        final v = e.value as Map<String, dynamic>;
        busMedia[id] = items(v['media']);
        busClasses[id] = v['bus_class'] as String?;
      }
    }
    notifyListeners();
  }

  /// type: 'hotel' | 'bus'. Photos/videos of any size (already shrunk by the picker / prepareVideo).
  Future<String?> uploadCompanyMedia(String type, int id, List<XFile> files) async {
    if (files.isEmpty) return null;
    try {
      final parts = <MapEntry<String, List<int>>>[];
      for (var i = 0; i < files.length; i++) {
        parts.add(MapEntry('media[]::${uploadName(files[i], i)}', await files[i].readAsBytes()));
      }
      await _api.postMultipart('/company-media/$type/$id', {}, files: parts);
      await fetchCompanyMedia();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر رفع الصور/الفيديو';
    }
  }

  Future<String?> deleteCompanyMedia(String type, int mediaId) async {
    try {
      await _api.delete('/company-media/$type/$mediaId');
      (type == 'hotel' ? hotelMedia : busMedia).forEach((_, l) => l.removeWhere((m) => m.id == mediaId));
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر الحذف';
    }
  }

  /// 'economy' | 'vip'
  Future<String?> setBusClass(int busId, String? busClass) async {
    try {
      await _api.put('/buses/$busId/class', {'bus_class': busClass});
      busClasses[busId] = busClass;
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر حفظ فئة الباص';
    }
  }

  Future<String?> createBus({
    int? busCompanyId,
    required String busNumber,
    String? plateNumber,
    int? capacity,
    String? driverName,
    String? driverPhone,
  }) async {
    try {
      final res = await _api.post('/buses', {
        if (busCompanyId != null) 'bus_company_id': busCompanyId,
        'bus_number': busNumber,
        'plate_number': plateNumber,
        'capacity': capacity,
        'driver_name': driverName,
        'driver_phone': driverPhone,
      });
      lastCreatedBusId = ((res is Map ? res['bus'] : null) as Map?)?['id'] as int?;
      await fetchBusCompanies();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر إضافة الباص';
    }
  }

  Future<String?> updateBus({
    required int id,
    int? busCompanyId,
    required String busNumber,
    String? plateNumber,
    int? capacity,
    String? driverName,
    String? driverPhone,
  }) async {
    try {
      await _api.put('/buses/$id', {
        'bus_company_id': busCompanyId,
        'bus_number': busNumber,
        'plate_number': plateNumber,
        'capacity': capacity,
        'driver_name': driverName,
        'driver_phone': driverPhone,
      });
      await fetchBusCompanies();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تعديل الباص';
    }
  }

  // ------- المعتمرون/العملاء (Backend حقيقي) -------
  List<Customer> customers = [];
  bool customersLoading = false;

  String? customersError;

  Future<void> fetchCustomers({String? search}) async {
    customersLoading = true;
    notifyListeners();
    try {
      final query = search != null && search.isNotEmpty ? '?search=${Uri.encodeQueryComponent(search)}' : '';
      final res = await _api.get('/customers$query') as Map<String, dynamic>;
      customers = (res['customers'] as List<dynamic>).map((e) => Customer.fromJson(e as Map<String, dynamic>)).toList();
      customersError = null;
    } catch (e) {
      customersError = loadErrorMessage(e);
    } finally {
      customersLoading = false;
      notifyListeners();
    }
  }

  Future<String?> createCustomer({required String name, required String phone, String? email}) async {
    try {
      final res = await _api.post('/customers', {'name': name, 'phone': phone, 'email': email}) as Map<String, dynamic>;
      customers.insert(0, Customer.fromJson(res['customer'] as Map<String, dynamic>));
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر إضافة المسافر';
    }
  }

  /// رد التعديل من الباك إند بيرجّع الاسم/الجوال/الإيميل بس (من غير إحصائيات
  /// الحجوزات)، فبنحدّث نفس عنصر القايمة بدل ما نستبدله بالكامل عشان محافظش
  /// نفقد bookings_count/total_spent المعروضين بالفعل.
  Future<String?> updateCustomer({required int id, required String name, required String phone, String? email}) async {
    try {
      await _api.put('/customers/$id', {'name': name, 'phone': phone, 'email': email});
      final idx = customers.indexWhere((c) => c.id == id);
      if (idx != -1) {
        final old = customers[idx];
        customers[idx] = Customer(
          id: old.id,
          name: name,
          phone: phone,
          email: email,
          bookingsCount: old.bookingsCount,
          totalSpent: old.totalSpent,
          tripTypes: old.tripTypes,
        );
      }
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تعديل بيانات المسافر';
    }
  }

  // ------- بيانات الشركة (Backend حقيقي) -------
  CompanyInfo? companyInfo;
  bool companyInfoLoading = false;

  Future<void> fetchCompanyInfo() async {
    companyInfoLoading = true;
    notifyListeners();
    try {
      final res = await _api.get('/company') as Map<String, dynamic>;
      companyInfo = CompanyInfo.fromJson(res['company'] as Map<String, dynamic>);
    } finally {
      companyInfoLoading = false;
      notifyListeners();
    }
  }

  Future<String?> updateCompanyInfo({
    required String name,
    String? commercialRegister,
    String? email,
    String? phone,
  }) async {
    try {
      final res = await _api.put('/company', {
        'name': name,
        'type': 'umrah',
        'commercial_register': commercialRegister,
        'email': email,
        'phone': phone,
      }) as Map<String, dynamic>;
      companyInfo = CompanyInfo.fromJson(res['company'] as Map<String, dynamic>);
      companyName = companyInfo!.name;
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تحديث بيانات الشركة';
    }
  }

  // ------- بيانات الحساب البنكي (Backend حقيقي) -------
  BankInfo? bankInfo;
  bool bankInfoLoading = false;

  Future<void> fetchBankInfo() async {
    bankInfoLoading = true;
    notifyListeners();
    try {
      final res = await _api.get('/company/bank-info') as Map<String, dynamic>;
      bankInfo = BankInfo.fromJson(res);
    } finally {
      bankInfoLoading = false;
      notifyListeners();
    }
  }

  Future<String?> updateBankInfo({
    required String bankName,
    required String bankAccountHolder,
    required String bankAccountNumber,
    required String bankIban,
  }) async {
    try {
      await _api.put('/company/bank-info', {
        'bank_name': bankName,
        'bank_account_holder': bankAccountHolder,
        'bank_account_number': bankAccountNumber,
        'bank_iban': bankIban,
      });
      bankInfo = BankInfo(
        bankName: bankName,
        bankAccountHolder: bankAccountHolder,
        bankAccountNumber: bankAccountNumber,
        bankIban: bankIban,
      );
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر حفظ بيانات الحساب البنكي';
    }
  }

  // ------- فروع الشركة (Backend حقيقي) -------
  List<CompanyBranchInfo> branches = [];
  bool branchesLoading = false;

  Future<void> fetchBranches() async {
    branchesLoading = true;
    notifyListeners();
    try {
      final res = await _api.get('/branches') as Map<String, dynamic>;
      branches = (res['branches'] as List<dynamic>).map((e) => CompanyBranchInfo.fromJson(e as Map<String, dynamic>)).toList();
    } finally {
      branchesLoading = false;
      notifyListeners();
    }
  }

  Future<String?> createBranch({required String name, String? city, String? phone, String? manager}) async {
    try {
      final res = await _api.post('/branches', {'name': name, 'city': city, 'phone': phone, 'manager': manager}) as Map<String, dynamic>;
      branches.add(CompanyBranchInfo.fromJson(res['branch'] as Map<String, dynamic>));
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر إضافة الفرع';
    }
  }

  Future<String?> updateBranch({required int id, required String name, String? city, String? phone, String? manager}) async {
    try {
      final res = await _api.put('/branches/$id', {'name': name, 'city': city, 'phone': phone, 'manager': manager}) as Map<String, dynamic>;
      final updated = CompanyBranchInfo.fromJson(res['branch'] as Map<String, dynamic>);
      final idx = branches.indexWhere((b) => b.id == id);
      if (idx != -1) branches[idx] = updated;
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تعديل الفرع';
    }
  }

  Future<String?> deleteBranch(int id) async {
    try {
      await _api.delete('/branches/$id');
      branches.removeWhere((b) => b.id == id);
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر حذف الفرع';
    }
  }

  // ------- الجلسات النشطة (Backend حقيقي) -------
  List<AccountSession> accountSessions = [];
  bool sessionsLoading = false;

  Future<void> fetchAccountSessions() async {
    sessionsLoading = true;
    notifyListeners();
    try {
      final res = await _api.get('/sessions') as Map<String, dynamic>;
      accountSessions = (res['sessions'] as List<dynamic>).map((e) => AccountSession.fromJson(e as Map<String, dynamic>)).toList();
    } finally {
      sessionsLoading = false;
      notifyListeners();
    }
  }

  Future<String?> revokeSession(int id) async {
    try {
      await _api.delete('/sessions/$id');
      accountSessions.removeWhere((s) => s.id == id);
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر إنهاء الجلسة';
    }
  }

  Future<String?> revokeOtherSessions() async {
    try {
      await _api.delete('/sessions');
      accountSessions.removeWhere((s) => !s.isCurrent);
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر إنهاء الجلسات الأخرى';
    }
  }

  /// تعديل بيانات الحساب الشخصي (الاسم/البريد/الجوال) — PUT /profile.
  Future<String?> updateProfile({required String name, required String email, String? phone}) async {
    try {
      await _api.put('/profile', {'name': name, 'email': email, 'phone': phone});
      accountName = name;
      accountEmail = email;
      accountPhone = phone ?? '';
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر حفظ بيانات الحساب';
    }
  }

  Future<String?> changePassword({required String currentPassword, required String newPassword}) async {
    try {
      await _api.put('/profile/password', {
        'current_password': currentPassword,
        'password': newPassword,
        'password_confirmation': newPassword,
      });
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تغيير كلمة المرور';
    }
  }

  Future<String?> uploadCompanyLogo(List<int> bytes) async {
    try {
      final res = await _api.postMultipart('/company/logo', {}, files: [MapEntry('logo', bytes)]) as Map<String, dynamic>;
      final url = res['url'] as String?;
      if (url != null) companyLogo = url;
      if (url != null && companyInfo != null) {
        companyInfo = CompanyInfo(
          id: companyInfo!.id,
          name: companyInfo!.name,
          fullName: companyInfo!.fullName,
          type: companyInfo!.type,
          commercialRegister: companyInfo!.commercialRegister,
          foundedYear: companyInfo!.foundedYear,
          about: companyInfo!.about,
          phone: companyInfo!.phone,
          whatsapp: companyInfo!.whatsapp,
          email: companyInfo!.email,
          website: companyInfo!.website,
          addressText: companyInfo!.addressText,
          slogan: companyInfo!.slogan,
          logo: url,
        );
      }
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر رفع شعار الشركة';
    }
  }

  // ------- خيارات نموذج إنشاء البرنامج (Backend حقيقي) -------
  List<SaudiCity> tripFormCities = [];
  /// The company's own city: preselected as departure city on a new trip.
  int? tripFormDefaultCityId;
  List<AssignableHotel> tripFormHotels = [];
  List<AssignableBus> tripFormBuses = [];
  bool tripFormOptionsLoading = false;
  // add-trip-20261225: the server decides which offices use the new add-trip form.
  bool tripFormNew = false;

  /// Ramadan prices, «رحلات تحتاج تحديث» and the daily program: their buttons show only once the site offers them.
  bool officeTools = false;
  Future<int> fetchTripNeeds() async {
    final r = await _api.get('/trip-needs') as Map<String, dynamic>;
    if (!officeTools) {
      officeTools = true;
      notifyListeners();
    }
    return (r['count'] as num?)?.toInt() ?? 0;
  }
  bool tripFormSaudi = true;
  String tripFormCurrency = 'جنيه';
  List<dynamic> tripFormHijriMonths = [];

  Future<void> fetchTripFormOptions() async {
    tripFormOptionsLoading = true;
    tripFormNew = false;
    notifyListeners();
    try {
      final res = await _api.get('/umrah-trips-form-options') as Map<String, dynamic>;
      tripFormCities = (res['cities'] as List<dynamic>).map((e) => SaudiCity.fromJson(e as Map<String, dynamic>)).toList();
      tripFormDefaultCityId = (res['default_city_id'] as num?)?.toInt();
      tripFormSaudi = res['company_is_saudi'] == true;
      tripFormCurrency = res['currency'] as String? ?? 'جنيه';
      tripFormHijriMonths = res['hijri_months'] as List<dynamic>? ?? [];
      tripFormNew = res['new_form'] == true;
      tripFormHotels = (res['hotels'] as List<dynamic>).map((e) => AssignableHotel.fromJson(e as Map<String, dynamic>)).toList();
      tripFormBuses = (res['buses'] as List<dynamic>).map((e) => AssignableBus.fromJson(e as Map<String, dynamic>)).toList();
    } finally {
      tripFormOptionsLoading = false;
      notifyListeners();
    }
  }

  /// [media]: file name -> bytes, photos and videos alike.
  Future<String?> createTrip(Map<String, dynamic> data, {List<MapEntry<String, List<int>>> media = const []}) async {
    try {
      await _api.postMultipart(
        '/umrah-trips',
        data,
        files: [for (final m in media) MapEntry('images[]::${m.key}', m.value)],
      );
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر إنشاء البرنامج';
    }
  }

  Future<Map<String, dynamic>?> fetchTripEditData(int tripId) async {
    try {
      return await _api.get('/umrah-trips/$tripId/edit-data') as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  /// Saves the daily program alone (null = saved, otherwise the message to show).
  Future<String?> saveTripProgram(int tripId, List<Map<String, dynamic>> programs) async {
    try {
      await _api.put('/umrah-trips/$tripId/program', {'programs': programs});
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return t('program_save_failed');
    }
  }

  // ------- تحديد تجمّع وإشعار: مواعيد بتتبعت لمعتمري الرحلة -------

  /// {announcements, buses, ziyarat, pilgrims_count} — null لو فشل.
  Future<Map<String, dynamic>?> fetchTripAnnouncements(int tripId, {DateTime? departureDate}) async {
    final q = departureDate == null
        ? ''
        : '?departure_date=${departureDate.year}-${departureDate.month.toString().padLeft(2, '0')}-${departureDate.day.toString().padLeft(2, '0')}';
    try {
      return await _api.get('/umrah-trips/$tripId/announcements$q') as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  /// بيرجع رسالة الخطأ أو null.
  Future<String?> sendTripAnnouncement(int tripId, Map<String, dynamic> data) async {
    try {
      await _api.post('/umrah-trips/$tripId/announcements', data);
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return t('activity_save_failed');
    }
  }

  Future<String?> deleteTripAnnouncement(int tripId, int id) async {
    try {
      await _api.delete('/umrah-trips/$tripId/announcements/$id');
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return t('activity_save_failed');
    }
  }

  Future<String?> deleteTripImage(int imageId) async {
    try {
      await _api.delete('/umrah-trip-images/$imageId');
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر حذف الصورة';
    }
  }

  /// تعديل برنامج موجود — لو [images] اتبعتت بتتضاف على الصور الموجودة
  /// (الباك إند بيحافظ عليها لو keep_images=true).
  Future<String?> updateTrip(int tripId, Map<String, dynamic> data, {List<MapEntry<String, List<int>>> media = const []}) async {
    try {
      await _api.postMultipart(
        '/umrah-trips/$tripId',
        {...data, 'keep_images': true},
        files: [for (final m in media) MapEntry('images[]::${m.key}', m.value)],
        method: 'PUT',
      );
      await fetchApiTrips();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر تعديل البرنامج';
    }
  }
}
