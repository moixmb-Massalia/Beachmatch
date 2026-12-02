import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../utils/l10n_helper.dart';
import '../data/tournament_cities.dart';
import '../theme/colors.dart';

/// Champ de saisie intelligent de ville avec suggestions instantanées et filtres par pays
class SmartCityAutocompleteField extends StatefulWidget {
  final TextEditingController controller;
  final String? label;
  final String? hint;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onCitySelected;

  const SmartCityAutocompleteField({
    super.key,
    required this.controller,
    this.label,
    this.hint,
    this.validator,
    this.onCitySelected,
  });

  @override
  State<SmartCityAutocompleteField> createState() => _SmartCityAutocompleteFieldState();
}

class _SmartCityAutocompleteFieldState extends State<SmartCityAutocompleteField> {
  void _openCityPickerSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _CityPickerModal(
        currentCity: widget.controller.text,
        onSelected: (selectedCity) {
          final regionPart = selectedCity.region != null ? ' (${selectedCity.region})' : '';
          final formatted = '${selectedCity.name}$regionPart';
          widget.controller.text = formatted;
          if (widget.onCitySelected != null) {
            widget.onCitySelected!(formatted);
          }
          setState(() {});
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isBr = (context.watch<AppState>().currentUser?.isBrazilian == true) || (Localizations.localeOf(context).languageCode == 'pt');
    return TextFormField(
      controller: widget.controller,
      readOnly: true,
      onTap: _openCityPickerSheet,
      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
      decoration: InputDecoration(
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.15),
        hintText: widget.hint ??
            AppL10n.tr(
              context,
              fr: "Choisir ma ville ou région...",
              en: "Choose my city or region...",
              pt: "Escolher minha cidade ou região...",
              es: "Elegir mi ciudad o región...",
              it: "Scegli la mia città o regione...",
            ),
        hintStyle: const TextStyle(color: Colors.white54),
        prefixIcon: const Icon(Icons.location_on_rounded, color: AppColors.coral),
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                color: AppColors.gold.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.gold.withValues(alpha: 0.5)),
              ),
              child: Text(
                AppL10n.tr(
                  context,
                  fr: "Choisir",
                  en: "Choose",
                  pt: "Escolher",
                  es: "Elegir",
                  it: "Scegli",
                ),
                style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.bold, fontSize: 11),
              ),
            ),
          ],
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.gold, width: 1.5),
        ),
      ),
      validator: widget.validator,
    );
  }
}

class _CityPickerModal extends StatefulWidget {
  final String currentCity;
  final ValueChanged<TournamentCity> onSelected;

  const _CityPickerModal({
    required this.currentCity,
    required this.onSelected,
  });

  @override
  State<_CityPickerModal> createState() => _CityPickerModalState();
}

class _CityPickerModalState extends State<_CityPickerModal> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _selectedCountryFilter = 'ALL';
  String _searchQuery = '';

  List<Map<String, String>> _getCountryPills(BuildContext context, bool isBr) => [
    {
      'code': 'ALL',
      'label': AppL10n.tr(context, fr: 'Toutes 🌍', en: 'All 🌍', pt: 'Todas 🌍', es: 'Todas 🌍', it: 'Tutte 🌍'),
    },
    {
      'code': 'Brésil',
      'label': AppL10n.tr(context, fr: 'Brésil 🇧🇷', en: 'Brazil 🇧🇷', pt: 'Brasil 🇧🇷', es: 'Brasil 🇧🇷', it: 'Brasile 🇧🇷'),
    },
    {
      'code': 'France',
      'label': AppL10n.tr(context, fr: 'France 🇫🇷', en: 'France 🇫🇷', pt: 'França 🇫🇷', es: 'Francia 🇫🇷', it: 'Francia 🇫🇷'),
    },
    {
      'code': 'La Réunion',
      'label': AppL10n.tr(context, fr: 'Réunion 🇷🇪', en: 'Reunion 🇷🇪', pt: 'Reunião 🇷🇪', es: 'Reunión 🇷🇪', it: 'Riunione 🇷🇪'),
    },
    {
      'code': 'Italie',
      'label': AppL10n.tr(context, fr: 'Italie 🇮🇹', en: 'Italy 🇮🇹', pt: 'Itália 🇮🇹', es: 'Italia 🇮🇹', it: 'Italia 🇮🇹'),
    },
    {
      'code': 'Espagne',
      'label': AppL10n.tr(context, fr: 'Espagne 🇪🇸', en: 'Spain 🇪🇸', pt: 'Espanha 🇪🇸', es: 'España 🇪🇸', it: 'Spagna 🇪🇸'),
    },
    {'code': 'Aruba', 'label': 'Aruba 🇦🇼'},
    {'code': 'Venezuela', 'label': 'Venezuela 🇻🇪'},
  ];

  @override
  void initState() {
    super.initState();
    final appState = context.read<AppState>();
    final isBr = (appState.currentUser?.isBrazilian == true) || (appState.currentLocale?.languageCode == 'pt');
    if (isBr) {
      _selectedCountryFilter = 'Brésil';
    }
    _searchCtrl.addListener(() {
      setState(() {
        _searchQuery = _searchCtrl.text.toLowerCase().trim();
      });
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<TournamentCity> get _filteredCities {
    return kTournamentCities.where((c) {
      if (_selectedCountryFilter != 'ALL' && c.country != _selectedCountryFilter) {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        final full = '${c.name} ${c.country} ${c.region ?? ''}'.toLowerCase();
        return full.contains(_searchQuery);
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isBr = (context.watch<AppState>().currentUser?.isBrazilian == true) || (Localizations.localeOf(context).languageCode == 'pt');
    final countryPills = _getCountryPills(context, isBr);

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          height: MediaQuery.of(context).size.height * 0.75,
          padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A).withValues(alpha: 0.96),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white30,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Icon(Icons.location_city_rounded, color: AppColors.gold, size: 22),
                  const SizedBox(width: 8),
                  Text(
                    AppL10n.tr(
                      context,
                      fr: "Villes & Destinations Beach Tennis",
                      en: "Beach Tennis Cities & Destinations",
                      pt: "Cidades & Destinos de Beach Tennis",
                      es: "Ciudades & Destinos de Beach Tennis",
                      it: "Città & Destinazioni Beach Tennis",
                    ),
                    style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                AppL10n.tr(
                  context,
                  fr: "Sélectionnez votre ville parmi les lieux de compétitions officielles pour calibrer vos alertes et votre radar.",
                  en: "Select your city among official venues to calibrate your radar and alerts.",
                  pt: "Selecione sua cidade para calibrar seus alertas, torneios e radar no Brasil.",
                  es: "Selecciona tu ciudad para calibrar tus alertas, torneos y radar.",
                  it: "Seleziona la tua città per calibrare i tuoi avvisi, tornei e radar.",
                ),
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
              const SizedBox(height: 14),

              // Barre de recherche
              TextField(
                controller: _searchCtrl,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                decoration: InputDecoration(
                  hintText: AppL10n.tr(
                    context,
                    fr: "Rechercher une ville (ex: Marseille, Cervia...)",
                    en: "Search city (e.g. Miami, Cervia, Aruba...)",
                    pt: "Buscar cidade (ex: Florianópolis, Santos, Rio...)",
                    es: "Buscar ciudad (ej: Cervia, Barcelona, Gran Canaria...)",
                    it: "Cerca città (es: Cervia, Terracina, Cagliari...)",
                  ),
                  hintStyle: const TextStyle(color: Colors.white54, fontSize: 13),
                  prefixIcon: const Icon(Icons.search, color: AppColors.gold, size: 20),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.1),
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 12),

              // Filtres pays
              SizedBox(
                height: 34,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: countryPills.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (ctx, i) {
                    final p = countryPills[i];
                    final isSel = _selectedCountryFilter == p['code'];
                    return InkWell(
                      onTap: () => setState(() => _selectedCountryFilter = p['code']!),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: isSel ? AppColors.gold : Colors.white.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isSel ? AppColors.gold : Colors.white.withValues(alpha: 0.2),
                          ),
                        ),
                        child: Text(
                          p['label']!,
                          style: TextStyle(
                            color: isSel ? Colors.black : Colors.white,
                            fontSize: 12,
                            fontWeight: isSel ? FontWeight.bold : FontWeight.w500,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),

              // Liste des villes filtrées
              Expanded(
                child: _filteredCities.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.location_off, color: Colors.white38, size: 36),
                            const SizedBox(height: 8),
                            const Text(
                              "Aucune ville de tournoi trouvée",
                              style: TextStyle(color: Colors.white60, fontSize: 13),
                            ),
                            const SizedBox(height: 12),
                            if (_searchCtrl.text.trim().isNotEmpty)
                              TextButton.icon(
                                onPressed: () {
                                  final customCity = TournamentCity(
                                    name: _searchCtrl.text.trim(),
                                    country: 'France',
                                    flag: '📍',
                                  );
                                  widget.onSelected(customCity);
                                  Navigator.pop(context);
                                },
                                icon: const Icon(Icons.add_location_alt, color: AppColors.gold, size: 16),
                                label: Text(
                                  "Utiliser '${_searchCtrl.text.trim()}' quand même",
                                  style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.bold),
                                ),
                              ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        itemCount: _filteredCities.length,
                        separatorBuilder: (_, __) => Divider(color: Colors.white.withValues(alpha: 0.08), height: 1),
                        itemBuilder: (ctx, i) {
                          final city = _filteredCities[i];
                          final isCurrent = widget.currentCity.toLowerCase().contains(city.name.toLowerCase());
                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                            leading: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.08),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Text(city.flag, style: const TextStyle(fontSize: 18)),
                            ),
                            title: Text(
                              city.name,
                              style: TextStyle(
                                color: isCurrent ? AppColors.gold : Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                            subtitle: Text(
                              '${city.country}${city.region != null ? ' • ${city.region}' : ''}',
                              style: const TextStyle(color: Colors.white54, fontSize: 11.5),
                            ),
                            trailing: isCurrent
                                ? const Icon(Icons.check_circle, color: AppColors.gold, size: 20)
                                : const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white30, size: 14),
                            onTap: () {
                              widget.onSelected(city);
                              Navigator.pop(context);
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
