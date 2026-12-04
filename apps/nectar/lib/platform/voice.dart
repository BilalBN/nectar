import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../state/app_state.dart';
import '../ui/theme.dart';

bool get voiceSupported => Platform.isAndroid || Platform.isIOS;

const voiceLanguages = {
  'en_IN': 'English (India)',
  'ml_IN': 'Malayalam',
  'hi_IN': 'Hindi',
};

/// Listens once and returns what was said, or null if cancelled.
/// Speech is turned into text by the phone's own recogniser, asked to work
/// offline; download the language in Android settings so it never has to
/// go online.
Future<String?> listenForEntry(BuildContext context, AppState state) =>
    showModalBottomSheet<String>(
      context: context,
      isDismissible: true,
      showDragHandle: true,
      builder: (_) => _VoiceSheet(state: state),
    );

class _VoiceSheet extends StatefulWidget {
  const _VoiceSheet({required this.state});
  final AppState state;

  @override
  State<_VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends State<_VoiceSheet> {
  final speech = SpeechToText();
  String words = '';
  String? problem;
  bool listening = false;
  double level = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final ok = await speech.initialize(
      onError: (e) => setState(() {
        listening = false;
        problem = switch (e.errorMsg) {
          'error_no_match' || 'error_speech_timeout' =>
            'Didn’t catch that. Tap the mic and try again.',
          'error_language_unavailable' || 'error_language_not_supported' => 'This language isn’t downloaded for offline speech. Android Settings → Google → Search, Assistant & Voice → Voice → Offline speech recognition.',
          'error_permission' || 'error_insufficient_permissions' => 'Nectar needs the microphone. Allow it in Android Settings → Apps → Nectar → Permissions.',
          _ => 'Voice stopped (${e.errorMsg}).',
        };
      }),
      onStatus: (s) {
        if (s == 'done' || s == 'notListening') {
          setState(() => listening = false);
        }
      },
    );
    if (!ok) {
      setState(
        () => problem = 'Voice isn’t available on this phone. You can still type the entry.',
      );
      return;
    }
    final b = widget.state.book!;
    setState(() {
      listening = true;
      problem = null;
      words = '';
    });
    await speech.listen(
      onResult: _onResult,
      onSoundLevelChange: (l) => setState(() => level = l),
      listenOptions: SpeechListenOptions(
        localeId: widget.state.voiceLocale,
        onDevice: true,
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.dictation,
        pauseFor: const Duration(seconds: 3),
        listenFor: const Duration(seconds: 30),
        // Your own names help the recogniser: accounts, people, categories.
        contextualPhrases: [
          for (final a in b.accounts) a.name,
          for (final p in b.parties) p.name,
          for (final c in b.categories) c.name,
          ...b.entities,
        ],
      ),
    );
  }

  void _onResult(SpeechRecognitionResult r) {
    setState(() => words = r.recognizedWords);
    if (r.finalResult && words.trim().isNotEmpty && mounted) {
      Navigator.of(context).pop(words);
    }
  }

  @override
  void dispose() {
    speech.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            listening ? 'Listening…' : (problem == null ? '' : 'Voice'),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            voiceLanguages[widget.state.voiceLocale] ??
                widget.state.voiceLocale,
            style: const TextStyle(fontSize: 12, color: NColors.muted),
          ),
          const SizedBox(height: 20),
          AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 72 + (listening ? level.clamp(0, 10) * 3 : 0),
            height: 72 + (listening ? level.clamp(0, 10) * 3 : 0),
            decoration: BoxDecoration(
              color: listening ? NColors.accent : NColors.muted,
              shape: BoxShape.circle,
            ),
            child: IconButton(
              tooltip: listening ? 'Stop' : 'Listen again',
              onPressed: () async {
                if (listening) {
                  await speech.stop();
                  if (words.trim().isNotEmpty && context.mounted) {
                    Navigator.of(context).pop(words);
                  }
                } else {
                  await _start();
                }
              },
              icon: Icon(
                listening ? Icons.stop : Icons.mic,
                color: Colors.white,
                size: 32,
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            words.isEmpty
                ? (problem ?? 'Say it like “450 petrol on Octane”')
                : '“$words”',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              color: problem != null && words.isEmpty
                  ? NColors.warn
                  : (words.isEmpty ? NColors.muted : NColors.ink),
            ),
          ),
        ],
      ),
    ),
  );
}
