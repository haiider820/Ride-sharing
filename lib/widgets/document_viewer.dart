import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';

import '../providers.dart';
import 'user_photo.dart';
import 'pill.dart';

/// Open a private driver document (owner or admin only). The API returns
/// 403 to anyone else, so the token is attached to the image request.
Future<void> openDocument(
  BuildContext context, {
  required String path,
  required String title,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => DocumentViewerScreen(path: path, title: title),
    ),
  );
}

class DocumentViewerScreen extends ConsumerStatefulWidget {
  const DocumentViewerScreen({
    super.key,
    required this.path,
    required this.title,
  });

  final String path;
  final String title;

  @override
  ConsumerState<DocumentViewerScreen> createState() =>
      _DocumentViewerScreenState();
}

class _DocumentViewerScreenState extends ConsumerState<DocumentViewerScreen> {
  late Future<Uint8List?> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<Uint8List?> _load() async {
    final token = await ref.read(sessionStoreProvider).readAccessToken();
    return loadUserDocument(widget.path, token: token);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(widget.title),
        backgroundColor: p.surface,
        actions: [
          IconButton(
            tooltip: 'Retry',
            icon: const Icon(CupertinoIcons.arrow_clockwise),
            onPressed: () => setState(() => _future = _load()),
          ),
        ],
      ),
      body: FutureBuilder<Uint8List?>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final bytes = snap.data;
          if (bytes == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(HaiderSpacing.s24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      CupertinoIcons.lock,
                      size: 42,
                      color: Colors.white70,
                    ),
                    const SizedBox(height: HaiderSpacing.s12),
                    const Text(
                      'This document could not be opened.',
                      style: TextStyle(color: Colors.white),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: HaiderSpacing.s8),
                    Text(
                      'Only the driver and an admin can view it.',
                      style: const TextStyle(color: Colors.white70),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: HaiderSpacing.s16),
                    Pill.secondary(
                      label: 'Try again',
                      icon: CupertinoIcons.arrow_clockwise,
                      expand: false,
                      onPressed: () =>
                          setState(() => _future = _load()),
                    ),
                  ],
                ),
              ),
            );
          }
          return InteractiveViewer(
            minScale: 1,
            maxScale: 5,
            child: Center(
              child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                gaplessPlayback: true,
              ),
            ),
          );
        },
      ),
    );
  }
}
