import 'dart:convert';
import 'dart:math' as math;
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

void main() => runApp(const MaterialApp(
    debugShowCheckedModeBanner: false, home: ParrotPage()));

class ParrotPage extends StatefulWidget {
  const ParrotPage({super.key});
  @override
  State<ParrotPage> createState() => _ParrotPageState();
}

class _ParrotPageState extends State<ParrotPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController ctrl;
  final stt = SpeechToText();
  final tts = FlutterTts();
  final audio = AudioPlayer();
  final sw = Stopwatch()..start();
  final List<int> taps = [];
  bool dancing = false;
  bool speaking = false;
  bool listening = false;
  bool musicOn = false;
  double bpm = 100;
  String songName = 'Gaana chuno';
  String heard = 'Mic dabao aur bolo';

  static const apiKey = String.fromEnvironment('API_KEY');

  @override
  void initState() {
    super.initState();
    ctrl = AnimationController(vsync: this, duration: const Duration(seconds: 4))
      ..repeat();
    stt.initialize();
    tts.setPitch(1.8);
    tts.setSpeechRate(0.5);
  }

  @override
  void dispose() {
    ctrl.dispose();
    audio.dispose();
    super.dispose();
  }

  Future<void> pickSong() async {
    if (musicOn) {
      await audio.stop();
      setState(() => musicOn = false);
      return;
    }
    final r = await FilePicker.platform.pickFiles(type: FileType.audio);
    if (r == null || r.files.single.path == null) return;
    final path = r.files.single.path!;
    setState(() {
      songName = r.files.single.name;
      musicOn = true;
    });
    await audio.setReleaseMode(ReleaseMode.loop);
    await audio.play(DeviceFileSource(path));
  }

  void tapTempo() {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (taps.isNotEmpty && now - taps.last > 2000) taps.clear();
    taps.add(now);
    if (taps.length > 8) taps.removeAt(0);
    if (taps.length >= 3) {
      final avg = (taps.last - taps.first) / (taps.length - 1);
      setState(() => bpm = (60000 / avg).clamp(60.0, 180.0).toDouble());
    }
  }

  Future<void> answer(String q) async {
    if (q.trim().isEmpty) return;
    setState(() => heard = 'Parrot soch raha hai...');
    String reply;
    try {
      if (apiKey.isEmpty) {
        setState(() => heard = 'ERROR: API key app mein nahi hai');
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      final facts = List<String>.from(prefs.getStringList('facts') ?? <String>[]);
      final List<Map<String, dynamic>> hist =
          (jsonDecode(prefs.getString('history') ?? '[]') as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
      final system = 'Tum ek pyara, mazedaar bolne wala tota (parrot) ho. '
          'Hindi mein 1 se 3 chhote vaakya mein jawab do. Kabhi kabhi "Mitthu mitthu" bolo. Emoji mat use karo. '
          'Tumhari yaad ki hui baatein: ${facts.isEmpty ? "abhi kuch nahi" : facts.join("; ")}. '
          'Agar bolne wale ka naam tumhe nahi pata, to pyaar se poochh lo. '
          'Agar user apna naam ya koi nayi zaroori baat bataye (pasand, parivaar, kaam), to jawab ke baad nayi line par "YAAD: <chhoti baat>" likho. Warna YAAD mat likho.';
      final List<Map<String, dynamic>> msgs = [
        {'role': 'system', 'content': system},
        ...hist.skip(hist.length > 12 ? hist.length - 12 : 0),
        {'role': 'user', 'content': q},
      ];
      final res = await http
          .post(
            Uri.parse('https://api.openai.com/v1/chat/completions'),
            headers: {
              'Authorization': 'Bearer $apiKey',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'model': 'gpt-5.4-nano', 'messages': msgs}),
          )
          .timeout(const Duration(seconds: 40));
      final body = utf8.decode(res.bodyBytes);
      if (res.statusCode != 200) {
        setState(() => heard = 'ERROR ${res.statusCode}: $body');
        return;
      }
      final raw =
          jsonDecode(body)['choices'][0]['message']['content'] as String;
      final keep = <String>[];
      for (final line in raw.split('\n')) {
        final t = line.trim();
        if (t.startsWith('YAAD:')) {
          final f = t.substring(5).trim();
          if (f.isNotEmpty && !facts.contains(f)) facts.add(f);
        } else {
          keep.add(line);
        }
      }
      reply = keep.join('\n').trim();
      if (reply.isEmpty) reply = 'Mitthu mitthu!';
      hist.add({'role': 'user', 'content': q});
      hist.add({'role': 'assistant', 'content': reply});
      final trimmed = hist.length > 20 ? hist.sublist(hist.length - 20) : hist;
      await prefs.setString('history', jsonEncode(trimmed));
      await prefs.setStringList(
          'facts', facts.length > 30 ? facts.sublist(facts.length - 30) : facts);
    } catch (e) {
      setState(() => heard = 'ERROR: $e');
      return;
    }
    setState(() => heard = reply);
    await speak(reply);
  }

  Future<void> listen() async {
    if (listening) {
      await stt.stop();
      setState(() => listening = false);
      return;
    }
    setState(() {
      listening = true;
      heard = 'Boliye, main sun raha hoon...';
    });
    await stt.listen(
      localeId: 'hi_IN',
      listenFor: const Duration(seconds: 30),
      pauseFor: const Duration(seconds: 4),
      listenOptions: SpeechListenOptions(
        partialResults: true,
        cancelOnError: false,
        listenMode: ListenMode.dictation,
      ),
      onResult: (r) async {
        setState(() => heard = r.recognizedWords);
        if (r.finalResult) {
          setState(() => listening = false);
          await answer(r.recognizedWords);
        }
      },
    );
  }

  Future<void> speak(String text) async {
    if (text.trim().isEmpty) return;
    setState(() => speaking = true);
    await tts.setLanguage('hi-IN');
    await tts.awaitSpeakCompletion(true);
    await tts.speak(text);
    setState(() => speaking = false);
  }

  @override
  Widget build(BuildContext context) {
    final dance = (dancing || musicOn) ? 1.0 : (speaking ? 0.4 : 0.0);
    return Scaffold(
      backgroundColor: const Color(0xFF0B3D2E),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: AnimatedBuilder(
                animation: ctrl,
                builder: (_, __) {
                  final beatPos = sw.elapsedMilliseconds / 1000 * bpm / 60;
                  return CustomPaint(
                    size: Size.infinite,
                    painter: ParrotPainter(
                        ctrl.value, speaking, dance, beatPos, musicOn),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(heard,
                  textAlign: TextAlign.center,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 18)),
            ),
            Text('$songName   |   BPM ${bpm.round()}',
                style: const TextStyle(color: Colors.white70, fontSize: 13)),
            Slider(
              min: 60,
              max: 180,
              value: bpm,
              onChanged: (x) => setState(() => bpm = x),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FloatingActionButton.small(
                    heroTag: null,
                    onPressed: tapTempo,
                    child: const Icon(Icons.touch_app),
                  ),
                  const SizedBox(width: 14),
                  FloatingActionButton(
                    heroTag: null,
                    onPressed: pickSong,
                    child: Icon(musicOn ? Icons.stop : Icons.library_music),
                  ),
                  const SizedBox(width: 14),
                  FloatingActionButton.large(
                    heroTag: null,
                    onPressed: listen,
                    backgroundColor: listening ? Colors.red : Colors.orange,
                    child: Icon(listening ? Icons.stop : Icons.mic),
                  ),
                  const SizedBox(width: 14),
                  FloatingActionButton(
                    heroTag: null,
                    onPressed: () => setState(() => dancing = !dancing),
                    child: const Icon(Icons.directions_run),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ParrotPainter extends CustomPainter {
  final double v;
  final bool isTalking;
  final double dance;
  final double beatPos;
  final bool music;
  ParrotPainter(this.v, this.isTalking, this.dance, this.beatPos, this.music);

  double wave(int n) => math.sin(v * 2 * math.pi * n);
  double get phase => beatPos - beatPos.floorToDouble();
  double bob() => music ? math.sin(math.pi * phase).abs() : wave(8).abs();
  double sway() => music ? math.sin(math.pi * beatPos) : wave(4);
  double flap() => music ? math.sin(4 * math.pi * beatPos) : wave(16);

  Paint _rg(Rect r, Color a, Color b) => Paint()
    ..shader = RadialGradient(
            center: const Alignment(-0.3, -0.5), radius: 0.95, colors: [a, b])
        .createShader(r);

  void _leaves(Canvas c, Size sz) {
    const list = [
      [0.1, 0.1, 0.6, 90.0],
      [0.9, 0.15, -0.6, 100.0],
      [0.05, 0.5, 0.3, 80.0],
      [0.95, 0.55, -0.4, 90.0],
      [0.2, 0.9, -0.5, 110.0],
      [0.85, 0.92, 0.5, 100.0],
    ];
    for (final l in list) {
      c.save();
      c.translate(sz.width * l[0], sz.height * l[1]);
      c.rotate(l[2]);
      c.drawOval(
          Rect.fromCenter(
              center: Offset.zero, width: l[3] * 1.8, height: l[3] * 0.7),
          Paint()..color = const Color(0xB31F6B2E));
      c.restore();
    }
  }

  void _wing(Canvas c, double side) {
    c.save();
    c.translate(side * 62, -215);
    c.rotate(side * flap() * 0.22 * dance);
    final p = Path()
      ..moveTo(0, 0)
      ..quadraticBezierTo(side * 48, 70, side * 18, 160)
      ..quadraticBezierTo(-side * 10, 120, -side * 14, 30)
      ..close();
    c.drawPath(
        p,
        Paint()
          ..shader = const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF5CB83E), Color(0xFF2F6FD0)])
              .createShader(const Rect.fromLTRB(-60, 0, 60, 160)));
    c.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = const RadialGradient(
                  center: Alignment(0, -0.3),
                  radius: 1.1,
                  colors: [Color(0xFF2F7A3A), Color(0xFF0B3D2E)])
              .createShader(Offset.zero & size));
    _leaves(canvas, size);

    final s = math.min(size.height / 580, size.width / 340);
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2 + 85 * s);
    canvas.scale(s);

    final bw = size.width / s / 2 + 20;
    canvas.drawLine(
        Offset(-bw, 20),
        Offset(bw, 20),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 28
          ..strokeCap = StrokeCap.round
          ..shader = LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: const [Color(0xFF8B6B4A), Color(0xFF4E3624)])
              .createShader(Rect.fromLTRB(-bw, 6, bw, 34)));

    canvas.save();
    canvas.translate(0, -bob() * 14 * dance);
    canvas.rotate(sway() * 0.08 * dance);

    final tail = Path()
      ..moveTo(-18, -60)
      ..quadraticBezierTo(-45, 80, -30, 170)
      ..quadraticBezierTo(-5, 185, 15, 165)
      ..quadraticBezierTo(20, 60, 14, -60)
      ..close();
    canvas.drawPath(
        tail,
        Paint()
          ..shader = const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                Color(0xFF4CAF50),
                Color(0xFFE6D84A),
                Color(0xFF2E7BD6)
              ]).createShader(const Rect.fromLTRB(-45, -60, 20, 185)));

    final bodyRect = Rect.fromCenter(
        center: const Offset(0, -150), width: 170, height: 240);
    canvas.drawOval(
        bodyRect, _rg(bodyRect, const Color(0xFF8BD450), const Color(0xFF2E8B2E)));

    final chestRect =
        Rect.fromCenter(center: const Offset(8, -170), width: 100, height: 124);
    canvas.drawOval(
        chestRect, _rg(chestRect, const Color(0xFFFFE066), const Color(0xFFF2A900)));
    final scalePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = const Color(0x55C77C00);
    for (int r = 0; r < 4; r++) {
      for (int j = 0; j < 4; j++) {
        final x = -30.0 + j * 20 + (r.isOdd ? 10 : 0);
        final y = -215.0 + r * 25;
        canvas.drawArc(Rect.fromCenter(center: Offset(x, y), width: 24, height: 18),
            0, math.pi, false, scalePaint);
      }
    }

    _wing(canvas, -1);
    _wing(canvas, 1);

    final foot = Paint()..color = const Color(0xFF4A3F55);
    for (final x in [-32.0, 32.0]) {
      canvas.drawOval(
          Rect.fromCenter(center: Offset(x, 2), width: 34, height: 16), foot);
    }

    canvas.save();
    canvas.translate(0, -250);
    canvas.rotate(sway() * 0.1 * dance + (isTalking ? wave(12) * 0.05 : 0.0));
    canvas.translate(0, 250);

    final head = Rect.fromCircle(center: const Offset(0, -290), radius: 62);
    canvas.drawOval(head, _rg(head, const Color(0xFF8BD450), const Color(0xFF3C9A35)));
    canvas.drawArc(
        head,
        -math.pi * 0.92,
        math.pi * 0.84,
        false,
        Paint()
          ..shader = const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF5BC0F0), Color(0xFF2E86D6)])
              .createShader(head));

    final cheek = Paint()..color = const Color(0xCCE8D84A);
    canvas.drawOval(
        Rect.fromCenter(center: const Offset(-36, -280), width: 40, height: 34), cheek);
    canvas.drawOval(
        Rect.fromCenter(center: const Offset(36, -280), width: 40, height: 34), cheek);

    final blink = (v > 0.93 && v < 0.96) ? 0.1 : 1.0;
    for (final x in [-27.0, 27.0]) {
      final eye = Rect.fromCenter(
          center: Offset(x, -296), width: 34, height: 34 * blink);
      canvas.drawOval(eye, Paint()..color = Colors.white);
      canvas.drawOval(
          eye,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = const Color(0xFF3A6FCF));
      if (blink > 0.5) {
        canvas.drawCircle(Offset(x * 0.85, -294), 11, Paint()..color = const Color(0xFF6B3A1E));
        canvas.drawCircle(Offset(x * 0.85, -294), 6, Paint()..color = Colors.black);
        canvas.drawCircle(Offset(x * 0.85 - 3, -298), 3, Paint()..color = Colors.white);
      }
    }

    final mouth = isTalking ? (0.5 + 0.5 * wave(12)).abs() : 0.0;
    final off = mouth * 20;
    if (off > 3) {
      canvas.drawOval(
          Rect.fromCenter(
              center: Offset(0, -250 + off / 2), width: 24, height: off + 4),
          Paint()..color = const Color(0xFF8B2332));
    }
    canvas.drawOval(
        Rect.fromCenter(center: Offset(0, -244 + off), width: 30, height: 14),
        Paint()..color = const Color(0xFF3A3A3A));
    final up = Path()
      ..moveTo(-24, -282)
      ..cubicTo(-30, -318, 30, -318, 24, -282)
      ..cubicTo(22, -258, 8, -240, 0, -234)
      ..cubicTo(-8, -240, -22, -258, -24, -282)
      ..close();
    canvas.drawPath(
        up,
        Paint()
          ..shader = const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF7A7A7A), Color(0xFF1F1F1F)])
              .createShader(const Rect.fromLTRB(-30, -318, 30, -234)));
    final nostril = Paint()..color = const Color(0xFF111111);
    canvas.drawOval(Rect.fromCenter(center: const Offset(-8, -288), width: 5, height: 8), nostril);
    canvas.drawOval(Rect.fromCenter(center: const Offset(8, -288), width: 5, height: 8), nostril);

    canvas.restore();
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant ParrotPainter old) => true;
}
