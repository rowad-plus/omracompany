// ticket-chat-20261219: «نسيت كلمة المرور» — WhatsApp code to the account's phone, then a new password.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/api_client.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';

class ForgotPasswordScreen extends StatefulWidget {
  final String initialPhone;
  const ForgotPasswordScreen({super.key, this.initialPhone = ''});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late final phone = TextEditingController(text: widget.initialPhone);
  final code = TextEditingController();
  final pass = TextEditingController();
  final pass2 = TextEditingController();
  bool sent = false, busy = false, obscure = true;
  String? info, error;
  int wait = 0;
  Timer? timer;

  @override
  void dispose() {
    timer?.cancel();
    for (final c in [phone, code, pass, pass2]) {
      c.dispose();
    }
    super.dispose();
  }

  void _countdown(int s) {
    timer?.cancel();
    setState(() => wait = s);
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => wait = wait > 0 ? wait - 1 : 0);
      if (wait == 0) t.cancel();
    });
  }

  Future<void> _send() async {
    if (phone.text.trim().length < 9) {
      setState(() => error = 'اكتب رقم الجوال المسجّل في حساب المكتب.');
      return;
    }
    setState(() { busy = true; error = null; });
    try {
      final r = (await context.read<AppState>().api.post('/password/forgot', {'phone': phone.text.trim()})) as Map;
      setState(() { sent = true; info = '${r['message'] ?? ''}'; });
      _countdown((r['resend_seconds_left'] as num?)?.toInt() ?? 60);
    } on ApiException catch (e) {
      setState(() => error = e.message);
    } catch (_) {
      setState(() => error = 'تعذّر الاتصال، حاول مجددًا.');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _reset() async {
    if (code.text.trim().isEmpty) return setState(() => error = 'اكتب رمز التحقق اللي وصلك على الواتساب.');
    if (pass.text.length < 8) return setState(() => error = 'كلمة المرور لازم تكون 8 أحرف على الأقل.');
    if (pass.text != pass2.text) return setState(() => error = 'كلمتا المرور غير متطابقتين.');
    setState(() { busy = true; error = null; });
    try {
      final r = (await context.read<AppState>().api.post('/password/reset', {
        'phone': phone.text.trim(), 'code': code.text.trim(), 'password': pass.text,
      })) as Map;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${r['message'] ?? 'تم تغيير كلمة المرور'}')));
      Navigator.of(context).pop(pass.text);
      return;
    } on ApiException catch (e) {
      setState(() => error = e.message);
    } catch (_) {
      setState(() => error = 'تعذّر الاتصال، حاول مجددًا.');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('نسيت كلمة المرور')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Icon(Icons.lock_reset, size: 56, color: AppColors.primary),
        const SizedBox(height: 10),
        Text(
          sent ? 'اكتب الرمز اللي وصلك على الواتساب، وبعدها كلمة المرور الجديدة.' : 'اكتب رقم الجوال المسجّل في حساب المكتب، ونرسل لك رمز تحقق على الواتساب.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 14.5),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: phone,
          enabled: !sent,
          keyboardType: TextInputType.phone,
          textDirection: TextDirection.ltr,
          decoration: const InputDecoration(labelText: 'رقم الجوال', hintText: '05xxxxxxxx', prefixIcon: Icon(Icons.phone_iphone)),
        ),
        if (sent) ...[
          const SizedBox(height: 14),
          TextField(
            controller: code,
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            maxLength: 6,
            decoration: const InputDecoration(labelText: 'رمز التحقق', prefixIcon: Icon(Icons.sms_outlined), counterText: ''),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: pass,
            obscureText: obscure,
            decoration: InputDecoration(
              labelText: 'كلمة المرور الجديدة',
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                icon: Icon(obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20),
                onPressed: () => setState(() => obscure = !obscure),
              ),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: pass2,
            obscureText: obscure,
            decoration: const InputDecoration(labelText: 'تأكيد كلمة المرور', prefixIcon: Icon(Icons.lock_outline)),
          ),
        ],
        if (info != null && sent) ...[
          const SizedBox(height: 12),
          Text(info!, style: const TextStyle(color: AppColors.success, fontWeight: FontWeight.w600)),
        ],
        if (error != null) ...[
          const SizedBox(height: 12),
          Text(error!, style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600)),
        ],
        const SizedBox(height: 20),
        ElevatedButton(
          onPressed: busy ? null : (sent ? _reset : _send),
          child: busy
              ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(sent ? 'تغيير كلمة المرور' : 'إرسال الرمز على الواتساب'),
        ),
        if (sent)
          TextButton(
            onPressed: busy || wait > 0 ? null : _send,
            child: Text(wait > 0 ? 'إعادة الإرسال بعد $wait ث' : 'إعادة إرسال الرمز'),
          ),
      ]),
    );
  }
}
