import '../lib/services/playback_diagnostic_ring.dart';

void check(bool value,String message) {
  if (!value) throw StateError(message);
}
void main() {
  final ring = PlaybackDiagnosticRing(capacity:3);
  ring.add(PlaybackDiagEvent.state, {
    'engine':'NP','route':'nativeHttp','positionMs':2300,'playing':true,
    'title':'PRIVATE_SONG','url':'https://private.example','headers':'secret',
    'issue':'error with PRIVATE_TOKEN','network':'PRIVATE_SSID',
  });
  final encoded = ring.encode();
  check(encoded.contains('nativeHttp') && encoded.contains('2300'),'retains allowed diagnostics');
  check(!encoded.contains('PRIVATE') && !encoded.contains('secret') &&
      !encoded.contains('private.example'),'rejects private metadata and arbitrary strings');
  ring.add(PlaybackDiagEvent.heartbeat,{'positionMs':3000});
  ring.add(PlaybackDiagEvent.lifecycle,{'lifecycle':'paused'});
  ring.add(PlaybackDiagEvent.platform,{'serviceForeground':true,'sdk':35});
  check(ring.events.length==3 && ring.events.first['event']=='heartbeat','bounded ring');
  final restored=PlaybackDiagnosticRing(capacity:3)..restore(ring.encode());
  check(restored.encode()==ring.encode(),'restores exact filtered fields');
  restored.restore('[{"event":"failure","issue":"denied","cookie":"hidden"}]');
  check(restored.events.single['issue']=='denied' && !restored.encode().contains('cookie'),'restoration filters unknown fields');
  print('5 privacy and bounded diagnostics checks passed');
}
