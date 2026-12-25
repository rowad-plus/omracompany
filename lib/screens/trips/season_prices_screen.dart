import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../services/api_client.dart';
import '../../state/app_state.dart';
import '../../theme/trip_style.dart';

/// «أسعار رمضان» (Saudi offices, 2026-12-25): periods by Hijri date, each with its trips and prices.
class SeasonPricesScreen extends StatefulWidget {
  const SeasonPricesScreen({super.key});

  @override
  State<SeasonPricesScreen> createState() => _SeasonPricesScreenState();
}

String _ymd(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
String _num(num v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';
String _tripsText(int n) => n == 1 ? 'رحلة واحدة' : n == 2 ? 'رحلتان' : n <= 10 ? '$n رحلات' : '$n رحلة';
const _greg = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
const _order = ['shared', 'r1', 'r2', 'r3', 'r4', 'r5', 'r6'];

/// The season's Hijri months (from the server).
class _Season {
  final int year;
  final List<({String name, DateTime start, int days})> months;
  _Season(this.year, this.months);

  factory _Season.fromJson(Map<String, dynamic> j) => _Season((j['year'] as num).toInt(), [
        for (final m in j['months'] as List<dynamic>)
          (name: '${m['name']}', start: DateTime.parse('${m['start']}'), days: (m['days'] as num).toInt())
      ]);

  DateTime day(int month, int d) {
    final s = months[month].start;
    return DateTime(s.year, s.month, s.day + d - 1);
  }

  String hijri(DateTime d) {
    for (var i = 0; i < months.length; i++) {
      for (var k = 1; k <= months[i].days; k++) {
        if (day(i, k) == d) return '$k ${months[i].name}';
      }
    }
    return gregorian(d);
  }

  static String gregorian(DateTime d) => '${d.day} ${_greg[d.month - 1]}';
}

class _Period {
  final int? id;
  final DateTime from, to;
  final Set<int> trips;
  final Map<String, num> prices;
  _Period({this.id, required this.from, required this.to, required this.trips, required this.prices});

  factory _Period.fromJson(Map<String, dynamic> j) => _Period(
        id: (j['id'] as num).toInt(),
        from: DateTime.parse('${j['from']}'),
        to: DateTime.parse('${j['to']}'),
        trips: {for (final x in j['trip_ids'] as List<dynamic>) (x as num).toInt()},
        prices: j['prices'] is Map ? {for (final e in (j['prices'] as Map).entries) '${e.key}': e.value as num} : {},
      );
}

const _types = {'economy': 'اقتصادية', 'premium': 'مميزة', 'vip': 'VIP'};
String _daysText(int d) => d == 1 ? 'يوم واحد' : d == 2 ? 'يومان' : d <= 10 ? '$d أيام' : '$d يومًا';
int _people(String key) => key.length == 2 && key.startsWith('r') ? int.parse(key[1]) : 1;

typedef _Field = ({String key, String label, num price});

class _TripRow {
  final int id;
  final String title, sub, type;
  final int days;
  final List<_Field> fields;
  _TripRow(this.id, this.title, this.sub, this.type, this.days, this.fields);

  factory _TripRow.fromJson(Map<String, dynamic> j) {
    final days = (j['days'] as num?)?.toInt() ?? 0;
    return _TripRow(
      (j['id'] as num).toInt(),
      '${j['title']}',
      [
        if ('${j['city'] ?? ''}'.isNotEmpty) 'من ${j['city']}',
        if (days > 0) _daysText(days),
        _types['${j['type']}'] ?? '',
      ].where((x) => x.isNotEmpty).join(' · '),
      '${j['type']}',
      days,
      [
        for (final f in j['fields'] as List<dynamic>) (key: '${f['key']}', label: '${f['label']}', price: f['price'] as num)
      ],
    );
  }
}

Widget _button(String s, VoidCallback? tap, {bool on = false, IconData? icon, double h = 44}) => Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? TripStyle.gold : Colors.white,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12), side: BorderSide(color: on ? TripStyle.gold : TripStyle.edge)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: tap,
          child: Container(
            constraints: BoxConstraints(minHeight: h),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
              if (icon != null) ...[Icon(icon, size: 18, color: on ? Colors.white : TripStyle.gold), const SizedBox(width: 6)],
              Flexible(
                child: Text(s,
                    textAlign: TextAlign.center,
                    style: TripStyle.text(14, FontWeight.w600, on ? Colors.white : TripStyle.ink)),
              ),
            ]),
          ),
        ),
      ),
    );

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

class _SeasonPricesScreenState extends State<SeasonPricesScreen> {
  _Season? season;
  List<_TripRow> trips = [];
  List<_Period> periods = [];
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _setPeriods(dynamic list) =>
      periods = [for (final p in list as List<dynamic>) _Period.fromJson(Map<String, dynamic>.from(p as Map))];

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final r = await context.read<AppState>().api.get('/season-prices') as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        season = r['season'] is Map ? _Season.fromJson(Map<String, dynamic>.from(r['season'] as Map)) : null;
        trips = [for (final t in r['trips'] as List<dynamic>) _TripRow.fromJson(Map<String, dynamic>.from(t as Map))];
        _setPeriods(r['periods']);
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

  Future<void> _edit([_Period? p, (DateTime, DateTime)? range]) async {
    final list = await Navigator.of(context).push<dynamic>(MaterialPageRoute(
        builder: (_) => _PeriodScreen(season: season!, trips: trips, period: p, range: range)));
    if (list != null && mounted) setState(() => _setPeriods(list));
  }

  Future<void> _delete(_Period p) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text('حذف أسعار هذه الفترة؟', style: TripStyle.text(17, FontWeight.w700)),
        content: Text('من ${season!.hijri(p.from)} إلى ${season!.hijri(p.to)}. ترجع هذه الأيام إلى السعر العادي.',
            style: TripStyle.text(14)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('رجوع', style: TripStyle.text(14, FontWeight.w600))),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text('حذف', style: TripStyle.text(14, FontWeight.w700, TripStyle.warn))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await context.read<AppState>().api.delete('/season-prices/${p.id}') as Map<String, dynamic>;
      if (mounted) setState(() => _setPeriods(r['periods']));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('لم يتم الحذف. حاول مرة ثانية.')));
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: TripStyle.page,
          appBar: _bar('أسعار رمضان'),
          body: loading
              ? const Center(child: CircularProgressIndicator(color: TripStyle.gold))
              : error != null
                  ? _message(error!, 'حاول مرة ثانية', _load)
                  : season == null
                      ? _message('مواعيد رمضان القادم غير مضافة بعد.', null, null)
                      : trips.isEmpty
                          ? _message('أضف رحلة أولًا، ثم حدد أسعارها في رمضان.', null, null)
                          : _body(),
          bottomNavigationBar: !loading && season != null && trips.isNotEmpty && periods.isNotEmpty
              ? _bottom(FilledButton.icon(
                  onPressed: () => _edit(),
                  style: TripStyle.main,
                  icon: const Icon(Icons.add, size: 20),
                  label: const Text('إضافة فترة')))
              : null,
        ),
      );

  Widget _message(String s, String? label, VoidCallback? tap) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(s, textAlign: TextAlign.center, style: TripStyle.text(15)),
            if (label != null) ...[const SizedBox(height: 14), _button(label, tap)],
          ]),
        ),
      );

  Widget _body() {
    final s = season!;
    final r = s.months[1];
    return ListView(padding: const EdgeInsets.all(16), children: [
      _card([
        Text('رمضان ${s.year}', style: TripStyle.text(20, FontWeight.w700)),
        Text('من ${_Season.gregorian(r.start)} إلى ${_Season.gregorian(s.day(1, r.days))} ${r.start.year}',
            style: TripStyle.text(13.5, FontWeight.w400, TripStyle.grey)),
        const SizedBox(height: 12),
        _strip(),
      ]),
      if (periods.isEmpty)
        _card([
          Text('ابدأ بأول فترة', style: TripStyle.text(16, FontWeight.w700)),
          Text('اختر الأيام، ثم اكتب أسعار رحلاتك فيها.', style: TripStyle.text(13.5, FontWeight.w400, TripStyle.grey)),
          const SizedBox(height: 12),
          _button('رمضان كله', () => _edit(null, (r.start, s.day(1, r.days))), h: 48),
          const SizedBox(height: 8),
          _button('من 27 شعبان إلى 10 رمضان', () => _edit(null, (s.day(0, 27), s.day(1, 10))), h: 48),
          const SizedBox(height: 8),
          _button('العشر الأواخر', () => _edit(null, (s.day(1, 21), s.day(1, r.days))), h: 48),
          const SizedBox(height: 8),
          _button('أيام أخرى', () => _edit(), icon: Icons.calendar_month_outlined, h: 48),
        ])
      else
        for (final p in periods) _periodCard(p),
    ]);
  }

  /// Ramadan day by day: gold = every trip has a price, light = only some trips.
  Widget _strip() {
    final s = season!;
    final n = s.months[1].days;
    int priced(int d) => trips
        .where((t) => periods.any((p) => p.trips.contains(t.id) && !s.day(1, d).isBefore(p.from) && !s.day(1, d).isAfter(p.to)))
        .length;
    final count = {for (var d = 1; d <= n; d++) d: priced(d)};
    final left = [for (var d = 1; d <= n; d++) if (count[d] == 0) d];
    final some = [for (var d = 1; d <= n; d++) if (count[d]! > 0 && count[d]! < trips.length) d];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ExcludeSemantics(
        child: Row(children: [
          for (var d = 1; d <= n; d++)
            Expanded(
              child: Container(
                height: 14,
                margin: const EdgeInsets.symmetric(horizontal: 1),
                decoration: BoxDecoration(
                    color: count[d] == 0 ? TripStyle.line : count[d]! < trips.length ? const Color(0xFFD9BE7C) : TripStyle.gold, borderRadius: BorderRadius.circular(3)),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 4),
      ExcludeSemantics(
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          for (final d in [1, 10, 20, n]) Text('$d', style: TripStyle.text(12, FontWeight.w400, TripStyle.grey)),
        ]),
      ),
      const SizedBox(height: 6),
      if (left.isEmpty && some.isEmpty)
        Text('كل رحلاتك لها أسعار في كل أيام رمضان.', style: TripStyle.text(13.5, FontWeight.w600, TripStyle.gold))
      else if (left.length == n)
        Text('لم تحدد أسعار رمضان بعد. العميل يرى السعر العادي.', style: TripStyle.text(13.5, FontWeight.w600, TripStyle.warn))
      else ...[
        if (left.isNotEmpty)
          Text('أيام بالسعر العادي: ${_ranges(left)}.', style: TripStyle.text(13.5, FontWeight.w600, TripStyle.warn)),
        if (some.isNotEmpty)
          Text('أيام فيها رحلات بالسعر العادي: ${_ranges(some)}.', style: TripStyle.text(13.5, FontWeight.w600, TripStyle.warn)),
      ],
    ]);
  }

  static String _ranges(List<int> d) {
    final out = <String>[];
    for (var i = 0; i < d.length; i++) {
      final a = d[i];
      while (i + 1 < d.length && d[i + 1] == d[i] + 1) {
        i++;
      }
      out.add(a == d[i] ? '$a' : 'من $a إلى ${d[i]}');
    }
    return out.join('، ');
  }

  Widget _periodCard(_Period p) {
    final s = season!;
    final labels = {for (final t in trips) for (final f in t.fields) f.key: f.label};
    final keys = p.prices.keys.where(labels.containsKey).toList()..sort(_byOrder);
    final names = [for (final t in trips) if (p.trips.contains(t.id)) t.title];
    return _card([
      Text('من ${s.hijri(p.from)} إلى ${s.hijri(p.to)}', style: TripStyle.text(17, FontWeight.w700)),
      Text('${_Season.gregorian(p.from)} إلى ${_Season.gregorian(p.to)}',
          style: TripStyle.text(13, FontWeight.w400, TripStyle.grey)),
      const SizedBox(height: 6),
      Text(names.length == trips.length && names.length > 1 ? 'كل الرحلات (${names.length})' : names.length == 1 ? names.first : _tripsText(names.length),
          maxLines: 2, overflow: TextOverflow.ellipsis, style: TripStyle.text(14, FontWeight.w600, TripStyle.gold)),
      const SizedBox(height: 8),
      if (p.prices['raise'] != null)
        Text('زيادة ${_num(p.prices['raise']!)} ريال لكل شخص على السعر العادي', style: TripStyle.text(15, FontWeight.w700)),
      for (final k in keys)
        Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: TripStyle.line))),
          child: Row(children: [
            Expanded(child: Text(labels[k]!, style: TripStyle.text(14))),
            Text('${_num(p.prices[k]!)} ريال', style: TripStyle.text(14.5, FontWeight.w700)),
          ]),
        ),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: _button('تعديل', () => _edit(p), icon: Icons.edit_outlined)),
        const SizedBox(width: 10),
        Expanded(child: _button('حذف', () => _delete(p), icon: Icons.delete_outline)),
      ]),
    ]);
  }
}

int _byOrder(String a, String b) {
  int at(String k) {
    final i = _order.indexOf(k);
    if (i >= 0) return i;
    final leg = ['round', 'go', 'return'].indexOf(k.split('.').first);
    return 10 + leg * 2 + (k.endsWith('.pm') ? 1 : 0);
  }

  return at(a).compareTo(at(b));
}

Widget _bottom(Widget child) => Container(
      decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: TripStyle.line))),
      child: SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 10), child: child)),
    );

/// One period: days, trips, prices.
class _PeriodScreen extends StatefulWidget {
  final _Season season;
  final List<_TripRow> trips;
  final _Period? period;
  final (DateTime, DateTime)? range;
  const _PeriodScreen({required this.season, required this.trips, this.period, this.range});

  @override
  State<_PeriodScreen> createState() => _PeriodScreenState();
}

class _PeriodScreenState extends State<_PeriodScreen> {
  late DateTime? from = widget.period?.from ?? widget.range?.$1;
  late DateTime? to = widget.period?.to ?? widget.range?.$2;
  late final Set<int> picked = widget.period == null
      ? {for (final t in widget.trips) t.id}
      : {for (final t in widget.trips) if (widget.period!.trips.contains(t.id)) t.id};
  late bool raise = widget.period == null || widget.period!.prices['raise'] != null;
  String type = '';
  int days = 0;
  final _ctrl = <String, TextEditingController>{};
  bool saving = false, showTrips = false;
  String? error;

  _Season get s => widget.season;

  TextEditingController _c(String k) => _ctrl.putIfAbsent(k, () {
        final v = widget.period?.prices[k];
        return TextEditingController(text: v == null ? '' : _num(v));
      });

  @override
  void dispose() {
    for (final c in _ctrl.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Everything the chosen trips sell, with their normal prices.
  List<({String key, String label, num lo, num hi})> get fields {
    final m = <String, (String, num, num)>{};
    for (final t in widget.trips) {
      if (!picked.contains(t.id)) continue;
      for (final f in t.fields) {
        final o = m[f.key];
        m[f.key] = o == null
            ? (f.label, f.price, f.price)
            : (o.$1, f.price < o.$2 ? f.price : o.$2, f.price > o.$3 ? f.price : o.$3);
      }
    }
    final k = m.keys.toList()..sort(_byOrder);
    return [for (final x in k) (key: x, label: m[x]!.$1, lo: m[x]!.$2, hi: m[x]!.$3)];
  }

  /// Riyals added per person in raise mode.
  int get add => int.tryParse(_c('raise').text) ?? 0;

  /// Choose trips by type and length; '' and 0 = any.
  void _filter({String? t, int? d}) => setState(() {
        type = t ?? type;
        days = d ?? days;
        picked
          ..clear()
          ..addAll([
            for (final x in widget.trips)
              if ((type == '' || x.type == type) && (days == 0 || x.days == days)) x.id
          ]);
        error = null;
      });

  static String _span(num lo, num hi) => lo == hi ? _num(lo) : 'من ${_num(lo)} إلى ${_num(hi)}';

  Future<void> _pick(bool first) async {
    final d = await showModalBottomSheet<DateTime>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _HijriSheet(
          season: s, title: first ? 'أول يوم في الفترة' : 'آخر يوم في الفترة', value: first ? from : to, min: first ? null : from),
    );
    if (d == null || !mounted) return;
    setState(() {
      if (first) {
        from = d;
        if (to != null && to!.isBefore(d)) to = null;
      } else {
        to = d;
      }
      error = null;
    });
    if (first && to == null) await _pick(false); // straight on to the last day
  }

  Future<void> _save() async {
    String? e;
    final prices = <String, num>{};
    if (from == null || to == null) {
      e = 'اختر أول يوم وآخر يوم.';
    } else if (picked.isEmpty) {
      e = 'اختر رحلة واحدة على الأقل.';
    } else if (raise) {
      if (add <= 0) e = 'اكتب مبلغ الزيادة.';
    } else {
      for (final f in fields) {
        final v = num.tryParse(_c(f.key).text.trim());
        if (v == null || v <= 0) {
          e = 'اكتب سعر: ${f.label}';
          break;
        }
        prices[f.key] = v;
      }
    }
    if (e != null) {
      setState(() => error = e);
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    final nav = Navigator.of(context), messenger = ScaffoldMessenger.of(context);
    try {
      final r = await context.read<AppState>().api.post('/season-prices', {
        if (widget.period?.id != null) 'id': widget.period!.id,
        'from': _ymd(from!),
        'to': _ymd(to!),
        'trip_ids': picked.toList(),
        if (raise) 'raise': add else 'prices': prices,
      }) as Map<String, dynamic>;
      messenger.showSnackBar(SnackBar(content: Text('${r['message']}')));
      nav.pop(r['periods']);
    } on ApiException catch (x) {
      if (mounted) setState(() => error = x.message);
    } catch (_) {
      if (mounted) setState(() => error = 'لم يتم الحفظ. تأكد من الإنترنت ثم حاول مرة ثانية.');
    }
    if (mounted) setState(() => saving = false);
  }

  Widget _dateBox(String label, DateTime? d, VoidCallback tap) => Expanded(
        child: Semantics(
          button: true,
          child: Material(
            color: d == null ? Colors.white : TripStyle.cream,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: d == null ? TripStyle.edge : TripStyle.gold)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: tap,
              child: Container(
                height: 88,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: TripStyle.text(12.5, FontWeight.w400, TripStyle.grey)),
                  Text(d == null ? 'اختر اليوم' : s.hijri(d), style: TripStyle.text(16, FontWeight.w700)),
                  if (d != null)
                    Text(_Season.gregorian(d), style: TripStyle.text(12.5, FontWeight.w400, TripStyle.grey)),
                ]),
              ),
            ),
          ),
        ),
      );

  Widget _tripTile(_TripRow t) {
    final on = picked.contains(t.id);
    return Semantics(
      checked: on,
      child: InkWell(
        onTap: () => setState(() {
          on ? picked.remove(t.id) : picked.add(t.id);
          error = null;
        }),
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: TripStyle.line))),
          child: Row(children: [
            Icon(on ? Icons.check_box : Icons.check_box_outline_blank, color: on ? TripStyle.gold : TripStyle.edge),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TripStyle.text(14, FontWeight.w600)),
                Text(t.sub, style: TripStyle.text(12.5, FontWeight.w400, TripStyle.grey)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _priceRow(({String key, String label, num lo, num hi}) f) => Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: TripStyle.line))),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(f.label, style: TripStyle.text(14.5, FontWeight.w600)),
              Text('السعر العادي: ${_span(f.lo, f.hi)}',
                  style: TripStyle.text(12.5, FontWeight.w400, TripStyle.grey)),
            ]),
          ),
          const SizedBox(width: 10),
          if (raise)
            Text(add > 0 ? _span(f.lo + add * _people(f.key), f.hi + add * _people(f.key)) : '',
                style: TripStyle.text(15, FontWeight.w700, TripStyle.gold))
          else
            SizedBox(width: 116, child: _money(f.key, f.label, 'السعر')),
        ]),
      );

  Widget _money(String k, String label, String hint) => Semantics(
        label: label,
        child: TextField(
          controller: _c(k),
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          inputFormatters: [_Digits(), LengthLimitingTextInputFormatter(6)],
          onChanged: (_) {
            if (raise || error != null) setState(() => error = null);
          },
          style: TripStyle.text(16, FontWeight.w700),
          decoration: TripStyle.input(hint),
        ),
      );

  /// One row of choices, shown only when the office has more than one.
  Widget _choices<T>(List<(T, String)> o, T now, void Function(T) set) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final x in o) IntrinsicWidth(child: _button(x.$2, () => set(x.$1), on: x.$1 == now)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final all = picked.length == widget.trips.length;
    final f = fields;
    final types = [for (final k in _types.keys) if (widget.trips.any((t) => t.type == k)) k];
    final lengths = ({for (final t in widget.trips) if (t.days > 0) t.days}.toList()..sort());
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: TripStyle.page,
        appBar: _bar(widget.period == null ? 'فترة جديدة' : 'تعديل الفترة'),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          _card([
            Text('الأيام', style: TripStyle.text(16, FontWeight.w700)),
            const SizedBox(height: 10),
            Row(children: [
              _dateBox('من', from, () => _pick(true)),
              const SizedBox(width: 10),
              _dateBox('إلى', to, () => _pick(false)),
            ]),
          ]),
          _card([
            Row(children: [
              Expanded(child: Text('الرحلات', style: TripStyle.text(16, FontWeight.w700))),
              Text(all ? 'كل الرحلات (${picked.length})' : _tripsText(picked.length),
                  style: TripStyle.text(14, FontWeight.w600, TripStyle.gold)),
            ]),
            const SizedBox(height: 10),
            if (types.length > 1)
              _choices([('', 'كل الأنواع'), for (final k in types) (k, _types[k]!)], type, (String v) => _filter(t: v)),
            if (lengths.length > 1)
              _choices([(0, 'كل المدد'), for (final d in lengths) (d, _daysText(d))], days, (int v) => _filter(d: v)),
            if (!showTrips)
              _button('اختر رحلات بالاسم', () => setState(() => showTrips = true), icon: Icons.tune)
            else ...[
              _button(all ? 'إلغاء تحديد الكل' : 'تحديد الكل', () => setState(() {
                    all ? picked.clear() : picked.addAll(widget.trips.map((t) => t.id));
                  })),
              const SizedBox(height: 8),
              for (final t in widget.trips) _tripTile(t),
            ],
          ]),
          if (f.isNotEmpty)
            _card([
              Text('الأسعار بالريال', style: TripStyle.text(16, FontWeight.w700)),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: _button('زيادة على السعر', () => setState(() => raise = true), on: raise)),
                const SizedBox(width: 8),
                Expanded(child: _button('أكتب الأسعار', () => setState(() => raise = false), on: !raise)),
              ]),
              const SizedBox(height: 12),
              if (raise) ...[
                Text('كم تزيد على كل شخص؟', style: TripStyle.text(14, FontWeight.w600)),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(flex: 2, child: _money('raise', 'الزيادة لكل شخص', 'المبلغ')),
                  for (final n in [20, 50, 70]) ...[
                    const SizedBox(width: 8),
                    Expanded(child: _button('$n', () => setState(() {
                          _c('raise').text = '$n';
                          error = null;
                        }), on: add == n)),
                  ],
                ]),
                const SizedBox(height: 10),
              ] else if (f.any((x) => x.lo != x.hi)) ...[
                Text('أسعار الرحلات المختارة مختلفة، والسعر الذي تكتبه يصبح سعرها كلها. اختر نوعًا أو مدة واحدة، أو استخدم الزيادة.',
                    style: TripStyle.text(13.5, FontWeight.w600, TripStyle.warn)),
                const SizedBox(height: 10),
              ],
              for (final x in f) _priceRow(x),
            ]),
        ]),
        bottomNavigationBar: _bottom(Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Semantics(
                  liveRegion: true, child: Text(error!, textAlign: TextAlign.center, style: TripStyle.text(14, FontWeight.w600, TripStyle.warn))),
            ),
          FilledButton(
              onPressed: saving ? null : _save,
              style: TripStyle.main,
              child: saving
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                  : const Text('حفظ الأسعار')),
        ])),
      ),
    );
  }
}

/// Arabic digits typed on the phone become 0–9; anything else is dropped.
class _Digits extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue a, TextEditingValue b) {
    final t = b.text
        .split('')
        .map((c) {
          final i = '٠١٢٣٤٥٦٧٨٩'.indexOf(c), j = '۰۱۲۳۴۵۶۷۸۹'.indexOf(c);
          return i >= 0 ? '$i' : j >= 0 ? '$j' : c;
        })
        .where((c) => '0123456789'.contains(c))
        .join();
    return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
  }
}

/// Days of Sha'ban, Ramadan and Shawwal with the Gregorian day under each.
class _HijriSheet extends StatefulWidget {
  final _Season season;
  final String title;
  final DateTime? value, min;
  const _HijriSheet({required this.season, required this.title, this.value, this.min});

  @override
  State<_HijriSheet> createState() => _HijriSheetState();
}

class _HijriSheetState extends State<_HijriSheet> {
  late int month = _start();

  int _start() {
    final v = widget.value ?? widget.min;
    if (v == null) return 1;
    for (var i = widget.season.months.length - 1; i > 0; i--) {
      if (!v.isBefore(widget.season.months[i].start)) return i;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.season;
    final m = s.months[month];
    const week = ['أحد', 'اثنين', 'ثلاثاء', 'أربعاء', 'خميس', 'جمعة', 'سبت'];
    final lead = m.start.weekday % 7;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.title, style: TripStyle.text(17, FontWeight.w700)),
            const SizedBox(height: 10),
            Row(children: [
              for (var i = 0; i < s.months.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: _button(s.months[i].name, () => setState(() => month = i), on: i == month)),
              ],
            ]),
            const SizedBox(height: 10),
            ExcludeSemantics(
              child: Row(children: [
                for (final w in week)
                  Expanded(child: Text(w, textAlign: TextAlign.center, maxLines: 1, style: TripStyle.text(11.5, FontWeight.w400, TripStyle.grey))),
              ]),
            ),
            const SizedBox(height: 4),
            for (var row = 0; row * 7 < lead + m.days; row++)
              Row(children: [
                for (var c = 0; c < 7; c++) Expanded(child: _day(s, row * 7 + c - lead + 1)),
              ]),
          ]),
        ),
      ),
    );
  }

  Widget _day(_Season s, int d) {
    if (d < 1 || d > s.months[month].days) return const SizedBox(height: 50);
    final g = s.day(month, d);
    final on = g == widget.value;
    final off = widget.min != null && g.isBefore(widget.min!);
    final ink = on ? Colors.white : off ? TripStyle.edge : TripStyle.ink;
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Semantics(
        button: true,
        selected: on,
        enabled: !off,
        label: '$d ${s.months[month].name}، ${_Season.gregorian(g)}',
        excludeSemantics: true,
        child: Material(
          color: on ? TripStyle.gold : Colors.white,
          borderRadius: BorderRadius.circular(10),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: off ? null : () => Navigator.pop(context, g),
            child: SizedBox(
              height: 46,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('$d', style: TripStyle.text(16, FontWeight.w700, ink).copyWith(height: 1.2)),
                Text('${g.day}/${g.month}', style: TripStyle.text(11, FontWeight.w400, on ? Colors.white : off ? TripStyle.edge : TripStyle.grey).copyWith(height: 1.3)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
