import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';

/// 2026-12-04 home shortcuts «نقل فقط ذهاب وعودة» / «ذهاب فقط» / «عودة فقط»:
/// the office types only that bus price for each of its trips.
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
  List<Map<String, dynamic>>? trips;
  final Map<int, TextEditingController> ctrls = {};
  final Map<int, String> original = {};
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

  static String _num(dynamic v) {
    if (v == null) return '';
    final d = double.tryParse('$v');
    if (d == null || d <= 0) return '';
    return d == d.roundToDouble() ? d.toInt().toString() : d.toString();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await context.read<AppState>().fetchLegPrices();
    if (!mounted) return;
    setState(() {
      loading = false;
      trips = list;
      if (list == null) error = context.read<AppState>().t('err_trip_load_failed');
      for (final tr in list ?? const <Map<String, dynamic>>[]) {
        final id = tr['id'] as int;
        final v = _num(tr[_field]);
        original[id] = v;
        ctrls[id] = TextEditingController(text: v);
      }
    });
  }

  @override
  void dispose() {
    for (final c in ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final state = context.read<AppState>();
    final changed = [
      for (final e in ctrls.entries)
        if (e.value.text.trim() != original[e.key]) e.key,
    ];
    if (changed.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(state.t('leg_sheet_nothing'))));
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    for (final id in changed) {
      final txt = ctrls[id]!.text.trim();
      final err = await state.saveLegPrice(id, widget.leg, txt.isEmpty ? null : double.tryParse(txt));
      if (!mounted) return;
      if (err != null) {
        setState(() {
          saving = false;
          error = err;
        });
        return;
      }
      original[id] = txt;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(state.t('leg_sheet_saved'))));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.watch<AppState>().t;
    final list = trips ?? const <Map<String, dynamic>>[];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
        child: Padding(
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
              Text(t('leg_sheet_hint'), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              const SizedBox(height: 12),
              if (loading)
                const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
              else if (trips != null && list.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(t('leg_sheet_empty'), textAlign: TextAlign.center),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      final tr = list[i];
                      final id = tr['id'] as int;
                      final city = (tr['departure_city'] ?? '').toString();
                      return Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${tr['title'] ?? ''}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                if (city.isNotEmpty)
                                  Text(city, style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 110,
                            child: TextField(
                              controller: ctrls[id],
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              textAlign: TextAlign.center,
                              decoration: const InputDecoration(isDense: true, suffixText: 'ر.س'),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(error!, style: const TextStyle(color: AppColors.danger)),
                ),
              if (list.isNotEmpty) ...[
                const SizedBox(height: 14),
                ElevatedButton(
                  onPressed: saving ? null : _save,
                  style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  child: saving
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(t('action_save')),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
