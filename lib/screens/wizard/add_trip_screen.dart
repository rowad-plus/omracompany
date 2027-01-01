import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/models.dart';
import '../../services/media_prep.dart';
import '../../state/app_state.dart';
import 'add_trip_model.dart';
import 'trip_wizard_screen.dart';

/// Opens the right add / edit screen (add-trip-20261225). The server says whether
/// this office has the new form; a trip added before it always opens in the old
/// wizard, so its prices and times cannot change.
class TripFormGate extends StatefulWidget {
  final int? editingTripId;
  final String? need; // «رحلات تحتاج تحديث»: what is missing (days | dates | photos) -> opens on its step
  final bool madinah; // «رحلات المدينة» (Saudi offices)
  const TripFormGate({super.key, this.editingTripId, this.need, this.madinah = false});

  @override
  State<TripFormGate> createState() => _TripFormGateState();
}

class _TripFormGateState extends State<TripFormGate> {
  Widget? _screen;

  @override
  void initState() {
    super.initState();
    _choose();
  }

  Future<void> _choose() async {
    final state = context.read<AppState>();
    Widget next = TripWizardScreen(editingTripId: widget.editingTripId, initialStep: widget.need == 'photos' ? 4 : 0);
    try {
      await Future<void>.delayed(Duration.zero); // fetch notifies listeners: not during build
      await state.fetchTripFormOptions();
      if (state.tripFormNew) {
        final id = widget.editingTripId;
        final data = id == null ? null : await state.fetchTripEditData(id);
        final mine = data != null && data['trip_meta'] is Map && data['trip_meta']['form'] != null;
        // The new form is written in Arabic; a new trip in another language keeps the translated wizard.
        if (id == null ? state.language == AppLanguage.ar || widget.madinah : mine) {
          final m = _model(state, data);
          if (widget.need == 'photos') m.step = m.steps.length;
          if (widget.need == 'dates' && m is OutsideTripModel) m.step = 2;
          next = AddTripScreen(model: m, tripId: id);
        }
      }
    } catch (_) {
      // no connection: the old wizard shows its own message
    }
    if (mounted) setState(() => _screen = next);
  }

  AddTripModel _model(AppState s, Map<String, dynamic>? trip) {
    final cities = [for (final c in s.tripFormCities) (id: c.id, name: c.name)];
    if (s.tripFormSaudi && (widget.madinah || (trip?['trip_meta'] is Map && trip!['trip_meta']['kind'] == 'madinah'))) {
      return MadinahTripModel(trip: trip, cities: cities, defaultCityId: s.tripFormDefaultCityId);
    }
    return s.tripFormSaudi
        ? SaudiTripModel(trip: trip, cities: cities, defaultCityId: s.tripFormDefaultCityId)
        : OutsideTripModel(trip: trip, cities: cities, defaultCityId: s.tripFormDefaultCityId, currency: s.tripFormCurrency, hijriMonths: s.tripFormHijriMonths);
  }

  @override
  Widget build(BuildContext context) =>
      _screen ?? Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
}

const _gold = Color(0xFF7A5A12);
const _ink = Color(0xFF1C2430);
const _grey = Color(0xFF5B6472);
const _line = Color(0xFFDDE1E7);
const _edge = Color(0xFFC5CBD4);
const _page = Color(0xFFF4F5F7);
const _cream = Color(0xFFFBF6E9);
const _warn = Color(0xFF9A3412);
const _family = 'IBMPlexSansArabic';

TextStyle _ts(double size, [FontWeight w = FontWeight.w400, Color c = _ink]) => TextStyle(fontFamily: _family, fontSize: size, fontWeight: w, color: c, height: 1.5);

class AddTripScreen extends StatefulWidget {
  final AddTripModel model;
  final int? tripId;
  const AddTripScreen({super.key, required this.model, this.tripId});

  @override
  State<AddTripScreen> createState() => _AddTripScreenState();
}

class _AddTripScreenState extends State<AddTripScreen> with WidgetsBindingObserver {
  late AddTripModel m = widget.model;
  final _scroll = ScrollController();
  final _seatKeys = {for (final k in seatKinds) k: GlobalKey()};
  final _picker = ImagePicker();
  String err = '';
  bool busy = false, done = false, touched = false, restored = false;
  int _form = 0; // new key = all inputs start again
  late final String _draftKey = 'add_trip_draft_${m is MadinahTripModel ? 'madinah_' : ''}${context.read<AppState>().activeCompanyId ?? 0}';

  @override
  void initState() {
    super.initState();
    _draftKey;
    WidgetsBinding.instance.addObserver(this);
    if (!m.isEdit) _restore();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.inactive) _saveDraft();
  }

  @override
  void dispose() {
    _saveDraft();
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    super.dispose();
  }

  void _saveDraft() {
    if (m.isEdit || done || !touched) return;
    final raw = jsonEncode(m.toDraft());
    SharedPreferences.getInstance().then((p) => p.setString(_draftKey, raw));
  }

  Future<void> _restore() async {
    final raw = (await SharedPreferences.getInstance()).getString(_draftKey);
    if (raw == null || !mounted) return;
    try {
      final d = jsonDecode(raw) as Map<String, dynamic>;
      setState(() {
        m.fromDraft(d);
        restored = touched = true;
        _form++;
      });
    } catch (_) {}
  }

  Future<void> _startOver() async {
    await (await SharedPreferences.getInstance()).remove(_draftKey);
    done = true; // do not save this screen again
    if (mounted) Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => TripFormGate(madinah: m is MadinahTripModel)));
  }

  void _set(VoidCallback f) => setState(() {
        f();
        err = '';
        touched = true;
      });

  void _goTo(int step) {
    FocusScope.of(context).unfocus();
    setState(() {
      m.step = step;
      err = '';
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _next() {
    final e = m.check(m.step);
    if (e.isNotEmpty) return setState(() => err = e);
    if (m.step < m.steps.length) return _goTo(m.step + 1);
    final all = m.firstError();
    if (all != null) {
      _goTo(all.$1);
      return setState(() => err = all.$2);
    }
    _send();
  }

  Future<void> _send() async {
    setState(() {
      busy = true;
      err = '';
    });
    final state = context.read<AppState>(), nav = Navigator.of(context), toast = ScaffoldMessenger.of(context);
    String? result;
    try {
      final data = m.payload();
      data['plan'] = jsonEncode(data['plan']);
      for (final k in ['included_services', 'excluded_services', 'ziyarat']) {
        if ((data[k] as List).isEmpty) data[k] = ''; // cleared, not "unchanged"
      }
      final fresh = m.pics.where((x) => x.file != null).toList();
      if (m.cover < m.pics.length && !m.pics[m.cover].video) {
        final c = m.pics[m.cover];
        c.id != null ? data['cover_id'] = c.id : data['cover_new'] = fresh.indexOf(c);
      }
      if (m.removed.isNotEmpty) data['remove_images'] = m.removed;
      final media = <MapEntry<String, List<int>>>[];
      for (var i = 0; i < fresh.length; i++) {
        media.add(MapEntry(uploadName(fresh[i].file!, i), await fresh[i].file!.readAsBytes()));
      }
      result = m.isEdit ? await state.updateTrip(widget.tripId!, data, media: media) : await state.createTrip(data, media: media);
    } catch (_) {
      result = 'تعذر الحفظ. حاول مرة أخرى، بياناتك باقية كما هي.';
    }
    if (result != null) {
      if (mounted) {
        setState(() {
          busy = false;
          err = result!;
        });
      }
      return;
    }
    done = true;
    if (!m.isEdit) await (await SharedPreferences.getInstance()).remove(_draftKey);
    if (!mounted) return;
    nav.pop();
    toast.showSnackBar(SnackBar(content: Text(m.isEdit ? 'تم حفظ التعديل' : 'تم نشر الرحلة')));
  }

  Future<void> _addPics() async {
    try {
      final got = await _picker.pickMultipleMedia(maxWidth: 1600, maxHeight: 1600, imageQuality: 75);
      for (final f in got) {
        if (!mounted) return;
        if (!isVideoFile(f)) {
          _set(() => m.pics.add(TripPic(file: f)));
          continue;
        }
        final small = await prepareVideo(context, f, 'جاري تجهيز الفيديو…');
        if (!mounted) return;
        if (small == null) {
          setState(() => err = 'الفيديو كبير جدًا. اختر فيديو أقصر.');
        } else {
          _set(() => m.pics.add(TripPic(file: small, video: true)));
        }
      }
      if (mounted && m.pics.isNotEmpty && m.pics[m.cover].video) {
        final c = m.pics.indexWhere((x) => !x.video);
        if (c >= 0) setState(() => m.cover = c);
      }
    } catch (_) {
      if (mounted) setState(() => err = 'تعذر فتح الصور. اسمح للتطبيق بالوصول إليها من إعدادات الهاتف.');
    }
  }

  // ── pieces ───────────────────────────────────────────────────────────────

  Widget _card(String? title, List<Widget> kids) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: _line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title != null) Semantics(header: true, child: Text(title, style: _ts(16, FontWeight.w700))),
          for (final k in kids) Padding(padding: const EdgeInsets.only(top: 12), child: k),
        ]),
      );

  Widget _note(String s, [Color c = _grey]) => Text(s, style: _ts(13, FontWeight.w400, c).copyWith(height: 1.7));

  Widget _btn(String s, VoidCallback? tap, {bool? on, Color? fg, Color? bg, Color? bd, double size = 14, double h = 44, EdgeInsets? pad, String? label}) {
    final dark = on == true;
    return Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: label != null,
      child: Material(
        color: bg ?? (dark ? _gold : Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: bd ?? (dark ? _gold : _edge))),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: tap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: h),
            child: Padding(
              padding: pad ?? const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Center(widthFactor: 1, heightFactor: 1, child: Text(s, textAlign: TextAlign.center, style: _ts(size, FontWeight.w600, fg ?? (dark ? Colors.white : _ink)))),
            ),
          ),
        ),
      ),
    );
  }

  Widget _grid(int cols, List<Widget> kids) => Column(children: [
        for (var i = 0; i < kids.length; i += cols)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var j = 0; j < cols; j++) ...[
                  if (j > 0) const SizedBox(width: 8),
                  Expanded(child: i + j < kids.length ? kids[i + j] : const SizedBox()),
                ],
              ]),
            ),
          ),
      ]);

  List<Widget> _one(List<String> opts, String now, void Function(String) pick) => [for (final t in opts) _btn(t, () => _set(() => pick(t)), on: t == now)];
  List<Widget> _many(List<String> opts, List<String> now, {String Function(String)? text}) => [
        for (final t in opts) _btn(text == null ? t : text(t), () => _set(() => now.contains(t) ? now.remove(t) : now.add(t)), on: now.contains(t)),
      ];

  Widget _input(String id, String value, void Function(String) set, {bool number = false, double? width, bool center = false, int lines = 1, Color bg = Colors.white, Color bd = _edge, VoidCallback? blur, String? label}) => SizedBox(
        width: width,
        child: _Input(key: ValueKey('$_form-$id'), value: value, onChanged: (x) => _set(() => set(x)), number: number, center: center, lines: lines, bg: bg, bd: bd, onBlur: blur, label: label),
      );

  Widget _field(String label, String k, {bool number = true}) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ExcludeSemantics(child: Text(label, style: _ts(13, FontWeight.w600))),
        const SizedBox(height: 6),
        _input(k, m.v[k] ?? '', (x) => m.v[k] = x, number: number, label: label),
      ]);

  Widget _pair(Widget a, Widget b) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: a), const SizedBox(width: 10), Expanded(child: b)]);

  Widget _label(String t, [String? sub]) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t, style: _ts(14, FontWeight.w600)),
        if (sub != null) Text(sub, style: _ts(12, FontWeight.w400, _grey)),
      ]);

  Widget _price(String t, String k, [String? sub]) => Row(children: [
        Expanded(child: ExcludeSemantics(child: _label(t, sub))),
        const SizedBox(width: 12),
        _input(k, m.v[k] ?? '', (x) => m.v[k] = x, number: true, center: true, width: 118, label: t),
      ]);

  Widget _box(String text, String label, VoidCallback tap, {double? width, bool center = false}) => Semantics(
        button: true,
        label: label,
        value: text,
        excludeSemantics: true,
        child: InkWell(
          onTap: tap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: width,
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            alignment: center ? Alignment.center : AlignmentDirectional.centerStart,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _edge)),
            child: Text(text, style: _ts(center ? 14 : 16, FontWeight.w600, text.startsWith('اختر') ? _grey : _ink)),
          ),
        ),
      );

  Widget _time(String label, String value, void Function(String) set) => _box(value.isEmpty ? 'اختر الوقت' : t12(value), label, () async {
        final p = value.split(':');
        final t = await showTimePicker(
          context: context,
          helpText: label,
          initialTime: value.isEmpty ? TimeOfDay(hour: label.contains('مسا') ? 20 : 14, minute: 0) : TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])),
        );
        if (t != null && mounted) _set(() => set('${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}'));
      }, width: 132, center: true);

  /// Day bus + evening bus, each with a clear button.
  List<Widget> _periods(String what, String Function(String k) get, void Function(String k, String x) set) => [
        for (final (k, sub) in const [('am', 'حتى 4 مساءً'), ('pm', 'بعد 4 مساءً')])
          Row(children: [
            Expanded(child: _label(periodName(k), sub)),
            const SizedBox(width: 8),
            _time('$what، ${periodName(k)}', get(k), (x) => set(k, x)),
            const SizedBox(width: 8),
            SizedBox(width: 58, child: _btn('مسح', () => _set(() => set(k, '')), size: 13, bd: _line, fg: get(k).isEmpty ? _grey : _ink, label: 'مسح $what، ${periodName(k)}')),
          ]),
      ];

  Future<void> _pickDate(String now, void Function(String) set, {String? last}) async {
    final first = DateTime.parse(m.today), old = DateTime.tryParse(now);
    final d = await showDatePicker(
      context: context,
      firstDate: first,
      lastDate: DateTime.tryParse(last ?? '') ?? DateTime(first.year + 3, 12, 31),
      initialDate: old != null && !old.isBefore(first) && (last == null || last.isEmpty || old.compareTo(DateTime.parse(last)) <= 0) ? old : first,
    );
    if (d != null && mounted) _set(() => set(isoOf(d)));
  }

  Future<void> _pickCity(String title) async {
    final id = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      builder: (_) => _CitySheet(title: title, cities: m.cities, now: m.cityId),
    );
    if (id != null && mounted) _set(() => m.cityId = id);
  }

  Widget _city(String label) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ExcludeSemantics(child: Text(label, style: _ts(13, FontWeight.w600))),
        const SizedBox(height: 6),
        _box(m.city.isEmpty ? 'اختر المدينة' : m.city, label, () => _pickCity(label)),
      ]);

  Widget _distance(String label, String k) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ExcludeSemantics(child: Text(label, style: _ts(13, FontWeight.w600))),
        const SizedBox(height: 6),
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: _input(k, m.v[k] ?? '', (x) => m.v[k] = x, number: true, label: label)),
            for (final u in const ['كيلو', 'متر']) ...[
              const SizedBox(width: 8),
              SizedBox(width: 58, child: _btn(u, () => _set(() => m.units[k] = u), on: m.units[k] == u, h: 48)),
            ],
          ]),
        ),
      ]);

  Widget _ruled(List<Widget> kids) => Container(
        padding: const EdgeInsets.only(top: 12),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: _line))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < kids.length; i++) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 10), child: kids[i]),
        ]),
      );

  // ── Saudi ────────────────────────────────────────────────────────────────

  List<Widget> _saudi1(SaudiTripModel s) => [
        if (s is MadinahTripModel)
          _card('نوع الرحلة', [
            _grid(2, [
              _btn('المدينة زيارة', () => _set(() => s.setOvernight(false)), on: !s.overnight),
              _btn('المدينة مبيت', () => _set(() => s.setOvernight(true)), on: s.overnight),
            ]),
            _pair(_city('مدينة الانطلاق'), _field('عدد الأيام', 'n')),
          ]),
        _card('متى تنطلق الرحلة؟', [
          _grid(3, _one(const ['يومي', 'أسبوعي', 'تواريخ محددة'], s.kind, (x) => s.kind = x)),
          if (s.kind == 'يومي') _note('الرحلة متاحة كل يوم.'),
          if (s.kind == 'أسبوعي') ...[_note('اختر أيام الانطلاق:'), _grid(4, _many(weekOrder, s.days))],
          if (s.byDates) ...[
            if (s.dates.isNotEmpty) ...[
              _note('اضغط على التاريخ لحذفه:'),
              _grid(2, [
                for (final d in s.dates)
                  _btn('${dayLabel(d)}  ×', () => _set(() {
                        s.dates.remove(d);
                        s.diff.remove(d);
                      }), on: true, label: 'حذف ${dayLabel(d)}'),
              ]),
            ],
            _btn('+ أضف تاريخًا', () => _pickDate('', (d) {
                  if (!s.dates.contains(d)) {
                    s.dates.add(d);
                    s.dates.sort();
                  }
                }), h: 48),
          ],
        ]),
        _card('وقت الانطلاق', [
          _note('اكتب وقتًا واحدًا أو الاثنين.'),
          ..._periods('وقت الانطلاق', (k) => s.goT[k]!, (k, x) => s.goT[k] = x),
          if (s.timeNote.isNotEmpty) _note(s.timeNote, _warn),
          if (s.runs.length > 1)
            _ruled([
              Row(children: [
                Expanded(child: _label('هل يوجد يوم وقته مختلف؟')),
                const SizedBox(width: 10),
                SizedBox(width: 52, child: _btn('نعم', () => _set(() => s.diffOn = true), on: s.diffOn)),
                const SizedBox(width: 8),
                SizedBox(width: 52, child: _btn('لا', () => _set(() => s.diffOn = false), on: !s.diffOn)),
              ]),
              if (s.diffOn) ...[
                _note('اختر اليوم، ثم اكتب وقته:'),
                Wrap(spacing: 8, runSpacing: 8, children: _many(s.runs, s.diff, text: s.label)),
                for (final d in s.runs.where(s.isDiff))
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: _page, borderRadius: BorderRadius.circular(12)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(s.label(d), style: _ts(14, FontWeight.w700)),
                      for (final r in _periods('وقت ${s.label(d)}', (k) => s.at(d, k), (k, x) => s.dayT[d + k] = x)) Padding(padding: const EdgeInsets.only(top: 10), child: r),
                    ]),
                  ),
              ],
            ]),
        ]),
        if (s is! MadinahTripModel) _card('الرحلة', [
          _pair(_city('مدينة الانطلاق'), _field('عدد الأيام', 'n')),
          _grid(2, _one(const ['مكة فقط', 'مكة + زيارة المدينة', 'مكة + مبيت المدينة', 'المدينة فقط'], s.dest, (x) => s.dest = x)),
          if (s.isStay) _pair(_field('كم ليلة في مكة؟', 'mkn'), _field('كم ليلة في المدينة؟', 'mdn')),
        ]),
        if (s.hasStay)
          _card('مسافة الفندق', [
            if (s.inMakkah) _distance('المسافة عن الحرم المكي', 'dmk'),
            if (s.sleepsMadinah) _distance('المسافة عن الحرم النبوي', 'dmd'),
          ]),
      ];

  List<Widget> _saudi2(SaudiTripModel s) => [
        _card('الأسعار بالريال', [
          _note('كل الأسعار هنا إلزامية.'),
          _price('الفرد في غرفة مشتركة', 'p'),
          _price('شخص واحد في غرفة خاصة', 'p1'),
          _price('شخصان في غرفة خاصة', 'p2', 'السعر للشخصين معًا'),
          if (s.hasStay) _price('الغرفة الإضافية', 'px', 'للغرفة كاملة'),
        ]),
        _card('محسوب من أسعارك', [
          _note('أسعار الغرفة الخاصة للعائلة. اكتب فوق أي سعر لتغييره، وامسحه ليرجع المحسوب.'),
          _grid(2, [
            for (final k in const [3, 4, 5, 6])
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text('$k أشخاص', style: _ts(13, FontWeight.w600))),
                  Text(s.own.containsKey(k) ? 'سعرك' : 'محسوب', style: _ts(13, FontWeight.w600, s.own.containsKey(k) ? _gold : _grey)),
                ]),
                const SizedBox(height: 6),
                _input('own$k', s.own[k] ?? (s.n('p1') == 0 || s.n('p2') == 0 ? '' : '${s.computed(k)}'), (x) => s.own[k] = x,
                    number: true,
                    center: true,
                    label: 'سعر $k أشخاص',
                    bg: s.own.containsKey(k) ? Colors.white : _cream,
                    bd: s.own.containsKey(k) ? _gold : _edge,
                    blur: () => setState(() {
                          if (numOf(s.own[k]) == 0) s.own.remove(k);
                        })),
              ]),
          ]),
          if (s.priceNote.isNotEmpty) _note(s.priceNote, _warn),
        ]),
        if (s.hasStay)
          _card('سعر التمديد لليوم الواحد', [
            _note('إلزامي.'),
            _price('غرفة مشتركة', 'e1', 'للفرد'),
            _price('غرفة خاصة', 'e2', 'للغرفة كاملة'),
          ]),
        _card('هل تبيع مقاعد باص فقط؟', [
          _note('بدون فندق. اكتب النهاري أو المسائي أو الاثنين، والفارغ لا يظهر للعميل.'),
          _grid(3, [for (final k in seatKinds) _btn(k, () => _openSeat(s, k), on: s.seats.contains(k))]),
          for (final kind in seatKinds.where(s.seats.contains))
            _ruled([
              Row(key: _seatKeys[kind], children: [
                Expanded(child: Text('مقعد $kind', style: _ts(15, FontWeight.w700))),
                _btn('إزالة', () => _set(() => s.seats.remove(kind)), size: 13, bd: _line, label: 'إزالة مقعد $kind'),
              ]),
              if (kind == 'عودة فقط') ...[_note('أيام العودة من مكة:'), _grid(4, _many(weekOrder, s.backD))],
              Row(children: [
                const Expanded(child: SizedBox()),
                SizedBox(width: 132, child: Text(kind == 'عودة فقط' ? 'وقت العودة' : 'وقت الذهاب', textAlign: TextAlign.center, style: _ts(12, FontWeight.w400, _grey))),
                const SizedBox(width: 8),
                SizedBox(width: 92, child: Text('السعر', textAlign: TextAlign.center, style: _ts(12, FontWeight.w400, _grey))),
              ]),
              for (final (k, name) in const [('am', 'نهاري'), ('pm', 'مسائي')])
                Row(children: [
                  Expanded(child: _label(name)),
                  _time('$kind، وقت $name', s.seatTime(kind, k), (x) => s.seatT[kind + k] = x),
                  const SizedBox(width: 8),
                  _input('seat$kind$k', s.seatP[kind + k] ?? '', (x) => s.seatP[kind + k] = x, number: true, center: true, width: 92, label: '$kind، سعر $name'),
                ]),
              if (kind == 'ذهاب وعودة' && !s.seats.contains('عودة فقط')) ...[
                _note('أيام العودة من مكة ووقتها:'),
                _grid(4, _many(weekOrder, s.backD)),
                ..._periods('وقت العودة', (k) => s.seatT['عودة فقط$k'] ?? '', (k, x) => s.seatT['عودة فقط$k'] = x),
              ],
            ]),
        ]),
      ];

  List<Widget> _madinahPrices(MadinahTripModel s) => [
        _card('السعر بالريال', [
          if (!s.overnight) _price('سعر الشخص', 'p') else ...[
            _price('الشخص في غرفة مشتركة', 'p'),
            _ruled([_note('الغرفة الخاصة: اكتب سعر الغرفة كاملة، واترك الخانة فارغة إذا كانت غير متوفرة.')]),
            _price('غرفة خاصة لشخص واحد', 'p1'),
            _price('غرفة خاصة لشخصين', 'p2', 'السعر للشخصين معًا'),
            _price('غرفة خاصة لـ3 أشخاص', 'p3', 'السعر للثلاثة معًا'),
          ],
        ]),
      ];

  /// Title (already written, can be changed) and details, before publishing.
  Widget _madinahText(MadinahTripModel s) => _card('العنوان والتفاصيل', [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ExcludeSemantics(child: _label('عنوان الرحلة', 'مكتوب لك تلقائيًا، ويمكنك تغييره')),
          const SizedBox(height: 6),
          _input('title', s.title, (x) => s.v['title'] = x.trim() == s.autoTitle ? '' : x, lines: 2, label: 'عنوان الرحلة'),
        ]),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ExcludeSemantics(child: _label('تفاصيل الرحلة', 'اختياري، يقرأها العميل قبل الحجز')),
          const SizedBox(height: 6),
          _input('notes', s.v['notes'] ?? '', (x) => s.v['notes'] = x, lines: 5, label: 'تفاصيل الرحلة'),
        ]),
      ]);

  /// Press a seat type: its box opens and the page goes down to it («إزالة» in the box = not sold).
  void _openSeat(SaudiTripModel s, String kind) {
    if (!s.seats.contains(kind)) _set(() => s.seats.add(kind));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _seatKeys[kind]?.currentContext;
      if (c != null && c.mounted) Scrollable.ensureVisible(c, alignment: 0.03, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
    });
  }

  // ── outside Saudi ────────────────────────────────────────────────────────

  List<Widget> _outside1(OutsideTripModel o) => [
        _card('الرحلة', [
          _field('اسم الرحلة', 'title', number: false),
          _pair(_city('مدينة السفر'), _field('عدد الأيام', 'n')),
        ]),
        _card('وسيلة السفر', [
          _grid(3, _one(const ['طيران', 'باص', 'باخرة'], o.via, (x) => o.via = x)),
          if (o.via == 'طيران') _field('مطار الوصول', 'port', number: false),
        ]),
        _card('السكن', [
          _field('ليالي مكة', 'mkn'),
          _distance('المسافة عن الحرم المكي', 'dmk'),
          _field('ليالي المدينة', 'mdn'),
          _distance('المسافة عن الحرم النبوي', 'dmd'),
        ]),
      ];

  List<Widget> _outside2(OutsideTripModel o) => [
        _card('كيف تتكرر الرحلة؟', [_grid(3, _one(const ['كل شهر', 'كل سنة', 'مواعيد محددة'], o.kind, (x) => o.kind = x))]),
        if (!o.isFixed)
          _card('التاريخ', [
            _grid(2, _one(const ['هجري', 'ميلادي'], o.cal, (x) => o.cal = x)),
            if (o.kind == 'كل سنة') ...[
              _note('اختر الشهر، وتتكرر الرحلة فيه كل سنة:'),
              _grid(3, o.isHijri ? _one(hijriMonthNames, o.month, (x) => o.month = x) : _one(gregorianMonths, o.gmonth, (x) => o.gmonth = x)),
            ],
            Row(children: [
              Expanded(child: ExcludeSemantics(child: _label(o.kind == 'كل سنة' ? 'يوم السفر' : 'يوم السفر من كل شهر ${o.cal}'))),
              const SizedBox(width: 12),
              _input('day', o.v['day']!, (x) => o.v['day'] = x, number: true, center: true, width: 92, label: 'يوم السفر'),
            ]),
          ]),
        if (o.isFixed)
          _card('تاريخ السفر', [
            _pair(
              _dateField('التاريخ', o.fix, () => _pickDate(o.fix, (x) => o.fix = x)),
              _dateField('آخر موعد للحجز', o.end, () => _pickDate(o.end, (x) => o.end = x, last: o.fix)),
            ),
            for (final x in o.fixed.toList())
              Row(children: [
                Expanded(child: Text('${dayLabel(x.d)}${x.e.isEmpty ? '' : '، آخر حجز ${dayLabel(x.e)}'}', style: _ts(14))),
                SizedBox(width: 66, child: _btn('حذف', () => _set(() => o.fixed.remove(x)), label: 'حذف ${dayLabel(x.d)}')),
              ]),
            _btn('+ إضافة موعد آخر', () {
              var e = '';
              _set(() => e = o.addFixed());
              if (e.isNotEmpty) setState(() => err = e);
            }),
          ]),
        _card('المواعيد القادمة', [
          _note('تُحسب تلقائيًا بالهجري والميلادي.'),
          for (final u in o.upcoming)
            Row(children: [
              Expanded(child: Text(u.h, style: _ts(15, FontWeight.w700))),
              Text(u.g, style: _ts(13, FontWeight.w400, _grey)),
            ]),
        ]),
      ];

  Widget _dateField(String label, String iso, VoidCallback tap) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ExcludeSemantics(child: Text(label, style: _ts(13, FontWeight.w600))),
        const SizedBox(height: 6),
        _box(iso.isEmpty ? 'اختر التاريخ' : dayLabel(iso), label, tap),
      ]);

  List<Widget> _outside3(OutsideTripModel o) => [
        _card('سعر الفرد حسب الغرفة', [
          _note('اكتب سعر الشخص الواحد ${o.currency == 'جنيه' ? 'بالجنيه' : 'بعملة بلدك'}. اترك الخانة فارغة إذا كان النوع غير متوفر.'),
          for (final b in bedLabels.entries) _price(b.value, 'b${b.key}'),
        ]),
        if (o.sample.isNotEmpty)
          _card('مثال على ما يدفعه العميل', [
            for (final x in o.sample) Row(children: [Expanded(child: Text(x.t, style: _ts(14))), Text(x.p, style: _ts(15, FontWeight.w700))]),
          ]),
        _card('السعر يشمل', [_grid(3, _many(includedNames.keys.toList(), o.inc))]),
      ];

  // ── last step ────────────────────────────────────────────────────────────

  List<Widget> _review() {
    final x = m;
    return [
      for (final c in m.previews)
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('كما يراها العميل', style: _ts(12, FontWeight.w400, const Color(0xFFD9C48C))),
            const SizedBox(height: 6),
            Text(c.title, style: _ts(18, FontWeight.w700, Colors.white)),
            for (final l in c.lines) Padding(padding: const EdgeInsets.only(top: 6), child: Text(l, style: _ts(14, FontWeight.w400, Colors.white))),
            if (x is SaudiTripModel) Padding(padding: const EdgeInsets.only(top: 8), child: Text('${fmtNum(x.n('p'))} ريال للفرد', style: _ts(20, FontWeight.w700, Colors.white))),
            if (x is OutsideTripModel)
              for (final b in x.beds.entries)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(children: [
                    Expanded(child: Text(bedLabels[b.key]!, style: _ts(14, FontWeight.w400, Colors.white))),
                    Text('${fmtNum(b.value)} للفرد', style: _ts(14, FontWeight.w700, Colors.white)),
                  ]),
                ),
          ]),
        ),
      if (x is MadinahTripModel) _madinahText(x),
      _card('ارفع صور الرحلة', [
        _note('الصورة المختارة غلافًا هي التي تظهر في كرت الرحلة.'),
        Material(
          color: _cream,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFFB9A777), width: 2)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: busy ? null : _addPics,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Column(children: [
                const Icon(Icons.file_upload_outlined, size: 30, color: _gold),
                const SizedBox(height: 6),
                Text('اختر الصور أو الفيديو', style: _ts(15, FontWeight.w600)),
              ]),
            ),
          ),
        ),
        if (m.pics.isNotEmpty)
          _grid(3, [
            for (var i = 0; i < m.pics.length; i++)
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                ClipRRect(borderRadius: BorderRadius.circular(12), child: Container(height: 84, color: _line, child: _thumb(m.pics[i]))),
                const SizedBox(height: 6),
                if (m.pics[i].video)
                  SizedBox(height: 44, child: Center(child: Text('فيديو', style: _ts(13, FontWeight.w600, _grey))))
                else
                  _btn(i == m.cover ? 'الغلاف' : 'اجعلها غلافًا', () => _set(() => m.cover = i), on: i == m.cover, size: 13, bd: _line, pad: const EdgeInsets.all(4)),
                const SizedBox(height: 6),
                _btn('حذف', () => _set(() => m.removePic(i)), fg: _warn, size: 13, bd: _line, pad: const EdgeInsets.all(4)),
              ]),
          ]),
      ]),
      if (m.extraKeys.isNotEmpty) _card('هل تضيف شيئًا آخر؟', [
        _note(x is SaudiTripModel ? 'اختياري، ويمكنك إضافته في أي وقت.' : 'اختياري، ويمكنك إضافته بعد النشر.'),
        for (final k in m.extraKeys) _extra(k, x is SaudiTripModel),
      ]),
    ];
  }

  Widget _thumb(TripPic p) {
    if (p.video) return const Icon(Icons.play_circle_fill, size: 32, color: _grey);
    if (p.file != null) return Image.file(File(p.file!.path), fit: BoxFit.cover, cacheWidth: 400, errorBuilder: (_, __, ___) => const Icon(Icons.image_outlined));
    return Image.network(p.url ?? '', fit: BoxFit.cover, cacheWidth: 400, errorBuilder: (_, __, ___) => const Icon(Icons.image_outlined));
  }

  Widget _extra(String k, bool saudi) {
    final on = m.extra[k]!;
    final (q, off, open) = switch (k) {
      'zi' => (saudi ? 'هل في الرحلة مزارات؟' : 'هل لديك مزارات؟', 'لا يظهر قسم المزارات', 'اضغط على كل مزار تزوره الرحلة'),
      'pr' => (saudi ? 'هل لديك برنامج يومي؟' : 'هل لديك خطة للبرنامج؟', 'لا يظهر قسم البرنامج', 'اكتب كل يوم في سطر'),
      _ => ('هل لديك شروط أو ملاحظات؟', 'لا يظهر شيء للعميل', 'يقرأه العميل قبل الحجز'),
    };
    return _ruled([
      Row(children: [
        Expanded(child: _label(q, on ? open : off)),
        const SizedBox(width: 10),
        SizedBox(width: 52, child: _btn('نعم', () => _set(() => m.extra[k] = true), on: on)),
        const SizedBox(width: 8),
        SizedBox(width: 52, child: _btn('لا', () => _set(() => m.extra[k] = false), on: !on)),
      ]),
      if (on && k == 'zi') Wrap(spacing: 8, runSpacing: 8, children: _many(m.ziyaratChoices, m.zi)),
      if (on && k == 'pr') _input('prog', m.v['prog']!, (x) => m.v['prog'] = x, lines: 5, label: 'البرنامج، كل يوم في سطر'),
      if (on && k == 'ex') _input('notes', m.v['notes']!, (x) => m.v['notes'] = x, lines: 5, label: 'الشروط أو الملاحظات'),
    ]);
  }

  List<Widget> _body() {
    final x = m;
    if (m.step == m.steps.length) return _review();
    if (x is SaudiTripModel) return x.step == 1 ? _saudi1(x) : x is MadinahTripModel ? _madinahPrices(x) : _saudi2(x);
    if (x is OutsideTripModel) return x.step == 1 ? _outside1(x) : x.step == 2 ? _outside2(x) : _outside3(x);
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    final n = m.steps.length;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: _page,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          foregroundColor: _ink,
          titleSpacing: 0,
          title: Text(m.isEdit ? 'تعديل الرحلة' : m.heading, style: _ts(18, FontWeight.w700)),
          actions: [Center(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text('خطوة ${m.step} من $n', style: _ts(13, FontWeight.w400, _grey))))],
        ),
        body: SafeArea(
          top: false,
          child: Column(children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: _line))),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (var i = 0; i < n; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: i + 1 == m.step,
                      child: InkWell(
                        onTap: busy ? null : () => _goTo(i + 1),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            const SizedBox(height: 6),
                            Container(height: 5, decoration: BoxDecoration(color: i < m.step ? _gold : const Color(0xFFD3D8DF), borderRadius: BorderRadius.circular(3))),
                            const SizedBox(height: 6),
                            Text(m.steps[i], style: _ts(12, FontWeight.w600, i + 1 == m.step ? _ink : _grey)),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ],
              ]),
            ),
            Expanded(
              child: AbsorbPointer(
                absorbing: busy,
                child: SingleChildScrollView(
                  controller: _scroll,
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                  child: Column(key: ValueKey('$_form-${m.step}'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (restored)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(children: [
                          Expanded(child: _note('أكمل من حيث توقفت.${m.step == n ? ' اختر الصور من جديد.' : ''}')),
                          _btn('ابدأ من جديد', _startOver, size: 13, bd: _line),
                        ]),
                      ),
                    ..._body(),
                  ]),
                ),
              ),
            ),
            if (err.isNotEmpty)
              Semantics(
                liveRegion: true,
                child: Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFFFDF0EA), borderRadius: BorderRadius.circular(12)),
                  child: Text(err, maxLines: 6, overflow: TextOverflow.ellipsis, style: _ts(14, FontWeight.w400, _warn)),
                ),
              ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: _line))),
              child: Row(children: [
                if (m.step > 1) ...[SizedBox(width: 84, child: _btn('السابق', busy ? null : () => _goTo(m.step - 1), h: 52)), const SizedBox(width: 10)],
                Expanded(
                  child: _btn(
                    busy ? 'جاري الحفظ…' : m.step < n ? 'التالي: ${m.steps[m.step]}' : m.isEdit ? 'احفظ التعديل' : 'انشر الرحلة',
                    busy ? null : _next,
                    bg: _gold, bd: _gold, fg: Colors.white, size: 16, h: 52,
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Text box that follows [value] when it changes from outside (computed prices) while it is not being typed in.
class _Input extends StatefulWidget {
  final String value;
  final ValueChanged<String> onChanged;
  final bool number, center;
  final int lines;
  final Color bg, bd;
  final VoidCallback? onBlur;
  final String? label;
  const _Input({super.key, required this.value, required this.onChanged, this.number = false, this.center = false, this.lines = 1, this.bg = Colors.white, this.bd = _edge, this.onBlur, this.label});

  @override
  State<_Input> createState() => _InputState();
}

class _InputState extends State<_Input> {
  late final _c = TextEditingController(text: widget.value);
  final _f = FocusNode();

  @override
  void initState() {
    super.initState();
    _f.addListener(() {
      if (!_f.hasFocus && mounted) widget.onBlur?.call();
    });
  }

  @override
  void didUpdateWidget(_Input old) {
    super.didUpdateWidget(old);
    if (!_f.hasFocus && _c.text != widget.value) _c.text = widget.value;
  }

  @override
  void dispose() {
    _c.dispose();
    _f.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c, width: w));
    // Standard density + not dense: the drawn box is at least 48 high, the same as the buttons beside it.
    return Theme(
      data: Theme.of(context).copyWith(visualDensity: VisualDensity.standard),
      child: Semantics(
      label: widget.label,
      child: TextField(
        controller: _c,
        focusNode: _f,
        onChanged: widget.onChanged,
        minLines: widget.lines,
        maxLines: widget.lines == 1 ? 1 : 12,
        textAlign: widget.center ? TextAlign.center : TextAlign.start,
        keyboardType: widget.number ? const TextInputType.numberWithOptions(decimal: true) : widget.lines > 1 ? TextInputType.multiline : TextInputType.text,
        inputFormatters: [if (widget.number) FilteringTextInputFormatter.allow(RegExp('[0-9٠-٩۰-۹.,٫،]'))],
        style: _ts(16, FontWeight.w600),
        decoration: InputDecoration(
          isDense: false,
          filled: true,
          fillColor: widget.bg,
          constraints: const BoxConstraints(minHeight: 48),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          border: b(widget.bd),
          enabledBorder: b(widget.bd),
          focusedBorder: b(_gold, 2),
        ),
      ),
      ),
    );
  }
}

class _CitySheet extends StatefulWidget {
  final String title;
  final List<({int id, String name})> cities;
  final int? now;
  const _CitySheet({required this.title, required this.cities, this.now});

  @override
  State<_CitySheet> createState() => _CitySheetState();
}

class _CitySheetState extends State<_CitySheet> {
  String q = '';
  static String _n(String x) => x.trim().replaceAll(RegExp('[أإآ]'), 'ا').replaceAll('ة', 'ه').replaceFirst(RegExp('^ال'), '');

  @override
  Widget build(BuildContext context) {
    final list = widget.cities.where((c) => _n(c.name).contains(_n(q))).toList();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.7,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 10), child: Text(widget.title, style: _ts(16, FontWeight.w700))),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: _Input(value: q, onChanged: (x) => setState(() => q = x), label: 'ابحث عن المدينة')),
            const SizedBox(height: 8),
            Expanded(
              child: list.isEmpty
                  ? Center(child: Text('لا توجد مدينة بهذا الاسم.', style: _ts(14, FontWeight.w400, _grey)))
                  : ListView(children: [
                      for (final c in list)
                        ListTile(
                          title: Text(c.name, style: _ts(15, FontWeight.w600)),
                          trailing: c.id == widget.now ? const Icon(Icons.check, color: _gold) : null,
                          onTap: () => Navigator.of(context).pop(c.id),
                        ),
                    ]),
            ),
          ]),
        ),
      ),
    );
  }
}
