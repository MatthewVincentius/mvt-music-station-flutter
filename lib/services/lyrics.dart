import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit.dart';
import 'package:http/http.dart' as http;
import 'package:kuroshiro/kuroshiro.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:whisper_flutter_new/whisper_flutter_new.dart';
import '../models/track.dart';
import 'db_service.dart';
import 'offline.dart';

class Cue {
  final String text;
  String latin;
  int? ms;
  Cue(this.text,this.ms,[String? reading]): latin=reading??text;
  List<Object?> json()=>[text,ms,latin];
}

List<Cue> parseLyrics(String input){
  final stamp=RegExp(r'\[(\d+):(\d{2}(?:[.:]\d+)?)\]');
  final result=<Cue>[];
  for(final row in input.split('\n')){
    final text=row.replaceAll(stamp,'').trim();
    final matches=stamp.allMatches(row);
    if(matches.isEmpty && text.isNotEmpty) result.add(Cue(text,null));
    for(final m in matches){
      result.add(Cue(text,(60000*int.parse(m[1]!))+(1000*double.parse(m[2]!.replaceAll(':','.'))).round()));
    }
  }
  if(result.every((c)=>c.ms!=null)) result.sort((a,b)=>a.ms!.compareTo(b.ms!));
  return result;
}

List<Cue> edited(List<Cue> old,String input,bool original){
  final rows=input.split('\n');
  if(rows.length!=old.length) return parseLyrics(input);
  return List.generate(rows.length,(i){
    final c=old[i];
    if(original) return Cue(rows[i],c.ms,rows[i]==c.text?c.latin:null);
    return Cue(c.text,c.ms,rows[i]);
  });
}

Future<List<Cue>> readings(List<Cue> lines) async {
  final jp=RegExp(r'[\u3040-\u30ff]');
  if(!lines.any((x)=>jp.hasMatch(x.text))) return lines;
  final k=Kuroshiro();
  await k.init();
  for(final c in lines){
    if(c.text!=c.latin || c.text.isEmpty) continue;
    try {
      c.latin=await k.convert(c.text,to:ConvertTo.romaji,mode:ConvertMode.spaced);
    } catch (_) { c.latin=c.text; }
  }
  return lines;
}

Future<void> storeLyrics(String key,List<Cue> lines) async{
  await (await DbService.db).insert('lyrics',{'id':key,'body':jsonEncode(lines.map((c)=>c.json()).toList())},conflictAlgorithm:ConflictAlgorithm.replace);
}

Future<List<Cue>> lyricsFor(TrackItem t) async{
  final rows=await (await DbService.db).query('lyrics',where:'id=?',whereArgs:[t.trackKey]);
  if(rows.isNotEmpty){
    final body=jsonDecode(rows.first['body'] as String) as List;
    return body.map((r)=>Cue(r[0],r[1],r[2])).toList();
  }
  final title=t.title.replaceAll(RegExp(r'\s*[\[(](official|lyrics?|mv|audio|music video).*?[\])]',caseSensitive:false),'').trim();
  final r=await http.get(Uri.https('lrclib.net','/api/get',{'artist_name':t.artist,'track_name':title.startsWith(t.artist+' - ')?title.substring(t.artist.length+3):title})).timeout(const Duration(seconds:12));
  if(r.statusCode!=200) return [];
  final json=jsonDecode(utf8.decode(r.bodyBytes));
  final raw=parseLyrics(json['syncedLyrics']??json['plainLyrics']??'');
  final lines=await Isolate.run(()=>readings(raw));
  if(lines.isNotEmpty) await storeLyrics(t.trackKey,lines);
  return lines;
}

String _key(String s)=>s.toLowerCase().replaceAll(RegExp(r'[^\p{Letter}\p{Number}]',unicode:true),'');
double overlap(String a,String b){
  Set<String> grams(String v)=>{for(int i=1;i<v.length;i++)v.substring(i-1,i+1)};
  final x=grams(_key(a)),y=grams(_key(b));
  if(min(x.length,y.length)<3) return 0;
  return 2*x.intersection(y).length/(x.length+y.length);
}

// Use ordered vocal matches. Only transfer a global offset with corroboration.
List<Cue> alignCues(List<Cue> base,List<Cue> heard){
  if(base.isEmpty) return heard;
  final hits=<int,int>{};
  int cursor=0;
  for(final seg in heard){
    double score=.53;
    int best=-1;
    for(int i=cursor;i<min(base.length,cursor+12);i++){
      final v=max(overlap(base[i].text,seg.text),overlap(base[i].latin,seg.latin));
      if(v>score){best=i;score=v;}
    }
    if(best>=0 && seg.ms!=null){hits[best]=seg.ms!;cursor=best+1;}
  }
  if(hits.length<2) throw StateError('no match');
  final shifts=[for(final e in hits.entries) if(base[e.key].ms!=null)e.value-base[e.key].ms!]..sort();
  final median=shifts.isEmpty?0:shifts[shifts.length~/2];
  final reliable=shifts.where((v)=>(v-median).abs()<1800).length>=2;
  if(!reliable && base.any((c)=>c.ms!=null)) throw StateError('inconsistent');
  return List.generate(base.length,(i){
    final c=base[i];
    return Cue(c.text,c.ms==null?hits[i]:max(0,c.ms!+median),c.latin);
  });
}

bool _running=false;
Future<List<Cue>> analyze(TrackItem t,List<Cue> base,bool Function() active) async{
  if(_running) throw StateError('busy');
  _running=true;
  Directory? tmp;
  try{
    final source=await Offline.find(t.trackKey);
    if(source==null) throw StateError('offline');
    tmp=await (await getTemporaryDirectory()).createTemp('mvt-');
    final wav=tmp.path+'/voice.wav';
    final whisper=Whisper(model:WhisperModel.tiny,downloadHost:'https://huggingface.co/ggerganov/whisper.cpp/resolve/main');
    final heard=<Cue>[];
    for(int start=0;active() && start<1800;start+=30){
      final job=await FFmpegKit.executeWithArguments(['-y','-ss','$start','-i',source.path,'-t','30','-vn','-ac','1','-ar','16000','-c:a','pcm_s16le',wav]);
      if((await job.getReturnCode())?.getValue()!=0) throw StateError('decode');
      if(!active() || await File(wav).length()<1000) break;
      final response=await whisper.transcribe(transcribeRequest:TranscribeRequest(audio:wav,threads:2));
      for(final seg in response.segments??<WhisperTranscribeSegment>[]){
        if(seg.text.trim().isNotEmpty) heard.add(Cue(seg.text.trim(),start*1000+seg.fromTs.inMilliseconds));
      }
      if(await File(wav).length()<959000) break;
    }
    if(!active() || heard.isEmpty) throw StateError('cancelled');
    final converted=await Isolate.run(()=>readings(heard));
    return alignCues(base,converted);
  } finally {
    _running=false;
    await tmp?.delete(recursive:true);
  }
}
