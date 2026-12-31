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
  final safe = PlaybackDiagnosticRing(capacity:5);
  safe.add(PlaybackDiagEvent.nativeCandidateFailure,{
    'route':'nativeHttp','engine':'NP','candidateStage':'sourceSetup',
    'candidateElapsedMs':545,'issue':'network','authorizedNative':false,
    'url':'https://PRIVATE_URL','error':'PRIVATE_TOKEN',
  });
  check(safe.events.single['candidateElapsedMs']==545 &&
      safe.events.single['candidateStage']=='sourceSetup' &&
      safe.events.single['issue']=='network' &&
      !safe.encode().contains('PRIVATE'),'candidate diagnostic exposes only stage/class/time');
  safe.add(PlaybackDiagEvent.webProviderError,{'webErrorCode':153,'issue':'providerIdentity'});
  check(safe.events.last['webErrorCode']==153 &&
      safe.events.last['issue']=='providerIdentity','official provider identity error retained');
  safe.add(PlaybackDiagEvent.webProviderError,{'webErrorCode':123456,'issue':'unknown','raw':'secret'});
  check(!safe.events.last.containsKey('webErrorCode') &&
      !safe.events.last.containsKey('raw') && !safe.events.last.containsKey('issue'),
      'unknown provider codes and raw data removed');
  safe.add(PlaybackDiagEvent.webAutoplayBlocked,{'route':'web','requested':true});
  check(safe.events.last['event']=='webAutoplayBlocked','official scripted-play blocking event retained');
  safe.add(PlaybackDiagEvent.skipAccepted,{
    'skipDirection':'next','skipAutomatic':true,'selectionGeneration':8,'requested':true,'title':'PRIVATE_TRACK'});
  check(safe.events.last['skipDirection']=='next' &&
      safe.events.last['selectionGeneration']==8 && !safe.events.last.containsKey('title'),
      'skip generation/intent diagnostic excludes track metadata');
  safe.add(PlaybackDiagEvent.nativeCandidateReady,{
    'sourceSetupMs':4300,'firstSampleMs':3300,'candidateElapsedMs':7600,
    'authorizedNative':true,'url':'private'});
  check(safe.events.last['sourceSetupMs']==4300 &&
      safe.events.last['firstSampleMs']==3300 && !safe.events.last.containsKey('url'),
      'latency diagnostics retain only bounded numeric phases');
  print('11 privacy and bounded diagnostics checks passed');
}
