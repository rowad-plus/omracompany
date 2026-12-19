// ticket-chat-20261219: business app glue for the WhatsApp-style booking chat.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../widgets/whatsapp_chat.dart';
import 'api_client.dart';

ChatBackend officeChatBackend(ApiClient api, int bookingId) => ChatBackend(
      load: (after) async => ((await api.get('/bookings/$bookingId/chat?after=$after')) as Map).cast<String, dynamic>(),
      send: (fields, {bytes, fileName}) async {
        final r = bytes == null
            ? await api.post('/bookings/$bookingId/chat', fields)
            : await api.postMultipart('/bookings/$bookingId/chat', fields, files: [MapEntry('file::${fileName ?? 'voice.m4a'}', bytes)]);
        return ((r as Map)['message'] as Map).cast<String, dynamic>();
      },
    );

Future<void> openOfficeChat(BuildContext context, int bookingId) {
  final api = context.read<AppState>().api;
  return Navigator.of(context).push(MaterialPageRoute(builder: (_) => WaChatScreen(backend: officeChatBackend(api, bookingId))));
}

Future<void> openOfficeChatList(BuildContext context) {
  final api = context.read<AppState>().api;
  return Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => WaChatListScreen(
      title: 'محادثات العملاء',
      emptyText: 'لا توجد محادثات بعد. لما يراسلك معتمر من التطبيق تظهر رسالته هنا، وتقدر تبدأ محادثة من تفاصيل أي حجز.',
      backend: ChatListBackend(load: () async => ((await api.get('/chats')) as Map).cast<String, dynamic>()),
      chatFor: (id) => officeChatBackend(api, id),
    ),
  ));
}

Future<int> fetchOfficeChatUnread(ApiClient api) async {
  try {
    final r = await api.get('/chats/unread');
    return ((r as Map)['unread_total'] as num?)?.toInt() ?? 0;
  } catch (_) {
    return 0;
  }
}

/// Header icon with the unread badge (green, WhatsApp-like); opens the chat list.
class OfficeChatButton extends StatefulWidget {
  const OfficeChatButton({super.key});
  @override
  State<OfficeChatButton> createState() => _OfficeChatButtonState();
}

class _OfficeChatButtonState extends State<OfficeChatButton> {
  int unread = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final n = await fetchOfficeChatUnread(context.read<AppState>().api);
    if (mounted) setState(() => unread = n);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(clipBehavior: Clip.none, children: [
      IconButton(
        tooltip: 'محادثات العملاء',
        icon: const Icon(Icons.chat_outlined),
        onPressed: () async {
          await openOfficeChatList(context);
          _load();
        },
      ),
      if (unread > 0)
        Positioned(
          top: 6,
          right: 6,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            constraints: const BoxConstraints(minWidth: 16),
            decoration: BoxDecoration(color: const Color(0xFF25D366), borderRadius: BorderRadius.circular(10)),
            child: Text(unread > 9 ? '9+' : '$unread', textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold)),
          ),
        ),
    ]);
  }
}
