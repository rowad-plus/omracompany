import 'package:flutter/material.dart';
import '../data/dial_codes.dart';

/// 2026-12-04: searchable bottom sheet of every country (Arabic / English name or code).
Future<DialCountry?> showDialCountryPicker(BuildContext context, String? currentIso) async {
    final ar = Directionality.of(context) == TextDirection.rtl;
    return showModalBottomSheet<DialCountry>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) {
        var q = '';
        return StatefulBuilder(builder: (ctx, setS) {
          final qq = q.trim().toLowerCase().replaceAll('+', '');
          final list = qq.isEmpty
              ? kDialCountries
              : kDialCountries
                  .where((c) => c.ar.contains(qq) || c.en.toLowerCase().contains(qq) || c.dial.startsWith(qq))
                  .toList();
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.75,
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: TextField(
                    autofocus: false,
                    onChanged: (v) => setS(() => q = v),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: ar ? 'ابحث عن الدولة أو الرمز' : 'Search country or code',
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final c = list[i];
                      return ListTile(
                        dense: true,
                        leading: Text(c.flag, style: const TextStyle(fontSize: 22)),
                        title: Text(ar ? c.ar : c.en),
                        trailing: Text(c.plusDial,
                            textDirection: TextDirection.ltr,
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        selected: c.iso == currentIso,
                        onTap: () => Navigator.pop(ctx, c),
                      );
                    },
                  ),
                ),
              ]),
            ),
          );
        });
      },
    );
}

/// 2026-12-04: a form field that shows «🇸🇦 +966» and opens the full country list.
class DialCodeField extends StatelessWidget {
  final String value; // "+966"
  final String label;
  final ValueChanged<String> onChanged;
  const DialCodeField({super.key, required this.value, required this.label, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final cur = kDialCountries.firstWhere((c) => c.plusDial == value, orElse: () => kDialCountries.first);
    return InkWell(
      onTap: () async {
        final picked = await showDialCountryPicker(context, cur.iso);
        if (picked != null) onChanged(picked.plusDial);
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          suffixIcon: const Icon(Icons.arrow_drop_down),
        ),
        child: Text('${cur.flag} $value', textDirection: TextDirection.ltr, overflow: TextOverflow.visible),
      ),
    );
  }
}
