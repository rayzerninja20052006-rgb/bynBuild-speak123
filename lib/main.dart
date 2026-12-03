import 'dart:async';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

void main() => runApp(const VoiceStudioApp());

class VoiceStudioApp extends StatelessWidget {
  const VoiceStudioApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'استوديو الصوت',
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6750A4)),
          scaffoldBackgroundColor: const Color(0xFFF7F6FC),
          fontFamily: 'sans-serif',
        ),
        home: const StudioPage(),
      );
}

class StudioPage extends StatefulWidget {
  const StudioPage({super.key});

  @override
  State<StudioPage> createState() => _StudioPageState();
}

class _StudioPageState extends State<StudioPage> {
  final FlutterTts tts = FlutterTts();
  final TextEditingController input = TextEditingController();
  final List<Map<String, dynamic>> voices = [];
  String language = 'ar';
  String gender = 'female';
  Map<String, dynamic>? selectedVoice;
  bool loadingVoices = false;
  bool speaking = false;
  bool exporting = false;
  bool paused = false;
  int progress = 0;
  int total = 0;
  String status = 'أدخل النص للبدء';
  List<String> chunks = [];

  final Map<String, String> languages = const {
    'ar': 'العربية',
    'fr-FR': 'الفرنسية',
    'en-US': 'الإنجليزية',
  };

  @override
  void initState() {
    super.initState();
    _configureTts();
  }

  Future<void> _configureTts() async {
    await tts.awaitSpeakCompletion(true);
    await tts.setSpeechRate(0.48);
    await tts.setPitch(1.0);
    tts.setStartHandler(() {});
    tts.setCompletionHandler(() {});
    tts.setErrorHandler((message) {
      if (mounted) setState(() => status = 'تعذر تشغيل الصوت: $message');
    });
    await _loadVoices();
  }

  String _locale() => language == 'ar' ? 'ar-SA' : language;

  bool _matchesGender(Map<String, dynamic> voice) {
    final name = '${voice['name'] ?? ''} ${voice['features'] ?? ''}'.toLowerCase();
    final female = name.contains('female') || name.contains('woman');
    final male = (name.contains('male') || name.contains('man')) && !female;
    return gender == 'female' ? female : male;
  }

  Future<void> _loadVoices() async {
    setState(() {
      loadingVoices = true;
      selectedVoice = null;
    });
    try {
      await tts.setLanguage(_locale());
      final result = await tts.getVoices;
      final all = (result as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      final locale = language.split('-').first.toLowerCase();
      final matched = all.where((v) => (v['locale'] ?? '').toString().toLowerCase().replaceAll('_', '-').startsWith(locale)).toList();
      if (mounted) {
        setState(() {
          voices
            ..clear()
            ..addAll(matched);
          selectedVoice = voices.where(_matchesGender).cast<Map<String, dynamic>?>().firstOrNull;
          loadingVoices = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => loadingVoices = false);
    }
  }

  List<String> _splitSentences(String text) {
    final normalized = text.replaceAll('\r', '\n').trim();
    if (normalized.isEmpty) return [];
    final parts = normalized.split(RegExp(r'(?<=[.!?؟。؛])\s+|\n+'));
    return parts.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  }

  Future<void> _applyVoice() async {
    await tts.setLanguage(_locale());
    if (selectedVoice != null) {
      await tts.setVoice({
        'name': selectedVoice!['name'].toString(),
        'locale': selectedVoice!['locale'].toString(),
      });
    }
  }

  Future<void> _play() async {
    if (speaking) return;
    chunks = _splitSentences(input.text);
    if (chunks.isEmpty) {
      _message('اكتب نصاً أولاً.');
      return;
    }
    if (chunks.length > 3000) {
      _message('الحد الأقصى هو 3000 جملة. النص الحالي يحتوي على ${chunks.length} جملة.');
      return;
    }
    if (selectedVoice == null) {
      _message('لا يوجد صوت بهذا الجنس واللغة على جهازك. جرّب تغيير الجنس أو تثبيت صوت من إعدادات تحويل النص إلى كلام في أندرويد.');
      return;
    }
    await _applyVoice();
    setState(() {
      speaking = true;
      paused = false;
      total = chunks.length;
      progress = 0;
      status = 'جارٍ تشغيل النص';
    });
    try {
      for (var i = 0; i < chunks.length; i++) {
        if (!mounted || !speaking) break;
        await tts.speak(chunks[i]);
        if (!mounted) break;
        setState(() {
          progress = i + 1;
          status = 'تشغيل الجملة ${i + 1} من ${chunks.length}';
        });
      }
    } catch (e) {
      if (mounted) _message('حدث خطأ أثناء التشغيل: $e');
    } finally {
      if (mounted) setState(() {
        speaking = false;
        paused = false;
        status = 'انتهى التشغيل';
      });
    }
  }

  Future<void> _pauseOrResume() async {
    if (!speaking) return;
    if (!paused) {
      await tts.pause();
      setState(() => paused = true);
    } else {
      await tts.speak(chunks[progress.clamp(0, chunks.length - 1)]);
      setState(() => paused = false);
    }
  }

  Future<void> _stop() async {
    await tts.stop();
    if (mounted) setState(() {
      speaking = false;
      paused = false;
      status = 'تم إيقاف التشغيل';
    });
  }

  Future<void> _export() async {
    final list = _splitSentences(input.text);
    if (list.isEmpty) {
      _message('أدخل النص أولاً.');
      return;
    }
    if (list.length > 3000) {
      _message('الحد الأقصى هو 3000 جملة.');
      return;
    }
    if (selectedVoice == null) {
      _message('لا يتوفر صوت مطابق على جهازك. اختر جنساً آخر أو ثبّت صوتاً إضافياً.');
      return;
    }
    setState(() {
      exporting = true;
      total = list.length;
      progress = 0;
      status = 'جارٍ إنشاء الملفات الصوتية';
    });
    final temp = await getTemporaryDirectory();
    final work = Directory('${temp.path}/voice_export_${DateTime.now().millisecondsSinceEpoch}');
    await work.create(recursive: true);
    final archive = Archive();
    try {
      await _applyVoice();
      for (var i = 0; i < list.length; i++) {
        final path = '${work.path}/sentence_${(i + 1).toString().padLeft(4, '0')}.wav';
        final ok = await tts.synthesizeToFile(list[i], path, true);
        final file = File(path);
        if (ok != true || !await file.exists() || await file.length() < 44) {
          throw Exception('فشل إنشاء الملف الصوتي رقم ${i + 1}. تأكد من دعم محرك الصوت للتصدير.');
        }
        final bytes = await file.readAsBytes();
        archive.addFile(ArchiveFile('audio/sentence_${(i + 1).toString().padLeft(4, '0')}.wav', bytes.length, bytes));
        if (mounted) setState(() {
          progress = i + 1;
          status = 'تم إنشاء ${i + 1} من ${list.length} ملف';
        });
      }
      final zipBytes = ZipEncoder().encode(archive);
      if (zipBytes == null) throw Exception('تعذر ضغط الملفات الصوتية.');
      final output = File('${temp.path}/voice_text_audio_${DateTime.now().millisecondsSinceEpoch}.zip');
      await output.writeAsBytes(zipBytes, flush: true);
      await Share.shareXFiles([XFile(output.path, mimeType: 'application/zip')], text: 'الملفات الصوتية للنص');
      if (mounted) setState(() => status = 'اكتمل التصدير');
    } catch (e) {
      if (mounted) _message('تعذر التصدير: $e');
    } finally {
      if (await work.exists()) await work.delete(recursive: true);
      if (mounted) setState(() => exporting = false);
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    tts.stop();
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final genderVoices = voices.where(_matchesGender).toList();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('استوديو تحويل النص إلى صوت', style: TextStyle(fontWeight: FontWeight.bold)),
          centerTitle: true,
          backgroundColor: Colors.transparent,
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFF6750A4), Color(0xFF9675D8)]),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: const Row(children: [
                  Icon(Icons.graphic_eq_rounded, color: Colors.white, size: 42),
                  SizedBox(width: 14),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('حوّل كلماتك إلى صوت', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                    SizedBox(height: 5),
                    Text('العربية • الفرنسية • الإنجليزية', style: TextStyle(color: Colors.white70)),
                  ])),
                ]),
              ),
              const SizedBox(height: 18),
              _section('إعدادات الصوت', Icons.tune_rounded),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: _dropdown<String>(
                  label: 'اللغة', value: language,
                  items: languages.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
                  onChanged: (v) { if (v != null) { setState(() => language = v); _loadVoices(); } },
                )),
                const SizedBox(width: 10),
                Expanded(child: _dropdown<String>(
                  label: 'الجنس', value: gender,
                  items: const [DropdownMenuItem(value: 'female', child: Text('أنثى')), DropdownMenuItem(value: 'male', child: Text('ذكر'))],
                  onChanged: (v) { if (v != null) { setState(() { gender = v; selectedVoice = null; }); } },
                )),
              ]),
              const SizedBox(height: 10),
              InputDecorator(
                decoration: InputDecoration(labelText: 'الصوت المتاح على جهازك', border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
                child: loadingVoices
                    ? const LinearProgressIndicator()
                    : DropdownButtonHideUnderline(child: DropdownButton<Map<String, dynamic>>(
                        isExpanded: true,
                        value: selectedVoice,
                        hint: Text(genderVoices.isEmpty ? 'لا يوجد صوت مطابق' : 'اختر الصوت'),
                        items: genderVoices.map((v) => DropdownMenuItem(value: v, child: Text('${v['name']}'))).toList(),
                        onChanged: (v) => setState(() => selectedVoice = v),
                      )),
              ),
              if (!loadingVoices && genderVoices.isEmpty)
                const Padding(padding: EdgeInsets.only(top: 8), child: Text('قد تختلف الأصوات حسب محرك تحويل النص إلى كلام المثبّت في الهاتف. يمكنك تثبيت أصوات إضافية من إعدادات أندرويد.', style: TextStyle(color: Colors.deepOrange, fontSize: 12))),
              const SizedBox(height: 18),
              _section('النص المراد تحويله', Icons.text_fields_rounded),
              const SizedBox(height: 8),
              TextField(
                controller: input,
                minLines: 8,
                maxLines: 14,
                textDirection: TextDirection.rtl,
                decoration: InputDecoration(
                  hintText: 'اكتب أو الصق النص هنا...\nيمكنك إدخال ما يصل إلى 3000 جملة.',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text('${_splitSentences(input.text).length} / 3000 جملة', style: const TextStyle(fontWeight: FontWeight.w600)),
                TextButton.icon(onPressed: input.text.isEmpty ? null : () { input.clear(); setState(() {}); }, icon: const Icon(Icons.delete_outline), label: const Text('مسح النص')),
              ]),
              const SizedBox(height: 12),
              if (speaking || exporting) ...[
                LinearProgressIndicator(value: total == 0 ? null : progress / total, minHeight: 7, borderRadius: BorderRadius.circular(8)),
                const SizedBox(height: 8),
              ],
              Text(status, textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade700)),
              const SizedBox(height: 12),
              if (speaking) ...[
                Row(children: [
                  Expanded(child: FilledButton.icon(onPressed: _pauseOrResume, icon: Icon(paused ? Icons.play_arrow : Icons.pause), label: Text(paused ? 'متابعة' : 'إيقاف مؤقت'))),
                  const SizedBox(width: 10),
                  Expanded(child: OutlinedButton.icon(onPressed: _stop, icon: const Icon(Icons.stop), label: const Text('إيقاف'))),
                ]),
              ] else ...[
                FilledButton.icon(
                  onPressed: exporting ? null : _play,
                  icon: const Icon(Icons.volume_up_rounded),
                  label: const Text('استمع إلى النص'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: exporting ? null : _export,
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('إنشاء وتحميل الملفات الصوتية'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                ),
              ],
              const SizedBox(height: 16),
              const Text('ملاحظة: يعتمد الصوت الطبيعي وتوفر أصوات الذكور والإناث على الأصوات المثبّتة ومحرك النطق في جهاز أندرويد. يتم تصدير كل جملة كملف WAV داخل ملف ZIP واحد.', style: TextStyle(fontSize: 12, color: Colors.grey), textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section(String title, IconData icon) => Row(children: [Icon(icon, color: Theme.of(context).colorScheme.primary), const SizedBox(width: 8), Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))]);

  Widget _dropdown<T>({required String label, required T value, required List<DropdownMenuItem<T>> items, required ValueChanged<T?> onChanged}) => InputDecorator(
        decoration: InputDecoration(labelText: label, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
        child: DropdownButtonHideUnderline(child: DropdownButton<T>(isExpanded: true, value: value, items: items, onChanged: onChanged)),
      );
}

extension FirstOrNullExtension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
