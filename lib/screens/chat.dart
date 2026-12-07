import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import '../widgets/common.dart';

/// Chat list (work screen). Threads exist only for accepted requests —
/// the repository never creates one earlier.
class ChatListScreen extends ConsumerWidget {
  const ChatListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(authProvider);
    final threads = ref.watch(chatThreadsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Chats')),
      body: threads.when(
        loading: () => const Padding(
          padding: EdgeInsets.all(HaiderSpacing.s16),
          child: HaiderSkeletonList(),
        ),
        error: (_, __) => HaiderErrorState(
          message: 'Could not load chats.',
          onRetry: () => ref.refresh(chatThreadsProvider),
        ),
        data: (list) {
          if (list.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(HaiderSpacing.s24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('No chats yet', style: HaiderText.title),
                    const SizedBox(height: HaiderSpacing.s8),
                    Text(
                      'When someone accepts your request — or you accept theirs — a chat opens here.',
                      style: HaiderText.small.copyWith(
                        color: context.haider.inkMuted,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(HaiderSpacing.s16),
            itemCount: list.length,
            separatorBuilder: (_, __) =>
                const SizedBox(height: HaiderSpacing.s12),
            itemBuilder: (context, i) => _ChatRow(
              thread: list[i],
              meId: me!.id,
            ),
          );
        },
      ),
    );
  }
}

class _ChatRow extends ConsumerWidget {
  const _ChatRow({required this.thread, required this.meId});

  final ChatThread thread;
  final String meId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final otherId =
        thread.participantIds.firstWhere((id) => id != meId, orElse: () => meId);
    final repo = ref.watch(rideRepoProvider);
    return FutureBuilder<List<dynamic>>(
      future: Future.wait([
        repo.getUser(otherId),
        repo.getStatus(thread.rideStatusId),
      ]),
      builder: (context, snap) {
        final other = snap.data?[0] as AppUser?;
        final status = snap.data?[1] as RideStatus?;
        if (other == null || status == null) {
          return const SizedBox.shrink();
        }
        final last = thread.lastMessage;
        return HaiderListRow(
          title: other.name,
          subtitle: last == null
              ? '${status.originText} → ${status.destinationText}'
              : last.text,
          icon: Icons.chat_bubble_rounded,
          trailingText: last == null ? null : timeAgo(last.timestamp),
          onTap: () => Navigator.pushNamed(
            context,
            '/chat',
            arguments: thread.rideStatusId,
          ),
        );
      },
    );
  }
}

/// 1:1 chat (work screen). Only the two accepted parties can read or
/// write here — enforced in the repository and on the FastAPI server.
/// The other party's full phone number is shown here (and only here),
/// because both sides have accepted.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.rideStatusId});

  final String rideStatusId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _input = TextEditingController();
  String? _error;
  bool _sending = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _send(ChatThread thread) async {
    final me = ref.read(authProvider);
    if (me == null) return;
    final text = _input.text;
    setState(() {
      _error = null;
      _sending = true;
    });
    try {
      await ref.read(chatRepoProvider).sendMessage(
            threadId: thread.id,
            senderId: me.id,
            text: text,
          );
      _input.clear();
      bumpRefresh(ref);
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('StateError: ', ''));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(authProvider);
    final chatRepo = ref.watch(chatRepoProvider);
    ref.watch(refreshTickProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Chat')),
      body: me == null
          ? const Center(child: Text('Log in to chat.'))
          : FutureBuilder<ChatThread?>(
              future: chatRepo.threadForRide(widget.rideStatusId, me.id),
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.all(HaiderSpacing.s16),
                    child: HaiderSkeletonList(),
                  );
                }
                final thread = snap.data;
                if (thread == null) {
                  // Chat unlocks only after acceptance — never before.
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(HaiderSpacing.s24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Chat is locked',
                              style: HaiderText.title),
                          const SizedBox(height: HaiderSpacing.s8),
                          Text(
                            'Chat opens only after the poster accepts a request.',
                            style: HaiderText.small.copyWith(
                              color: context.haider.inkMuted,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  );
                }
                return _ChatBody(
                  thread: thread,
                  meId: me.id,
                  error: _error,
                  sending: _sending,
                  input: _input,
                  onSend: () => _send(thread),
                );
              },
            ),
    );
  }
}

class _ChatBody extends StatelessWidget {
  const _ChatBody({
    required this.thread,
    required this.meId,
    required this.error,
    required this.sending,
    required this.input,
    required this.onSend,
  });

  final ChatThread thread;
  final String meId;
  final String? error;
  final bool sending;
  final TextEditingController input;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return SafeArea(
      child: Column(
        children: [
          Expanded(
            child: thread.messages.isEmpty
                ? Center(
                    child: Text(
                      'Say hello — agree the exact pickup point and cost split here.',
                      style: HaiderText.small.copyWith(color: p.inkMuted),
                      textAlign: TextAlign.center,
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(HaiderSpacing.s16),
                    itemCount: thread.messages.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: HaiderSpacing.s8),
                    itemBuilder: (context, i) {
                      final m = thread.messages[i];
                      final mine = m.senderId == meId;
                      return Align(
                        alignment: mine
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          constraints: BoxConstraints(
                            maxWidth:
                                MediaQuery.of(context).size.width * 0.75,
                          ),
                          padding: const EdgeInsets.all(HaiderSpacing.s12),
                          decoration: BoxDecoration(
                            color: mine ? p.primarySoft : p.surface,
                            borderRadius: BorderRadius.circular(
                              HaiderRadius.r12,
                            ),
                            border: Border.all(color: p.border),
                          ),
                          // Plain text only — never rendered as HTML.
                          child: Text(m.text, style: HaiderText.body),
                        ),
                      );
                    },
                  ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: HaiderSpacing.s16,
              ),
              child: Text(
                error!,
                style: HaiderText.small.copyWith(
                  color: HaiderStatus.of(HaiderStatusKind.danger, p),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(HaiderSpacing.s16),
            child: Row(
              children: [
                Expanded(
                  child: HaiderTextField(
                    label: 'Message',
                    hint: 'Type a message',
                    controller: input,
                    onSubmitted: (_) => onSend(),
                  ),
                ),
                const SizedBox(width: HaiderSpacing.s8),
                IconButton(
                  icon: const Icon(Icons.send_rounded),
                  tooltip: 'Send',
                  onPressed: sending ? null : onSend,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
