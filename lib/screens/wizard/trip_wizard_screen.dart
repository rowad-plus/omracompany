import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/models.dart';
import '../../services/media_prep.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';

class _FamilyPriceRow {
  final personsCtrl = TextEditingController(text: '2');
  final priceCtrl = TextEditingController();
  /// Filled automatically from the company's other prices (2026-11-24); editing it makes it manual.
  bool auto = false;
  void dispose() {
    personsCtrl.dispose();
    priceCtrl.dispose();
  }
}

class _ProgramDay {
  int dayNumber;
  final titleCtrl = TextEditingController();
  final locationCtrl = TextEditingController();
  List<TextEditingController> stepCtrls = [TextEditingController()];
  _ProgramDay(this.dayNumber);
  void dispose() {
    titleCtrl.dispose();
    locationCtrl.dispose();
    for (final c in stepCtrls) {
      c.dispose();
    }
  }
}

/// معالج إنشاء/تعديل برنامج عمرة — كل الحقول اللي الباك إند بيقبلها فعليًا
/// (جدولة، أسعار عائلية، برنامج يومي، خدمات وزيارات، صور) موصولة بالـ API.
/// لو اتبعت [editingTripId] الشاشة بتفتح في وضع التعديل وبتحمّل بيانات
/// البرنامج الموجودة قبل ما تعرض النموذج.
class TripWizardScreen extends StatefulWidget {
  final int? editingTripId;
  /// يفتح المعالج مباشرة على خطوة معينة (مثلاً 3 = البرنامج).
  final int initialStep;
  const TripWizardScreen({super.key, this.editingTripId, this.initialStep = 0});

  @override
  State<TripWizardScreen> createState() => _TripWizardScreenState();
}

class _TripWizardScreenState extends State<TripWizardScreen> with WidgetsBindingObserver {
  late int step = widget.initialStep;
  bool saving = false;
  bool loadingEditData = false;
  String? error;
  List<Map<String, dynamic>> existingImages = [];

  bool get isEdit => widget.editingTripId != null;

  // مسودة محلية لبرنامج جديد: لو خرج المستخدم في نص المعالج بنحفظ اللي كتبه
  // ونرجّعه أول ما يفتح المعالج تاني (الصور مش بتتحفظ).
  String _draftKey = 'trip_wizard_draft_0';
  bool draftRestored = false;
  bool _published = false;

  // ----- الخطوة 1: بيانات أساسية -----
  final titleCtrl = TextEditingController();
  int? cityId;
  final departureLocationCtrl = TextEditingController();
  String tripCategory = 'umrah';
  String type = 'economy';
  String status = 'active';
  String scheduleType = 'daily'; // one_time | recurring | daily
  final List<DateTime?> specificDates = [null];
  // Bus departure time(s) from the departure city, and from Makkah for the return-only price.
  final List<TimeOfDay?> goTimes = [null];
  // day-times-20261206: weekday (0 = الأحد) → its own bus departure time (e.g. الخميس بعد العصر).
  final Map<int, TimeOfDay> dayTimes = {};
  final List<TimeOfDay?> backTimes = [null];
  String recurrenceFrequency = 'weekly';
  // multi-weekday-20261206: a weekly trip can run on several weekdays (0 = الأحد).
  final Set<int> recurrenceDays = {0};
  List<int> get _sortedRecurrenceDays => recurrenceDays.toList()..sort();
  void _setRecurrenceDays(dynamic list, dynamic single) {
    final days = <int>{
      for (final d in (list is List ? list : const [])) if (d is num && d >= 0 && d <= 6) d.toInt(),
    };
    if (days.isEmpty && single is num) days.add(single.toInt());
    if (days.isEmpty) days.add(0);
    recurrenceDays
      ..clear()
      ..addAll(days);
  }
  int recurrenceDayOfMonth = 1;
  String destMode = 'makkah_madinah';
  /// Saudi companies only: 'visit' (Madinah day trip, no nights) or 'overnight'.
  String madinahStay = 'overnight';
  /// '32' | '49' passengers, or null (not chosen).
  String? busType = '49'; // new trips start economy -> 49 seats
  bool get _madinahVisit => _hasMadinah && madinahStay == 'visit';
  /// Saudi «المدينة زيارة» / «المدينة مبيت»: no Makkah days or Makkah hotel.
  bool get _madinahOnly => destMode == 'madinah_only';
  bool get _hasMadinah => destMode == 'makkah_madinah' || destMode == 'madinah_only';
  String destOrder = 'makkah_first';
  final durationCtrl = TextEditingController();
  final makkahDaysCtrl = TextEditingController();
  final madinahDaysCtrl = TextEditingController();
  final seatsCtrl = TextEditingController();

  // ----- الخطوة 2: التسعير -----
  final priceCtrl = TextEditingController();
  final List<_FamilyPriceRow> familyPrices = [];
  // Saudi only: one-way prices per person, SAR, no stay.
  final priceGoOnlyCtrl = TextEditingController();
  final priceReturnOnlyCtrl = TextEditingController();
  // «ذهاب وعودة» bus-only price (2026-12-04); empty = server default (go + 15, VIP + 25).
  final priceRoundTripCtrl = TextEditingController();
  // «تمديد الإقامة» per person per day (2026-11-24)
  final extPersonCtrl = TextEditingController();
  final extFamilyCtrl = TextEditingController();
  final extraRoomPriceCtrl = TextEditingController();
  // One person alone in a private room (optional).
  final singleRoomPriceCtrl = TextEditingController();

  // ----- الخطوة 3: الفندق والغرف -----
  final hotelNameCtrl = TextEditingController();
  int hotelStars = 4;
  final hotelLocationCtrl = TextEditingController();
  final distanceCtrl = TextEditingController();
  final hotelNameMadinahCtrl = TextEditingController();
  int hotelStarsMadinah = 4;
  final hotelLocationMadinahCtrl = TextEditingController();
  final distanceMadinahCtrl = TextEditingController();
  final roomsSingleCtrl = TextEditingController();
  final roomsDoubleCtrl = TextEditingController();
  final roomsTripleCtrl = TextEditingController();
  final roomsQuadCtrl = TextEditingController();

  // ----- الخطوة 4: البرنامج اليومي -----
  final List<_ProgramDay> programs = [];

  // ----- الخطوة 5: الخدمات والزيارات -----
  bool hasGuide = true;
  bool hasVisits = true;
  final List<String> includedServices = [];
  final List<String> excludedServices = [];
  final List<String> ziyarat = [];
  final includedCtrl = TextEditingController();
  final excludedCtrl = TextEditingController();
  final ziyaratCtrl = TextEditingController();
  final descriptionCtrl = TextEditingController();

  // ----- الخطوة 6: الصور -----
  final List<XFile> images = [];
  final _picker = ImagePicker();

  static const stepTitleKeys = [
    'step1_title',
    'step2_title',
    // No hotel step: hotels are set later from the trip's "تعيين الفندق".
    'step3_title',
    'wizard_step_services',
    'wizard_step_images',
  ];

  @override
  void initState() {
    super.initState();
    final optionsLoaded = context.read<AppState>().fetchTripFormOptions();
    if (isEdit) {
      _loadEditData();
    } else {
      programs.add(_ProgramDay(1));
      _draftKey = 'trip_wizard_draft_${context.read<AppState>().activeCompanyId ?? 0}';
      WidgetsBinding.instance.addObserver(this);
      _restoreDraft();
      optionsLoaded.then((_) => _preselectDepartureCity());
    }
  }

  /// New trip with no city yet: the company's own city right away, then the
  /// city nearest to the phone's location if location is allowed.
  Future<void> _preselectDepartureCity() async {
    if (!mounted || cityId != null) return;
    final state = context.read<AppState>();
    final cities = state.tripFormCities;
    if (cities.isEmpty) return;
    final own = state.tripFormDefaultCityId;
    if (own != null && cities.any((c) => c.id == own)) {
      setState(() => cityId = own);
    }
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) return;
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 10)),
      );
      SaudiCity? best;
      var bestD = double.infinity;
      for (final c in cities) {
        if (c.lat == null || c.lng == null) continue;
        final d = Geolocator.distanceBetween(pos.latitude, pos.longitude, c.lat!, c.lng!);
        if (d < bestD) {
          bestD = d;
          best = c;
        }
      }
      // Only when the phone is really near one of the cities (150 km).
      if (best != null && bestD < 150000 && mounted && (cityId == null || cityId == own)) {
        setState(() => cityId = best!.id);
      }
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.inactive) _saveDraft();
  }

  Map<String, dynamic> _draftData() => {
        'step': step,
        'title': titleCtrl.text,
        'city_id': cityId,
        'departure_location': departureLocationCtrl.text,
        'trip_category': tripCategory,
        'type': type,
        'status': status,
        'schedule_type': scheduleType,
        'specific_dates': specificDates.map((d) => d?.toIso8601String()).toList(),
        'go_times': _hhmmList(goTimes),
        'day_times': {for (final e in dayTimes.entries) '${e.key}': _hhmm(e.value)},
        'back_times': _hhmmList(backTimes),
        'recurrence_frequency': recurrenceFrequency,
        'recurrence_days': _sortedRecurrenceDays,
        'recurrence_day_of_month': recurrenceDayOfMonth,
        'dest_mode': destMode,
        'dest_order': destOrder,
        'madinah_stay': madinahStay,
        'bus_type': busType,
        'duration': durationCtrl.text,
        'makkah_days': makkahDaysCtrl.text,
        'madinah_days': madinahDaysCtrl.text,
        'seats': seatsCtrl.text,
        'price': priceCtrl.text,
        'price_go_only': priceGoOnlyCtrl.text,
        'price_return_only': priceReturnOnlyCtrl.text,
        'price_round_trip': priceRoundTripCtrl.text,
        'ext_person': extPersonCtrl.text,
        'ext_family': extFamilyCtrl.text,
        'extra_room_price': extraRoomPriceCtrl.text,
        'private_room_price': singleRoomPriceCtrl.text,
        'family_prices': [for (final f in familyPrices) {'persons': f.personsCtrl.text, 'price': f.priceCtrl.text}],
        'hotel_name': hotelNameCtrl.text,
        'hotel_stars': hotelStars,
        'hotel_location': hotelLocationCtrl.text,
        'distance': distanceCtrl.text,
        'hotel_name_madinah': hotelNameMadinahCtrl.text,
        'hotel_stars_madinah': hotelStarsMadinah,
        'hotel_location_madinah': hotelLocationMadinahCtrl.text,
        'distance_madinah': distanceMadinahCtrl.text,
        'rooms': [roomsSingleCtrl.text, roomsDoubleCtrl.text, roomsTripleCtrl.text, roomsQuadCtrl.text],
        'programs': [
          for (final p in programs)
            {'day': p.dayNumber, 'title': p.titleCtrl.text, 'location': p.locationCtrl.text, 'steps': p.stepCtrls.map((c) => c.text).toList()},
        ],
        'has_guide': hasGuide,
        'has_visits': hasVisits,
        'included': includedServices,
        'excluded': excludedServices,
        'ziyarat': ziyarat,
        'description': descriptionCtrl.text,
      };

  bool get _hasInput =>
      titleCtrl.text.trim().isNotEmpty ||
      cityId != null ||
      durationCtrl.text.trim().isNotEmpty ||
      priceCtrl.text.trim().isNotEmpty ||
      programs.any((p) => p.titleCtrl.text.trim().isNotEmpty);

  /// Builds the snapshot synchronously (controllers may be disposed right after).
  void _saveDraft() {
    if (isEdit || _published) return;
    final raw = _hasInput ? jsonEncode(_draftData()) : null;
    SharedPreferences.getInstance().then((p) => raw == null ? p.remove(_draftKey) : p.setString(_draftKey, raw));
  }

  Future<void> _clearDraft() async => (await SharedPreferences.getInstance()).remove(_draftKey);

  Future<void> _restoreDraft() async {
    final raw = (await SharedPreferences.getInstance()).getString(_draftKey);
    if (raw == null || !mounted) return;
    final Map<String, dynamic> d;
    try {
      d = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    String s(String k) => d[k] as String? ?? '';
    setState(() {
      draftRestored = true;
      step = (d['step'] as int? ?? 0).clamp(0, stepTitleKeys.length - 1);
      titleCtrl.text = s('title');
      cityId = d['city_id'] as int?;
      departureLocationCtrl.text = s('departure_location');
      tripCategory = d['trip_category'] as String? ?? tripCategory;
      type = d['type'] as String? ?? type;
      status = d['status'] as String? ?? status;
      scheduleType = d['schedule_type'] as String? ?? scheduleType;
      final dates = (d['specific_dates'] as List<dynamic>? ?? []).map((e) => e == null ? null : DateTime.tryParse(e as String)).toList();
      if (dates.isNotEmpty) {
        specificDates
          ..clear()
          ..addAll(dates);
      }
      recurrenceFrequency = d['recurrence_frequency'] as String? ?? recurrenceFrequency;
      if (d['recurrence_days'] != null || d['recurrence_day_of_week'] != null) _setRecurrenceDays(d['recurrence_days'], d['recurrence_day_of_week']);
      recurrenceDayOfMonth = d['recurrence_day_of_month'] as int? ?? recurrenceDayOfMonth;
      destMode = d['dest_mode'] as String? ?? destMode;
      destOrder = d['dest_order'] as String? ?? destOrder;
      madinahStay = d['madinah_stay'] as String? ?? madinahStay;
      busType = d['bus_type'] as String? ?? busType;
      _setTimes(goTimes, d['go_times']);
      _setDayTimes(d['day_times']);
      _setTimes(backTimes, d['back_times']);
      durationCtrl.text = s('duration');
      makkahDaysCtrl.text = s('makkah_days');
      madinahDaysCtrl.text = s('madinah_days');
      seatsCtrl.text = s('seats');
      priceCtrl.text = s('price');
      priceGoOnlyCtrl.text = s('price_go_only');
      priceReturnOnlyCtrl.text = s('price_return_only');
      priceRoundTripCtrl.text = s('price_round_trip');
      extPersonCtrl.text = s('ext_person');
      extFamilyCtrl.text = s('ext_family');
      extraRoomPriceCtrl.text = s('extra_room_price');
      singleRoomPriceCtrl.text = s('private_room_price');
      for (final f in (d['family_prices'] as List<dynamic>? ?? [])) {
        final row = _FamilyPriceRow();
        row.personsCtrl.text = f['persons'] as String? ?? '';
        row.priceCtrl.text = f['price'] as String? ?? '';
        familyPrices.add(row);
      }
      hotelNameCtrl.text = s('hotel_name');
      hotelStars = d['hotel_stars'] as int? ?? hotelStars;
      hotelLocationCtrl.text = s('hotel_location');
      distanceCtrl.text = s('distance');
      hotelNameMadinahCtrl.text = s('hotel_name_madinah');
      hotelStarsMadinah = d['hotel_stars_madinah'] as int? ?? hotelStarsMadinah;
      hotelLocationMadinahCtrl.text = s('hotel_location_madinah');
      distanceMadinahCtrl.text = s('distance_madinah');
      final rooms = (d['rooms'] as List<dynamic>? ?? []).cast<String>();
      final roomCtrls = [roomsSingleCtrl, roomsDoubleCtrl, roomsTripleCtrl, roomsQuadCtrl];
      for (var i = 0; i < rooms.length && i < roomCtrls.length; i++) {
        roomCtrls[i].text = rooms[i];
      }
      final days = d['programs'] as List<dynamic>? ?? [];
      if (days.isNotEmpty) {
        for (final p in programs) {
          p.dispose();
        }
        programs.clear();
        for (final p in days) {
          final day = _ProgramDay(p['day'] as int? ?? programs.length + 1);
          day.titleCtrl.text = p['title'] as String? ?? '';
          day.locationCtrl.text = p['location'] as String? ?? '';
          final steps = (p['steps'] as List<dynamic>? ?? []).cast<String>();
          day.stepCtrls = steps.isEmpty ? [TextEditingController()] : steps.map((x) => TextEditingController(text: x)).toList();
          programs.add(day);
        }
      }
      hasGuide = d['has_guide'] as bool? ?? hasGuide;
      hasVisits = d['has_visits'] as bool? ?? hasVisits;
      includedServices.addAll((d['included'] as List<dynamic>? ?? []).cast<String>());
      excludedServices.addAll((d['excluded'] as List<dynamic>? ?? []).cast<String>());
      ziyarat.addAll((d['ziyarat'] as List<dynamic>? ?? []).cast<String>());
      descriptionCtrl.text = s('description');
    });
  }

  Future<void> _startOver() async {
    await _clearDraft();
    _published = true; // don't re-save this screen's data on dispose
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const TripWizardScreen()));
  }

  Future<void> _loadEditData() async {
    setState(() => loadingEditData = true);
    final data = await context.read<AppState>().fetchTripEditData(widget.editingTripId!);
    if (!mounted) return;
    setState(() => loadingEditData = false);

    if (data == null) {
      setState(() => error = t('err_trip_load_failed'));
      return;
    }

    setState(() {
      titleCtrl.text = data['title'] as String? ?? '';
      cityId = data['departure_city_id'] as int?;
      departureLocationCtrl.text = data['departure_location'] as String? ?? '';
      tripCategory = data['trip_category'] as String? ?? 'umrah';
      type = data['type'] as String? ?? 'economy';
      status = data['status'] as String? ?? 'active';
      scheduleType = data['schedule_type'] as String? ?? 'daily';
      recurrenceFrequency = data['recurrence_frequency'] as String? ?? 'weekly';
      _setRecurrenceDays(data['recurrence_days'], data['recurrence_day_of_week']);
      recurrenceDayOfMonth = data['recurrence_day_of_month'] as int? ?? 1;
      destMode = data['dest_mode'] as String? ?? 'makkah_madinah';
      destOrder = data['dest_order'] as String? ?? 'makkah_first';
      madinahStay = data['madinah_stay'] as String? ?? 'overnight';
      final bt = data['bus_type']?.toString();
      busType = const ['6', '8', '10', '14', '32', '49'].contains(bt) ? bt : null;
      _setTimes(goTimes, data['departure_times']);
      _setDayTimes(data['day_departure_times']);
      _setTimes(backTimes, data['return_times']);
      durationCtrl.text = '${data['duration_days'] ?? ''}';
      makkahDaysCtrl.text = '${data['makkah_days'] ?? ''}';
      madinahDaysCtrl.text = '${data['madinah_days'] ?? ''}';
      seatsCtrl.text = '${data['total_seats'] ?? ''}';

      priceCtrl.text = '${data['price'] ?? ''}';
      priceGoOnlyCtrl.text = data['price_go_only'] == null ? '' : '${data['price_go_only']}'.replaceAll(RegExp(r'\.0+$'), '');
      priceReturnOnlyCtrl.text = data['price_return_only'] == null ? '' : '${data['price_return_only']}'.replaceAll(RegExp(r'\.0+$'), '');
      priceRoundTripCtrl.text = data['price_round_trip'] == null ? '' : '${data['price_round_trip']}'.replaceAll(RegExp(r'\.0+$'), '');
      extPersonCtrl.text = data['extension_price_person'] == null ? '' : '${data['extension_price_person']}'.replaceAll(RegExp(r'\.0+$'), '');
      extFamilyCtrl.text = data['extension_price_family'] == null ? '' : '${data['extension_price_family']}'.replaceAll(RegExp(r'\.0+$'), '');
      extraRoomPriceCtrl.text = data['extra_room_price'] == null ? '' : '${data['extra_room_price']}'.replaceAll(RegExp(r'\.0+$'), '');
      singleRoomPriceCtrl.text = data['private_room_price'] == null ? '' : '${data['private_room_price']}'.replaceAll(RegExp(r'\.0+$'), '');
      final prices = (data['family_prices'] as List<dynamic>? ?? []);
      for (final p in prices) {
        final row = _FamilyPriceRow();
        row.personsCtrl.text = '${p['persons_count'] ?? ''}';
        row.priceCtrl.text = '${p['price'] ?? ''}';
        familyPrices.add(row);
      }

      hotelNameCtrl.text = data['hotel_name'] as String? ?? '';
      hotelStars = data['hotel_stars'] as int? ?? 4;
      hotelLocationCtrl.text = data['hotel_location'] as String? ?? '';
      distanceCtrl.text = '${data['distance_from_haram'] ?? ''}';
      hotelNameMadinahCtrl.text = data['hotel_name_madinah'] as String? ?? '';
      hotelStarsMadinah = data['hotel_stars_madinah'] as int? ?? 4;
      hotelLocationMadinahCtrl.text = data['hotel_location_madinah'] as String? ?? '';
      distanceMadinahCtrl.text = '${data['distance_from_haram_madinah'] ?? ''}';
      roomsSingleCtrl.text = '${data['rooms_single'] ?? ''}';
      roomsDoubleCtrl.text = '${data['rooms_double'] ?? ''}';
      roomsTripleCtrl.text = '${data['rooms_triple'] ?? ''}';
      roomsQuadCtrl.text = '${data['rooms_quad'] ?? ''}';

      final days = (data['programs'] as List<dynamic>? ?? []);
      if (days.isEmpty) {
        programs.add(_ProgramDay(1));
      } else {
        for (final d in days) {
          final day = _ProgramDay(d['day_number'] as int? ?? programs.length + 1);
          day.titleCtrl.text = d['title'] as String? ?? '';
          day.locationCtrl.text = d['location'] as String? ?? '';
          final steps = (d['steps'] as List<dynamic>? ?? []);
          day.stepCtrls = steps.isEmpty
              ? [TextEditingController()]
              : steps.map((s) => TextEditingController(text: s as String)).toList();
          programs.add(day);
        }
      }

      hasGuide = data['has_guide'] as bool? ?? true;
      hasVisits = data['has_visits'] as bool? ?? true;
      includedServices.addAll((data['included_services'] as List<dynamic>? ?? []).cast<String>());
      excludedServices.addAll((data['excluded_services'] as List<dynamic>? ?? []).cast<String>());
      ziyarat.addAll((data['ziyarat'] as List<dynamic>? ?? []).cast<String>());
      descriptionCtrl.text = data['description'] as String? ?? '';

      existingImages = (data['images'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
    });
  }

  @override
  void dispose() {
    if (!isEdit) {
      _saveDraft();
      WidgetsBinding.instance.removeObserver(this);
    }
    titleCtrl.dispose();
    departureLocationCtrl.dispose();
    durationCtrl.dispose();
    makkahDaysCtrl.dispose();
    madinahDaysCtrl.dispose();
    seatsCtrl.dispose();
    priceCtrl.dispose();
    priceGoOnlyCtrl.dispose();
    priceReturnOnlyCtrl.dispose();
    priceRoundTripCtrl.dispose();
    extPersonCtrl.dispose();
    extFamilyCtrl.dispose();
    extraRoomPriceCtrl.dispose();
    singleRoomPriceCtrl.dispose();
    hotelNameCtrl.dispose();
    hotelLocationCtrl.dispose();
    distanceCtrl.dispose();
    hotelNameMadinahCtrl.dispose();
    hotelLocationMadinahCtrl.dispose();
    distanceMadinahCtrl.dispose();
    roomsSingleCtrl.dispose();
    roomsDoubleCtrl.dispose();
    roomsTripleCtrl.dispose();
    roomsQuadCtrl.dispose();
    includedCtrl.dispose();
    excludedCtrl.dispose();
    ziyaratCtrl.dispose();
    descriptionCtrl.dispose();
    for (final f in familyPrices) {
      f.dispose();
    }
    for (final p in programs) {
      p.dispose();
    }
    super.dispose();
  }

  String t(String key) => context.watch<AppState>().t(key);

  /// 2026-11-24: fill family prices up to 6 from the company's own prices — same rule as the site:
  /// family prices decide the step (average + 10 SAR); the single-room price helps only with one family price.
  /// Auto rows are updated in place (no focus jumps); a row the company edits becomes manual.
  void _famAutoFill() {
    final pts = <MapEntry<int, double>>[];
    for (final f in familyPrices) {
      if (f.auto) continue;
      final n = int.tryParse(f.personsCtrl.text.trim()) ?? 0;
      final p = double.tryParse(f.priceCtrl.text.trim()) ?? 0;
      if (n >= 2 && p > 0) pts.add(MapEntry(n, p));
    }
    final single = double.tryParse(singleRoomPriceCtrl.text.trim()) ?? 0;
    if (single > 0 && pts.length < 2) pts.add(MapEntry(1, single));
    pts.sort((a, b) => a.key.compareTo(b.key));

    final targets = <int, int>{};
    if (pts.length >= 2) {
      final lo = pts.first, hi = pts.last;
      final step = (hi.value - lo.value) / (hi.key - lo.key) + 10;
      final manual = familyPrices.where((f) => !f.auto).map((f) => int.tryParse(f.personsCtrl.text.trim())).toSet();
      for (var n = 2; n <= 6; n++) {
        if (manual.contains(n)) continue;
        MapEntry<int, double>? below;
        for (final x in pts) {
          if (x.key < n) below = x;
        }
        if (below == null) continue;
        targets[n] = (below.value + (n - below.key) * step).round();
      }
    }
    // update / drop existing auto rows
    for (final f in familyPrices.where((f) => f.auto).toList()) {
      final n = int.tryParse(f.personsCtrl.text.trim());
      final want = n == null ? null : targets.remove(n);
      if (want == null) {
        familyPrices.remove(f);
        WidgetsBinding.instance.addPostFrameCallback((_) => f.dispose());
      } else if (f.priceCtrl.text != '$want') {
        f.priceCtrl.text = '$want';
      }
    }
    var added = false;
    for (final e in targets.entries) {
      if (familyPrices.length >= 10) break;
      added = true;
      final row = _FamilyPriceRow()..auto = true;
      row.personsCtrl.text = '${e.key}';
      row.priceCtrl.text = '${e.value}';
      familyPrices.add(row);
    }
    // Re-order only when rows were added, so typing never moves the row being edited.
    if (added) {
      familyPrices.sort((a, b) =>
          (int.tryParse(a.personsCtrl.text.trim()) ?? 99).compareTo(int.tryParse(b.personsCtrl.text.trim()) ?? 99));
    }
  }

  int get _totalDays {
    final mk = _madinahOnly ? 0 : (int.tryParse(makkahDaysCtrl.text.trim()) ?? 0);
    final md = _hasMadinah && !_madinahVisit
        ? (int.tryParse(madinahDaysCtrl.text.trim()) ?? 0)
        : 0;
    return (mk + md) < 1 ? 1 : mk + md;
  }

  void _next() {
    if (step == 0) {
      if (titleCtrl.text.trim().isEmpty || cityId == null || (!_madinahOnly && makkahDaysCtrl.text.trim().isEmpty)) {
        setState(() => error = t('err_trip_basic_required'));
        return;
      }
    }
    if (step == 1 && priceCtrl.text.trim().isEmpty) {
      setState(() => error = t('err_trip_price_required'));
      return;
    }
    // 2026-12-04: the private-room (1 person) price is required for every trip.
    if (step == 1 && (double.tryParse(singleRoomPriceCtrl.text.trim()) ?? 0) <= 0) {
      setState(() => error = t('err_single_room_required'));
      return;
    }
    if (step == 1 &&
        !familyPrices.any((f) =>
            int.tryParse(f.personsCtrl.text.trim()) == 2 &&
            (double.tryParse(f.priceCtrl.text.trim()) ?? 0) > 0)) {
      setState(() => error = t('err_two_room_required'));
      return;
    }
    setState(() => error = null);
    if (step < stepTitleKeys.length - 1) {
      setState(() => step++);
      _saveDraft();
    } else {
      _submit();
    }
  }

  void _prev() {
    setState(() => step = (step - 1).clamp(0, stepTitleKeys.length - 1));
    _saveDraft();
  }

  Future<void> _pickImages() async {
    // Any size: the phone shrinks each photo before upload (the server makes a
    // small WebP from it as well).
    final picked = await _picker.pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 75);
    if (picked.isNotEmpty) setState(() => images.addAll(picked));
  }

  static final _videoExt = RegExp(r'\.(mp4|mov|m4v|webm|3gp)$', caseSensitive: false);
  bool _isVideo(XFile f) =>
      (f.mimeType ?? '').startsWith('video/') || _videoExt.hasMatch(f.name) || _videoExt.hasMatch(f.path);

  /// Trip video of any size, shown in the trip's gallery. It is shrunk on the
  /// phone first (640x480 MP4) so even a long video uploads quickly; the server
  /// then brings it down to at most 2 MB.
  Future<void> _pickVideo() async {
    final v = await _picker.pickVideo(source: ImageSource.gallery);
    if (v == null || !mounted) return;
    final shrunk = await prepareVideo(context, v, t('preparing_video'));
    if (!mounted) return;
    if (shrunk == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('err_video_too_big'))));
      return;
    }
    setState(() => images.add(shrunk));
  }

  Future<void> _submit() async {
    setState(() {
      saving = true;
      error = null;
    });

    final data = <String, dynamic>{
      'departure_city_id': cityId,
      if (departureLocationCtrl.text.trim().isNotEmpty) 'departure_location': departureLocationCtrl.text.trim(),
      'title': titleCtrl.text.trim(),
      'trip_category': context.read<AppState>().companyIsSaudi ? 'umrah' : tripCategory,
      'type': type,
      'status': status,
      'schedule_type': scheduleType,
      'price': double.tryParse(priceCtrl.text.trim()) ?? 0,
      'extra_room_price': double.tryParse(extraRoomPriceCtrl.text.trim()),
      'private_room_price': double.tryParse(singleRoomPriceCtrl.text.trim()),
      'extension_price_person': double.tryParse(extPersonCtrl.text.trim()),
      'extension_price_family': double.tryParse(extFamilyCtrl.text.trim()),
      if (context.read<AppState>().companyIsSaudi) ...{
        'price_go_only': double.tryParse(priceGoOnlyCtrl.text.trim()),
        'price_return_only': double.tryParse(priceReturnOnlyCtrl.text.trim()),
        'price_round_trip': double.tryParse(priceRoundTripCtrl.text.trim()),
      },
      // Duration = Makkah days + Madinah nights (none for a Madinah day visit).
      'duration_days': _totalDays,
      'dest_mode': destMode,
      'dest_order': destMode == 'makkah_madinah' ? destOrder : null,
      'makkah_days': _madinahOnly ? 0 : int.tryParse(makkahDaysCtrl.text.trim()),
      'madinah_days': _madinahVisit ? 0 : (_hasMadinah ? int.tryParse(madinahDaysCtrl.text.trim()) : null),
      if (context.read<AppState>().companyIsSaudi && _hasMadinah) 'madinah_stay': madinahStay,
      'total_seats': int.tryParse(seatsCtrl.text.trim()),
      'bus_type': busType,
      'times_sent': 1,
      'departure_times': _hhmmList(goTimes),
      'day_times_sent': 1,
      if (_dayTimesAllowed)
        'day_departure_times': {
          for (final e in dayTimes.entries)
            if (_runDays.contains(e.key)) '${e.key}': [_hhmm(e.value)],
        },
      if (context.read<AppState>().companyIsSaudi) 'return_times': _hhmmList(backTimes),
      if (scheduleType == 'recurring') 'recurrence_frequency': recurrenceFrequency,
      if (scheduleType == 'recurring' && recurrenceFrequency == 'weekly') ...{
        'recurrence_day_of_week': _sortedRecurrenceDays.first,
        'recurrence_days': _sortedRecurrenceDays,
      },
      if (scheduleType == 'recurring' && recurrenceFrequency == 'monthly') 'recurrence_day_of_month': recurrenceDayOfMonth,
      if (scheduleType == 'one_time')
        'trip_dates': specificDates
            .where((d) => d != null)
            .map((d) => {'departure_date': d!.toIso8601String().split('T').first})
            .toList(),
      if (!_madinahOnly && hotelNameCtrl.text.trim().isNotEmpty) ...{
        'hotel_name': hotelNameCtrl.text.trim(),
        'hotel_stars': hotelStars,
        'hotel_location': hotelLocationCtrl.text.trim(),
        'distance_from_haram': int.tryParse(distanceCtrl.text.trim()),
      },
      if (_hasMadinah && !_madinahVisit && hotelNameMadinahCtrl.text.trim().isNotEmpty) ...{
        'hotel_name_madinah': hotelNameMadinahCtrl.text.trim(),
        'hotel_stars_madinah': hotelStarsMadinah,
        'hotel_location_madinah': hotelLocationMadinahCtrl.text.trim(),
        'distance_from_haram_madinah': int.tryParse(distanceMadinahCtrl.text.trim()),
      },
      'rooms_single': int.tryParse(roomsSingleCtrl.text.trim()),
      'rooms_double': int.tryParse(roomsDoubleCtrl.text.trim()),
      'rooms_triple': int.tryParse(roomsTripleCtrl.text.trim()),
      'rooms_quad': int.tryParse(roomsQuadCtrl.text.trim()),
      'has_guide': hasGuide,
      'has_visits': hasVisits,
      'description': descriptionCtrl.text.trim().isEmpty ? null : descriptionCtrl.text.trim(),
      'included_services': includedServices,
      'excluded_services': excludedServices,
      'ziyarat': ziyarat,
      'family_prices': [
        for (final f in familyPrices)
          if (f.personsCtrl.text.trim().isNotEmpty && f.priceCtrl.text.trim().isNotEmpty)
            {'persons_count': int.tryParse(f.personsCtrl.text.trim()), 'price': double.tryParse(f.priceCtrl.text.trim())},
      ],
      'programs': [
        for (final p in programs)
          if (p.titleCtrl.text.trim().isNotEmpty)
            {
              'day_number': p.dayNumber,
              'title': p.titleCtrl.text.trim(),
              'location': p.locationCtrl.text.trim().isEmpty ? null : p.locationCtrl.text.trim(),
              'steps': p.stepCtrls.map((c) => c.text.trim()).where((s) => s.isNotEmpty).toList(),
            },
      ],
    };

    final media = <MapEntry<String, List<int>>>[];
    for (var i = 0; i < images.length; i++) {
      final f = images[i];
      final ext = _isVideo(f)
          ? (RegExp(r'\.(\w+)$').firstMatch(f.name)?.group(1) ?? 'mp4')
          : 'jpg';
      media.add(MapEntry('media_$i.$ext', await f.readAsBytes()));
    }

    final result = isEdit
        ? await context.read<AppState>().updateTrip(widget.editingTripId!, data, media: media)
        : await context.read<AppState>().createTrip(data, media: media);
    if (!mounted) return;
    setState(() => saving = false);

    if (result == null) {
      if (!isEdit) {
        _published = true;
        await _clearDraft();
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(isEdit ? t('wizard_updated_snackbar') : t('wizard_published_snackbar'))));
    } else {
      setState(() => error = result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: Text(isEdit ? t('wizard_edit_title') : t('wizard_title')), foregroundColor: AppColors.text),
      body: (state.tripFormOptionsLoading && state.tripFormCities.isEmpty) || loadingEditData
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: LinearProgressIndicator(
                          value: (step + 1) / stepTitleKeys.length,
                          minHeight: 5,
                          backgroundColor: AppColors.surface2,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                          '${t('wizard_step_word')} ${step + 1} ${t('wizard_of_word')} ${stepTitleKeys.length} — ${t(stepTitleKeys[step])}',
                          style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                    ],
                  ),
                ),
                if (draftRestored)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                      decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(10)),
                      child: Row(
                        children: [
                          const Icon(Icons.restore, size: 16, color: AppColors.primary),
                          const SizedBox(width: 8),
                          Expanded(child: Text(t('wizard_draft_restored'), style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary))),
                          TextButton(onPressed: saving ? null : _startOver, child: Text(t('action_start_over'), style: const TextStyle(fontSize: 12))),
                        ],
                      ),
                    ),
                  ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(top: 6),
                      decoration: BoxDecoration(color: AppColors.dangerLight, borderRadius: BorderRadius.circular(10)),
                      child: Text(error!, style: const TextStyle(fontSize: 12, color: AppColors.danger)),
                    ),
                  ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(18),
                    children: [_buildStep(state)],
                  ),
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                    child: Row(
                      children: [
                        if (step > 0) ...[
                          SizedBox(
                            width: 46,
                            height: 46,
                            child: OutlinedButton(
                              onPressed: saving ? null : _prev,
                              style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                              child: const Icon(Icons.arrow_back, size: 18),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: ElevatedButton(
                            onPressed: saving ? null : _next,
                            child: saving
                                ? const SizedBox(
                                    height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                : Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(step == stepTitleKeys.length - 1
                                          ? (isEdit ? t('action_save_changes') : t('wizard_publish'))
                                          : t('wizard_next')),
                                      const SizedBox(width: 6),
                                      Icon(step == stepTitleKeys.length - 1 ? Icons.check : Icons.arrow_forward, size: 18),
                                    ],
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildStep(AppState state) {
    switch (step) {
      case 0:
        return _stepBasicInfo(state);
      case 1:
        return _stepPricing();
      case 2:
        return _stepProgram();
      case 3:
        return _stepServices();
      default:
        return _stepImages();
    }
  }

  Widget _stepBasicInfo(AppState state) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(controller: titleCtrl, decoration: InputDecoration(labelText: t('field_program_name'))),
        const SizedBox(height: 14),
        _cityField(state.tripFormCities),
        const SizedBox(height: 8),
        Text(t('wizard_departure_location_hint'), style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
        const SizedBox(height: 8),
        TextField(
          controller: departureLocationCtrl,
          decoration: InputDecoration(labelText: t('wizard_departure_location')),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            // Saudi companies: every program is umrah, so no choice here.
            if (!context.watch<AppState>().companyIsSaudi) ...[
            Expanded(
              child: DropdownButtonFormField<String>(
                value: tripCategory,
                decoration: InputDecoration(labelText: t('label_program')),
                items: [
                  DropdownMenuItem(value: 'umrah', child: Text(t('trip_category_umrah'))),
                  DropdownMenuItem(value: 'hajj', child: Text(t('trip_category_hajj'))),
                  DropdownMenuItem(value: 'combined', child: Text(t('trip_category_combined'))),
                ],
                onChanged: (v) => setState(() => tripCategory = v ?? tripCategory),
              ),
            ),
            const SizedBox(width: 10),
            ],
            Expanded(
              child: DropdownButtonFormField<String>(
                value: type,
                decoration: InputDecoration(labelText: t('field_trip_class')),
                items: [
                  DropdownMenuItem(value: 'economy', child: Text(t('tier_economy'))),
                  DropdownMenuItem(value: 'premium', child: Text(t('tier_premium'))),
                  DropdownMenuItem(value: 'vip', child: Text(t('opt_luxury_vip'))),
                ],
                // Tier sets the usual bus (VIP 32, economy / premium 49); still editable.
                onChanged: (v) => setState(() {
                  type = v ?? type;
                  busType = type == 'vip' ? '32' : '49';
                }),
              ),
            ),
          ],
        ),
        // No status field: new trips are active, an edit keeps the trip's
        // current status (pause/resume stays on the trips list).
        const SizedBox(height: 18),
        Text(t('schedule_system_label'), style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _scheduleOption('daily', Icons.repeat, t('schedule_daily_title'), t('schedule_daily_desc'))),
            const SizedBox(width: 8),
            Expanded(child: _scheduleOption('one_time', Icons.push_pin_outlined, t('schedule_specific_title'), t('schedule_specific_desc'))),
            const SizedBox(width: 8),
            Expanded(
                child: _scheduleOption('recurring', Icons.event_repeat_outlined, t('schedule_recurring_title'), t('schedule_recurring_desc'))),
          ],
        ),
        const SizedBox(height: 4),
        if (scheduleType == 'one_time') _specificDatesSection(),
        if (scheduleType == 'recurring') _recurringScheduleSection(),
        _timesSection(goTimes, t('departure_times_label'), t('departure_times_hint')),
        if (_dayTimesAllowed) _dayTimesSection(),
        const SizedBox(height: 14),
        Text(t('destination_label'), style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
        const SizedBox(height: 8),
        if (context.watch<AppState>().companyIsSaudi)
          _saudiDestinationSelect()
        else ...[
          _destinationOption('makkah_madinah', t('destination_both_title'), t('destination_both_desc')),
          _destinationOption('makkah_only', t('destination_mecca_title'), t('destination_mecca_desc')),
        ],
        if (destMode == 'makkah_madinah' && !_madinahVisit) ...[
          const SizedBox(height: 10),
          Text(t('city_order_label'), style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _cityOrderOption('makkah_first', t('city_order_mecca_first'))),
              const SizedBox(width: 8),
              Expanded(child: _cityOrderOption('madinah_first', t('city_order_medina_first'))),
            ],
          ),
        ],
        const SizedBox(height: 14),
        // Bus type (all countries): 6 / 8 / 10 / 14 / 32 / 49 passengers.
        SizedBox(
          height: 50,
          child: DropdownButtonFormField<String>(
            value: busType,
            isExpanded: true,
            decoration: InputDecoration(
                labelText: t('field_bus_type'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12)),
            items: [
              for (final n in const ['6', '8', '10', '14'])
                DropdownMenuItem(value: n, child: Text(t('bus_type_$n'))),
              DropdownMenuItem(value: '32', child: Text(t('bus_type_32'))),
              DropdownMenuItem(value: '49', child: Text(t('bus_type_49'))),
            ],
            onChanged: (v) => setState(() => busType = v),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            if (!_madinahOnly)
            Expanded(
              child: TextField(
                controller: makkahDaysCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: t('field_days_in_mecca')),
              ),
            ),
            if (_hasMadinah && !_madinahVisit) ...[
              if (!_madinahOnly) const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: madinahDaysCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: t('field_days_in_medina')),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  /// Arabic-insensitive key for sorting/searching city names (أ/إ/آ→ا، ة→ه، ى→ي).
  static String _cityKey(String s) => s
      .trim()
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll(RegExp(r'^ال'), '')
      .toLowerCase();

  /// مدينة الانطلاق: قائمة مرتبة أبجديًا مع بحث، بدل القائمة المنسدلة الطويلة.
  Widget _cityField(List<SaudiCity> cities) {
    final selected = cities.where((c) => c.id == cityId).firstOrNull;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _pickCity(cities),
      child: InputDecorator(
        isEmpty: selected == null,
        decoration: InputDecoration(labelText: t('field_departure_city'), suffixIcon: const Icon(Icons.arrow_drop_down)),
        child: Text(selected?.name ?? ''),
      ),
    );
  }

  Future<void> _pickCity(List<SaudiCity> cities) async {
    final sorted = [...cities]..sort((a, b) => _cityKey(a.name).compareTo(_cityKey(b.name)));
    final searchHint = context.read<AppState>().t('search_city_hint');
    final emptyText = context.read<AppState>().t('search_city_empty');
    final picked = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) {
        var query = '';
        return StatefulBuilder(builder: (ctx, setSheet) {
          final q = _cityKey(query);
          final list = q.isEmpty ? sorted : sorted.where((c) => _cityKey(c.name).contains(q)).toList();
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.75,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: TextField(
                      autofocus: true,
                      decoration: InputDecoration(hintText: searchHint, prefixIcon: const Icon(Icons.search)),
                      onChanged: (v) => setSheet(() => query = v),
                    ),
                  ),
                  Expanded(
                    child: list.isEmpty
                        ? Center(child: Text(emptyText, style: const TextStyle(color: AppColors.textMuted)))
                        : ListView.builder(
                            itemCount: list.length,
                            itemBuilder: (_, i) => ListTile(
                              title: Text(list[i].name),
                              trailing: list[i].id == cityId ? const Icon(Icons.check, color: AppColors.primary) : null,
                              onTap: () => Navigator.of(ctx).pop(list[i].id),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          );
        });
      },
    );
    if (picked != null && mounted) setState(() => cityId = picked);
  }

  /// Compares a private-room row with the shared-room price for the same
  /// group (per-person price × persons), which is what customers pay when
  /// they don't choose a private room.
  Widget _familyRowHint(_FamilyPriceRow row) {
    final n = int.tryParse(row.personsCtrl.text.trim());
    final price = double.tryParse(row.priceCtrl.text.trim());
    final unit = double.tryParse(priceCtrl.text.trim());
    String text = '';
    Color color = AppColors.textSecondary;
    if (n == 1) {
      text = t('family_pricing_one_person_warning');
      color = AppColors.danger;
    } else if (n != null && n > 1 && unit != null && unit > 0) {
      final shared = unit * n;
      if (price != null && price > 0 && price < shared) {
        text = '${t('family_pricing_cheaper_warning')} (${shared.toStringAsFixed(0)})';
        color = AppColors.danger;
      } else {
        text = '${t('family_pricing_shared_hint')} $n × ${unit.toStringAsFixed(0)} = ${shared.toStringAsFixed(0)}';
      }
    }
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4, right: 4, left: 4),
      child: Text(text, style: TextStyle(fontSize: 11, color: color)),
    );
  }

  Widget _stepPricing() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: priceCtrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: t('field_price_per_person')),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 18),
        Text(t('single_room_price_label'),
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
        const SizedBox(height: 4),
        Text(t('single_room_price_hint'), style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
        const SizedBox(height: 10),
        TextField(
          controller: singleRoomPriceCtrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: t('field_single_room_price')),
          onChanged: (_) => setState(_famAutoFill),
        ),
        const SizedBox(height: 18),
        Text(t('family_pricing_label'),
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
        const SizedBox(height: 4),
        Text(t('family_pricing_hint'), style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
        const SizedBox(height: 8),
        for (var i = 0; i < familyPrices.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: familyPrices[i].personsCtrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(labelText: t('room_occupant_count_label')),
                        onChanged: (_) {
                          familyPrices[i].auto = false;
                          setState(_famAutoFill);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: familyPrices[i].priceCtrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: t('field_price_paid'),
                          filled: familyPrices[i].auto,
                          fillColor: const Color(0xFFFFFBEB),
                        ),
                        onChanged: (_) {
                          familyPrices[i].auto = false;
                          setState(_famAutoFill);
                        },
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18, color: AppColors.danger),
                      onPressed: () => setState(() {
                        familyPrices[i].dispose();
                        familyPrices.removeAt(i);
                      }),
                    ),
                  ],
                ),
                if (familyPrices[i].auto)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(t('family_auto_hint'),
                        style: const TextStyle(fontSize: 11.5, color: Color(0xFFB45309))),
                  ),
                _familyRowHint(familyPrices[i]),
              ],
            ),
          ),
        OutlinedButton.icon(
          onPressed: familyPrices.length >= 10 ? null : () => setState(() => familyPrices.add(_FamilyPriceRow())),
          icon: const Icon(Icons.add, size: 18),
          label: Text(t('action_add_family_pricing')),
        ),
        const SizedBox(height: 22),
        Text(t('extra_room_price_label'),
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
        const SizedBox(height: 4),
        Text(t('extra_room_price_hint'), style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
        const SizedBox(height: 10),
        TextField(
          controller: extraRoomPriceCtrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: t('field_extra_room_price')),
        ),
        const SizedBox(height: 22),
        Text(t('extension_prices_label'),
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
        const SizedBox(height: 4),
        Text(t('extension_prices_hint'), style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
        const SizedBox(height: 10),
        TextField(
          controller: extPersonCtrl,
          keyboardType: TextInputType.number,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: t('field_extension_person')),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: extFamilyCtrl,
          keyboardType: TextInputType.number,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: t('field_extension_family')),
        ),
        Builder(builder: (_) {
          final ep = double.tryParse(extPersonCtrl.text.trim()) ?? 0;
          final ef = double.tryParse(extFamilyCtrl.text.trim()) ?? 0;
          if (ep <= 0 && ef <= 0) return const SizedBox.shrink();
          String f(double v) => v.toStringAsFixed(0);
          final fam = ef > 0 ? ef : ep;
          return Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10)),
            child: Text(
              [
                if (ep > 0) t('extension_example_person').replaceAll('{p}', f(ep)).replaceAll('{t}', f(ep * 3)),
                t('extension_example_family').replaceAll('{p}', f(fam)).replaceAll('{t}', f(fam * 12)),
              ].join('\n'),
              style: const TextStyle(fontSize: 12, height: 1.6),
            ),
          );
        }),
        if (context.watch<AppState>().companyIsSaudi) ...[
          const SizedBox(height: 22),
          Text(t('one_way_prices_label'),
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
          const SizedBox(height: 4),
          Text(t('one_way_prices_hint'), style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
          const SizedBox(height: 10),
          TextField(
            controller: priceGoOnlyCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: t('field_price_go_only'), suffixText: 'ر.س'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: priceReturnOnlyCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: t('field_price_return_only'), suffixText: 'ر.س'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: priceRoundTripCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
                labelText: t('field_price_round_trip'),
                hintText: t('field_price_round_trip_hint'),
                suffixText: 'ر.س'),
          ),
          const SizedBox(height: 16),
          _timesSection(backTimes, t('return_times_label'), t('return_times_hint')),
        ],
      ],
    );
  }

  // ignore: unused_element
  Widget _stepHotel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(t('fact_hotel_mecca'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        TextField(controller: hotelNameCtrl, decoration: InputDecoration(labelText: t('field_hotel_name'))),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                value: hotelStars,
                decoration: InputDecoration(labelText: t('field_star_count')),
                items: [5, 4, 3, 2, 1].map((s) => DropdownMenuItem(value: s, child: Text('$s ${t('unit_stars')}'))).toList(),
                onChanged: (v) => setState(() => hotelStars = v ?? hotelStars),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: distanceCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: t('field_distance_from_haram')),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(controller: hotelLocationCtrl, decoration: InputDecoration(labelText: t('field_city'))),
        if (_hasMadinah && !_madinahVisit) ...[
          const SizedBox(height: 20),
          Text(t('fact_hotel_medina'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          TextField(controller: hotelNameMadinahCtrl, decoration: InputDecoration(labelText: t('field_hotel_name'))),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  value: hotelStarsMadinah,
                  decoration: InputDecoration(labelText: t('field_star_count')),
                  items: [5, 4, 3, 2, 1].map((s) => DropdownMenuItem(value: s, child: Text('$s ${t('unit_stars')}'))).toList(),
                  onChanged: (v) => setState(() => hotelStarsMadinah = v ?? hotelStarsMadinah),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: distanceMadinahCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: t('field_distance_from_haram')),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(controller: hotelLocationMadinahCtrl, decoration: InputDecoration(labelText: t('field_city'))),
        ],
        const SizedBox(height: 20),
        Text(t('wizard_rooms_label'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: TextField(controller: roomsSingleCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: t('wizard_room_single')))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: roomsDoubleCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: t('wizard_room_double')))),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: TextField(controller: roomsTripleCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: t('wizard_room_triple')))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: roomsQuadCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: t('wizard_room_quad')))),
          ],
        ),
      ],
    );
  }

  Widget _stepProgram() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var di = 0; di < programs.length; di++)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surface,
              border: Border.all(color: AppColors.border),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('${t('day_word_prefix')} ${programs[di].dayNumber}',
                        style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600)),
                    if (programs.length > 1)
                      IconButton(
                        icon: const Icon(Icons.close, size: 18, color: AppColors.danger),
                        onPressed: () => setState(() {
                          programs[di].dispose();
                          programs.removeAt(di);
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(controller: programs[di].titleCtrl, decoration: InputDecoration(labelText: t('field_day_title'))),
                const SizedBox(height: 10),
                TextField(controller: programs[di].locationCtrl, decoration: InputDecoration(labelText: t('field_city'))),
                const SizedBox(height: 10),
                for (var si = 0; si < programs[di].stepCtrls.length; si++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: programs[di].stepCtrls[si],
                            decoration: InputDecoration(
                                labelText: programs[di].stepCtrls.length > 1 ? '${t('field_activity')} ${si + 1}' : t('field_day_activities')),
                          ),
                        ),
                        if (programs[di].stepCtrls.length > 1)
                          IconButton(
                            icon: const Icon(Icons.close, size: 16, color: AppColors.textMuted),
                            onPressed: () => setState(() {
                              programs[di].stepCtrls[si].dispose();
                              programs[di].stepCtrls.removeAt(si);
                            }),
                          ),
                      ],
                    ),
                  ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () => setState(() => programs[di].stepCtrls.add(TextEditingController())),
                    icon: const Icon(Icons.add, size: 16),
                    label: Text(t('action_add_activity')),
                  ),
                ),
              ],
            ),
          ),
        OutlinedButton.icon(
          onPressed: () => setState(() => programs.add(_ProgramDay(programs.length + 1))),
          icon: const Icon(Icons.add, size: 18),
          label: Text(t('action_add_new_day')),
        ),
      ],
    );
  }

  Widget _stepServices() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: hasGuide,
          title: Text(t('wizard_has_guide'), style: const TextStyle(fontSize: 13)),
          onChanged: (v) => setState(() => hasGuide = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: hasVisits,
          title: Text(t('wizard_has_visits'), style: const TextStyle(fontSize: 13)),
          onChanged: (v) => setState(() => hasVisits = v),
        ),
        const SizedBox(height: 10),
        _tagInput(t('services_label'), includedCtrl, includedServices),
        const SizedBox(height: 16),
        _tagInput(t('wizard_excluded_services'), excludedCtrl, excludedServices),
        const SizedBox(height: 16),
        _tagInput(t('wizard_ziyarat'), ziyaratCtrl, ziyarat),
        const SizedBox(height: 16),
        TextField(
          controller: descriptionCtrl,
          maxLines: 5,
          decoration: InputDecoration(labelText: t('field_detailed_description')),
        ),
      ],
    );
  }

  Widget _tagInput(String label, TextEditingController ctrl, List<String> list) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: ctrl,
                onSubmitted: (v) {
                  if (v.trim().isNotEmpty) {
                    setState(() {
                      list.add(v.trim());
                      ctrl.clear();
                    });
                  }
                },
                decoration: InputDecoration(hintText: t('wizard_add_tag_hint')),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.add_circle_outline, color: AppColors.primary),
              onPressed: () {
                if (ctrl.text.trim().isNotEmpty) {
                  setState(() {
                    list.add(ctrl.text.trim());
                    ctrl.clear();
                  });
                }
              },
            ),
          ],
        ),
        if (list.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: list
                .map((s) => Chip(
                      label: Text(s, style: const TextStyle(fontSize: 11.5)),
                      onDeleted: () => setState(() => list.remove(s)),
                    ))
                .toList(),
          ),
        ],
      ],
    );
  }

  Future<void> _removeExistingImage(int index) async {
    final img = existingImages[index];
    final result = await context.read<AppState>().deleteTripImage(img['id'] as int);
    if (!mounted) return;
    if (result == null) {
      setState(() => existingImages.removeAt(index));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result)));
    }
  }

  Widget _stepImages() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: _pickImages,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.border, width: 1.5),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                const Icon(Icons.cloud_upload_outlined, size: 28, color: AppColors.textMuted),
                const SizedBox(height: 8),
                Text(t('upload_photos_hint'), style: const TextStyle(color: AppColors.textMuted, fontSize: 12.5)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 8),
          child: Text(t('media_auto_shrink_hint'), style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
        ),
        OutlinedButton.icon(
          onPressed: _pickVideo,
          icon: const Icon(Icons.videocam_outlined),
          label: Text(t('upload_video')),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        ),
        if (existingImages.isNotEmpty) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (var i = 0; i < existingImages.length; i++)
                Stack(
                  children: [
                    Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                        color: existingImages[i]['media_type'] == 'video' ? Colors.black : null,
                        image: existingImages[i]['media_type'] == 'video'
                            ? null
                            : DecorationImage(image: NetworkImage(existingImages[i]['url'] as String), fit: BoxFit.cover),
                      ),
                      child: existingImages[i]['media_type'] == 'video'
                          ? const Icon(Icons.play_circle_fill, color: Colors.white, size: 32)
                          : null,
                    ),
                    Positioned(
                      top: -6,
                      right: -6,
                      child: IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.cancel, size: 20, color: AppColors.danger),
                        onPressed: () => _removeExistingImage(i),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
        if (images.isNotEmpty) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (var i = 0; i < images.length; i++)
                Stack(
                  children: [
                    if (_isVideo(images[i]))
                      Container(
                        width: 84,
                        height: 84,
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.play_circle_fill, color: Colors.white, size: 32),
                      )
                    else
                    FutureBuilder<Uint8List>(
                      future: images[i].readAsBytes(),
                      builder: (ctx, snap) => Container(
                        width: 84,
                        height: 84,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border),
                          image: snap.hasData ? DecorationImage(image: MemoryImage(snap.data!), fit: BoxFit.cover) : null,
                        ),
                      ),
                    ),
                    Positioned(
                      top: -6,
                      right: -6,
                      child: IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.cancel, size: 20, color: AppColors.danger),
                        onPressed: () => setState(() => images.removeAt(i)),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _scheduleOption(String value, IconData icon, String title, String subtitle) {
    final selected = scheduleType == value;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => scheduleType = value),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected ? AppColors.primaryLight : AppColors.surface,
            border: Border.all(color: selected ? AppColors.primary : AppColors.border),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: AppColors.primary, size: 20),
              const SizedBox(height: 8),
              Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
              const SizedBox(height: 2),
              Text(subtitle, style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }

  String _fmtDate(DateTime d) => '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';

  Future<void> _pickDate(DateTime? initial, ValueChanged<DateTime> onPicked) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: initial ?? DateTime.now(),
      firstDate: DateTime(2023),
      lastDate: DateTime(2045),
    );
    if (picked != null) onPicked(picked);
  }

  // ── bus times (2026-11-24) ──
  static String _hhmm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static List<String> _hhmmList(List<TimeOfDay?> list) =>
      (list.whereType<TimeOfDay>().map(_hhmm).toSet().toList()..sort());

  // ── day-times-20261206: a different departure time for one weekday ──
  bool get _dayTimesAllowed =>
      scheduleType == 'daily' || (scheduleType == 'recurring' && recurrenceFrequency == 'weekly');

  /// Weekdays the trip runs on (0 = الأحد).
  List<int> get _runDays => scheduleType == 'daily' ? const [0, 1, 2, 3, 4, 5, 6] : _sortedRecurrenceDays;

  void _setDayTimes(dynamic raw) {
    dayTimes.clear();
    if (raw is! Map) return;
    raw.forEach((k, v) {
      final dow = int.tryParse('$k');
      final first = v is List ? (v.isEmpty ? null : v.first) : v;
      final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch('${first ?? ''}');
      if (dow != null && dow >= 0 && dow <= 6 && m != null) {
        dayTimes[dow] = TimeOfDay(hour: int.parse(m.group(1)!), minute: int.parse(m.group(2)!));
      }
    });
  }

  Future<void> _addDayTime() async {
    final free = _runDays.where((d) => !dayTimes.containsKey(d)).toList();
    if (free.isEmpty) return;
    final day = await showModalBottomSheet<int>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text(t('day_time_pick_day'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            ),
            for (final d in free)
              ListTile(title: Text(t(_weekdayKeys[d])), onTap: () => Navigator.pop(ctx, d)),
          ],
        ),
      ),
    );
    if (day == null || !mounted) return;
    final picked = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 15, minute: 30));
    if (picked != null) setState(() => dayTimes[day] = picked);
  }

  Widget _dayTimesSection() {
    final shown = dayTimes.entries.where((e) => _runDays.contains(e.key)).toList()..sort((a, b) => a.key.compareTo(b.key));
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t('day_time_hint'), style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final e in shown)
                InputChip(
                  avatar: const Icon(Icons.event_available, size: 18),
                  label: Text('${t(_weekdayKeys[e.key])} — ${e.value.format(context)}',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  onPressed: () async {
                    final picked = await showTimePicker(context: context, initialTime: e.value);
                    if (picked != null) setState(() => dayTimes[e.key] = picked);
                  },
                  onDeleted: () => setState(() => dayTimes.remove(e.key)),
                ),
              if (_runDays.any((d) => !dayTimes.containsKey(d)))
                ActionChip(
                  avatar: const Icon(Icons.more_time, size: 18),
                  label: Text(t('day_time_add')),
                  onPressed: _addDayTime,
                ),
            ],
          ),
        ],
      ),
    );
  }

  void _setTimes(List<TimeOfDay?> target, dynamic raw) {
    final parsed = <TimeOfDay?>[];
    for (final v in (raw is List ? raw : const [])) {
      final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch('$v');
      if (m != null) parsed.add(TimeOfDay(hour: int.parse(m.group(1)!), minute: int.parse(m.group(2)!)));
    }
    target
      ..clear()
      ..addAll(parsed.isEmpty ? [null] : parsed);
  }

  Widget _timesSection(List<TimeOfDay?> times, String label, String hint) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
          const SizedBox(height: 4),
          Text(hint, style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (var i = 0; i < times.length; i++)
                InputChip(
                  avatar: const Icon(Icons.schedule, size: 18),
                  label: Text(times[i] == null ? '--:--' : times[i]!.format(context),
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  onPressed: () async {
                    final picked = await showTimePicker(
                        context: context, initialTime: times[i] ?? const TimeOfDay(hour: 8, minute: 0));
                    if (picked != null) setState(() => times[i] = picked);
                  },
                  onDeleted: () => setState(() {
                    times.removeAt(i);
                    if (times.isEmpty) times.add(null);
                  }),
                ),
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: Text(t('action_add_time')),
                onPressed: () => setState(() => times.add(null)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _specificDatesSection() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < specificDates.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => _pickDate(specificDates[i], (d) => setState(() => specificDates[i] = d)),
                      child: InputDecorator(
                        decoration: InputDecoration(labelText: t('field_repeats_every')),
                        child: Text(specificDates[i] != null ? _fmtDate(specificDates[i]!) : '—', style: const TextStyle(fontSize: 14)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 42,
                    height: 42,
                    child: OutlinedButton(
                      onPressed: () => setState(() => specificDates.removeAt(i)),
                      style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                      child: const Icon(Icons.close, size: 16),
                    ),
                  ),
                ],
              ),
            ),
          OutlinedButton.icon(
            onPressed: () => setState(() => specificDates.add(null)),
            icon: const Icon(Icons.add, size: 18),
            label: Text(t('action_add_date')),
          ),
        ],
      ),
    );
  }

  static const _weekdayKeys = ['weekday_sun', 'weekday_mon', 'weekday_tue', 'weekday_wed', 'weekday_thu', 'weekday_fri', 'weekday_sat'];

  Widget _recurringScheduleSection() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            value: recurrenceFrequency,
            decoration: InputDecoration(labelText: t('field_repeats_every')),
            items: [
              DropdownMenuItem(value: 'weekly', child: Text(t('unit_week'))),
              DropdownMenuItem(value: 'monthly', child: Text(t('unit_month'))),
            ],
            onChanged: (v) => setState(() => recurrenceFrequency = v ?? recurrenceFrequency),
          ),
          const SizedBox(height: 14),
          if (recurrenceFrequency == 'weekly') ...[
            Text(t('field_repeat_days_label'), style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < _weekdayKeys.length; i++)
                  FilterChip(
                    label: Text(t(_weekdayKeys[i])),
                    selected: recurrenceDays.contains(i),
                    // at least one day stays selected
                    onSelected: (on) => setState(() {
                      if (on) {
                        recurrenceDays.add(i);
                      } else if (recurrenceDays.length > 1) {
                        recurrenceDays.remove(i);
                      }
                    }),
                  ),
              ],
            ),
          ] else
            DropdownButtonFormField<int>(
              value: recurrenceDayOfMonth,
              decoration: InputDecoration(labelText: t('field_day_of_month')),
              items: [for (var d = 1; d <= 31; d++) DropdownMenuItem(value: d, child: Text('$d'))],
              onChanged: (v) => setState(() => recurrenceDayOfMonth = v ?? recurrenceDayOfMonth),
            ),
        ],
      ),
    );
  }

  /// Saudi companies: one 50px select — Makkah only / Madinah day visit /
  /// Madinah overnight (the overnight choice shows the Madinah days field).
  Widget _saudiDestinationSelect() {
    final value = destMode == 'makkah_only'
        ? 'makkah_only'
        : (_madinahOnly ? 'madinah_$madinahStay' : madinahStay);
    return SizedBox(
      height: 50,
      child: DropdownButtonFormField<String>(
        value: value,
        isExpanded: true,
        decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 12)),
        items: [
          DropdownMenuItem(value: 'makkah_only', child: Text(t('dest_sa_makkah_only'))),
          DropdownMenuItem(value: 'visit', child: Text(t('dest_sa_madinah_visit'))),
          DropdownMenuItem(value: 'overnight', child: Text(t('dest_sa_madinah_overnight'))),
          DropdownMenuItem(value: 'madinah_visit', child: Text(t('dest_sa_madinah_only_visit'))),
          DropdownMenuItem(value: 'madinah_overnight', child: Text(t('dest_sa_madinah_only_overnight'))),
        ],
        onChanged: (v) => setState(() {
          if (v == 'makkah_only') {
            destMode = 'makkah_only';
          } else if (v == 'madinah_visit' || v == 'madinah_overnight') {
            destMode = 'madinah_only';
            madinahStay = v == 'madinah_visit' ? 'visit' : 'overnight';
            destOrder = 'makkah_first';
          } else {
            destMode = 'makkah_madinah';
            madinahStay = v == 'visit' ? 'visit' : 'overnight';
            if (madinahStay == 'visit') destOrder = 'makkah_first';
          }
        }),
      ),
    );
  }

  Widget _destinationOption(String value, String title, String subtitle) {
    final selected = destMode == value;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => destMode = value),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected ? AppColors.primaryLight : AppColors.surface,
            border: Border.all(color: selected ? AppColors.primary : AppColors.border),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              const Icon(Icons.mosque_outlined, color: AppColors.primary, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                    Text(subtitle, style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cityOrderOption(String value, String title) {
    final selected = destOrder == value;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => destOrder = value),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppColors.primaryLight : AppColors.surface,
          border: Border.all(color: selected ? AppColors.primary : AppColors.border),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(title, style: TextStyle(fontSize: 13, fontWeight: selected ? FontWeight.w600 : FontWeight.w400)),
      ),
    );
  }
}
