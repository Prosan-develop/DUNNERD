/// Domain constants: processing statuses, stages, languages, model options.
class AppConstants {
  static const appName = 'KIKSMA AI VIDEO STUDIO';
  static const appVersion = '1.0.0';

  /// Job statuses (mirror backend models.Job.status)
  static const statusWaiting = 'waiting';
  static const statusProcessing = 'processing';
  static const statusCompleted = 'completed';
  static const statusFailed = 'failed';
  static const statusCancelled = 'cancelled';

  /// Pipeline stages (backend job.stage values)
  static const stages = {
    'extracting_audio': 'Extracting Audio',
    'transcribing': 'Transcribing',
    'analyzing_story': 'Analyzing Story',
    'writing_recap': 'Writing Recap',
    'rescue': 'Auto Rescue',
    'translating': 'Translating',
    'generating_voice': 'Generating Voice',
    'synchronizing': 'Synchronizing',
    'rendering': 'Rendering',
    'completed': 'Completed',
  };

  static const supportedLanguages = {
    'auto': 'Auto Detect',
    'km': 'Khmer (Cambodia)',
    'en': 'English',
    'th': 'Thai',
    'vi': 'Vietnamese',
    'zh': 'Chinese',
    'ja': 'Japanese',
    'ko': 'Korean',
  };

  static const translators = {
    'gemini_high': 'Gemini High Quality',
    'gemini_fast': 'Gemini Fast',
    'custom': 'Custom AI Provider',
  };

  static const qualityModes = {
    'lite': 'Lite Mode',
    'standard': 'Standard Mode',
    'high': 'High Quality',
  };

  static const whisperModes = {
    'fast': 'Fast Mode',
    'accurate': 'Accurate Mode',
    'auto_rescue': 'Auto Rescue',
  };

  static const whisperDiagnostics = {
    'off': 'Off',
    'basic': 'Basic',
    'detailed': 'Detailed',
  };

  static const translationModes = {
    'direct': 'Direct Translation',
    'natural': 'Natural Translation',
    'condense': 'Condense Translation',
    'context': 'Context-Aware Translation',
    'recap': 'Story Recap',
  };

  static const ttsProviders = {
    'edge': 'Edge TTS (Free, real Khmer voices)',
    'google_cloud': 'Google Cloud TTS (needs key)',
  };

  static const voiceGenders = {
    'auto': 'Auto Detected Gender',
    'male': 'Male Voice',
    'female': 'Female Voice',
  };

  static const diarizationOptions = {
    'off': 'Off',
    'speaker_diarization': 'Speaker Diarization',
  };

  static const timingSyncModes = {
    'auto_match': 'Auto Match Original',
    'subtitle_duration': 'Match Subtitle Duration',
    'manual': 'Manual Synchronization',
  };

  static const recapFlowModes = {
    'recap_only': 'Recap Only',
    'full_dialogue': 'Full Dialogue',
    'mixed': 'Mixed Mode',
  };

  static const separateModes = {
    'cpu': 'CPU',
    'gpu': 'GPU (where supported)',
    'cloud': 'Cloud Processing',
  };

  static const speakingSpeeds = [0.75, 0.85, 1.0, 1.15, 1.25, 1.5];

  static const recapStyles = {
    'movie_summary': 'Movie Summary',
    'dramatic': 'Dramatic Storytelling',
    'professional': 'Professional Narration',
    'emotional': 'Emotional Storytelling',
    'documentary': 'Documentary Style',
  };

  static const recapLengths = {
    'short': 'Short Recap (~1 min)',
    'medium': 'Medium Recap (~3 min)',
    'long': 'Long Recap (~6 min)',
    'custom': 'Custom Duration',
  };

  static const resolutions = ['original', '480p', '720p', '1080p', '2k', '4k'];
  static const aspects = ['original', '16:9', '9:16', '1:1'];
  static const codecs = ['h264', 'h265'];
  static const encoders = {'cpu': 'CPU', 'hardware': 'Hardware / Auto-detect'};

  static const subtitleFormats = ['srt', 'vtt', 'ass', 'txt'];
}
