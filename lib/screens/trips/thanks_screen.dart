import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../../services/api_client.dart';
import '../../services/media_prep.dart';
import '../../state/app_state.dart';
import '../../theme/trip_style.dart';

typedef _Map = Map<String, dynamic>;

/// «عزز وجودك» (2026-12-27): the office publishes thanks from its pilgrims (screenshots, photos, a video).
/// They appear in لقطات under the office's name, under all its trips, and رفيق shows them.
class ThanksScreen extends StatefulWidget {
  const ThanksScreen({super.key});

  @override
  State<ThanksScreen> createState() => ThanksScreenState();
}

class ThanksScreenState extends State<ThanksScreen> {
  final _picker = ImagePicker();
  final _text = TextEditingController();
  final List<XFile> picked = [];
  List<Map<String, dynamic>> items = [];
  bool loading = true, sending = false;
  String? loadError, error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _take(dynamic r) => items = [for (final x in (r as Map)['items'] as List<dynamic>) _Map.from(x as Map)];

  Future<void> _load() async {
    setState(() {
      loading = items.isEmpty;
      loadError = null;
    });
    try {
      final r = await context.read<AppState>().api.get('/thanks');
      if (mounted) setState(() => _take(r));
    } catch (_) {
      if (mounted) setState(() => loadError = 'تعذر تحميل الصفحة. تأكد من الإنترنت ثم حاول مرة ثانية.');
    }
    if (mounted) setState(() => loading = false);
  }

  void add(List<XFile> files) => setState(() {
        error = picked.length + files.length > 10 ? 'أضف 10 ملفات كحد أقصى في المرة الواحدة.' : null;
        picked.addAll(files.take(10 - picked.length));
      });

  Future<void> _photos() async {
    try {
      final f = await _picker.pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 80);
      if (f.isNotEmpty && mounted) add(f);
    } catch (_) {
      if (mounted) setState(() => error = 'لم تفتح الصور. اسمح للتطبيق بالوصول إلى الصور من إعدادات الجوال.');
    }
  }

  Future<void> _video() async {
    try {
      final v = await _picker.pickVideo(source: ImageSource.gallery);
      if (v == null || !mounted) return;
      final ready = await prepareVideo(context, v, 'جاري تجهيز الفيديو');
      if (!mounted) return;
      ready == null ? setState(() => error = 'الفيديو كبير جدًا. اختر فيديو أقصر.') : add([ready]);
    } catch (_) {
      if (mounted) setState(() => error = 'لم يفتح الفيديو. اختر فيديو آخر.');
    }
  }

  Future<void> _publish() async {
    if (picked.isEmpty) return setState(() => error = 'أضف صورة أو فيديو أولًا.');
    setState(() {
      sending = true;
      error = null;
    });
    final bar = ScaffoldMessenger.of(context);
    try {
      final api = context.read<AppState>().api;
      final files = [for (var i = 0; i < picked.length; i++) MapEntry('media[]::${uploadName(picked[i], i)}', (await picked[i].readAsBytes()) as List<int>)];
      final r = await api.postMultipart('/thanks', {if (_text.text.trim().isNotEmpty) 'text': _text.text.trim()}, files: files);
      if (!mounted) return;
      setState(() {
        _take(r);
        picked.clear();
        _text.clear();
      });
      bar.showSnackBar(const SnackBar(content: Text('تم النشر في لقطات وتحت رحلاتك.', textDirection: TextDirection.rtl)));
    } on ApiException catch (x) {
      if (mounted) setState(() => error = x.message);
    } catch (_) {
      if (mounted) setState(() => error = 'لم يتم النشر. تأكد من الإنترنت ثم حاول مرة ثانية.');
    }
    if (mounted) setState(() => sending = false);
  }

  Future<void> _delete(_Map x) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف هذا الشكر؟'),
          content: const Text('سيُحذف من لقطات ومن تحت رحلاتك.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('حذف')),
          ],
        ),
      ),
    );
    if (yes != true || !mounted) return;
    final bar = ScaffoldMessenger.of(context);
    try {
      final r = await context.read<AppState>().api.delete('/thanks/${x['id']}');
      if (mounted) setState(() => _take(r));
    } catch (_) {
      bar.showSnackBar(const SnackBar(content: Text('لم يتم الحذف. حاول مرة ثانية.', textDirection: TextDirection.rtl)));
    }
  }

  Widget _card(List<Widget> kids) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: TripStyle.card,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: kids),
      );

  Widget _film(double size) => Container(width: size, height: size, color: TripStyle.ink, child: const Icon(Icons.play_circle_fill, color: Colors.white, size: 34));

  Widget _pickedTile(int i) => SizedBox(
        width: 84,
        height: 84,
        child: Stack(children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: isVideoFile(picked[i])
                  ? _film(84)
                  : FutureBuilder(
                      future: picked[i].readAsBytes(),
                      builder: (_, s) => s.hasData ? Image.memory(s.data!, fit: BoxFit.cover, cacheWidth: 250) : const ColoredBox(color: TripStyle.line)),
            ),
          ),
          if (!sending)
            PositionedDirectional(
              top: 0,
              end: 0,
              child: IconButton.filled(
                tooltip: 'إزالة',
                onPressed: () => setState(() => picked.removeAt(i)),
                style: IconButton.styleFrom(backgroundColor: Colors.black54, minimumSize: const Size(32, 32), padding: EdgeInsets.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                icon: const Icon(Icons.close, size: 17, color: Colors.white),
              ),
            ),
        ]),
      );

  Widget _published(_Map x) {
    final media = [for (final m in x['media'] as List<dynamic>) '$m'];
    return _card([
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: x['video'] == true || media.isEmpty
              ? _film(72)
              : Image.network(media.first,
                  width: 72, height: 72, fit: BoxFit.cover, cacheWidth: 220, errorBuilder: (_, __, ___) => const SizedBox(width: 72, height: 72, child: Icon(Icons.image_outlined))),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${x['text']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TripStyle.text(14.5, FontWeight.w600)),
            const SizedBox(height: 2),
            Text([if (media.length > 1) '${media.length} صور', '${x['time']}', if ((x['likes'] as num) > 0) '${x['likes']} إعجاب'].join(' · '),
                style: TripStyle.text(13, FontWeight.w400, TripStyle.grey)),
          ]),
        ),
        IconButton(tooltip: 'حذف', onPressed: () => _delete(x), icon: const Icon(Icons.delete_outline, color: TripStyle.grey)),
      ]),
    ]);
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
            title: Text('عزز وجودك', style: TripStyle.text(18, FontWeight.w700)),
            shape: const Border(bottom: BorderSide(color: TripStyle.line)),
          ),
          body: loading
              ? const Center(child: CircularProgressIndicator(color: TripStyle.gold))
              : loadError != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(loadError!, textAlign: TextAlign.center, style: TripStyle.text(15)),
                          const SizedBox(height: 14),
                          OutlinedButton(onPressed: _load, style: TripStyle.light, child: const Text('حاول مرة ثانية')),
                        ]),
                      ),
                    )
                  : ListView(padding: const EdgeInsets.all(16), children: [
                      _card([
                        Text('هل شكرك معتمر؟ انشر شكره', style: TripStyle.text(17, FontWeight.w700)),
                        Text('صورة رسالة شكر، أو فيديو معتمر يشكركم. تظهر باسم مكتبك في لقطات، وتحت كل رحلاتك، ويعرضها رفيق لمن يسأل عن مكتبك.',
                            style: TripStyle.text(13.5, FontWeight.w400, TripStyle.grey)),
                        const SizedBox(height: 12),
                        Row(children: [
                          Expanded(child: OutlinedButton.icon(onPressed: sending ? null : _photos, style: TripStyle.light, icon: const Icon(Icons.add_photo_alternate_outlined, size: 20), label: const Text('صور'))),
                          const SizedBox(width: 10),
                          Expanded(child: OutlinedButton.icon(onPressed: sending ? null : _video, style: TripStyle.light, icon: const Icon(Icons.videocam_outlined, size: 20), label: const Text('فيديو'))),
                        ]),
                        if (picked.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Wrap(spacing: 8, runSpacing: 8, children: [for (var i = 0; i < picked.length; i++) _pickedTile(i)]),
                        ],
                        const SizedBox(height: 12),
                        TextField(key: const Key('text'), controller: _text, enabled: !sending, maxLength: 500, minLines: 2, maxLines: 4, style: TripStyle.text(15), decoration: TripStyle.input('اكتب كلمة معها (اختياري)')),
                        Text('انشر بموافقة صاحب الشكر، وأخفِ رقم جواله من الصورة.', style: TripStyle.text(13, FontWeight.w400, TripStyle.grey)),
                        const SizedBox(height: 10),
                        if (error != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Semantics(liveRegion: true, child: Text(error!, textAlign: TextAlign.center, style: TripStyle.text(14, FontWeight.w600, TripStyle.warn))),
                          ),
                        FilledButton(
                          onPressed: sending ? null : _publish,
                          style: TripStyle.main,
                          child: sending ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)) : const Text('انشر'),
                        ),
                      ]),
                      if (items.isNotEmpty) ...[
                        Text('ما نشرته', style: TripStyle.text(16, FontWeight.w700)),
                        const SizedBox(height: 8),
                        for (final x in items) _published(x),
                      ],
                    ]),
        ),
      );
}
