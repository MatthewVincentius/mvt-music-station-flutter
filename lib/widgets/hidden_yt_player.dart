import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../services/audio_service.dart';

class MvtVisiblePlayerPanel extends StatelessWidget {
  final Widget? child;
  final bool english;
  const MvtVisiblePlayerPanel({super.key, required this.child, required this.english});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: MvtAudioController.webViewReadyNotifier,
      builder: (context, ready, _) {
        final controller = MvtAudioController.instance;
        final ctrl = controller?.webViewController;
        return Column(
          children: [
            Expanded(child: child ?? const SizedBox.shrink()),
            if (ready && ctrl != null && controller != null)
              SafeArea(top: false, child: Material(
                color: const Color(0xff130c21),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  AnimatedBuilder(
                    animation: controller,
                    builder: (context, _) => Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(child: Text(english ? 'WEB video • foreground only' : 'Video WEB • hanya saat aplikasi terbuka',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 12))),
                        if (!controller.wantsPlayback)
                          TextButton(onPressed: controller.play,
                            child: Text(english ? 'Resume' : 'Lanjutkan')),
                      ],
                    ),
                  ),
                  SizedBox(height: 200, width: double.infinity,
                    child: WebViewWidget(key: ObjectKey(ctrl), controller: ctrl)),
                ]),
              )),
          ],
        );
      },
    );
  }
}
