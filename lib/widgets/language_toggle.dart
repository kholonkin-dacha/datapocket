import 'package:flutter/material.dart';

import '../l10n/app_language.dart';
import '../l10n/app_language_scope.dart';

/// A compact pair of `РУ` / `EN` buttons that switch the interface language.
///
/// Both buttons live in the app bar and use the bar's own colours: the active
/// language is filled with the app bar foreground colour, the inactive one is
/// outlined only.
class LanguageToggle extends StatelessWidget {
  const LanguageToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.languageController;
    final strings = context.strings;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final language in AppLanguage.values)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: _LanguageButton(
                label: language.label,
                tooltip: language == AppLanguage.ru
                    ? strings.languageRu
                    : strings.languageEn,
                selected: controller.language == language,
                onPressed: () => controller.setLanguage(language),
              ),
            ),
        ],
      ),
    );
  }
}

class _LanguageButton extends StatelessWidget {
  final String label;
  final String tooltip;
  final bool selected;
  final VoidCallback onPressed;

  const _LanguageButton({
    required this.label,
    required this.tooltip,
    required this.selected,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = selected ? scheme.primary : scheme.onPrimary;
    final border = selected
        ? scheme.onPrimary
        : scheme.onPrimary.withValues(alpha: 0.45);

    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        selected: selected,
        label: tooltip,
        child: Material(
          color: selected ? scheme.onPrimary : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                  color: foreground,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
