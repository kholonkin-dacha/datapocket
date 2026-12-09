import 'package:flutter/material.dart';

import 'l10n/app_language_scope.dart';
import 'pages/home_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  /// Lively teal-green seed that drives the whole (vibrant) palette.
  static const Color _seed = Color(0xFF00BFA5);

  /// The interface language shared by every screen.
  final AppLanguageController _language = AppLanguageController();

  @override
  void initState() {
    super.initState();
    // Restores the saved choice, or picks the device language on first launch.
    _language.load();
  }

  @override
  void dispose() {
    _language.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.light,
      dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
    );

    return ListenableBuilder(
      listenable: _language,
      builder: (context, _) => AppLanguageScope(
        controller: _language,
        child: MaterialApp(
          title: 'Setlist Player',
          theme: ThemeData(
            colorScheme: scheme,
            useMaterial3: true,
            scaffoldBackgroundColor: const Color(0xFFF1FBF8),
            appBarTheme: AppBarTheme(
              backgroundColor: scheme.primary,
              foregroundColor: scheme.onPrimary,
            ),
            // Scrollbars stay in the app palette so the frame of a scrollable
            // zone and its thumb look like one widget.
            scrollbarTheme: ScrollbarThemeData(
              thumbColor: WidgetStatePropertyAll(
                scheme.primary.withValues(alpha: 0.45),
              ),
              thickness: const WidgetStatePropertyAll(6),
              radius: const Radius.circular(4),
            ),
          ),
          home: const HomePage(),
        ),
      ),
    );
  }
}
