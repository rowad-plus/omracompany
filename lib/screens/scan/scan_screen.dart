// ticket-chat-20261219: the office / bus supervisor scans the pilgrim's ticket QR → booking details,
// «تسجيل الركوب» (once only), «تسجيل الدفع عند الباص», chat and ticket edit.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../../services/api_client.dart';
import '../../services/chat_backend.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../dashboard/ticket_edit_screen.dart';

class ScanTicketScreen extends StatefulWidget {
  const ScanTicketScreen({super.key});

  @override
  State<ScanTicketScreen> createState() => _ScanTicketScreenState();
}

class _ScanTicketScreenState extends State<ScanTicketScreen> {
  final MobileScannerController _ctrl = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode, BarcodeFormat.code128],
  );
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _lookup(String raw) async {
    if (_busy || raw.trim().isEmpty) return;
    setState(() { _busy = true; _error = null; });
    HapticFeedback.mediumImpact();
    try {
      await _ctrl.stop();
    } catch (_) {}
    try {
      final r = await context.read<AppState>().api.post('/scan', {'code': raw.trim()});
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ScanResultScreen(initial: (r as Map).cast<String, dynamic>())));
    } on ApiException catch (e) {
      HapticFeedback.heavyImpact();
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر الاتصال، تحقق من الإنترنت وحاول مجددًا.');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    try {
      await _ctrl.start();
    } catch (_) {}
  }

  Future<void> _manual() async {
    final c = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إدخال رقم الحجز'),
        content: TextField(
          controller: c,
          autofocus: true,
          textDirection: TextDirection.ltr,
          decoration: const InputDecoration(hintText: 'BK-07580 أو رمز التذكرة'),
          onSubmitted: (s) => Navigator.pop(ctx, s),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('بحث')),
        ],
      ),
    );
    if (v != null && v.trim().isNotEmpty) {
      var s = v.trim().toUpperCase();
      if (RegExp(r'^\d{1,7}$').hasMatch(s)) s = 'BK-$s';
      _lookup(s);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width * .72;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('مسح تذكرة المعتمر', style: TextStyle(color: Colors.white)),
        actions: [
          IconButton(icon: const Icon(Icons.flash_on), tooltip: 'الفلاش', onPressed: () => _ctrl.toggleTorch()),
          IconButton(icon: const Icon(Icons.cameraswitch_outlined), tooltip: 'تبديل الكاميرا', onPressed: () => _ctrl.switchCamera()),
        ],
      ),
      body: Stack(children: [
        MobileScanner(
          controller: _ctrl,
          onDetect: (cap) {
            final v = cap.barcodes.isEmpty ? null : cap.barcodes.first.rawValue;
            if (v != null) _lookup(v);
          },
          errorBuilder: (ctx, err) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                err.errorCode == MobileScannerErrorCode.permissionDenied
                    ? 'اسمح للتطبيق باستخدام الكاميرا من إعدادات الجوال لمسح التذاكر.'
                    : 'تعذّر تشغيل الكاميرا.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ),
        ),
        Center(
          child: Container(
            width: w, height: w,
            decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 3), borderRadius: BorderRadius.circular(22)),
          ),
        ),
        Positioned(
          left: 20, right: 20, bottom: 28,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (_busy) const Padding(padding: EdgeInsets.only(bottom: 12), child: CircularProgressIndicator(color: Colors.white)),
            if (_error != null)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.danger, borderRadius: BorderRadius.circular(12)),
                child: Row(children: [
                  const Icon(Icons.error_outline, color: Colors.white),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_error!, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
                ]),
              ),
            const Text('وجّه الكاميرا على رمز QR في تذكرة المعتمر', style: TextStyle(color: Colors.white, fontSize: 15)),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54), minimumSize: const Size.fromHeight(46)),
              onPressed: _manual,
              icon: const Icon(Icons.keyboard_outlined),
              label: const Text('إدخال رقم الحجز يدويًا'),
            ),
          ]),
        ),
      ]),
    );
  }
}

class ScanResultScreen extends StatefulWidget {
  final Map<String, dynamic> initial;
  const ScanResultScreen({super.key, required this.initial});

  @override
  State<ScanResultScreen> createState() => _ScanResultScreenState();
}

class _ScanResultScreenState extends State<ScanResultScreen> {
  late Map<String, dynamic> d = widget.initial;
  bool _busy = false;
  String? _flash; // last action message
  bool _flashOk = true;

  int get _id => (d['booking_id'] as num).toInt();
  Map<String, dynamic> get _t => ((d['ticket'] as Map?) ?? {}).cast<String, dynamic>();

  String _s(dynamic v) => v == null ? '' : '$v';

  Future<void> _refresh() async {
    try {
      final r = await context.read<AppState>().api.get('/bookings/$_id/scan');
      if (mounted) setState(() => d = (r as Map).cast<String, dynamic>());
    } catch (_) {}
  }

  Future<void> _board() async {
    setState(() => _busy = true);
    try {
      final r = (await context.read<AppState>().api.post('/bookings/$_id/board')) as Map;
      HapticFeedback.heavyImpact();
      if (!mounted) return;
      setState(() { d = r.cast<String, dynamic>(); _flash = '${r['message'] ?? 'تم تسجيل الركوب'}'; _flashOk = true; });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() { _flash = e.message; _flashOk = false; });
      _refresh();
    } catch (_) {
      if (mounted) setState(() { _flash = 'تعذّر الاتصال'; _flashOk = false; });
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _markPaid() async {
    final p = ((_t['payment'] as Map?) ?? {}).cast<String, dynamic>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تسجيل الدفع عند الباص'),
        content: Text('هل استلمت المبلغ المتبقي ${_s(p['remaining'])} ${_s(p['currency'])} من المعتمر؟\nسيتم تسجيل الحجز مدفوعًا بالكامل ومؤكدًا.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('نعم، استلمت')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final state = context.read<AppState>();
    final err = await state.markBookingPaid(_id);
    if (!mounted) return;
    setState(() { _flash = err ?? 'تم تسجيل الدفع وتأكيد الحجز ✓'; _flashOk = err == null; _busy = false; });
    await _refresh();
  }

  Widget _row(IconData icon, String label, String value) => value.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 19, color: AppColors.textSecondary),
            const SizedBox(width: 10),
            SizedBox(width: 92, child: Text(label, style: const TextStyle(color: AppColors.textSecondary))),
            Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        );

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = _t;
    final trip = ((t['trip'] as Map?) ?? {}).cast<String, dynamic>();
    final pay = ((t['payment'] as Map?) ?? {}).cast<String, dynamic>();
    final boarding = ((d['boarding'] as Map?) ?? {}).cast<String, dynamic>();
    final boarded = boarding['boarded'] == true;
    final blocked = d['blocked'] as String?;
    final remaining = (pay['remaining'] as num?)?.toDouble() ?? 0;
    final cur = _s(pay['currency']);

    final Color bannerColor = blocked != null ? AppColors.danger : boarded ? AppColors.accent : AppColors.success;
    final String bannerText = blocked ?? (boarded ? _s(boarding['label']) : 'تذكرة صالحة — لم يركب بعد');
    final IconData bannerIcon = blocked != null ? Icons.block : boarded ? Icons.how_to_reg : Icons.verified;

    return Scaffold(
      appBar: AppBar(title: Text(_s(t['ref']))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: bannerColor, borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            Icon(bannerIcon, color: Colors.white, size: 30),
            const SizedBox(width: 12),
            Expanded(child: Text(bannerText, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15.5))),
          ]),
        ),
        if (_flash != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: _flashOk ? AppColors.successLight : AppColors.dangerLight, borderRadius: BorderRadius.circular(12)),
            child: Text(_flash!, style: TextStyle(color: _flashOk ? AppColors.success : AppColors.danger, fontWeight: FontWeight.w600)),
          ),
        ],
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_s((t['applicant'] as Map?)?['name']), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(_s((t['status'] as Map?)?['label']), style: const TextStyle(color: AppColors.textSecondary)),
            const Divider(height: 22),
            _row(Icons.mosque_outlined, 'الرحلة', _s(trip['title'])),
            _row(Icons.event_outlined, 'الذهاب', [_s(trip['departure_label']), _s(trip['departure_times'])].where((e) => e.isNotEmpty).join(' · ')),
            _row(Icons.people_outline, 'الأفراد', _s(t['persons_text'])),
            _row(Icons.bed_outlined, 'الغرفة', _s((t['room'] as Map?)?['text'])),
            _row(Icons.directions_bus_outlined, 'الباص', _s(t['bus'])),
            _row(Icons.hotel_outlined, 'الفندق', _s(t['hotel'])),
          ]),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: remaining > 0 ? AppColors.accentLight : AppColors.successLight,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_s(pay['label']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
            if (remaining <= 0) ...[
              const SizedBox(height: 6),
              const Text('لا يوجد مبلغ متبقٍ', style: TextStyle(color: AppColors.success, fontWeight: FontWeight.w700)),
            ],
            if (remaining > 0) ...[
              const SizedBox(height: 6),
              Text('المتبقي عند الباص: ${_s(pay['remaining'])} $cur',
                  style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.accent, fontSize: 16)),
            ],
          ]),
        ),
        const SizedBox(height: 18),
        if (d['can_board'] == true)
          SizedBox(
            height: 54,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.success, foregroundColor: Colors.white),
              onPressed: _busy ? null : _board,
              icon: const Icon(Icons.how_to_reg),
              label: const Text('تسجيل الركوب', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
            ),
          ),
        if (d['can_mark_paid'] == true && state.permissions.contains('bookings.manage')) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 50,
            child: OutlinedButton.icon(
              onPressed: _busy ? null : _markPaid,
              icon: const Icon(Icons.payments_outlined),
              label: Text('تسجيل استلام ${_s(pay['remaining'])} $cur'),
            ),
          ),
        ],
        const SizedBox(height: 10),
        Row(children: [
          if (d['can_chat'] == true && (state.permissions.contains('bookings.view') || state.permissions.contains('bookings.manage')))
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46), foregroundColor: const Color(0xFF008069)),
                onPressed: () => openOfficeChat(context, _id),
                icon: const Icon(Icons.chat_outlined),
                label: const Text('محادثة'),
              ),
            ),
          if (state.permissions.contains('bookings.manage')) ...[
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                onPressed: () async {
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => TicketEditScreen(bookingId: _id)));
                  _refresh();
                },
                icon: const Icon(Icons.confirmation_number_outlined),
                label: const Text('التذكرة'),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 10),
        TextButton.icon(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('مسح تذكرة أخرى'),
        ),
      ]),
    );
  }
}
