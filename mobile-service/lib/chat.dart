import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'lodging_api.dart';
import 'session.dart';
import 'translations.dart';

class BookingChat extends StatefulWidget {
  final Session session;
  final int bookingId;
  final String title;
  const BookingChat(this.session, this.bookingId, this.title, {super.key});

  @override
  State<BookingChat> createState() => _BookingChatState();
}

class _BookingChatState extends State<BookingChat> {
  final draft = TextEditingController();
  final messages = <Json>[];
  WebSocket? socket;
  bool connecting = true;
  bool sending = false;

  @override
  void initState() {
    super.initState();
    connect();
  }

  Future<void> connect({bool retry = true}) async {
    setState(() => connecting = true);
    WebSocket? channel;
    try {
      channel = await widget.session.openChat(widget.bookingId);
      if (!mounted) return;
      await for (final frame in channel) {
        if (!mounted) return;
        final data = jsonDecode(frame as String) as Json;
        setState(() {
          if (data['saved'] == true) {
            draft.clear();
            sending = false;
            return;
          }
          if (connecting) messages.clear();
          messages.insertAll(
            0,
            (data['messages'] as List).cast<Json>().reversed,
          );
          connecting = false;
          socket = channel;
        });
      }
    } on Exception {
      // Keep the draft until the server confirms the transaction.
    } finally {
      channel?.close();
    }
    if (!mounted) return;
    final reconnect = retry && socket != null && widget.session.signedIn;
    setState(() {
      socket = null;
      sending = false;
      connecting = reconnect;
    });
    if (reconnect) {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (mounted) connect(retry: false);
    }
  }

  void send() {
    final text = draft.text.trim();
    if (text.isEmpty || sending || socket == null) return;
    setState(() => sending = true);
    socket!.add(text);
  }

  @override
  void dispose() {
    socket?.close();
    draft.dispose();
    super.dispose();
  }

  Widget bubble(Json message) {
    final mine = message['mine'] as bool;
    final colors = Theme.of(context).colorScheme;
    final time = DateTime.parse(message['sent_at']).toLocal();
    final date = MaterialLocalizations.of(context).formatShortDate(time);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * .78,
        ),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: mine ? colors.primaryContainer : colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            SelectableText(message['text']),
            const SizedBox(height: 4),
            Text(
              '$date · ${TimeOfDay.fromDateTime(time).format(context)}',
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.words;
    return Scaffold(
      appBar: AppBar(title: Text('${widget.title} · #${widget.bookingId}')),
      body: SafeArea(
        child: Column(
          children: [
            if (connecting) const LinearProgressIndicator(),
            Expanded(
              child: messages.isEmpty
                  ? Center(child: Text(socket == null ? '' : tr('chatEmpty')))
                  : ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.all(12),
                      itemCount: messages.length,
                      itemBuilder: (_, index) => bubble(messages[index]),
                    ),
            ),
            if (!connecting && socket == null)
              TextButton.icon(
                onPressed: connect,
                icon: const Icon(Icons.refresh),
                label: Text(tr('chatRetry')),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: draft,
                      readOnly: sending,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 2000,
                      decoration: InputDecoration(
                        border: const OutlineInputBorder(),
                        hintText: tr('chatHint'),
                        counterText: '',
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('chatSend'),
                    onPressed: sending || socket == null ? null : send,
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
