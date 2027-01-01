import 'package:image_picker/image_picker.dart';

/// add-trip-20261225: state, rules and payload of the new add-trip form.
/// Same rules as the site form (deploy/add-trip/src/form.js); test/add_trip_test.dart
/// compares the two payloads, so change both together.

const weekNames = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت']; // 0 = Sunday, as stored
const weekOrder = ['السبت', 'الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة'];
const gregorianMonths = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
const hijriMonthNames = ['محرم', 'صفر', 'ربيع الأول', 'ربيع الآخر', 'جمادى الأولى', 'جمادى الآخرة', 'رجب', 'شعبان', 'رمضان', 'شوال', 'ذو القعدة', 'ذو الحجة'];
const _ziMakkah = ['جبل النور', 'غار حراء', 'غار ثور', 'مسجد الخيف', 'الجمرات الثلاث', 'منى', 'عرفات', 'المزدلفة', 'آبار زمزم'];
const _ziMadinah = ['زيارة قبر النبي ﷺ', 'مسجد قباء', 'البقيع', 'مسجد القبلتين', 'مسجد الفتح', 'أُحد', 'مسجد الشهداء'];

String _latin(Object? x) => '${x ?? ''}'
    .replaceAllMapped(RegExp('[٠-٩]'), (m) => '${m[0]!.codeUnitAt(0) - 0x660}')
    .replaceAllMapped(RegExp('[۰-۹]'), (m) => '${m[0]!.codeUnitAt(0) - 0x6F0}');

num _whole(num x) => x == x.roundToDouble() ? x.round() : x;

/// Typed price or count: "1,200" / "54.000" are thousands, "99.5" is a decimal.
num numOf(Object? x) {
  final s = _latin(x).replaceAll(RegExp(r'[^0-9.,٫،]'), '');
  final m = RegExp(r'^(.*)[.,٫،](\d{1,2})$').firstMatch(s);
  final whole = (m == null ? s : m[1]!).replaceAll(RegExp('[^0-9]'), '');
  if (m == null) return whole.isEmpty ? 0 : num.parse(whole);
  return _whole(num.parse('${whole.isEmpty ? '0' : whole}.${m[2]}'));
}

String fmtNum(num n) {
  final p = _whole(num.parse(n.toStringAsFixed(2))).toString().split('.');
  final i = p[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return p.length > 1 ? '$i.${p[1]}' : i;
}

String strOf(Object? x) {
  final n = num.tryParse('${x ?? ''}') ?? 0;
  return n == 0 ? '' : '${_whole(num.parse(n.toStringAsFixed(2)))}';
}

String isoOf(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
String dayLabel(String iso) {
  final p = iso.split('-').map(int.parse).toList();
  return '${p[2]} ${gregorianMonths[p[1] - 1]} ${p[0]}';
}

String t12(String t) {
  final p = t.split(':');
  final h = int.tryParse(p[0]);
  if (h == null) return '';
  return '${h % 12 == 0 ? 12 : h % 12}:${p.length > 1 ? p[1].padLeft(2, '0') : '00'}${h < 12 ? ' صباحًا' : h < 15 ? ' ظهرًا' : ' مساءً'}';
}

String periodName(String k) => k == 'am' ? 'باص النهار' : 'باص المساء';
bool _isDayBus(String t) => t.compareTo('04:00') >= 0 && t.compareTo('16:00') <= 0;

String plainText(Object? html) => '${html ?? ''}'
    .replaceAll(RegExp(r'</(p|li|div|h\d)>|<br\s*/?>', caseSensitive: false), '\n')
    .replaceAll(RegExp('<[^>]*>'), '')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&amp;', '&')
    .trim();

String _escape(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

List<T> _list<T>(Object? x) => x is List ? x.whereType<T>().toList() : <T>[];
Map<String, dynamic> _map(Object? x) => x is Map ? x.map((k, v) => MapEntry('$k', v)) : {};

class TripPic {
  final int? id; // already saved on the trip
  final String? url;
  final bool video;
  final XFile? file; // new
  TripPic({this.id, this.url, this.video = false, this.file});
}

class PreviewCard {
  final String title;
  final List<String> lines;
  PreviewCard(this.title, this.lines);
}

abstract class AddTripModel {
  final Map<String, dynamic>? trip; // edit-data
  final List<({int id, String name})> cities;
  final String today;
  int? cityId;
  int step = 1;
  final Map<String, String> v = {};
  final Map<String, String> units = {'dmk': 'كيلو', 'dmd': 'كيلو'};
  final Map<String, bool> extra = {'zi': false, 'pr': false, 'ex': false};
  final List<String> zi = [];
  final List<TripPic> pics = [];
  final List<int> removed = [];
  int cover = 0;

  AddTripModel({this.trip, required this.cities, int? defaultCityId, String? today}) : today = today ?? isoOf(DateTime.now()) {
    final t = trip;
    cityId = t == null ? defaultCityId : (t['departure_city_id'] as num?)?.toInt();
    zi.addAll(_list<String>(t?['ziyarat']));
    final programs = _list<Map>(t?['programs']);
    extra['zi'] = zi.isNotEmpty;
    extra['pr'] = programs.isNotEmpty;
    extra['ex'] = plainText(t?['description']).isNotEmpty;
    v['prog'] = programs.map((x) => '${x['title'] ?? ''}').join('\n');
    v['notes'] = plainText(t?['description']);
    for (final x in _list<Map>(t?['images'])) {
      pics.add(TripPic(id: (x['id'] as num).toInt(), url: x['url'] as String?, video: x['media_type'] == 'video'));
    }
    final c = pics.indexWhere((x) => x.id != null && x.id == t?['cover_id']);
    cover = c < 0 ? 0 : c;
    for (final k in ['dmk', 'dmd']) {
      final m = numOf(strOf(t?[k == 'dmk' ? 'distance_from_haram' : 'distance_from_haram_madinah']));
      v[k] = m == 0 ? '' : '${m >= 100 ? _whole(m / 1000) : m}';
      units[k] = m == 0 || m >= 100 ? 'كيلو' : 'متر';
    }
  }

  bool get isEdit => trip != null;
  String get city => cities.where((c) => c.id == cityId).map((c) => c.name).firstOrNull ?? '';
  num n(String k) => numOf(v[k]);
  int get daysCount => n('n') is int ? n('n').toInt() : 0;

  double _dist(String k) => double.tryParse(_latin(v[k]).replaceAll(RegExp('[٫,،]'), '.').trim()) ?? 0;
  Object metres(String k) => _dist(k) > 0 ? (units[k] == 'كيلو' ? _dist(k) * 1000 : _dist(k)).round() : '';
  List<String> hotelLine(String name, String k, String c) => _dist(k) <= 0
      ? []
      : ['${name.isNotEmpty ? name : 'فندق $c'} · ${_whole(_dist(k))} ${units[k]} عن الحرم${c == 'مكة' ? '' : ' النبوي'}'];

  // what each kind of office answers differently
  String get heading;
  List<String> get steps;
  List<String> get extraKeys;
  List<PreviewCard> get previews;
  bool get inMakkah;
  bool get inMadinah;
  String check(int step);
  Map<String, dynamic> data();
  Map<String, dynamic> stateJson();
  void restoreState(Map<String, dynamic> d);

  List<String> get ziyaratChoices => {...(inMakkah ? _ziMakkah : const <String>[]), ...(inMadinah ? _ziMadinah : const <String>[]), ...zi}.toList();

  /// First step with something missing, or null.
  (int, String)? firstError([int? upTo]) {
    for (var i = 1; i <= (upTo ?? steps.length); i++) {
      final e = check(i);
      if (e.isNotEmpty) return (i, e);
    }
    return null;
  }

  void removePic(int i) {
    final p = pics.removeAt(i);
    if (p.id != null) removed.add(p.id!);
    cover = cover == i ? 0 : cover > i ? cover - 1 : cover;
    if (cover < pics.length && pics[cover].video) {
      final c = pics.indexWhere((x) => !x.video);
      if (c >= 0) cover = c;
    }
  }

  Map<String, dynamic> toDraft() => {'step': step, 'city': cityId, 'v': v, 'units': units, 'extra': extra, 'zi': zi, ...stateJson()};

  void fromDraft(Map<String, dynamic> d) {
    step = ((d['step'] as num?)?.toInt() ?? 1).clamp(1, steps.length);
    final c = (d['city'] as num?)?.toInt();
    if (cities.any((x) => x.id == c)) cityId = c;
    _map(d['v']).forEach((k, x) => v[k] = '$x');
    _map(d['units']).forEach((k, x) => units[k] = '$x');
    _map(d['extra']).forEach((k, x) => extra[k] = x == true);
    zi
      ..clear()
      ..addAll(_list<String>(d['zi']));
    restoreState(d);
  }

  /// Everything the server gets, without the photos. Empty text = clear the field.
  Map<String, dynamic> payload() {
    final t = trip ?? const <String, dynamic>{};
    Object keep(String k, [Object other = '']) => t[k] ?? other;
    final old = _list<Map>(t['programs']);
    final lines = extra['pr']! ? (v['prog'] ?? '').split('\n').map((x) => x.trim()).where((x) => x.isNotEmpty).toList() : <String>[];
    return {
      'type': keep('type', 'economy'),
      'status': keep('status', 'active'),
      'trip_category': keep('trip_category', 'umrah'),
      'departure_city_id': cityId ?? '',
      'departure_location': keep('departure_location'),
      'dest_order': keep('dest_order', 'makkah_first'),
      'hotel_stars': keep('hotel_stars'),
      'hotel_location': keep('hotel_location'),
      'hotel_stars_madinah': keep('hotel_stars_madinah'),
      'hotel_location_madinah': keep('hotel_location_madinah'),
      'has_guide': t['has_guide'] == true ? 1 : 0,
      'has_visits': extra['zi']! && zi.isNotEmpty ? 1 : 0,
      'ziyarat': extra['zi']! ? zi.toList() : <String>[],
      for (final k in ['rooms_single', 'rooms_double', 'rooms_triple', 'rooms_quad', 'total_seats']) k: keep(k, 0),
      'excluded_services': _list<String>(t['excluded_services']),
      'included_services': _list<String>(t['included_services']),
      'programs': [
        for (var i = 0; i < lines.length; i++)
          {
            'day_number': (i < old.length ? old[i]['day_number'] : null) ?? i + 1,
            'title': lines[i],
            'location': (i < old.length ? old[i]['location'] : null) ?? '',
            'steps': i < old.length ? _list<String>(old[i]['steps']) : <String>[],
          },
      ],
      'description': keep('description'),
      'times_sent': 1,
      'day_times_sent': 1,
      'add_trip': 1,
      ...data(),
    };
  }
}

// ── offices in Saudi Arabia: 3 steps ───────────────────────────────────────

const seatKinds = ['ذهاب فقط', 'عودة فقط', 'ذهاب وعودة'];
const _seatKeys = {'ذهاب فقط': 'go', 'عودة فقط': 'return', 'ذهاب وعودة': 'round'};

class BusGroup {
  final String period, time;
  final List<String> days = []; // week day names or ISO dates
  BusGroup(this.period, this.time);
}

class SaudiTripModel extends AddTripModel {
  String kind = 'أسبوعي';
  final List<String> days = [];
  final List<String> dates = []; // ISO, sorted
  String dest = 'مكة + زيارة المدينة';
  bool diffOn = false;
  final List<String> diff = [];
  final Map<String, String> goT = {'am': '', 'pm': ''};
  final Map<String, String> dayT = {}; // day + am|pm; '' = no bus
  final Map<int, String> own = {}; // family prices typed over the computed ones
  final List<String> seats = [];
  final Map<String, String> seatT = {}, seatP = {}; // seat kind + am|pm
  final List<String> backD = [];

  SaudiTripModel({super.trip, required super.cities, super.defaultCityId, super.today}) {
    for (final k in ['mkn', 'mdn', 'p', 'p1', 'p2', 'px', 'e1', 'e2']) {
      v[k] = '';
    }
    v['n'] = '3';
    final t = trip;
    if (t == null) return;
    v['n'] = strOf(t['duration_days']);
    String per(String h) => _isDayBus(h) ? 'am' : 'pm';
    kind = t['schedule_type'] == 'daily' ? 'يومي' : t['schedule_type'] == 'recurring' ? 'أسبوعي' : 'تواريخ محددة';
    days.addAll(_list<num>(t['recurrence_days']).map((d) => weekNames[d.toInt()]));
    dates.addAll(_list<Map>(t['trip_dates']).map((d) => '${d['departure_date']}').where((d) => d.compareTo(today) >= 0));
    dates.sort();
    for (final h in _list<String>(t['departure_times'])) {
      goT[per(h)] = h;
    }
    _map(t['day_departure_times']).forEach((d, hs) {
      final name = weekNames[int.parse(d)];
      diffOn = true;
      diff.add(name);
      dayT['${name}am'] = '';
      dayT['${name}pm'] = '';
      for (final h in _list<String>(hs)) {
        dayT[name + per(h)] = h;
      }
    });
    dest = t['dest_mode'] == 'makkah_only'
        ? 'مكة فقط'
        : t['dest_mode'] == 'madinah_only'
            ? 'المدينة فقط'
            : t['madinah_stay'] == 'visit'
                ? 'مكة + زيارة المدينة'
                : 'مكة + مبيت المدينة';
    final fam = <int, Object?>{for (final f in _list<Map>(t['family_prices'])) (num.parse('${f['persons_count']}')).toInt(): f['price']};
    v['mkn'] = strOf(t['makkah_days']);
    v['mdn'] = strOf(t['madinah_days']);
    v['p'] = strOf(t['price']);
    v['p1'] = strOf(t['private_room_price']);
    v['p2'] = strOf(fam[2]);
    v['px'] = strOf(t['extra_room_price']);
    v['e1'] = strOf(t['extension_price_person']);
    v['e2'] = t['extension_per_room'] == true ? strOf(t['extension_price_family']) : '';
    for (final k in [3, 4, 5, 6]) {
      final p = numOf(strOf(fam[k]));
      if (p > 0 && p.round() != computed(k).round()) own[k] = strOf(p);
    }
    void put(String leg, String k, String? time, Object? price) {
      final name = _seatKeys.entries.firstWhere((e) => e.value == leg).key;
      if (!seats.contains(name)) seats.add(name);
      seatT[name + k] = time ?? '';
      if (strOf(price).isNotEmpty) seatP[name + k] = strOf(price);
    }

    final legs = _map(t['leg_options']);
    if (legs.isNotEmpty) {
      for (final l in ['go', 'return', 'round']) {
        for (final k in ['am', 'pm']) {
          final o = _map(_map(legs[l])[k]);
          if (o.isNotEmpty) put(l, k, o['t'] as String?, o['p']);
        }
      }
      backD.addAll(_list<num>(legs['days']).map((d) => weekNames[d.toInt()]));
      _map(legs['back']).forEach((k, h) => seatT['عودة فقط$k'] = '$h');
    } else {
      final g = _list<String>(t['departure_times']).firstOrNull, b = _list<String>(t['return_times']).firstOrNull;
      if (strOf(t['price_go_only']).isNotEmpty) put('go', g == null ? 'am' : per(g), g, t['price_go_only']);
      if (strOf(t['price_return_only']).isNotEmpty) put('return', b == null ? 'am' : per(b), b, t['price_return_only']);
      if (strOf(t['price_round_trip']).isNotEmpty) put('round', g == null ? 'am' : per(g), g, t['price_round_trip']);
      if (seats.any((x) => x != 'ذهاب فقط')) backD.addAll(weekNames);
    }
  }

  @override
  String get heading => 'رحلة من السعودية';
  @override
  List<String> get steps => const ['الموعد', 'الأسعار', 'مراجعة ونشر'];
  @override
  List<String> get extraKeys => const ['zi', 'pr'];
  bool get isStay => dest == 'مكة + مبيت المدينة';
  bool get hasStay => daysCount > 1;
  bool get byDates => kind == 'تواريخ محددة';
  @override
  bool get inMakkah => dest != 'المدينة فقط';
  @override
  bool get inMadinah => dest != 'مكة فقط';
  bool get sleepsMadinah => isStay || dest == 'المدينة فقط';
  bool get sellsReturn => seats.any((x) => x != 'ذهاب فقط');

  num computed(int k) {
    final step = (n('p2') - n('p1')).clamp(0, double.infinity) + 10;
    return _whole(n('p2') + (k - 2) * step);
  }

  num familyPrice(int k) => k == 2 ? n('p2') : (numOf(own[k]) > 0 ? numOf(own[k]) : computed(k));

  List<String> get runs => kind == 'يومي' ? weekOrder : byDates ? dates : weekOrder.where(days.contains).toList();
  String label(String d) => byDates ? dayLabel(d) : d;
  bool isDiff(String d) => diffOn && diff.contains(d) && runs.length > 1;
  String at(String d, String k) => isDiff(d) && dayT.containsKey(d + k) ? dayT[d + k]! : goT[k]!;

  /// One trip for every different departure time.
  List<BusGroup> get groups {
    final out = <BusGroup>[];
    for (final k in ['am', 'pm']) {
      for (final d in runs) {
        final t = at(d, k);
        if (t.isEmpty) continue;
        var g = out.where((x) => x.period == k && x.time == t).firstOrNull;
        if (g == null) out.add(g = BusGroup(k, t));
        g.days.add(d);
      }
    }
    return out;
  }

  String seatTime(String kind, String k) =>
      seatT[kind + k] ?? (kind == 'عودة فقط' ? '' : goT[k]!.isNotEmpty ? goT[k]! : runs.map((d) => at(d, k)).where((x) => x.isNotEmpty).firstOrNull ?? '');

  /// Gentle note under the two bus times.
  String get timeNote {
    for (final k in ['am', 'pm']) {
      final t = goT[k]!;
      if (t.isNotEmpty && _isDayBus(t) != (k == 'am')) return 'الساعة ${t12(t)} ليست من وقت ${periodName(k)}. تأكد من الوقت.';
    }
    return goT.values.any((x) => x.isNotEmpty) ? '' : 'اكتب وقتًا واحدًا على الأقل.';
  }

  String get priceNote {
    for (var k = 3; k <= 6; k++) {
      if (familyPrice(k) > 0 && familyPrice(k) < familyPrice(k - 1)) return 'سعر $k أشخاص أقل من سعر ${k == 3 ? 'شخصين' : '${k - 1} أشخاص'}. تأكد منه.';
    }
    return '';
  }

  String _nights(String k, String c) {
    final x = n(k);
    return '${x == 1 ? 'ليلة' : x == 2 ? 'ليلتان' : '$x${x <= 10 ? ' ليالٍ' : ' ليلة'}'} في $c';
  }

  String get autoTitle {
    final x = daysCount;
    return 'عمرة ${x == 1 ? 'يوم واحد' : x == 2 ? 'يومان' : x <= 10 ? '$x أيام' : '$x يومًا'} من $city';
  }

  String get title {
    final old = '${trip?['title_plain'] ?? trip?['title'] ?? ''}';
    return old.isNotEmpty && !RegExp(r'^عمرة (يوم واحد|يومان|\d+ (أيام|يومًا)) من ').hasMatch(old) ? old : autoTitle;
  }

  @override
  List<PreviewCard> get previews {
    final all = groups, place = isStay ? '${_nights('mkn', 'مكة')} و${_nights('mdn', 'المدينة')}' : dest;
    return [
      for (final g in all)
        PreviewCard(
          title + (all.length < 2 ? '' : ' – ${all.where((x) => x.period == g.period).length > 1 ? t12(g.time) : periodName(g.period)}'),
          [
            '${kind == 'يومي' && g.days.length == 7 ? 'كل يوم' : byDates ? g.days.map(dayLabel).join('، ') : 'كل ${g.days.join(' و')}'} · $place',
            'التحرك ${t12(g.time)}',
            if (hasStay && inMakkah) ...hotelLine('', 'dmk', 'مكة'),
            if (hasStay && sleepsMadinah) ...hotelLine('', 'dmd', 'المدينة'),
          ],
        ),
    ];
  }

  @override
  String check(int step) {
    if (step == 1) {
      if (kind == 'أسبوعي' && days.isEmpty) return 'اختر يوم الانطلاق.';
      if (byDates && dates.isEmpty) return 'أضف تاريخًا واحدًا على الأقل.';
      final none = runs.where((d) => at(d, 'am').isEmpty && at(d, 'pm').isEmpty).firstOrNull;
      if (none != null) return goT.values.any((x) => x.isNotEmpty) ? 'اكتب وقت يوم ${label(none)}.' : 'اكتب وقت الانطلاق.';
      if (city.isEmpty) return 'اختر مدينة الانطلاق من القائمة.';
      if (daysCount < 1 || daysCount > 60) return 'اكتب عدد الأيام.';
      if (isStay && (n('mkn') < 1 || n('mdn') < 1)) return 'اكتب عدد الليالي في مكة والمدينة.';
    }
    if (step == 2) {
      final need = {
        'p': 'الفرد في غرفة مشتركة',
        'p1': 'شخص واحد في غرفة خاصة',
        'p2': 'شخصان في غرفة خاصة',
        if (hasStay) ...{'px': 'الغرفة الإضافية', 'e1': 'تمديد الغرفة المشتركة', 'e2': 'تمديد الغرفة الخاصة'},
      }.entries.where((e) => n(e.key) == 0).map((e) => e.value);
      if (need.isNotEmpty) return 'أكمل السعر: ${need.join('، ')}';
      for (final s in seatKinds.where(seats.contains)) {
        final rows = [for (final k in ['am', 'pm']) (seatTime(s, k), numOf(seatP[s + k]))];
        if (rows.every((r) => r.$2 == 0)) return 'اكتب سعر مقعد $s، نهاري أو مسائي.';
        if (rows.any((r) => r.$2 > 0 && r.$1.isEmpty)) return 'اكتب وقت مقعد $s.';
      }
      if (sellsReturn) {
        if (backD.isEmpty) return 'اختر أيام العودة من مكة.';
        if ((seatT['عودة فقطam'] ?? '').isEmpty && (seatT['عودة فقطpm'] ?? '').isEmpty) return 'اكتب وقت العودة من مكة.';
      }
    }
    return '';
  }

  String _deadline(String iso) =>
      '${_list<Map>(trip?['trip_dates']).where((x) => x['departure_date'] == iso).firstOrNull?['booking_deadline'] ?? ''}';

  @override
  Map<String, dynamic> data() {
    final x = daysCount, md = dest == 'المدينة فقط', all = groups;
    List<int> nums(List<String> d) => d.map(weekNames.indexOf).toList()..sort();
    final legs = <String, dynamic>{};
    for (final s in seats) {
      for (final k in ['am', 'pm']) {
        final p = numOf(seatP[s + k]), h = seatTime(s, k);
        if (p > 0 && h.isNotEmpty) (legs[_seatKeys[s]!] ??= <String, dynamic>{})[k] = {'t': h, 'p': p};
      }
    }
    if (legs.containsKey('return') || legs.containsKey('round')) {
      legs['days'] = nums(backD);
      legs['back'] = {
        for (final k in ['am', 'pm'])
          if ((seatT['عودة فقط$k'] ?? '').isNotEmpty) k: seatT['عودة فقط$k'],
      };
    }
    final plan = [
      for (final g in all)
        {
          'time': g.time,
          'period': g.period,
          'by': all.length < 2 ? '${trip?['suffix'] ?? ''}' : all.where((o) => o.period == g.period).length > 1 ? 'time' : 'period',
          'days': byDates ? <int>[] : nums(g.days),
          'dates': byDates ? [for (final d in g.days) {'departure_date': d, 'booking_deadline': _deadline(d)}] : <Map>[],
        },
    ];
    final first = plan.isEmpty ? {'days': <int>[], 'dates': <Map>[], 'time': ''} : plan.first;
    final one = first['days'] as List<int>, week = one.isNotEmpty && one.length < 7;
    return {
      'title': title,
      'duration_days': x,
      'schedule_type': byDates ? 'one_time' : week ? 'recurring' : 'daily',
      'recurrence_frequency': week ? 'weekly' : '',
      'recurrence_day_of_week': week ? one.first : '',
      'recurrence_days': week ? one : <int>[],
      'trip_dates': first['dates'],
      'departure_times': [first['time']],
      'bus_type': isEdit ? trip!['bus_type'] ?? '' : '49',
      'dest_mode': md ? 'madinah_only' : dest == 'مكة فقط' ? 'makkah_only' : 'makkah_madinah',
      'madinah_stay': sleepsMadinah ? 'overnight' : dest == 'مكة فقط' ? '' : 'visit',
      'makkah_days': md ? 0 : isStay ? n('mkn') : x,
      'madinah_days': md ? x : isStay ? n('mdn') : 0,
      'hotel_name': trip?['hotel_name'] ?? '',
      'hotel_name_madinah': trip?['hotel_name_madinah'] ?? '',
      'distance_from_haram': hasStay && !md ? metres('dmk') : '',
      'distance_from_haram_madinah': hasStay && sleepsMadinah ? metres('dmd') : '',
      'price': n('p'),
      'private_room_price': n('p1'),
      'extra_room_price': hasStay ? n('px') : '',
      'extension_price_person': hasStay ? n('e1') : '',
      'extension_price_family': hasStay ? n('e2') : '',
      'family_prices': [for (var k = 2; k <= 6; k++) {'persons_count': k, 'price': familyPrice(k)}],
      'plan': {'legs': legs, 'groups': plan},
    };
  }

  @override
  Map<String, dynamic> stateJson() => {
        'kind': kind, 'days': days, 'dates': dates, 'dest': dest, 'diffOn': diffOn, 'diff': diff, 'goT': goT, 'dayT': dayT,
        'own': own.map((k, x) => MapEntry('$k', x)), 'seats': seats, 'seatT': seatT, 'seatP': seatP, 'backD': backD,
      };

  @override
  void restoreState(Map<String, dynamic> d) {
    kind = d['kind'] as String? ?? kind;
    dest = d['dest'] as String? ?? dest;
    diffOn = d['diffOn'] == true;
    days.addAll(_list<String>(d['days']));
    dates.addAll(_list<String>(d['dates']).where((x) => x.compareTo(today) >= 0));
    diff.addAll(_list<String>(d['diff']));
    seats.addAll(_list<String>(d['seats']));
    backD.addAll(_list<String>(d['backD']));
    _map(d['goT']).forEach((k, x) => goT[k] = '$x');
    _map(d['dayT']).forEach((k, x) => dayT[k] = '$x');
    _map(d['own']).forEach((k, x) => own[int.parse(k)] = '$x');
    _map(d['seatT']).forEach((k, x) => seatT[k] = '$x');
    _map(d['seatP']).forEach((k, x) => seatP[k] = '$x');
  }
}

// ── «رحلة المدينة» (madinah-trip-20261230): Saudi offices, a visit or an overnight trip to Madinah only ──
// Twin of the site form madinah-trip.blade.php.

class MadinahTripModel extends SaudiTripModel {
  bool overnight = false;

  MadinahTripModel({super.trip, required super.cities, super.defaultCityId, super.today}) {
    dest = 'المدينة فقط';
    v['p3'] = '';
    v['title'] = '';
    final t = trip;
    if (t == null) {
      v['n'] = '1';
      return;
    }
    overnight = t['madinah_stay'] != 'visit';
    for (final k in [2, 3]) {
      final row = _list<Map>(t['family_prices']).where((f) => num.parse('${f['persons_count']}').toInt() == k).firstOrNull;
      v['p$k'] = strOf(row?['price']);
    }
    final old = '${t['title_plain'] ?? t['title'] ?? ''}'.trim();
    if (old != autoTitle) v['title'] = old;
  }

  void setOvernight(bool x) {
    overnight = x;
    if (x && daysCount < 2) v['n'] = '2';
  }

  @override
  String get heading => 'رحلة المدينة';
  @override
  List<String> get steps => const ['الرحلة', 'السعر', 'العنوان والنشر'];
  @override
  List<String> get extraKeys => const [];
  @override
  bool get isStay => false;
  @override
  bool get hasStay => overnight;
  @override
  bool get sleepsMadinah => overnight;

  @override
  String get autoTitle {
    final x = daysCount, d = x == 1 ? 'يوم واحد' : x == 2 ? 'يومين' : x <= 10 ? '$x أيام' : '$x يومًا';
    return '${overnight ? 'المدينة المنورة مبيت $d' : 'زيارة المدينة المنورة${x > 1 ? ' $d' : ''}'} من $city';
  }

  @override
  String get title => (v['title'] ?? '').trim().isEmpty ? autoTitle : v['title']!.trim();

  @override
  List<PreviewCard> get previews {
    final all = groups;
    return [
      for (final g in all)
        PreviewCard(
          title + (all.length < 2 ? '' : ' – ${all.where((x) => x.period == g.period).length > 1 ? t12(g.time) : periodName(g.period)}'),
          [
            '${kind == 'يومي' && g.days.length == 7 ? 'كل يوم' : byDates ? g.days.map(dayLabel).join('، ') : 'كل ${g.days.join(' و')}'} · ${overnight ? 'المدينة مبيت' : 'المدينة زيارة'}',
            'التحرك ${t12(g.time)}',
            if (overnight) ...hotelLine('', 'dmd', 'المدينة'),
          ],
        ),
    ];
  }

  @override
  String check(int step) {
    if (step == 1) {
      final e = super.check(1);
      return e.isNotEmpty ? e : overnight && daysCount < 2 ? 'المبيت يحتاج يومين على الأقل.' : '';
    }
    if (step == 2 && n('p') == 0) return overnight ? 'اكتب سعر الشخص في غرفة مشتركة.' : 'اكتب سعر الشخص.';
    return '';
  }

  @override
  Map<String, dynamic> data() {
    final d = super.data(), notes = (v['notes'] ?? '').trim(), old = trip?['description'];
    return {
      ...d,
      'dest_order': 'madinah_first',
      'madinah_stay': overnight ? 'overnight' : 'visit',
      'madinah_days': overnight ? daysCount : 0,
      'private_room_price': overnight && n('p1') > 0 ? n('p1') : '',
      'extra_room_price': '',
      'extension_price_person': '',
      'extension_price_family': '',
      'family_prices': [
        if (overnight)
          for (final k in [2, 3])
            if (n('p$k') > 0) {'persons_count': k, 'price': n('p$k')},
      ],
      'description': notes.isEmpty
          ? ''
          : plainText(old) == notes
              ? old
              : notes.split('\n').map((x) => '<p>${_escape(x)}</p>').join(),
      'plan': {'kind': 'madinah', ...d['plan'] as Map<String, dynamic>, 'legs': <String, dynamic>{}},
    };
  }

  @override
  Map<String, dynamic> stateJson() => {...super.stateJson(), 'overnight': overnight};
  @override
  void restoreState(Map<String, dynamic> d) {
    super.restoreState(d);
    overnight = d['overnight'] == true;
    dest = 'المدينة فقط';
  }
}

// ── offices outside Saudi Arabia: 4 steps ──────────────────────────────────

const bedLabels = {6: 'غرفة مشتركة 6 أسرّة', 5: 'غرفة مشتركة 5 أسرّة', 4: 'غرفة مشتركة 4 أسرّة', 3: 'غرفة 3 أسرّة', 2: 'غرفة سريرين', 1: 'غرفة خاصة لشخص واحد'};
const includedNames = {'التأشيرة': 'تأشيرة العمرة', 'الطيران': 'الطيران', 'المواصلات': 'المواصلات', 'الإفطار': 'وجبة الإفطار', 'العشاء': 'وجبة العشاء', 'مشرف مرافق': 'مشرف مرافق'};

class OutsideTripModel extends AddTripModel {
  final String currency;
  final List<({int y, int m, DateTime start})> _hijri;
  String via = 'طيران', kind = 'كل شهر', cal = 'هجري', month = 'رمضان', gmonth = 'يناير';
  final List<String> inc = [];
  final List<({String d, String e})> fixed = []; // travel date, last booking day
  String fix = '', end = '';

  OutsideTripModel({super.trip, required super.cities, super.defaultCityId, super.today, this.currency = 'جنيه', List<dynamic> hijriMonths = const []})
      : _hijri = [for (final x in hijriMonths.whereType<List>()) (y: (x[0] as num).toInt(), m: (x[1] as num).toInt(), start: DateTime.parse('${x[2]}T00:00:00Z'))] {
    final t = trip, meta = _map(t?['trip_meta']);
    v['title'] = '${t?['title_plain'] ?? t?['title'] ?? ''}';
    v['n'] = strOf(t?['duration_days']);
    v['air'] = '${meta['air'] ?? ''}';
    v['port'] = '${meta['port'] ?? ''}';
    v['mk'] = '${t?['hotel_name'] ?? ''}';
    v['md'] = '${t?['hotel_name_madinah'] ?? ''}';
    v['mkn'] = strOf(t?['makkah_days']);
    v['mdn'] = strOf(t?['madinah_days']);
    v['day'] = '';
    for (final b in bedLabels.keys) {
      v['b$b'] = '';
    }
    if (t == null) return;
    via = meta['via'] as String? ?? via;
    for (final b in _list<Map>(t['bed_options'])) {
      v['b${b['beds']}'] = strOf(b['price']);
    }
    final r = _map(meta['rule']);
    if (r.isNotEmpty) {
      kind = r['freq'] == 'year' ? 'كل سنة' : 'كل شهر';
      cal = r['cal'] == 'h' ? 'هجري' : 'ميلادي';
      v['day'] = '${r['day']}';
      final m = (r['month'] as num?)?.toInt();
      if (m != null) r['cal'] == 'h' ? month = hijriMonthNames[m - 1] : gmonth = gregorianMonths[m - 1];
    } else if (t['schedule_type'] == 'recurring' && t['recurrence_day_of_month'] != null) {
      cal = 'ميلادي';
      v['day'] = '${t['recurrence_day_of_month']}';
    } else {
      kind = 'مواعيد محددة';
      for (final d in _list<Map>(t['trip_dates'])) {
        if ('${d['departure_date']}'.compareTo(today) >= 0) fixed.add((d: '${d['departure_date']}', e: '${d['booking_deadline'] ?? ''}'));
      }
    }
    final has = _list<String>(t['included_services']);
    inc.addAll(includedNames.keys.where((k) => has.contains(k) || has.contains(includedNames[k])));
  }

  @override
  String get heading => 'رحلة من خارج السعودية';
  @override
  List<String> get steps => const ['الرحلة', 'المواعيد', 'الأسعار', 'مراجعة ونشر'];
  @override
  List<String> get extraKeys => const ['pr', 'zi', 'ex'];
  @override
  bool get inMakkah => true;
  @override
  bool get inMadinah => true;
  bool get isFixed => kind == 'مواعيد محددة';
  bool get isHijri => cal == 'هجري';
  Map<int, num> get beds => {for (final b in bedLabels.keys) if (n('b$b') > 0) b: n('b$b')};

  ({int day, int month, int year})? _hijriOf(DateTime d) {
    for (final x in _hijri.reversed) {
      if (!x.start.isAfter(d)) {
        final day = d.difference(x.start).inDays + 1;
        return day > 30 ? null : (day: day, month: x.m, year: x.y);
      }
    }
    return null;
  }

  /// A date in both calendars.
  ({String h, String g}) both(DateTime d) {
    final h = _hijriOf(d), g = dayLabel(isoOf(d));
    return (h: h == null ? g : '${h.day} ${hijriMonthNames[h.month - 1]} ${h.year}', g: h == null ? '' : g);
  }

  List<({String d, String e})> get fixedAll => [...fixed, if (fix.isNotEmpty && !fixed.any((x) => x.d == fix)) (d: fix, e: end)]..sort((a, b) => a.d.compareTo(b.d));

  /// Next departures; day 30 falls back to the month's last day, the same as the server.
  List<String> get nextDates {
    if (isFixed) return fixedAll.map((x) => x.d).toList();
    final day = n('day'), out = <String>[];
    if (day < 1 || day > (isHijri ? 30 : 31)) return out;
    (int, int)? at(DateTime d) {
      if (!isHijri) return (d.day, d.month);
      final h = _hijriOf(d);
      return h == null ? null : (h.day, h.month);
    }

    final want = kind == 'كل سنة' ? _monthNumber : 0;
    var d = DateTime.parse('${today}T00:00:00Z');
    for (var i = 0; i < 1500 && out.length < 3; i++, d = d.add(const Duration(days: 1))) {
      final x = at(d);
      if (x == null || (want > 0 && x.$2 != want)) continue;
      if (x.$1 == day || (x.$1 < day && at(d.add(const Duration(days: 1)))?.$1 == 1)) out.add(isoOf(d));
    }
    return out;
  }

  List<({String h, String g})> get upcoming => nextDates.map((x) => both(DateTime.parse('${x}T00:00:00Z'))).toList();
  int get _monthNumber => (isHijri ? hijriMonthNames.indexOf(month) : gregorianMonths.indexOf(gmonth)) + 1;

  String get fixError => fix.isNotEmpty && fix.compareTo(today) < 0
      ? 'تاريخ السفر قديم.'
      : fix.isNotEmpty && end.isNotEmpty && end.compareTo(fix) > 0
          ? 'آخر موعد للحجز يجب أن يكون قبل السفر.'
          : '';

  /// Moves the typed date to the list; returns what is wrong, if anything.
  String addFixed() {
    if (fix.isEmpty) return 'اختر تاريخ السفر أولًا.';
    if (fixError.isNotEmpty) return fixError;
    final all = fixedAll;
    fixed
      ..clear()
      ..addAll(all);
    fix = end = '';
    return '';
  }

  List<({String t, String p})> get sample {
    final b = beds;
    if (b.isEmpty) return [];
    return [
      (t: '4 أشخاص، ${bedLabels[b.keys.first]}', p: '${fmtNum(b.values.first * 4)} $currency'),
      if (b.containsKey(2)) (t: 'شخصان، ${bedLabels[2]}', p: '${fmtNum(b[2]! * 2)} $currency'),
    ];
  }

  @override
  List<PreviewCard> get previews {
    final up = upcoming;
    return [
      PreviewCard(v['title']!, [
        '${v['n']} يومًا من $city · $via · ${v['mkn']} ليالي مكة${n('mdn') > 0 ? ' و${v['mdn']} المدينة' : ''}',
        up.isEmpty ? 'أضف موعدًا للسفر' : 'أقرب موعد: ${up.first.h}${up.first.g.isEmpty ? '' : ' (${up.first.g})'}',
        ...hotelLine(v['mk']!.trim(), 'dmk', 'مكة'),
        if (n('mdn') > 0) ...hotelLine(v['md']!.trim(), 'dmd', 'المدينة'),
      ]),
    ];
  }

  @override
  String check(int step) {
    if (step == 1) {
      if (v['title']!.trim().isEmpty) return 'اكتب اسم الرحلة.';
      if (city.isEmpty) return 'اختر مدينة السفر من القائمة.';
      if (daysCount < 1 || daysCount > 90) return 'اكتب عدد الأيام.';
      if (n('mkn') < 1) return 'اكتب عدد ليالي مكة.';
    }
    if (step == 2) {
      if (!isFixed) return n('day') < 1 || n('day') > (isHijri ? 30 : 31) ? 'اكتب يوم السفر.' : '';
      if (fixError.isNotEmpty) return fixError;
      if (fixedAll.isEmpty) return 'أضف تاريخ السفر.';
    }
    if (step == 3 && beds.isEmpty) return 'اكتب سعر نوع واحد من الغرف على الأقل.';
    return '';
  }

  @override
  Map<String, dynamic> data() {
    final t = trip ?? const <String, dynamic>{}, b = beds, madinah = n('mdn') > 0, air = via == 'طيران';
    final known = {...includedNames.keys, ...includedNames.values}, notes = v['notes']!.trim();
    return {
      'title': v['title']!.trim(),
      'duration_days': daysCount,
      'schedule_type': 'one_time',
      'recurrence_frequency': '',
      'trip_dates': isFixed ? [for (final x in fixedAll) {'departure_date': x.d, 'booking_deadline': x.e}] : <Map>[],
      'dest_mode': madinah ? 'makkah_madinah' : 'makkah_only',
      'madinah_stay': '',
      'makkah_days': n('mkn'),
      'madinah_days': n('mdn'),
      'hotel_name': v['mk']!.trim(),
      'hotel_name_madinah': madinah ? v['md']!.trim() : '',
      'distance_from_haram': metres('dmk'),
      'distance_from_haram_madinah': madinah ? metres('dmd') : '',
      'price': b.isEmpty ? 0 : b.values.reduce((x, y) => x < y ? x : y),
      'private_room_price': b[1] ?? '',
      'family_prices': [for (final k in [2, 3, 4, 5, 6]) if (b.containsKey(k)) {'persons_count': k, 'price': b[k]}],
      for (final k in ['extra_room_price', 'extension_price_person', 'extension_price_family', 'bus_type']) k: t[k] ?? '',
      'departure_times': _list<String>(t['departure_times']),
      'day_departure_times': _map(t['day_departure_times']),
      'included_services': [..._list<String>(t['included_services']).where((x) => !known.contains(x)), ...inc.map((k) => includedNames[k]!)],
      'description': !extra['ex']!
          ? ''
          : plainText(t['description']) == notes && '${t['description'] ?? ''}'.isNotEmpty
              ? t['description']
              : notes.split('\n').map((x) => '<p>${_escape(x)}</p>').join(),
      'plan': {
        'beds': b.map((k, x) => MapEntry('$k', x)),
        'rule': isFixed ? null : {'cal': isHijri ? 'h' : 'g', 'freq': kind == 'كل سنة' ? 'year' : 'month', 'day': n('day'), 'month': kind == 'كل سنة' ? _monthNumber : null},
        'meta': {'via': via, 'air': air ? v['air']!.trim() : '', 'port': air ? v['port']!.trim() : ''},
      },
    };
  }

  @override
  Map<String, dynamic> stateJson() => {
        'via': via, 'kind': kind, 'cal': cal, 'month': month, 'gmonth': gmonth, 'inc': inc, 'fix': fix, 'end': end,
        'fixed': [for (final x in fixed) [x.d, x.e]],
      };

  @override
  void restoreState(Map<String, dynamic> d) {
    via = d['via'] as String? ?? via;
    kind = d['kind'] as String? ?? kind;
    cal = d['cal'] as String? ?? cal;
    month = d['month'] as String? ?? month;
    gmonth = d['gmonth'] as String? ?? gmonth;
    fix = d['fix'] as String? ?? '';
    end = d['end'] as String? ?? '';
    inc.addAll(_list<String>(d['inc']));
    for (final x in _list<List>(d['fixed'])) {
      if ('${x[0]}'.compareTo(today) >= 0) fixed.add((d: '${x[0]}', e: '${x[1]}'));
    }
  }
}
