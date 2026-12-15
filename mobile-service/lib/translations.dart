import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const supportedLanguages = ['ru', 'zh'];
final _messages = <String, Map<String, String>>{};
final _legacyTitles = <String, String>{};

Future<void> loadTranslations() async {
  for (final language in supportedLanguages) {
    final json = await rootBundle.loadString('assets/i18n/$language.json');
    _messages[language] = Map<String, String>.from(jsonDecode(json) as Map);
  }
  // Old plans stored Chinese titles instead of stable offer IDs.
  final legacy = await rootBundle.loadString('assets/i18n/legacy_plans.json');
  _legacyTitles.addAll(Map<String, String>.from(jsonDecode(legacy) as Map));
}

String resolveLanguage(String? saved, Locale device, {String? country}) {
  if (supportedLanguages.contains(saved)) return saved!;
  for (final region in [country, device.countryCode]) {
    switch (region?.toUpperCase()) {
      case 'CN':
        return 'zh';
      case 'RU':
        return 'ru';
    }
  }
  return supportedLanguages.contains(device.languageCode)
      ? device.languageCode
      : 'ru';
}

String translate(String key, String language) {
  final id = _legacyTitles[key] ?? key;
  return _messages[language]?[id] ?? _messages['ru']?[id] ?? key;
}

extension LocalWords on BuildContext {
  String words(String key) =>
      translate(key, Localizations.localeOf(this).languageCode);
}
