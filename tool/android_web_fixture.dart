import 'dart:convert';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../lib/services/audio_service.dart';
import '../lib/services/media_handler.dart';
import '../lib/widgets/hidden_yt_player.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final handler = await AudioService.init(
    builder: () => MvtAudioHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.mvt.musicstation.audio.qa',
      androidNotificationChannelName: 'MVT WebView QA',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
      androidNotificationIcon: 'mipmap/ic_launcher',
    ),
  );
  MvtAudioController.mediaHandler = handler;
  final player = MvtAudioController();
  handler.attach(player);
  final bytes = await rootBundle.load('assets/qa/continuity.mp3');
  final source = 'data:audio/mpeg;base64,${base64Encode(bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes))}';
  runApp(FixtureApp(player, source));
}

class FixtureApp extends StatefulWidget {
  final MvtAudioController player;
  final String source;
  const FixtureApp(this.player, this.source, {super.key});
  @override
  State<FixtureApp> createState() => _FixtureState();
}

class _FixtureState extends State<FixtureApp> with WidgetsBindingObserver {
  bool visible = true;
  int last = -1;
  MvtAudioController get player => widget.player;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    player.addListener(update);
  }

  @override
  void dispose() {
    player.removeListener(update);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  String get state => '${player.engineLabel} pos=${player.position.inMilliseconds} '
      'playing=${player.isPlaying} requested=${player.wantsPlayback} '
      'loading=${player.isLoading} error=${player.errorMessage}';
  void update() {
    final sec = player.position.inSeconds;
    if (last != sec) {
      last = sec;
      debugPrint('MVT_WEB_QA $state');
    }
    if (mounted && visible) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState value) {
    visible = value == AppLifecycleState.resumed;
    debugPrint('MVT_WEB_QA lifecycle=$value $state');
    if (visible && mounted) setState(() {});
  }

  String html() => '''
<html><head><meta name="viewport" content="width=device-width,initial-scale=1">
<style>html,body{margin:0;width:1px;height:1px;overflow:hidden;background:transparent;}</style></head>
<body><audio id="audio" preload="auto" src="${widget.source}"></audio>
<script>
const a=document.getElementById('audio');
let want=true, ready=false;
function send(o){MvtBridge.postMessage(JSON.stringify(o));}
a.addEventListener('canplay',()=>{if(!ready){ready=true;send({t:'ready'});}if(want)a.play().catch(()=>{});});
a.addEventListener('playing',()=>send({t:'state',s:1}));
a.addEventListener('waiting',()=>send({t:'state',s:3}));
a.addEventListener('pause',()=>{if(!a.ended)send({t:'state',s:2});});
a.addEventListener('ended',()=>{want=false;send({t:'state',s:0});});
a.addEventListener('error',()=>send({t:'error',code:1}));
a.addEventListener('timeupdate',()=>send({t:'time',c:a.currentTime,d:a.duration||0}));
window.mvtPlay=()=>{want=true;a.play().catch(()=>{});};
window.mvtPause=()=>{want=false;a.pause();};
window.mvtSeek=(sec)=>{a.currentTime=sec;};
window.mvtVol=(vol)=>{a.volume=vol;};
a.volume=0.3;
</script></body></html>
''';

  @override
  Widget build(BuildContext context) => MaterialApp(
    builder: (context,child) => MvtHiddenPlayerOverlay(child: child),
    home: Scaffold(
      appBar: AppBar(title: const Text('MVT WebView fixture QA ONLY')),
      body: Column(
        children: [
          Text(state),
          ElevatedButton(onPressed: () => player.playQaWebHtml(html()), child: const Text('Play synthetic WEB fixture')),
          ElevatedButton(onPressed: player.togglePlay, child: const Text('Toggle play/pause')),
          ElevatedButton(onPressed: player.stopAndClearAll, child: const Text('Stop')),
        ],
      ),
    ),
  );
}
