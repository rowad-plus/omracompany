import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';

/// Home shortcuts «نقل فقط ذهاب وعودة» / «ذهاب فقط» / «عودة فقط».
/// leg-type-20261204: the office picks the trip type (اقتصادي / مميز / VIP), the bus times
/// (several per day allowed) and ONE price; it is applied to every trip of that type.
/// [leg] go | return | round.
void showLegPriceSheet(BuildContext context, String leg) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _LegPriceSheet(leg: leg),
  );
}

class _LegPriceSheet extends StatefulWidget {
  final String leg;
  const _LegPriceSheet({required this.leg});

  @override
  State<_LegPriceSheet> createState() => _LegPriceSheetState();
}

class _LegPriceSheetState extends State<_LegPriceSheet> {
  static const _types = ['economy', 'premium', 'vip'];
  List<Map<String, dynamic>>? trips;
  String type = 'economy';
  final priceCtrl = TextEditingController();
  List<String> times = []; // go / return / round-go, "HH:mm"
  List<String> backTimes = []; // round only: from Makkah
  bool loading = true;
  bool saving = false;
  String? error;

  String get _field => switch (widget.leg) {
        'go' => 'price_go_only',
        'return' => 'price_return_only',
        _ => 'price_round_trip',
      };

  String get _titleKey => switch (widget.leg) {
        'go' => 'action_add_leg_go',
        'return' => 'action_add_leg_return',
        _ => 'action_add_leg_round',
      };

  List<Map<String, dynamic>> get _ofType =>
      (trips ?? const <Map<String, dynamic>>[]).where((t) => t['type'] == type && t['status'] != 'draft').toList();

  static String _num(dynamic v) {
    final d = double.tryParse('${v ?? ''}');
    if (d == null || d <= 0) return '';
    return d == d.roundToDouble() ? d.toInt().toString() : d.toString();
  }

  static List<String> _times(dynamic v) => [for (final x in (v as List<dynamic>? ?? const [])) '$x'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    priceCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await context.read<AppState>().fetchLegPrices();
    if (!mounted) return;
    setState(() {
      loading = false;
      trips = list;
      if (list == null) {
        error = context.read<AppState>().t('err_trip_load_failed');
        return;
      }
      // start on the first type the office actually has
      type = _types.firstWhere((ty) => list.any((t) => t['type'] == ty && t['status'] != 'draft'),
          orElse: () => 'economy');
      _fillFromType();
    });
  }

  /// Prefill price + times from the first trip of the chosen type.
  void _fillFromType() {
    final list = _ofType;
    final first = list.isEmpty ? null : list.first;
    priceCtrl.text = _num(first?[_field]);
    final go = _times(first?['departure_times']);
    final back = _times(first?['return_times']);
    times = widget.leg == 'return' ? back : go;
    backTimes = widget.leg == 'round' ? back : [];
    error = null;
  }

  static String _label(String hm, bool ar) {
    final p = hm.split(':');
    final h = int.tryParse(p[0]) ?? 0;
    final h12 = h % 12 == 0 ? 12 : h % 12;
    return '$h12:${p.length > 1 ? p[1] : '00'} ${ar ? (h < 12 ? 'ص' : 'م') : (h < 12 ? 'AM' : 'PM')}';
  }

  Future<void> _addTime(List<String> target) async {
    final picked = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 13, minute: 0));
    if (picked == null || !mounted) return;
    final hm = '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    setState(() {
      if (!target.contains(hm)) target.add(hm);
      target.sort();
    });
  }

  Future<void> _save() async {
    final state = context.read<AppState>();
    final price = double.tryParse(priceCtrl.text.trim()) ?? 0;
    String? err;
    if (_ofType.isEmpty) {
      err = state.t('leg_type_none');
    } else if (price <= 0) {
      err = state.t('leg_err_price');
    } else if (times.isEmpty) {
      err = state.t('leg_err_times');
    } else if (widget.leg == 'round' && backTimes.isEmpty) {
      err = state.t('leg_err_back');
    }
    if (err != null) {
      setState(() => error = err);
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    final (msg, e) = await state.saveLegPriceByType(widget.leg, type, price, times, backTimes);
    if (!mounted) return;
    if (e != null) {
      setState(() {
        saving = false;
        error = e;
      });
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg ?? state.t('leg_sheet_saved'))));
    Navigator.of(context).pop();
  }

  Widget _timesBox(String title, List<String> target, String Function(String) t, bool ar) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final hm in target)
              InputChip(
                label: Text(_label(hm, ar)),
                onDeleted: () => setState(() => target.remove(hm)),
              ),
            ActionChip(
              avatar: const Icon(Icons.add, size: 18),
              label: Text(t('leg_add_time')),
              onPressed: () => _addTime(target),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = state.t;
    final ar = t('leg_type_economy') == 'اقتصادي';
    final n = _ofType.length;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.directions_bus_filled_outlined, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(t(_titleKey), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                  ),
                  IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close)),
                ],
              ),
              if (loading)
                const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
              else if (trips != null && trips!.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(t('leg_sheet_empty'), textAlign: TextAlign.center),
                )
              else if (trips != null) ...[
                Text(t('leg_type_label'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                SegmentedButton<String>(
                  segments: [
                    for (final ty in _types) ButtonSegment(value: ty, label: Text(t('leg_type_$ty'))),
                  ],
                  selected: {type},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => setState(() {
                    type = s.first;
                    _fillFromType();
                  }),
                ),
                const SizedBox(height: 6),
                Text(
                  n == 0 ? t('leg_type_none') : t('leg_type_count').replaceAll('{n}', '$n'),
                  style: TextStyle(fontSize: 12, color: n == 0 ? AppColors.danger : AppColors.textSecondary),
                ),
                const SizedBox(height: 14),
                _timesBox(t(widget.leg == 'return' ? 'leg_times_back' : 'leg_times_go'), times, t, ar),
                if (widget.leg == 'round') ...[
                  const SizedBox(height: 14),
                  _timesBox(t('leg_times_back'), backTimes, t, ar),
                ],
                const SizedBox(height: 14),
                TextField(
                  controller: priceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: t('leg_price_label'), suffixText: 'ر.س'),
                ),
              ],
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(error!, style: const TextStyle(color: AppColors.danger)),
                ),
              if (trips != null && trips!.isNotEmpty) ...[
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: saving || n == 0 ? null : _save,
                  style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  child: saving
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(t('leg_apply')),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
