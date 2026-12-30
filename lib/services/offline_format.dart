String? offlineAudioExtension(String contentType) {
  final mime = contentType.split(';').first.trim().toLowerCase();
  return switch (mime) {
    'audio/mp4' || 'audio/x-m4a' || 'application/octet-stream' => 'm4a',
    'audio/mpeg' || 'audio/mp3' => 'mp3',
    'audio/webm' => 'webm',
    'audio/aac' || 'audio/aacp' => 'aac',
    'audio/wav' || 'audio/x-wav' => 'wav',
    'audio/ogg' || 'application/ogg' => 'ogg',
    'audio/opus' => 'opus',
    'audio/flac' || 'audio/x-flac' => 'flac',
    _ => null,
  };
}
