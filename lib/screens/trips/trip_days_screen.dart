import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/trip_style.dart';

class _Day {
  final title = TextEditingController(), steps = TextEditingController();
  final key = GlobalKey();
  final String location;
  _Day({String t = '', String s = '', this.location = ''}) {
    title.text = t;
    steps.text = s;
  }

  List<String> get lines => steps.text.split('\n').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
  bool get isEmpty => title.text.trim().isEmpty && lines.isEmpty;
  void dispose() {
    title.dispose();
    steps.dispose();
  }
}

/// The daily program of one trip: day one, day two… Only the program is saved;
/// prices, dates and photos of the trip are not sent at all.
class TripDaysScreen extends StatefulWidget {
  final ApiTrip trip;
  const TripDaysScreen({super.key, required this.trip});

  @override
  State<TripDaysScreen> createState() => _TripDaysScreenState();
}

class _TripDaysScreenState extends State<TripDaysScreen> {
  final List<_Day> days = [];
  bool loading = true, failed = false, busy = false, changed = false;
  String err = '';

  static const _names = ['الأول', 'الثاني', 'الثالث', 'الرابع', 'الخامس', 'السادس', 'السابع', 'الثامن', 'التاسع', 'العاشر'];
  String _name(int i) {
    final s = context.read<AppState>();
    return s.language == AppLanguage.ar && i < _names.length ? 'اليوم ${_names[i]}' : '${s.t('day_word_prefix')} ${i + 1}';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final data = await context.read<AppState>().fetchTripEditData(widget.trip.id);
    if (!mounted) return;
    setState(() {
      loading = false;
      failed = data == null; // never show an empty program that could be saved over the real one
      if (data == null) return;
      for (final p in (data['programs'] as List? ?? const [])) {
        days.add(_Day(
          t: '${p['title'] ?? ''}',
          s: [for (final x in (p['steps'] as List? ?? const [])) '$x'].join('\n'),
          location: '${p['location'] ?? ''}',
        ));
      }
      if (days.isEmpty) days.add(_Day());
    });
  }

  @override
  void dispose() {
    for (final d in days) {
      d.dispose();
    }
    super.dispose();
  }

  void _goTo(_Day d) => WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = d.key.currentContext;
        if (c != null) Scrollable.ensureVisible(c, alignment: 0.05, duration: const Duration(milliseconds: 300));
      });

  void _touch() => setState(() {
        changed = true;
        err = '';
      });

  void _add() {
    final d = _Day();
    setState(() {
      days.add(d);
      changed = true;
    });
    _goTo(d);
  }

  void _remove(_Day d) {
    setState(() {
      days.remove(d);
      if (days.isEmpty) days.add(_Day());
      changed = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => d.dispose());
  }

  Future<void> _save() async {
    final state = context.read<AppState>(), nav = Navigator.of(context), toast = ScaffoldMessenger.of(context);
    final i = days.indexWhere((d) => d.title.text.trim().isEmpty && d.lines.isNotEmpty);
    if (i >= 0) {
      setState(() => err = '${state.t('program_title_missing')} ${_name(i)}');
      return _goTo(days[i]);
    }
    setState(() {
      busy = true;
      err = '';
    });
    final kept = days.where((d) => !d.isEmpty).toList();
    final problem = await state.saveTripProgram(widget.trip.id, [
      for (var n = 0; n < kept.length; n++)
        {'day_number': n + 1, 'title': kept[n].title.text.trim(), 'location': kept[n].location, 'steps': kept[n].lines},
    ]);
    if (!mounted) return;
    if (problem != null) {
      setState(() {
        busy = false;
        err = problem;
      });
      return;
    }
    setState(() => changed = false);
    nav.pop();
    toast.showSnackBar(SnackBar(content: Text(state.t('program_saved'))));
  }

  Future<void> _leave() async {
    final t = context.read<AppState>().t, nav = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(t('program_leave_q'), style: TripStyle.text(16, FontWeight.w700)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text(t('program_leave_yes'), style: TripStyle.text(14, FontWeight.w600, TripStyle.warn))),
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('program_leave_no'), style: TripStyle.text(14, FontWeight.w700, TripStyle.gold))),
        ],
      ),
    );
    if (ok == true && mounted) {
      setState(() => changed = false);
      WidgetsBinding.instance.addPostFrameCallback((_) => nav.pop());
    }
  }

  Widget _dayCard(int i, String Function(String) t) {
    final d = days[i], name = _name(i);
    return Container(
      key: d.key,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: TripStyle.card,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(name, style: TripStyle.text(16, FontWeight.w700, TripStyle.gold))),
          if (days.length > 1 || !d.isEmpty)
            TextButton(
              onPressed: busy ? null : () => _remove(d),
              child: Text(t('program_remove_day'), semanticsLabel: '${t('program_remove_day')} $name', style: TripStyle.text(13, FontWeight.w600, TripStyle.warn)),
            ),
        ]),
        const SizedBox(height: 8),
        Text(t('field_day_title'), style: TripStyle.text(13, FontWeight.w600)),
        const SizedBox(height: 6),
        TextField(
          controller: d.title,
          maxLength: 255,
          buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
          onChanged: (_) => _touch(),
          style: TripStyle.text(16, FontWeight.w600),
          decoration: TripStyle.input(t('program_title_hint')),
        ),
        const SizedBox(height: 12),
        Text(t('program_steps_label'), style: TripStyle.text(13, FontWeight.w600)),
        const SizedBox(height: 6),
        TextField(
          controller: d.steps,
          minLines: 3,
          maxLines: 12,
          keyboardType: TextInputType.multiline,
          onChanged: (_) => _touch(),
          style: TripStyle.text(15, FontWeight.w500),
          decoration: TripStyle.input(t('program_steps_hint')),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.watch<AppState>().t;
    return PopScope(
      canPop: !changed && !busy,
      onPopInvokedWithResult: (did, _) {
        if (!did && !busy) _leave();
      },
      child: Scaffold(
        backgroundColor: TripStyle.page,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          foregroundColor: TripStyle.ink,
          title: Text(t('action_daily_program'), style: TripStyle.text(17, FontWeight.w700)),
        ),
        body: loading
            ? const Center(child: CircularProgressIndicator(color: TripStyle.gold))
            : failed
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(t('program_load_failed'), textAlign: TextAlign.center, style: TripStyle.text(15)),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          style: TripStyle.light,
                          onPressed: () {
                            setState(() => loading = true);
                            _load();
                          },
                          child: Text(t('program_retry')),
                        ),
                      ]),
                    ),
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(12, 14, 12, 24),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                        child: Text(widget.trip.title, style: TripStyle.text(15, FontWeight.w600, TripStyle.grey)),
                      ),
                      for (var i = 0; i < days.length; i++) _dayCard(i, t),
                      OutlinedButton(style: TripStyle.light, onPressed: busy ? null : _add, child: Text('+ ${_name(days.length)}')),
                    ]),
                  ),
        bottomNavigationBar: loading || failed
            ? null
            : Container(
                decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: TripStyle.line))),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (err.isNotEmpty)
                        Padding(padding: const EdgeInsets.only(bottom: 8), child: Semantics(liveRegion: true, child: Text(err, style: TripStyle.text(13, FontWeight.w600, TripStyle.warn)))),
                      FilledButton(style: TripStyle.main, onPressed: busy ? null : _save, child: Text(t(busy ? 'program_saving' : 'program_save'))),
                    ]),
                  ),
                ),
              ),
      ),
    );
  }
}
