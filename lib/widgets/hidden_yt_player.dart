import 'dart:async';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../services/audio_service.dart';

/// A real, fixed visible video surface on the Playing route. Leaving this
/// tab, pushing a covering route, or backgrounding the app pauses WEB only.
/// Keep the controller attached so normal foreground resume retains time.
class MvtWebPlayerPanel extends StatefulWidget {
  const MvtWebPlayerPanel({super.key, required this.controller,
      required this.visible, required this.routeObserver, required this.english});
  final MvtAudioController controller;
  final bool visible;
  final RouteObserver<ModalRoute<dynamic>> routeObserver;
  final bool english;

  @override
  State<MvtWebPlayerPanel> createState() => _MvtWebPlayerPanelState();
}

class _MvtWebPlayerPanelState extends State<MvtWebPlayerPanel> with RouteAware {
  ModalRoute<dynamic>? _route;
  WebViewController? _renderedController;

  bool get _mayShow => mounted && widget.visible && (_route?.isCurrent ?? false);

  void _syncAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final show = _mayShow;
      if (show && widget.controller.webViewController == null) {
        unawaited(widget.controller.prepareWebPlayer());
      }
      final box = context.findRenderObject();
      final sized = box is RenderBox && box.hasSize &&
          box.size.width >= 200 && box.size.height >= 200;
      widget.controller.setWebSurfaceVisible(show && sized &&
          _renderedController != null &&
          identical(_renderedController,widget.controller.webViewController));
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _route) {
      widget.routeObserver.unsubscribe(this);
      _route = route;
      if (route != null) widget.routeObserver.subscribe(this, route);
    }
    _syncAfterFrame();
  }

  @override
  void didUpdateWidget(covariant MvtWebPlayerPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.visible) {
      // Avoid notifying the parent synchronously during its build.
      scheduleMicrotask(() {
        if (mounted && !widget.visible) widget.controller.setWebSurfaceVisible(false);
      });
    }
    _syncAfterFrame();
  }

  @override
  void didPushNext() => widget.controller.setWebSurfaceVisible(false);
  @override
  void didPopNext() => _syncAfterFrame();
  @override
  void didPush() => _syncAfterFrame();
  @override
  void didPop() => widget.controller.setWebSurfaceVisible(false);

  @override
  void dispose() {
    widget.routeObserver.unsubscribe(this);
    final controller = widget.controller;
    scheduleMicrotask(() => controller.setWebSurfaceVisible(false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: MvtAudioController.webViewReadyNotifier,
      builder: (context, ready, _) {
        final ctrl = widget.controller.webViewController;
        _renderedController = ready ? ctrl : null;
        _syncAfterFrame();
        return Material(
          color: const Color(0xff130c21),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: AnimatedBuilder(
                animation:widget.controller,
                builder:(context,_) => Text(widget.controller.webAutoplayBlocked
                  ? (widget.english ? 'Browser blocked scripted Play. Tap the red Play button in the video.'
                      : 'Browser menolak Play otomatis. Tekan tombol Play merah di video.')
                  : (widget.english
                      ? 'WEB: play directly in the video (app must stay open)'
                      : 'WEB: putar langsung di video (aplikasi harus terbuka)'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 12))),
            ),
            SizedBox(height: 200, width: double.infinity,
              child: ready && ctrl != null
                  ? WebViewWidget(key: ObjectKey(ctrl), controller: ctrl)
                  : const Center(child: CircularProgressIndicator())),
          ]),
        );
      },
    );
  }
}
