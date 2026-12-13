import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:speech_to_text/speech_to_text.dart';
import 'package:video_player/video_player.dart';

// API key build ke time GitHub secret se aati hai (--dart-define).
const String kApiKey = String.fromEnvironment('OPENAI_API_KEY');

const String kSystemPrompt =
    'Tum ek pyaara hara tota ho jo jungle mein rehta hai. '
    'Hamesha Hindi (Devanagari) mein jawab do, chhote jawab: 1 se 3 vaakya. '
    'Dostana aur mazedaar andaaz rakho, kabhi kabhi tote ki tarah bolo. '
    'Agar koi gaana gaane ko kahe to apne khud ke banaye 4 chhoti line ke bol gao '
    '(kisi film ya asli gaane ke bol bilkul nahi), har line nayi line mein. '
    'Emoji ya star (*) mat likho.';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const ParrotApp());
}

class ParrotApp extends StatelessWidget {
  const ParrotApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: ParrotPage(),
    );
  }
}

enum ParrotState { idle, listening, thinking, speaking }

class ParrotPage extends StatefulWidget {
  const ParrotPage({super.key});

  @override
  State<ParrotPage> createState() => _ParrotPageState();
}

class _ParrotPageState extends State<ParrotPage>
    with SingleTickerProviderStateMixin {
  late final VideoPlayerController _video;
  late final AnimationController _sparkle;
  final SpeechToText _stt = SpeechToText();
  final FlutterTts _tts = FlutterTts();

  final List<Map<String, String>> _history = [];
  ParrotState _state = ParrotState.idle;
  bool _videoReady = false;
  bool _sttReady = false;
  String _heard = '';
  String _caption = 'Mic dabao aur mujhse kuch bhi pucho!';

  @override
  void initState() {
    super.initState();
    _sparkle =
        AnimationController(vsync: this, duration: const Duration(seconds: 6))
          ..repeat();

    _video = VideoPlayerController.asset('assets/parrot.mp4')
      ..initialize().then((_) {
        _video.setLooping(true);
        _video.setVolume(0);
        setState(() => _videoReady = true);
      });

    _initTts();
  }

  Future<void> _initTts() async {
    await _tts.setLanguage('hi-IN');
    await _tts.setPitch(1.7); // tote jaisi patli awaaz
    await _tts.setSpeechRate(0.45);
    _tts.setCompletionHandler(() => _setState(ParrotState.idle));
    _tts.setCancelHandler(() => _setState(ParrotState.idle));
    _tts.setErrorHandler((_) => _setState(ParrotState.idle));
  }

  void _setState(ParrotState s) {
    if (!mounted) return;
    setState(() => _state = s);
    if (!_videoReady) return;
    if (s == ParrotState.idle) {
      _video.pause();
      _video.seekTo(Duration.zero);
    } else {
      _video.play();
    }
  }

  Future<void> _onMicTap() async {
    if (_state == ParrotState.speaking) {
      await _tts.stop();
      return;
    }
    if (_state == ParrotState.listening) {
      await _stt.stop();
      return;
    }
    if (_state == ParrotState.thinking) return;

    if (!_sttReady) {
      _sttReady = await _stt.initialize(
        onStatus: (s) {
          if ((s == 'done' || s == 'notListening') &&
              _state == ParrotState.listening &&
              _heard.trim().isEmpty) {
            _setState(ParrotState.idle);
            setState(() => _caption = 'Kuch sunai nahi diya, phir se try karo.');
          }
        },
        onError: (_) => _setState(ParrotState.idle),
      );
    }
    if (!_sttReady) {
      setState(() => _caption = 'Mic ki permission do (Settings mein).');
      return;
    }

    _heard = '';
    _setState(ParrotState.listening);
    setState(() => _caption = 'Boliye, main sun raha hoon...');
    await _stt.listen(
      localeId: 'hi_IN',
      listenFor: const Duration(seconds: 20),
      pauseFor: const Duration(seconds: 3),
      onResult: (r) {
        _heard = r.recognizedWords;
        setState(() => _caption = _heard);
        if (r.finalResult && _heard.trim().isNotEmpty) {
          _ask(_heard);
        }
      },
    );
  }

  Future<void> _ask(String question) async {
    _setState(ParrotState.thinking);
    setState(() => _caption = 'Soch raha hoon...');
    try {
      final answer = await _chat(question);
      setState(() => _caption = answer);
      _setState(ParrotState.speaking);
      await _tts.speak(answer);
    } catch (e) {
      _setState(ParrotState.idle);
      setState(() => _caption =
          'Oho! Jawab nahi mil paya. Internet ya API key check karo. ($e)');
    }
  }

  Future<String> _chat(String question) async {
    _history.add({'role': 'user', 'content': question});
    if (_history.length > 12) {
      _history.removeRange(0, _history.length - 12);
    }
    final res = await http.post(
      Uri.parse('https://api.openai.com/v1/chat/completions'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $kApiKey',
      },
      body: jsonEncode({
        'model': 'gpt-4o-mini',
        'messages': [
          {'role': 'system', 'content': kSystemPrompt},
          ..._history,
        ],
        'max_tokens': 300,
      }),
    );
    if (res.statusCode != 200) {
      throw Exception('Error ${res.statusCode}');
    }
    final data = jsonDecode(utf8.decode(res.bodyBytes));
    final answer = (data['choices'][0]['message']['content'] as String).trim();
    _history.add({'role': 'assistant', 'content': answer});
    return answer;
  }

  @override
  void dispose() {
    _sparkle.dispose();
    _video.dispose();
    _tts.stop();
    _stt.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = _state == ParrotState.speaking ||
        _state == ParrotState.listening;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Jungle + dancing parrot (video)
          if (_videoReady)
            FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: _video.value.size.width,
                height: _video.value.size.height,
                child: VideoPlayer(_video),
              ),
            )
          else
            const Center(child: CircularProgressIndicator()),

          // Jadui sparkles
          if (active)
            IgnorePointer(
              child: AnimatedBuilder(
                animation: _sparkle,
                builder: (_, __) => CustomPaint(
                  painter: SparklePainter(_sparkle.value),
                ),
              ),
            ),

          // Neeche text + mic button
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black.withOpacity(0.8)],
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 130),
                    child: SingleChildScrollView(
                      child: Text(
                        _caption,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 17, height: 1.4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  GestureDetector(
                    onTap: _onMicTap,
                    child: Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _state == ParrotState.listening
                            ? Colors.redAccent
                            : Colors.green,
                        boxShadow: const [
                          BoxShadow(color: Colors.black54, blurRadius: 10)
                        ],
                      ),
                      child: Icon(
                        _state == ParrotState.speaking
                            ? Icons.stop
                            : _state == ParrotState.thinking
                                ? Icons.hourglass_top
                                : Icons.mic,
                        color: Colors.white,
                        size: 36,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SparklePainter extends CustomPainter {
  final double t;
  SparklePainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (int i = 0; i < 45; i++) {
      final r = Random(i);
      final speed = 0.3 + r.nextDouble() * 0.7;
      final phase = (t * speed * 3 + r.nextDouble()) % 1.0;
      final x = size.width * (0.15 + 0.7 * r.nextDouble()) +
          sin(phase * 6.28 + i) * 22;
      final y = size.height * 0.78 - phase * size.height * 0.55;
      final alpha =
          ((1 - phase) * (0.4 + 0.6 * r.nextDouble())).clamp(0.0, 1.0).toDouble();
      paint.color = (i % 3 == 0 ? Colors.cyanAccent : Colors.amberAccent)
          .withOpacity(alpha);
      canvas.drawCircle(Offset(x, y), 1.5 + r.nextDouble() * 3, paint);
    }
  }

  @override
  bool shouldRepaint(covariant SparklePainter old) => true;
}
