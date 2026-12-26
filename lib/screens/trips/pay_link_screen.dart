import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/api_client.dart';
import '../../state/app_state.dart';
import '../../theme/trip_style.dart';

typedef _Map = Map<String, dynamic>;

String _money(num v) => '${v == v.roundToDouble() ? v.toInt() : v} ريال';
const _greg = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
const _week = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
String _dayText(String iso) {
  final d = DateTime.parse(iso);
  return '${_week[d.weekday - 1]} ${d.day} ${_greg[d.month - 1]}';
}

String _persons(int n) => n == 1 ? 'شخص واحد' : n == 2 ? 'شخصان' : n <= 10 ? '$n أشخاص' : '$n شخصًا';

Widget _card(List<Widget> kids) => Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: TripStyle.card,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: kids),
    );

AppBar _bar(String title) => AppBar(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      foregroundColor: TripStyle.ink,
      title: Text(title, style: TripStyle.text(18, FontWeight.w700)),
      shape: const Border(bottom: BorderSide(color: TripStyle.line)),
    );

Widget _bottom(Widget child) => Container(
      decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: TripStyle.line))),
      child: SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 10), child: child)),
    );

/// «أرسل رابط الدفع» (2026-12-27): unpaid bookings, each with a link the pilgrim pays from without signing in.
class PayLinkScreen extends StatefulWidget {
  const PayLinkScreen({super.key});

  @override
  State<PayLinkScreen> createState() => _PayLinkScreenState();
}

class _PayLinkScreenState extends State<PayLinkScreen> {
  List<_Map> bookings = [], cities = [];
  bool loading = true;
  String? error;
  String find = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = bookings.isEmpty;
      error = null;
    });
    try {
      final r = await context.read<AppState>().api.get('/pay-links') as _Map;
      if (!mounted) return;
      setState(() {
        bookings = [for (final b in r['bookings'] as List<dynamic>) _Map.from(b as Map)];
        cities = [for (final t in r['cities'] as List<dynamic>) _Map.from(t as Map)];
        loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          error = 'تعذر تحميل الصفحة. تأكد من الإنترنت ثم حاول مرة ثانية.';
        });
      }
    }
  }

  Future<void> _send(_Map b) => showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.white,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        builder: (_) => _LinkSheet(booking: b),
      );

  Future<void> _new() async {
    final b = await Navigator.of(context).push<_Map>(MaterialPageRoute(builder: (_) => _NewBookingScreen(cities: cities)));
    if (b == null || !mounted) return;
    setState(() => bookings = [b, ...bookings.where((x) => x['id'] != b['id'])]);
    await _send(b);
  }

  @override
  Widget build(BuildContext context) {
    final q = find.trim();
    final list = q.isEmpty ? bookings : bookings.where((b) => '${b['name']} ${b['ref']} ${b['phone']} ${b['trip']}'.contains(q)).toList();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: TripStyle.page,
        appBar: _bar('أرسل رابط الدفع'),
        body: loading
            ? const Center(child: CircularProgressIndicator(color: TripStyle.gold))
            : error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(error!, textAlign: TextAlign.center, style: TripStyle.text(15)),
                        const SizedBox(height: 14),
                        OutlinedButton(onPressed: _load, style: TripStyle.light, child: const Text('حاول مرة ثانية')),
                      ]),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    color: TripStyle.gold,
                    child: ListView(padding: const EdgeInsets.all(16), children: [
                      if (bookings.isEmpty)
                        _card([
                          Text('لا توجد حجوزات تنتظر الدفع', textAlign: TextAlign.center, style: TripStyle.text(16, FontWeight.w700)),
                          Text('اتصل بك معتمر؟ اضغط «حجز جديد» وأرسل له رابط الدفع.', textAlign: TextAlign.center, style: TripStyle.text(13.5, FontWeight.w400, TripStyle.grey)),
                        ])
                      else ...[
                        Text('حجوزات لم تُدفع بعد (${bookings.length})', style: TripStyle.text(16, FontWeight.w700)),
                        const SizedBox(height: 8),
                        if (bookings.length > 5) ...[
                          TextField(onChanged: (v) => setState(() => find = v), style: TripStyle.text(15), decoration: TripStyle.input('ابحث بالاسم أو رقم الحجز أو الجوال')),
                          const SizedBox(height: 10),
                        ],
                        for (final b in list) _booking(b),
                        if (list.isEmpty) Text('لا توجد نتيجة.', textAlign: TextAlign.center, style: TripStyle.text(14, FontWeight.w400, TripStyle.grey)),
                      ],
                    ]),
                  ),
        bottomNavigationBar: loading || error != null || cities.isEmpty
            ? null
            : _bottom(FilledButton.icon(onPressed: _new, style: TripStyle.main, icon: const Icon(Icons.add, size: 20), label: const Text('حجز جديد لمعتمر'))),
      ),
    );
  }

  Widget _booking(_Map b) => _card([
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text('${b['name']}'.isEmpty ? '${b['ref']}' : '${b['name']}', style: TripStyle.text(16, FontWeight.w700))),
          const SizedBox(width: 8),
          Text(_money(b['total'] as num), style: TripStyle.text(16, FontWeight.w700, TripStyle.gold)),
        ]),
        Text('${b['trip']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TripStyle.text(13.5)),
        Text(['${b['ref']}', if ('${b['date']}'.isNotEmpty) '${b['date']}', _persons((b['persons'] as num).toInt())].join(' · '),
            style: TripStyle.text(13, FontWeight.w400, TripStyle.grey)),
        const SizedBox(height: 10),
        OutlinedButton.icon(onPressed: () => _send(b), style: TripStyle.light, icon: const Icon(Icons.link, size: 20), label: const Text('أرسل رابط الدفع')),
      ]);
}

/// How much to ask for, then WhatsApp or copy.
class _LinkSheet extends StatefulWidget {
  final _Map booking;
  const _LinkSheet({required this.booking});

  @override
  State<_LinkSheet> createState() => _LinkSheetState();
}

class _LinkSheetState extends State<_LinkSheet> {
  late String pick = '${widget.booking['chosen']}';
  bool busy = false, copied = false;
  String? error;

  Future<_Map?> _link() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      return await context.read<AppState>().api.post('/pay-links/${widget.booking['id']}', {'amount': pick}) as _Map;
    } on ApiException catch (x) {
      if (mounted) setState(() => error = x.message);
    } catch (_) {
      if (mounted) setState(() => error = 'لم يتم تجهيز الرابط. تأكد من الإنترنت ثم حاول مرة ثانية.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
    return null;
  }

  Future<void> _whatsapp() async {
    final r = await _link();
    if (r == null) return;
    final ok = await launchUrl(Uri.parse('https://wa.me/${r['phone']}?text=${Uri.encodeComponent('${r['text']}')}'), mode: LaunchMode.externalApplication)
        .catchError((_) => false);
    if (!ok && mounted) setState(() => error = 'لم يفتح واتساب. انسخ الرسالة وأرسلها.');
  }

  Future<void> _copy() async {
    final r = await _link();
    if (r == null) return;
    await Clipboard.setData(ClipboardData(text: '${r['text']}'));
    if (mounted) setState(() => copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.booking;
    final options = [for (final o in b['options'] as List<dynamic>) _Map.from(o as Map)];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('رابط الدفع: ${b['name']}', style: TripStyle.text(18, FontWeight.w700)),
            Text('${b['ref']} · ${b['date']}', style: TripStyle.text(13.5, FontWeight.w400, TripStyle.grey)),
            const SizedBox(height: 12),
            Text('كم يدفع المعتمر الآن؟', style: TripStyle.text(14.5, FontWeight.w600)),
            const SizedBox(height: 6),
            for (final o in options)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Semantics(
                  selected: pick == o['key'],
                  button: true,
                  child: Material(
                    color: pick == o['key'] ? TripStyle.cream : Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12), side: BorderSide(color: pick == o['key'] ? TripStyle.gold : TripStyle.edge, width: pick == o['key'] ? 2 : 1)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: busy
                          ? null
                          : () => setState(() {
                                pick = '${o['key']}';
                                copied = false;
                                error = null;
                              }),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                        child: Row(children: [
                          Icon(pick == o['key'] ? Icons.radio_button_checked : Icons.radio_button_off, size: 20, color: pick == o['key'] ? TripStyle.gold : TripStyle.edge),
                          const SizedBox(width: 10),
                          Expanded(child: Text('${o['label']}', style: TripStyle.text(15, FontWeight.w600))),
                          Text(_money(o['amount'] as num), style: TripStyle.text(16, FontWeight.w700)),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            Text('رسوم البطاقة أو تمارا، إن وجدت، تظهر للمعتمر قبل الدفع.', style: TripStyle.text(13, FontWeight.w400, TripStyle.grey)),
            const SizedBox(height: 12),
            if (error != null || copied)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Semantics(
                    liveRegion: true,
                    child: Text(error ?? 'تم نسخ الرسالة والرابط.',
                        textAlign: TextAlign.center, style: TripStyle.text(14, FontWeight.w600, error != null ? TripStyle.warn : TripStyle.gold))),
              ),
            FilledButton.icon(
                onPressed: busy ? null : _whatsapp,
                style: TripStyle.main,
                icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white)) : const Icon(Icons.chat, size: 20),
                label: const Text('أرسل عبر واتساب')),
            const SizedBox(height: 8),
            OutlinedButton.icon(onPressed: busy ? null : _copy, style: TripStyle.light, icon: const Icon(Icons.copy, size: 19), label: const Text('نسخ الرسالة والرابط')),
          ]),
        ),
      ),
    );
  }
}

/// A pilgrim who called about a trip that is not on the site: the office writes its details (2026-12-26).
class _NewBookingScreen extends StatefulWidget {
  final List<_Map> cities;
  const _NewBookingScreen({required this.cities});

  @override
  State<_NewBookingScreen> createState() => _NewBookingScreenState();
}

class _NewBookingScreenState extends State<_NewBookingScreen> {
  static const _kinds = {'stay': 'عمرة مع السكن', 'go': 'ذهاب فقط', 'return': 'عودة فقط', 'round': 'ذهاب وعودة'};
  static const _ways = {'bus': 'باص', 'flight': 'طيران', 'none': 'بدون مواصلات'};
  String what = 'stay', by = 'bus';
  late _Map city = widget.cities.first;
  DateTime? day, back;
  TimeOfDay? time;
  int makkah = 2, madinah = 0, persons = 1, rooms = 0;
  num? total, office;
  String? error;
  bool saving = false;
  int _seq = 0;
  Timer? _wait;
  final _price = TextEditingController(), _name = TextEditingController(), _phone = TextEditingController();
  final _hotel1 = TextEditingController(), _hotel2 = TextEditingController(), _place = TextEditingController(), _more = TextEditingController();

  @override
  void dispose() {
    _wait?.cancel();
    for (final c in [_price, _name, _phone, _hotel1, _hotel2, _place, _more]) {
      c.dispose();
    }
    super.dispose();
  }

  int get _amount {
    const ar = '٠١٢٣٤٥٦٧٨٩';
    return int.tryParse(_price.text.trim().split('').map((c) => ar.contains(c) ? '${ar.indexOf(c)}' : c).join()) ?? 0;
  }

  static String _iso(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
  static String _days(int n) => n == 0 ? 'بدون' : n == 1 ? 'يوم' : n == 2 ? 'يومان' : n <= 10 ? '$n أيام' : '$n يومًا';

  _Map get _base => {'city_id': city['id'], 'price': _amount, 'persons': persons};

  /// What the pilgrim pays, worked out by the site.
  void _ask() {
    _wait?.cancel();
    final n = ++_seq;
    setState(() {
      total = null;
      error = null;
    });
    if (_amount <= 0) return;
    _wait = Timer(const Duration(milliseconds: 400), () async {
      try {
        final r = await context.read<AppState>().api.post('/pay-links/quote', _base) as _Map;
        if (mounted && n == _seq) {
          setState(() {
            total = r['total'] as num;
            office = r['office'] as num;
          });
        }
      } on ApiException catch (x) {
        if (mounted && n == _seq) setState(() => error = x.message);
      } catch (_) {
        if (mounted && n == _seq) setState(() => error = 'تعذر حساب الإجمالي. تأكد من الإنترنت.');
      }
    });
  }

  Future<void> _pickCity() async {
    final t = await showModalBottomSheet<_Map>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * .75),
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
              Text('المدينة', style: TripStyle.text(17, FontWeight.w700)),
              for (final t in widget.cities)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${t['name']}', style: TripStyle.text(15, FontWeight.w600)),
                  trailing: t['id'] == city['id'] ? const Icon(Icons.check, color: TripStyle.gold) : null,
                  onTap: () => Navigator.pop(c, t),
                ),
            ]),
          ),
        ),
      ),
    );
    if (t == null || !mounted) return;
    city = t;
    _ask();
  }

  Future<void> _pickDay({bool ret = false}) async {
    FocusScope.of(context).unfocus();
    final now = DateTime.now(), first = ret && day != null ? day! : DateTime(now.year, now.month, now.day);
    final had = ret ? back : day;
    final d = await showDatePicker(
      context: context,
      helpText: ret ? 'يوم العودة' : 'يوم السفر',
      initialDate: had == null || had.isBefore(first) ? first : had,
      firstDate: first,
      lastDate: first.add(const Duration(days: 390)),
      builder: (_, c) => Directionality(textDirection: TextDirection.rtl, child: c!),
    );
    if (d == null || !mounted) return;
    setState(() {
      error = null;
      if (ret) {
        back = d;
      } else {
        day = d;
        if (back != null && back!.isBefore(d)) back = null;
      }
    });
  }

  Future<void> _pickTime() async {
    FocusScope.of(context).unfocus();
    final p = await showTimePicker(context: context, initialTime: time ?? const TimeOfDay(hour: 14, minute: 0));
    if (p != null && mounted) setState(() => time = p);
  }

  Future<void> _save() async {
    final e = day == null
        ? 'اختر يوم السفر.'
        : what == 'stay' && makkah + madinah == 0
            ? 'اكتب عدد الأيام في مكة أو المدينة.'
            : _amount <= 0
                ? 'اكتب سعر الفرد.'
                : _name.text.trim().isEmpty
                    ? 'اكتب اسم المعتمر.'
                    : _phone.text.trim().isEmpty
                        ? 'اكتب رقم جوال المعتمر.'
                        : total == null
                            ? 'انتظر حساب الإجمالي ثم اضغط مرة ثانية.'
                            : null;
    if (e != null) return setState(() => error = e);
    setState(() {
      saving = true;
      error = null;
    });
    final nav = Navigator.of(context), stay = what == 'stay';
    try {
      final r = await context.read<AppState>().api.post('/pay-links', {
        ..._base,
        'what': what,
        'date': _iso(day!),
        if (time != null) 'time': '${'${time!.hour}'.padLeft(2, '0')}:${'${time!.minute}'.padLeft(2, '0')}',
        if (what == 'round' && back != null) 'back': _iso(back!),
        if (stay) ...{
          'by': by,
          'makkah_days': makkah,
          'madinah_days': madinah,
          'rooms': rooms,
          if (makkah > 0) 'hotel_makkah': _hotel1.text.trim(),
          if (madinah > 0) 'hotel_madinah': _hotel2.text.trim(),
        },
        'place': _place.text.trim(),
        'includes': _more.text.trim(),
        'name': _name.text.trim(),
        'phone': _phone.text.trim(),
        'shown_total': total,
      }) as _Map;
      nav.pop(_Map.from(r['booking'] as Map));
      return;
    } on ApiException catch (x) {
      if (mounted) {
        if (x.message.startsWith('تغيّر السعر')) _ask();
        setState(() => error = x.message);
      }
    } catch (_) {
      if (mounted) setState(() => error = 'لم يتم إنشاء الحجز. تأكد من الإنترنت ثم حاول مرة ثانية.');
    }
    if (mounted) setState(() => saving = false);
  }

  Widget _label(String s) => Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(s, style: TripStyle.text(14.5, FontWeight.w600)));

  Widget _head(String s) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(s, style: TripStyle.text(16, FontWeight.w700)));

  Widget _choose(String? value, String hint, VoidCallback? tap, IconData icon) => Material(
        color: value == null ? Colors.white : TripStyle.cream,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: value == null ? TripStyle.edge : TripStyle.gold)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: tap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            child: Row(children: [
              Expanded(child: Text(value ?? hint, style: TripStyle.text(15, value == null ? FontWeight.w400 : FontWeight.w600, value == null ? TripStyle.grey : TripStyle.ink))),
              Icon(icon, size: 20, color: TripStyle.gold),
            ]),
          ),
        ),
      );

  Widget _counter(String label, String value, VoidCallback? less, VoidCallback? more) => Row(children: [
        Expanded(child: Text(label, style: TripStyle.text(14.5, FontWeight.w600))),
        IconButton.outlined(onPressed: less, tooltip: 'أقل', icon: const Icon(Icons.remove)),
        SizedBox(width: 70, child: Text(value, textAlign: TextAlign.center, style: TripStyle.text(15.5, FontWeight.w700))),
        IconButton.outlined(onPressed: more, tooltip: 'أكثر', icon: const Icon(Icons.add)),
      ]);

  Widget _chips(Map<String, String> all, String on, ValueChanged<String> pick) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final e in all.entries)
          ChoiceChip(
            label: Text(e.value),
            selected: on == e.key,
            showCheckmark: false,
            selectedColor: TripStyle.gold,
            backgroundColor: Colors.white,
            side: BorderSide(color: on == e.key ? TripStyle.gold : TripStyle.edge),
            labelStyle: TripStyle.text(14, FontWeight.w600, on == e.key ? Colors.white : TripStyle.ink),
            onSelected: (_) => setState(() {
              pick(e.key);
              error = null;
            }),
          ),
      ]);

  Widget _write(String key, TextEditingController c, String hint, {int lines = 1, int max = 150}) => TextField(
      key: Key(key), controller: c, minLines: lines, maxLines: lines, inputFormatters: [LengthLimitingTextInputFormatter(max)], style: TripStyle.text(15), decoration: TripStyle.input(hint));

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 14);
    final stay = what == 'stay';
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: TripStyle.page,
        appBar: _bar('حجز جديد لمعتمر'),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          _card([
            _head('تفاصيل الرحلة'),
            _chips(_kinds, what, (k) => what = k),
            gap,
            _label(what == 'return' ? 'العودة من مكة إلى' : 'مدينة الانطلاق'),
            _choose('${city['name']}', '', _pickCity, Icons.expand_more),
            gap,
            _label('يوم السفر'),
            _choose(day == null ? null : _dayText(_iso(day!)), 'اختر اليوم', _pickDay, Icons.calendar_month_outlined),
            gap,
            _label('وقت التحرك (اختياري)'),
            _choose(time?.format(context), 'اختر الوقت', _pickTime, Icons.schedule),
            if (what == 'round') ...[
              gap,
              _label('يوم العودة (اختياري)'),
              _choose(back == null ? null : _dayText(_iso(back!)), 'اختر اليوم', () => _pickDay(ret: true), Icons.calendar_month_outlined),
            ],
            if (stay) ...[gap, _label('المواصلات'), _chips(_ways, by, (k) => by = k)],
            gap,
            _label('مكان التجمع (اختياري)'),
            _write('place', _place, 'مثال: محطة الشمال'),
          ]),
          if (stay)
            _card([
              _head('السكن'),
              _counter('أيام مكة', _days(makkah), makkah > 0 ? () => setState(() => makkah--) : null, makkah < 60 ? () => setState(() => makkah++) : null),
              if (makkah > 0) ...[const SizedBox(height: 8), _write('hotel1', _hotel1, 'فندق مكة (اختياري)')],
              gap,
              _counter('أيام المدينة', _days(madinah), madinah > 0 ? () => setState(() => madinah--) : null, madinah < 60 ? () => setState(() => madinah++) : null),
              if (madinah > 0) ...[const SizedBox(height: 8), _write('hotel2', _hotel2, 'فندق المدينة (اختياري)')],
              gap,
              _counter('غرف خاصة', rooms == 0 ? 'بدون' : '$rooms', rooms > 0 ? () => setState(() => rooms--) : null, rooms < persons ? () => setState(() => rooms++) : null),
            ]),
          _card([
            _head('العدد والسعر'),
            _counter(
                'عدد الأفراد',
                '$persons',
                persons > 1
                    ? () {
                        persons--;
                        if (rooms > persons) rooms = persons;
                        _ask();
                      }
                    : null,
                persons < 100
                    ? () {
                        persons++;
                        _ask();
                      }
                    : null),
            gap,
            _label(stay ? 'سعر الفرد بالريال، شامل السكن' : 'سعر الفرد بالريال'),
            TextField(
                key: const Key('price'),
                controller: _price,
                onChanged: (_) => _ask(),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9٠-٩]')), LengthLimitingTextInputFormatter(5)],
                style: TripStyle.text(17, FontWeight.w700),
                decoration: TripStyle.input('السعر')),
            gap,
            _label('ملاحظات للمعتمر (اختياري)'),
            _write('more', _more, 'مثال: إفطار يومي وزيارة المعالم', lines: 2, max: 400),
          ]),
          _card([
            _head('المعتمر'),
            _label('الاسم'),
            TextField(key: const Key('name'), controller: _name, textInputAction: TextInputAction.next, style: TripStyle.text(15), decoration: TripStyle.input('اسم المعتمر')),
            gap,
            _label('الجوال (واتساب)'),
            TextField(key: const Key('phone'), controller: _phone, keyboardType: TextInputType.phone, textDirection: TextDirection.ltr, style: TripStyle.text(15), decoration: TripStyle.input('05xxxxxxxx')),
          ]),
        ]),
        bottomNavigationBar: _bottom(Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Semantics(liveRegion: true, child: Text(error!, textAlign: TextAlign.center, style: TripStyle.text(14, FontWeight.w600, TripStyle.warn))),
            ),
          if (_amount > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text('يدفع المعتمر', style: TripStyle.text(15, FontWeight.w600))),
                  Text(total == null ? '…' : _money(total!), style: TripStyle.text(19, FontWeight.w700, TripStyle.gold)),
                ]),
                if (total != null && office != null && total! > office!)
                  Text('سعرك ${_money(office!)} + رسوم المنصة ${_money(total! - office!)}', style: TripStyle.text(13, FontWeight.w400, TripStyle.grey)),
              ]),
            ),
          FilledButton(
              onPressed: saving ? null : _save,
              style: TripStyle.main,
              child: saving
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                  : const Text('أنشئ الحجز وجهّز الرابط')),
        ])),
      ),
    );
  }
}
