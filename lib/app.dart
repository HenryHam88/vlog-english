import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'data/app_database.dart';
import 'models/models.dart';
import 'state/controllers.dart';
import 'theme/app_theme.dart';
import 'ui/shell.dart';

class VlogEnglishApp extends StatefulWidget {
  const VlogEnglishApp({super.key, this.database});

  /// Injected in widget tests / screenshot harness.
  final AppDatabase? database;

  @override
  State<VlogEnglishApp> createState() => _VlogEnglishAppState();
}

class _VlogEnglishAppState extends State<VlogEnglishApp> {
  late final AppDatabase _db;
  late final SettingsController _settings;
  late final LibraryController _library;
  late final StudyController _study;
  late final Future<void> _boot;

  @override
  void initState() {
    super.initState();
    _db = widget.database ?? AppDatabase();
    _settings = SettingsController();
    _library = LibraryController(_db, _settings);
    _study = StudyController(_db);
    _boot = _init();
  }

  Future<void> _init() async {
    await _settings.load();
    await Future.wait([
      _library.load(),
      _study.load(),
    ]);
  }

  @override
  void dispose() {
    _library.dispose();
    _study.dispose();
    _settings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: _settings),
        ChangeNotifierProvider.value(value: _library),
        ChangeNotifierProvider.value(value: _study),
      ],
      child: FutureBuilder(
        future: _boot,
        builder: (context, snap) {
          return Consumer<SettingsController>(
            builder: (context, settings, _) {
              final mode = switch (settings.settings.theme) {
                ThemePref.system => ThemeMode.system,
                ThemePref.light => ThemeMode.light,
                ThemePref.dark => ThemeMode.dark,
              };
              return MaterialApp(
                title: '看片跟读',
                debugShowCheckedModeBanner: false,
                theme: AppTheme.light(),
                darkTheme: AppTheme.dark(),
                themeMode: mode,
                builder: (context, child) {
                  final scale = settings.settings.fontScale;
                  final mq = MediaQuery.of(context);
                  return MediaQuery(
                    data: mq.copyWith(
                      textScaler: TextScaler.linear(scale.clamp(0.85, 1.35)),
                    ),
                    child: child ?? const SizedBox.shrink(),
                  );
                },
                home: snap.connectionState == ConnectionState.done
                    ? const AppShell()
                    : const _LaunchPad(),
              );
            },
          );
        },
      ),
    );
  }
}

class _LaunchPad extends StatelessWidget {
  const _LaunchPad();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: Image.asset(
                'assets/brand/logo.png',
                width: 96,
                height: 96,
                errorBuilder: (_, _, _) => Icon(
                  Icons.play_circle_outline_rounded,
                  size: 64,
                  color: scheme.primary,
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text('看片跟读', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 8),
            Text(
              '正在准备',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
