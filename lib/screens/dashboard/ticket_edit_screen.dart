import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';

/// booking-ticket-20261209 «تعديل التذكرة»: after agreeing with the pilgrim the
/// office changes days / total / persons / room / date / payment. The change applies
/// at once on the pilgrim's ticket (site + app) and the pilgrim is notified.
/// GET/PATCH /provider/bookings/{id}/ticket. Pops `true` when something changed.
class TicketEditScreen extends StatefulWidget {
  final int bookingId;
  const TicketEditScreen({super.key, required this.bookingId});

  @override
  State<TicketEditScreen> createState() => _TicketEditScreenState();
}

class _TicketEditScreenState extends State<TicketEditScreen> {
  bool loading = true, saving = false;
  String? error;
  Map<String, dynamic>? form, ticket;

  DateTime? date;
  int makkah = 0, madinah = 0, persons = 1, rooms = 1;
  bool hasMakkah = false, hasMadinah = false, privateRoom = false;
  String payment = 'later';
  final totalCtrl = TextEditingController();
  final paidCtrl = TextEditingController();
  final noteCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    totalCtrl.dispose();
    paidCtrl.dispose();
    noteCtrl.dispose();
    super.dispose();
  }

  num _n(dynamic v) => v is num ? v : num.tryParse('$v') ?? 0;
  String _plain(num v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(2);

  Future<void> _load() async {
    setState(() { loading = true; error = null; });
    final res = await context.read<AppState>().fetchTicket(widget.bookingId);
    if (!mounted) return;
    if (res is String) {
      setState(() { loading = false; error = res; });
      return;
    }
    _fill(res as Map<String, dynamic>);
    setState(() => loading = false);
  }

  void _fill(Map<String, dynamic> res) {
    form = (res['form'] as Map).cast<String, dynamic>();
    ticket = (res['ticket'] as Map).cast<String, dynamic>();
    final f = form!;
    date = f['departure_date'] != null ? DateTime.tryParse('${f['departure_date']}') : null;
    hasMakkah = f['makkah_days'] != null;
    hasMadinah = f['madinah_days'] != null;
    makkah = _n(f['makkah_days']).toInt();
    madinah = _n(f['madinah_days']).toInt();
    persons = _n(f['persons_count']).toInt().clamp(1, 60);
    privateRoom = f['private_room'] == true;
    rooms = _n(f['private_rooms']).toInt().clamp(1, 60);
    payment = '${f['payment'] ?? 'later'}';
    totalCtrl.text = _plain(_n(f['total']));
    paidCtrl.text = _plain(_n(f['amount_paid']));
    noteCtrl.clear();
  }

  int get _duration {
    final trip = (form?['trip'] as Map?) ?? const {};
    final tm = _n(trip['makkah_days']).toInt(), td = _n(trip['madinah_days']).toInt();
    var base = _n(trip['duration_days']).toInt();
    if (base <= 0) base = tm + td;
    var d = base;
    if (hasMakkah) d += makkah - tm;
    if (hasMadinah) d += madinah - td;
    return d < 1 ? 1 : d;
  }

  String _ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _save() async {
    final state = context.read<AppState>();
    final total = num.tryParse(totalCtrl.text.trim());
    if (total == null || total < 0) {
      setState(() => error = state.t('ticket_err_total'));
      return;
    }
    setState(() { saving = true; error = null; });
    final res = await state.updateTicket(widget.bookingId, {
      'departure_date': date == null ? null : _ymd(date!),
      'makkah_days': hasMakkah ? makkah : null,
      'madinah_days': hasMadinah ? madinah : null,
      'persons_count': persons,
      'private_room': privateRoom,
      'private_rooms': rooms,
      'total': total,
      'payment': payment,
      'amount_paid': payment == 'paid' ? total : (num.tryParse(paidCtrl.text.trim()) ?? 0),
      'note': noteCtrl.text.trim().isEmpty ? null : noteCtrl.text.trim(),
    });
    if (!mounted) return;
    setState(() => saving = false);
    if (res is String) {
      setState(() => error = res);
      return;
    }
    final m = res as Map<String, dynamic>;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${m['message'] ?? ''}')));
    Navigator.of(context).pop((m['changed'] ?? 0) != 0);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.watch<AppState>().t;
    final cur = '${form?['currency'] ?? ''}';
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: Text(ticket == null ? t('ticket_edit_title') : '${t('ticket_edit_title')} ${ticket!['ref']}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        actions: [
          if ((ticket?['url'] ?? '').toString().isNotEmpty)
            IconButton(
              tooltip: t('ticket_view'),
              icon: const Icon(Icons.confirmation_number_outlined),
              onPressed: () => launchUrl(Uri.parse('${ticket!['url']}'), mode: LaunchMode.externalApplication),
            ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : form == null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(error ?? '', textAlign: TextAlign.center)))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                  children: [
                    if (ticket != null)
                      Text('${(ticket!['applicant'] as Map?)?['name'] ?? ''} · ${(ticket!['trip'] as Map?)?['title'] ?? ''}',
                          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                          color: AppColors.accentLight, borderRadius: BorderRadius.circular(12)),
                      child: Text(t('ticket_edit_note'),
                          style: const TextStyle(fontSize: 13, color: AppColors.accent, height: 1.5)),
                    ),
                    if (form!['editable'] != true)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(t('ticket_cancelled'),
                            style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700)),
                      ),
                    _section(t('ticket_sec_dates'), [
                      _label(t('ticket_departure_date')),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), alignment: AlignmentDirectional.centerStart),
                        icon: const Icon(Icons.event, size: 18),
                        label: Text(date == null ? '—' : _ymd(date!), textDirection: TextDirection.ltr),
                        onPressed: () async {
                          final now = DateTime.now();
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: date ?? now,
                            firstDate: DateTime(now.year - 1),
                            lastDate: DateTime(now.year + 2),
                          );
                          if (picked != null) setState(() => date = picked);
                        },
                      ),
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(child: _stepper(t('ticket_makkah_days'), makkah, 0, 60, (v) => setState(() { makkah = v; hasMakkah = true; }))),
                        const SizedBox(width: 10),
                        Expanded(child: _stepper(t('ticket_madinah_days'), madinah, 0, 60, (v) => setState(() { madinah = v; hasMadinah = true; }))),
                      ]),
                      const SizedBox(height: 8),
                      Text(_returnText(t), style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                    ]),
                    _section(t('ticket_sec_people'), [
                      Row(children: [
                        Expanded(child: _stepper(t('ticket_persons'), persons, 1, 60, (v) => setState(() { persons = v; if (rooms > v) rooms = v; }))),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Opacity(
                            opacity: privateRoom ? 1 : 0.4,
                            child: IgnorePointer(
                              ignoring: !privateRoom,
                              child: _stepper(t('ticket_rooms'), rooms, 1, persons, (v) => setState(() => rooms = v)),
                            ),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 10),
                      Row(children: [
                        Expanded(child: _choice(t('ticket_room_shared'), !privateRoom, () => setState(() => privateRoom = false))),
                        const SizedBox(width: 8),
                        Expanded(child: _choice(t('ticket_room_private'), privateRoom, () => setState(() => privateRoom = true))),
                      ]),
                    ]),
                    _section(t('ticket_sec_money'), [
                      _label('${t('ticket_total')} ($cur)'),
                      TextField(
                        controller: totalCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        textDirection: TextDirection.ltr,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(helperText: '${t('ticket_was')} ${_plain(_n(form!['total']))} $cur'),
                      ),
                      const SizedBox(height: 12),
                      GridView.count(
                        crossAxisCount: 2,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: 3.6,
                        children: [
                          for (final k in const ['on_bus', 'deposit', 'paid', 'later'])
                            _choice(t('ticket_pay_$k'), payment == k, () => setState(() => payment = k)),
                        ],
                      ),
                      if (payment != 'paid') ...[
                        const SizedBox(height: 12),
                        _label('${t('ticket_paid')} ($cur)'),
                        TextField(
                          controller: paidCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          textDirection: TextDirection.ltr,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            helperText: _n(form!['online_paid']) > 0
                                ? '${t('ticket_online_paid')} ${_plain(_n(form!['online_paid']))} $cur'
                                : null,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(child: Text(t('ticket_remaining'), style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.accent))),
                        Text('${_plain(_remaining)} $cur', style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.accent)),
                      ]),
                    ]),
                    const SizedBox(height: 14),
                    _label(t('ticket_customer_note')),
                    TextField(controller: noteCtrl, maxLines: 2, maxLength: 500, decoration: InputDecoration(hintText: t('ticket_note_hint'))),
                    if (error != null)
                      Container(
                        margin: const EdgeInsets.only(top: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: AppColors.dangerLight, borderRadius: BorderRadius.circular(12)),
                        child: Text(error!, style: const TextStyle(color: AppColors.danger, fontSize: 13)),
                      ),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 52,
                      child: ElevatedButton(
                        onPressed: saving || form!['editable'] != true ? null : _save,
                        child: saving
                            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : Text(t('ticket_save'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
    );
  }

  num get _remaining {
    final total = num.tryParse(totalCtrl.text.trim()) ?? 0;
    final paid = payment == 'paid' ? total : (num.tryParse(paidCtrl.text.trim()) ?? 0);
    final r = total - paid;
    return r < 0 ? 0 : r;
  }

  String _returnText(String Function(String) t) {
    var s = '${t('ticket_duration')}: $_duration';
    if (date != null) {
      final r = date!.add(Duration(days: _duration - 1));
      s += ' — ${t('ticket_return_auto')}: ${_ymd(r)}';
    }
    return s;
  }

  Widget _section(String title, List<Widget> children) => Container(
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          ...children,
        ]),
      );

  Widget _label(String s) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(s, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
      );

  Widget _stepper(String label, int value, int min, int max, ValueChanged<int> onChanged) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _label(label),
          Container(
            height: 46,
            decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              IconButton(
                tooltip: '+',
                icon: const Icon(Icons.add, size: 18),
                onPressed: value < max ? () => onChanged(value + 1) : null,
              ),
              Expanded(child: Text('$value', textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
              IconButton(
                tooltip: '−',
                icon: const Icon(Icons.remove, size: 18),
                onPressed: value > min ? () => onChanged(value - 1) : null,
              ),
            ]),
          ),
        ],
      );

  Widget _choice(String label, bool selected, VoidCallback onTap) => Material(
        color: selected ? AppColors.primary : AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: selected ? AppColors.primary : AppColors.border, width: selected ? 2 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            height: 44,
            alignment: Alignment.center,
            child: Text(label,
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: selected ? Colors.white : AppColors.text)),
          ),
        ),
      );
}
