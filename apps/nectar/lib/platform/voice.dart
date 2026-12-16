import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:whisper_ggml/whisper_ggml.dart';

import '../state/app_state.dart';
import '../ui/theme.dart';

/// Voice works on the phone and the Mac, fully on the device: Whisper (the
/// "base" English model) turns speech into text without the internet.
bool get voiceSupported => Platform.isAndroid || Platform.isMacOS;

const modelName = 'ggml-base.en-q5_1.bin';
const _modelAsset = 'assets/models/$modelName';
const _modelUrl =
    'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$modelName';

Future<File> _modelFile() async {
  final dir = await getApplicationSupportDirectory();
  return File('${dir.path}/models/$modelName');
}

/// The model on disk, copied from the app on first use. Null if this build
/// doesn't carry it and it hasn't been downloaded.
Future<File?> voiceModel() async {
  final f = await _modelFile();
  if (await f.exists() && await f.length() > 1000000) return f;
  try {
    final data = await rootBundle.load(_modelAsset);
    await f.parent.create(recursive: true);
    await f.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      flush: true,
    );
    return f;
  } catch (_) {
    return null;
  }
}

/// One-time download for builds without the model (about 60 MB).
Future<File> downloadVoiceModel(void Function(double) progress) async {
  final f = await _modelFile();
  await f.parent.create(recursive: true);
  final tmp = File('${f.path}.part');
  final res = await http.Client().send(
    http.Request('GET', Uri.parse(_modelUrl)),
  );
  if (res.statusCode != 200) {
    throw HttpException('Download failed (${res.statusCode})');
  }
  final total = res.contentLength ?? 0;
  var got = 0;
  final sink = tmp.openWrite();
  await for (final chunk in res.stream) {
    sink.add(chunk);
    got += chunk.length;
    if (total > 0) progress(got / total);
  }
  await sink.close();
  await tmp.rename(f.path);
  return f;
}

/// Records until you tap Done (pauses don't stop it), shows the words as
/// they come, and returns the text, or null if cancelled.
Future<String?> listenForEntry(BuildContext context, AppState state) =>
    showModalBottomSheet<String>(
      context: context,
      isDismissible: true,
      showDragHandle: true,
      builder: (_) => _VoiceSheet(state: state),
    );

enum _Phase {
  preparing,
  needsModel,
  downloading,
  listening,
  finishing,
  problem,
}

class _VoiceSheet extends StatefulWidget {
  const _VoiceSheet({required this.state});
  final AppState state;

  @override
  State<_VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends State<_VoiceSheet> {
  final recorder = AudioRecorder();
  StreamSubscription<Amplitude>? levels;
  var phase = _Phase.preparing;
  var words = '';
  var problem = '';
  var level = 0.0;
  var downloaded = 0.0;
  Timer? limit;
  String? wavPath;
  File? model;

  /// Speech heard so far, and when the last loud moment was: a pause after
  /// speaking finishes on its own.
  var heardSpeech = false;
  DateTime? lastLoud;
  DateTime? startedAt;

  @override
  void initState() {
    super.initState();
    _start();
  }

  String get _prompt {
    final b = widget.state.book!;
    final names = [
      for (final a in b.accounts.where((a) => !a.archived)) a.name,
      for (final p in b.parties.where((p) => !p.archived)) p.name,
      ...b.entities,
    ].join(', ');
    final p =
        'Expense entries like "450 petrol on Octane", "food with Firu 114 hdfc rupay". Names: $names.';
    return p.length > 700 ? p.substring(0, 700) : p;
  }

  /// Records the whole sentence to a file, then Whisper reads it in one go
  /// when you stop. More reliable than reading it in pieces as you speak.
  Future<void> _start() async {
    setState(() {
      phase = _Phase.preparing;
      words = '';
      heardSpeech = false;
      lastLoud = null;
    });
    model = await voiceModel();
    if (model == null) {
      if (mounted) setState(() => phase = _Phase.needsModel);
      return;
    }
    if (!await recorder.hasPermission()) {
      return _fail(
        Platform.isMacOS
            ? 'Nectar needs the microphone. Allow it in System Settings → Privacy & Security → Microphone.'
            : 'Nectar needs the microphone. Allow it in Android Settings → Apps → Nectar → Permissions.',
      );
    }
    try {
      final dir = await getTemporaryDirectory();
      wavPath = '${dir.path}/nectar_voice.wav';
      await recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: 16000,
          numChannels: 1,
          autoGain: true,
          // Phone noise suppression can swallow quiet speech; Whisper
          // copes with background noise on its own.
          noiseSuppress: false,
        ),
        path: wavPath!,
      );
      startedAt = DateTime.now();
      levels = recorder
          .onAmplitudeChanged(const Duration(milliseconds: 100))
          .listen(_onLevel);
      if (mounted) setState(() => phase = _Phase.listening);
      limit = Timer(const Duration(seconds: 30), _done);
    } catch (e) {
      _fail('Voice couldn\'t start ($e). You can still type the entry.');
    }
  }

  void _onLevel(Amplitude a) {
    if (!mounted || phase != _Phase.listening) return;
    final now = DateTime.now();
    final l = ((a.current + 50) / 50).clamp(0.0, 1.0);
    // Louder than a quiet room counts as speech.
    if (a.current > -32) {
      heardSpeech = true;
      lastLoud = now;
    }
    setState(() => level = l);
    // Nothing at all for 8 seconds: stop and say so.
    if (!heardSpeech && now.difference(startedAt!).inSeconds >= 8) {
      _done();
      return;
    }
    // 1.5 seconds of quiet after speaking: done.
    if (heardSpeech &&
        lastLoud != null &&
        now.difference(lastLoud!).inMilliseconds > 1500 &&
        now.difference(startedAt!).inMilliseconds > 1500) {
      _done();
    }
  }

  void _fail(String why) {
    if (!mounted) return;
    setState(() {
      phase = _Phase.problem;
      problem = why;
    });
  }

  Future<void> _done() async {
    if (phase != _Phase.listening) return;
    setState(() => phase = _Phase.finishing);
    limit?.cancel();
    await levels?.cancel();
    final path = await recorder.stop() ?? wavPath;
    if (path == null || model == null) {
      return _fail('Nothing was recorded. Tap the mic and try again.');
    }
    String text;
    try {
      final r = await Whisper(model: WhisperModel.baseEn).transcribe(
        transcribeRequest: TranscribeRequest(
          audio: path,
          language: 'en',
          isNoTimestamps: true,
          initialPrompt: _prompt,
          suppressNonSpeechTokens: true,
          keepModelLoaded: true,
        ),
        modelPath: model!.path,
      );
      text = r.text.trim();
    } catch (e) {
      return _fail('Couldn\'t read that ($e). Try again, or type it.');
    }
    // Whisper writes these for silence.
    text = text
        .replaceAll(
          RegExp(
            r'\[(blank_audio|silence|music|noise)\]',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(
          RegExp(r'\((silence|music|noise)\)', caseSensitive: false),
          '',
        )
        .trim();
    if (!mounted) return;
    if (text.isEmpty) {
      return _fail(
        heardSpeech
            ? 'Heard you, but couldn\'t make out the words. Try again a bit closer to the phone.'
            : 'Didn\'t hear anything. Check the microphone isn\'t muted, then try again.',
      );
    }
    setState(() => words = _tidy(text));
    Navigator.of(context).pop(_tidy(text));
  }

  Future<void> _download() async {
    setState(() {
      phase = _Phase.downloading;
      downloaded = 0;
    });
    try {
      await downloadVoiceModel((p) {
        if (mounted) setState(() => downloaded = p);
      });
      await _start();
    } catch (e) {
      _fail('Download failed ($e). Check the internet and try again.');
    }
  }

  @override
  void dispose() {
    limit?.cancel();
    levels?.cancel();
    recorder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final listening = phase == _Phase.listening;
    final title = switch (phase) {
      _Phase.preparing => 'Getting ready…',
      _Phase.needsModel => 'Set up voice',
      _Phase.downloading => 'Downloading the voice model…',
      _Phase.listening => 'Listening… it stops when you pause.',
      _Phase.finishing => 'Writing it down…',
      _Phase.problem => 'Voice',
    };
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 20),
            if (phase == _Phase.needsModel) ...[
              const Text(
                'Voice runs on this device. It needs a one-time download of '
                'about 60 MB; after that it works without the internet.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: _download, child: const Text('Download')),
            ] else if (phase == _Phase.downloading)
              LinearProgressIndicator(
                value: downloaded == 0 ? null : downloaded,
              )
            else ...[
              AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: 76 + (listening ? level * 24 : 0),
                height: 76 + (listening ? level * 24 : 0),
                decoration: BoxDecoration(
                  color: listening ? NColors.accent : NColors.muted,
                  shape: BoxShape.circle,
                ),
                child: IconButton(
                  key: const Key('voiceButton'),
                  tooltip: listening ? 'Done' : 'Listen again',
                  onPressed: switch (phase) {
                    _Phase.listening => _done,
                    _Phase.problem => _start,
                    _ => null,
                  },
                  icon: Icon(
                    listening ? Icons.check : Icons.mic,
                    color: NColors.onAccent,
                    size: 34,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                phase == _Phase.problem
                    ? problem
                    : phase == _Phase.finishing
                    ? 'Reading what you said…'
                    : words.isEmpty
                    ? 'Say it like "450 petrol on Octane"'
                    : '"$words"',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  color: phase == _Phase.problem
                      ? NColors.warn
                      : (words.isEmpty ? NColors.muted : NColors.ink),
                ),
              ),
              if (listening) ...[
                const SizedBox(height: 16),
                FilledButton(onPressed: _done, child: const Text('Done')),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// Whisper writes "Rs. 450." and "two point five lakh": tidy that into what
/// quick entry reads best.
String _tidy(String s) {
  var t = s
      .replaceAll(RegExp(r'[.!?]+$'), '')
      .replaceAll(RegExp(r'\b(rs\.?|rupees?|inr)\s*', caseSensitive: false), '')
      .replaceAll('₹', '');
  // "1,50,000" → "150000"
  for (var prev = ''; prev != t;) {
    prev = t;
    t = t.replaceAllMapped(
      RegExp(r'(\d),(\d{2,3})\b'),
      (m) => '${m[1]}${m[2]}',
    );
  }
  return t.replaceAll(RegExp(r'\s+'), ' ').trim();
}
