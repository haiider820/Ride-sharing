import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import '../widgets/common.dart';
import '../widgets/ride_sos.dart';
import 'profile.dart';

/// Chat list (work screen). Threads exist only for accepted requests —
/// the repository never creates one earlier.
class ChatListScreen extends ConsumerWidget {
  const ChatListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(authProvider);
    final threads = ref.watch(chatThreadsProvider);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(title: const Text('Chats')),
        body: threads.when(
          skipLoadingOnReload: true,
          skipLoadingOnRefresh: true,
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
            final active = list.where((t) => !t.isHistory).toList();
            final history = list.where((t) => t.isHistory).toList();
            return Column(
              children: [
                const TabBar(
                  tabs: [
                    Tab(text: 'Active'),
                    Tab(text: 'History'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _ChatList(threads: active, meId: me!.id, history: false),
                      _ChatList(threads: history, meId: me.id, history: true),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ChatList extends StatelessWidget {
  const _ChatList({
    required this.threads,
    required this.meId,
    required this.history,
  });

  final List<ChatThread> threads;
  final String meId;
  final bool history;

  @override
  Widget build(BuildContext context) {
    if (threads.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(HaiderSpacing.s24),
          child: Text(
            history
                ? 'No past chats. Chats move here when their ride ends.'
                : 'No active chats.',
            style: HaiderText.small.copyWith(color: context.haider.inkMuted),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(HaiderSpacing.s16),
      itemCount: threads.length,
      separatorBuilder: (_, __) => const SizedBox(height: HaiderSpacing.s12),
      itemBuilder: (context, i) => _ChatRow(thread: threads[i], meId: meId),
    );
  }
}

class _ChatRow extends ConsumerWidget {
  const _ChatRow({required this.thread, required this.meId});

  final ChatThread thread;
  final String meId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final otherId = thread.participantIds.firstWhere(
      (id) => id != meId,
      orElse: () => meId,
    );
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
          icon: CupertinoIcons.bubble_left_fill,
          trailingText: thread.hasUnread || last == null
              ? null
              : timeAgo(last.timestamp),
          trailing: thread.hasUnread
              ? HaiderBadge(
                  label: '${thread.unreadCount} new',
                  kind: HaiderStatusKind.info,
                  icon: CupertinoIcons.bubble_left,
                )
              : null,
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

/// A message that is on screen but not yet confirmed by the server.
class _PendingMessage {
  _PendingMessage({required this.text, required this.senderId});

  final String text;
  final String senderId;
  bool failed = false;
}

/// The optimistic bubble: dimmed while sending, red with a retry when the
/// server refused it.
class _PendingBubble extends StatelessWidget {
  const _PendingBubble({required this.message, required this.onRetry});

  final _PendingMessage message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final failed = message.failed;
    return Align(
      alignment: Alignment.centerRight,
      child: GestureDetector(
        onTap: failed ? onRetry : null,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.75,
          ),
          padding: const EdgeInsets.all(HaiderSpacing.s12),
          decoration: BoxDecoration(
            color: failed
                ? HaiderStatus.of(HaiderStatusKind.danger, p)
                    .withValues(alpha: 0.16)
                : p.primarySoft,
            borderRadius: BorderRadius.circular(HaiderRadius.r12),
            border: Border.all(
              color: failed
                  ? HaiderStatus.of(HaiderStatusKind.danger, p)
                  : p.border,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message.text, style: HaiderText.body),
              const SizedBox(height: 2),
              Text(
                failed ? 'Failed to deliver · tap to retry' : 'Sending…',
                style: HaiderText.label.copyWith(
                  fontSize: 10,
                  color: failed
                      ? HaiderStatus.of(HaiderStatusKind.danger, p)
                      : p.inkMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 1:1 chat (work screen). Only the two accepted parties can read or
/// write here — enforced in the repository and on the API server.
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
  bool _markingRead = false;

  /// Messages shown the moment you hit send, before the server answers.
  final List<_PendingMessage> _pending = [];

  /// Opening or viewing the chat clears its unread badge.
  Future<void> _markRead(String threadId) async {
    final me = ref.read(authProvider);
    if (me == null) return;
    try {
      await ref.read(chatRepoProvider).markRead(threadId, me.id);
      bumpRefresh(ref);
    } catch (_) {
      // A read receipt is best effort; the chat still works.
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _send(ChatThread thread) async {
    final me = ref.read(authProvider);
    if (me == null) return;
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    await _deliver(thread, text, me.id);
  }

  /// Optimistic delivery: the bubble appears immediately, then either the
  /// server copy replaces it or it is marked as failed (tap to retry).
  Future<void> _deliver(ChatThread thread, String text, String senderId) async {
    final pending = _PendingMessage(text: text, senderId: senderId);
    setState(() {
      _error = null;
      _pending.add(pending);
    });
    try {
      await ref.read(chatRepoProvider).sendMessage(
            threadId: thread.id,
            senderId: senderId,
            text: text,
          );
      if (!mounted) return;
      setState(() => _pending.remove(pending));
      bumpRefresh(ref);
    } catch (e) {
      if (!mounted) return;
      setState(() => pending.failed = true);
    }
  }

  Future<void> _retry(ChatThread thread, _PendingMessage failed) async {
    final me = ref.read(authProvider);
    if (me == null) return;
    setState(() => _pending.remove(failed));
    await _deliver(thread, failed.text, me.id);
  }

  Future<void> _openLiveMap() async {
    try {
      final status = await ref
          .read(rideRepoProvider)
          .getStatus(widget.rideStatusId);
      if (!mounted || status == null) return;
      Navigator.pushNamed(
        context,
        '/map',
        arguments: (
          status.id,
          status.originText,
          status.destinationText,
          status.originLat,
          status.originLng,
          status.destinationLat,
          status.destinationLng,
        ),
      );
    } catch (_) {
      if (mounted) {
        HaiderToast.show(
          context,
          'Could not open the live map.',
          kind: HaiderStatusKind.danger,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(authProvider);
    if (me == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Chat')),
        body: const Center(child: Text('Log in to chat.')),
      );
    }
    final asyncThread = ref.watch(
      chatThreadForRideProvider(widget.rideStatusId),
    );
    // Cross-device messages arrive on the poll without a loading flash:
    // the thread provider swaps its data in once it has been fetched.
    ref.listen(badgeTickProvider, (_, __) {
      ref
          .read(chatThreadForRideProvider(widget.rideStatusId).notifier)
          .refreshQuietly();
    });
    final thread = asyncThread.valueOrNull;
    final waiting = asyncThread.isLoading && !asyncThread.hasValue;
    // While the chat is on screen, anything new is read immediately,
    // so the badge never disagrees with what the user can see.
    if (thread != null && thread.hasUnread && !_markingRead) {
      _markingRead = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await _markRead(thread.id);
        _markingRead = false;
      });
    }
    final otherId = thread?.participantIds.firstWhere(
      (id) => id != me.id,
      orElse: () => me.id,
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chat'),
        actions: [
          // Both parties share live positions on an active ride, so the
          // map is one tap away from the conversation.
          if (thread != null && !thread.isHistory)
            IconButton(
              icon: const Icon(CupertinoIcons.map),
              tooltip: 'Live map',
              onPressed: _openLiveMap,
            ),
          // Reach the other party's profile from here, so Report and
          // block are available mid-conversation.
          if (otherId != null && otherId != me.id)
            IconButton(
              icon: const Icon(CupertinoIcons.person_fill),
              tooltip: 'View profile',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ProfileScreen(userId: otherId),
                ),
              ),
            ),
        ],
      ),
      body: waiting
          ? const Padding(
              padding: EdgeInsets.all(HaiderSpacing.s16),
              child: HaiderSkeletonList(),
            )
          : thread == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(HaiderSpacing.s24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Chat is locked', style: HaiderText.title),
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
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    HaiderSpacing.s16,
                    HaiderSpacing.s8,
                    HaiderSpacing.s16,
                    0,
                  ),
                  child: RideSosBanner(rideStatusId: widget.rideStatusId),
                ),
                Expanded(
                  child: _ChatBody(
                    thread: thread,
                    meId: me.id,
                    error: _error,
                    pending: _pending,
                    input: _input,
                    readOnly: thread.isHistory,
                    onSend: () => _send(thread),
                    onRetry: (message) => _retry(thread, message),
                  ),
                ),
              ],
            ),
    );
  }
}

class _ChatBody extends StatelessWidget {
  const _ChatBody({
    required this.thread,
    required this.meId,
    required this.error,
    required this.pending,
    required this.input,
    required this.readOnly,
    required this.onSend,
    required this.onRetry,
  });

  final ChatThread thread;
  final String meId;
  final String? error;
  final List<_PendingMessage> pending;
  final TextEditingController input;
  final bool readOnly;
  final VoidCallback onSend;
  final ValueChanged<_PendingMessage> onRetry;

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
                    itemCount: thread.messages.length + pending.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: HaiderSpacing.s8),
                    itemBuilder: (context, i) {
                      if (i >= thread.messages.length) {
                        final waiting = pending[i - thread.messages.length];
                        return _PendingBubble(
                          message: waiting,
                          onRetry: () => onRetry(waiting),
                        );
                      }
                      final m = thread.messages[i];
                      final mine = m.senderId == meId;
                      return Align(
                        alignment: mine
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.of(context).size.width * 0.75,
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
          if (readOnly)
            Padding(
              padding: const EdgeInsets.all(HaiderSpacing.s16),
              child: Text(
                'This ride has ended. The chat is kept in history and is read-only.',
                style: HaiderText.small.copyWith(color: p.inkMuted),
                textAlign: TextAlign.center,
              ),
            )
          else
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
                    icon: const Icon(CupertinoIcons.paperplane_fill),
                    tooltip: 'Send',
                    onPressed: onSend,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
