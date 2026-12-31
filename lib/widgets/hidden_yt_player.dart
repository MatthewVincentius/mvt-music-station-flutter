import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../services/audio_service.dart';

class MvtHiddenPlayerOverlay extends StatelessWidget {
  final Widget? child;
  const MvtHiddenPlayerOverlay({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        if (child != null) child!,
        ValueListenableBuilder<bool>(
          valueListenable: MvtAudioController.webViewReadyNotifier,
          builder: (context, ready, _) {
            final ctrl = MvtAudioController.instance?.webViewController;
            if (!ready || ctrl == null) return const SizedBox.shrink();
            return Positioned(
              right: 0,
              bottom: 0,
              width: 1,
              height: 1,
              child: IgnorePointer(
                child: Opacity(
                  opacity: 0.01,
                  child: WebViewWidget(key: ObjectKey(ctrl), controller: ctrl),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
