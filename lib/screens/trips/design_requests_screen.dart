import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../state/app_state.dart';
import '../../theme/trip_style.dart';

/// «طلبات العمرة الخاصة» (2026-12-26): what customers asked for in «صمّم عمرتك», and the office's one offer for each.
class DesignRequestsScreen extends StatefulWidget {
  const DesignRequestsScreen({super.key});

  @override
  State<DesignRequestsScreen> createState() => _DesignRequestsScreenState();
}

String _n(num v) => '${v.toInt()}'.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
String _days(int d) => d == 1 ? 'يوم' : d == 2 ? 'يومان' : d <= 10 ? '$d أيام' : '$d يومًا';
String _people(int n) => n == 1 ? 'شخص واحد' : n == 2 ? 'شخصان' : n <= 10 ? '$n أشخاص' : '$n شخصًا';
int _i(dynamic v) => (v as num?)?.toInt() ?? 0;
String _s(dynamic v) => v == null ? '' : '$v';
String _ymd(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

const _states = {
  'review': ('عند المراجعة', Color(0xFF92600A)),
  'approved': ('وصل للعميل', Color(0xFF1D4ED8)),
  'rejected': ('يحتاج تعديل', Color(0xFFB91C1C)),
  'booked': ('حجزه العميل', Color(0xFF166534)),
  'closed': ('اختار العميل مكتبًا آخر', Color(0xFF5B6472)),
  'expired': ('انتهى', Color(0xFF5B6472)),
  'withdrawn': ('سحبت العرض', Color(0xFF5B6472)),
};

Widget _tag(String s, Color c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(color: c.withValues(alpha: .1), borderRadius: BorderRadius.circular(20)),
    child: Text(s, style: TripStyle.text(12.5, FontWeight.w700, c)));

List<(String, String)> _facts(Map<String, dynamic> r) {
  final stars = {_s(r['stars_makkah']), _s(r['stars_madinah'])}.where((x) => x.isNotEmpty).join('، ');
  final mk = _i(r['makkah_days']), md = _i(r['madinah_days']);
  return [
    ('من', _s(r['city'])),
    ('السفر', _s(r['date']).isEmpty ? 'موعد مرن' : '${r['date']}${r['flex'] == true ? ' (مرن)' : ''}'),
    ('العدد', '${_people(_i(r['persons']))}${_i(r['children']) > 0 ? ' (${r['adults']} بالغ + ${r['children']} طفل)' : ''}${_i(r['infants']) > 0 ? ' + ${r['infants']} رضيع' : ''}'),
    ('المدة', [if (mk > 0) 'مكة ${_days(mk)}', if (md > 0) 'المدينة ${_days(md)}'].join(' + ')),
    ('الوسيلة', r['transport'] == 'bus' ? 'باص' : r['transport'] == 'flight' ? 'طيران ${_s(r['flight'])}' : ''),
    ('الفندق', stars),
    ('الغرفة', _s(r['room'])),
    ('يريد أيضًا', (r['extras'] as List? ?? const []).join('، ')),
    ('ملاحظة', _s(r['notes'])),
  ].where((x) => x.$2.trim().isNotEmpty).toList();
}

Widget _factRows(List<(String, String)> f) => Column(children: [
      for (final (k, v) in f)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 84, child: Text(k, style: TripStyle.text(14, FontWeight.w400, TripStyle.grey))),
            Expanded(child: Text(v, style: TripStyle.text(14, FontWeight.w600))),
          ]),
        ),
    ]);

class _DesignRequestsScreenState extends State<DesignRequestsScreen> {
  List<Map<String, dynamic>>? _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await context.read<AppState>().api.get('/design-requests') as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _rows = [for (final x in r['data'] as List) Map<String, dynamic>.from(x as Map)];
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _open(Map<String, dynamic> r) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => DesignOfferScreen(request: r)));
    if (mounted) _load();
  }

  Widget _card(Map<String, dynamic> r) {
    final o = r['offer'] as Map?;
    final st = o == null ? ('طلب جديد', TripStyle.gold) : _states[o['status']] ?? ('', TripStyle.grey);
    final f = _facts(r);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _open(r),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: TripStyle.card,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('من ${_s(r['city']).isEmpty ? _s(r['country']) : r['city']} · ${_people(_i(r['persons']))}', style: TripStyle.text(16, FontWeight.w700))),
              _tag(st.$1, st.$2),
            ]),
            const SizedBox(height: 4),
            Text([for (final x in f) if (const ['السفر', 'المدة', 'الوسيلة', 'الفندق'].contains(x.$1)) x.$2].join(' · '),
                style: TripStyle.text(13.5, FontWeight.w400, TripStyle.grey)),
            const SizedBox(height: 8),
            Text(
                o == null
                    ? 'أرسل عرضك'
                    : _s(o['review_note']).isNotEmpty
                        ? 'خدمة العملاء: ${o['review_note']}'
                        : 'عرضك ${_n(o['price'] as num)} للشخص',
                style: TripStyle.text(14, FontWeight.w700, TripStyle.gold)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return Scaffold(
      backgroundColor: TripStyle.page,
      appBar: AppBar(title: const Text('طلبات العمرة الخاصة')),
      body: rows == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator(color: TripStyle.gold)
                  : Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_error!, textAlign: TextAlign.center, style: TripStyle.text(14)),
                      TextButton(onPressed: _load, child: const Text('حاول مرة ثانية')),
                    ]))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 40), children: [
                Text('عملاء طلبوا عمرة خاصة بهم. أرسل عرضك بالسعر ويصل للعميل مباشرة، ثم يقارن ويحجز. يصلك اسمه ورقمه بعد الحجز.',
                    style: TripStyle.text(13.5, FontWeight.w400, TripStyle.grey)),
                const SizedBox(height: 12),
                if (rows.isEmpty)
                  Padding(
                      padding: const EdgeInsets.only(top: 60),
                      child: Text('لا توجد طلبات الآن. يصلك إشعار عند وصول طلب من مدينتك.', textAlign: TextAlign.center, style: TripStyle.text(15))),
                for (final r in rows) _card(r),
              ]),
            ),
    );
  }
}

class DesignOfferScreen extends StatefulWidget {
  final Map<String, dynamic> request;
  const DesignOfferScreen({super.key, required this.request});

  @override
  State<DesignOfferScreen> createState() => _DesignOfferScreenState();
}

class _DesignOfferScreenState extends State<DesignOfferScreen> {
  late Map<String, dynamic> r = widget.request;
  Map? get _o => r['offer'] as Map?;
  late final _price = TextEditingController(text: _o == null ? '' : '${_o!['price']}');
  late final _hmk = TextEditingController(text: _s(_o?['hotel_makkah']));
  late final _mmk = TextEditingController(text: _s(_o?['hotel_makkah_m']));
  late final _hmd = TextEditingController(text: _s(_o?['hotel_madinah']));
  late final _mmd = TextEditingController(text: _s(_o?['hotel_madinah_m']));
  late final _inc = TextEditingController(text: _s(_o?['includes']));
  late int _mk = _i(_o?['makkah_days'] ?? r['makkah_days']), _md = _i(_o?['madinah_days'] ?? r['madinah_days']);
  late String _by = _s(_o?['transport'] ?? r['transport'] ?? 'bus');
  late String _date = _s(_o?['date'] ?? r['date']), _time = _s(_o?['time']);
  late int _rooms = _o != null ? _i(_o!['rooms']) : (_s(r['room']).isEmpty || _s(r['room']) == 'مشتركة' ? 0 : 1);
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_price, _hmk, _mmk, _hmd, _mmd, _inc]) {
      c.dispose();
    }
    super.dispose();
  }

  int? _num(TextEditingController c) {
    final s = c.text.split('').map((x) => '٠١٢٣٤٥٦٧٨٩'.contains(x) ? '${'٠١٢٣٤٥٦٧٨٩'.indexOf(x)}' : x).join().replaceAll(RegExp(r'[^\d]'), '');
    return int.tryParse(s);
  }

  void _say(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  Future<void> _send() async {
    final p = _num(_price);
    if (p == null) return _say('اكتب سعر الشخص.');
    if (_date.isEmpty) return _say('اختر تاريخ السفر.');
    setState(() => _busy = true);
    try {
      final x = await context.read<AppState>().api.post('/design-requests/${r['id']}/offer', {
        'price': p,
        'transport': _by,
        'date': _date,
        if (_time.isNotEmpty) 'time': _time,
        'makkah_days': _mk,
        'madinah_days': _md,
        'hotel_makkah': _mk > 0 ? _hmk.text.trim() : '',
        'hotel_makkah_m': _mk > 0 ? _num(_mmk) : null,
        'hotel_madinah': _md > 0 ? _hmd.text.trim() : '',
        'hotel_madinah_m': _md > 0 ? _num(_mmd) : null,
        'rooms': _rooms > 0 ? _rooms : null,
        'includes': _inc.text.trim(),
      });
      if (!mounted) return;
      setState(() => r = Map<String, dynamic>.from(x as Map));
      _say('وصل عرضك للعميل. نخبرك إذا حجز.');
    } catch (e) {
      if (mounted) _say('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _withdraw() async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(content: const Text('تسحب عرضك؟ لن يراه العميل.'), actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('رجوع')),
              TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('اسحب العرض')),
            ]));
    if (yes != true || !mounted) return;
    try {
      final x = await context.read<AppState>().api.delete('/design-requests/${r['id']}/offer');
      if (mounted) setState(() => r = Map<String, dynamic>.from(x as Map));
    } catch (e) {
      if (mounted) _say('$e');
    }
  }

  Widget _label(String s) => Padding(padding: const EdgeInsets.only(top: 14, bottom: 6), child: Text(s, style: TripStyle.text(14, FontWeight.w700)));

  Widget _pick(String s, bool on, VoidCallback tap) => Expanded(
        child: OutlinedButton(
            onPressed: tap,
            style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
                backgroundColor: on ? TripStyle.gold : Colors.white,
                foregroundColor: on ? Colors.white : TripStyle.ink,
                side: BorderSide(color: on ? TripStyle.gold : TripStyle.edge),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            child: Text(s, style: TripStyle.text(14, FontWeight.w600, on ? Colors.white : TripStyle.ink))),
      );

  Widget _step(String s, int v, int min, int max, void Function(int) set) => Row(children: [
        Expanded(child: Text(s, style: TripStyle.text(14.5, FontWeight.w600))),
        IconButton(tooltip: 'أقل', onPressed: v > min ? () => setState(() => set(v - 1)) : null, icon: const Icon(Icons.remove_circle_outline)),
        SizedBox(width: 34, child: Text('$v', textAlign: TextAlign.center, style: TripStyle.text(16, FontWeight.w700))),
        IconButton(tooltip: 'أكثر', onPressed: v < max ? () => setState(() => set(v + 1)) : null, icon: const Icon(Icons.add_circle_outline)),
      ]);

  Widget _hotel(String city, TextEditingController name, TextEditingController m) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _label('فندق $city'),
        Row(children: [
          Expanded(flex: 3, child: TextField(controller: name, maxLength: 150, decoration: TripStyle.input('اسم الفندق').copyWith(counterText: ''))),
          const SizedBox(width: 8),
          Expanded(flex: 2, child: TextField(controller: m, keyboardType: TextInputType.number, decoration: TripStyle.input('كم متر عن الحرم'))),
        ]),
      ]);

  @override
  Widget build(BuildContext context) {
    final o = _o, st = _s(o?['status']);
    final open = r['open'] == true && st != 'booked';
    final p = _num(_price), n = _i(r['persons']);
    return Scaffold(
      backgroundColor: TripStyle.page,
      appBar: AppBar(title: Text('طلب ${_s(r['ref'])}')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 40), children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: TripStyle.card,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('ماذا يريد العميل', style: TripStyle.text(16, FontWeight.w700)),
            const SizedBox(height: 6),
            _factRows(_facts(r)),
          ]),
        ),
        if (o != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(children: [
              Text('عرضك: ', style: TripStyle.text(14.5, FontWeight.w600)),
              _tag(_states[st]?.$1 ?? st, _states[st]?.$2 ?? TripStyle.grey),
            ]),
          ),
        if (_s(o?['review_note']).isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 8), child: Text('خدمة العملاء: ${o!['review_note']}', style: TripStyle.text(14.5, FontWeight.w600, TripStyle.warn))),
        if (st == 'booked')
          Padding(padding: const EdgeInsets.only(top: 8), child: Text('حجز العميل عرضك. تجد بياناته في الحجوزات.', style: TripStyle.text(14.5))),
        if (!open && st != 'booked')
          Padding(padding: const EdgeInsets.only(top: 12), child: Text('هذا الطلب لم يعد يستقبل عروضًا.', style: TripStyle.text(14.5))),
        if (open) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
            decoration: TripStyle.card,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _label('سعر الشخص'),
              TextField(
                  key: const Key('price'),
                  controller: _price,
                  keyboardType: TextInputType.number,
                  inputFormatters: [LengthLimitingTextInputFormatter(7)],
                  onChanged: (_) => setState(() {}),
                  decoration: TripStyle.input('مثال: 900')),
              if (p != null)
                Padding(padding: const EdgeInsets.only(top: 6), child: Text('الإجمالي لعدد $n: ${_n(p * n)}', style: TripStyle.text(14, FontWeight.w700, TripStyle.gold))),
              _label('الوسيلة'),
              Row(children: [_pick('باص', _by == 'bus', () => setState(() => _by = 'bus')), const SizedBox(width: 8), _pick('طيران', _by == 'flight', () => setState(() => _by = 'flight'))]),
              _label('موعد السفر'),
              Row(children: [
                _pick(_date.isEmpty ? 'اختر التاريخ' : _date, false, () async {
                  final first = DateTime.now().add(const Duration(days: 1)), was = DateTime.tryParse(_date);
                  final d = await showDatePicker(context: context, firstDate: first, lastDate: first.add(const Duration(days: 400)), initialDate: was != null && was.isAfter(first) ? was : first);
                  if (d != null && mounted) setState(() => _date = _ymd(d));
                }),
                const SizedBox(width: 8),
                _pick(_time.isEmpty ? 'وقت التحرك' : _time, false, () async {
                  final d = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 14, minute: 0));
                  if (d != null && mounted) setState(() => _time = '${'${d.hour}'.padLeft(2, '0')}:${'${d.minute}'.padLeft(2, '0')}');
                }),
              ]),
              const SizedBox(height: 10),
              _step('أيام مكة', _mk, 0, 30, (v) => _mk = v),
              _step('أيام المدينة', _md, 0, 30, (v) => _md = v),
              _step(_rooms == 0 ? 'غرف خاصة (0 = مشتركة)' : 'غرف خاصة', _rooms, 0, 20, (v) => _rooms = v),
              if (_mk > 0) _hotel('مكة', _hmk, _mmk),
              if (_md > 0) _hotel('المدينة', _hmd, _mmd),
              _label('ماذا يشمل العرض؟'),
              TextField(controller: _inc, minLines: 2, maxLines: 5, maxLength: 600, decoration: TripStyle.input('مثال: إفطار، زيارات، استقبال')),
              const SizedBox(height: 8),
              FilledButton(onPressed: _busy ? null : _send, style: TripStyle.main, child: Text(o == null || st == 'withdrawn' ? 'أرسل العرض' : 'أرسل التعديل')),
              if (o != null && const ['review', 'approved', 'rejected'].contains(st))
                Center(child: TextButton(onPressed: _busy ? null : _withdraw, child: Text('اسحب العرض', style: TripStyle.text(14, FontWeight.w600, TripStyle.warn)))),
            ]),
          ),
        ],
      ]),
    );
  }
}
