import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/models.dart';
import '../../services/api_client.dart';
import '../../state/app_state.dart';
import '../../theme/trip_style.dart';
import '../../widgets/departure_point_sheet.dart';
import '../wizard/add_trip_model.dart' show numOf, t12;
import '../wizard/add_trip_screen.dart';
import 'season_prices_screen.dart';
import 'trip_days_screen.dart';

typedef _Need = ({String key, String text, bool stops});

class _Trip {
  final int id;
  final String title, sub;
  final List<_Need> needs;
  _Trip(this.id, this.title, this.sub, this.needs);

  factory _Trip.fromJson(Map<String, dynamic> j) {
    final d = (j['days'] as num?)?.toInt() ?? 0;
    return _Trip((j['id'] as num).toInt(), '${j['title']}', [
      if ('${j['city'] ?? ''}'.isNotEmpty) 'من ${j['city']}',
      if (d > 0) d == 1 ? 'يوم واحد' : d == 2 ? 'يومان' : d <= 10 ? '$d أيام' : '$d يومًا',
    ].join(' · '), [
      for (final n in j['needs'] as List<dynamic>) (key: '${n['key']}', text: '${n['text']}', stops: n['stops'] == true)
    ]);
  }
}

String tripsCount(int n) => n == 1 ? 'رحلة واحدة' : n == 2 ? 'رحلتان' : n <= 10 ? '$n رحلات' : '$n رحلة';

const _short = {
  'price': 'السعر', 'dates': 'التاريخ', 'days': 'عدد الأيام', 'time': 'وقت الانطلاق', 'place': 'مكان التجمع', 'dist': 'المسافة عن الحرم المكي',
  'distm': 'المسافة عن الحرم النبوي', 'r1': 'غرفة لشخص', 'r2': 'غرفة لشخصين', 'bus': 'نوع الباص', 'program': 'البرنامج', 'photos': 'الصور',
};

/// Written here in a small sheet; everything else opens its own screen.
const _quick = {'price', 'r1', 'r2', 'dist', 'distm', 'time', 'bus'};

/// «رحلات تحتاج تحديث» (2026-12-25): every published trip with something missing, and the place to write it.
class TripNeedsScreen extends StatefulWidget {
  const TripNeedsScreen({super.key});

  @override
  State<TripNeedsScreen> createState() => _TripNeedsScreenState();
}

class _TripNeedsScreenState extends State<TripNeedsScreen> {
  List<_Trip> trips = [];
  int total = 0, season = 0;
  bool loading = true, opening = false;
  String? error;
  String only = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _take(Map<String, dynamic> r) {
    // After a save every trip keeps its place, so the office can finish the one in hand.
    final at = {for (final (i, t) in trips.indexed) t.id: i};
    final fresh = [for (final t in r['trips'] as List<dynamic>) _Trip.fromJson(Map<String, dynamic>.from(t as Map))];
    trips = [
      ...fresh.where((t) => at.containsKey(t.id)).toList()..sort((a, b) => at[a.id]!.compareTo(at[b.id]!)),
      ...fresh.where((t) => !at.containsKey(t.id)),
    ];
    total = (r['total'] as num?)?.toInt() ?? 0;
    season = (r['season'] as num?)?.toInt() ?? 0;
    if (!trips.any((t) => t.needs.any((n) => n.key == only))) only = '';
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    try {
      final r = await context.read<AppState>().api.get('/trip-needs') as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _take(r);
        loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      if (quiet) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر تحديث القائمة. اسحب الصفحة لأسفل للمحاولة.')));
        return;
      }
      setState(() {
        loading = false;
        error = 'تعذر تحميل الصفحة. تأكد من الإنترنت ثم حاول مرة ثانية.';
      });
    }
  }

  Future<void> _open(_Trip t, _Need n) async {
    if (opening) return;
    if (_quick.contains(n.key)) {
      final same = [for (final x in trips) if (x.needs.any((y) => y.key == n.key)) x.id];
      final r = await showModalBottomSheet<Map<String, dynamic>>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        builder: (_) => _FillSheet(trip: t, need: n, same: same),
      );
      if (r == null || !mounted) return;
      setState(() => _take(r));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text((r['done'] as num) > 1 ? 'تم الحفظ في ${tripsCount((r['done'] as num).toInt())}.' : 'تم الحفظ.')));
      return;
    }
    final nav = Navigator.of(context);
    if (n.key == 'program' || n.key == 'place') {
      final s = context.read<AppState>();
      setState(() => opening = true);
      if (!s.apiTrips.any((x) => x.id == t.id)) await s.fetchApiTrips();
      if (!mounted) return;
      setState(() => opening = false);
      final ApiTrip? trip = s.apiTrips.where((x) => x.id == t.id).firstOrNull;
      if (trip == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر فتح الرحلة. حاول مرة ثانية.')));
        return;
      }
      if (n.key == 'program') {
        await nav.push(MaterialPageRoute(builder: (_) => TripDaysScreen(trip: trip)));
      } else {
        await showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => DeparturePointSheet(trip: trip));
      }
    } else {
      await nav.push(MaterialPageRoute(builder: (_) => TripFormGate(editingTripId: t.id, need: n.key)));
    }
    if (mounted) _load(quiet: true);
  }

  Future<void> _seasonPrices() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SeasonPricesScreen()));
    if (mounted) _load(quiet: true);
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: TripStyle.page,
          appBar: AppBar(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.white,
            foregroundColor: TripStyle.ink,
            title: Text('رحلات تحتاج تحديث', style: TripStyle.text(18, FontWeight.w700)),
            shape: const Border(bottom: BorderSide(color: TripStyle.line)),
            bottom: opening ? const PreferredSize(preferredSize: Size.fromHeight(3), child: LinearProgressIndicator(color: TripStyle.gold, minHeight: 3)) : null,
          ),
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
                  : RefreshIndicator(color: TripStyle.gold, onRefresh: () => _load(quiet: true), child: _list()),
        ),
      );

  Widget _list() {
    final count = <String, int>{};
    for (final t in trips) {
      for (final n in t.needs) {
        count[n.key] = (count[n.key] ?? 0) + 1;
      }
    }
    final shown = only.isEmpty ? trips : [for (final t in trips) if (t.needs.any((n) => n.key == only)) t];
    return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(16), children: [
      if (season > 0) _ramadan(),
      if (trips.isEmpty)
        Container(
          padding: const EdgeInsets.all(18),
          decoration: TripStyle.card,
          child: Text(total == 0 ? 'لا توجد رحلات منشورة بعد.' : 'كل رحلاتك مكتملة.', textAlign: TextAlign.center, style: TripStyle.text(16, FontWeight.w700)),
        )
      else ...[
        Text(trips.length == total ? 'كل رحلاتك تحتاج إكمالًا (${tripsCount(total)})' : '${tripsCount(trips.length)} من $total تحتاج إكمالًا',
            style: TripStyle.text(17, FontWeight.w700)),
        Text('اضغط على أي معلومة ناقصة لتكتبها.', style: TripStyle.text(13.5, FontWeight.w400, TripStyle.grey)),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            _filter('', 'الكل'),
            for (final k in _short.keys)
              if (count.containsKey(k)) _filter(k, '${_short[k]} (${count[k]})'),
          ]),
        ),
        const SizedBox(height: 12),
        for (final t in shown) _card(t),
      ],
    ]);
  }

  Widget _ramadan() => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Material(
          color: TripStyle.cream,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: TripStyle.creamEdge)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _seasonPrices,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                const Icon(Icons.nightlight_outlined, color: TripStyle.gold),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('أسعار رمضان غير محددة', style: TripStyle.text(15, FontWeight.w700)),
                    Text('${tripsCount(season)} بالسعر العادي في رمضان', style: TripStyle.text(13.5, FontWeight.w400, TripStyle.grey)),
                  ]),
                ),
                const Icon(Icons.chevron_right, color: TripStyle.gold),
              ]),
            ),
          ),
        ),
      );

  Widget _filter(String k, String label) {
    final on = only == k;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: Semantics(
        button: true,
        selected: on,
        child: Material(
          color: on ? TripStyle.gold : Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: on ? TripStyle.gold : TripStyle.edge)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => setState(() => only = k),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text(label, style: TripStyle.text(14, FontWeight.w600, on ? Colors.white : TripStyle.ink)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(_Trip t) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: TripStyle.card,
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.title, style: TripStyle.text(15.5, FontWeight.w700)),
              if (t.sub.isNotEmpty) Text(t.sub, style: TripStyle.text(13.5, FontWeight.w400, TripStyle.grey)),
              if (t.needs.any((n) => n.stops)) Text('العميل لا يستطيع حجزها الآن', style: TripStyle.text(13.5, FontWeight.w700, TripStyle.warn)),
            ]),
          ),
          for (final n in t.needs)
            if (only.isEmpty || n.key == only) _row(t, n),
        ]),
      );

  Widget _row(_Trip t, _Need n) => Material(
        color: Colors.white,
        child: InkWell(
          onTap: () => _open(t, n),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: TripStyle.line))),
            child: Row(children: [
              Expanded(child: Text(n.text, style: TripStyle.text(14.5, FontWeight.w600, n.stops ? TripStyle.warn : TripStyle.ink))),
              const SizedBox(width: 8),
              Text(_quick.contains(n.key) ? 'اكتبها' : 'افتح', style: TripStyle.text(14, FontWeight.w700, TripStyle.gold)),
              const Icon(Icons.chevron_right, size: 20, color: TripStyle.gold),
            ]),
          ),
        ),
      );
}

/// One missing value: price, distance, departure time or bus type.
class _FillSheet extends StatefulWidget {
  final _Trip trip;
  final _Need need;
  final List<int> same; // every trip missing the same thing
  const _FillSheet({required this.trip, required this.need, required this.same});

  @override
  State<_FillSheet> createState() => _FillSheetState();
}

class _FillSheetState extends State<_FillSheet> {
  final c = TextEditingController();
  bool km = true, all = false, busy = false;
  String time = '', bus = '';
  String? error;

  String get k => widget.need.key;
  bool get _distance => k == 'dist' || k == 'distm';

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  /// «1.5» or «٠٫٦» kilometres; whole metres.
  num get _number {
    if (!_distance) return numOf(c.text);
    final s = c.text
        .replaceAllMapped(RegExp('[٠-٩]'), (m) => '${m[0]!.codeUnitAt(0) - 0x660}')
        .replaceAllMapped(RegExp('[۰-۹]'), (m) => '${m[0]!.codeUnitAt(0) - 0x6F0}')
        .replaceAll(RegExp('[٫,،]'), '.')
        .trim();
    final n = double.tryParse(s) ?? 0;
    return (km ? n * 1000 : n).round();
  }

  Future<void> _pickTime() async {
    final p = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 14, minute: 0));
    if (p != null && mounted) {
      setState(() {
        time = '${'${p.hour}'.padLeft(2, '0')}:${'${p.minute}'.padLeft(2, '0')}';
        error = null;
      });
    }
  }

  Future<void> _save() async {
    final Object v = k == 'time' ? time : k == 'bus' ? bus : _number;
    if (v == '' || v == 0) {
      setState(() => error = k == 'time' ? 'اختر وقت الانطلاق.' : k == 'bus' ? 'اختر نوع الباص.' : _distance ? 'اكتب المسافة.' : 'اكتب السعر.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final r = await context.read<AppState>().api.post('/trip-needs', {'key': k, 'value': v, 'trip_ids': all ? widget.same : [widget.trip.id]});
      if (mounted) Navigator.pop(context, Map<String, dynamic>.from(r as Map));
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'لم يتم الحفظ. حاول مرة ثانية.';
        });
      }
    }
  }

  Widget _choice(String s, bool on, VoidCallback tap) => Semantics(
        button: true,
        selected: on,
        child: Material(
          color: on ? TripStyle.gold : Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: on ? TripStyle.gold : TripStyle.edge)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: tap,
            child: Container(
              height: 48,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(s, maxLines: 1, style: TripStyle.text(14, FontWeight.w600, on ? Colors.white : TripStyle.ink)),
            ),
          ),
        ),
      );

  Widget _field() {
    if (k == 'time') {
      return OutlinedButton.icon(
        onPressed: _pickTime,
        style: TripStyle.light,
        icon: const Icon(Icons.schedule, size: 20),
        label: Text(time.isEmpty ? 'اختر الوقت' : t12(time)),
      );
    }
    if (k == 'bus') {
      const sizes = ['6', '8', '10', '14', '32', '49'];
      return Column(children: [
        for (var i = 0; i < sizes.length; i += 3) ...[
          if (i > 0) const SizedBox(height: 8),
          Row(children: [
            for (var j = i; j < i + 3; j++) ...[
              if (j > i) const SizedBox(width: 8),
              Expanded(
                child: _choice('${sizes[j]} ${int.parse(sizes[j]) > 10 ? 'راكبًا' : 'ركاب'}', bus == sizes[j], () => setState(() {
                      bus = sizes[j];
                      error = null;
                    })),
              ),
            ],
          ]),
        ],
      ]);
    }
    final input = TextField(
      controller: c,
      autofocus: true,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      style: TripStyle.text(16, FontWeight.w600),
      decoration: TripStyle.input(_distance ? 'المسافة' : 'السعر'),
      onSubmitted: (_) => _save(),
    );
    if (!_distance) return input;
    return Row(children: [
      Expanded(flex: 2, child: input),
      const SizedBox(width: 8),
      Expanded(child: _choice('كيلو', km, () => setState(() => km = true))),
      const SizedBox(width: 8),
      Expanded(child: _choice('متر', !km, () => setState(() => km = false))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final many = widget.same.length > 1 && (_distance || k == 'bus');
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(widget.need.text, style: TripStyle.text(17, FontWeight.w700)),
              Text(widget.trip.title, style: TripStyle.text(13.5, FontWeight.w400, TripStyle.grey)),
              const SizedBox(height: 14),
              _field(),
              if (many) ...[
                const SizedBox(height: 6),
                CheckboxListTile(
                  value: all,
                  onChanged: (v) => setState(() => all = v ?? false),
                  activeColor: TripStyle.gold,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text('احفظها في كل الرحلات التي تنقصها (${widget.same.length})', style: TripStyle.text(14, FontWeight.w600)),
                ),
              ],
              if (error != null) ...[
                const SizedBox(height: 8),
                Semantics(liveRegion: true, child: Text(error!, style: TripStyle.text(14, FontWeight.w600, TripStyle.warn))),
              ],
              const SizedBox(height: 14),
              FilledButton(
                onPressed: busy ? null : _save,
                style: TripStyle.main,
                child: busy
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                    : const Text('حفظ'),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
