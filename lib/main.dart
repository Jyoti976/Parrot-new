import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';
import 'package:speech_to_text/speech_to_text.dart';

void main() => runApp(const MaterialApp(
    debugShowCheckedModeBanner: false, home: ParrotPage()));

class ParrotPage extends StatefulWidget {
  const ParrotPage({super.key});
  @override
  State<ParrotPage> createState() => _ParrotPageState();
}

class _ParrotPageState extends State<ParrotPage> {
  final stt = SpeechToText();
  final tts = FlutterTts();
  bool dancing = false;
  bool listening = false;
  String heard = 'Mic dabao aur bolo';

  @override
  void initState() {
    super.initState();
    stt.initialize();
    tts.setPitch(1.8);
    tts.setSpeechRate(0.5);
  }

  Future<void> listen() async {
    if (listening) {
      await stt.stop();
      setState(() => listening = false);
      return;
    }
    setState(() => listening = true);
    await stt.listen(
      localeId: 'hi_IN',
      onResult: (r) async {
        setState(() => heard = r.recognizedWords);
        if (r.finalResult) {
          setState(() => listening = false);
          await speak(r.recognizedWords);
        }
      },
    );
  }

  Future<void> speak(String text) async {
    if (text.trim().isEmpty) return;
    setState(() => dancing = true);
    await tts.setLanguage('hi-IN');
    await tts.awaitSpeakCompletion(true);
    await tts.speak(text);
    setState(() => dancing = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B3D2E),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ModelViewer(
                key: ValueKey(dancing),
                src:
                    'https://raw.githubusercontent.com/mrdoob/three.js/master/examples/models/gltf/Parrot.glb',
                autoPlay: dancing,
                autoRotate: dancing,
                cameraControls: true,
                backgroundColor: const Color(0xFF0B3D2E),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(heard,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 18)),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FloatingActionButton.large(
                    onPressed: listen,
                    backgroundColor: listening ? Colors.red : Colors.orange,
                    child: Icon(listening ? Icons.stop : Icons.mic),
                  ),
                  const SizedBox(width: 24),
                  FloatingActionButton(
                    onPressed: () => setState(() => dancing = !dancing),
                    child: const Icon(Icons.music_note),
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
