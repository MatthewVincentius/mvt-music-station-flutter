import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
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
  final bytes = await rootBundle.load('assets/qa/continuity.wav');
  final tone = bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
  final source = 'data:audio/wav;base64,${base64Encode(tone)}';
  final server = await ToneServer.start(tone);
  runApp(FixtureApp(player, source, server));
}

class ToneServer {
  final HttpServer server;
  final Uint8List tone;
  int requests = 0;
  bool simulateBuffering = true;
  ToneServer(this.server, this.tone);
  static Future<ToneServer> start(Uint8List tone) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final fixture = ToneServer(server, tone);
    server.listen(fixture.serve);
    return fixture;
  }
  Uri get uri => Uri.parse('http://127.0.0.1:${server.port}/continuity.wav');
  Future<void> serve(HttpRequest request) async {
    final id = ++requests;
    final range = request.headers.value(HttpHeaders.rangeHeader);
    debugPrint('MVT_HTTP_QA request=$id method=${request.method} range=$range');
    final response = request.response;
    try {
      if (request.uri.path != '/continuity.wav') {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }
      var start = 0, end = tone.length - 1;
      if (range != null) {
        final match = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range);
        if (match != null) {
          start = int.parse(match.group(1)!);
          final stop = match.group(2)!;
          if (stop.isNotEmpty) {
            end = int.parse(stop).clamp(start, tone.length - 1);
          }
          if (start >= tone.length) {
            response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
            await response.close();
            return;
          }
          response.statusCode = HttpStatus.partialContent;
          response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/${tone.length}');
        }
      }
      response.headers.contentType = ContentType('audio', 'wav');
      response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      response.contentLength = end - start + 1;
      response.bufferOutput = false;
      if (request.method != 'HEAD') {
        if (simulateBuffering && start == 0) {
          // Initial source resolution stays below the real 4 s setAudioSource
          // timeout. Deliver a few seconds, then hold briefly to force rebuffer.
          await Future<void>.delayed(const Duration(milliseconds: 1200));
          final firstEnd = (start + 36000).clamp(start, end + 1);
          response.add(tone.sublist(start, firstEnd));
          await response.flush();
          debugPrint('MVT_HTTP_QA forced pause after ${firstEnd - start} bytes');
          await Future<void>.delayed(const Duration(seconds: 7));
          start = firstEnd;
        }
        while (start <= end) {
          final next = (start + 12000).clamp(start, end + 1);
          response.add(tone.sublist(start, next));
          await response.flush();
          start = next;
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      }
      await response.close();
      debugPrint('MVT_HTTP_QA completed request=$id');
    } catch (error) {
      debugPrint('MVT_HTTP_QA closed request=$id type=${error.runtimeType}');
    }
  }

}

class FixtureApp extends StatefulWidget {
  final MvtAudioController player;
  final String source;
  final ToneServer server;
  const FixtureApp(this.player, this.source, this.server, {super.key});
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
      appBar: AppBar(title: const Text('MVT Web + native HTTP QA ONLY')),
      body: Column(
        children: [
          Text(state),
          ElevatedButton(onPressed: () => player.playQaWebHtml(html()), child: const Text('Play synthetic WEB fixture')),
          ElevatedButton(onPressed: () { widget.server.simulateBuffering = true; player.playQaNativeUri(widget.server.uri); }, child: const Text('Play synthetic HTTP with buffering')),
          ElevatedButton(onPressed: () { widget.server.simulateBuffering = false; player.playQaNativeUri(widget.server.uri); }, child: const Text('Play synthetic HTTP without stall')),
          Text('HTTP requests: ${widget.server.requests}'),
          ElevatedButton(onPressed: player.togglePlay, child: const Text('Toggle play/pause')),
          ElevatedButton(onPressed: player.stopAndClearAll, child: const Text('Stop')),
        ],
      ),
    ),
  );
}
