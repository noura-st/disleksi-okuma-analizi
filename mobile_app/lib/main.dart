import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SettingsController.load();
  runApp(const DisleksiApp());
}

class DisleksiApp extends StatelessWidget {
  const DisleksiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppSettings>(
      valueListenable: SettingsController.notifier,
      builder: (context, settings, _) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'Okuma Dostum',
          theme: appTheme(settings),
          home: const AppGate(),
        );
      },
    );
  }
}

ThemeData appTheme(AppSettings settings) {
  final seed = switch (settings.themeStyle) {
    'academic' => const Color(0xFF2F6B8F),
    'colorful' => AppColors.teal,
    _ => AppColors.blue,
  };
  final background = switch (settings.themeStyle) {
    'academic' => AppColors.academicBackground,
    'colorful' => const Color(0xFFFFF8FD),
    _ => AppColors.background,
  };
  final cardRadius = switch (settings.themeStyle) {
    'academic' => 12.0,
    _ => 22.0,
  };
  final cardColor = switch (settings.themeStyle) {
    'academic' => Colors.white,
    _ => const Color(0xFFFFFEFA),
  };
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.light,
    ),
    scaffoldBackgroundColor: background,
    useMaterial3: true,
    textTheme: ThemeData.light().textTheme.apply(fontFamily: selectedFontFamily(settings)),
    cardTheme: CardTheme(
      color: cardColor,
      elevation: settings.themeStyle == 'academic' ? 1 : 4,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(cardRadius),
        side: settings.themeStyle == 'academic'
            ? const BorderSide(color: Color(0xFFE5E7EB))
            : BorderSide.none,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        textStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          fontFamily: selectedFontFamily(settings),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(cardRadius)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
      filled: true,
      fillColor: Colors.white,
    ),
  );
}

Color themedSurface(BuildContext context) {
  final settings = SettingsController.notifier.value;
  return settings.themeStyle == 'academic'
      ? Colors.white
      : const Color(0xFFFFFEFA);
}

class SettingsController {
  static final ValueNotifier<AppSettings> notifier =
      ValueNotifier<AppSettings>(const AppSettings());

  static Future<void> load() async {
    notifier.value = await AppSettingsStore.load();
  }

  static Future<void> save(AppSettings settings) async {
    await AppSettingsStore.save(settings);
    notifier.value = settings;
  }
}

TextStyle readingTextStyle(
  BuildContext context,
  AppSettings settings, {
  TextStyle? base,
  FontWeight fontWeight = FontWeight.w800,
}) {
  return (base ?? Theme.of(context).textTheme.titleLarge ?? const TextStyle()).copyWith(
    fontWeight: fontWeight,
    fontSize: settings.fontSize,
    letterSpacing: settings.letterSpacing,
    height: settings.lineHeight,
    fontFamily: selectedFontFamily(settings),
  );
}

String? selectedFontFamily(AppSettings settings) {
  if (!settings.dyslexiaFriendlyFont && settings.readingFontFamily == 'system') {
    return null;
  }
  return switch (settings.readingFontFamily) {
    'Arial' => 'sans-serif',
    'Comic Sans' => 'casual',
    'Century Gothic' => 'sans-serif-condensed',
    'Calibri' => 'sans-serif-light',
    'Verdana' => 'sans-serif-medium',
    'Helvetica' => 'sans-serif',
    'OpenDyslexic' => 'OpenDyslexic',
    'Courier' => 'monospace',
    _ => settings.dyslexiaFriendlyFont ? 'OpenDyslexic' : null,
  };
}

Future<void> configureTtsVoice(FlutterTts tts, AppSettings settings) async {
  await tts.setLanguage('tr-TR');
  await tts.setSpeechRate(settings.speechRate);
  await tts.setPitch(switch (settings.voiceStyle) {
    'canli' => 1.08,
    'standart' => 1.0,
    _ => 0.96,
  });
  try {
    if (settings.ttsVoiceName.isNotEmpty) {
      await tts.setVoice({
        'name': settings.ttsVoiceName,
        'locale': settings.ttsVoiceLocale.isEmpty ? 'tr-TR' : settings.ttsVoiceLocale,
      });
      return;
    }
    final voicesRaw = await tts.getVoices;
    if (voicesRaw is List) {
      final voices = voicesRaw.whereType<Map>().toList();
      final trVoices = voices.where((voice) {
        final locale = '${voice['locale'] ?? voice['language'] ?? ''}'.toLowerCase();
        return locale.contains('tr');
      }).toList();
      final genderHint = settings.voiceGender == 'male'
          ? ['male', 'erkek', 'man']
          : ['female', 'kadın', 'woman'];
      final selected = trVoices.cast<Map?>().firstWhere(
            (voice) {
              final name = '${voice?['name'] ?? ''}'.toLowerCase();
              return genderHint.any(name.contains);
            },
            orElse: () => trVoices.cast<Map?>().firstOrNull,
          );
      if (selected != null) {
        await tts.setVoice({
          'name': '${selected['name']}',
          'locale': '${selected['locale'] ?? selected['language'] ?? 'tr-TR'}',
        });
      }
    }
  } catch (error) {
    debugPrint('TTS ses seçimi uygulanamadı: $error');
  }
}

class AppGate extends StatefulWidget {
  const AppGate({super.key});

  @override
  State<AppGate> createState() => _AppGateState();
}

class _AppGateState extends State<AppGate> {
  AppUser? _user;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final user = await AuthStore.currentUser();
    if (!mounted) return;
    setState(() {
      _user = user;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SplashPage();
    if (_user == null) return AuthPage(onSignedIn: _load);
    return MainShell(user: _user!, onSignedOut: _load, onUserChanged: _load);
  }
}

class SplashPage extends StatelessWidget {
  const SplashPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppMascot(size: 92),
            SizedBox(height: 18),
            Text(
              'Okuma Dostum',
              style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
            ),
            SizedBox(height: 10),
            Text('Okuma çalışmaları hazırlanıyor...'),
            SizedBox(height: 18),
            CircularProgressIndicator(),
          ],
        ),
      ),
    );
  }
}

class AuthPage extends StatefulWidget {
  const AuthPage({required this.onSignedIn, super.key});

  final Future<void> Function() onSignedIn;

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _fullName = TextEditingController();
  final _grade = TextEditingController();
  String? _age;
  String _educationLevel = EducationLevels.primary;
  UserType _type = UserType.student;
  bool _register = true;
  String? _message;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _fullName.dispose();
    _grade.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    try {
      if (_register) {
        await AuthStore.register(
          email: _email.text.trim(),
          password: _password.text,
          fullName: _fullName.text.trim(),
          age: _age ?? '',
          grade: _grade.text.trim(),
          educationLevel: _educationLevel,
          type: _type,
        );
      } else {
        await AuthStore.login(_email.text.trim(), _password.text);
      }
      await widget.onSignedIn();
    } catch (error) {
      setState(() => _message = '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(22),
          children: [
            const SizedBox(height: 16),
            const AppMascot(size: 86),
            const SizedBox(height: 16),
            Text(
              _register ? 'Hesabını Oluştur' : 'Tekrar Hoş Geldin',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              _register
                  ? 'Öğrenci ya da öğretmen hesabınla devam et.'
                  : 'E-posta ve şifrenle giriş yap.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 22),
            Form(
              key: _formKey,
              child: Column(
                children: [
                  TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'E-posta',
                      prefixIcon: Icon(Icons.mail),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'E-posta gerekli';
                      }
                      if (!value.contains('@')) return 'Geçerli e-posta yaz';
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _password,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Şifre',
                      prefixIcon: Icon(Icons.lock),
                    ),
                    validator: (value) =>
                        value == null || value.length < 4 ? 'En az 4 karakter' : null,
                  ),
                  if (_register) ...[
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _fullName,
                      decoration: const InputDecoration(
                        labelText: 'Ad Soyad',
                        prefixIcon: Icon(Icons.person),
                      ),
                      validator: (value) => value == null || value.trim().isEmpty
                          ? 'Ad soyad gerekli'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: _age,
                            decoration: const InputDecoration(labelText: 'Yaş'),
                            items: List.generate(30, (index) => '${index + 5}')
                                .map(
                                  (age) => DropdownMenuItem(
                                    value: age,
                                    child: Text(age),
                                  ),
                                )
                                .toList(),
                            onChanged: (value) => setState(() => _age = value),
                            validator: (value) =>
                                value == null || value.isEmpty ? 'Gerekli' : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: _grade,
                            decoration: const InputDecoration(labelText: 'Sınıf'),
                            validator: (value) =>
                                value == null || value.trim().isEmpty ? 'Gerekli' : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: _educationLevel,
                      decoration: const InputDecoration(
                        labelText: 'Eğitim seviyesi',
                        prefixIcon: Icon(Icons.workspace_premium),
                      ),
                      items: EducationLevels.values
                          .map(
                            (level) => DropdownMenuItem(
                              value: level,
                              child: Text(level),
                            ),
                          )
                          .toList(),
                      onChanged: (value) => setState(
                        () => _educationLevel = value ?? EducationLevels.primary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<UserType>(
                      segments: const [
                        ButtonSegment(
                          value: UserType.student,
                          icon: Icon(Icons.school),
                          label: Text('Öğrenci'),
                        ),
                        ButtonSegment(
                          value: UserType.teacher,
                          icon: Icon(Icons.groups),
                          label: Text('Öğretmen'),
                        ),
                      ],
                      selected: {_type},
                      onSelectionChanged: (value) =>
                          setState(() => _type = value.first),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _submit,
              child: Text(_register ? 'Kayıt Ol' : 'Giriş Yap'),
            ),
            TextButton(
              onPressed: () => setState(() {
                _register = !_register;
                _message = null;
              }),
              child: Text(_register
                  ? 'Zaten hesabım var, giriş yap'
                  : 'Hesabım yok, kayıt ol'),
            ),
            if (_message != null)
              FriendlyBanner(text: _message!, color: AppColors.pink),
          ],
        ),
      ),
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({
    required this.user,
    required this.onSignedOut,
    required this.onUserChanged,
    super.key,
  });

  final AppUser user;
  final Future<void> Function() onSignedOut;
  final Future<void> Function() onUserChanged;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;
  List<AnalysisRecord> _history = [];
  List<TrainingRecord> _trainingHistory = [];
  List<AppUser> _students = [];
  ProgressStats _progress = const ProgressStats();

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final allHistory = await AnalysisStore.loadHistory();
    final trainingHistory = await TrainingStore.loadHistory();
    final progress = await ProgressStore.load();
    final users = await AuthStore.users();
    if (!mounted) return;
    setState(() {
      _history = widget.user.type == UserType.teacher
          ? allHistory
          : allHistory.where((item) => item.userId == widget.user.id).toList();
      _trainingHistory = trainingHistory;
      _progress = progress;
      _students = users.where((item) => item.type == UserType.student).toList();
    });
  }

  void _openTab(int index) {
    setState(() => _index = index);
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final academic = widget.user.isAcademic;
    final settings = SettingsController.notifier.value;
    final shellBackground = switch (settings.themeStyle) {
      'academic' => AppColors.academicBackground,
      'colorful' => const Color(0xFFFFF7F8),
      _ => academic ? AppColors.academicBackground : AppColors.background,
    };
    final navBackground = switch (settings.themeStyle) {
      'academic' => Colors.white,
      'colorful' => const Color(0xFFFFF0F7),
      _ => academic ? Colors.white : const Color(0xFFFFFBF0),
    };
    final drawer = AppDrawer(
      user: widget.user,
      students: _students,
      history: _history,
      onSignedOut: widget.onSignedOut,
      onUserChanged: widget.onUserChanged,
    );
    final pages = [
      HomeTab(
        user: widget.user,
        history: _history,
        trainings: _trainingHistory,
        progress: _progress,
        students: _students,
        drawer: drawer,
        onStartAnalysis: () => _openTab(1),
        onOpenExercises: () => _openTab(2),
        onOpenHistory: () => _openTab(3),
      ),
      AnalysisTab(user: widget.user, drawer: drawer, onSaved: _refresh),
      ExercisesTab(
        user: widget.user,
        history: _history,
        trainingHistory: _trainingHistory,
        drawer: drawer,
      ),
      HistoryTab(
        user: widget.user,
        records: _history,
        trainingHistory: _trainingHistory,
        students: _students,
        drawer: drawer,
      ),
    ];

    return Theme(
      data: Theme.of(context).copyWith(
        scaffoldBackgroundColor: shellBackground,
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: navBackground,
        ),
      ),
      child: Scaffold(
        body: IndexedStack(index: _index, children: pages),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _openTab,
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home), label: 'Ana Sayfa'),
            NavigationDestination(icon: Icon(Icons.mic), label: 'Analiz'),
            NavigationDestination(icon: Icon(Icons.extension), label: 'Egzersiz'),
            NavigationDestination(icon: Icon(Icons.history), label: 'Geçmiş'),
          ],
        ),
      ),
    );
  }
}

class HomeTab extends StatelessWidget {
  const HomeTab({
    required this.user,
    required this.history,
    required this.trainings,
    required this.progress,
    required this.students,
    required this.drawer,
    required this.onStartAnalysis,
    required this.onOpenExercises,
    required this.onOpenHistory,
    super.key,
  });

  final AppUser user;
  final List<AnalysisRecord> history;
  final List<TrainingRecord> trainings;
  final ProgressStats progress;
  final List<AppUser> students;
  final Widget drawer;
  final VoidCallback onStartAnalysis;
  final VoidCallback onOpenExercises;
  final VoidCallback onOpenHistory;

  @override
  Widget build(BuildContext context) {
    final latest = history.isEmpty ? null : history.first;
    final teacher = user.type == UserType.teacher;
    return AppScaffold(
      title: 'Merhaba ${user.firstName}',
      drawer: drawer,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          HeroCard(
            title: teacher ? 'Öğretmen Paneli' : 'Bugünkü Okuma Yolculuğu',
            text: teacher
                ? 'Öğrencilerin analizlerini takip etmek için hazırız.'
                : latest?.studentSummary ??
                    '10 cümlelik kısa bir okuma analiziyle başlayalım.',
            icon: teacher ? Icons.groups : Icons.auto_stories,
            color: AppColors.yellow,
          ),
          if (teacher) ...[
            StatGrid(items: [
              StatItem('Öğrenci', '${students.length}', Icons.school, AppColors.blue),
              StatItem('Analiz', '${history.length}', Icons.insights, AppColors.green),
            ]),
            const SectionTitle('Öğrenci Listesi'),
            if (students.isEmpty)
              const EmptyCard('Henüz kayıtlı öğrenci yok.')
            else
              ...students.map(
                (student) => StudentListCard(
                  student: student,
                  records: history.where((item) => item.userId == student.id).toList(),
                ),
              ),
          ] else ...[
            ProgressOverviewCard(
              progress: progress,
              records: history,
              trainings: trainings,
            ),
            ActionCard(
              icon: Icons.play_circle,
              title: 'Yeni Okuma Analizi Başlat',
              subtitle: '10 cümle oku, sonucunu kaydet.',
              color: AppColors.teal,
              onTap: onStartAnalysis,
            ),
            ActionCard(
              icon: Icons.extension,
              title: 'Bugünün Antrenmanı',
              subtitle: 'Oyun gibi kısa egzersizler.',
              color: AppColors.green,
              onTap: onOpenExercises,
            ),
            ActionCard(
              icon: Icons.history,
              title: 'Geçmiş Analizlerim',
              subtitle: '${history.length} kayıt',
              color: AppColors.purple,
              onTap: onOpenHistory,
            ),
            ActionCard(
              icon: Icons.picture_as_pdf,
              title: 'PDF Ekle',
              subtitle: 'PDF okuma desteği yakında eklenecek.',
              color: AppColors.yellow,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const PdfPlaceholderPage()),
              ),
            ),
            SimpleDevelopmentCards(records: history, trainings: trainings),
          ],
        ],
      ),
    );
  }
}

class AnalysisTab extends StatelessWidget {
  const AnalysisTab({
    required this.user,
    required this.drawer,
    required this.onSaved,
    super.key,
  });

  final AppUser user;
  final Widget drawer;
  final Future<void> Function() onSaved;

  @override
  Widget build(BuildContext context) {
    if (user.type == UserType.teacher) {
      return AppScaffold(
        title: 'Analiz',
        drawer: drawer,
        child: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Öğretmen hesabında yeni okuma kaydı öğrenci cihazından yapılır. Burada öğrenci sonuçlarını takip edebilirsin.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    return ReadingSessionPage(user: user, drawer: drawer, onSaved: onSaved);
  }
}

class ReadingSessionPage extends StatefulWidget {
  const ReadingSessionPage({
    required this.user,
    required this.drawer,
    required this.onSaved,
    super.key,
  });

  final AppUser user;
  final Widget drawer;
  final Future<void> Function() onSaved;

  @override
  State<ReadingSessionPage> createState() => _ReadingSessionPageState();
}

class _ReadingSessionPageState extends State<ReadingSessionPage> {
  static const int _sessionLength = 10;
  static const String _defaultApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://disleksi-api.onrender.com',
  );
  static const String _sentencesAssetPath = 'assets/data/reading_sentences.json';
  static const Duration _requestTimeout = Duration(seconds: 60);

  final AudioRecorder _recorder = AudioRecorder();
  final List<SessionRecording> _recordings = [];
  final Set<String> _usedSentenceIds = {};
  final Random _random = Random();

  List<Sentence> _sentencePool = [];
  Sentence? _currentSentence;
  bool _isLoadingSentence = true;
  bool _isRecording = false;
  bool _isAnalyzing = false;
  bool _sentenceLoadFailed = false;
  int _analyzedCount = 0;
  String? _message;
  AnalysisRecord? _latestRecord;
  AppSettings _settings = const AppSettings();

  @override
  void initState() {
    super.initState();
    _loadSettings();
    _loadNextSentence();
  }

  String get _apiBaseUrl {
    final saved = _settings.effectiveApiBaseUrl.trim();
    return saved.isEmpty ? _defaultApiBaseUrl : saved;
  }

  Uri _apiUri(String path) => Uri.parse('$_apiBaseUrl$path');

  Future<void> _loadSettings() async {
    final settings = await AppSettingsStore.load();
    if (!mounted) return;
    setState(() => _settings = settings);
  }

  Future<List<Sentence>> _loadSentencePool() async {
    if (_sentencePool.isNotEmpty) return _sentencePool;
    final raw = await rootBundle.loadString(_sentencesAssetPath);
    final decoded = jsonDecode(raw) as List<dynamic>;
    _sentencePool = decoded
        .whereType<Map<String, dynamic>>()
        .map(Sentence.fromJson)
        .where((sentence) => sentence.id.isNotEmpty && sentence.text.isNotEmpty)
        .toList();
    if (_sentencePool.isEmpty) {
      throw const FormatException('Mobil cümle havuzu boş.');
    }
    return _sentencePool;
  }

  Future<void> _loadNextSentence() async {
    if (_recordings.length >= _sessionLength) return;
    await _loadSettings();
    setState(() {
      _isLoadingSentence = true;
      _sentenceLoadFailed = false;
      _message = 'Yeni cümle yükleniyor...';
    });

    try {
      final pool = await _loadSentencePool();
      final available = pool
          .where((sentence) => !_usedSentenceIds.contains(sentence.id))
          .toList();
      final candidates = available.isEmpty ? pool : available;
      for (var attempt = 0; attempt < 30; attempt++) {
        final sentence = candidates[_random.nextInt(candidates.length)];
        if (_usedSentenceIds.add(sentence.id)) {
          if (!mounted) return;
          setState(() {
            _currentSentence = sentence;
            _isLoadingSentence = false;
            _message = null;
          });
          return;
        }
      }
      final fallback = candidates[_random.nextInt(candidates.length)];
      if (!mounted) return;
      setState(() {
        _currentSentence = fallback;
        _isLoadingSentence = false;
        _message = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoadingSentence = false;
        _sentenceLoadFailed = true;
        _message = 'Mobil cümle havuzu okunamadı: $error';
      });
    }
  }

  Future<void> _startRecording() async {
    final sentence = _currentSentence;
    if (sentence == null || _isLoadingSentence || _isAnalyzing) return;
    final hasPermission = await _recorder.hasPermission();
    if (!hasPermission) {
      setState(() => _message = 'Mikrofon izni verilmedi.');
      return;
    }
    final directory = await getTemporaryDirectory();
    final path =
        '${directory.path}${Platform.pathSeparator}reading_${DateTime.now().millisecondsSinceEpoch}.wav';
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 16000,
        numChannels: 1,
      ),
      path: path,
    );
    setState(() {
      _isRecording = true;
      _message = 'Kayıt yapılıyor...';
    });
  }

  Future<void> _stopRecording() async {
    final sentence = _currentSentence;
    final path = await _recorder.stop();
    if (sentence == null || path == null) {
      setState(() {
        _isRecording = false;
        _message = 'Kayıt kaydedilemedi.';
      });
      return;
    }
    setState(() {
      _recordings.add(SessionRecording(sentence: sentence, audioPath: path));
      _currentSentence = null;
      _isRecording = false;
      _message = '${_recordings.length}/$_sessionLength kayıt tamamlandı.';
    });
    if (_recordings.length < _sessionLength) await _loadNextSentence();
  }

  Future<void> _analyzeSession() async {
    if (_recordings.length != _sessionLength || _isAnalyzing) return;
    setState(() {
      _isAnalyzing = true;
      _analyzedCount = 0;
      _message = '1/$_sessionLength analiz ediliyor';
    });

    final results = <SessionResult>[];
    try {
      for (var index = 0; index < _recordings.length; index++) {
        final recording = _recordings[index];
        final url = _apiUri('/analyze-reading');
        final request = http.MultipartRequest('POST', url)
          ..fields['correct_text'] = recording.sentence.text
          ..files.add(
            await http.MultipartFile.fromPath('audio_file', recording.audioPath),
          );
        final streamedResponse = await request.send().timeout(_requestTimeout);
        final response = await http.Response.fromStream(streamedResponse);
        if (response.statusCode != 200) {
          throw HttpException(
            'API hatası (${response.statusCode}) URL: $url Body: ${response.body}',
          );
        }
        results.add(
          SessionResult.fromJson(
            recording: recording,
            json: jsonDecode(utf8.decode(response.bodyBytes))
                as Map<String, dynamic>,
          ),
        );
        if (!mounted) return;
        setState(() {
          _analyzedCount = index + 1;
          _message = _analyzedCount == _sessionLength
              ? 'Analiz tamamlandı.'
              : '${_analyzedCount + 1}/$_sessionLength analiz ediliyor';
        });
      }

      final record = AnalysisRecord.fromResults(widget.user, results);
      await AnalysisStore.save(record);
      await ProgressStore.addAnalysis(record);
      await widget.onSaved();
      if (!mounted) return;
      setState(() {
        _latestRecord = record;
        _message = null;
      });
    } catch (error) {
      if (!mounted) return;
      final friendlyMessage = error is TimeoutException ||
              error is SocketException ||
              error is HttpException ||
              error is http.ClientException
          ? 'Analiz servisine ulaşılamıyor. Production API adresini kontrol et: $_apiBaseUrl'
          : 'Analiz başarısız: $error';
      setState(() => _message = friendlyMessage);
    } finally {
      if (mounted) setState(() => _isAnalyzing = false);
    }
  }

  void _reset() {
    setState(() {
      _recordings.clear();
      _usedSentenceIds.clear();
      _currentSentence = null;
      _latestRecord = null;
      _message = null;
      _analyzedCount = 0;
      _sentenceLoadFailed = false;
    });
    _loadNextSentence();
  }

  @override
  void dispose() {
    _recorder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final record = _latestRecord;
    if (record != null) {
      return AnalysisSummaryView(record: record, onNewAnalysis: _reset);
    }

    final complete = _recordings.length == _sessionLength;
    return AppScaffold(
      title: 'Okuma Analizi',
      drawer: widget.drawer,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          HeroCard(
            title: '10 Cümlelik Okuma',
            text: 'Her cümleyi sesli oku. Analiz en sonda birlikte yapılacak.',
            icon: Icons.mic,
            color: AppColors.blue,
          ),
          ProgressCard(
            current: _recordings.length,
            total: _sessionLength,
            label: 'Cümle ilerlemesi',
          ),
          if (!complete) ...[
            const SectionTitle('Okunacak Cümle'),
            Card(
              color: readingBackgroundColor(_settings.readingBackground),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: _isLoadingSentence
                    ? const Center(child: CircularProgressIndicator())
                    : Text(
                        _currentSentence?.text ?? 'Cümle yüklenemedi.',
                        style: readingTextStyle(
                          context,
                          _settings,
                          base: Theme.of(context).textTheme.headlineSmall,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 12),
            if (_sentenceLoadFailed) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Cümle havuzu kontrolü',
                        style: TextStyle(fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 8),
                      Text(_message ?? 'Mobil cümle havuzu okunamadı.'),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          FilledButton.icon(
                            onPressed: _isLoadingSentence ? null : _loadNextSentence,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Yeniden dene'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            FilledButton.icon(
              onPressed:
                  _isRecording || _isLoadingSentence || _currentSentence == null
                      ? null
                      : _startRecording,
              icon: const Icon(Icons.mic),
              label: const Text('Kaydı Başlat'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _isRecording ? _stopRecording : null,
              icon: const Icon(Icons.stop),
              label: const Text('Kaydı Durdur'),
            ),
          ] else ...[
            const FriendlyBanner(
              text: 'Harika! 10 kayıt tamamlandı. Şimdi analiz edebiliriz.',
              color: AppColors.green,
            ),
            FilledButton.icon(
              onPressed: _isAnalyzing ? null : _analyzeSession,
              icon: _isAnalyzing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.analytics),
              label: const Text('Analizi Başlat'),
            ),
            if (_isAnalyzing) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(value: _analyzedCount / _sessionLength),
            ],
          ],
          if (_message != null) ...[
            const SizedBox(height: 12),
            FriendlyBanner(text: _message!, color: AppColors.pink),
          ],
        ],
      ),
    );
  }
}

class AnalysisSummaryView extends StatelessWidget {
  const AnalysisSummaryView({
    required this.record,
    required this.onNewAnalysis,
    super.key,
  });

  final AnalysisRecord record;
  final VoidCallback onNewAnalysis;

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'Analiz Sonucu',
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          HeroCard(
            title: 'Okuma Performansı Özeti',
            text: record.studentSummary,
            icon: Icons.insights,
            color: AppColors.green,
          ),
          ResultCard(title: 'Güçlü Yönler', lines: record.strengths),
          ResultCard(title: 'Geliştirilmesi Gereken Alanlar', lines: record.growthAreas),
          ResultCard(title: 'Önerilen Antrenmanlar', lines: record.recommendedExercises),
          ResultCard(
            title: 'İlerleme Durumu',
            lines: [
              '${record.totalSentences} cümle tamamlandı.',
              'Bir sonraki seansta aynı düzeni koruyalım.',
            ],
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            icon: const Icon(Icons.extension),
            label: const Text('Egzersize Başla'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ExercisePlayPage(
                  type: ExerciseType.fromErrorLabel(record.dominantErrorLabel),
                  sourceAnalysisId: record.id,
                  errorLabel: record.dominantErrorLabel,
                  subType: record.dominantSubType,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            icon: const Icon(Icons.refresh),
            label: const Text('Yeni Analiz Yap'),
            onPressed: onNewAnalysis,
          ),
        ],
      ),
    );
  }
}

class ExercisesTab extends StatelessWidget {
  const ExercisesTab({
    required this.user,
    required this.history,
    required this.trainingHistory,
    required this.drawer,
    super.key,
  });

  final AppUser user;
  final List<AnalysisRecord> history;
  final List<TrainingRecord> trainingHistory;
  final Widget drawer;

  @override
  Widget build(BuildContext context) {
    final suggested = history.isEmpty
        ? ExerciseType.missingLetter
        : ExerciseType.fromErrorLabel(history.first.dominantErrorLabel);
    return AppScaffold(
      title: 'Egzersiz',
      drawer: drawer,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          HeroCard(
            title: 'Mini Oyun Zamanı',
            text: 'Kısa, renkli ve eğlenceli egzersizlerle okuma becerini güçlendir.',
            icon: Icons.extension,
            color: AppColors.purple,
          ),
          const SectionTitle('Bugün Önerilen'),
          ExerciseTypeCard(
            type: suggested,
            sourceRecord: history.isEmpty ? null : history.first,
            highlighted: true,
          ),
          const SectionTitle('Tüm Egzersizler'),
          ...ExerciseType.values.map((type) => ExerciseTypeCard(type: type)),
          const SectionTitle('Kayıtlı Antrenmanlar'),
          if (trainingHistory.isEmpty)
            const EmptyCard('Henüz tamamlanmış antrenman yok.')
          else
            ...trainingHistory.map(
              (record) => TrainingHistoryCard(
                record: record,
                sourceRecord: history
                    .where((item) => item.id == record.sourceAnalysisId)
                    .cast<AnalysisRecord?>()
                    .firstOrNull,
              ),
            ),
        ],
      ),
    );
  }
}

class ExerciseTypeCard extends StatelessWidget {
  const ExerciseTypeCard({
    required this.type,
    this.sourceRecord,
    this.highlighted = false,
    super.key,
  });

  final ExerciseType type;
  final AnalysisRecord? sourceRecord;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: highlighted ? AppColors.yellow : Colors.white,
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: type.color.withOpacity(0.18),
          child: Icon(type.icon, color: type.color),
        ),
        title: Text(type.title, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(type.description),
        trailing: const Icon(Icons.play_arrow),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ExercisePlayPage(
              type: type,
              sourceAnalysisId: sourceRecord?.id,
              errorLabel: sourceRecord?.dominantErrorLabel,
              subType: sourceRecord?.dominantSubType,
            ),
          ),
        ),
      ),
    );
  }
}

class ExercisePlayPage extends StatefulWidget {
  const ExercisePlayPage({
    required this.type,
    this.sourceAnalysisId,
    this.errorLabel,
    this.subType,
    super.key,
  });

  final ExerciseType type;
  final String? sourceAnalysisId;
  final String? errorLabel;
  final String? subType;

  @override
  State<ExercisePlayPage> createState() => _ExercisePlayPageState();
}

class _ExercisePlayPageState extends State<ExercisePlayPage> {
  final FlutterTts _tts = FlutterTts();
  late final List<ExerciseQuestion> _questions;
  late final List<List<String>> _playOptions;
  final Random _random = Random();
  final List<TrainingAnswer> _answers = [];
  int _index = 0;
  int _correct = 0;
  int _wrong = 0;
  int _attemptsForQuestion = 0;
  String? _selected;
  String? _feedbackMessage;
  bool? _lastCorrect;
  AppSettings _settings = const AppSettings();

  @override
  void initState() {
    super.initState();
    _questions = ExerciseFactory.personalizedQuestions(
      type: widget.type,
      errorLabel: widget.errorLabel,
      subType: widget.subType,
    );
    _playOptions = _questions.map(_buildOptions).toList();
    _configureTts();
  }

  List<String> _buildOptions(ExerciseQuestion question) {
    final pool = <String>[
      ...question.options,
      question.answer,
      ...ExerciseFactory.distractorsFor(widget.type),
    ].where((item) => item.isNotEmpty).toList();
    final options = <String>[];
    for (final item in pool) {
      if (!options.contains(item)) options.add(item);
      if (options.length == 4) break;
    }
    if (!options.contains(question.answer)) {
      options
        ..removeLast()
        ..add(question.answer);
    }
    final random = Random();
    options.shuffle(random);
    return options;
  }

  Future<void> _configureTts() async {
    final settings = SettingsController.notifier.value;
    if (mounted) setState(() => _settings = settings);
    await configureTtsVoice(_tts, settings);
  }

  @override
  void dispose() {
    _tts.stop();
    super.dispose();
  }

  Future<void> _speak(String text) async {
    await _tts.stop();
    await _tts.speak(text);
  }

  Future<void> _speakQuestion(ExerciseQuestion question) async {
    if (widget.type == ExerciseType.listenAndChoose) {
      await _speak(question.spokenTarget);
      return;
    }
    await _speak('${question.instruction}. ${question.spokenTarget}');
  }

  Future<void> _answer(String value) async {
    if (_lastCorrect == true) return;
    _attemptsForQuestion++;
    final correct = value == _questions[_index].answer;
    final feedback = correct ? _randomCorrectFeedback() : _randomWrongFeedback();
    setState(() {
      _selected = value;
      _feedbackMessage = feedback;
      _lastCorrect = correct;
      if (correct) {
        _correct++;
        _answers.add(
          TrainingAnswer(
            question: _questions[_index].prompt,
            selectedAnswer: value,
            correctAnswer: _questions[_index].answer,
            isCorrect: true,
            attempts: _attemptsForQuestion,
          ),
        );
      } else {
        _wrong++;
        _answers.add(
          TrainingAnswer(
            question: _questions[_index].prompt,
            selectedAnswer: value,
            correctAnswer: _questions[_index].answer,
            isCorrect: false,
            attempts: _attemptsForQuestion,
          ),
        );
      }
    });
    await _speak(feedback);
  }

  String _randomCorrectFeedback() {
    const messages = [
      'Harika!',
      'Çok iyi!',
      'Süper yaptın!',
      'Doğru cevap!',
      'Devam edelim!',
    ];
    return messages[_random.nextInt(messages.length)];
  }

  String _randomWrongFeedback() {
    const messages = [
      'Tekrar deneyelim.',
      'Bir daha düşün.',
      'Yaklaştın, tekrar dene.',
      'Acele etme, yeniden dene.',
    ];
    return messages[_random.nextInt(messages.length)];
  }

  Future<void> _next() async {
    if (_index == _questions.length - 1) {
      final record = TrainingRecord(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        sourceAnalysisId: widget.sourceAnalysisId ?? '',
        date: DateTime.now(),
        exerciseTitle: widget.type.title,
        targetArea: friendlyObservationFor(widget.errorLabel ?? '', widget.subType ?? ''),
        errorLabel: widget.errorLabel ?? '',
        subType: widget.subType ?? '',
        correct: _correct,
        wrong: _wrong,
        answers: _answers,
      );
      await TrainingStore.save(record);
      await ProgressStore.addTraining(record);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => ExerciseResultPage(
            record: record,
            type: widget.type,
          ),
        ),
      );
      return;
    }
    setState(() {
      _index++;
      _selected = null;
      _feedbackMessage = null;
      _lastCorrect = null;
      _attemptsForQuestion = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final question = _questions[_index];
    final options = _playOptions[_index];
    final promptText = widget.type == ExerciseType.listenAndChoose
        ? 'Dinle ve doğru kelimeyi seç'
        : question.dragAnswer
            ? 'Eksik harfi aşağıdaki boşluğa sürükle'
            : question.prompt;
    final color = _lastCorrect == null
        ? AppColors.background
        : _lastCorrect!
            ? const Color(0xFFE8F8EE)
            : const Color(0xFFFFECEF);
    return Scaffold(
      appBar: AppBar(title: Text(widget.type.title)),
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        color: color,
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            ProgressCard(
              current: _index + 1,
              total: _questions.length,
              label: 'Soru ilerlemesi',
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    question.instruction,
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton.filledTonal(
                  onPressed: () => _speakQuestion(question),
                  icon: const Icon(Icons.volume_up),
                  tooltip: 'Sesli oku',
                ),
              ],
            ),
            Card(
              color: readingBackgroundColor(_settings.readingBackground),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    promptText,
                    textAlign: TextAlign.center,
                    style: readingTextStyle(
                      context,
                      _settings,
                      base: Theme.of(context).textTheme.headlineMedium,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (question.dragAnswer)
              DragLetterQuestion(
                question: question,
                options: options,
                onAnswer: _answer,
              )
            else if (widget.type == ExerciseType.listenAndChoose)
              ...options.map(
                (option) => Card(
                  color: _selected == option ? AppColors.yellow : Colors.white,
                  child: ListTile(
                    title: Text(
                      option,
                      style: readingTextStyle(
                        context,
                        _settings,
                        base: Theme.of(context).textTheme.titleMedium,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onTap: () => _answer(option),
                  ),
                ),
              )
            else
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: options.map((option) {
                  return ChoiceChip(
                    label: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      child: Text(
                        option,
                        style: readingTextStyle(
                          context,
                          _settings,
                          base: Theme.of(context).textTheme.titleMedium,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    selected: _selected == option,
                    onSelected: (_) => _answer(option),
                  );
                }).toList(),
              ),
            const SizedBox(height: 14),
            if (_lastCorrect != null)
              FriendlyBanner(
                text: _lastCorrect!
                    ? _feedbackMessage ?? 'Harika!'
                    : '${_feedbackMessage ?? 'Tekrar deneyelim.'} Başka bir seçenek seçebilirsin.',
                color: _lastCorrect! ? AppColors.green : AppColors.pink,
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _lastCorrect == true ? _next : null,
              child: Text(_index == _questions.length - 1 ? 'Bitir' : 'Devam Et'),
            ),
          ],
        ),
      ),
    );
  }
}

class DragLetterQuestion extends StatefulWidget {
  const DragLetterQuestion({
    required this.question,
    required this.options,
    required this.onAnswer,
    super.key,
  });

  final ExerciseQuestion question;
  final List<String> options;
  final ValueChanged<String> onAnswer;

  @override
  State<DragLetterQuestion> createState() => _DragLetterQuestionState();
}

class _DragLetterQuestionState extends State<DragLetterQuestion> {
  String? _placedAnswer;

  @override
  Widget build(BuildContext context) {
    final settings = SettingsController.notifier.value;
    final completedWord = widget.question.prompt.replaceFirst('_', widget.question.answer);
    final displayWord =
        _placedAnswer == widget.question.answer ? completedWord : widget.question.prompt;
    return Column(
      children: [
        DragTarget<String>(
          builder: (context, candidates, rejected) {
            return Container(
              constraints: const BoxConstraints(minHeight: 92),
              padding: const EdgeInsets.all(16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _placedAnswer == widget.question.answer
                    ? const Color(0xFFE8F8EE)
                    : candidates.isEmpty
                        ? Colors.white
                        : AppColors.yellow,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.blue, width: 2),
              ),
              child: Text(
                displayWord,
                textAlign: TextAlign.center,
                style: readingTextStyle(
                  context,
                  settings,
                  base: Theme.of(context).textTheme.headlineSmall,
                  fontWeight: FontWeight.w900,
                ),
              ),
            );
          },
          onAcceptWithDetails: (details) {
            if (details.data == widget.question.answer) {
              setState(() => _placedAnswer = details.data);
            }
            widget.onAnswer(details.data);
          },
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: widget.options.map((option) {
            return Draggable<String>(
              data: option,
              feedback: Material(
                color: Colors.transparent,
                child: Chip(
                  label: Text(
                    option,
                    style: readingTextStyle(
                      context,
                      settings,
                      base: Theme.of(context).textTheme.titleLarge,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              childWhenDragging: Opacity(
                opacity: 0.35,
                child: Chip(label: Text(option)),
              ),
              child: Chip(
                label: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    option,
                    style: readingTextStyle(
                      context,
                      settings,
                      base: Theme.of(context).textTheme.titleLarge,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}

class ExerciseResultPage extends StatelessWidget {
  const ExerciseResultPage({
    required this.record,
    required this.type,
    super.key,
  });

  final TrainingRecord record;
  final ExerciseType type;

  @override
  Widget build(BuildContext context) {
    final percent = record.successPercent;
    return Scaffold(
      appBar: AppBar(title: const Text('Antrenman Sonucu')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          HeroCard(
            title: 'Çalışma Tamamlandı',
            text: 'Başarı yüzdesi: %$percent',
            icon: Icons.emoji_events,
            color: AppColors.yellow,
          ),
          StatGrid(items: [
            StatItem('Doğru', '${record.correct}', Icons.check, AppColors.green),
            StatItem('Yanlış', '${record.wrong}', Icons.refresh, AppColors.pink),
            StatItem('Başarı', '%$percent', Icons.star, AppColors.purple),
          ]),
          ResultCard(
            title: 'Hedeflenen gelişim alanı',
            lines: [record.targetArea],
          ),
          ResultCard(
            title: 'Yapılan sorular',
            lines: record.answers
                .map((answer) =>
                    '${answer.question} → ${answer.selectedAnswer} (${answer.attempts} deneme)')
                .toList(),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pushReplacement(
              MaterialPageRoute<void>(
                builder: (_) => ExercisePlayPage(
                  type: type,
                  sourceAnalysisId: record.sourceAnalysisId,
                  errorLabel: record.errorLabel,
                  subType: record.subType,
                ),
              ),
            ),
            icon: const Icon(Icons.replay),
            label: const Text('Tekrar Çalış'),
          ),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.home),
            label: const Text('Geri Dön'),
          ),
        ],
      ),
    );
  }
}

class HistoryTab extends StatelessWidget {
  const HistoryTab({
    required this.user,
    required this.records,
    required this.trainingHistory,
    required this.students,
    required this.drawer,
    super.key,
  });

  final AppUser user;
  final List<AnalysisRecord> records;
  final List<TrainingRecord> trainingHistory;
  final List<AppUser> students;
  final Widget drawer;

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: user.type == UserType.teacher ? 'Öğrenci Geçmişleri' : 'Geçmiş Analizlerim',
      drawer: drawer,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          if (records.isEmpty)
            const EmptyCard('Henüz kayıtlı analiz yok.')
          else
            ...records.map(
              (record) => AnalysisHistoryCard(
                record: record,
                student: students
                    .where((student) => student.id == record.userId)
                    .cast<AppUser?>()
                    .firstOrNull,
                teacherView: user.type == UserType.teacher,
              ),
            ),
          const SectionTitle('Antrenman Kayıtları'),
          if (trainingHistory.isEmpty)
            const EmptyCard('Henüz kayıtlı antrenman yok.')
          else
            ...trainingHistory.map(
              (record) => TrainingHistoryCard(
                record: record,
                sourceRecord: records
                    .where((item) => item.id == record.sourceAnalysisId)
                    .cast<AnalysisRecord?>()
                    .firstOrNull,
              ),
            ),
        ],
      ),
    );
  }
}

class AnalysisHistoryCard extends StatelessWidget {
  const AnalysisHistoryCard({
    required this.record,
    required this.student,
    required this.teacherView,
    super.key,
  });

  final AnalysisRecord record;
  final AppUser? student;
  final bool teacherView;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: AppColors.blue.withOpacity(0.15),
          child: const Icon(Icons.insights, color: AppColors.blue),
        ),
        title: Text(teacherView ? student?.fullName ?? 'Öğrenci' : record.formattedDate),
        subtitle: Text(teacherView ? record.teacherSummary : record.studentSummary),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => AnalysisDetailPage(
              record: record,
              student: student,
              teacherView: teacherView,
            ),
          ),
        ),
      ),
    );
  }
}

class TrainingHistoryCard extends StatelessWidget {
  const TrainingHistoryCard({
    required this.record,
    required this.sourceRecord,
    super.key,
  });

  final TrainingRecord record;
  final AnalysisRecord? sourceRecord;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: themedSurface(context),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: AppColors.green.withOpacity(0.18),
          child: const Icon(Icons.extension, color: AppColors.green),
        ),
        title: Text(record.exerciseTitle),
        subtitle: Text('${record.formattedDate} • Başarı: %${record.successPercent}'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => TrainingDetailPage(
              record: record,
              sourceRecord: sourceRecord,
            ),
          ),
        ),
      ),
    );
  }
}

class TrainingDetailPage extends StatelessWidget {
  const TrainingDetailPage({
    required this.record,
    required this.sourceRecord,
    super.key,
  });

  final TrainingRecord record;
  final AnalysisRecord? sourceRecord;

  @override
  Widget build(BuildContext context) {
    final type = ExerciseType.fromErrorLabel(record.errorLabel);
    return Scaffold(
      appBar: AppBar(title: const Text('Antrenman Detayı')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          HeroCard(
            title: record.exerciseTitle,
            text: 'Hedef: ${record.targetArea}',
            icon: Icons.emoji_events,
            color: AppColors.yellow,
          ),
          StatGrid(items: [
            StatItem('Doğru', '${record.correct}', Icons.check_circle, AppColors.green),
            StatItem('Yanlış deneme', '${record.wrong}', Icons.refresh, AppColors.pink),
            StatItem('Başarı', '%${record.successPercent}', Icons.star, AppColors.purple),
            StatItem('Soru', '${record.answers.length}', Icons.quiz, AppColors.blue),
          ]),
          ResultCard(
            title: 'Hangi analize göre verildi?',
            lines: [
              sourceRecord == null
                  ? 'Bu antrenman bağımsız başlatılmış.'
                  : '${sourceRecord!.formattedDate} tarihli okuma analizine göre önerildi.',
            ],
          ),
          ResultCard(title: 'Hedeflenen gelişim alanı', lines: [record.targetArea]),
          const SectionTitle('Yapılan Sorular'),
          if (record.answers.isEmpty)
            const EmptyCard('Soru kaydı bulunamadı.')
          else
            ...record.answers.map((answer) => TrainingAnswerCard(answer: answer)),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pushReplacement(
              MaterialPageRoute<void>(
                builder: (_) => ExercisePlayPage(
                  type: type,
                  sourceAnalysisId: record.sourceAnalysisId,
                  errorLabel: record.errorLabel,
                  subType: record.subType,
                ),
              ),
            ),
            icon: const Icon(Icons.replay),
            label: const Text('Tekrar Başlat'),
          ),
        ],
      ),
    );
  }
}

class TrainingAnswerCard extends StatelessWidget {
  const TrainingAnswerCard({required this.answer, super.key});

  final TrainingAnswer answer;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      child: ListTile(
        leading: Icon(
          answer.isCorrect ? Icons.check_circle : Icons.cancel,
          color: answer.isCorrect ? AppColors.green : AppColors.pink,
        ),
        title: Text(answer.question),
        subtitle: Text(
          'Seçilen: ${answer.selectedAnswer} • Doğru: ${answer.correctAnswer} • ${answer.attempts} deneme',
        ),
      ),
    );
  }
}

class AnalysisDetailPage extends StatelessWidget {
  const AnalysisDetailPage({
    required this.record,
    required this.student,
    required this.teacherView,
    super.key,
  });

  final AnalysisRecord record;
  final AppUser? student;
  final bool teacherView;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(teacherView ? 'Analiz Detayı' : 'Okuma Özeti')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          HeroCard(
            title: teacherView ? student?.fullName ?? 'Öğrenci Analizi' : 'Okuma Özeti',
            text: teacherView ? record.teacherSummary : record.studentSummary,
            icon: Icons.analytics,
            color: AppColors.green,
          ),
          if (teacherView) ...[
            const SectionTitle('Hata Özeti'),
            DistributionBars(distribution: record.errorDistribution),
            const SectionTitle('İlerleme Grafiği'),
            SimpleProgressChart(records: [record]),
            const SectionTitle('Cümle Detayları'),
            ...record.details.map((detail) => TeacherDetailCard(detail: detail)),
          ] else ...[
            ResultCard(title: 'Güçlü Yönler', lines: record.strengths),
            ResultCard(
              title: 'Geliştirilmesi Gereken Alanlar',
              lines: record.growthAreas,
            ),
            ResultCard(title: 'Önerilen Antrenmanlar', lines: record.recommendedExercises),
            const SectionTitle('Okuma Detayları'),
            ...record.details.map((detail) => StudentDetailCard(detail: detail)),
          ],
        ],
      ),
    );
  }
}

class TeacherDetailCard extends StatelessWidget {
  const TeacherDetailCard({required this.detail, super.key});

  final SessionResult detail;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ExpansionTile(
        title: Text(detail.shownSentence),
        subtitle: Text(friendlyObservationFor(detail.errorLabel, detail.subType)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('STT çıktısı: ${detail.sttText}'),
          const SizedBox(height: 6),
          Text('Sistemin bulduğu hata: ${detail.errorLabel}'),
          const SizedBox(height: 6),
          Text('Alt tür: ${detail.subType}'),
          const SizedBox(height: 6),
          Text('Ses kaydı: ${detail.audioPath}'),
          const SizedBox(height: 8),
          AudioPlaybackButton(path: detail.audioPath),
        ],
      ),
    );
  }
}

class StudentDetailCard extends StatelessWidget {
  const StudentDetailCard({required this.detail, super.key});

  final SessionResult detail;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      child: ExpansionTile(
        title: Text(detail.shownSentence),
        subtitle: Text(friendlyObservationFor(detail.errorLabel, detail.subType)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Gösterilen cümle: ${detail.shownSentence}'),
          const SizedBox(height: 6),
          Text('Okuma çıktısı: ${detail.sttText.isEmpty ? 'Ses çözümlenemedi.' : detail.sttText}'),
          const SizedBox(height: 6),
          Text('Olması gereken doğru cümle: ${detail.shownSentence}'),
          const SizedBox(height: 6),
          Text(
            'Önerilen çalışma: ${detail.exercise.exerciseTitle.isEmpty ? friendlyExerciseFor(detail.errorLabel) : detail.exercise.exerciseTitle}',
          ),
        ],
      ),
    );
  }
}

class AudioPlaybackButton extends StatefulWidget {
  const AudioPlaybackButton({required this.path, super.key});

  final String path;

  @override
  State<AudioPlaybackButton> createState() => _AudioPlaybackButtonState();
}

class _AudioPlaybackButtonState extends State<AudioPlaybackButton> {
  final AudioPlayer _player = AudioPlayer();
  bool _playing = false;

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _play() async {
    if (widget.path.isEmpty || !File(widget.path).existsSync()) return;
    setState(() => _playing = true);
    try {
      await _player.stop();
      await _player.play(DeviceFileSource(widget.path));
    } finally {
      if (mounted) setState(() => _playing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final available = widget.path.isNotEmpty && File(widget.path).existsSync();
    return OutlinedButton.icon(
      onPressed: available && !_playing ? _play : null,
      icon: Icon(_playing ? Icons.volume_up : Icons.play_arrow),
      label: Text(available ? 'Ses kaydını oynat' : 'Ses kaydı bulunamadı'),
    );
  }
}

class ProfileTab extends StatefulWidget {
  const ProfileTab({
    required this.user,
    required this.onUserChanged,
    required this.onSignedOut,
    super.key,
  });

  final AppUser user;
  final Future<void> Function() onUserChanged;
  final Future<void> Function() onSignedOut;

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  late final TextEditingController _fullName;
  late final TextEditingController _grade;
  late String _age;
  late String _educationLevel;
  String? _profileImagePath;

  @override
  void initState() {
    super.initState();
    _fullName = TextEditingController(text: widget.user.fullName);
    _grade = TextEditingController(text: widget.user.grade);
    _age = widget.user.age.isEmpty ? '8' : widget.user.age;
    _educationLevel = widget.user.educationLevel;
    _loadProfileStats();
  }

  Future<void> _loadProfileStats() async {
    final storage = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _profileImagePath = storage.getString('profile_image_${widget.user.id}');
    });
    SharedPreferencesAsyncProfileCache.setPath(widget.user.id, _profileImagePath);
  }

  Future<void> _pickProfileImage() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: false,
    );
    final file = result?.files.single;
    if (file == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profil resmi seçimi iptal edildi.')),
      );
      return;
    }
    if (file.path == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Seçilen görselin dosya yolu alınamadı.')),
      );
      return;
    }
    final storage = await SharedPreferences.getInstance();
    await storage.setString('profile_image_${widget.user.id}', file.path!);
    if (!mounted) return;
    setState(() => _profileImagePath = file.path);
    SharedPreferencesAsyncProfileCache.setPath(widget.user.id, file.path);
  }

  @override
  void dispose() {
    _fullName.dispose();
    _grade.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final updated = widget.user.copyWith(
      fullName: _fullName.text.trim(),
      age: _age,
      grade: _grade.text.trim(),
      educationLevel: _educationLevel,
    );
    await AuthStore.updateCurrentUser(updated);
    await widget.onUserChanged();
    await _loadProfileStats();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Profil güncellendi.')),
    );
  }

  Future<void> _logout() async {
    await AuthStore.logout();
    await widget.onSignedOut();
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'Profilim',
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          HeroCard(
            title: widget.user.fullName,
            text:
                '${widget.user.type == UserType.teacher ? 'Öğretmen' : 'Öğrenci'} • ${widget.user.educationLevel}',
            icon: widget.user.type == UserType.teacher ? Icons.groups : Icons.school,
            color: AppColors.purple,
          ),
          Card(
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 46,
                    backgroundColor: AppColors.blue.withOpacity(0.18),
                    backgroundImage: _profileImagePath != null &&
                            File(_profileImagePath!).existsSync()
                        ? FileImage(File(_profileImagePath!))
                        : null,
                    child: _profileImagePath == null
                        ? const Icon(Icons.person, size: 42, color: AppColors.blue)
                        : null,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _pickProfileImage,
                    icon: const Icon(Icons.add_a_photo),
                    label: const Text('Profil resmi seç'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  TextFormField(
                    controller: _fullName,
                    decoration: const InputDecoration(labelText: 'Ad Soyad'),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _age,
                          decoration: const InputDecoration(labelText: 'Yaş'),
                          items: List.generate(30, (index) => '${index + 5}')
                              .map(
                                (age) => DropdownMenuItem(value: age, child: Text(age)),
                              )
                              .toList(),
                          onChanged: (value) => setState(() => _age = value ?? _age),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _grade,
                          decoration: const InputDecoration(labelText: 'Sınıf'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    value: _educationLevel,
                    decoration: const InputDecoration(labelText: 'Eğitim seviyesi'),
                    items: EducationLevels.values
                        .map(
                          (level) => DropdownMenuItem(value: level, child: Text(level)),
                        )
                        .toList(),
                    onChanged: (value) => setState(
                      () => _educationLevel = value ?? EducationLevels.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _save, child: const Text('Profili Kaydet')),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _logout,
            icon: const Icon(Icons.logout),
            label: const Text('Çıkış Yap'),
          ),
        ],
      ),
    );
  }
}

class StudentListCard extends StatelessWidget {
  const StudentListCard({required this.student, required this.records, super.key});

  final AppUser student;
  final List<AnalysisRecord> records;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: const CircleAvatar(child: Icon(Icons.school)),
        title: Text(student.fullName),
        subtitle: Text('${records.length} analiz kaydı'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => StudentReportPage(student: student, records: records),
          ),
        ),
      ),
    );
  }
}

class StudentReportPage extends StatelessWidget {
  const StudentReportPage({required this.student, required this.records, super.key});

  final AppUser student;
  final List<AnalysisRecord> records;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(student.fullName)),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          HeroCard(
            title: 'Öğrenci Raporu',
            text: '${student.grade}. sınıf • ${student.age} yaş',
            icon: Icons.school,
            color: AppColors.yellow,
          ),
          const SectionTitle('İlerleme Grafiği'),
          SimpleProgressChart(records: records),
          const SectionTitle('Analizler'),
          if (records.isEmpty)
            const EmptyCard('Bu öğrenci için analiz kaydı yok.')
          else
            ...records.map(
              (record) => AnalysisHistoryCard(
                record: record,
                student: student,
                teacherView: true,
              ),
            ),
        ],
      ),
    );
  }
}

class AppDrawer extends StatelessWidget {
  const AppDrawer({
    required this.user,
    required this.students,
    required this.history,
    required this.onSignedOut,
    required this.onUserChanged,
    super.key,
  });

  final AppUser user;
  final List<AppUser> students;
  final List<AnalysisRecord> history;
  final Future<void> Function() onSignedOut;
  final Future<void> Function() onUserChanged;

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).pop();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final settings = SettingsController.notifier.value;
    final academic = settings.themeStyle == 'academic';
    final profilePath = SharedPreferencesAsyncProfileCache.pathFor(user.id);
    return Drawer(
      width: 324,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: academic ? Colors.white : AppColors.purple,
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x22000000),
                      blurRadius: 18,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 42,
                      backgroundColor: Colors.white,
                      backgroundImage: profilePath != null && File(profilePath).existsSync()
                          ? FileImage(File(profilePath))
                          : null,
                      child: profilePath == null
                          ? const Icon(Icons.person, size: 44, color: AppColors.blue)
                          : null,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      user.fullName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${user.type == UserType.teacher ? 'Öğretmen' : 'Öğrenci'} • ${user.educationLevel}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  DrawerMenuTile(
                    icon: Icons.account_circle_rounded,
                    label: 'Profilim',
                    onTap: () => _open(
                      context,
                      ProfileTab(
                        user: user,
                        onUserChanged: onUserChanged,
                        onSignedOut: onSignedOut,
                      ),
                    ),
                  ),
                  DrawerMenuTile(
                    icon: Icons.tune_rounded,
                    label: 'Ayarlar',
                    onTap: () => _open(context, const SettingsPage()),
                  ),
                  DrawerMenuTile(
                    icon: Icons.help_center_rounded,
                    label: 'Yardım',
                    onTap: () => _open(context, const SimpleInfoPage(title: 'Yardım')),
                  ),
                  if (user.type == UserType.teacher)
                    DrawerMenuTile(
                      icon: Icons.groups_rounded,
                      label: 'Öğretmen Paneli',
                      onTap: () => _open(
                        context,
                        TeacherPrepPage(students: students, history: history),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: DrawerMenuTile(
                icon: Icons.logout_rounded,
                label: 'Çıkış Yap',
                destructive: true,
                onTap: () async {
                  Navigator.of(context).pop();
                  await AuthStore.logout();
                  await onSignedOut();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class DrawerMenuTile extends StatelessWidget {
  const DrawerMenuTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final color = destructive ? const Color(0xFFD94848) : AppColors.ink;
    return Card(
      elevation: 0,
      color: destructive ? const Color(0xFFFFEEEE) : Colors.white,
      child: ListTile(
        leading: Icon(icon, color: color),
        title: Text(
          label,
          style: TextStyle(fontWeight: FontWeight.w800, color: color),
        ),
        trailing: destructive ? null : const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      ),
    );
  }
}

class SharedPreferencesAsyncProfileCache {
  static final Map<String, String?> _cache = {};

  static String? pathFor(String userId) {
    if (_cache.containsKey(userId)) return _cache[userId];
    SharedPreferences.getInstance().then((storage) {
      _cache[userId] = storage.getString('profile_image_$userId');
    });
    return null;
  }

  static void setPath(String userId, String? path) {
    _cache[userId] = path;
  }
}

class SimpleInfoPage extends StatelessWidget {
  const SimpleInfoPage({required this.title, super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final text = title == 'Yardım'
        ? 'Okuma analizinde 10 cümleyi sırayla oku. Sonrasında sana uygun egzersiz önerilir.'
        : 'Bildirimler, seslendirme ve gizlilik tercihleri burada yönetilecek.';
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          HeroCard(title: title, text: text, icon: Icons.info, color: AppColors.blue),
        ],
      ),
    );
  }
}

class SettingsPanel extends StatelessWidget {
  const SettingsPanel({
    required this.title,
    required this.icon,
    required this.children,
    super.key,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final settings = SettingsController.notifier.value;
    final academic = settings.themeStyle == 'academic';
    return Card(
      margin: const EdgeInsets.only(top: 16),
      color: academic ? Colors.white : const Color(0xFFFFFFFF),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: academic
                      ? AppColors.blue.withOpacity(0.12)
                      : AppColors.mint.withOpacity(0.28),
                  child: Icon(icon, color: academic ? AppColors.blue : AppColors.teal),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ...children,
          ],
        ),
      ),
    );
  }
}

class InfoPill extends StatelessWidget {
  const InfoPill({required this.text, super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.yellow.withOpacity(0.36),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
    );
  }
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class TtsVoiceOption {
  const TtsVoiceOption({
    required this.name,
    required this.locale,
    required this.label,
  });

  final String name;
  final String locale;
  final String label;

  String get key => '$name|$locale';
}

class _SettingsPageState extends State<SettingsPage> {
  AppSettings _settings = const AppSettings();
  bool _loading = true;
  List<TtsVoiceOption> _voiceOptions = const [];
  final FlutterTts _testTts = FlutterTts();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final settings = SettingsController.notifier.value;
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _loading = false;
    });
    await _loadVoiceOptions();
  }

  Future<void> _loadVoiceOptions() async {
    try {
      final voicesRaw = await _testTts.getVoices;
      if (voicesRaw is! List) return;
      final voices = voicesRaw.whereType<Map>().where((voice) {
        final locale = '${voice['locale'] ?? voice['language'] ?? ''}'.toLowerCase();
        return locale.contains('tr');
      }).toList();
      final options = voices.asMap().entries.map((entry) {
        final index = entry.key;
        final voice = entry.value;
        final name = '${voice['name'] ?? ''}';
        final locale = '${voice['locale'] ?? voice['language'] ?? 'tr-TR'}';
        return TtsVoiceOption(
          name: name,
          locale: locale,
          label: 'Ses ${index + 1}',
        );
      }).toList();
      if (!mounted) return;
      setState(() => _voiceOptions = options);
    } catch (error) {
      debugPrint('TTS sesleri okunamadı: $error');
    }
  }

  Future<void> _save(AppSettings settings) async {
    await SettingsController.save(settings);
    if (!mounted) return;
    setState(() => _settings = settings);
  }

  List<TtsVoiceOption> get _visibleVoiceOptions {
    return _voiceOptions;
  }

  String? get _selectedVoiceKey {
    if (_settings.ttsVoiceName.isEmpty) return null;
    final key = '${_settings.ttsVoiceName}|${_settings.ttsVoiceLocale}';
    return _visibleVoiceOptions.any((voice) => voice.key == key) ? key : null;
  }

  Future<void> _testVoice() async {
    await _testTts.stop();
    await configureTtsVoice(_testTts, _settings);
    await _testTts.speak('Merhaba, bu seslendirme ayarıyla okuma yapacağız.');
  }

  @override
  void dispose() {
    _testTts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Ayarlar')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          HeroCard(
            title: 'Okuma Deneyimi',
            text: 'Seslendirme ve tema tercihlerini buradan düzenleyebilirsin.',
            icon: Icons.tune,
            color: AppColors.blue,
          ),
          SettingsPanel(
            title: 'Seslendirme',
            icon: Icons.record_voice_over_rounded,
            children: [
              DropdownButtonFormField<String>(
                value: _settings.voiceStyle,
                decoration: const InputDecoration(labelText: 'Ses tonu'),
                items: const [
                  DropdownMenuItem(value: 'sakin', child: Text('Sakin')),
                  DropdownMenuItem(value: 'canli', child: Text('Canlı')),
                  DropdownMenuItem(value: 'standart', child: Text('Standart')),
                ],
                onChanged: (value) => _save(_settings.copyWith(voiceStyle: value)),
              ),
              const SizedBox(height: 12),
              if (_visibleVoiceOptions.isEmpty)
                const InfoPill(
                  text: 'Bu cihazda seçilebilir Türkçe TTS sesi bulunamadı.',
                )
              else
                DropdownButtonFormField<String>(
                  value: _selectedVoiceKey,
                  decoration: const InputDecoration(
                    labelText: 'Ses seçimi',
                    helperText: 'Seçili ses, test ve yönerge okumalarında kullanılır.',
                  ),
                  items: _visibleVoiceOptions
                      .map(
                        (voice) => DropdownMenuItem(
                          value: voice.key,
                          child: Text(voice.label, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    final selected = _visibleVoiceOptions
                        .where((voice) => voice.key == value)
                        .cast<TtsVoiceOption?>()
                        .firstOrNull;
                    if (selected == null) return;
                    _save(_settings.copyWith(
                      ttsVoiceName: selected.name,
                      ttsVoiceLocale: selected.locale,
                    ));
                  },
                ),
              const SizedBox(height: 12),
              DropdownButtonFormField<double>(
                value: _settings.speechRate,
                decoration: const InputDecoration(labelText: 'Ses hızı'),
                items: const [
                  DropdownMenuItem(value: 0.34, child: Text('Yavaş')),
                  DropdownMenuItem(value: 0.42, child: Text('Normal')),
                  DropdownMenuItem(value: 0.50, child: Text('Hızlı')),
                ],
                onChanged: (value) => _save(_settings.copyWith(speechRate: value)),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _testVoice,
                icon: const Icon(Icons.volume_up),
                label: const Text('Sesi test et'),
              ),
            ],
          ),
          SettingsPanel(
            title: 'Backend Ortamı',
            icon: Icons.cloud_rounded,
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'local', icon: Icon(Icons.computer), label: Text('Local')),
                  ButtonSegment(value: 'production', icon: Icon(Icons.cloud), label: Text('Production')),
                ],
                selected: {_settings.apiEnvironment},
                onSelectionChanged: (value) =>
                    _save(_settings.copyWith(apiEnvironment: value.first)),
              ),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: _settings.apiBaseUrl,
                decoration: const InputDecoration(
                  labelText: 'Local API adresi',
                  helperText: 'Örnek: http://10.59.169.183:8000',
                ),
                onFieldSubmitted: (value) =>
                    _save(_settings.copyWith(apiBaseUrl: value.trim())),
              ),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: _settings.productionApiBaseUrl,
                decoration: const InputDecoration(
                  labelText: 'Production API adresi',
                  helperText: 'Örnek: https://disleksi-api.onrender.com',
                ),
                onFieldSubmitted: (value) =>
                    _save(_settings.copyWith(productionApiBaseUrl: value.trim())),
              ),
              const SizedBox(height: 8),
              Text(
                'Aktif adres: ${_settings.effectiveApiBaseUrl.isEmpty ? 'Henüz seçilmedi' : _settings.effectiveApiBaseUrl}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          SettingsPanel(
            title: 'Tema',
            icon: Icons.palette_rounded,
            children: [
              DropdownButtonFormField<String>(
                value: _settings.themeStyle,
                decoration: const InputDecoration(labelText: 'Uygulama teması'),
                items: const [
                  DropdownMenuItem(value: 'colorful', child: Text('Çocuk teması')),
                  DropdownMenuItem(value: 'academic', child: Text('Akademik tema')),
                ],
                onChanged: (value) => _save(_settings.copyWith(themeStyle: value)),
              ),
            ],
          ),
          SettingsPanel(
            title: 'Disleksi Dostu Okuma',
            icon: Icons.menu_book_rounded,
            children: [
              Text('Yazı boyutu: ${_settings.fontSize.round()}'),
              Slider(
                value: _settings.fontSize,
                min: 18,
                max: 34,
                divisions: 8,
                label: _settings.fontSize.round().toString(),
                onChanged: (value) => _save(_settings.copyWith(fontSize: value)),
              ),
              Text('Harf aralığı: ${_settings.letterSpacing.toStringAsFixed(1)}'),
              Slider(
                value: _settings.letterSpacing,
                min: 0,
                max: 2.5,
                divisions: 5,
                label: _settings.letterSpacing.toStringAsFixed(1),
                onChanged: (value) => _save(_settings.copyWith(letterSpacing: value)),
              ),
              Text('Satır aralığı: ${_settings.lineHeight.toStringAsFixed(1)}'),
              Slider(
                value: _settings.lineHeight,
                min: 1.1,
                max: 2.0,
                divisions: 9,
                label: _settings.lineHeight.toStringAsFixed(1),
                onChanged: (value) => _save(_settings.copyWith(lineHeight: value)),
              ),
              DropdownButtonFormField<String>(
                value: _settings.readingBackground,
                decoration: const InputDecoration(labelText: 'Okuma arka planı'),
                items: const [
                  DropdownMenuItem(value: 'cream', child: Text('Krem')),
                  DropdownMenuItem(value: 'blue', child: Text('Açık mavi')),
                  DropdownMenuItem(value: 'green', child: Text('Açık yeşil')),
                  DropdownMenuItem(value: 'white', child: Text('Beyaz')),
                ],
                onChanged: (value) => _save(_settings.copyWith(readingBackground: value)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Disleksi dostu font'),
                subtitle: const Text('OpenDyslexic fontunu hızlıca uygular.'),
                value: _settings.dyslexiaFriendlyFont,
                onChanged: (value) => _save(
                  _settings.copyWith(
                    dyslexiaFriendlyFont: value,
                    readingFontFamily: value ? 'OpenDyslexic' : _settings.readingFontFamily,
                  ),
                ),
              ),
              DropdownButtonFormField<String>(
                value: _settings.readingFontFamily,
                decoration: const InputDecoration(labelText: 'Okuma fontu'),
                items: const [
                  DropdownMenuItem(value: 'system', child: Text('Sistem fontu')),
                  DropdownMenuItem(value: 'Arial', child: Text('Arial')),
                  DropdownMenuItem(value: 'Comic Sans', child: Text('Comic Sans')),
                  DropdownMenuItem(value: 'Century Gothic', child: Text('Century Gothic')),
                  DropdownMenuItem(value: 'Calibri', child: Text('Calibri')),
                  DropdownMenuItem(value: 'Verdana', child: Text('Verdana')),
                  DropdownMenuItem(value: 'Helvetica', child: Text('Helvetica')),
                  DropdownMenuItem(value: 'Courier', child: Text('Courier')),
                  DropdownMenuItem(value: 'OpenDyslexic', child: Text('OpenDyslexic')),
                ],
                onChanged: (value) => _save(
                  _settings.copyWith(
                    readingFontFamily: value,
                    dyslexiaFriendlyFont: value == 'OpenDyslexic',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class StudentInfoPage extends StatelessWidget {
  const StudentInfoPage({required this.user, super.key});

  final AppUser user;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Öğrenci Bilgileri')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          HeroCard(
            title: user.fullName,
            text: '${user.age} yaş • ${user.grade}. sınıf',
            icon: Icons.school,
            color: AppColors.green,
          ),
          ResultCard(
            title: 'Kayıt Bilgileri',
            lines: [
              'E-posta: ${user.email}',
              'Kullanıcı tipi: ${user.type == UserType.teacher ? 'Öğretmen' : 'Öğrenci'}',
            ],
          ),
        ],
      ),
    );
  }
}

class TeacherPrepPage extends StatelessWidget {
  const TeacherPrepPage({required this.students, required this.history, super.key});

  final List<AppUser> students;
  final List<AnalysisRecord> history;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Öğretmen Paneli Hazırlığı')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          HeroCard(
            title: 'Sınıf Takibi',
            text: 'Öğrenci listesi, analiz detayları ve gelişim grafikleri bu yapıya hazırlandı.',
            icon: Icons.groups,
            color: AppColors.purple,
          ),
          StatGrid(items: [
            StatItem('Öğrenci', '${students.length}', Icons.school, AppColors.blue),
            StatItem('Analiz', '${history.length}', Icons.analytics, AppColors.green),
          ]),
        ],
      ),
    );
  }
}

class PdfPlaceholderPage extends StatefulWidget {
  const PdfPlaceholderPage({super.key});

  @override
  State<PdfPlaceholderPage> createState() => _PdfPlaceholderPageState();
}

class _PdfPlaceholderPageState extends State<PdfPlaceholderPage> {
  String? _selectedPdfName;
  String? _selectedPdfPath;

  Future<void> _pickPdf() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      allowMultiple: false,
    );
    final file = result?.files.single;
    if (file == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('PDF seçimi iptal edildi.')),
      );
      return;
    }
    setState(() {
      _selectedPdfName = file.name;
      _selectedPdfPath = file.path;
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('PDF okuma desteği yakında eklenecek.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('PDF Ekle')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          HeroCard(
            title: 'PDF Okuma Desteği',
            text:
                'PDF seçebilir, dosya adını kaydedebilirsin. Okuma, renklendirme ve font düzenleme desteği yakında eklenecek.',
            icon: Icons.picture_as_pdf,
            color: AppColors.blue,
          ),
          if (_selectedPdfName != null)
            ResultCard(
              title: 'Seçilen PDF',
              lines: [
                _selectedPdfName!,
                if (_selectedPdfPath != null) 'Dosya yolu: $_selectedPdfPath',
                'PDF okuma desteği yakında eklenecek.',
              ],
            )
          else
            const EmptyCard('Henüz PDF seçilmedi.'),
          FilledButton.icon(
            onPressed: _pickPdf,
            icon: const Icon(Icons.upload_file),
            label: const Text('PDF Seç'),
          ),
        ],
      ),
    );
  }
}

class AppScaffold extends StatelessWidget {
  const AppScaffold({required this.title, required this.child, this.drawer, super.key});

  final String title;
  final Widget child;
  final Widget? drawer;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title), centerTitle: false),
      drawer: drawer,
      body: child,
    );
  }
}

class HeroCard extends StatelessWidget {
  const HeroCard({
    required this.title,
    required this.text,
    required this.icon,
    required this.color,
    super.key,
  });

  final String title;
  final String text;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final settings = SettingsController.notifier.value;
    final academic = settings.themeStyle == 'academic';
    return Card(
      color: academic ? Colors.white : color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(academic ? 12 : 24),
        side: academic ? const BorderSide(color: Color(0xFFE5E7EB)) : BorderSide.none,
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            CircleAvatar(
              radius: 30,
              backgroundColor: academic ? AppColors.blue.withOpacity(0.12) : Colors.white.withOpacity(0.75),
              child: Icon(icon, color: academic ? AppColors.blue : AppColors.ink, size: 30),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 6),
                  Text(text),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ActionCard extends StatelessWidget {
  const ActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final settings = SettingsController.notifier.value;
    final academic = settings.themeStyle == 'academic';
    return Card(
      elevation: academic ? 1 : 5,
      shadowColor: color.withOpacity(0.24),
      color: academic ? Colors.white : color.withOpacity(0.18),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(academic ? 14 : 24),
        side: academic ? const BorderSide(color: Color(0xFFE4EAF2)) : BorderSide.none,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(academic ? 14 : 24),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: academic ? color.withOpacity(0.12) : Colors.white,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(icon, color: color, size: 30),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 4),
                    Text(subtitle, style: const TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios_rounded, color: color, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

class FriendlyBanner extends StatelessWidget {
  const FriendlyBanner({required this.text, required this.color, super.key});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: color.withOpacity(0.35),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Text(text),
      ),
    );
  }
}

class ResultCard extends StatelessWidget {
  const ResultCard({required this.title, required this.lines, super.key});

  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: themedSurface(context),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            ...lines.map(
              (line) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('• '),
                    Expanded(child: Text(line)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ProgressOverviewCard extends StatelessWidget {
  const ProgressOverviewCard({
    required this.progress,
    required this.records,
    required this.trainings,
    super.key,
  });

  final ProgressStats progress;
  final List<AnalysisRecord> records;
  final List<TrainingRecord> trainings;

  @override
  Widget build(BuildContext context) {
    final averageSuccess = records.isEmpty
        ? 0
        : records.map((item) => item.successPercent).reduce((a, b) => a + b) ~/
            records.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: CompactProgressStrip(items: [
        StatItem('XP', '${progress.xp}', Icons.bolt, AppColors.yellow),
        StatItem('Seri', '${progress.streak}', Icons.local_fire_department, AppColors.pink),
        StatItem('Analiz', '${records.length}', Icons.analytics, AppColors.blue),
        StatItem('Egzersiz', '${trainings.length}', Icons.extension, AppColors.green),
        StatItem('Başarı', '%$averageSuccess', Icons.star, AppColors.purple),
      ]),
    );
  }
}

class CompactProgressStrip extends StatelessWidget {
  const CompactProgressStrip({required this.items, super.key});

  final List<StatItem> items;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 76,
      child: Row(
        children: items
            .map(
              (item) => Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x14000000),
                          blurRadius: 10,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(item.icon, color: item.color, size: 18),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            item.value,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            item.label,
                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
            .toList(),
      ),
    );
  }
}

class SimpleDevelopmentCards extends StatelessWidget {
  const SimpleDevelopmentCards({
    required this.records,
    required this.trainings,
    super.key,
  });

  final List<AnalysisRecord> records;
  final List<TrainingRecord> trainings;

  @override
  Widget build(BuildContext context) {
    final weekStart = DateTime.now().subtract(const Duration(days: 7));
    final weeklyRecords = records.where((record) => record.date.isAfter(weekStart)).length;
    final distribution = aggregateDistribution(records);
    final mostWorked = distribution.isEmpty
        ? 'Henüz belirgin alan yok'
        : friendlyShortName(
            distribution.entries.reduce((a, b) => a.value >= b.value ? a : b).key,
          );
    final lastTraining = trainings.isEmpty
        ? 'Henüz egzersiz yok'
        : '%${trainings.first.successPercent} başarı';
    final development = records.length < 2
        ? 'Karşılaştırma için ikinci analiz bekleniyor'
        : '${records.first.successPercent - records[1].successPercent >= 0 ? '+' : ''}${records.first.successPercent - records[1].successPercent} puan';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Gelişim Özeti'),
        StatGrid(items: [
          StatItem('Bu hafta analiz', '$weeklyRecords', Icons.calendar_month, AppColors.blue),
          StatItem('En çok çalışılan alan', mostWorked, Icons.flag, AppColors.green),
          StatItem('Son egzersiz', lastTraining, Icons.extension, AppColors.purple),
          StatItem('Önceki analize göre', development, Icons.trending_up, AppColors.pink),
        ]),
      ],
    );
  }
}

class WeeklySummaryCard extends StatelessWidget {
  const WeeklySummaryCard({
    required this.records,
    required this.trainings,
    super.key,
  });

  final List<AnalysisRecord> records;
  final List<TrainingRecord> trainings;

  @override
  Widget build(BuildContext context) {
    final weekStart = DateTime.now().subtract(const Duration(days: 7));
    final weeklyRecords = records.where((record) => record.date.isAfter(weekStart)).toList();
    final weeklyTrainings = trainings.where((record) => record.date.isAfter(weekStart)).toList();
    final average = weeklyRecords.isEmpty
        ? 0
        : weeklyRecords.map((item) => item.successPercent).reduce((a, b) => a + b) ~/ weeklyRecords.length;
    return ResultCard(
      title: 'Haftalık Gelişim Özeti',
      lines: [
        '${weeklyRecords.length} analiz tamamlandı.',
        '${weeklyTrainings.length} antrenman yapıldı.',
        average == 0 ? 'Düzenli kayıt oluşunca doğru oranı burada görünür.' : 'Ortalama doğru okuma oranı yaklaşık %$average.',
      ],
    );
  }
}

class DifficultAreasCard extends StatelessWidget {
  const DifficultAreasCard({required this.records, super.key});

  final List<AnalysisRecord> records;

  @override
  Widget build(BuildContext context) {
    final distribution = aggregateDistribution(records);
    final sorted = distribution.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final lines = sorted.take(3).map((entry) => '${friendlyShortName(entry.key)}: ${entry.value} kez').toList();
    return ResultCard(
      title: 'En Çok Zorlanılan Alanlar',
      lines: lines.isEmpty ? ['Henüz belirgin bir zorlanma alanı yok.'] : lines,
    );
  }
}

class ProgressCard extends StatelessWidget {
  const ProgressCard({
    required this.current,
    required this.total,
    required this.label,
    super.key,
  });

  final int current;
  final int total;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: themedSurface(context),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: current / total),
            const SizedBox(height: 8),
            Text('$current/$total tamamlandı'),
          ],
        ),
      ),
    );
  }
}

class StatGrid extends StatelessWidget {
  const StatGrid({required this.items, super.key});

  final List<StatItem> items;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth < 520 ? 2 : 4;
        final width = (constraints.maxWidth - (12 * (columns - 1))) / columns;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: items
              .map((item) => SizedBox(width: width, child: StatTile(item: item)))
              .toList(),
        );
      },
    );
  }
}

class StatTile extends StatelessWidget {
  const StatTile({required this.item, super.key});

  final StatItem item;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(item.icon, color: item.color),
            const SizedBox(height: 12),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                item.value,
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
              ),
            ),
            Text(item.label, softWrap: true),
          ],
        ),
      ),
    );
  }
}

class StatItem {
  const StatItem(this.label, this.value, this.icon, this.color);
  final String label;
  final String value;
  final IconData icon;
  final Color color;
}

class DistributionBars extends StatelessWidget {
  const DistributionBars({required this.distribution, super.key});

  final Map<String, int> distribution;

  @override
  Widget build(BuildContext context) {
    if (distribution.isEmpty) return const EmptyCard('Hata dağılımı yok.');
    final maxValue = distribution.values.reduce(max);
    return Column(
      children: distribution.entries.map((entry) {
        return Card(
          color: Colors.white,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(friendlyShortName(entry.key)),
                const SizedBox(height: 6),
                LinearProgressIndicator(value: entry.value / maxValue),
                const SizedBox(height: 4),
                Text('${entry.value} kez'),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

class SimpleProgressChart extends StatelessWidget {
  const SimpleProgressChart({required this.records, super.key});

  final List<AnalysisRecord> records;

  @override
  Widget build(BuildContext context) {
    if (records.isEmpty) return const EmptyCard('Grafik için analiz kaydı yok.');
    final recent = records.take(6).toList().reversed.toList();
    return Card(
      color: Colors.white,
      child: SizedBox(
        height: 160,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: recent.map((record) {
              final score = record.successPercent / 100;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: FractionallySizedBox(
                            heightFactor: max(0.08, score),
                            child: Container(
                              decoration: BoxDecoration(
                                color: AppColors.blue,
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text('%${record.successPercent}'),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w900,
            ),
      ),
    );
  }
}

class EmptyCard extends StatelessWidget {
  const EmptyCard(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Text(text, textAlign: TextAlign.center),
      ),
    );
  }
}

class AppMascot extends StatelessWidget {
  const AppMascot({required this.size, super.key});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.yellow,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Icon(Icons.auto_stories, size: size * 0.58, color: AppColors.ink),
    );
  }
}

class Sentence {
  const Sentence({
    required this.id,
    required this.text,
    required this.errorLabel,
    required this.subType,
    required this.difficulty,
  });

  factory Sentence.fromJson(Map<String, dynamic> json) {
    return Sentence(
      id: json['id']?.toString() ?? json['sentence_id']?.toString() ?? '',
      text: json['sentence']?.toString() ?? '',
      errorLabel: json['error_label']?.toString() ?? '',
      subType: json['sub_type']?.toString() ?? '',
      difficulty: json['difficulty']?.toString() ?? '',
    );
  }

  final String id;
  final String text;
  final String errorLabel;
  final String subType;
  final String difficulty;
}

class SessionRecording {
  const SessionRecording({required this.sentence, required this.audioPath});

  final Sentence sentence;
  final String audioPath;
}

class SessionResult {
  const SessionResult({
    required this.sentenceId,
    required this.shownSentence,
    required this.sttText,
    required this.errorLabel,
    required this.subType,
    required this.audioPath,
    required this.exercise,
  });

  factory SessionResult.fromJson({
    required SessionRecording recording,
    required Map<String, dynamic> json,
  }) {
    return SessionResult(
      sentenceId: recording.sentence.id,
      shownSentence: recording.sentence.text,
      sttText: json['stt_text']?.toString() ?? '',
      errorLabel: json['predicted_error_label']?.toString() ?? '',
      subType: recording.sentence.subType,
      audioPath: recording.audioPath,
      exercise: ExerciseRecommendation.fromJson(
        json['exercise_recommendation'] as Map<String, dynamic>? ?? {},
      ),
    );
  }

  factory SessionResult.fromStoredJson(Map<String, dynamic> json) {
    return SessionResult(
      sentenceId: json['sentence_id']?.toString() ?? '',
      shownSentence: json['shown_sentence']?.toString() ?? '',
      sttText: json['stt_text']?.toString() ?? '',
      errorLabel: json['predicted_error_label']?.toString() ?? '',
      subType: json['sub_type']?.toString() ?? '',
      audioPath: json['audio_path']?.toString() ?? '',
      exercise: ExerciseRecommendation.fromJson(
        json['exercise_recommendation'] as Map<String, dynamic>? ?? {},
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'sentence_id': sentenceId,
        'shown_sentence': shownSentence,
        'stt_text': sttText,
        'predicted_error_label': errorLabel,
        'sub_type': subType,
        'audio_path': audioPath,
        'exercise_recommendation': exercise.toJson(),
      };

  final String sentenceId;
  final String shownSentence;
  final String sttText;
  final String errorLabel;
  final String subType;
  final String audioPath;
  final ExerciseRecommendation exercise;
}

class ExerciseRecommendation {
  const ExerciseRecommendation({
    required this.exerciseTitle,
    required this.explanation,
    required this.instruction,
    required this.example,
  });

  factory ExerciseRecommendation.fromJson(Map<String, dynamic> json) {
    return ExerciseRecommendation(
      exerciseTitle: json['exercise_title']?.toString() ?? '',
      explanation: json['explanation']?.toString() ?? '',
      instruction: json['instruction']?.toString() ?? '',
      example: json['example']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'exercise_title': exerciseTitle,
        'explanation': explanation,
        'instruction': instruction,
        'example': example,
      };

  final String exerciseTitle;
  final String explanation;
  final String instruction;
  final String example;
}

class AnalysisRecord {
  const AnalysisRecord({
    required this.id,
    required this.userId,
    required this.studentName,
    required this.date,
    required this.totalSentences,
    required this.generalComment,
    required this.dominantErrorLabel,
    required this.dominantSubType,
    required this.errorDistribution,
    required this.recommendedExercises,
    required this.shownExercise,
    required this.details,
  });

  factory AnalysisRecord.fromResults(AppUser user, List<SessionResult> results) {
    final distribution = counts(
      results
          .map((item) => item.errorLabel)
          .where((label) => label.isNotEmpty && label != 'okuma_dogru'),
    );
    final subTypes = counts(results.map((item) => item.subType).where((item) => item.isNotEmpty));
    final dominant = mostFrequent(distribution);
    final shownExercise = friendlyExerciseFor(dominant);
    final recommendations = results
        .map((item) => friendlyExerciseFor(item.errorLabel))
        .where((item) => item.isNotEmpty)
        .toSet()
        .toList();
    if (recommendations.isEmpty) {
      recommendations.add('Kısa tekrar okumalarıyla akıcılığı koru.');
    }
    final comment = dominant.isEmpty
        ? 'Bu seansta genel okuma akışı dengeli görünüyor.'
        : friendlyObservationFor(dominant, mostFrequent(subTypes));
    return AnalysisRecord(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      userId: user.id,
      studentName: user.fullName,
      date: DateTime.now(),
      totalSentences: results.length,
      generalComment: comment,
      dominantErrorLabel: dominant,
      dominantSubType: mostFrequent(subTypes),
      errorDistribution: distribution,
      recommendedExercises: recommendations,
      shownExercise: shownExercise,
      details: results,
    );
  }

  factory AnalysisRecord.fromJson(Map<String, dynamic> json) {
    return AnalysisRecord(
      id: json['id']?.toString() ?? '',
      userId: json['user_id']?.toString() ?? '',
      studentName: json['student_name']?.toString() ?? '',
      date: DateTime.tryParse(json['date']?.toString() ?? '') ?? DateTime.now(),
      totalSentences: int.tryParse(json['total_sentences']?.toString() ?? '') ?? 0,
      generalComment: json['general_comment']?.toString() ?? '',
      dominantErrorLabel: json['dominant_error_label']?.toString() ?? '',
      dominantSubType: json['dominant_sub_type']?.toString() ?? '',
      errorDistribution: (json['error_distribution'] as Map<String, dynamic>? ?? {})
          .map((key, value) => MapEntry(key, int.tryParse('$value') ?? 0)),
      recommendedExercises:
          (json['recommended_exercises'] as List<dynamic>? ?? [])
              .map((item) => item.toString())
              .toList(),
      shownExercise: json['shown_exercise']?.toString() ?? '',
      details: (json['details'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(SessionResult.fromStoredJson)
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'user_id': userId,
        'student_name': studentName,
        'date': date.toIso8601String(),
        'total_sentences': totalSentences,
        'general_comment': generalComment,
        'dominant_error_label': dominantErrorLabel,
        'dominant_sub_type': dominantSubType,
        'error_distribution': errorDistribution,
        'recommended_exercises': recommendedExercises,
        'shown_exercise': shownExercise,
        'details': details.map((item) => item.toJson()).toList(),
      };

  int get errorCount => errorDistribution.values.fold(0, (a, b) => a + b);
  int get successPercent {
    if (totalSentences == 0) return 0;
    return (((totalSentences - errorCount) / totalSentences) * 100).clamp(0, 100).round();
  }

  String get studentSummary => generalComment;

  String get teacherSummary =>
      '$studentName • $formattedDate • ${errorCount == 0 ? 'dengeli okuma' : '$errorCount noktada destek ihtiyacı'}';

  List<String> get strengths {
    final correct = totalSentences - errorCount;
    final list = <String>[
      '$totalSentences cümlelik çalışma tamamlandı.',
      'Sesli okuma kaydı düzenli şekilde alındı.',
    ];
    if (correct >= totalSentences / 2) {
      list.insert(0, 'Birçok cümlede okuma akışı korunmuş.');
    }
    return list;
  }

  List<String> get growthAreas => [
        dominantErrorLabel.isEmpty
            ? 'Okuma ritmini korumak için kısa tekrarlar yeterli görünüyor.'
            : friendlyObservationFor(dominantErrorLabel, dominantSubType),
      ];

  String get formattedDate {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$day.$month.${date.year} $hour:$minute';
  }

  final String id;
  final String userId;
  final String studentName;
  final DateTime date;
  final int totalSentences;
  final String generalComment;
  final String dominantErrorLabel;
  final String dominantSubType;
  final Map<String, int> errorDistribution;
  final List<String> recommendedExercises;
  final String shownExercise;
  final List<SessionResult> details;
}

class AnalysisStore {
  static Future<List<AnalysisRecord>> loadHistory() async {
    final storage = await SharedPreferences.getInstance();
    final raw = storage.getStringList(StorageKeys.history) ?? [];
    final records = raw
        .map((item) => AnalysisRecord.fromJson(jsonDecode(item)))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return records;
  }

  static Future<void> save(AnalysisRecord record) async {
    final records = await loadHistory();
    records.insert(0, record);
    final storage = await SharedPreferences.getInstance();
    await storage.setStringList(
      StorageKeys.history,
      records.map((item) => jsonEncode(item.toJson())).toList(),
    );
  }
}

class TrainingRecord {
  const TrainingRecord({
    required this.id,
    required this.sourceAnalysisId,
    required this.date,
    required this.exerciseTitle,
    required this.targetArea,
    required this.errorLabel,
    required this.subType,
    required this.correct,
    required this.wrong,
    required this.answers,
  });

  factory TrainingRecord.fromJson(Map<String, dynamic> json) {
    return TrainingRecord(
      id: json['id']?.toString() ?? '',
      sourceAnalysisId: json['source_analysis_id']?.toString() ?? '',
      date: DateTime.tryParse(json['date']?.toString() ?? '') ?? DateTime.now(),
      exerciseTitle: json['exercise_title']?.toString() ?? '',
      targetArea: json['target_area']?.toString() ?? '',
      errorLabel: json['error_label']?.toString() ?? '',
      subType: json['sub_type']?.toString() ?? '',
      correct: int.tryParse(json['correct']?.toString() ?? '') ?? 0,
      wrong: int.tryParse(json['wrong']?.toString() ?? '') ?? 0,
      answers: (json['answers'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(TrainingAnswer.fromJson)
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'source_analysis_id': sourceAnalysisId,
        'date': date.toIso8601String(),
        'exercise_title': exerciseTitle,
        'target_area': targetArea,
        'error_label': errorLabel,
        'sub_type': subType,
        'correct': correct,
        'wrong': wrong,
        'answers': answers.map((item) => item.toJson()).toList(),
      };

  int get successPercent {
    final total = max(1, correct + wrong);
    return ((correct / total) * 100).round();
  }

  String get formattedDate {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$day.$month.${date.year} $hour:$minute';
  }

  final String id;
  final String sourceAnalysisId;
  final DateTime date;
  final String exerciseTitle;
  final String targetArea;
  final String errorLabel;
  final String subType;
  final int correct;
  final int wrong;
  final List<TrainingAnswer> answers;
}

class TrainingAnswer {
  const TrainingAnswer({
    required this.question,
    required this.selectedAnswer,
    required this.correctAnswer,
    required this.isCorrect,
    required this.attempts,
  });

  factory TrainingAnswer.fromJson(Map<String, dynamic> json) {
    return TrainingAnswer(
      question: json['question']?.toString() ?? '',
      selectedAnswer: json['selected_answer']?.toString() ?? '',
      correctAnswer: json['correct_answer']?.toString() ?? '',
      isCorrect: json['is_correct'] == true,
      attempts: int.tryParse(json['attempts']?.toString() ?? '') ?? 1,
    );
  }

  Map<String, dynamic> toJson() => {
        'question': question,
        'selected_answer': selectedAnswer,
        'correct_answer': correctAnswer,
        'is_correct': isCorrect,
        'attempts': attempts,
      };

  final String question;
  final String selectedAnswer;
  final String correctAnswer;
  final bool isCorrect;
  final int attempts;
}

class TrainingStore {
  static Future<List<TrainingRecord>> loadHistory() async {
    final storage = await SharedPreferences.getInstance();
    final raw = storage.getStringList(StorageKeys.trainingHistory) ?? [];
    final records = raw
        .map((item) => TrainingRecord.fromJson(jsonDecode(item)))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return records;
  }

  static Future<void> save(TrainingRecord record) async {
    final records = await loadHistory();
    records.insert(0, record);
    final storage = await SharedPreferences.getInstance();
    await storage.setStringList(
      StorageKeys.trainingHistory,
      records.map((item) => jsonEncode(item.toJson())).toList(),
    );
  }
}

class ProgressStats {
  const ProgressStats({
    this.xp = 0,
    this.streak = 0,
    this.lastActiveDate = '',
    this.badges = const [],
  });

  factory ProgressStats.fromJson(Map<String, dynamic> json) {
    return ProgressStats(
      xp: int.tryParse(json['xp']?.toString() ?? '') ?? 0,
      streak: int.tryParse(json['streak']?.toString() ?? '') ?? 0,
      lastActiveDate: json['last_active_date']?.toString() ?? '',
      badges: (json['badges'] as List<dynamic>? ?? [])
          .map((item) => item.toString())
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'xp': xp,
        'streak': streak,
        'last_active_date': lastActiveDate,
        'badges': badges,
      };

  int get level => max(1, (xp ~/ 100) + 1);

  ProgressStats copyWith({
    int? xp,
    int? streak,
    String? lastActiveDate,
    List<String>? badges,
  }) {
    return ProgressStats(
      xp: xp ?? this.xp,
      streak: streak ?? this.streak,
      lastActiveDate: lastActiveDate ?? this.lastActiveDate,
      badges: badges ?? this.badges,
    );
  }

  final int xp;
  final int streak;
  final String lastActiveDate;
  final List<String> badges;
}

class ProgressStore {
  static Future<ProgressStats> load() async {
    final storage = await SharedPreferences.getInstance();
    final raw = storage.getString(StorageKeys.progress);
    return raw == null ? const ProgressStats() : ProgressStats.fromJson(jsonDecode(raw));
  }

  static Future<void> save(ProgressStats stats) async {
    final storage = await SharedPreferences.getInstance();
    await storage.setString(StorageKeys.progress, jsonEncode(stats.toJson()));
  }

  static Future<void> addAnalysis(AnalysisRecord record) async {
    await _addActivity(35 + record.successPercent ~/ 4);
  }

  static Future<void> addTraining(TrainingRecord record) async {
    await _addActivity(20 + record.successPercent ~/ 5);
  }

  static Future<void> _addActivity(int xpGain) async {
    final current = await load();
    final today = dateKey(DateTime.now());
    final yesterday = dateKey(DateTime.now().subtract(const Duration(days: 1)));
    final streak = current.lastActiveDate == today
        ? current.streak
        : current.lastActiveDate == yesterday
            ? current.streak + 1
            : 1;
    final badges = {...current.badges};
    final newXp = current.xp + xpGain;
    if (streak >= 3) badges.add('3 Günlük Seri');
    if (streak >= 7) badges.add('7 Günlük Seri');
    if (newXp >= 250) badges.add('Çalışkan Okur');
    if (newXp >= 500) badges.add('Antrenman Ustası');
    await save(
      current.copyWith(
        xp: newXp,
        streak: streak,
        lastActiveDate: today,
        badges: badges.toList(),
      ),
    );
  }
}

class AuthStore {
  static Future<List<AppUser>> users() async {
    final storage = await SharedPreferences.getInstance();
    final raw = storage.getStringList(StorageKeys.users) ?? [];
    return raw.map((item) => AppUser.fromJson(jsonDecode(item))).toList();
  }

  static Future<AppUser?> currentUser() async {
    final storage = await SharedPreferences.getInstance();
    final raw = storage.getString(StorageKeys.currentUser);
    return raw == null ? null : AppUser.fromJson(jsonDecode(raw));
  }

  static Future<void> register({
    required String email,
    required String password,
    required String fullName,
    required String age,
    required String grade,
    required String educationLevel,
    required UserType type,
  }) async {
    final all = await users();
    if (all.any((item) => item.email.toLowerCase() == email.toLowerCase())) {
      throw 'Bu e-posta ile kayıt var.';
    }
    final user = AppUser(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      email: email,
      password: password,
      fullName: fullName,
      age: age,
      grade: grade,
      educationLevel: educationLevel,
      type: type,
    );
    all.add(user);
    final storage = await SharedPreferences.getInstance();
    await storage.setStringList(
      StorageKeys.users,
      all.map((item) => jsonEncode(item.toJson())).toList(),
    );
    await storage.setString(StorageKeys.currentUser, jsonEncode(user.toJson()));
  }

  static Future<void> login(String email, String password) async {
    final all = await users();
    final matches = all.where(
      (item) =>
          item.email.toLowerCase() == email.toLowerCase() &&
          item.password == password,
    );
    if (matches.isEmpty) throw 'E-posta veya şifre hatalı.';
    final storage = await SharedPreferences.getInstance();
    await storage.setString(StorageKeys.currentUser, jsonEncode(matches.first.toJson()));
  }

  static Future<void> updateCurrentUser(AppUser user) async {
    final all = await users();
    final updated = all.map((item) => item.id == user.id ? user : item).toList();
    final storage = await SharedPreferences.getInstance();
    await storage.setStringList(
      StorageKeys.users,
      updated.map((item) => jsonEncode(item.toJson())).toList(),
    );
    await storage.setString(StorageKeys.currentUser, jsonEncode(user.toJson()));
  }

  static Future<void> logout() async {
    final storage = await SharedPreferences.getInstance();
    await storage.remove(StorageKeys.currentUser);
  }
}

enum UserType { student, teacher }

class AppUser {
  const AppUser({
    required this.id,
    required this.email,
    required this.password,
    required this.fullName,
    required this.age,
    required this.grade,
    required this.educationLevel,
    required this.type,
  });

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      id: json['id']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      password: json['password']?.toString() ?? '',
      fullName: json['full_name']?.toString() ?? '',
      age: json['age']?.toString() ?? '',
      grade: json['grade']?.toString() ?? '',
      educationLevel:
          json['education_level']?.toString() ?? EducationLevels.primary,
      type: json['user_type'] == 'teacher' ? UserType.teacher : UserType.student,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        'password': password,
        'full_name': fullName,
        'age': age,
        'grade': grade,
        'education_level': educationLevel,
        'user_type': type == UserType.teacher ? 'teacher' : 'student',
      };

  AppUser copyWith({
    String? fullName,
    String? age,
    String? grade,
    String? educationLevel,
  }) {
    return AppUser(
      id: id,
      email: email,
      password: password,
      fullName: fullName ?? this.fullName,
      age: age ?? this.age,
      grade: grade ?? this.grade,
      educationLevel: educationLevel ?? this.educationLevel,
      type: type,
    );
  }

  String get firstName => fullName.trim().split(' ').first;

  final String id;
  final String email;
  final String password;
  final String fullName;
  final String age;
  final String grade;
  final String educationLevel;
  final UserType type;

  bool get isAcademic => EducationLevels.isAcademic(educationLevel);
}

enum ExerciseType {
  missingLetter,
  chooseLetter,
  orderLetters,
  extraLetter,
  similarWord,
  listenAndChoose,
  completeWord,
  dragLetter;

  String get title {
    switch (this) {
      case ExerciseType.missingLetter:
        return 'Eksik Harfi Tamamla';
      case ExerciseType.chooseLetter:
        return 'Doğru Harfi Seç';
      case ExerciseType.orderLetters:
        return 'Harfleri Sırala';
      case ExerciseType.extraLetter:
        return 'Fazla Harfi Bul';
      case ExerciseType.similarWord:
        return 'Benzer Kelimeyi Ayırt Et';
      case ExerciseType.listenAndChoose:
        return 'Duy ve Seç';
      case ExerciseType.completeWord:
        return 'Kelimeyi Tamamla';
      case ExerciseType.dragLetter:
        return 'Sürükle Bırak Harf';
    }
  }

  String get description {
    switch (this) {
      case ExerciseType.missingLetter:
        return 'Boş kalan harfi bul.';
      case ExerciseType.chooseLetter:
        return 'Benzer harfler arasından doğru olanı seç.';
      case ExerciseType.orderLetters:
        return 'Karışan harfleri doğru sıraya koy.';
      case ExerciseType.extraLetter:
        return 'Kelimedeki fazla kısmı fark et.';
      case ExerciseType.similarWord:
        return 'Cümleye en uygun kelimeyi seç.';
      case ExerciseType.listenAndChoose:
        return 'Yönergeyi dinle ve doğru seçeneğe dokun.';
      case ExerciseType.completeWord:
        return 'Kelimenin eksik bölümünü tamamla.';
      case ExerciseType.dragLetter:
        return 'Harfi boşluğa sürükle.';
    }
  }

  IconData get icon {
    switch (this) {
      case ExerciseType.missingLetter:
        return Icons.text_fields;
      case ExerciseType.chooseLetter:
        return Icons.touch_app;
      case ExerciseType.orderLetters:
        return Icons.sort_by_alpha;
      case ExerciseType.extraLetter:
        return Icons.search;
      case ExerciseType.similarWord:
        return Icons.compare_arrows;
      case ExerciseType.listenAndChoose:
        return Icons.hearing;
      case ExerciseType.completeWord:
        return Icons.edit;
      case ExerciseType.dragLetter:
        return Icons.drag_indicator;
    }
  }

  Color get color {
    switch (this) {
      case ExerciseType.missingLetter:
      case ExerciseType.completeWord:
        return AppColors.green;
      case ExerciseType.chooseLetter:
      case ExerciseType.similarWord:
        return AppColors.blue;
      case ExerciseType.orderLetters:
      case ExerciseType.dragLetter:
        return AppColors.purple;
      case ExerciseType.extraLetter:
      case ExerciseType.listenAndChoose:
        return AppColors.pink;
    }
  }

  static ExerciseType fromErrorLabel(String label) {
    switch (label) {
      case 'harf_atlama':
        return ExerciseType.missingLetter;
      case 'harf_ekleme':
        return ExerciseType.extraLetter;
      case 'harf_yer_degistirme':
        return ExerciseType.orderLetters;
      case 'kelime_degistirme':
        return ExerciseType.similarWord;
      case 'harf_degistirme':
      default:
        return ExerciseType.chooseLetter;
    }
  }
}

class ExerciseQuestion {
  const ExerciseQuestion({
    required this.instruction,
    required this.prompt,
    required this.options,
    required this.answer,
    this.spokenText,
    this.dragAnswer = false,
  });

  final String instruction;
  final String prompt;
  final List<String> options;
  final String answer;
  final String? spokenText;
  final bool dragAnswer;

  String get spokenTarget {
    if (spokenText != null) return spokenText!;
    return prompt
        .replaceFirst('Sesli yönerge:', '')
        .trim()
        .replaceAll('_', ' boşluk ');
  }
}

class ExerciseFactory {
  static List<String> distractorsFor(ExerciseType type) {
    switch (type) {
      case ExerciseType.missingLetter:
      case ExerciseType.chooseLetter:
      case ExerciseType.completeWord:
      case ExerciseType.dragLetter:
        return const ['b', 'd', 'p', 't', 'k', 'g', 's', 'ş', 'ç', 'z', 'f', 'v'];
      case ExerciseType.orderLetters:
        return const ['kitap', 'kalem', 'defter', 'domates', 'şemsiye', 'servis'];
      case ExerciseType.extraLetter:
        return const ['ka', 'de', 'em', 'ap', 'ta', 'li', 'si', 'ye'];
      case ExerciseType.similarWord:
      case ExerciseType.listenAndChoose:
        return const [
          'kitap',
          'kalem',
          'defter',
          'domates',
          'marul',
          'çocuk',
          'öğretmen',
          'şemsiye',
          'pencere',
          'zeytin',
        ];
    }
  }

  static List<ExerciseQuestion> personalizedQuestions({
    required ExerciseType type,
    String? errorLabel,
    String? subType,
  }) {
    final all = questions(type);
    final priority = <ExerciseQuestion>[];
    if ((errorLabel ?? '').contains('harf_yer') || (subType ?? '').contains('sıra')) {
      priority.addAll(questions(ExerciseType.orderLetters));
    }
    if ((errorLabel ?? '').contains('harf_atlama')) {
      priority.addAll(questions(ExerciseType.missingLetter));
    }
    if ((errorLabel ?? '').contains('harf_ekleme')) {
      priority.addAll(questions(ExerciseType.extraLetter));
    }
    if ((errorLabel ?? '').contains('kelime')) {
      priority.addAll(questions(ExerciseType.similarWord));
    }
    final merged = [...priority, ...all];
    final unique = <String, ExerciseQuestion>{};
    for (final question in merged) {
      unique['${question.instruction}|${question.prompt}|${question.answer}'] = question;
    }
    return unique.values.take(10).toList();
  }

  static List<ExerciseQuestion> questions(ExerciseType type) {
    switch (type) {
      case ExerciseType.missingLetter:
        return _withGeneratedExamples(type, const [
          ExerciseQuestion(
            instruction: 'Eksik harfi tamamla',
            prompt: 'de_ter',
            options: ['f', 't', 'd'],
            answer: 'f',
          ),
          ExerciseQuestion(
            instruction: 'Eksik harfi tamamla',
            prompt: 'ki_ap',
            options: ['t', 'p', 'b'],
            answer: 't',
          ),
          ExerciseQuestion(
            instruction: 'Eksik harfi tamamla',
            prompt: 'masa_',
            options: ['a', 'e', 'ı'],
            answer: 'a',
          ),
          ExerciseQuestion(
            instruction: 'Eksik harfi tamamla',
            prompt: 'çocu_',
            options: ['k', 't', 'p'],
            answer: 'k',
          ),
          ExerciseQuestion(
            instruction: 'Eksik harfi tamamla',
            prompt: 'öğrenc_',
            options: ['i', 'ı', 'e'],
            answer: 'i',
          ),
          ExerciseQuestion(
            instruction: 'Eksik harfi tamamla',
            prompt: '_alem',
            options: ['k', 'd', 'p'],
            answer: 'k',
          ),
          ExerciseQuestion(
            instruction: 'Eksik harfi tamamla',
            prompt: 'barda_',
            options: ['k', 't', 'p'],
            answer: 'k',
          ),
          ExerciseQuestion(
            instruction: 'Eksik harfi tamamla',
            prompt: 'şemsi_e',
            options: ['y', 'r', 'l'],
            answer: 'y',
          ),
          ExerciseQuestion(
            instruction: 'Eksik harfi tamamla',
            prompt: 'pence_e',
            options: ['r', 'l', 'n'],
            answer: 'r',
          ),
          ExerciseQuestion(
            instruction: 'Eksik harfi tamamla',
            prompt: 'domate_',
            options: ['s', 'z', 'ş'],
            answer: 's',
          ),
        ]);
      case ExerciseType.chooseLetter:
        return _withGeneratedExamples(type, const [
          ExerciseQuestion(
            instruction: 'Doğru harfi seç',
            prompt: '_adem',
            options: ['b', 'd', 'p'],
            answer: 'b',
          ),
          ExerciseQuestion(
            instruction: 'Doğru harfi seç',
            prompt: '_efter',
            options: ['d', 'b', 'p'],
            answer: 'd',
          ),
          ExerciseQuestion(
            instruction: 'Doğru harfi seç',
            prompt: '_azar',
            options: ['p', 'b', 'd'],
            answer: 'p',
          ),
          ExerciseQuestion(
            instruction: 'Doğru harfi seç',
            prompt: '_omates',
            options: ['d', 'b', 'p'],
            answer: 'd',
          ),
          ExerciseQuestion(
            instruction: 'Doğru harfi seç',
            prompt: '_avuk',
            options: ['t', 'd', 'b'],
            answer: 't',
          ),
          ExerciseQuestion(
            instruction: 'Doğru harfi seç',
            prompt: '_ahçe',
            options: ['b', 'd', 'p'],
            answer: 'b',
          ),
          ExerciseQuestion(
            instruction: 'Doğru harfi seç',
            prompt: '_apı',
            options: ['k', 'g', 't'],
            answer: 'k',
          ),
          ExerciseQuestion(
            instruction: 'Doğru harfi seç',
            prompt: '_ınıf',
            options: ['s', 'z', 'ş'],
            answer: 's',
          ),
          ExerciseQuestion(
            instruction: 'Doğru harfi seç',
            prompt: '_eytin',
            options: ['z', 's', 'c'],
            answer: 'z',
          ),
          ExerciseQuestion(
            instruction: 'Doğru harfi seç',
            prompt: '_ocuk',
            options: ['ç', 'c', 'ş'],
            answer: 'ç',
          ),
        ]);
      case ExerciseType.orderLetters:
        return _withGeneratedExamples(type, const [
          ExerciseQuestion(
            instruction: 'Kelimeyi doğru sıraya koy',
            prompt: 'kipat',
            options: ['kitap', 'kipat', 'katip'],
            answer: 'kitap',
          ),
          ExerciseQuestion(
            instruction: 'Kelimeyi doğru sıraya koy',
            prompt: 'kamle',
            options: ['kalem', 'kamle', 'kelam'],
            answer: 'kalem',
          ),
          ExerciseQuestion(
            instruction: 'Kelimeyi doğru sıraya koy',
            prompt: 'tefter',
            options: ['defter', 'tefter', 'terdef'],
            answer: 'defter',
          ),
          ExerciseQuestion(
            instruction: 'Kelimeyi doğru sıraya koy',
            prompt: 'şemşiye',
            options: ['şemsiye', 'şemşiye', 'şimseye'],
            answer: 'şemsiye',
          ),
          ExerciseQuestion(
            instruction: 'Kelimeyi doğru sıraya koy',
            prompt: 'potrakal',
            options: ['portakal', 'potrakal', 'protakal'],
            answer: 'portakal',
          ),
          ExerciseQuestion(
            instruction: 'Kelimeyi doğru sıraya koy',
            prompt: 'çigzi',
            options: ['çizgi', 'çigzi', 'gizçi'],
            answer: 'çizgi',
          ),
          ExerciseQuestion(
            instruction: 'Kelimeyi doğru sıraya koy',
            prompt: 'sorfayı',
            options: ['sofrayı', 'sorfayı', 'forsayı'],
            answer: 'sofrayı',
          ),
          ExerciseQuestion(
            instruction: 'Kelimeyi doğru sıraya koy',
            prompt: 'sevrisi',
            options: ['servisi', 'sevrisi', 'sirvesi'],
            answer: 'servisi',
          ),
          ExerciseQuestion(
            instruction: 'Kelimeyi doğru sıraya koy',
            prompt: 'tabelt',
            options: ['tablet', 'tabelt', 'beltat'],
            answer: 'tablet',
          ),
          ExerciseQuestion(
            instruction: 'Kelimeyi doğru sıraya koy',
            prompt: 'uyulama',
            options: ['uygulama', 'uyulama', 'ulamagu'],
            answer: 'uygulama',
          ),
        ]);
      case ExerciseType.extraLetter:
        return _withGeneratedExamples(type, const [
          ExerciseQuestion(
            instruction: 'Fazla harfi bul',
            prompt: 'kaleem',
            options: ['e', 'a', 'l'],
            answer: 'e',
          ),
          ExerciseQuestion(
            instruction: 'Fazla harfi bul',
            prompt: 'kitaap',
            options: ['a', 'i', 't'],
            answer: 'a',
          ),
          ExerciseQuestion(
            instruction: 'Fazla harfi bul',
            prompt: 'defteer',
            options: ['e', 'd', 'r'],
            answer: 'e',
          ),
          ExerciseQuestion(
            instruction: 'Fazla harfi bul',
            prompt: 'çocuuk',
            options: ['u', 'ç', 'k'],
            answer: 'u',
          ),
          ExerciseQuestion(
            instruction: 'Fazla harfi bul',
            prompt: 'domatess',
            options: ['s', 'd', 'm'],
            answer: 's',
          ),
          ExerciseQuestion(
            instruction: 'Fazla harfi bul',
            prompt: 'şemsiyee',
            options: ['e', 'ş', 'y'],
            answer: 'e',
          ),
          ExerciseQuestion(
            instruction: 'Fazla harfi bul',
            prompt: 'penceree',
            options: ['e', 'p', 'r'],
            answer: 'e',
          ),
          ExerciseQuestion(
            instruction: 'Fazla harfi bul',
            prompt: 'sınııf',
            options: ['ı', 's', 'f'],
            answer: 'ı',
          ),
          ExerciseQuestion(
            instruction: 'Fazla harfi bul',
            prompt: 'serviss',
            options: ['s', 'e', 'v'],
            answer: 's',
          ),
          ExerciseQuestion(
            instruction: 'Fazla harfi bul',
            prompt: 'tabakk',
            options: ['k', 't', 'b'],
            answer: 'k',
          ),
        ]);
      case ExerciseType.similarWord:
        return _withGeneratedExamples(type, const [
          ExerciseQuestion(
            instruction: 'Cümleye uygun kelimeyi seç',
            prompt: 'Bahçede çocuklar ... oynuyordu',
            options: ['oyun', 'uyku', 'okul'],
            answer: 'oyun',
          ),
          ExerciseQuestion(
            instruction: 'Cümleye uygun kelimeyi seç',
            prompt: 'Pazardan domates ve ... aldı',
            options: ['marul', 'masa', 'motor'],
            answer: 'marul',
          ),
          ExerciseQuestion(
            instruction: 'Cümleye uygun kelimeyi seç',
            prompt: 'Defterimi çantadan ...',
            options: ['çıkardım', 'çizdim', 'kırdım'],
            answer: 'çıkardım',
          ),
          ExerciseQuestion(
            instruction: 'Cümleye uygun kelimeyi seç',
            prompt: 'Öğretmen tahtaya ... yazdı',
            options: ['kelimeler', 'kalemler', 'kediler'],
            answer: 'kelimeler',
          ),
          ExerciseQuestion(
            instruction: 'Cümleye uygun kelimeyi seç',
            prompt: 'Yağmur başlayınca ... açtım',
            options: ['şemsiyemi', 'çantamı', 'defterimi'],
            answer: 'şemsiyemi',
          ),
          ExerciseQuestion(
            instruction: 'Cümleye uygun kelimeyi seç',
            prompt: 'Kütüphanede sessiz bir ... oturdum',
            options: ['köşede', 'bahçede', 'pazarda'],
            answer: 'köşede',
          ),
          ExerciseQuestion(
            instruction: 'Cümleye uygun kelimeyi seç',
            prompt: 'Sabah kahvaltıda yumurta ve ... yedim',
            options: ['peynir', 'perde', 'pazar'],
            answer: 'peynir',
          ),
          ExerciseQuestion(
            instruction: 'Cümleye uygun kelimeyi seç',
            prompt: 'Çocuk kırmızı ... uçurdu',
            options: ['uçurtma', 'tabak', 'musluk'],
            answer: 'uçurtma',
          ),
          ExerciseQuestion(
            instruction: 'Cümleye uygun kelimeyi seç',
            prompt: 'Şoför durağa yaklaşınca ...',
            options: ['yavaşladı', 'boyadı', 'topladı'],
            answer: 'yavaşladı',
          ),
          ExerciseQuestion(
            instruction: 'Cümleye uygun kelimeyi seç',
            prompt: 'Annem perdeyi açıp odayı ...',
            options: ['havalandırdı', 'tamir etti', 'uçurdu'],
            answer: 'havalandırdı',
          ),
        ]);
      case ExerciseType.listenAndChoose:
        return _withGeneratedExamples(type, const [
          ExerciseQuestion(
            instruction: 'Duy ve doğru kelimeyi seç',
            prompt: 'Sesli yönerge: kitap',
            options: ['kitap', 'kipat', 'katip'],
            answer: 'kitap',
          ),
          ExerciseQuestion(
            instruction: 'Duy ve doğru kelimeyi seç',
            prompt: 'Sesli yönerge: defter',
            options: ['tefter', 'defter', 'dafter'],
            answer: 'defter',
          ),
          ExerciseQuestion(
            instruction: 'Duy ve doğru kelimeyi seç',
            prompt: 'Sesli yönerge: kalem',
            options: ['kalem', 'kamle', 'kelam'],
            answer: 'kalem',
            spokenText: 'kalem',
          ),
          ExerciseQuestion(
            instruction: 'Duy ve doğru kelimeyi seç',
            prompt: 'Sesli yönerge: domates',
            options: ['domates', 'tomates', 'damotes'],
            answer: 'domates',
            spokenText: 'domates',
          ),
          ExerciseQuestion(
            instruction: 'Duy ve doğru kelimeyi seç',
            prompt: 'Sesli yönerge: çocuk',
            options: ['çocuk', 'cocuk', 'çocık'],
            answer: 'çocuk',
            spokenText: 'çocuk',
          ),
          ExerciseQuestion(
            instruction: 'Duy ve doğru kelimeyi seç',
            prompt: 'Sesli yönerge: öğretmen',
            options: ['öğretmen', 'öğetmen', 'ögretmen'],
            answer: 'öğretmen',
            spokenText: 'öğretmen',
          ),
          ExerciseQuestion(
            instruction: 'Duy ve doğru kelimeyi seç',
            prompt: 'Sesli yönerge: pencere',
            options: ['pencere', 'bencere', 'pençere'],
            answer: 'pencere',
            spokenText: 'pencere',
          ),
          ExerciseQuestion(
            instruction: 'Duy ve doğru kelimeyi seç',
            prompt: 'Sesli yönerge: şemsiye',
            options: ['şemsiye', 'şemşiye', 'semşiye'],
            answer: 'şemsiye',
            spokenText: 'şemsiye',
          ),
          ExerciseQuestion(
            instruction: 'Duy ve doğru kelimeyi seç',
            prompt: 'Sesli yönerge: zeytin',
            options: ['zeytin', 'zeynit', 'seytin'],
            answer: 'zeytin',
            spokenText: 'zeytin',
          ),
          ExerciseQuestion(
            instruction: 'Duy ve doğru kelimeyi seç',
            prompt: 'Sesli yönerge: kitapçı',
            options: ['kitapçı', 'kipabçı', 'kitapcı'],
            answer: 'kitapçı',
            spokenText: 'kitapçı',
          ),
        ]);
      case ExerciseType.completeWord:
        return _withGeneratedExamples(type, const [
          ExerciseQuestion(
            instruction: 'Kelimeyi tamamla',
            prompt: 'öğren_i',
            options: ['c', 'ç', 't'],
            answer: 'c',
          ),
          ExerciseQuestion(
            instruction: 'Kelimeyi tamamla',
            prompt: 'şem_iye',
            options: ['s', 'ş', 'r'],
            answer: 'ş',
          ),
          ExerciseQuestion(
            instruction: 'Kelimeyi tamamla',
            prompt: 'ö_retmen',
            options: ['ğ', 'g', 'k'],
            answer: 'ğ',
          ),
          ExerciseQuestion(
            instruction: 'Kelimeyi tamamla',
            prompt: 'ça_ta',
            options: ['n', 'm', 'l'],
            answer: 'n',
          ),
          ExerciseQuestion(
            instruction: 'Kelimeyi tamamla',
            prompt: 'karde_im',
            options: ['ş', 's', 'ç'],
            answer: 'ş',
          ),
          ExerciseQuestion(
            instruction: 'Kelimeyi tamamla',
            prompt: 'bah_e',
            options: ['ç', 'c', 'ş'],
            answer: 'ç',
          ),
          ExerciseQuestion(
            instruction: 'Kelimeyi tamamla',
            prompt: 'sını_',
            options: ['f', 'v', 'p'],
            answer: 'f',
          ),
          ExerciseQuestion(
            instruction: 'Kelimeyi tamamla',
            prompt: 'yo_urt',
            options: ['ğ', 'g', 'k'],
            answer: 'ğ',
          ),
          ExerciseQuestion(
            instruction: 'Kelimeyi tamamla',
            prompt: 'uçurt_a',
            options: ['m', 'n', 'l'],
            answer: 'm',
          ),
          ExerciseQuestion(
            instruction: 'Kelimeyi tamamla',
            prompt: 'muslu_',
            options: ['k', 'g', 't'],
            answer: 'k',
          ),
        ]);
      case ExerciseType.dragLetter:
        return _withGeneratedExamples(type, const [
          ExerciseQuestion(
            instruction: 'Harfi boşluğa sürükle',
            prompt: '_alem',
            options: ['k', 'd', 'p'],
            answer: 'k',
            dragAnswer: true,
          ),
          ExerciseQuestion(
            instruction: 'Harfi boşluğa sürükle',
            prompt: '_omates',
            options: ['d', 't', 'b'],
            answer: 'd',
            dragAnswer: true,
          ),
          ExerciseQuestion(
            instruction: 'Harfi boşluğa sürükle',
            prompt: '_efter',
            options: ['d', 't', 'b'],
            answer: 'd',
            dragAnswer: true,
          ),
          ExerciseQuestion(
            instruction: 'Harfi boşluğa sürükle',
            prompt: '_itap',
            options: ['k', 'g', 't'],
            answer: 'k',
            dragAnswer: true,
          ),
          ExerciseQuestion(
            instruction: 'Harfi boşluğa sürükle',
            prompt: '_ahçe',
            options: ['b', 'd', 'p'],
            answer: 'b',
            dragAnswer: true,
          ),
          ExerciseQuestion(
            instruction: 'Harfi boşluğa sürükle',
            prompt: '_emsiye',
            options: ['ş', 's', 'ç'],
            answer: 'ş',
            dragAnswer: true,
          ),
          ExerciseQuestion(
            instruction: 'Harfi boşluğa sürükle',
            prompt: '_ocuk',
            options: ['ç', 'c', 's'],
            answer: 'ç',
            dragAnswer: true,
          ),
          ExerciseQuestion(
            instruction: 'Harfi boşluğa sürükle',
            prompt: '_eytin',
            options: ['z', 's', 'c'],
            answer: 'z',
            dragAnswer: true,
          ),
          ExerciseQuestion(
            instruction: 'Harfi boşluğa sürükle',
            prompt: '_encere',
            options: ['p', 'b', 'd'],
            answer: 'p',
            dragAnswer: true,
          ),
          ExerciseQuestion(
            instruction: 'Harfi boşluğa sürükle',
            prompt: '_ınıf',
            options: ['s', 'ş', 'z'],
            answer: 's',
            dragAnswer: true,
          ),
        ]);
    }
  }

  static List<ExerciseQuestion> _withGeneratedExamples(
    ExerciseType type,
    List<ExerciseQuestion> base,
  ) {
    final extras = switch (type) {
      ExerciseType.missingLetter => [..._missingLetterExtras, ..._missingLetterMore],
      ExerciseType.chooseLetter => [..._chooseLetterExtras, ..._chooseLetterMore],
      ExerciseType.orderLetters => [..._orderLettersExtras, ..._orderLettersMore],
      ExerciseType.extraLetter => [..._extraLetterExtras, ..._extraLetterMore],
      ExerciseType.similarWord => [..._similarWordExtras, ..._similarWordMore],
      ExerciseType.listenAndChoose => [..._listenAndChooseExtras, ..._listenAndChooseMore],
      ExerciseType.completeWord => [
          ..._completeWordSyllableQuestions,
          ..._completeWordSyllableMore,
        ],
      ExerciseType.dragLetter => [..._dragLetterExtras, ..._dragLetterMore],
    };
    final source = type == ExerciseType.completeWord ? extras : [...base, ...extras];
    final unique = <String, ExerciseQuestion>{};
    for (final question in source) {
      unique['${question.instruction}|${question.prompt}|${question.answer}'] = question;
    }
    return unique.values.take(30).toList();
  }

  static const _missingLetterExtras = [
    ExerciseQuestion(
      instruction: 'Eksik harfi tamamla',
      prompt: 'ka_em',
      options: ['l', 'r', 'n', 'm'],
      answer: 'l',
    ),
    ExerciseQuestion(
      instruction: 'Eksik harfi tamamla',
      prompt: 'ba_çe',
      options: ['h', 'k', 'g', 'p'],
      answer: 'h',
    ),
    ExerciseQuestion(
      instruction: 'Eksik harfi tamamla',
      prompt: 'mar_l',
      options: ['u', 'ü', 'o', 'a'],
      answer: 'u',
    ),
    ExerciseQuestion(
      instruction: 'Eksik harfi tamamla',
      prompt: 'ze_tin',
      options: ['y', 'r', 'l', 'n'],
      answer: 'y',
    ),
    ExerciseQuestion(
      instruction: 'Eksik harfi tamamla',
      prompt: 'ser_is',
      options: ['v', 'f', 'b', 'p'],
      answer: 'v',
    ),
    ExerciseQuestion(
      instruction: 'Eksik harfi tamamla',
      prompt: 'ta_ta',
      options: ['h', 'k', 'g', 'l'],
      answer: 'h',
    ),
    ExerciseQuestion(
      instruction: 'Eksik harfi tamamla',
      prompt: 'per_e',
      options: ['d', 't', 'b', 'p'],
      answer: 'd',
    ),
    ExerciseQuestion(
      instruction: 'Eksik harfi tamamla',
      prompt: 'ki_apçı',
      options: ['t', 'd', 'p', 'k'],
      answer: 't',
    ),
    ExerciseQuestion(
      instruction: 'Eksik harfi tamamla',
      prompt: 'yoğu_t',
      options: ['r', 'l', 'n', 'm'],
      answer: 'r',
    ),
    ExerciseQuestion(
      instruction: 'Eksik harfi tamamla',
      prompt: 'uçur_ma',
      options: ['t', 'd', 'k', 'p'],
      answer: 't',
    ),
  ];

  static const _chooseLetterExtras = [
    ExerciseQuestion(
      instruction: 'Doğru harfi seç',
      prompt: '_alık',
      options: ['b', 'd', 'p', 'q'],
      answer: 'b',
    ),
    ExerciseQuestion(
      instruction: 'Doğru harfi seç',
      prompt: '_olap',
      options: ['d', 'b', 'p', 'q'],
      answer: 'd',
    ),
    ExerciseQuestion(
      instruction: 'Doğru harfi seç',
      prompt: '_eynir',
      options: ['p', 'b', 'd', 'q'],
      answer: 'p',
    ),
    ExerciseQuestion(
      instruction: 'Doğru harfi seç',
      prompt: '_abak',
      options: ['t', 'd', 'b', 'p'],
      answer: 't',
    ),
    ExerciseQuestion(
      instruction: 'Doğru harfi seç',
      prompt: '_alem',
      options: ['k', 'g', 't', 'd'],
      answer: 'k',
    ),
    ExerciseQuestion(
      instruction: 'Doğru harfi seç',
      prompt: '_üneş',
      options: ['g', 'k', 'd', 't'],
      answer: 'g',
    ),
    ExerciseQuestion(
      instruction: 'Doğru harfi seç',
      prompt: '_andalye',
      options: ['s', 'z', 'ş', 'c'],
      answer: 's',
    ),
    ExerciseQuestion(
      instruction: 'Doğru harfi seç',
      prompt: '_ilgi',
      options: ['b', 'd', 'p', 'q'],
      answer: 'b',
    ),
    ExerciseQuestion(
      instruction: 'Doğru harfi seç',
      prompt: '_anta',
      options: ['ç', 'c', 'ş', 's'],
      answer: 'ç',
    ),
    ExerciseQuestion(
      instruction: 'Doğru harfi seç',
      prompt: '_emsiye',
      options: ['ş', 's', 'ç', 'z'],
      answer: 'ş',
    ),
  ];

  static const _completeWordSyllableQuestions = [
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'şem__ye',
      options: ['si', 'şi', 'se', 'ye'],
      answer: 'si',
      spokenText: 'şemsiye',
    ),
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'do__tes',
      options: ['ma', 'me', 'mo', 'mi'],
      answer: 'ma',
      spokenText: 'domates',
    ),
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'ki__çı',
      options: ['tap', 'pat', 'pit', 'tip'],
      answer: 'tap',
      spokenText: 'kitapçı',
    ),
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'pen__re',
      options: ['ce', 'çe', 'se', 'ze'],
      answer: 'ce',
      spokenText: 'pencere',
    ),
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'bah__de',
      options: ['çe', 'ce', 'şe', 'ze'],
      answer: 'çe',
      spokenText: 'bahçede',
    ),
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'öğ__ci',
      options: ['ren', 'ner', 'ran', 'rin'],
      answer: 'ren',
      spokenText: 'öğrenci',
    ),
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'kah__tı',
      options: ['val', 'lav', 'vel', 'fal'],
      answer: 'val',
      spokenText: 'kahvaltı',
    ),
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'u__ma',
      options: ['çurt', 'çrut', 'çor', 'çır'],
      answer: 'çurt',
      spokenText: 'uçurtma',
    ),
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'ar__daş',
      options: ['ka', 'ak', 'ke', 'ga'],
      answer: 'ka',
      spokenText: 'arkadaş',
    ),
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'kü__hane',
      options: ['tüp', 'püt', 'tük', 'tüm'],
      answer: 'tüp',
      spokenText: 'kütüphane',
    ),
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'ma__sa',
      options: ['ka', 'ak', 'ke', 'ga'],
      answer: 'ka',
      spokenText: 'makasa',
    ),
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'sı__ta',
      options: ['nıf', 'fın', 'nif', 'nın'],
      answer: 'nıf',
      spokenText: 'sınıfta',
    ),
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'mar__dan',
      options: ['ket', 'tek', 'kit', 'kat'],
      answer: 'ket',
      spokenText: 'marketten',
    ),
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'mer__ven',
      options: ['di', 'id', 'de', 'ti'],
      answer: 'di',
      spokenText: 'merdiven',
    ),
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'öğ__men',
      options: ['ret', 'ter', 'ren', 'ten'],
      answer: 'ret',
      spokenText: 'öğretmen',
    ),
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'çan__ma',
      options: ['ta', 'at', 'te', 'da'],
      answer: 'ta',
      spokenText: 'çantama',
    ),
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'zey__',
      options: ['tin', 'nit', 'ten', 'din'],
      answer: 'tin',
      spokenText: 'zeytin',
    ),
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'de__rim',
      options: ['fte', 'fet', 'fer', 'ter'],
      answer: 'fte',
      spokenText: 'defterim',
    ),
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'oyun__',
      options: ['cak', 'kaç', 'çak', 'cek'],
      answer: 'cak',
      spokenText: 'oyuncak',
    ),
    ExerciseQuestion(
      instruction: 'Eksik heceyi seç',
      prompt: 'ha__dırdı',
      options: ['valan', 'lavna', 'valla', 'lanva'],
      answer: 'valan',
      spokenText: 'havalandırdı',
    ),
  ];

  static const _orderLettersExtras = [
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'bakta', options: ['tabak', 'bakta', 'katab', 'batak'], answer: 'tabak'),
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'penerce', options: ['pencere', 'penerce', 'cepner', 'perence'], answer: 'pencere'),
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'dometas', options: ['domates', 'dometas', 'tomades', 'mastedo'], answer: 'domates'),
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'zeynit', options: ['zeytin', 'zeynit', 'zinet', 'teyzin'], answer: 'zeytin'),
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'baçhe', options: ['bahçe', 'baçhe', 'çehab', 'behça'], answer: 'bahçe'),
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'karşimde', options: ['kardeşim', 'karşimde', 'kerdaşim', 'şimkarde'], answer: 'kardeşim'),
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'öğrtemen', options: ['öğretmen', 'öğrtemen', 'menöğret', 'öğtemren'], answer: 'öğretmen'),
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'prede', options: ['perde', 'prede', 'deper', 'repde'], answer: 'perde'),
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'maksa', options: ['makas', 'maksa', 'samak', 'kasma'], answer: 'makas'),
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'çaku', options: ['uçak', 'çaku', 'kuça', 'akçu'], answer: 'uçak'),
  ];

  static const _extraLetterExtras = [
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'masaa', options: ['a', 'm', 's', 'ma'], answer: 'a'),
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'bahçee', options: ['e', 'b', 'ç', 'h'], answer: 'e'),
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'kalemm', options: ['m', 'k', 'e', 'l'], answer: 'm'),
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'zeytinn', options: ['n', 'z', 'y', 't'], answer: 'n'),
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'marull', options: ['l', 'm', 'r', 'u'], answer: 'l'),
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'perdee', options: ['e', 'p', 'r', 'd'], answer: 'e'),
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'muslukk', options: ['k', 'm', 's', 'u'], answer: 'k'),
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'kitapp', options: ['p', 'k', 't', 'a'], answer: 'p'),
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'serviss', options: ['s', 'e', 'r', 'v'], answer: 's'),
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'pazarr', options: ['r', 'p', 'z', 'a'], answer: 'r'),
  ];

  static const _similarWordExtras = [
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Çocuk merdivenden dikkatlice ...', options: ['indi', 'uçtu', 'yazdı', 'aldı'], answer: 'indi'),
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Kardeşim aynadaki çizgiyi ...', options: ['fark etti', 'sildi', 'uçurdu', 'pişirdi'], answer: 'fark etti'),
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Babam musluğu ... etti', options: ['tamir', 'oyun', 'kalem', 'mama'], answer: 'tamir'),
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Kediler bahçede ... yedi', options: ['mama', 'masa', 'makas', 'perde'], answer: 'mama'),
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Kalemi masanın üstüne ...', options: ['bıraktım', 'boyadım', 'koştum', 'uçurdum'], answer: 'bıraktım'),
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Sabah okula gitmek için ...', options: ['hazırlandım', 'uyudum', 'boyadım', 'topladım'], answer: 'hazırlandım'),
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Annem dolaptan temiz ... çıkardı', options: ['tabak', 'tablet', 'uçak', 'kalem'], answer: 'tabak'),
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Kitapları çantama ...', options: ['koydum', 'koştum', 'kırdım', 'boyadım'], answer: 'koydum'),
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Öğrenci soruyu tahtada ...', options: ['çözdü', 'uçurdu', 'yedi', 'boyadı'], answer: 'çözdü'),
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Arkadaşımla sinemaya ...', options: ['gittim', 'aldım', 'açtım', 'indim'], answer: 'gittim'),
  ];

  static const _listenAndChooseExtras = [
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['masa', 'masal', 'mavi', 'mama'], answer: 'masa', spokenText: 'masa'),
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['bahçe', 'bavul', 'badem', 'balık'], answer: 'bahçe', spokenText: 'bahçe'),
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['pazar', 'pencere', 'perde', 'peynir'], answer: 'pazar', spokenText: 'pazar'),
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['marul', 'makas', 'masa', 'mavi'], answer: 'marul', spokenText: 'marul'),
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['servis', 'sınıf', 'soru', 'sabah'], answer: 'servis', spokenText: 'servis'),
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['tabak', 'tablet', 'tavuk', 'tahta'], answer: 'tabak', spokenText: 'tabak'),
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['makas', 'masa', 'marul', 'mama'], answer: 'makas', spokenText: 'makas'),
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['perde', 'pencere', 'peynir', 'pazar'], answer: 'perde', spokenText: 'perde'),
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['yoğurt', 'yumurta', 'yemek', 'yağmur'], answer: 'yoğurt', spokenText: 'yoğurt'),
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['uçurtma', 'uçak', 'uyku', 'uygulama'], answer: 'uçurtma', spokenText: 'uçurtma'),
  ];

  static const _dragLetterExtras = [
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_alık', options: ['b', 'd', 'p', 'q'], answer: 'b', dragAnswer: true),
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_abak', options: ['t', 'd', 'b', 'p'], answer: 't', dragAnswer: true),
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_üneş', options: ['g', 'k', 't', 'd'], answer: 'g', dragAnswer: true),
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_anta', options: ['ç', 'c', 's', 'ş'], answer: 'ç', dragAnswer: true),
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_oru', options: ['s', 'z', 'ş', 'c'], answer: 's', dragAnswer: true),
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_eynir', options: ['p', 'b', 'd', 'q'], answer: 'p', dragAnswer: true),
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_olap', options: ['d', 'b', 'p', 'q'], answer: 'd', dragAnswer: true),
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_avuk', options: ['t', 'd', 'b', 'p'], answer: 't', dragAnswer: true),
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_apı', options: ['k', 'g', 't', 'd'], answer: 'k', dragAnswer: true),
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_eytin', options: ['z', 's', 'c', 'ş'], answer: 'z', dragAnswer: true),
  ];

  static const _missingLetterMore = [
    ExerciseQuestion(instruction: 'Eksik harfi tamamla', prompt: 'o_ul', options: ['k', 'g', 't', 'd'], answer: 'k'),
    ExerciseQuestion(instruction: 'Eksik harfi tamamla', prompt: 'araba_', options: ['a', 'e', 'ı', 'i'], answer: 'a'),
    ExerciseQuestion(instruction: 'Eksik harfi tamamla', prompt: 'ödev_er', options: ['l', 'r', 'n', 'm'], answer: 'l'),
    ExerciseQuestion(instruction: 'Eksik harfi tamamla', prompt: 'sini_a', options: ['f', 'v', 'p', 'b'], answer: 'f'),
    ExerciseQuestion(instruction: 'Eksik harfi tamamla', prompt: 'ya_mur', options: ['ğ', 'g', 'k', 'h'], answer: 'ğ'),
    ExerciseQuestion(instruction: 'Eksik harfi tamamla', prompt: 'pa_ar', options: ['z', 's', 'c', 'ş'], answer: 'z'),
    ExerciseQuestion(instruction: 'Eksik harfi tamamla', prompt: 'soru_u', options: ['y', 'r', 'l', 'n'], answer: 'y'),
    ExerciseQuestion(instruction: 'Eksik harfi tamamla', prompt: 'tahta_a', options: ['y', 'r', 'l', 'n'], answer: 'y'),
    ExerciseQuestion(instruction: 'Eksik harfi tamamla', prompt: 'öğret_en', options: ['m', 'n', 'l', 'r'], answer: 'm'),
    ExerciseQuestion(instruction: 'Eksik harfi tamamla', prompt: 'çile_ler', options: ['k', 'g', 't', 'd'], answer: 'k'),
  ];

  static const _chooseLetterMore = [
    ExerciseQuestion(instruction: 'Doğru harfi seç', prompt: '_ardak', options: ['b', 'd', 'p', 'q'], answer: 'b'),
    ExerciseQuestion(instruction: 'Doğru harfi seç', prompt: '_efterim', options: ['d', 'b', 'p', 'q'], answer: 'd'),
    ExerciseQuestion(instruction: 'Doğru harfi seç', prompt: '_apı', options: ['k', 'g', 't', 'd'], answer: 'k'),
    ExerciseQuestion(instruction: 'Doğru harfi seç', prompt: '_özlük', options: ['g', 'k', 'd', 't'], answer: 'g'),
    ExerciseQuestion(instruction: 'Doğru harfi seç', prompt: '_ocuklar', options: ['ç', 'c', 'ş', 's'], answer: 'ç'),
    ExerciseQuestion(instruction: 'Doğru harfi seç', prompt: '_evap', options: ['c', 'ç', 's', 'ş'], answer: 'c'),
    ExerciseQuestion(instruction: 'Doğru harfi seç', prompt: '_arf', options: ['h', 'k', 'g', 'f'], answer: 'h'),
    ExerciseQuestion(instruction: 'Doğru harfi seç', prompt: '_ınıfta', options: ['s', 'z', 'ş', 'c'], answer: 's'),
    ExerciseQuestion(instruction: 'Doğru harfi seç', prompt: '_ilmek', options: ['b', 'd', 'p', 'q'], answer: 'b'),
    ExerciseQuestion(instruction: 'Doğru harfi seç', prompt: '_avul', options: ['b', 'd', 'p', 'q'], answer: 'b'),
  ];

  static const _orderLettersMore = [
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'mraul', options: ['marul', 'mraul', 'rumal', 'lamur'], answer: 'marul'),
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'youtğr', options: ['yoğurt', 'youtğr', 'turyoğ', 'ğuryot'], answer: 'yoğurt'),
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'çanta', options: ['çanta', 'çtaan', 'antaç', 'taçan'], answer: 'çanta'),
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'ödevrle', options: ['ödevler', 'ödevrle', 'lerödev', 'vedöler'], answer: 'ödevler'),
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'arkdşa', options: ['arkadaş', 'arkdşa', 'daşarka', 'akraşd'], answer: 'arkadaş'),
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'ymurğa', options: ['yağmur', 'ymurğa', 'muryağ', 'ğamury'], answer: 'yağmur'),
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'snııf', options: ['sınıf', 'snııf', 'fısın', 'nıfsı'], answer: 'sınıf'),
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'kalbaalık', options: ['kalabalık', 'kalbaalık', 'balakkalı', 'lıkakaba'], answer: 'kalabalık'),
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'perncee', options: ['pencere', 'perncee', 'cerepen', 'neceper'], answer: 'pencere'),
    ExerciseQuestion(instruction: 'Kelimeyi doğru sıraya koy', prompt: 'çliek', options: ['çilek', 'çliek', 'lekçi', 'kileç'], answer: 'çilek'),
  ];

  static const _extraLetterMore = [
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'okkuma', options: ['k', 'o', 'u', 'm'], answer: 'k'),
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'baahçe', options: ['a', 'b', 'h', 'ç'], answer: 'a'),
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'sınıff', options: ['f', 's', 'ı', 'n'], answer: 'f'),
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'mmarul', options: ['m', 'a', 'r', 'l'], answer: 'm'),
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'perrde', options: ['r', 'p', 'd', 'e'], answer: 'r'),
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'yağmurr', options: ['r', 'y', 'ğ', 'm'], answer: 'r'),
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'ççanta', options: ['ç', 'a', 'n', 't'], answer: 'ç'),
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'servvis', options: ['v', 's', 'e', 'i'], answer: 'v'),
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'kalemm', options: ['m', 'k', 'a', 'e'], answer: 'm'),
    ExerciseQuestion(instruction: 'Fazla harfi bul', prompt: 'kitapp', options: ['p', 'k', 'i', 'a'], answer: 'p'),
  ];

  static const _similarWordMore = [
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Yağmur başlayınca ... açtım', options: ['şemsiyemi', 'kalemimi', 'tabakları', 'oyuncağı'], answer: 'şemsiyemi'),
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Sabah marketten ... aldım', options: ['zeytin', 'perde', 'servis', 'uçurtma'], answer: 'zeytin'),
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Kardeşim oyuncak arabayı ... etti', options: ['tamir', 'takip', 'tekrar', 'temiz'], answer: 'tamir'),
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Öğretmen sınıfa girince konuşmayı ...', options: ['bıraktık', 'başlattık', 'boyadık', 'uçurduk'], answer: 'bıraktık'),
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Pencereden dışarı ...', options: ['baktım', 'aldım', 'yazdım', 'taşıdım'], answer: 'baktım'),
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Kitapçıdan yeni roman ...', options: ['aldım', 'indim', 'uçtum', 'pişirdim'], answer: 'aldım'),
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Sofrayı birlikte ...', options: ['topladık', 'okuduk', 'uçurduk', 'çizdik'], answer: 'topladık'),
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Kırmızı kalemi çantama ...', options: ['koydum', 'koştum', 'yavaşladım', 'sildim'], answer: 'koydum'),
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Bahçedeki kediler ... yedi', options: ['mama', 'roman', 'makas', 'perde'], answer: 'mama'),
    ExerciseQuestion(instruction: 'Cümleye uygun kelimeyi seç', prompt: 'Annem perdeyi açıp odayı ...', options: ['havalandırdı', 'tamir etti', 'uçurdu', 'çözdü'], answer: 'havalandırdı'),
  ];

  static const _listenAndChooseMore = [
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['kalabalık', 'kalemlik', 'kaldırım', 'kahvaltı'], answer: 'kalabalık', spokenText: 'kalabalık'),
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['öğrenci', 'öğretmen', 'ödevler', 'öğle'], answer: 'öğrenci', spokenText: 'öğrenci'),
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['servis', 'sınıf', 'sinemaya', 'sabah'], answer: 'sinemaya', spokenText: 'sinemaya'),
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['çilek', 'çocuk', 'çanta', 'çizgi'], answer: 'çilek', spokenText: 'çilek'),
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['musluk', 'marul', 'makas', 'masa'], answer: 'musluk', spokenText: 'musluk'),
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['perde', 'peynir', 'pencere', 'pazar'], answer: 'peynir', spokenText: 'peynir'),
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['tahta', 'tabak', 'tablet', 'tavuk'], answer: 'tahta', spokenText: 'tahta'),
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['yağmur', 'yoğurt', 'yumurta', 'yemek'], answer: 'yağmur', spokenText: 'yağmur'),
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['arkadaş', 'arabayı', 'aynadaki', 'ailemle'], answer: 'arkadaş', spokenText: 'arkadaş'),
    ExerciseQuestion(instruction: 'Duy ve doğru kelimeyi seç', prompt: 'Dinle ve doğru kelimeyi seç', options: ['defter', 'domates', 'dolap', 'dikkat'], answer: 'dikkat', spokenText: 'dikkat'),
  ];

  static const _completeWordSyllableMore = [
    ExerciseQuestion(instruction: 'Eksik heceyi seç', prompt: 'do__tan', options: ['lap', 'pal', 'lak', 'lat'], answer: 'lap', spokenText: 'dolaptan'),
    ExerciseQuestion(instruction: 'Eksik heceyi seç', prompt: 'ha__lık', options: ['zır', 'rız', 'zar', 'zı'], answer: 'zır', spokenText: 'hazırlık'),
    ExerciseQuestion(instruction: 'Eksik heceyi seç', prompt: 'si__ma', options: ['ne', 'en', 'ni', 'na'], answer: 'ne', spokenText: 'sinema'),
    ExerciseQuestion(instruction: 'Eksik heceyi seç', prompt: 'ta__let', options: ['b', 'ba', 'ab', 'pa'], answer: 'b', spokenText: 'tablet'),
    ExerciseQuestion(instruction: 'Eksik heceyi seç', prompt: 'do__tes', options: ['ma', 'am', 'me', 'mo'], answer: 'ma', spokenText: 'domates'),
    ExerciseQuestion(instruction: 'Eksik heceyi seç', prompt: 'ki__lar', options: ['tap', 'pat', 'tip', 'pit'], answer: 'tap', spokenText: 'kitaplar'),
    ExerciseQuestion(instruction: 'Eksik heceyi seç', prompt: 'öğ__men', options: ['ret', 'ter', 'ren', 'ten'], answer: 'ret', spokenText: 'öğretmen'),
    ExerciseQuestion(instruction: 'Eksik heceyi seç', prompt: 'so__yı', options: ['fra', 'far', 'fer', 'raf'], answer: 'fra', spokenText: 'sofrayı'),
    ExerciseQuestion(instruction: 'Eksik heceyi seç', prompt: 'mar__', options: ['ket', 'tek', 'kit', 'kat'], answer: 'ket', spokenText: 'market'),
    ExerciseQuestion(instruction: 'Eksik heceyi seç', prompt: 'baş__dı', options: ['la', 'al', 'le', 'lı'], answer: 'la', spokenText: 'başladı'),
  ];

  static const _dragLetterMore = [
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_kul', options: ['o', 'ö', 'u', 'a'], answer: 'o', dragAnswer: true),
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_dev', options: ['ö', 'o', 'u', 'a'], answer: 'ö', dragAnswer: true),
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_azı', options: ['y', 'r', 'l', 'n'], answer: 'y', dragAnswer: true),
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_iir', options: ['ş', 's', 'ç', 'z'], answer: 'ş', dragAnswer: true),
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_anta', options: ['ç', 'c', 's', 'ş'], answer: 'ç', dragAnswer: true),
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_ilek', options: ['ç', 'c', 's', 'ş'], answer: 'ç', dragAnswer: true),
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_eynir', options: ['p', 'b', 'd', 'q'], answer: 'p', dragAnswer: true),
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_atak', options: ['y', 'r', 'l', 'n'], answer: 'y', dragAnswer: true),
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_olap', options: ['d', 'b', 'p', 'q'], answer: 'd', dragAnswer: true),
    ExerciseQuestion(instruction: 'Harfi boşluğa sürükle', prompt: '_üneş', options: ['g', 'k', 't', 'd'], answer: 'g', dragAnswer: true),
  ];
}

class StorageKeys {
  static const users = 'auth_users';
  static const currentUser = 'current_user';
  static const history = 'analysis_history';
  static const trainingHistory = 'training_history';
  static const progress = 'progress_stats';
  static const settings = 'app_settings';
}

class EducationLevels {
  static const primary = 'İlkokul';
  static const middle = 'Ortaokul';
  static const high = 'Lise';
  static const associate = 'Ön lisans';
  static const bachelor = 'Lisans';
  static const graduate = 'Lisansüstü';

  static const values = [
    primary,
    middle,
    high,
    associate,
    bachelor,
    graduate,
  ];

  static bool isAcademic(String level) {
    return level == associate || level == bachelor || level == graduate;
  }
}

class AppSettings {
  const AppSettings({
    this.voiceStyle = 'sakin',
    this.voiceGender = 'female',
    this.ttsVoiceName = '',
    this.ttsVoiceLocale = '',
    this.speechRate = 0.42,
    this.themeStyle = 'colorful',
    this.apiEnvironment = 'production',
    this.apiBaseUrl = 'http://10.59.169.183:8000',
    this.productionApiBaseUrl = 'https://disleksi-api.onrender.com',
    this.fontSize = 24,
    this.letterSpacing = 0.6,
    this.lineHeight = 1.45,
    this.readingBackground = 'cream',
    this.dyslexiaFriendlyFont = false,
    this.readingFontFamily = 'system',
  });

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final rawTheme = json['theme_style']?.toString() ?? 'colorful';
    final themeStyle =
        rawTheme == 'academic' || rawTheme == 'colorful' ? rawTheme : 'colorful';
    final rawApiBaseUrl =
        json['api_base_url']?.toString() ?? 'http://10.59.169.183:8000';
    final apiBaseUrl = rawApiBaseUrl.contains('10.60.109.168')
        ? 'http://10.59.169.183:8000'
        : rawApiBaseUrl;
    final rawEnvironment = json['api_environment']?.toString() ?? 'production';
    final apiEnvironment = rawEnvironment == 'production' ? 'production' : 'local';
    return AppSettings(
      voiceStyle: json['voice_style']?.toString() ?? 'sakin',
      voiceGender: json['voice_gender']?.toString() ?? 'female',
      ttsVoiceName: json['tts_voice_name']?.toString() ?? '',
      ttsVoiceLocale: json['tts_voice_locale']?.toString() ?? '',
      speechRate: double.tryParse(json['speech_rate']?.toString() ?? '') ?? 0.42,
      themeStyle: themeStyle,
      apiEnvironment: apiEnvironment,
      apiBaseUrl: apiBaseUrl,
      productionApiBaseUrl:
          json['production_api_base_url']?.toString() ?? 'https://disleksi-api.onrender.com',
      fontSize: double.tryParse(json['font_size']?.toString() ?? '') ?? 24,
      letterSpacing: double.tryParse(json['letter_spacing']?.toString() ?? '') ?? 0.6,
      lineHeight: double.tryParse(json['line_height']?.toString() ?? '') ?? 1.45,
      readingBackground: json['reading_background']?.toString() ?? 'cream',
      dyslexiaFriendlyFont: json['dyslexia_friendly_font'] == true,
      readingFontFamily: json['reading_font_family']?.toString() ??
          (json['dyslexia_friendly_font'] == true ? 'OpenDyslexic' : 'system'),
    );
  }

  AppSettings copyWith({
    String? voiceStyle,
    String? voiceGender,
    String? ttsVoiceName,
    String? ttsVoiceLocale,
    double? speechRate,
    String? themeStyle,
    String? apiEnvironment,
    String? apiBaseUrl,
    String? productionApiBaseUrl,
    double? fontSize,
    double? letterSpacing,
    double? lineHeight,
    String? readingBackground,
    bool? dyslexiaFriendlyFont,
    String? readingFontFamily,
  }) {
    return AppSettings(
      voiceStyle: voiceStyle ?? this.voiceStyle,
      voiceGender: voiceGender ?? this.voiceGender,
      ttsVoiceName: ttsVoiceName ?? this.ttsVoiceName,
      ttsVoiceLocale: ttsVoiceLocale ?? this.ttsVoiceLocale,
      speechRate: speechRate ?? this.speechRate,
      themeStyle: themeStyle ?? this.themeStyle,
      apiEnvironment: apiEnvironment ?? this.apiEnvironment,
      apiBaseUrl: apiBaseUrl ?? this.apiBaseUrl,
      productionApiBaseUrl: productionApiBaseUrl ?? this.productionApiBaseUrl,
      fontSize: fontSize ?? this.fontSize,
      letterSpacing: letterSpacing ?? this.letterSpacing,
      lineHeight: lineHeight ?? this.lineHeight,
      readingBackground: readingBackground ?? this.readingBackground,
      dyslexiaFriendlyFont: dyslexiaFriendlyFont ?? this.dyslexiaFriendlyFont,
      readingFontFamily: readingFontFamily ?? this.readingFontFamily,
    );
  }

  Map<String, dynamic> toJson() => {
        'voice_style': voiceStyle,
        'voice_gender': voiceGender,
        'tts_voice_name': ttsVoiceName,
        'tts_voice_locale': ttsVoiceLocale,
        'speech_rate': speechRate,
        'theme_style': themeStyle,
        'api_environment': apiEnvironment,
        'api_base_url': apiBaseUrl,
        'production_api_base_url': productionApiBaseUrl,
        'font_size': fontSize,
        'letter_spacing': letterSpacing,
        'line_height': lineHeight,
        'reading_background': readingBackground,
        'dyslexia_friendly_font': dyslexiaFriendlyFont,
        'reading_font_family': readingFontFamily,
      };

  final String voiceStyle;
  final String voiceGender;
  final String ttsVoiceName;
  final String ttsVoiceLocale;
  final double speechRate;
  final String themeStyle;
  final String apiEnvironment;
  final String apiBaseUrl;
  final String productionApiBaseUrl;
  final double fontSize;
  final double letterSpacing;
  final double lineHeight;
  final String readingBackground;
  final bool dyslexiaFriendlyFont;
  final String readingFontFamily;

  String get effectiveApiBaseUrl {
    final selected = apiEnvironment == 'production' ? productionApiBaseUrl : apiBaseUrl;
    return selected.trim().replaceAll(RegExp(r'/+$'), '');
  }
}

class AppSettingsStore {
  static Future<AppSettings> load() async {
    final storage = await SharedPreferences.getInstance();
    final raw = storage.getString(StorageKeys.settings);
    return raw == null ? const AppSettings() : AppSettings.fromJson(jsonDecode(raw));
  }

  static Future<void> save(AppSettings settings) async {
    final storage = await SharedPreferences.getInstance();
    await storage.setString(StorageKeys.settings, jsonEncode(settings.toJson()));
  }
}

class AppColors {
  static const background = Color(0xFFF8F7FF);
  static const academicBackground = Color(0xFFF4F7FB);
  static const ink = Color(0xFF23233A);
  static const blue = Color(0xFF5E8CFF);
  static const teal = Color(0xFF20C7C7);
  static const green = Color(0xFF55D6A7);
  static const mint = Color(0xFFB8F4D8);
  static const yellow = Color(0xFFFFD166);
  static const purple = Color(0xFFB79CFF);
  static const pink = Color(0xFFFF8FB3);
}

Map<String, int> counts(Iterable<String> values) {
  final result = <String, int>{};
  for (final value in values.where((item) => item.isNotEmpty)) {
    result[value] = (result[value] ?? 0) + 1;
  }
  return result;
}

String mostFrequent(Map<String, int> values) {
  if (values.isEmpty) return '';
  return values.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
}

String dateKey(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

Color readingBackgroundColor(String key) {
  switch (key) {
    case 'blue':
      return const Color(0xFFEAF4FF);
    case 'green':
      return const Color(0xFFEAF8EF);
    case 'white':
      return Colors.white;
    case 'cream':
    default:
      return const Color(0xFFFFF7DF);
  }
}

Map<String, int> aggregateDistribution(List<AnalysisRecord> records) {
  final result = <String, int>{};
  for (final record in records) {
    for (final entry in record.errorDistribution.entries) {
      result[entry.key] = (result[entry.key] ?? 0) + entry.value;
    }
  }
  return result;
}

String friendlyObservationFor(String label, String subType) {
  switch (label) {
    case 'harf_degistirme':
      return 'Bazı benzer harflerde zorlanma görüldü.';
    case 'harf_yer_degistirme':
      return 'Bugün harf sırası çalışması yapalım.';
    case 'harf_atlama':
      return 'Bazı kelimelerde eksik harfi fark etme çalışması yararlı olur.';
    case 'harf_ekleme':
      return 'Kelimedeki fazla sesi ayırt etme çalışması önerilir.';
    case 'kelime_degistirme':
      return 'Cümle anlamına göre doğru kelimeyi seçme çalışması yapılabilir.';
    default:
      return 'Okuma akışını güçlendirmek için kısa tekrarlar önerilir.';
  }
}

String friendlyExerciseFor(String label) {
  switch (label) {
    case 'harf_degistirme':
      return 'Doğru Harfi Seç';
    case 'harf_yer_degistirme':
      return 'Harfleri Sırala';
    case 'harf_atlama':
      return 'Eksik Harfi Tamamla';
    case 'harf_ekleme':
      return 'Fazla Harfi Bul';
    case 'kelime_degistirme':
      return 'Benzer Kelimeyi Ayırt Et';
    default:
      return '';
  }
}

String friendlyShortName(String label) {
  switch (label) {
    case 'harf_degistirme':
      return 'Benzer harfler';
    case 'harf_yer_degistirme':
      return 'Harf sırası';
    case 'harf_atlama':
      return 'Eksik harf';
    case 'harf_ekleme':
      return 'Fazla harf';
    case 'kelime_degistirme':
      return 'Kelime seçimi';
    default:
      return 'Okuma desteği';
  }
}

extension FirstOrNullExtension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
