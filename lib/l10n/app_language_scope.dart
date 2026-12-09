import 'package:flutter/widgets.dart';

import '../services/settings_repository.dart';
import 'app_language.dart';
import 'app_strings.dart';

/// Holds the selected interface language and persists every change.
///
/// The choice is stored by [SettingsRepository] and restored on the next
/// launch; without a stored choice the device language decides (Russian
/// devices start in Russian, everything else in English).
class AppLanguageController extends ChangeNotifier {
  AppLanguageController({
    SettingsRepository? settings,
    AppLanguage? initialLanguage,
  }) : _settings = settings ?? SettingsRepository(),
       _language = initialLanguage ?? AppLanguage.en;

  final SettingsRepository _settings;
  AppLanguage _language;

  /// The language currently shown in the UI.
  AppLanguage get language => _language;

  /// The strings of the current language.
  AppStrings get strings => AppStrings.ofLanguage(_language);

  /// Restores the saved language, falling back to the device language.
  ///
  /// A stored choice always wins; when nothing is stored the device locale is
  /// used, and English is the last resort.
  Future<void> load() async {
    String? saved;
    try {
      saved = await _settings.loadLanguageCode();
    } catch (_) {
      saved = null;
    }
    final resolved = AppLanguage.resolve(
      savedCode: saved,
      deviceLanguageCode: _deviceLanguageCode(),
    );
    if (resolved == _language) return;
    _language = resolved;
    notifyListeners();
  }

  /// Switches the interface to [language] and remembers the choice.
  Future<void> setLanguage(AppLanguage language) async {
    if (language == _language) return;
    _language = language;
    notifyListeners();
    try {
      await _settings.saveLanguageCode(language.code);
    } catch (_) {
      // A failed write only loses the preference for the next launch.
    }
  }

  /// The device language code, or `null` when it cannot be read.
  String? _deviceLanguageCode() {
    try {
      return WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    } catch (_) {
      return null;
    }
  }
}

/// Exposes the [AppLanguageController] to the widget tree and rebuilds the
/// widgets that read [AppStrings] whenever the language changes.
class AppLanguageScope extends InheritedNotifier<AppLanguageController> {
  const AppLanguageScope({
    super.key,
    required AppLanguageController controller,
    required super.child,
  }) : super(notifier: controller);

  /// The controller of the closest scope, or `null` when there is none.
  static AppLanguageController? maybeControllerOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLanguageScope>()?.notifier;

  /// The controller of the closest scope. Requires an [AppLanguageScope].
  static AppLanguageController controllerOf(BuildContext context) {
    final controller = maybeControllerOf(context);
    assert(controller != null, 'No AppLanguageScope above this widget.');
    return controller!;
  }

  /// The strings of the current language of the closest scope.
  static AppStrings of(BuildContext context) =>
      maybeControllerOf(context)?.strings ?? AppStrings.ru;
}

/// Convenient access to the current language from a [BuildContext].
extension AppLanguageContext on BuildContext {
  /// The strings of the current interface language.
  AppStrings get strings => AppLanguageScope.of(this);

  /// The controller that switches the interface language.
  AppLanguageController get languageController =>
      AppLanguageScope.controllerOf(this);
}
