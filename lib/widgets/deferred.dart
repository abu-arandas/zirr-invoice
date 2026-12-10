import 'dart:async';

import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

// Deferred pages (ARCHITECTURE.md, rule 11). On the web a library imported `deferred as` is left out of the first
// download and fetched the first time it is opened, so the sign-in page arrives sooner. Elsewhere it is already in
// the app and loads at once.

/// Shows [builder]'s page once [load] (a deferred library's `loadLibrary`) is done, and [placeholder] until then.
/// [name] marks the library as loaded for the rest of the session, so a page opened again appears at once.
class Deferred extends StatefulWidget {
  const Deferred({required this.name, required this.load, required this.builder, this.placeholder, super.key});

  final String name;
  final Future<void> Function() load;
  final WidgetBuilder builder;

  /// What shows while the page downloads: the page's skeleton, or a spinner.
  final Widget? placeholder;

  static final _loaded = <String>{};

  @override
  State<Deferred> createState() => _DeferredState();
}

class _DeferredState extends State<Deferred> {
  late bool _ready = Deferred._loaded.contains(widget.name);
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (!_ready) unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      await widget.load();
      Deferred._loaded.add(widget.name);
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      // Offline, or a new version replaced the files: the person can try again.
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return widget.builder(context);
    if (_failed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off, size: 40, color: Theme.of(context).colorScheme.outline),
              const SizedBox(height: 12),
              Text('This page did not load. Check the connection and try again.'.tr, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.tonal(onPressed: _load, child: Text('Try again'.tr)),
            ],
          ),
        ),
      );
    }
    return widget.placeholder ?? const Center(child: CircularProgressIndicator());
  }
}
