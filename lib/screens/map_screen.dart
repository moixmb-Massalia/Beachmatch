import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';
import 'package:geocoding/geocoding.dart';
import '../theme/colors.dart';
import '../providers/app_state.dart';
import '../models/court.dart';
import '../models/user.dart';
import 'create_match_screen.dart';
import 'chat_detail_screen.dart';
import '../widgets/beach_weather_widget.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:geolocator/geolocator.dart';
import '../services/whatsapp_share_service.dart';
import '../l10n/app_localizations.dart';
import '../widgets/feature_discovery_bubble.dart';
import '../utils/l10n_helper.dart';

class MapScreen extends StatefulWidget {
  final CourtModel? initialCourt;
  const MapScreen({super.key, this.initialCourt});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  GoogleMapController? _mapController;
  final TextEditingController _searchController = TextEditingController();
  List<dynamic> _searchResults = [];
  bool _isSearching = false;
  bool _showListView = false;
  bool _isDetailsOpen = false;
  bool _hasLocationPermission = false;
  MapType _currentMapType = MapType.normal;
  Timer? _searchDebounce;
  
  // Track center for crosshair functionality
  LatLng? _currentCenter;
  static const LatLng _defaultWideViewCenter = LatLng(46.603354, 1.888334); // Centre France vue large
  static const LatLng _defaultBrazilWideViewCenter = LatLng(-15.7801, -47.9292); // Centre Brésil vue large
  static const double _defaultWideZoom = 5.8; // Vue panoramique haute si GPS désactivé

  @override
  void initState() {
    super.initState();
    _initMapPosition();
  }

  Future<void> _initMapPosition() async {
    if (widget.initialCourt != null) {
      _currentCenter = LatLng(widget.initialCourt!.latitude, widget.initialCourt!.longitude);
      return;
    }
    final user = context.read<AppState>().currentUser;
    final fallbackCenter = (user?.isBrazilian == true) ? _defaultBrazilWideViewCenter : _defaultWideViewCenter;

    try {
      final appPos = context.read<AppState>().currentPosition;
      if (appPos != null) {
        final userLatLng = LatLng(appPos.latitude, appPos.longitude);
        if (mounted) {
          setState(() {
            _currentCenter = userLatLng;
            if (!kIsWeb) {
              _hasLocationPermission = true;
            }
          });
          _mapController?.animateCamera(CameraUpdate.newLatLngZoom(userLatLng, 14.5));
        }
        return;
      }

      if (kIsWeb) {
        if (mounted && _currentCenter == null) {
          setState(() => _currentCenter = fallbackCenter);
        }
        return;
      }

      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.always || permission == LocationPermission.whileInUse) {
        if (mounted && !_hasLocationPermission) {
          setState(() => _hasLocationPermission = true);
        }
        final pos = await Geolocator.getLastKnownPosition() ??
            await Geolocator.getCurrentPosition().timeout(const Duration(seconds: 3));
        final userLatLng = LatLng(pos.latitude, pos.longitude);
        if (mounted) {
          setState(() => _currentCenter = userLatLng);
          _mapController?.animateCamera(CameraUpdate.newLatLngZoom(userLatLng, 14.5));
        }
      } else {
        if (mounted && _currentCenter == null) {
          setState(() => _currentCenter = fallbackCenter);
        }
      }
    } catch (_) {
      if (mounted && _currentCenter == null) {
        setState(() => _currentCenter = fallbackCenter);
      }
    }
  }

  String _removeAccents(String str) {
    var withDia = 'ÀÁÂÃÄÅàáâãäåÒÓÔÕÖØòóôõöøÈÉÊËèéêëðÇçÐÌÍÎÏìíîïÙÚÛÜùúûüÑñŠšŸÿýŽž';
    var withoutDia = 'AAAAAAaaaaaaOOOOOOooooooEEEEeeeeeCcDIIIIiiiiUUUUuuuuNnSsYyyZz';
    for (int i = 0; i < withDia.length; i++) {
      str = str.replaceAll(withDia[i], withoutDia[i]);
    }
    return str;
  }

  String _getCourtFlag(CourtModel court) {
    final c = court.country.toLowerCase();
    final city = court.city.toLowerCase();
    if (c.contains('espagne') || c.contains('spain')) return '🇪🇸';
    if (c.contains('italie') || c.contains('italy')) return '🇮🇹';
    if (c.contains('venezuela') || c.contains('vénézuela')) return '🇻🇪';
    if (c.contains('aruba')) return '🇦🇼';
    if (c.contains('reunion') || c.contains('réunion') || city.contains('saint-pierre') || city.contains('saint-gilles') || city.contains('saint-paul') || city.contains('saint-leu')) return '🇷🇪';
    if (c.contains('guadeloupe') || city.contains('le gosier') || city.contains('sainte-anne') || city.contains('baie-mahault')) return '🇬🇵';
    if (c.contains('martinique') || city.contains('schoelcher') || city.contains('fort-de-france') || city.contains('diamant')) return '🇲🇶';
    if (c.contains('caledonie') || c.contains('calédonie') || city.contains('noumea') || city.contains('nouméa')) return '🇳🇨';
    if (c == 'br' || c.contains('bresil') || c.contains('brésil') || c.contains('brazil') || c.contains('brasil')) return '🇧🇷';
    if (c.contains('portugal')) return '🇵🇹';
    return '🇫🇷';
  }

  void _searchLocation(String query) {
    _searchDebounce?.cancel();
    if (query.trim().isEmpty) {
      setState(() => _searchResults = []);
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) _executeSearch(query.trim());
    });
  }

  void _executeSearch(String query) {
    final cleanQuery = _removeAccents(query).toLowerCase();
    final tokens = cleanQuery.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) {
      setState(() => _searchResults = []);
      return;
    }

    final courts = context.read<AppState>().courts;
    final matchingCourts = courts.where((court) {
      final nameNorm = _removeAccents(court.name).toLowerCase();
      final cityNorm = _removeAccents(court.city).toLowerCase();
      final countryNorm = _removeAccents(court.country).toLowerCase();
      final descNorm = _removeAccents(court.description ?? '').toLowerCase();

      return tokens.every((tok) =>
          nameNorm.contains(tok) ||
          cityNorm.contains(tok) ||
          countryNorm.contains(tok) ||
          descNorm.contains(tok));
    }).toList();

    // Tri par pertinence et distance
    final userPos = context.read<AppState>().currentPosition;
    if (userPos != null) {
      matchingCourts.sort((a, b) {
        final distA = Geolocator.distanceBetween(userPos.latitude, userPos.longitude, a.latitude, a.longitude);
        final distB = Geolocator.distanceBetween(userPos.latitude, userPos.longitude, b.latitude, b.longitude);
        return distA.compareTo(distB);
      });
    }

    setState(() {
      _searchResults = [
        // 1. Terrains correspondants (jusqu'à 4)
        ...matchingCourts.take(4),
        // 2. Option de Saisie / Déclaration manuelle immédiate
        {"isManualAdd": true, "query": query},
        // 3. Option de recherche globale de ville OpenStreetMap
        {"isExternal": true, "query": query},
      ];
    });
  }

  Future<void> _searchExternalCity(String city) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _searchResults = [];
      _isSearching = true;
    });
    
    try {
      final url = Uri.parse('https://nominatim.openstreetmap.org/search?q=${Uri.encodeComponent(city)}&format=json&countrycodes=fr,es,it,br,ve,re,mq,gp,nc&limit=1');
      final response = await http.get(url, headers: {'User-Agent': 'BeachMatchApp'}).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data.isNotEmpty) {
          final lat = double.parse(data[0]['lat'].toString());
          final lon = double.parse(data[0]['lon'].toString());
          _mapController?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(lat, lon), 13.0));
          if (mounted) setState(() { _isSearching = false; _searchController.clear(); });
          return;
        }
      }
      if (mounted) {
        setState(() => _isSearching = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).mapSearchError)));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSearching = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).mapSearchGenericError(e.toString()))));
      }
    }
  }

  void _goToLocation(double lat, double lon) {
    FocusScope.of(context).unfocus();
    _mapController?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(lat, lon), 16.0));
    setState(() {
      _searchResults = [];
      _searchController.clear();
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _mapController?.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final courts = context.watch<AppState>().filteredCourts;
    
    // Set custom markers (filtering valid GPS coordinates)
    Set<Marker> markers = courts
        .where((court) => court.latitude != 0.0 && court.longitude != 0.0)
        .map((court) {
      return Marker(
        markerId: MarkerId(court.id),
        position: LatLng(court.latitude, court.longitude),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange), // Coral like color
        onTap: () {
          _openCourtDetails(context, court);
        },
      );
    }).toSet();

    return Scaffold(
      floatingActionButton: _showListView
          ? Padding(
              padding: const EdgeInsets.only(bottom: 92.0),
              child: FloatingActionButton.extended(
                heroTag: "suggest_court_list_btn",
                onPressed: () => _showSuggestCourtDialog(context),
                backgroundColor: AppColors.coral,
                elevation: 8,
                icon: const Icon(Icons.add_location_alt_rounded, color: Colors.white, size: 20),
                label: Text(
                  AppLocalizations.of(context).mapAddCourtBtn,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13),
                ),
              ),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
          FloatingActionButton.small(
            heroTag: "map_type_btn",
            backgroundColor: const Color(0xFF16253B),
            elevation: 4,
            child: const Icon(Icons.layers_rounded, color: AppColors.gold, size: 20),
            onPressed: () {
              setState(() {
                _currentMapType = _currentMapType == MapType.normal ? MapType.satellite : MapType.normal;
              });
            },
          ),
          const SizedBox(height: 10),
          FloatingActionButton.small(
            heroTag: "my_location_btn",
            backgroundColor: const Color(0xFF16253B),
            elevation: 4,
            child: const Icon(Icons.my_location_rounded, color: AppColors.coral, size: 20),
            onPressed: () async {
              final pos = context.read<AppState>().currentPosition;
              if (pos != null && _mapController != null) {
                _mapController!.animateCamera(CameraUpdate.newLatLngZoom(
                  LatLng(pos.latitude, pos.longitude),
                  15.0,
                ));
              } else {
                try {
                  if (!kIsWeb) {
                    var perm = await Geolocator.checkPermission();
                    if (perm == LocationPermission.denied) {
                      perm = await Geolocator.requestPermission();
                    }
                    if (perm != LocationPermission.always && perm != LocationPermission.whileInUse) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text("Activez la géolocalisation pour vous centrer sur la carte."),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      }
                      return;
                    }
                    if (mounted && !_hasLocationPermission) {
                      setState(() => _hasLocationPermission = true);
                    }
                  }
                  final p = await Geolocator.getCurrentPosition(
                    locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium),
                  ).timeout(const Duration(seconds: 4));
                  if (mounted && _mapController != null) {
                    _mapController!.animateCamera(CameraUpdate.newLatLngZoom(
                      LatLng(p.latitude, p.longitude),
                      15.0,
                    ));
                  }
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text("Activez la géolocalisation pour vous centrer sur la carte."),
                        duration: Duration(seconds: 2),
                      ),
                    );
                  }
                }
              }
            },
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(bottom: 115.0), // Above the bottom nav bar with clean clearance
            child: FloatingActionButton.extended(
              heroTag: "suggest_court_btn",
              onPressed: () => _showSuggestCourtDialog(context),
              backgroundColor: AppColors.coral,
              elevation: 8,
              icon: const Icon(Icons.add_location_alt_rounded, color: Colors.white, size: 22),
              label: Text(
                AppLocalizations.of(context).mapAddCourtBtn,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14.5),
              ),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          // 1. Vue Carte OU Vue Liste des 212 Spots
          if (_showListView)
            _buildCourtsListView(courts)
          else ...[
            GoogleMap(
              mapType: _currentMapType,
              minMaxZoomPreference: const MinMaxZoomPreference(3.2, 20.0),
              onMapCreated: (controller) {
                _mapController = controller;
                if (widget.initialCourt != null) {
                  final target = LatLng(widget.initialCourt!.latitude, widget.initialCourt!.longitude);
                  _currentCenter = target;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) {
                      _openCourtDetails(context, widget.initialCourt!);
                    }
                  });
                } else {
                  final userPos = context.read<AppState>().currentPosition;
                  if (userPos != null) {
                    _currentCenter = LatLng(userPos.latitude, userPos.longitude);
                  } else if (_currentCenter == null) {
                    final isBr = context.read<AppState>().currentUser?.isBrazilian == true;
                    _currentCenter = isBr ? _defaultBrazilWideViewCenter : _defaultWideViewCenter;
                  }
                }
              },
              initialCameraPosition: CameraPosition(
                target: widget.initialCourt != null 
                    ? LatLng(widget.initialCourt!.latitude, widget.initialCourt!.longitude)
                    : (_currentCenter ?? (context.read<AppState>().currentPosition != null
                        ? LatLng(context.read<AppState>().currentPosition!.latitude, context.read<AppState>().currentPosition!.longitude)
                        : ((context.read<AppState>().currentUser?.isBrazilian == true)
                            ? _defaultBrazilWideViewCenter
                            : _defaultWideViewCenter))),
                zoom: widget.initialCourt != null 
                    ? 15.5 
                    : ((_currentCenter != null && _currentCenter != _defaultWideViewCenter && _currentCenter != _defaultBrazilWideViewCenter) || context.read<AppState>().currentPosition != null
                        ? 14.5 
                        : _defaultWideZoom),
              ),
              markers: markers,
              myLocationEnabled: !kIsWeb && _hasLocationPermission,
              myLocationButtonEnabled: false,
              mapToolbarEnabled: false,
              zoomControlsEnabled: false,
              webGestureHandling: WebGestureHandling.cooperative,
              scrollGesturesEnabled: !kIsWeb || !_isDetailsOpen,
              zoomGesturesEnabled: !kIsWeb || !_isDetailsOpen,
              onCameraMove: (position) {
                _currentCenter = position.target;
              },
              onTap: (latlng) {
                FocusScope.of(context).unfocus();
              },
              onLongPress: (latlng) {
                _showSuggestCourtDialog(context, specificLocation: latlng);
              },
            ),
            
            // Center Crosshair
            const Center(
              child: IgnorePointer(
                child: Icon(Icons.add, color: AppColors.coral, size: 30),
              ),
            ),
          ],

          // Floating Glass Header & Filter Bar
          SafeArea(
            child: Column(
              children: [
                Container(
                  margin: const EdgeInsets.all(20),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: _MapGlassBlur(
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: _MapGlassBlur.isAndroidNative
                              ? const Color(0xE00E1729)
                              : Colors.black.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.2), width: 1.5),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Icon(_showListView ? Icons.view_agenda_rounded : Icons.map_rounded, color: Colors.white, size: 20),
                                const SizedBox(width: 8),
                                Text(
                                  _showListView ? "Spots Répertoriés" : AppLocalizations.of(context).mapFindCourtTitle,
                                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white),
                                ),
                                const Spacer(),
                                InkWell(
                                  onTap: () => setState(() => _showListView = !_showListView),
                                  borderRadius: BorderRadius.circular(14),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: _showListView ? AppColors.coral : AppColors.gold,
                                      borderRadius: BorderRadius.circular(14),
                                      boxShadow: [
                                        BoxShadow(
                                          color: (_showListView ? AppColors.coral : AppColors.gold).withValues(alpha: 0.35),
                                          blurRadius: 8,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(_showListView ? Icons.map_rounded : Icons.format_list_bulleted_rounded, color: Colors.black, size: 14),
                                        const SizedBox(width: 5),
                                        Text(
                                          _showListView
                                              ? AppL10n.tr(context, fr: "Carte", en: "Map", pt: "Mapa", es: "Mapa", it: "Mappa")
                                              : AppL10n.tr(context, fr: "Liste (${courts.length})", en: "List (${courts.length})", pt: "Lista (${courts.length})", es: "Lista (${courts.length})", it: "Elenco (${courts.length})"),
                                          style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 11),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _searchController,
                              style: const TextStyle(color: Colors.white),
                              decoration: InputDecoration(
                                hintText: AppL10n.tr(
                                  context,
                                  fr: "Rechercher une ville, un terrain...",
                                  en: "Search a city, a court...",
                                  pt: "Buscar cidade, quadra...",
                                  es: "Buscar ciudad, pista...",
                                  it: "Cerca una città, un campo...",
                                ),
                                hintStyle: const TextStyle(color: Colors.white54),
                                filled: true,
                                fillColor: Colors.white.withValues(alpha: 0.1),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                                prefixIcon: const Icon(Icons.search, color: Colors.white54),
                              ),
                              onChanged: _searchLocation,
                              onSubmitted: (value) {
                                final query = value.trim();
                                if (query.isEmpty) return;
                                final cleanQuery = _removeAccents(query).toLowerCase();
                                final tokens = cleanQuery.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
                                final courts = context.read<AppState>().courts;
                                final matchingCourts = courts.where((court) {
                                  final nameNorm = _removeAccents(court.name).toLowerCase();
                                  final cityNorm = _removeAccents(court.city).toLowerCase();
                                  final countryNorm = _removeAccents(court.country).toLowerCase();
                                  final descNorm = _removeAccents(court.description ?? '').toLowerCase();
                                  return tokens.every((tok) =>
                                      nameNorm.contains(tok) ||
                                      cityNorm.contains(tok) ||
                                      countryNorm.contains(tok) ||
                                      descNorm.contains(tok));
                                }).toList();

                                if (matchingCourts.isNotEmpty) {
                                  final court = matchingCourts.first;
                                  _goToLocation(court.latitude, court.longitude);
                                  _openCourtDetails(context, court);
                                } else {
                                  _searchExternalCity(query);
                                }
                              },
                            ),

                            FeatureDiscoveryBubble(
                              featureKey: 'map_filters',
                              title: AppL10n.tr(
                                context,
                                fr: "Explorez les spots de Beach Tennis 🏖️",
                                en: "Discover Beach Tennis Spots 🏖️",
                                pt: "Explore as quadras e arenas 🏖️",
                                es: "Explora las pistas de Beach Tennis 🏖️",
                                it: "Esplora i campi di Beach Tennis 🏖️",
                              ),
                              message: AppL10n.tr(
                                context,
                                fr: "Filtrez en un clic entre plages libres gratuites et clubs avec filets ou éclairage. Touchez un marqueur pour voir la météo et les infos !",
                                en: "Filter easily between free public beaches and clubs with nets or lighting. Tap any pin to see live weather and spot details!",
                                pt: "Filtre em 1 toque entre praias públicas gratuitas e arenas com iluminação. Toque no marcador para ver o vento e a previsão !",
                                es: "Filtra entre playas públicas gratuitas y clubes iluminados. ¡Toca un marcador para ver el viento y los detalles!",
                                it: "Filtra tra spiagge libere e club con reti o illuminazione. Tocca un marcatore per vedere il meteo e i dettagli!",
                              ),
                              icon: Icons.map_rounded,
                              margin: const EdgeInsets.only(top: 8, bottom: 4),
                            ),

                            // Filtres rapides d'accès & pays
                            Consumer<AppState>(
                              builder: (context, appState, child) {
                                return Padding(
                                  padding: const EdgeInsets.only(top: 10.0),
                                  child: SizedBox(
                                    height: 32,
                                    child: ListView(
                                      scrollDirection: Axis.horizontal,
                                      children: [
                                        _buildMapFilterChip(
                                          label: AppL10n.tr(context, fr: "Tous 🌍", en: "All 🌍", pt: "Todos 🌍", es: "Todos 🌍", it: "Tutti 🌍"),
                                          isSelected: appState.selectedCourtFilter == 'ALL' &&
                                              appState.selectedCourtCountry == 'ALL' &&
                                              !appState.courtFilterHasNet &&
                                              !appState.courtFilterHasLights &&
                                              !appState.courtFilterIndoor,
                                          onTap: () => appState.resetCourtFilters(),
                                        ),
                                        _buildMapFilterChip(
                                          label: AppL10n.tr(context, fr: "🏖️ Plages libres", en: "🏖️ Free Beaches", pt: "🏖️ Praias livres", es: "🏖️ Playas libres", it: "🏖️ Spiagge libere"),
                                          isSelected: appState.selectedCourtFilter == 'BEACH_FREE',
                                          onTap: () {
                                            appState.setCourtFilter(appState.selectedCourtFilter == 'BEACH_FREE' ? 'ALL' : 'BEACH_FREE');
                                          },
                                        ),
                                        _buildMapFilterChip(
                                          label: AppL10n.tr(context, fr: "🏢 Clubs & Complexes", en: "🏢 Clubs & Facilities", pt: "🏢 Arenas & Clubes", es: "🏢 Clubes y Centros", it: "🏢 Club & Impianti"),
                                          isSelected: appState.selectedCourtFilter == 'CLUB_FACILITY',
                                          onTap: () {
                                            appState.setCourtFilter(appState.selectedCourtFilter == 'CLUB_FACILITY' ? 'ALL' : 'CLUB_FACILITY');
                                          },
                                        ),
                                        _buildMapFilterChip(
                                          label: AppL10n.tr(context, fr: "🏠 Indoor", en: "🏠 Indoor", pt: "🏠 Coberto", es: "🏠 Indoor", it: "🏠 Indoor"),
                                          isSelected: appState.courtFilterIndoor,
                                          onTap: () => appState.toggleCourtIndoorFilter(),
                                        ),
                                        _buildMapFilterChip(
                                          label: AppL10n.tr(context, fr: "🥅 Filet sur place", en: "🥅 Net available", pt: "🥅 Rede no local", es: "🥅 Red disponible", it: "🥅 Rete sul posto"),
                                          isSelected: appState.courtFilterHasNet,
                                          onTap: () => appState.toggleCourtNetFilter(),
                                        ),
                                        _buildMapFilterChip(
                                          label: AppL10n.tr(context, fr: "💡 Éclairage", en: "💡 Floodlights", pt: "💡 Iluminação", es: "💡 Iluminación", it: "💡 Illuminazione"),
                                          isSelected: appState.courtFilterHasLights,
                                          onTap: () => appState.toggleCourtLightsFilter(),
                                        ),
                                        _buildMapFilterChip(
                                          label: AppL10n.tr(context, fr: "🇫🇷 France", en: "🇫🇷 France", pt: "🇫🇷 França", es: "🇫🇷 Francia", it: "🇫🇷 Francia"),
                                          isSelected: appState.selectedCourtCountry == 'FR',
                                          onTap: () {
                                            appState.setCourtCountry(appState.selectedCourtCountry == 'FR' ? 'ALL' : 'FR');
                                          },
                                        ),
                                        _buildMapFilterChip(
                                          label: AppL10n.tr(context, fr: "🇪🇸 Espagne", en: "🇪🇸 Spain", pt: "🇪🇸 Espanha", es: "🇪🇸 España", it: "🇪🇸 Spagna"),
                                          isSelected: appState.selectedCourtCountry == 'ES',
                                          onTap: () {
                                            appState.setCourtCountry(appState.selectedCourtCountry == 'ES' ? 'ALL' : 'ES');
                                          },
                                        ),
                                        _buildMapFilterChip(
                                          label: AppL10n.tr(context, fr: "🇮🇹 Italie", en: "🇮🇹 Italy", pt: "🇮🇹 Itália", es: "🇮🇹 Italia", it: "🇮🇹 Italia"),
                                          isSelected: appState.selectedCourtCountry == 'IT',
                                          onTap: () {
                                            appState.setCourtCountry(appState.selectedCourtCountry == 'IT' ? 'ALL' : 'IT');
                                          },
                                        ),
                                        _buildMapFilterChip(
                                          label: AppL10n.tr(context, fr: "🇧🇷 Brésil", en: "🇧🇷 Brazil", pt: "🇧🇷 Brasil", es: "🇧🇷 Brasil", it: "🇧🇷 Brasile"),
                                          isSelected: appState.selectedCourtCountry == 'BR',
                                          onTap: () {
                                            appState.setCourtCountry(appState.selectedCourtCountry == 'BR' ? 'ALL' : 'BR');
                                          },
                                        ),
                                        _buildMapFilterChip(
                                          label: AppL10n.tr(context, fr: "🌐 Monde", en: "🌐 World", pt: "🌐 Mundo", es: "🌐 Mundo", it: "🌐 Mondo"),
                                          isSelected: appState.selectedCourtCountry == 'WORLD',
                                          onTap: () {
                                            appState.setCourtCountry(appState.selectedCourtCountry == 'WORLD' ? 'ALL' : 'WORLD');
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),

                            if (_isSearching)
                              const Padding(
                                padding: EdgeInsets.all(8.0),
                                child: Center(child: CircularProgressIndicator(color: AppColors.coral)),
                              )
                            else if (_searchResults.isNotEmpty)
                              Container(
                                margin: const EdgeInsets.only(top: 10),
                                constraints: const BoxConstraints(maxHeight: 290),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0F1B29).withValues(alpha: 0.96),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: AppColors.gold.withValues(alpha: 0.5), width: 1.2),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.6),
                                      blurRadius: 16,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                                ),
                                child: ListView.separated(
                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                  shrinkWrap: true,
                                  itemCount: _searchResults.length,
                                  separatorBuilder: (ctx, i) => Divider(color: Colors.white.withValues(alpha: 0.08), height: 1),
                                  itemBuilder: (ctx, i) {
                                    final item = _searchResults[i];
                                    
                                    // ➕ Option 1 : Saisie / Déclaration manuelle
                                    if (item is Map && item["isManualAdd"] == true) {
                                      return InkWell(
                                        onTap: () {
                                          FocusScope.of(context).unfocus();
                                          final queryText = item["query"] as String;
                                          setState(() => _searchResults = []);
                                          _showSuggestCourtDialog(context, initialName: queryText);
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                          decoration: BoxDecoration(
                                            color: AppColors.coral.withValues(alpha: 0.12),
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          child: Row(
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.all(8),
                                                decoration: BoxDecoration(
                                                  gradient: const LinearGradient(
                                                    colors: [Color(0xFFE8604C), Color(0xFFF4A535)],
                                                  ),
                                                  borderRadius: BorderRadius.circular(10),
                                                ),
                                                child: const Icon(Icons.add_location_alt_rounded, color: Colors.white, size: 18),
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      "➕ Déclarer « ${item["query"]} »",
                                                      style: const TextStyle(
                                                        color: AppColors.gold, 
                                                        fontSize: 13, 
                                                        fontWeight: FontWeight.w900,
                                                      ),
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                    const SizedBox(height: 2),
                                                    const Text(
                                                      "Terrain introuvable ? Ajoutez-le sur la carte !",
                                                      style: TextStyle(color: Colors.white70, fontSize: 11),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const Icon(Icons.arrow_forward_ios_rounded, color: AppColors.gold, size: 14),
                                            ],
                                          ),
                                        ),
                                      );
                                    }

                                    // 🌍 Option 2 : Recherche de Ville OpenStreetMap
                                    if (item is Map && item["isExternal"] == true) {
                                      return ListTile(
                                        dense: true,
                                        leading: Container(
                                          padding: const EdgeInsets.all(6),
                                          decoration: BoxDecoration(
                                            color: Colors.blueAccent.withValues(alpha: 0.2),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: const Icon(Icons.travel_explore, color: Colors.lightBlueAccent, size: 18),
                                        ),
                                        title: Text(
                                          "Centrer la carte sur « ${item["query"]} »",
                                          style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        subtitle: const Text("Rechercher cette ville sur la carte", style: TextStyle(color: Colors.white54, fontSize: 10.5)),
                                        onTap: () => _searchExternalCity(item["query"]),
                                      );
                                    }
                                    
                                    // 🎾 Option 3 : Terrain existant suggéré
                                    final CourtModel court = item as CourtModel;
                                    final userPos = context.read<AppState>().currentPosition;
                                    String? distStr;
                                    if (userPos != null) {
                                      final d = Geolocator.distanceBetween(userPos.latitude, userPos.longitude, court.latitude, court.longitude) / 1000.0;
                                      distStr = "${d.toStringAsFixed(1)} km";
                                    }

                                    return ListTile(
                                      dense: true,
                                      leading: Container(
                                        padding: const EdgeInsets.all(6),
                                        decoration: BoxDecoration(
                                          color: AppColors.coral.withValues(alpha: 0.2),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: const Icon(Icons.sports_tennis_rounded, color: AppColors.coral, size: 18),
                                      ),
                                      title: Text(
                                        court.name, 
                                        style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      subtitle: Row(
                                        children: [
                                          Text(court.city, style: const TextStyle(color: Colors.white70, fontSize: 11)),
                                          if (distStr != null) ...[
                                            const SizedBox(width: 6),
                                            Text("• $distStr", style: const TextStyle(color: AppColors.gold, fontSize: 11, fontWeight: FontWeight.bold)),
                                          ],
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: Colors.white.withValues(alpha: 0.1),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              court.accessType == 'BEACH_FREE'
                                                  ? AppL10n.tr(context, fr: 'Plage libre', en: 'Free Beach', pt: 'Praia livre', es: 'Playa libre', it: 'Spiaggia libera')
                                                  : AppL10n.tr(context, fr: 'Club', en: 'Club', pt: 'Clube', es: 'Club', it: 'Club'),
                                              style: const TextStyle(color: Colors.white60, fontSize: 9.5),
                                            ),
                                          ),
                                        ],
                                      ),
                                      trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white38, size: 18),
                                      onTap: () {
                                        _goToLocation(court.latitude, court.longitude);
                                        _openCourtDetails(context, court);
                                      },
                                    );
                                  },
                                ),
                              )
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMapFilterChip({required String label, required bool isSelected, required VoidCallback onTap}) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.gold : Colors.white.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: isSelected ? AppColors.gold : Colors.white.withValues(alpha: 0.25)),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: isSelected ? Colors.black : Colors.white,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                fontSize: 11,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCourtsListView(List<CourtModel> courts) {
    if (courts.isEmpty) {
      return Container(
        color: const Color(0xFF0F172A),
        padding: const EdgeInsets.only(top: 260, left: 24, right: 24),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.beach_access_rounded, color: Colors.white24, size: 48),
              const SizedBox(height: 12),
              Text(
                AppL10n.tr(context,
                  fr: "Aucun spot ne correspond à vos filtres",
                  en: "No spot matches your filters",
                  pt: "Nenhum local corresponde aos seus filtros",
                  es: "Ningún spot coincide con tus filtros",
                  it: "Nessun campo corrisponde ai tuoi filtri",
                ),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const SizedBox(height: 6),
              Text(
                AppL10n.tr(context,
                  fr: "Essayez de réinitialiser les filtres pour voir les 212 terrains.",
                  en: "Try resetting filters to view all 212 courts.",
                  pt: "Tente redefinir os filtros para ver as 212 quadras.",
                  es: "Prueba a restablecer los filtros para ver las 212 pistas.",
                  it: "Prova a reimpostare i filtri per vedere tutti i 212 campi.",
                ),
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => context.read<AppState>().resetCourtFilters(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.gold,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: Text(
                  AppL10n.tr(context,
                    fr: "Réinitialiser les filtres",
                    en: "Reset filters",
                    pt: "Redefinir filtros",
                    es: "Restablecer filtros",
                    it: "Reimposta filtri",
                  ),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final userPos = context.read<AppState>().currentPosition;

    return Container(
      color: const Color(0xFF0A0F1D),
      child: ListView.builder(
        padding: const EdgeInsets.only(top: 250, bottom: 120, left: 16, right: 16),
        itemCount: courts.length,
        itemBuilder: (context, index) {
          final court = courts[index];
          final flag = _getCourtFlag(court);
          String? distStr;
          if (userPos != null) {
            final d = Geolocator.distanceBetween(userPos.latitude, userPos.longitude, court.latitude, court.longitude) / 1000.0;
            distStr = "${d.toStringAsFixed(1)} km";
          }

          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12), width: 1.2),
            ),
            child: InkWell(
              onTap: () {
                _openCourtDetails(context, court);
              },
              borderRadius: BorderRadius.circular(18),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(flag, style: const TextStyle(fontSize: 20)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                court.name,
                                style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w900),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                "${court.city.isNotEmpty ? court.city : court.country} • ${court.courtCount} terrain${court.courtCount > 1 ? 's' : ''}",
                                style: const TextStyle(color: Colors.white60, fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                        if (distStr != null) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppColors.gold.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.gold.withValues(alpha: 0.4)),
                            ),
                            child: Text(
                              distStr,
                              style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.bold, fontSize: 11),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            court.accessType == 'BEACH_FREE'
                                ? AppL10n.tr(context, fr: '🏖️ Plage libre', en: '🏖️ Free Beach', pt: '🏖️ Praia livre', es: '🏖️ Playa libre', it: '🏖️ Spiaggia libera')
                                : (court.accessType == 'RENTAL'
                                    ? AppL10n.tr(context, fr: '💳 Location', en: '💳 Rental', pt: '💳 Aluguel', es: '💳 Alquiler', it: '💳 Noleggio')
                                    : AppL10n.tr(context, fr: '🏢 Club', en: '🏢 Club', pt: '🏢 Clube', es: '🏢 Club', it: '🏢 Club')),
                            style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (court.hasNet) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              AppL10n.tr(context, fr: "🥅 Filet OK", en: "🥅 Net OK", pt: "🥅 Rede OK", es: "🥅 Red OK", it: "🥅 Rete OK"),
                              style: const TextStyle(color: Color(0xFF10B981), fontSize: 10, fontWeight: FontWeight.bold),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        if (court.hasLights) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.amber.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              AppL10n.tr(context, fr: "💡 Éclairage", en: "💡 Floodlights", pt: "💡 Iluminação", es: "💡 Iluminación", it: "💡 Illuminazione"),
                              style: const TextStyle(color: Colors.amber, fontSize: 10, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                        const Spacer(),
                        InkWell(
                          onTap: () async {
                            final uri = Uri.parse("https://www.google.com/maps/search/?api=1&query=${court.latitude},${court.longitude}");
                            if (await canLaunchUrl(uri)) {
                              await launchUrl(uri, mode: LaunchMode.externalApplication);
                            }
                          },
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF008069),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.navigation_rounded, size: 12, color: Colors.white),
                                SizedBox(width: 4),
                                Text("GPS", style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _openCourtDetails(BuildContext context, CourtModel court) {
    if (kIsWeb) {
      setState(() => _isDetailsOpen = true);
      showDialog(
        context: context,
        barrierDismissible: true,
        barrierColor: Colors.black.withValues(alpha: 0.65),
        builder: (ctx) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 580,
              maxHeight: MediaQuery.of(ctx).size.height * 0.88,
            ),
            child: _buildCourtDetails(ctx, court, isWebDialog: true),
          ),
        ),
      ).then((_) {
        if (mounted) setState(() => _isDetailsOpen = false);
      });
    } else {
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => _buildCourtDetails(ctx, court, isWebDialog: false),
      );
    }
  }

  Widget _buildCourtDetails(BuildContext context, CourtModel court, {bool isWebDialog = false}) {
    // Flags
    final String flag = _getCourtFlag(court);

    // Access Type Pill details
    Color accessColor;
    IconData accessIcon;
    String accessLabel;
    if (court.accessType == 'BEACH_FREE') {
      accessColor = const Color(0xFF00B4D8); // Sky / Beach
      accessIcon = Icons.beach_access_rounded;
      accessLabel = AppL10n.tr(context,
          fr: "Plage Libre (Amener son filet)",
          en: "Free Beach (Bring your net)",
          pt: "Praia Livre (Levar rede e linhas)",
          es: "Playa Libre (Traer red)",
          it: "Spiaggia Libera (Portare rete)");
    } else if (court.accessType == 'PUBLIC_FREE') {
      accessColor = const Color(0xFF2EC4B6); // Emerald green
      accessIcon = Icons.check_circle_rounded;
      accessLabel = AppL10n.tr(context,
          fr: "Terrain Équipé Gratuit",
          en: "Free Equipped Court",
          pt: "Quadra Equipada Gratuita",
          es: "Pista Equipada Gratuita",
          it: "Campo Attrezzato Gratuito");
    } else if (court.accessType == 'RENTAL') {
      accessColor = AppColors.coral;
      accessIcon = Icons.credit_card_rounded;
      accessLabel = court.priceInfo != null && court.priceInfo!.isNotEmpty
          ? court.priceInfo!
          : AppL10n.tr(context,
              fr: "Location à l'heure",
              en: "Hourly Rental",
              pt: "Locação por Hora",
              es: "Alquiler por Hora",
              it: "Noleggio a Ore");
    } else {
      accessColor = AppColors.gold;
      accessIcon = Icons.lock_rounded;
      accessLabel = AppL10n.tr(context,
          fr: "Réservé Adhérents Club",
          en: "Club Members Only",
          pt: "Exclusivo Sócios do Clube",
          es: "Exclusivo Socios Club",
          it: "Riservato Soci Circolo");
    }

    return SafeArea(
      child: ClipRRect(
        borderRadius: isWebDialog ? BorderRadius.circular(28) : const BorderRadius.only(topLeft: Radius.circular(32), topRight: Radius.circular(32)),
        child: _MapGlassBlur(
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.85,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.88),
              borderRadius: isWebDialog ? BorderRadius.circular(28) : const BorderRadius.only(topLeft: Radius.circular(32), topRight: Radius.circular(32)),
              border: Border.all(color: Colors.white.withValues(alpha: 0.25), width: 1.5),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                if (isWebDialog) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text("FICHE SPOT BEACH TENNIS", style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold)),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, color: Colors.white70),
                        onPressed: () => Navigator.pop(context),
                        splashRadius: 20,
                        tooltip: "Fermer",
                      ),
                    ],
                  ),
                ] else ...[
                  Center(
                    child: Container(
                      width: 44,
                      height: 5,
                      decoration: BoxDecoration(color: Colors.white30, borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                
                // En-tête : Nom + Drapeau & Ville
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(court.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Colors.white, height: 1.2)),
                          const SizedBox(height: 4),
                          Text(
                            "$flag ${court.city.isNotEmpty ? court.city : court.country} (${court.courtCount} terrain${court.courtCount > 1 ? 's' : ''})",
                            style: const TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: (court.isIndoor ? const Color(0xFF10B981) : AppColors.gold).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: (court.isIndoor ? const Color(0xFF10B981) : AppColors.gold).withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text(
                        court.isIndoor ? "INDOOR" : "SABLE FIN",
                        style: TextStyle(
                          color: court.isIndoor ? const Color(0xFF34D399) : AppColors.gold,
                          fontWeight: FontWeight.w900,
                          fontSize: 10,
                        ),
                      ),
                    )
                  ],
                ),
                const SizedBox(height: 14),

                // 🏷️ Pastille Type d'Accès Principale
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: accessColor.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: accessColor.withValues(alpha: 0.7), width: 1.5),
                  ),
                  child: Row(
                    children: [
                      Icon(accessIcon, color: accessColor, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          accessLabel,
                          style: TextStyle(fontSize: 14, color: accessColor, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // 🥅 Pastille Filet & Lignes
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        court.hasNet ? Icons.sports_tennis_rounded : Icons.backpack_rounded,
                        color: court.hasNet ? Colors.greenAccent : Colors.orangeAccent,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          court.hasNet
                              ? AppL10n.tr(context,
                                  fr: "Filet et lignes permanents en place ✓",
                                  en: "Permanent net & lines in place ✓",
                                  pt: "Rede e linhas permanentes no local ✓",
                                  es: "Red y líneas permanentes instaladas ✓",
                                  it: "Rete e linee permanenti presenti ✓")
                              : AppL10n.tr(context,
                                  fr: "Amener son filet et ses lignes portables",
                                  en: "Bring portable net and boundary lines",
                                  pt: "Trazer rede e linhas portáteis",
                                  es: "Traer red y líneas portátiles",
                                  it: "Portare rete e linee portatili"),
                          style: TextStyle(
                            fontSize: 12,
                            color: court.hasNet ? Colors.white : Colors.orangeAccent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                if (court.description != null && court.description!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    court.description!,
                    style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.3),
                  ),
                ],

                const SizedBox(height: 14),

                // 🚿 Commodités (Douches & Éclairage)
                Row(
                  children: [
                    _buildAmenityChip(Icons.shower, AppL10n.tr(context, fr: "Douches", en: "Showers", pt: "Duchas", es: "Duchas", it: "Docce"), court.hasShowers),
                    const SizedBox(width: 8),
                    _buildAmenityChip(Icons.lightbulb_outline, AppL10n.tr(context, fr: "Éclairage", en: "Lighting", pt: "Iluminação", es: "Iluminación", it: "Illuminazione"), court.hasLights),
                    const SizedBox(width: 8),
                    _buildAmenityChip(Icons.local_bar_outlined, AppL10n.tr(context, fr: "Buvette / Bar", en: "Bar / Snacks", pt: "Bar / Lanchonete", es: "Bar / Cafetería", it: "Bar / Ristoro"), court.hasBar),
                  ],
                ),

                const SizedBox(height: 16),

                // Indoor Badge or Weather Badge
                if (court.isIndoor)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: const Color(0xFF10B981).withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981).withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.home_work_rounded,
                            color: Color(0xFF34D399),
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                AppL10n.tr(
                                  context,
                                  fr: "Complexe Indoor · Terrains couverts",
                                  en: "Indoor Complex · Covered Courts",
                                  pt: "Arena Coberta · Quadras Indoor",
                                  es: "Complejo Indoor · Pistas cubiertas",
                                  it: "Complesso Indoor · Campi coperti",
                                ),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                AppL10n.tr(
                                  context,
                                  fr: "Jouable toute l'année, à l'abri du vent et de la pluie",
                                  en: "Playable year-round, sheltered from wind and rain",
                                  pt: "Jogável o ano todo, protegido do vento e da chuva",
                                  es: "Jugable todo el año, protegido del viento y la lluvia",
                                  it: "Giocabile tutto l'anno, al riparo da vento e pioggia",
                                ),
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  BeachWeatherWidget(
                    latitude: court.latitude,
                    longitude: court.longitude,
                  ),
                const SizedBox(height: 14),

                // Objets Perdus / Trouvés (Lost & Found)
                InkWell(
                  onTap: () {
                    Navigator.pop(context); // Fermer les détails du terrain
                    if (mounted) _showLostAndFoundDialog(this.context, court);
                  },
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.search, color: AppColors.gold, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(AppLocalizations.of(context).mapLostFoundBtn, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                              StreamBuilder<QuerySnapshot>(
                                stream: FirebaseFirestore.instance.collection('courts').doc(court.id).collection('lost_and_found').snapshots(),
                                builder: (context, snapshot) {
                                  int count = snapshot.hasData ? snapshot.data!.docs.length : 0;
                                  return Text(AppLocalizations.of(context).mapLostFoundCount(count), style: const TextStyle(color: Colors.white54, fontSize: 11));
                                }
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right, color: Colors.white54, size: 18),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Boutons d'Action Directe (GPS + Réservation + Créer Match)
                Row(
                  children: [
                    // Itinéraire GPS
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF008069),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        icon: const Icon(Icons.navigation_rounded, size: 18),
                        label: Text(AppL10n.tr(context, fr: "Itinéraire GPS", en: "GPS Directions", pt: "Itinerário GPS", es: "Ruta GPS", it: "Indicazioni GPS"), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                        onPressed: () async {
                          final uri = Uri.parse("https://www.google.com/maps/search/?api=1&query=${court.latitude},${court.longitude}");
                          if (await canLaunchUrl(uri)) {
                            await launchUrl(uri, mode: LaunchMode.externalApplication);
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),

                    // Contact Réservation si présent
                    if (court.bookingContact != null && court.bookingContact!.isNotEmpty) ...[
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.coral,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          ),
                          icon: const Icon(Icons.phone_rounded, size: 18),
                          label: Text(AppL10n.tr(context, fr: "Réserver", en: "Book", pt: "Reservar", es: "Reservar", it: "Prenota"), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                          onPressed: () async {
                            final phoneMatch = RegExp(r'\+?\d[\d\s]{7,15}').firstMatch(court.bookingContact!);
                            if (phoneMatch != null) {
                              final cleanPhone = phoneMatch.group(0)!.replaceAll(' ', '');
                              final uri = Uri.parse("tel:$cleanPhone");
                              if (await canLaunchUrl(uri)) {
                                await launchUrl(uri);
                              }
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text("Contact : ${court.bookingContact}")),
                              );
                            }
                          },
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),

                // Boutons Utilitaires : Partage & Suggérer une info
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.share_rounded, size: 16, color: Colors.greenAccent),
                        label: Text(AppL10n.tr(context, fr: "Partager", en: "Share", pt: "Compartilhar", es: "Compartir", it: "Condividi"), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                        onPressed: () => _shareCourt(court),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: BorderSide(color: AppColors.gold.withValues(alpha: 0.3)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.lightbulb_outline_rounded, size: 16, color: AppColors.gold),
                        label: Text(AppL10n.tr(context, fr: "Enrichir infos", en: "Update info", pt: "Atualizar dados", es: "Completar info", it: "Aggiorna info"), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                        onPressed: () {
                          Navigator.pop(context);
                          if (mounted) _showSuggestEditCourtDialog(this.context, court);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Bouton Créer une Partie ici
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.gold,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    icon: const Icon(Icons.add_circle_outline_rounded, color: Colors.black, size: 20),
                    label: Text(
                      AppL10n.tr(context,
                        fr: "Organiser un match sur ce terrain",
                        en: "Organize a match on this court",
                        pt: "Organizar uma partida nesta quadra",
                        es: "Organizar un partido en esta pista",
                        it: "Organizza una partita su questo campo",
                      ),
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                    ),
                    onPressed: () {
                      Navigator.pop(context);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => CreateMatchScreen(preselectedCourt: court),
                        ),
                      );
                    },
                  ),
                ),

                const SizedBox(height: 20),

                // ADMIN CONTROLS
                Consumer<AppState>(
                  builder: (context, appState, child) {
                    if (appState.currentUser?.isAdmin == true) {
                      return Column(
                        children: [
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.redAccent.withValues(alpha: 0.9),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                              ),
                              icon: const Icon(Icons.delete_forever),
                              label: Text(AppLocalizations.of(context).mapAdminDeleteCourtBtn, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                              onPressed: () {
                                showDialog(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    backgroundColor: Colors.grey[900],
                                    title: Text(AppLocalizations.of(context).mapAdminDeleteTitle, style: const TextStyle(color: Colors.white)),
                                    content: Text(AppLocalizations.of(context).mapAdminDeleteContent(court.name), style: const TextStyle(color: Colors.white70)),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(ctx),
                                        child: Text(AppLocalizations.of(context).mapBtnCancel, style: const TextStyle(color: Colors.white54)),
                                      ),
                                      ElevatedButton(
                                        style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
                                        onPressed: () async {
                                          Navigator.pop(ctx); // close dialog
                                          Navigator.pop(context); // close bottom sheet
                                          try {
                                            await FirebaseFirestore.instance.collection('courts').doc(court.id).delete();
                                            await appState.loadData();
                                          } catch (e) {
                                            debugPrint("Erreur suppression: $e");
                                          }
                                        },
                                        child: Text(AppLocalizations.of(context).mapBtnDelete, style: const TextStyle(color: Colors.white)),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                      );
                    }
                    return const SizedBox.shrink();
                  }
                ),
              ],
            ),
          ),
        ),
      ),
    ));
  }

  Widget _buildAmenityChip(IconData icon, String label, bool isAvailable) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: isAvailable ? Colors.white.withValues(alpha: 0.1) : Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isAvailable ? Colors.white38 : Colors.white12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: isAvailable ? Colors.greenAccent : Colors.white38),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: isAvailable ? Colors.white70 : Colors.white38,
              decoration: isAvailable ? null : TextDecoration.lineThrough,
            ),
          ),
        ],
      ),
    );
  }


  Future<void> _contactReporter(BuildContext context, String targetUserId, String targetUserName, String? targetUserPhoto) async {
    final appState = context.read<AppState>();
    final currentUser = appState.currentUser;
    if (currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Connectez-vous pour contacter ce joueur.")));
      return;
    }
    if (targetUserId == currentUser.id) return;

    UserModel? targetUser;
    try {
      final doc = await FirebaseFirestore.instance.collection('users').doc(targetUserId).get();
      if (doc.exists && doc.data() != null) {
        targetUser = UserModel.fromMap(doc.data()!, doc.id);
      }
    } catch (_) {}

    targetUser ??= UserModel(
      id: targetUserId,
      displayName: targetUserName,
      photoUrl: targetUserPhoto,
      level: 3,
      eloScore: 1200,
      location: 'Marseille',
      isPremium: false,
      createdAt: DateTime.now(),
    );

    if (context.mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => ChatDetailScreen(otherUser: targetUser!),
        ),
      );
    }
  }

  void _showLostAndFoundDialog(BuildContext context, CourtModel court) {
    bool isCreating = false;
    String createType = 'perdu';
    final TextEditingController textCtrl = TextEditingController();
    bool isSaving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final currentUser = context.read<AppState>().currentUser;

          return ClipRRect(
            borderRadius: const BorderRadius.only(topLeft: Radius.circular(32), topRight: Radius.circular(32)),
            child: _MapGlassBlur(
              child: Container(
                height: MediaQuery.of(ctx).size.height * 0.80,
                padding: EdgeInsets.only(
                  top: 24, 
                  left: 20, 
                  right: 20,
                  bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F1B29).withValues(alpha: 0.96),
                  borderRadius: const BorderRadius.only(topLeft: Radius.circular(32), topRight: Radius.circular(32)),
                  border: Border.all(color: AppColors.gold.withValues(alpha: 0.4), width: 1.5),
                ),
                child: isCreating
                    // ✍️ VUE 1 : Formulaire de Déclaration Immédiat (Fluide & Réactif)
                    ? SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                TextButton.icon(
                                  onPressed: () => setModalState(() => isCreating = false),
                                  icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.gold, size: 14),
                                  label: const Text("Retour", style: TextStyle(color: AppColors.gold, fontWeight: FontWeight.bold)),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.close, color: Colors.white70),
                                  onPressed: () => Navigator.pop(ctx),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: createType == 'perdu' ? Colors.redAccent.withValues(alpha: 0.2) : Colors.green.withValues(alpha: 0.2),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    createType == 'perdu' ? Icons.search_off_rounded : Icons.check_circle_outline_rounded,
                                    color: createType == 'perdu' ? Colors.redAccent : Colors.greenAccent,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  createType == 'perdu' ? "Signaler un objet perdu" : "Signaler un objet trouvé",
                                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              court.name,
                              style: const TextStyle(color: AppColors.gold, fontSize: 13, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 18),

                            // Sélecteur Type (Perdu / Trouvé)
                            Container(
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: GestureDetector(
                                      onTap: () => setModalState(() => createType = 'perdu'),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(vertical: 8),
                                        decoration: BoxDecoration(
                                          color: createType == 'perdu' ? Colors.redAccent : Colors.transparent,
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        alignment: Alignment.center,
                                        child: const Text("🔴 J'ai perdu", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: GestureDetector(
                                      onTap: () => setModalState(() => createType = 'trouvé'),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(vertical: 8),
                                        decoration: BoxDecoration(
                                          color: createType == 'trouvé' ? Colors.green : Colors.transparent,
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        alignment: Alignment.center,
                                        child: const Text("🟢 J'ai trouvé", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),

                            TextField(
                              controller: textCtrl,
                              maxLines: 4,
                              style: const TextStyle(color: Colors.white),
                              decoration: InputDecoration(
                                hintText: createType == 'perdu'
                                    ? "Décrivez l'objet perdu (ex: Raquette Drop Shot verte oubliée sur le banc n°2, casquette noire...)"
                                    : "Décrivez l'objet trouvé (ex: Lunettes de soleil Oakley retrouvées au bord du court...)",
                                hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                                filled: true,
                                fillColor: Colors.white.withValues(alpha: 0.06),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                              ),
                            ),
                            const SizedBox(height: 20),

                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: createType == 'perdu' ? Colors.redAccent : Colors.green,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 15),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                ),
                                onPressed: isSaving ? null : () async {
                                  final desc = textCtrl.text.trim();
                                  if (desc.isEmpty) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text("Veuillez décrire l'objet.")),
                                    );
                                    return;
                                  }

                                  setModalState(() => isSaving = true);
                                  try {
                                    final user = context.read<AppState>().currentUser;
                                    await FirebaseFirestore.instance.collection('courts').doc(court.id).collection('lost_and_found').add({
                                      'type': createType,
                                      'description': desc,
                                      'userId': user?.id ?? 'unknown',
                                      'userName': user?.displayName ?? 'Joueur BeachMatch',
                                      'userPhoto': user?.photoUrl,
                                      'createdAt': FieldValue.serverTimestamp(),
                                    });

                                    textCtrl.clear();
                                    setModalState(() {
                                      isSaving = false;
                                      isCreating = false;
                                    });

                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text("Votre signalement a été publié avec succès !"),
                                          backgroundColor: Colors.green,
                                        ),
                                      );
                                    }
                                  } catch (e) {
                                    setModalState(() => isSaving = false);
                                    debugPrint("Erreur ajout objet: $e");
                                  }
                                },
                                child: isSaving
                                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                                    : const Text("Publier le signalement", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                              ),
                            ),
                          ],
                        ),
                      )
                    // 📋 VUE 2 : Liste des Signalements + Profils & Contact Direct
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Row(
                                children: [
                                  Icon(Icons.search_rounded, color: AppColors.gold, size: 22),
                                  SizedBox(width: 8),
                                  Text("Objets Perdus & Trouvés", style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900)),
                                ],
                              ),
                              IconButton(
                                icon: const Icon(Icons.close, color: Colors.white70),
                                onPressed: () => Navigator.pop(ctx),
                              ),
                            ],
                          ),
                          Text(court.name, style: const TextStyle(color: AppColors.gold, fontSize: 13, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 14),

                          Expanded(
                            child: StreamBuilder<QuerySnapshot>(
                              stream: FirebaseFirestore.instance
                                  .collection('courts')
                                  .doc(court.id)
                                  .collection('lost_and_found')
                                  .orderBy('createdAt', descending: true)
                                  .snapshots(),
                              builder: (context, snapshot) {
                                if (snapshot.connectionState == ConnectionState.waiting) {
                                  return const Center(child: CircularProgressIndicator(color: AppColors.coral));
                                }
                                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                                  return Center(
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Icon(Icons.beach_access_rounded, size: 48, color: Colors.white.withValues(alpha: 0.2)),
                                        const SizedBox(height: 12),
                                        const Text(
                                          "Aucun objet signalé sur ce terrain",
                                          style: TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w600),
                                        ),
                                        const SizedBox(height: 4),
                                        const Text(
                                          "Vous avez perdu ou trouvé quelque chose ? Signalez-le ci-dessous !",
                                          style: TextStyle(color: Colors.white38, fontSize: 11),
                                          textAlign: TextAlign.center,
                                        ),
                                      ],
                                    ),
                                  );
                                }

                                final items = snapshot.data!.docs;
                                return ListView.builder(
                                  itemCount: items.length,
                                  itemBuilder: (context, index) {
                                    final doc = items[index];
                                    final data = doc.data() as Map<String, dynamic>;
                                    final isLost = data['type'] == 'perdu';
                                    final date = (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now();
                                    final daysAgo = DateTime.now().difference(date).inDays;
                                    final timeStr = daysAgo == 0 ? "Aujourd'hui" : (daysAgo == 1 ? "Hier" : "Il y a $daysAgo j");
                                    final reporterId = data['userId'] as String? ?? 'unknown';
                                    final reporterName = data['userName'] as String? ?? 'Joueur BeachMatch';
                                    final reporterPhoto = data['userPhoto'] as String?;
                                    final isMine = currentUser != null && currentUser.id == reporterId;

                                    return Container(
                                      margin: const EdgeInsets.only(bottom: 12),
                                      padding: const EdgeInsets.all(14),
                                      decoration: BoxDecoration(
                                        color: isLost ? Colors.redAccent.withValues(alpha: 0.08) : Colors.green.withValues(alpha: 0.08),
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                          color: isLost ? Colors.redAccent.withValues(alpha: 0.35) : Colors.green.withValues(alpha: 0.35),
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                decoration: BoxDecoration(
                                                  color: isLost ? Colors.redAccent : Colors.green,
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                                child: Text(
                                                  isLost ? "🔴 OBJET PERDU" : "🟢 OBJET TROUVÉ",
                                                  style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900),
                                                ),
                                              ),
                                              Text(timeStr, style: const TextStyle(color: Colors.white54, fontSize: 11)),
                                            ],
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            data['description'] ?? '',
                                            style: const TextStyle(color: Colors.white, fontSize: 14.5, height: 1.25),
                                          ),
                                          const SizedBox(height: 12),
                                          Divider(color: Colors.white.withValues(alpha: 0.08), height: 1),
                                          const SizedBox(height: 10),

                                          // 👤 Profil du signaleur + Contact MP / Résolution
                                          Row(
                                            children: [
                                              CircleAvatar(
                                                radius: 13,
                                                backgroundColor: AppColors.coral.withValues(alpha: 0.3),
                                                backgroundImage: reporterPhoto != null && reporterPhoto.isNotEmpty
                                                    ? NetworkImage(reporterPhoto)
                                                    : null,
                                                child: reporterPhoto == null || reporterPhoto.isEmpty
                                                    ? Text(
                                                        reporterName.isNotEmpty ? reporterName[0].toUpperCase() : '?',
                                                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                                      )
                                                    : null,
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      reporterName,
                                                      style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold),
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                    Text(
                                                      isMine ? "Votre annonce" : (isLost ? "A perdu cet objet" : "A trouvé cet objet"),
                                                      style: const TextStyle(color: Colors.white54, fontSize: 10),
                                                    ),
                                                  ],
                                                ),
                                              ),

                                              // Bouton Action (Contacter en MP ou Supprimer)
                                              if (isMine)
                                                TextButton.icon(
                                                  style: TextButton.styleFrom(
                                                    foregroundColor: Colors.redAccent,
                                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                  ),
                                                  icon: const Icon(Icons.delete_outline_rounded, size: 15),
                                                  label: const Text("Résolu", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                                  onPressed: () async {
                                                    await FirebaseFirestore.instance
                                                        .collection('courts')
                                                        .doc(court.id)
                                                        .collection('lost_and_found')
                                                        .doc(doc.id)
                                                        .delete();
                                                  },
                                                )
                                              else if (reporterId != 'unknown')
                                                ElevatedButton.icon(
                                                  style: ElevatedButton.styleFrom(
                                                    backgroundColor: AppColors.coral,
                                                    foregroundColor: Colors.white,
                                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                                    elevation: 0,
                                                  ),
                                                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 13),
                                                  label: const Text("Contacter", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                                  onPressed: () {
                                                    _contactReporter(context, reporterId, reporterName, reporterPhoto);
                                                  },
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                          ),

                          // 🚀 Boutons d'action du bas pour ouvrir la déclaration
                          Padding(
                            padding: const EdgeInsets.only(top: 12, bottom: 6),
                            child: Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.redAccent.withValues(alpha: 0.85),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(vertical: 14),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                    ),
                                    icon: const Icon(Icons.search_off_rounded, size: 17),
                                    label: const Text("J'ai perdu un objet", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                                    onPressed: () {
                                      setModalState(() {
                                        createType = 'perdu';
                                        isCreating = true;
                                      });
                                    },
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF00A86B),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(vertical: 14),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                    ),
                                    icon: const Icon(Icons.check_circle_outline_rounded, size: 17),
                                    label: const Text("J'ai trouvé un objet", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                                    onPressed: () {
                                      setModalState(() {
                                        createType = 'trouvé';
                                        isCreating = true;
                                      });
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _showSuggestCourtDialog(BuildContext context, {LatLng? specificLocation, String? initialName, String? initialCity}) {
    final TextEditingController nameCtrl = TextEditingController(text: initialName ?? '');
    final TextEditingController cityCtrl = TextEditingController(text: initialCity ?? '');
    String accessType = 'BEACH_FREE';
    bool hasNet = true;
    bool hasLights = false;
    int courtCount = 2;
    String detectedCountry = 'France';
    bool isSaving = false;
    String? errorMessage;

    final locationToSave = specificLocation ?? _currentCenter ?? context.read<AppState>().mapCenter;

    // Tentative de géocodage inverse automatique pour pré-remplir la ville et le pays
    if (cityCtrl.text.isEmpty) {
      placemarkFromCoordinates(locationToSave.latitude, locationToSave.longitude).then((places) {
        if (places.isNotEmpty) {
          final p = places.first;
          final locality = p.locality?.isNotEmpty == true
              ? p.locality!
              : (p.subAdministrativeArea?.isNotEmpty == true ? p.subAdministrativeArea! : '');
          if (locality.isNotEmpty && cityCtrl.text.isEmpty) {
            cityCtrl.text = locality;
          }
          if (p.country != null && p.country!.isNotEmpty) {
            detectedCountry = p.country!;
          }
        }
      }).catchError((_) {});
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          return ClipRRect(
            borderRadius: const BorderRadius.only(topLeft: Radius.circular(32), topRight: Radius.circular(32)),
            child: _MapGlassBlur(
              child: Container(
                padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom + 24, top: 28, left: 24, right: 24),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F1B29).withValues(alpha: 0.96),
                  borderRadius: const BorderRadius.only(topLeft: Radius.circular(32), topRight: Radius.circular(32)),
                  border: Border.all(color: AppColors.gold.withValues(alpha: 0.4), width: 1.5),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: AppColors.coral.withValues(alpha: 0.2),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.add_location_alt_rounded, color: AppColors.coral, size: 22),
                              ),
                              const SizedBox(width: 10),
                              const Text("Déclarer un spot", style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
                            ],
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, color: Colors.white70),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        specificLocation == null
                            ? "Le spot sera positionné au centre du viseur (+)."
                            : "Le spot sera positionné à l'emplacement touché.",
                        style: const TextStyle(color: Colors.white60, fontSize: 13),
                      ),
                      const SizedBox(height: 18),

                      // Nom du terrain
                      TextField(
                        controller: nameCtrl,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          hintText: "Nom du terrain ou de la plage (ex: Plage des Catalans)",
                          hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.06),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                          prefixIcon: const Icon(Icons.sports_tennis, color: AppColors.gold),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Ville
                      TextField(
                        controller: cityCtrl,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          hintText: (context.read<AppState>().currentUser?.isBrazilian == true)
                              ? "Cidade (ex: Florianópolis, Santos, Rio...)"
                              : "Ville (ex: Marseille, Saint-Gilles...)",
                          hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.06),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                          prefixIcon: const Icon(Icons.location_city, color: Colors.white54),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Type d'accès
                      const Text("Type d'accès :", style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _buildChoiceChip(
                              label: "🏖️ Plage libre",
                              isSelected: accessType == 'BEACH_FREE',
                              onTap: () => setModalState(() => accessType = 'BEACH_FREE'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildChoiceChip(
                              label: "🏢 Club / Complexe",
                              isSelected: accessType == 'CLUB_ONLY',
                              onTap: () => setModalState(() => accessType = 'CLUB_ONLY'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Filet & Lignes
                      const Text("Filet et matériel :", style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _buildChoiceChip(
                              label: "🥅 Filet en place ✓",
                              isSelected: hasNet,
                              onTap: () => setModalState(() => hasNet = true),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildChoiceChip(
                              label: "🎒 Amener son kit",
                              isSelected: !hasNet,
                              onTap: () => setModalState(() => hasNet = false),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Nombre de terrains & Éclairage
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text("Nb de terrains :", style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)),
                                const SizedBox(height: 8),
                                Row(
                                  children: [1, 2, 4, 6].map((cCount) {
                                    final sel = courtCount == cCount;
                                    return Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: InkWell(
                                        onTap: () => setModalState(() => courtCount = cCount),
                                        borderRadius: BorderRadius.circular(10),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                          decoration: BoxDecoration(
                                            color: sel ? AppColors.gold : Colors.white.withValues(alpha: 0.08),
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(color: sel ? AppColors.gold : Colors.white24),
                                          ),
                                          child: Text(
                                            "$cCount",
                                            style: TextStyle(
                                              color: sel ? Colors.black : Colors.white,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text("Éclairage :", style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 8),
                              _buildChoiceChip(
                                label: hasLights ? "💡 Oui" : "💡 Non",
                                isSelected: hasLights,
                                onTap: () => setModalState(() => hasLights = !hasLights),
                              ),
                            ],
                          ),
                        ],
                      ),

                      if (errorMessage != null) ...[
                        const SizedBox(height: 12),
                        Text(errorMessage!, style: const TextStyle(color: Colors.redAccent, fontSize: 13, fontWeight: FontWeight.bold)),
                      ],
                      const SizedBox(height: 20),

                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.coral,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 15),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          ),
                          onPressed: isSaving ? null : () async {
                            final name = nameCtrl.text.trim();
                            final city = cityCtrl.text.trim();

                            if (name.isEmpty || city.isEmpty) {
                              setModalState(() => errorMessage = "Veuillez renseigner le nom et la ville.");
                              return;
                            }

                            setModalState(() {
                              errorMessage = null;
                              isSaving = true;
                            });

                            try {
                              await FirebaseFirestore.instance.collection('courts').add({
                                "name": name,
                                "city": city,
                                "country": detectedCountry,
                                "latitude": locationToSave.latitude,
                                "longitude": locationToSave.longitude,
                                "accessType": accessType,
                                "isFree": accessType == 'BEACH_FREE',
                                "hasNet": hasNet,
                                "hasLights": hasLights,
                                "hasShowers": false,
                                "hasBar": false,
                                "courtCount": courtCount,
                                "createdAt": FieldValue.serverTimestamp(),
                              });

                              if (context.mounted) {
                                await context.read<AppState>().loadData();
                              }

                              if (context.mounted) {
                                Navigator.pop(ctx);
                                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                  content: Text(AppLocalizations.of(context).mapProposeCourtSuccess),
                                  backgroundColor: Colors.green,
                                ));
                              }
                            } catch (e) {
                              debugPrint("Erreur lors de l'ajout: $e");
                              if (context.mounted) {
                                setModalState(() => errorMessage = "Erreur de connexion. Veuillez réessayer.");
                              }
                            } finally {
                              if (context.mounted) {
                                setModalState(() => isSaving = false);
                              }
                            }
                          },
                          child: isSaving
                              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                              : Text(AppLocalizations.of(context).mapProposeCourtBtn, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _shareCourt(CourtModel court) {
    final flag = _getCourtFlag(court);
    final text = "🏖️ *Spot Beach Tennis : ${court.name}* 🎾\n"
        "📍 Ville : $flag ${court.city.isNotEmpty ? court.city : court.country} (${court.country})\n"
        "🏷️ Accès : ${court.accessType == 'BEACH_FREE' ? 'Plage libre (Amener son kit portable)' : (court.accessType == 'CLUB_ONLY' ? 'Réservé Adhérents Club' : 'Location à l\'heure')}\n"
        "🥅 Filet : ${court.hasNet ? 'Filet permanent en place ✓' : 'Amener son kit portable'}\n"
        "🗺️ Itinéraire GPS : https://www.google.com/maps/search/?api=1&query=${court.latitude},${court.longitude}\n\n"
        "Retrouve ce spot et organise des parties sur BeachMatch ! 🏖️📲";
    WhatsAppShareService.shareToWhatsAppOrNative(text: text);
  }

  Widget _buildChoiceChip({required String label, required bool isSelected, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.gold : Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: isSelected ? AppColors.gold : Colors.white24),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.black : Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  void _showSuggestEditCourtDialog(BuildContext context, CourtModel court) {
    final TextEditingController editFeedbackCtrl = TextEditingController();
    String selectedType = 'filet';
    bool isSaving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          return ClipRRect(
            borderRadius: const BorderRadius.only(topLeft: Radius.circular(32), topRight: Radius.circular(32)),
            child: _MapGlassBlur(
              child: Container(
                padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom + 24, top: 28, left: 24, right: 24),
                decoration: BoxDecoration(
                  color: const Color(0xFF141923),
                  borderRadius: const BorderRadius.only(topLeft: Radius.circular(32), topRight: Radius.circular(32)),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.2), width: 1.5),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.lightbulb_rounded, color: AppColors.gold, size: 24),
                              SizedBox(width: 8),
                              Text("Enrichir les infos", style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
                            ],
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, color: Colors.white70),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text("Terrain : ${court.name} (${court.city})", style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 16),
                      const Text("Que souhaitez-vous signaler ou mettre à jour ?", style: TextStyle(color: Colors.white70, fontSize: 13)),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _buildChoiceChip(
                            label: "🥅 Filet / Poteaux",
                            isSelected: selectedType == 'filet',
                            onTap: () => setModalState(() => selectedType = 'filet'),
                          ),
                          _buildChoiceChip(
                            label: "💶 Tarifs / Contact",
                            isSelected: selectedType == 'horaires_prix',
                            onTap: () => setModalState(() => selectedType = 'horaires_prix'),
                          ),
                          _buildChoiceChip(
                            label: "🚿 Douches / Éclairage",
                            isSelected: selectedType == 'douches_eclairage',
                            onTap: () => setModalState(() => selectedType = 'douches_eclairage'),
                          ),
                          _buildChoiceChip(
                            label: "📝 Autre précision",
                            isSelected: selectedType == 'autre',
                            onTap: () => setModalState(() => selectedType = 'autre'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: editFeedbackCtrl,
                        maxLines: 3,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          hintText: "Ex: Filet manquant / nouveau numéro de club / éclairage présent...",
                          hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.06),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                        ),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.gold,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          ),
                          onPressed: isSaving ? null : () async {
                            final text = editFeedbackCtrl.text.trim();
                            if (text.isEmpty) return;
                            setModalState(() => isSaving = true);
                            try {
                              final user = context.read<AppState>().currentUser;
                              await FirebaseFirestore.instance.collection('court_suggestions').add({
                                'courtId': court.id,
                                'courtName': court.name,
                                'city': court.city,
                                'category': selectedType,
                                'details': text,
                                'userId': user?.id ?? 'anonyme',
                                'userName': user?.displayName ?? 'Joueur',
                                'createdAt': FieldValue.serverTimestamp(),
                              });
                              if (context.mounted) {
                                Navigator.pop(ctx);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text("Merci pour votre contribution ! L'équipe va vérifier et enrichir la fiche du terrain. 🙏"), backgroundColor: Colors.green),
                                );
                              }
                            } catch (e) {
                              debugPrint("Erreur feedback: $e");
                            } finally {
                              if (context.mounted) setModalState(() => isSaving = false);
                            }
                          },
                          child: isSaving
                              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                              : const Text("Envoyer la suggestion", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Evite les glitches GPU (tuiles grises) de BackdropFilter au-dessus d'un GoogleMap PlatformView sur Android Impeller.
class _MapGlassBlur extends StatelessWidget {
  final Widget child;
  const _MapGlassBlur({required this.child});

  static bool get isAndroidNative =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Widget build(BuildContext context) {
    if (isAndroidNative) {
      return child;
    }
    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
      child: child,
    );
  }
}
