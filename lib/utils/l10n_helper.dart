import 'package:flutter/widgets.dart';

/// 🌐 Helper universel multilingue pour BeachMatch :
/// Supporte 5 langues officielles :
/// - fr : Français 🇫🇷 (Défaut)
/// - en : Anglais 🇬🇧
/// - pt : Portugais (Brésil) 🇧🇷
/// - es : Espagnol 🇪🇸
/// - it : Italien 🇮🇹
class AppL10n {
  /// Détecte le code de langue actif du contexte ou de l'appareil
  static String code(BuildContext context) {
    try {
      final loc = Localizations.maybeLocaleOf(context) ??
          WidgetsBinding.instance.platformDispatcher.locale;
      final c = loc.languageCode.toLowerCase();
      if (['en', 'pt', 'es', 'it', 'fr'].contains(c)) return c;
    } catch (_) {}
    return 'fr';
  }

  static bool isPt(BuildContext context) => code(context) == 'pt';
  static bool isEn(BuildContext context) => code(context) == 'en';
  static bool isEs(BuildContext context) => code(context) == 'es';
  static bool isIt(BuildContext context) => code(context) == 'it';
  static bool isFr(BuildContext context) => code(context) == 'fr';

  /// Résout une chaîne dans la langue active :
  /// - Pour 'fr' : renvoie toujours [fr]
  /// - Pour 'pt' : renvoie [pt] (ou [en] si non spécifié)
  /// - Pour 'en' : renvoie [en]
  /// - Pour 'es' : renvoie [es] (ou [en] si non spécifié)
  /// - Pour 'it' : renvoie [it] (ou [en] si non spécifié)
  static String tr(
    BuildContext context, {
    required String fr,
    required String en,
    String? pt,
    String? es,
    String? it,
  }) {
    final lang = code(context);
    switch (lang) {
      case 'pt':
        return pt ?? en;
      case 'es':
        return es ?? en;
      case 'it':
        return it ?? en;
      case 'en':
        return en;
      case 'fr':
      default:
        return fr;
    }
  }

  /// Résolution directe à partir d'un code de langue ('en', 'fr', 'pt', etc.)
  static String resolve(
    String langCode, {
    required String fr,
    required String en,
    String? pt,
    String? es,
    String? it,
  }) {
    switch (langCode.toLowerCase()) {
      case 'pt':
        return pt ?? en;
      case 'es':
        return es ?? en;
      case 'it':
        return it ?? en;
      case 'en':
        return en;
      case 'fr':
      default:
        return fr;
    }
  }

  /// Normalise un identifiant ou libellé de position vers une clé canonique :
  /// 'LEFT' | 'RIGHT' | 'BOTH'
  static String? normalizePositionId(String? raw) {
    if (raw == null) return null;
    final s = raw.trim().toLowerCase();
    if (s.isEmpty) return null;
    if (s == 'left' || s.contains('gauch') || s.contains('esquerd') || s.contains('izquierd') || s.contains('sinistr')) {
      return 'LEFT';
    }
    if (s == 'right' || s.contains('droit') || s.contains('direit') || s.contains('derech') || s.contains('destr')) {
      return 'RIGHT';
    }
    if (s == 'both' || s == 'any' || s.contains('polyval') || s.contains('polival') || s.contains('deux') || s.contains('ambos') || s.contains('versatil')) {
      return 'BOTH';
    }
    return raw;
  }

  /// Traduit la position préférée ('Gauche', 'Droite', 'Polyvalent') selon la langue active
  static String preferredPosition(BuildContext context, String? raw) {
    final norm = normalizePositionId(raw);
    if (norm == 'LEFT') {
      return tr(context, fr: "Gauche", en: "Left", pt: "Esquerda", es: "Izquierda", it: "Sinistra");
    }
    if (norm == 'RIGHT') {
      return tr(context, fr: "Droite", en: "Right", pt: "Direita", es: "Derecha", it: "Destra");
    }
    if (norm == 'BOTH') {
      return tr(context, fr: "Polyvalent", en: "Both sides", pt: "Polivalente", es: "Polivalente", it: "Polivalente");
    }
    if (raw == null || raw.trim().isEmpty) {
      return tr(context, fr: "Non défini", en: "Not specified", pt: "Não definido", es: "No definido", it: "Non specificato");
    }
    return raw;
  }

  /// Normalise un identifiant ou libellé de disponibilité vers une clé canonique :
  /// 'EVENINGS_WEEKENDS' | 'WEEKDAYS' | 'ALWAYS' | 'VARIABLE'
  static String? normalizeAvailabilityId(String? raw) {
    if (raw == null) return null;
    final s = raw.trim().toLowerCase();
    if (s.isEmpty) return null;
    if (s.contains('soir') || s.contains('noite') || s.contains('evening') || s.contains('tarde') || s.contains('sera') || s.contains('sere') || s.contains('week-end') || s.contains('weekend') || s.contains('fins de semana') || s.contains('fin de semana') || s.contains('fine settimana')) {
      return 'EVENINGS_WEEKENDS';
    }
    if (s.contains('semaine') || s.contains('dias de semana') || s.contains('weekday') || s.contains('entre semana') || s.contains('feriali') || s.contains('in settimana')) {
      return 'WEEKDAYS';
    }
    if (s.contains('tout le temps') || s.contains('toujours') || s.contains('sempre') || s.contains('always') || s.contains('all the time') || s.contains('siempre')) {
      return 'ALWAYS';
    }
    if (s.contains('variable') || s.contains('flex') || s.contains('horaire') || s.contains('horario') || s.contains('orari')) {
      return 'VARIABLE';
    }
    return raw;
  }

  /// Traduit la disponibilité selon la langue active
  static String availability(BuildContext context, String? raw) {
    final norm = normalizeAvailabilityId(raw);
    if (norm == 'EVENINGS_WEEKENDS') {
      return tr(context, fr: "Soirs & Week-ends", en: "Evenings & Weekends", pt: "Noites & Fins de semana", es: "Tardes y Fines de semana", it: "Sere e Fine settimana");
    }
    if (norm == 'WEEKDAYS') {
      return tr(context, fr: "En semaine", en: "Weekdays", pt: "Dias de semana", es: "Entre semana", it: "In settimana");
    }
    if (norm == 'ALWAYS') {
      return tr(context, fr: "Tout le temps", en: "Always available", pt: "Sempre disponível", es: "Siempre disponible", it: "Sempre disponibile");
    }
    if (norm == 'VARIABLE') {
      return tr(context, fr: "Variable", en: "Flexible", pt: "Horários flexíveis", es: "Horarios flexibles", it: "Orari flessibili");
    }
    if (raw == null || raw.trim().isEmpty) {
      return tr(context, fr: "Non défini", en: "Not specified", pt: "Não definido", es: "No definido", it: "Non specificato");
    }
    return raw;
  }
}
