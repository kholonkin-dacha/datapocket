import 'dart:ui' show Locale;

/// The interface languages supported by the app.
///
/// The language is persisted by its [code] and offered to the user through the
/// short [label] shown on the switch buttons in the app bar.
enum AppLanguage {
  ru('ru', 'RU'),
  en('en', 'EN');

  const AppLanguage(this.code, this.label);

  /// Persisted / locale code (`'ru'`, `'en'`).
  final String code;

  /// Short label for the language switch button.
  final String label;

  /// The [Locale] matching this language.
  Locale get locale => Locale(code);

  /// The language for [code], or `null` when it is not supported.
  static AppLanguage? tryFromCode(String? code) {
    final normalized = (code ?? '').trim().toLowerCase();
    for (final language in AppLanguage.values) {
      if (language.code == normalized) return language;
    }
    return null;
  }

  /// The language to start with: an explicitly saved choice wins, then the
  /// device language (Russian devices get Russian, everything else English).
  static AppLanguage resolve({String? savedCode, String? deviceLanguageCode}) =>
      tryFromCode(savedCode) ??
      tryFromCode(deviceLanguageCode) ??
      AppLanguage.en;
}
