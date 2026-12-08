import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/court_schedule_preset.dart';
import '../../models/tournament.dart';
import '../../models/tournament_bracket_model.dart';
import '../../services/bracket_generator_service.dart';
import '../../services/tournament_pdf_service.dart';
import '../../services/whatsapp_share_service.dart';
import '../../theme/colors.dart';

class CourtScheduleScreen extends StatefulWidget {
  final TournamentModel tournament;
  final bool isAuthorized;
  final Set<String> initialCategories;
  final int initialNumCourts;
  final TournamentBracket? bracket;
  final List<TournamentBracket>? initialBrackets;
  final String? initialPresetId;
  final Future<void> Function(Map<String, int> matchCourts)? onApplyCourtAssignments;

  const CourtScheduleScreen({
    super.key,
    required this.tournament,
    required this.isAuthorized,
    this.initialCategories = const {'DH', 'DD'},
    this.initialNumCourts = 5,
    this.bracket,
    this.initialBrackets,
    this.initialPresetId,
    this.onApplyCourtAssignments,
  });

  @override
  State<CourtScheduleScreen> createState() => _CourtScheduleScreenState();
}

class _CourtScheduleScreenState extends State<CourtScheduleScreen> {
  late Set<String> _selectedCategories;
  late int _numCourts;
  int _selectedRotationIndex = 0;
  String _activeCategoryFilter = 'all'; // 'all', 'DH', 'DD', 'DX', 'Final'
  bool _isTableView = false;
  bool _isApplying = false;
  bool _isLoading = true;
  List<TournamentBracket> _brackets = [];

  String? _currentPresetId;
  String _currentPresetName = "Répartition 1";
  bool _currentPresetIsOfficial = false;
  List<CourtSchedulePreset> _availablePresets = [];
  int _delayOffsetMinutes = 0; // Décalage horaire dynamique (+15 min pluie/retard)

  // ⏱️ Horaires, Durées & Pauses JAT
  int _startHour = 9;
  int _startMinute = 0;
  int _rotationDurationMinutes = 75;
  int _lunchBreakDurationMinutes = 0;
  int _lunchBreakAfterRotation = 0;
  Map<String, String> _customRotationTimes = {};
  Map<String, int> _customMatchRotations = {};
  Map<String, int> _customMatchCourts = {};

  @override
  void initState() {
    super.initState();
    _selectedCategories = Set.from(widget.initialCategories.isEmpty ? {'DH', 'DD'} : widget.initialCategories);
    int detectedCourts = widget.bracket?.numCourts ?? widget.initialNumCourts;
    final tLoc = '${widget.tournament.club} ${widget.tournament.location} ${widget.tournament.name}'.toLowerCase();
    if (tLoc.contains('valentine') || tLoc.contains('tennis park')) {
      detectedCourts = 3;
    }
    _numCourts = detectedCourts;
    _currentPresetId = widget.initialPresetId;
    if (widget.initialBrackets != null && widget.initialBrackets!.isNotEmpty) {
      _brackets = List.from(widget.initialBrackets!);
    }
    _loadBracketsAndPresetsFromFirestore();
  }

  Future<void> _loadBracketsAndPresetsFromFirestore() async {
    setState(() => _isLoading = true);
    try {
      final List<TournamentBracket> list = [];
      final snap = await FirebaseFirestore.instance
          .collection('tournaments')
          .doc(widget.tournament.id)
          .collection('brackets')
          .get();

      for (final doc in snap.docs) {
        try {
          list.add(TournamentBracket.fromMap(doc.data(), widget.tournament.id));
        } catch (e) {
          debugPrint("Error parsing bracket doc ${doc.id}: $e");
        }
      }

      // Fallback legacy bracket/current
      if (list.isEmpty) {
        final leg = await FirebaseFirestore.instance
            .collection('tournaments')
            .doc(widget.tournament.id)
            .collection('bracket')
            .doc('current')
            .get();
        if (leg.exists && leg.data() != null) {
          list.add(TournamentBracket.fromMap(leg.data()!, widget.tournament.id));
        }
      }

      if (widget.bracket != null && !list.any((b) => b.category == widget.bracket!.category)) {
        list.add(widget.bracket!);
      }

      // Chargement des scénarios multi-répartitions (Presets)
      final presetsSnap = await FirebaseFirestore.instance
          .collection('tournaments')
          .doc(widget.tournament.id)
          .collection('court_schedules')
          .get();

      final presetsList = presetsSnap.docs
          .map((d) => CourtSchedulePreset.fromMap(d.data(), d.id))
          .toList();
      presetsList.sort((a, b) => a.createdAt.compareTo(b.createdAt));

      CourtSchedulePreset? activePreset;
      if (_currentPresetId != null) {
        activePreset = presetsList.where((p) => p.id == _currentPresetId).firstOrNull;
      }
      activePreset ??= presetsList.where((p) => p.isOfficial).firstOrNull ?? presetsList.firstOrNull;

      if (activePreset != null) {
        _currentPresetId = activePreset.id;
        _currentPresetName = activePreset.name;
        _currentPresetIsOfficial = activePreset.isOfficial;
        final tLoc = '${widget.tournament.club} ${widget.tournament.location} ${widget.tournament.name}'.toLowerCase();
        final isValentine = tLoc.contains('valentine') || tLoc.contains('tennis park');
        if (isValentine && (activePreset.numCourts == 4 || activePreset.numCourts == 5)) {
          _numCourts = 3;
        } else {
          _numCourts = activePreset.numCourts;
        }
        _selectedCategories = activePreset.categories.toSet();
        _startHour = activePreset.startHour;
        _startMinute = activePreset.startMinute;
        _rotationDurationMinutes = activePreset.rotationDurationMinutes;
        _lunchBreakDurationMinutes = activePreset.lunchBreakDurationMinutes;
        _lunchBreakAfterRotation = activePreset.lunchBreakAfterRotation;
        _customRotationTimes = Map.from(activePreset.customRotationTimes);
        _customMatchRotations = Map.from(activePreset.customMatchRotations);
        _customMatchCourts = Map.from(activePreset.customMatchCourts);
      } else if (presetsList.isEmpty && widget.isAuthorized) {
        // Enregistrer la première répartition automatiquement (JAT/Admin uniquement)
        final newDoc = FirebaseFirestore.instance
            .collection('tournaments')
            .doc(widget.tournament.id)
            .collection('court_schedules')
            .doc();
        final firstPreset = CourtSchedulePreset(
          id: newDoc.id,
          tournamentId: widget.tournament.id,
          name: "Répartition 1",
          numCourts: _numCourts,
          categories: _selectedCategories.toList(),
          isOfficial: true,
          createdAt: DateTime.now(),
        );
        newDoc.set(firstPreset.toMap());
        presetsList.add(firstPreset);
        _currentPresetId = firstPreset.id;
        _currentPresetName = firstPreset.name;
        _currentPresetIsOfficial = true;
      }

      if (mounted) {
        setState(() {
          _brackets = list;
          _availablePresets = presetsList;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("Error loading data for schedule: $e");
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _switchPreset(String presetId) {
    final p = _availablePresets.where((item) => item.id == presetId).firstOrNull;
    if (p == null) return;
    HapticFeedback.selectionClick();
    setState(() {
      _currentPresetId = p.id;
      _currentPresetName = p.name;
      _currentPresetIsOfficial = p.isOfficial;
      _numCourts = p.numCourts;
      _selectedCategories = p.categories.toSet();
      _selectedRotationIndex = 0;
      _startHour = p.startHour;
      _startMinute = p.startMinute;
      _rotationDurationMinutes = p.rotationDurationMinutes;
      _lunchBreakDurationMinutes = p.lunchBreakDurationMinutes;
      _lunchBreakAfterRotation = p.lunchBreakAfterRotation;
      _customRotationTimes = Map.from(p.customRotationTimes);
      _customMatchRotations = Map.from(p.customMatchRotations);
      _customMatchCourts = Map.from(p.customMatchCourts);
    });
  }

  Future<void> _savePresetCustomSchedule() async {
    if (_currentPresetId == null) return;
    try {
      await FirebaseFirestore.instance
          .collection('tournaments')
          .doc(widget.tournament.id)
          .collection('court_schedules')
          .doc(_currentPresetId)
          .update({
        'startHour': _startHour,
        'startMinute': _startMinute,
        'rotationDurationMinutes': _rotationDurationMinutes,
        'lunchBreakDurationMinutes': _lunchBreakDurationMinutes,
        'lunchBreakAfterRotation': _lunchBreakAfterRotation,
        'customRotationTimes': _customRotationTimes,
        'customMatchRotations': _customMatchRotations,
        'customMatchCourts': _customMatchCourts,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint("Erreur sauvegarde preset custom schedule: $e");
    }
  }

  // Modèle d'un match programmé sur un court (dynamique sur mesure basé sur les vrais brackets)
  List<Map<String, dynamic>> _getRotationsData() {
    final activeBrackets = <TournamentBracket>[];
    for (final b in _brackets) {
      final cat = b.category.toLowerCase();
      final isDh = _selectedCategories.contains('DH') &&
          (cat == 'double_messieurs' || cat == 'dh' || cat.contains('messieurs') || cat.contains('homme'));
      final isDd = _selectedCategories.contains('DD') &&
          (cat == 'double_dames' || cat == 'dd' || cat.contains('dames') || cat.contains('femme'));
      final isDx = _selectedCategories.contains('DX') &&
          (cat == 'double_mixtes' || cat == 'dx' || cat.contains('mixte'));
      if (isDh || isDd || isDx) {
        activeBrackets.add(b);
      }
    }

    if (activeBrackets.isEmpty && widget.bracket != null) {
      activeBrackets.add(widget.bracket!);
    }

    if (activeBrackets.isNotEmpty &&
        activeBrackets.any((b) => b.pools.isNotEmpty || b.mainMatches.isNotEmpty || b.pairs.isNotEmpty)) {
      return _generateCustomRotationsFromBrackets(activeBrackets);
    }

    return _generateGenericPreviewRotations();
  }

  String _normalizeCategory(String rawCat) {
    final s = rawCat.toLowerCase().trim();
    if (s == 'double_dames' || s == 'dd' || s.contains('dame') || s.contains('femme')) return 'DD';
    if (s == 'double_mixtes' || s == 'dx' || s.contains('mixte')) return 'DX';
    return 'DH';
  }

  void _addDelayMinutes(int minutes) {
    HapticFeedback.mediumImpact();
    setState(() {
      _delayOffsetMinutes += minutes;
    });
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text("⏱️ Planning décalé de +$minutes min (Décalage total : +$_delayOffsetMinutes min)"),
        backgroundColor: AppColors.gold,
        duration: const Duration(seconds: 3),
        action: SnackBarAction(
          label: "Réinitialiser",
          textColor: Colors.black,
          onPressed: () {
            setState(() => _delayOffsetMinutes = 0);
          },
        ),
      ),
    );
  }

  String _formatRotationTime(int rotIndex) {
    if (_customRotationTimes.containsKey(rotIndex.toString())) {
      return _customRotationTimes[rotIndex.toString()]!;
    }

    int minutesAccumulated = _startHour * 60 + _startMinute + _delayOffsetMinutes;
    for (int i = 0; i < rotIndex; i++) {
      minutesAccumulated += _rotationDurationMinutes;
      if (_lunchBreakDurationMinutes > 0 && _lunchBreakAfterRotation == (i + 1)) {
        minutesAccumulated += _lunchBreakDurationMinutes;
      }
    }

    final startMinutes = minutesAccumulated;
    final endMinutes = startMinutes + _rotationDurationMinutes;
    final startH = (startMinutes ~/ 60).toString().padLeft(2, '0');
    final startM = (startMinutes % 60).toString().padLeft(2, '0');
    final endH = (endMinutes ~/ 60).toString().padLeft(2, '0');
    final endM = (endMinutes % 60).toString().padLeft(2, '0');
    return "${startH}h$startM - ${endH}h$endM";
  }

  List<Map<String, dynamic>> _generateCustomRotationsFromBrackets(List<TournamentBracket> rawBrackets) {
    final List<Map<String, dynamic>> rawMatchList = [];

    for (var b in rawBrackets) {
      final catCode = _normalizeCategory(b.category);
      if (!_selectedCategories.contains(catCode)) continue;

      // Si le tableau a des paires mais aucun match généré, les générer à la volée
      if (b.pools.isEmpty && b.mainMatches.isEmpty && b.pairs.isNotEmpty) {
        if (b.format == 'pools_and_bracket') {
          if (b.pairs.length <= 5) {
            b = BracketGeneratorService.generatePoolsAndBracket(
              tournamentId: widget.tournament.id,
              category: b.category,
              pouleAPairs: b.pairs,
              pouleBPairs: const [],
              numCourts: _numCourts,
            );
          } else {
            final half = (b.pairs.length / 2).ceil();
            b = BracketGeneratorService.generatePoolsAndBracket(
              tournamentId: widget.tournament.id,
              category: b.category,
              pouleAPairs: b.pairs.take(half).toList(),
              pouleBPairs: b.pairs.skip(half).toList(),
              numCourts: _numCourts,
            );
          }
        } else {
          b = BracketGeneratorService.generateBracket(
            tournamentId: widget.tournament.id,
            category: b.category,
            registeredPairs: b.pairs,
            numCourts: _numCourts,
          );
        }
      }

      // 1. Matches de Poules
      for (final pool in b.pools) {
        for (final m in pool.matches) {
          if (m.isBye) continue;
          final p1Name = m.pair1?.displayName ?? "Paire 1";
          final p2Name = m.pair2?.displayName ?? "Paire 2";
          rawMatchList.add({
            'matchId': m.id,
            'bracketCategory': b.category,
            'cat': catCode,
            'type': 'Poule',
            'tour': "${pool.name} - ${m.roundName.contains('Tour') ? m.roundName : 'Match ${m.matchIndex + 1}'}",
            'p1': p1Name,
            'p2': p2Name,
            'p1Id': m.pair1?.id ?? "${m.id}_s1",
            'p2Id': m.pair2?.id ?? "${m.id}_s2",
            'phaseOrder': m.roundIndex * 2,
            'score': m.score,
            'winner': m.winnerId == null
                ? null
                : (m.winnerId == m.pair1?.id ? 1 : (m.winnerId == m.pair2?.id ? 2 : null)),
            'isFinished': m.isCompleted,
            'next': "Match de poule",
          });
        }
      }

      // 2. Matches du Tableau Principal
      final hasPools = b.pools.isNotEmpty;
      for (final m in b.mainMatches) {
        if (m.isBye) continue;
        final isFinal = m.roundName.toLowerCase().contains('finale') &&
            !m.roundName.toLowerCase().contains('1/') &&
            !m.roundName.toLowerCase().contains('demi');
        final isSemi = m.roundName.toLowerCase().contains('demi') || m.roundName.toLowerCase().contains('1/2');

        final p1Name = m.pair1?.displayName ?? (hasPools ? "1er / 2e Poule" : "Qualifié");
        final p2Name = m.pair2?.displayName ?? (hasPools ? "1er / 2e Poule" : "Qualifié");

        rawMatchList.add({
          'matchId': m.id,
          'bracketCategory': b.category,
          'cat': catCode,
          'type': isFinal ? 'Final' : catCode,
          'tour': "$catCode ${m.roundName}",
          'p1': p1Name,
          'p2': p2Name,
          'p1Id': m.pair1?.id ?? "${m.id}_s1",
          'p2Id': m.pair2?.id ?? "${m.id}_s2",
          'phaseOrder': hasPools ? (10 + m.roundIndex * 2) : (m.roundIndex * 2),
          'score': m.score,
          'winner': m.winnerId == null
              ? null
              : (m.winnerId == m.pair1?.id ? 1 : (m.winnerId == m.pair2?.id ? 2 : null)),
          'isFinished': m.isCompleted,
          'next': isFinal ? "Podium & Remise des Prix" : (isSemi ? "Vainqueur en Grande Finale" : "Tour suivant"),
        });
      }

      // 3. Matches de Consolante
      for (final m in b.consolationMatches) {
        if (m.isBye) continue;
        // Au 1er tour de consolante : perdants du tableau principal ; ensuite : vainqueurs de consolante
        final consoPlaceholder = m.roundIndex == 0 ? "Perdant du 1er tour" : "Vainqueur consolante";
        final p1Name = m.pair1?.displayName ?? consoPlaceholder;
        final p2Name = m.pair2?.displayName ?? consoPlaceholder;

        rawMatchList.add({
          'matchId': m.id,
          'bracketCategory': b.category,
          'cat': catCode,
          'type': catCode,
          'tour': "$catCode ${m.roundName.replaceFirst('Consolante ', 'Consolante · ')}",
          'p1': p1Name,
          'p2': p2Name,
          'p1Id': m.pair1?.id ?? "${m.id}_s1",
          'p2Id': m.pair2?.id ?? "${m.id}_s2",
          'phaseOrder': (hasPools ? 11 : 1) + m.roundIndex * 2,
          'score': m.score,
          'winner': m.winnerId == null
              ? null
              : (m.winnerId == m.pair1?.id ? 1 : (m.winnerId == m.pair2?.id ? 2 : null)),
          'isFinished': m.isCompleted,
          'next': "Classement consolante",
        });
      }
    }

    if (rawMatchList.isEmpty) {
      return _generateGenericPreviewRotations();
    }

    // Tri des matches par phase chronologique et catégorie
    rawMatchList.sort((a, b) {
      final orderA = a['phaseOrder'] as int;
      final orderB = b['phaseOrder'] as int;
      if (orderA != orderB) return orderA.compareTo(orderB);
      return (a['cat'] as String).compareTo(b['cat'] as String);
    });

    final List<Map<String, dynamic>> rotations = [];
    final unassigned = List<Map<String, dynamic>>.from(rawMatchList);
    int rotId = 0;

    while (unassigned.isNotEmpty && rotId < 20) {
      final currentCourtSlots = <Map<String, dynamic>>[];
      final playingPairIds = <String>{};
      final scheduledIndices = <int>[];

      for (int court = 1; court <= _numCourts; court++) {
        int pickedIndex = -1;

        // 1. Match forcé par le JAT sur CE court et CETTE rotation précise
        for (int i = 0; i < unassigned.length; i++) {
          if (scheduledIndices.contains(i)) continue;
          final m = unassigned[i];
          final mId = m['matchId']?.toString();
          if (mId != null &&
              _customMatchRotations[mId] == rotId &&
              _customMatchCourts[mId] == court) {
            pickedIndex = i;
            break;
          }
        }

        // 2. Si aucun forcé sur ce court précis, chercher match forcé sur CETTE rotation sans court spécifique
        if (pickedIndex == -1) {
          for (int i = 0; i < unassigned.length; i++) {
            if (scheduledIndices.contains(i)) continue;
            final m = unassigned[i];
            final mId = m['matchId']?.toString();
            if (mId != null &&
                _customMatchRotations[mId] == rotId &&
                !_customMatchCourts.containsKey(mId)) {
              pickedIndex = i;
              break;
            }
          }
        }

        // 3. Sinon, algorithme automatique classique (sans collision et en évitant les matches réservés pour une autre rotation)
        if (pickedIndex == -1) {
          for (int i = 0; i < unassigned.length; i++) {
            if (scheduledIndices.contains(i)) continue;
            final m = unassigned[i];
            final mId = m['matchId']?.toString();

            // Si ce match est réservé par le JAT pour une autre rotation, ne pas le piocher ici
            if (mId != null && _customMatchRotations.containsKey(mId) && _customMatchRotations[mId] != rotId) {
              continue;
            }

            final p1Id = m['p1Id'] as String;
            final p2Id = m['p2Id'] as String;

            final hasCollision = (p1Id.isNotEmpty && playingPairIds.contains(p1Id)) ||
                (p2Id.isNotEmpty && playingPairIds.contains(p2Id));

            if (!hasCollision) {
              pickedIndex = i;
              break;
            }
          }
        }

        if (pickedIndex != -1) {
          scheduledIndices.add(pickedIndex);
          final m = unassigned[pickedIndex];
          final p1Id = m['p1Id'] as String;
          final p2Id = m['p2Id'] as String;
          if (p1Id.isNotEmpty) playingPairIds.add(p1Id);
          if (p2Id.isNotEmpty) playingPairIds.add(p2Id);

          currentCourtSlots.add({
            'court': court,
            'courtName': court == 1 ? "Court 1 (Central)" : "Court $court",
            'matchId': m['matchId'],
            'cat': m['cat'],
            'type': m['type'],
            'tour': m['tour'],
            'p1': m['p1'],
            'p2': m['p2'],
            'score': m['score'] ?? (m['isFinished'] == true ? "Terminé" : "À jouer"),
            'pause': (_lunchBreakDurationMinutes > 0 && _lunchBreakAfterRotation == rotId + 1)
                ? "Pause repas $_lunchBreakDurationMinutes min garantie"
                : "Pause FFT $_rotationDurationMinutes min garantie",
            'next': m['next'],
            'isFinished': m['isFinished'] ?? false,
            'winner': m['winner'],
            'bracketCategory': m['bracketCategory'],
          });
        } else {
          currentCourtSlots.add({
            'court': court,
            'courtName': court == 1 ? "Court 1 (Central)" : "Court $court",
            'cat': '',
            'type': 'Libre',
            'tour': 'Court Libre / Échauffement',
            'p1': 'Court disponible',
            'p2': 'Entraînement / Repos FFT',
            'score': '—',
            'pause': 'Libre',
            'next': 'Rotation suivante',
            'isFinished': false,
            'winner': null,
          });
        }
      }

      scheduledIndices.sort((a, b) => b.compareTo(a));
      for (final idx in scheduledIndices) {
        unassigned.removeAt(idx);
      }

      // Sécurité anti-blocage si collision totale
      if (scheduledIndices.isEmpty && unassigned.isNotEmpty) {
        final m = unassigned.removeAt(0);
        currentCourtSlots[0] = {
          'court': 1,
          'courtName': "Court 1 (Central)",
          'matchId': m['matchId'],
          'cat': m['cat'],
          'type': m['type'],
          'tour': m['tour'],
          'p1': m['p1'],
          'p2': m['p2'],
          'score': m['score'] ?? (m['isFinished'] == true ? "Terminé" : "À jouer"),
          'pause': "Pause FFT 1h15 garantie",
          'next': m['next'],
          'isFinished': m['isFinished'] ?? false,
          'winner': m['winner'],
          'bracketCategory': m['bracketCategory'],
        };
      }

      final timeStr = _formatRotationTime(rotId);
      final hasFinal = currentCourtSlots.any((c) => c['type'] == 'Final');
      final hasSemi = currentCourtSlots.any((c) => (c['tour'] ?? '').toString().toLowerCase().contains('demi'));
      final hasQuarts = currentCourtSlots.any((c) =>
          (c['tour'] ?? '').toString().toLowerCase().contains('1/4') ||
          (c['tour'] ?? '').toString().toLowerCase().contains('quart'));

      String title;
      String desc;
      if (hasFinal) {
        title = "ROTATION ${rotId + 1} (${timeStr.split(' - ').first}) · GRANDES FINALES";
        desc = "Finales et podiums officiels des épreuves";
      } else if (hasSemi) {
        title = "ROTATION ${rotId + 1} (${timeStr.split(' - ').first}) · DEMI-FINALES";
        desc = "Dernier carré qualificatif pour les finales";
      } else if (hasQuarts) {
        title = "ROTATION ${rotId + 1} (${timeStr.split(' - ').first}) · QUARTS DE FINALE";
        desc = "Entrée en lice des meilleures têtes de série";
      } else {
        title = "ROTATION ${rotId + 1} (${timeStr.split(' - ').first})";
        desc = "Matchs de poules et tours éliminatoires";
      }

      rotations.add({
        'id': rotId,
        'time': timeStr,
        'title': title,
        'desc': desc,
        'courts': currentCourtSlots,
      });

      rotId++;
    }

    return rotations.isNotEmpty ? rotations : _generateGenericPreviewRotations();
  }

  List<Map<String, dynamic>> _generateGenericPreviewRotations() {
    final List<Map<String, dynamic>> rotations = [];
    final catsList = _selectedCategories.toList();
    if (catsList.isEmpty) return rotations;

    for (int r = 0; r < 4; r++) {
      final timeStr = _formatRotationTime(r);
      final List<Map<String, dynamic>> courtSlots = [];

      for (int c = 1; c <= _numCourts; c++) {
        final cat = catsList[(c + r) % catsList.length];
        final pairAIndex = (c * 2) - 1;
        final pairBIndex = c * 2;
        courtSlots.add({
          'court': c,
          'courtName': c == 1 ? "Court 1 (Central)" : "Court $c",
          'cat': cat,
          'type': cat,
          'tour': r == 3 ? "Finale $cat" : (r == 2 ? "1/2 Finale $cat" : "Tour ${r + 1} $cat"),
          'p1': "Paire $pairAIndex",
          'p2': "Paire $pairBIndex",
          'score': "À jouer",
          'pause': "Pause FFT 1h15 garantie",
          'next': r == 3 ? "Podium & Clôture" : "Tour suivant",
          'isFinished': false,
          'winner': null,
        });
      }

      rotations.add({
        'id': r,
        'time': timeStr,
        'title': "ROTATION ${r + 1} (${timeStr.split(' - ').first}) · EXEMPLE",
        'desc': "Saisissez vos paires dans l'onglet Tableau pour afficher le planning réel sur mesure",
        'courts': courtSlots,
      });
    }

    return rotations;
  }

  Future<void> _shareScheduleWhatsApp() async {
    final rotations = _getRotationsData();
    final buffer = StringBuffer();
    buffer.writeln("📅 PROGRAMMATION & ROTATION DES TERRAINS");
    buffer.writeln("🏆 Tournoi : ${widget.tournament.name}");
    if (widget.tournament.club.isNotEmpty) {
      buffer.writeln("📍 Club : ${widget.tournament.club}");
    }
    buffer.writeln("🏟️ Terrains mutualisés : $_numCourts courts");
    buffer.writeln("🎾 Tableaux : ${_selectedCategories.join(' + ')}");
    buffer.writeln("⏱️ Repos FFT garanti : mini 1h15 entre chaque tour\n");

    for (int i = 0; i < rotations.length; i++) {
      final rot = rotations[i];
      buffer.writeln("🔹 Rot. ${i + 1} (${rot['time']}) : ${rot['title']}");
      final courts = (rot['courts'] as List<dynamic>?) ?? [];
      for (final c in courts) {
        if (c is Map && c['p1'] != null && c['p2'] != null && c['type'] != 'Libre') {
          buffer.writeln("   • Court ${c['court']} [${c['cat'] ?? ''}] : ${c['p1']} vs ${c['p2']} (${c['tour'] ?? ''})");
        }
      }
      buffer.writeln();
    }

    buffer.writeln("🎾 Beach Tennis FFT - Généré sur mesure par BeachMatch");
    buffer.writeln("📱 Suivi des scores en direct : ${WhatsAppShareService.universalDownloadUrl}");

    await WhatsAppShareService.shareToWhatsAppOrNative(
      text: buffer.toString(),
      subject: "Feuille de rotation ${widget.tournament.name}",
    );
  }

  Future<void> _openPdf() async {
    try {
      final rotations = _getRotationsData();
      await TournamentPdfService.generateAndExportCourtRotationsPdf(
        tournament: widget.tournament,
        rotations: rotations,
        numCourts: _numCourts,
        categories: _selectedCategories,
      );
    } catch (e) {
      debugPrint("Error generating rotations PDF: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Erreur génération PDF : $e"),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  Future<void> _applyCourtsToTournament() async {
    setState(() => _isApplying = true);
    try {
      final rotations = _getRotationsData();
      final Map<String, int> assignments = {};
      for (final r in rotations) {
        final courts = (r['courts'] as List<dynamic>?) ?? [];
        for (final c in courts) {
          if (c is Map && c['matchId'] != null && c['court'] != null) {
            assignments[c['matchId'] as String] = (c['court'] as num).toInt();
          }
        }
      }

      if (widget.onApplyCourtAssignments != null) {
        await widget.onApplyCourtAssignments!(assignments);
      } else if (assignments.isNotEmpty) {
        for (final b in _brackets) {
          bool modified = false;
          final updatedPools = b.pools.map((pool) {
            final updatedMatches = pool.matches.map((m) {
              if (assignments.containsKey(m.id)) {
                modified = true;
                return m.copyWith(court: assignments[m.id]);
              }
              return m;
            }).toList();
            return pool.copyWith(matches: updatedMatches);
          }).toList();

          final updatedMain = b.mainMatches.map((m) {
            if (assignments.containsKey(m.id)) {
              modified = true;
              return m.copyWith(court: assignments[m.id]);
            }
            return m;
          }).toList();

          final updatedConso = b.consolationMatches.map((m) {
            if (assignments.containsKey(m.id)) {
              modified = true;
              return m.copyWith(court: assignments[m.id]);
            }
            return m;
          }).toList();

          if (modified) {
            final updatedBracket = b.copyWith(
              pools: updatedPools,
              mainMatches: updatedMain,
              consolationMatches: updatedConso,
              numCourts: _numCourts,
              updatedAt: DateTime.now(),
            );
            await FirebaseFirestore.instance
                .collection('tournaments')
                .doc(widget.tournament.id)
                .collection('brackets')
                .doc(b.category)
                .set(updatedBracket.toMap(), SetOptions(merge: true));
          }
        }
      }

      // Mettre à jour le statut officiel dans Firestore court_schedules
      if (_currentPresetId != null) {
        final batch = FirebaseFirestore.instance.batch();
        final schedulesRef = FirebaseFirestore.instance
            .collection('tournaments')
            .doc(widget.tournament.id)
            .collection('court_schedules');

        for (final p in _availablePresets) {
          final isTarget = p.id == _currentPresetId;
          batch.update(schedulesRef.doc(p.id), {
            'isOfficial': isTarget,
            if (isTarget) 'matchCourtAssignments': assignments,
            if (isTarget) 'numCourts': _numCourts,
            if (isTarget) 'categories': _selectedCategories.toList(),
            if (isTarget) 'updatedAt': FieldValue.serverTimestamp(),
          });
        }
        await batch.commit();
        if (mounted) {
          setState(() {
            _currentPresetIsOfficial = true;
            _availablePresets = _availablePresets
                .map((p) => p.copyWith(isOfficial: p.id == _currentPresetId))
                .toList();
          });
        }
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("✅ ${assignments.length} terrains enregistrés · $_currentPresetName est désormais OFFICIELLE !"),
            backgroundColor: const Color(0xFF16A34A),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      debugPrint("Error applying court assignments: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Erreur enregistrement terrains : $e"),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isApplying = false);
    }
  }

  void _callPlayersToCourt(Map<String, dynamic> match) {
    HapticFeedback.heavyImpact();
    final court = (match['court'] as num?)?.toInt() ?? int.tryParse('${match['court']}') ?? 1;
    final tour = match['tour']?.toString() ?? '';
    final p1 = match['p1']?.toString() ?? '';
    final p2 = match['p2']?.toString() ?? '';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.campaign_rounded, color: AppColors.gold, size: 24),
            const SizedBox(width: 8),
            Text("Appel Court $court", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Convoquer les joueurs pour : $tour", style: const TextStyle(color: Colors.white70, fontSize: 13)),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("🎾 $p1", style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.bold, fontSize: 13)),
                  const SizedBox(height: 4),
                  const Text("CONTRE", style: TextStyle(color: Colors.white38, fontSize: 10, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text("🎾 $p2", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Annuler", style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.gold,
              foregroundColor: const Color(0xFF0F172A),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            icon: const Icon(Icons.share_rounded, size: 16),
            label: const Text("Diffuser l'appel", style: TextStyle(fontWeight: FontWeight.bold)),
            onPressed: () async {
              Navigator.pop(ctx);
              final text = "📢 APPEL MATCH · COURT $court\n"
                  "🏆 ${widget.tournament.name}\n"
                  "📍 $tour\n"
                  "🎾 $p1\n"
                  "VS\n"
                  "🎾 $p2\n"
                  "➡️ Les joueurs sont priés de se présenter immédiatement sur le Terrain $court !";

              await WhatsAppShareService.shareToWhatsAppOrNative(
                text: text,
                subject: "Appel Court $court",
              );

              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text("📢 Appel diffusé pour le Court $court !"),
                    backgroundColor: AppColors.gold,
                  ),
                );
              }
            },
          ),
        ],
      ),
    );
  }

  void _showScheduleTimeConfigDialog() {
    int tempNumCourts = _numCourts;
    int tempStartHour = _startHour;
    int tempStartMinute = _startMinute;
    int tempRotDuration = _rotationDurationMinutes;
    int tempBreakDuration = _lunchBreakDurationMinutes;
    int tempBreakAfter = _lunchBreakAfterRotation;

    final startTimes = [
      {'h': 8, 'm': 0, 'label': '08h00'},
      {'h': 8, 'm': 30, 'label': '08h30'},
      {'h': 9, 'm': 0, 'label': '09h00 (Défaut)'},
      {'h': 9, 'm': 30, 'label': '09h30'},
      {'h': 10, 'm': 0, 'label': '10h00'},
      {'h': 13, 'm': 30, 'label': '13h30 (Après-midi)'},
      {'h': 14, 'm': 0, 'label': '14h00'},
    ];

    final durations = [45, 60, 75, 90];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.access_time_rounded, color: AppColors.gold, size: 22),
                            SizedBox(width: 8),
                            Text(
                              "Horaires & Pauses JAT",
                              style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, color: Colors.white54),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      "Personnalisez l'horaire de coup d'envoi et la durée des rotations :",
                      style: TextStyle(color: Colors.white60, fontSize: 12),
                    ),
                    const SizedBox(height: 18),

                    // 0. Terrains du site
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text("TERRAINS DISPONIBLES :", style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFF4ADE80).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFF4ADE80)),
                          ),
                          child: Text(
                            "$tempNumCourts terrains",
                            style: const TextStyle(color: Color(0xFF4ADE80), fontWeight: FontWeight.bold, fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [2, 3, 4, 5, 6].map((nc) {
                        final isSel = tempNumCourts == nc;
                        final label = nc == 3 ? "3 terrains (Valentine)" : "$nc terrains";
                        return ChoiceChip(
                          label: Text(
                            label,
                            style: TextStyle(
                              color: isSel ? Colors.black : Colors.white,
                              fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                              fontSize: 11.5,
                            ),
                          ),
                          selected: isSel,
                          selectedColor: const Color(0xFF4ADE80),
                          backgroundColor: Colors.white.withValues(alpha: 0.06),
                          side: BorderSide(color: isSel ? const Color(0xFF4ADE80) : Colors.white24),
                          onSelected: (val) {
                            if (val) setSheetState(() => tempNumCourts = nc);
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 18),

                    // 1. Heure de début
                    const Text("1. HEURE DE DÉBUT DU TOURNOI :", style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: startTimes.map((st) {
                        final isSel = tempStartHour == st['h'] && tempStartMinute == st['m'];
                        return ChoiceChip(
                          label: Text(
                            st['label'] as String,
                            style: TextStyle(
                              color: isSel ? Colors.black : Colors.white,
                              fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                              fontSize: 11.5,
                            ),
                          ),
                          selected: isSel,
                          selectedColor: AppColors.gold,
                          backgroundColor: Colors.white.withValues(alpha: 0.06),
                          side: BorderSide(color: isSel ? AppColors.gold : Colors.white24),
                          onSelected: (val) {
                            if (val) {
                              setSheetState(() {
                                tempStartHour = st['h'] as int;
                                tempStartMinute = st['m'] as int;
                              });
                            }
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 18),

                    // 2. Durée par rotation
                    const Text("2. DURÉE D'UNE ROTATION :", style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: durations.map((d) {
                        final isSel = tempRotDuration == d;
                        final label = d == 75 ? "1h15 (75 min · FFT)" : (d == 60 ? "1h00 (60 min)" : "$d min");
                        return ChoiceChip(
                          label: Text(
                            label,
                            style: TextStyle(
                              color: isSel ? Colors.black : Colors.white,
                              fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                              fontSize: 11.5,
                            ),
                          ),
                          selected: isSel,
                          selectedColor: const Color(0xFF00E5FF),
                          backgroundColor: Colors.white.withValues(alpha: 0.06),
                          side: BorderSide(color: isSel ? const Color(0xFF00E5FF) : Colors.white24),
                          onSelected: (val) {
                            if (val) setSheetState(() => tempRotDuration = d);
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 18),

                    // 3. Décalage direct
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text("3. DÉCALAGE EN DIRECT (RETARDS) :", style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: _delayOffsetMinutes > 0 ? AppColors.gold.withValues(alpha: 0.2) : Colors.white10,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: _delayOffsetMinutes > 0 ? AppColors.gold : Colors.white24),
                          ),
                          child: Text(
                            _delayOffsetMinutes > 0 ? "+$_delayOffsetMinutes min" : "À l'heure",
                            style: TextStyle(
                              color: _delayOffsetMinutes > 0 ? AppColors.gold : Colors.white70,
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [0, 10, 15, 20, 30, 45].map((del) {
                        final isSel = _delayOffsetMinutes == del;
                        final label = del == 0 ? "0 min (À l'heure)" : "+$del min";
                        return ChoiceChip(
                          label: Text(
                            label,
                            style: TextStyle(
                              color: isSel ? Colors.black : Colors.white,
                              fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                              fontSize: 11.5,
                            ),
                          ),
                          selected: isSel,
                          selectedColor: AppColors.gold,
                          backgroundColor: Colors.white.withValues(alpha: 0.06),
                          side: BorderSide(color: isSel ? AppColors.gold : Colors.white24),
                          onSelected: (val) {
                            if (val) setSheetState(() => _delayOffsetMinutes = del);
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Text("Ajuster pas à pas :", style: TextStyle(color: Colors.white60, fontSize: 11)),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: _delayOffsetMinutes >= 5
                              ? () => setSheetState(() => _delayOffsetMinutes = (_delayOffsetMinutes - 5).clamp(0, 300))
                              : null,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: _delayOffsetMinutes >= 5 ? Colors.white.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.02),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: _delayOffsetMinutes >= 5 ? Colors.white24 : Colors.white10),
                            ),
                            child: Text("- 5 min", style: TextStyle(color: _delayOffsetMinutes >= 5 ? Colors.white : Colors.white24, fontSize: 11, fontWeight: FontWeight.bold)),
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: () => setSheetState(() => _delayOffsetMinutes += 5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppColors.gold.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppColors.gold),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.add, color: AppColors.gold, size: 13),
                                SizedBox(width: 2),
                                Text("5m", style: TextStyle(color: AppColors.gold, fontSize: 11, fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: () => setSheetState(() => _delayOffsetMinutes += 10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppColors.gold.withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppColors.gold),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.add, color: AppColors.gold, size: 13),
                                SizedBox(width: 2),
                                Text("10m", style: TextStyle(color: AppColors.gold, fontSize: 11, fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                        ),
                        if (_delayOffsetMinutes > 0) ...[
                          const Spacer(),
                          InkWell(
                            onTap: () => setSheetState(() => _delayOffsetMinutes = 0),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.redAccent.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.redAccent.withValues(alpha: 0.5)),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.refresh_rounded, color: Colors.redAccent, size: 13),
                                  SizedBox(width: 3),
                                  Text("RÀZ", style: TextStyle(color: Colors.redAccent, fontSize: 10.5, fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),

                    const SizedBox(height: 24),

                    // Bouton Enregistrer
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.gold,
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.check_circle_rounded, size: 20),
                        label: const Text("Appliquer & Recalculer le Planning", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          setState(() {
                            _numCourts = tempNumCourts;
                            _startHour = tempStartHour;
                            _startMinute = tempStartMinute;
                            _rotationDurationMinutes = tempRotDuration;
                            _lunchBreakDurationMinutes = tempBreakDuration;
                            _lunchBreakAfterRotation = tempBreakAfter;
                          });
                          await _savePresetCustomSchedule();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text("Horaires & pauses mis à jour avec succès !"),
                                backgroundColor: Colors.green,
                              ),
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showMoveMatchDialog(Map<String, dynamic> matchData, int currentRotation, int currentCourt) {
    final matchId = matchData['matchId']?.toString();
    if (matchId == null || matchId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Ce créneau est libre ou ne correspond pas à un match déplaçable.")),
      );
      return;
    }

    int selectedRot = _customMatchRotations[matchId] ?? currentRotation;
    int selectedCourt = _customMatchCourts[matchId] ?? currentCourt;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.swap_horiz_rounded, color: AppColors.gold, size: 22),
                          SizedBox(width: 8),
                          Text(
                            "Déplacer le Match",
                            style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, color: Colors.white54),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          matchData['tour'] ?? "Match",
                          style: const TextStyle(color: AppColors.gold, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          "${matchData['p1']}  VS  ${matchData['p2']}",
                          style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Choix de la rotation
                  const Text("1. CHOISIR LA ROTATION :", style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: List.generate(8, (i) {
                      final isSel = selectedRot == i;
                      return ChoiceChip(
                        label: Text(
                          "Rot. ${i + 1} (${_formatRotationTime(i).split(' - ').first})",
                          style: TextStyle(
                            color: isSel ? Colors.black : Colors.white,
                            fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                            fontSize: 11.5,
                          ),
                        ),
                        selected: isSel,
                        selectedColor: AppColors.gold,
                        backgroundColor: Colors.white.withValues(alpha: 0.06),
                        side: BorderSide(color: isSel ? AppColors.gold : Colors.white24),
                        onSelected: (val) {
                          if (val) setSheetState(() => selectedRot = i);
                        },
                      );
                    }),
                  ),
                  const SizedBox(height: 18),

                  // Choix du terrain
                  const Text("2. CHOISIR LE TERRAIN :", style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: List.generate(_numCourts, (i) {
                      final courtNum = i + 1;
                      final isSel = selectedCourt == courtNum;
                      return ChoiceChip(
                        label: Text(
                          courtNum == 1 ? "Court 1 (Central)" : "Court $courtNum",
                          style: TextStyle(
                            color: isSel ? Colors.black : Colors.white,
                            fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                            fontSize: 11.5,
                          ),
                        ),
                        selected: isSel,
                        selectedColor: const Color(0xFF00E5FF),
                        backgroundColor: Colors.white.withValues(alpha: 0.06),
                        side: BorderSide(color: isSel ? const Color(0xFF00E5FF) : Colors.white24),
                        onSelected: (val) {
                          if (val) setSheetState(() => selectedCourt = courtNum);
                        },
                      );
                    }),
                  ),
                  const SizedBox(height: 24),

                  // Bouton d'action
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.gold,
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.check_circle_rounded, size: 20),
                      label: const Text("Appliquer & Enregistrer", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        setState(() {
                          _customMatchRotations[matchId] = selectedRot;
                          _customMatchCourts[matchId] = selectedCourt;
                          _selectedRotationIndex = selectedRot;
                        });
                        await _savePresetCustomSchedule();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text("Match déplacé sur le Court $selectedCourt en Rotation ${selectedRot + 1} !"),
                              backgroundColor: Colors.green,
                            ),
                          );
                        }
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showConfigDialog() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Row(
                    children: [
                      Icon(Icons.tune_rounded, color: AppColors.gold, size: 22),
                      SizedBox(width: 8),
                      Text(
                        "Configuration des Terrains",
                        style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    "Choisissez les tableaux et le nombre de terrains pour recalculer le planning :",
                    style: TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                  const SizedBox(height: 18),

                  // Choix des catégories
                  const Text("Tableaux à intégrer :", style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildFilterChipModal("Double Messieurs (DH)", "DH", _selectedCategories.contains("DH"), (selected) {
                        setModalState(() {
                          if (selected) {
                            _selectedCategories.add("DH");
                          } else if (_selectedCategories.length > 1) {
                            _selectedCategories.remove("DH");
                          }
                        });
                      }),
                      _buildFilterChipModal("Double Dames (DD)", "DD", _selectedCategories.contains("DD"), (selected) {
                        setModalState(() {
                          if (selected) {
                            _selectedCategories.add("DD");
                          } else if (_selectedCategories.length > 1) {
                            _selectedCategories.remove("DD");
                          }
                        });
                      }),
                      _buildFilterChipModal("Double Mixte (DX)", "DX", _selectedCategories.contains("DX"), (selected) {
                        setModalState(() {
                          if (selected) {
                            _selectedCategories.add("DX");
                          } else if (_selectedCategories.length > 1) {
                            _selectedCategories.remove("DX");
                          }
                        });
                      }),
                    ],
                  ),

                  const SizedBox(height: 20),

                  // Nombre de terrains
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text("Terrains disponibles :", style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                          Text("De 2 à 10 courts en simultané", style: TextStyle(color: Colors.white54, fontSize: 11)),
                        ],
                      ),
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
                        ),
                        child: Row(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.remove, color: Colors.white, size: 18),
                              onPressed: _numCourts > 2
                                  ? () => setModalState(() => _numCourts--)
                                  : null,
                            ),
                            Text(
                              "$_numCourts courts",
                              style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                            IconButton(
                              icon: const Icon(Icons.add, color: Colors.white, size: 18),
                              onPressed: _numCourts < 12
                                  ? () => setModalState(() => _numCourts++)
                                  : null,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 24),

                  // Bouton Mettre à jour le scénario actif
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.gold,
                        foregroundColor: const Color(0xFF0F172A),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: Text(
                        "Mettre à jour $_currentPresetName",
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                      ),
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        if (_currentPresetId != null) {
                          await FirebaseFirestore.instance
                              .collection('tournaments')
                              .doc(widget.tournament.id)
                              .collection('court_schedules')
                              .doc(_currentPresetId)
                              .update({
                            'numCourts': _numCourts,
                            'categories': _selectedCategories.toList(),
                            'updatedAt': FieldValue.serverTimestamp(),
                          });
                        }
                        if (mounted) setState(() {});
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text("$_currentPresetName mis à jour ($_numCourts terrains · ${_selectedCategories.join(', ')}) !"),
                              backgroundColor: AppColors.gold,
                            ),
                          );
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Bouton Créer une nouvelle répartition (Répartition N+1)
                  if (widget.isAuthorized)
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.add_rounded, size: 18, color: AppColors.gold),
                        label: Text(
                          "Enregistrer sous Répartition ${_availablePresets.length + 1}",
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        onPressed: () async {
                          final messenger = ScaffoldMessenger.of(context);
                          final newDoc = FirebaseFirestore.instance
                              .collection('tournaments')
                              .doc(widget.tournament.id)
                              .collection('court_schedules')
                              .doc();
                          final newName = "Répartition ${_availablePresets.length + 1}";
                          final newPreset = CourtSchedulePreset(
                            id: newDoc.id,
                            tournamentId: widget.tournament.id,
                            name: newName,
                            numCourts: _numCourts,
                            categories: _selectedCategories.toList(),
                            isOfficial: false,
                            createdAt: DateTime.now(),
                          );
                          await newDoc.set(newPreset.toMap());
                          if (mounted) {
                            setState(() {
                              _availablePresets.add(newPreset);
                              _currentPresetId = newPreset.id;
                              _currentPresetName = newPreset.name;
                              _currentPresetIsOfficial = false;
                              _selectedRotationIndex = 0;
                            });
                          }
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) {
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text("Nouveau scénario $newName créé et actif !"),
                                backgroundColor: const Color(0xFF16A34A),
                              ),
                            );
                          }
                        },
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildFilterChipModal(String label, String code, bool isSelected, Function(bool) onSelected) {
    return FilterChip(
      label: Text(label),
      selected: isSelected,
      onSelected: onSelected,
      backgroundColor: Colors.white.withValues(alpha: 0.06),
      selectedColor: AppColors.gold.withValues(alpha: 0.25),
      checkmarkColor: AppColors.gold,
      labelStyle: TextStyle(
        color: isSelected ? AppColors.gold : Colors.white70,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        fontSize: 12,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: isSelected ? AppColors.gold : Colors.white.withValues(alpha: 0.15),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading && _brackets.isEmpty) {
      return const Scaffold(
        backgroundColor: Color(0xFF090D14),
        body: Center(
          child: CircularProgressIndicator(color: AppColors.gold),
        ),
      );
    }

    final rotations = _getRotationsData();
    final safeRotationIndex = _selectedRotationIndex.clamp(0, (rotations.length - 1).clamp(0, 999));
    final currentRotation = rotations[safeRotationIndex];
    final allCourts = (currentRotation['courts'] as List<Map<String, dynamic>>)
        .where((c) => ((c['court'] as num?)?.toInt() ?? 1) <= _numCourts)
        .toList();

    // Filtrage par catégorie
    final filteredCourts = allCourts.where((c) {
      if (_activeCategoryFilter == 'all') return true;
      if (_activeCategoryFilter == 'DH' && c['type'] == 'DH') return true;
      if (_activeCategoryFilter == 'DD' && c['type'] == 'DD') return true;
      if (_activeCategoryFilter == 'DX' && c['type'] == 'DX') return true;
      if (_activeCategoryFilter == 'Poule' && c['type'] == 'Poule') return true;
      if (c['type'] == 'Final' || c['type'] == 'Ceremonie') return true;
      return false;
    }).toList();

    return Scaffold(
      backgroundColor: const Color(0xFF090D14),
      body: Stack(
        children: [
          // Fond Sunset
          Positioned.fill(
            child: Image.asset(
              'assets/images/beach_sunset_players_1785052273648.jpg',
              fit: BoxFit.cover,
              cacheWidth: 1080,
            ),
          ),
          Positioned.fill(
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xDF090D14),
                    Color(0xF5090D14),
                    Color(0xFF070A0F),
                  ],
                ),
              ),
            ),
          ),

          SafeArea(
            child: Column(
              children: [
                // Top App Bar
                _buildHeader(),

                // Bandeau d'infos et filtres
                _buildSummaryBar(),

                // Sélecteur de Rotation (Rot 1 à 8)
                _buildRotationSelector(rotations),


                // Contenu des Terrains
                Expanded(
                  child: _isTableView
                      ? _buildGlobalMatrixView(rotations)
                      : _buildCourtsView(filteredCourts, currentRotation),
                ),

                // Barre d'action ergonomique pour le JAT (pas de collision avec l'en-tête)
                if (widget.isAuthorized) _buildBottomActionBar(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomActionBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 10,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(
                        _currentPresetIsOfficial ? Icons.verified_rounded : Icons.science_outlined,
                        color: _currentPresetIsOfficial ? const Color(0xFF4ADE80) : AppColors.gold,
                        size: 16,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _currentPresetIsOfficial ? "Répartition Officielle" : "Simulation",
                          style: TextStyle(
                            color: _currentPresetIsOfficial ? const Color(0xFF4ADE80) : AppColors.gold,
                            fontWeight: FontWeight.w900,
                            fontSize: 12,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _currentPresetIsOfficial
                        ? "Terrains assignés aux matches"
                        : "Synchroniser avec les matches",
                    style: const TextStyle(
                      color: Colors.white60,
                      fontSize: 10.5,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            // Bouton Retard / Pluie (+15 min)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: _delayOffsetMinutes > 0 ? AppColors.gold : Colors.amberAccent,
                side: BorderSide(
                  color: _delayOffsetMinutes > 0 ? AppColors.gold : Colors.amberAccent.withValues(alpha: 0.5),
                  width: 1,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                backgroundColor: _delayOffsetMinutes > 0 ? AppColors.gold.withValues(alpha: 0.18) : Colors.amber.withValues(alpha: 0.08),
              ),
              icon: Icon(Icons.more_time_rounded, size: 15, color: _delayOffsetMinutes > 0 ? AppColors.gold : Colors.amberAccent),
              label: Text(
                _delayOffsetMinutes > 0 ? "+${_delayOffsetMinutes}m" : "+15m",
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
              ),
              onPressed: () => _addDelayMinutes(15),
            ),
            const SizedBox(width: 8),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: _currentPresetIsOfficial ? const Color(0xFF16A34A) : AppColors.gold,
                foregroundColor: _currentPresetIsOfficial ? Colors.white : Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                elevation: 3,
              ),
              icon: _isApplying
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: _currentPresetIsOfficial ? Colors.white : Colors.black,
                      ),
                    )
                  : Icon(
                      _currentPresetIsOfficial ? Icons.check_circle_rounded : Icons.save_rounded,
                      size: 16,
                    ),
              label: Text(
                _currentPresetIsOfficial ? "Mettre à jour" : "Appliquer",
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12),
              ),
              onPressed: _isApplying ? null : _applyCourtsToTournament,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Row(
        children: [
          // Bouton Retour
          InkWell(
            onTap: () => Navigator.pop(context),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
              ),
              child: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 16),
            ),
          ),
          const SizedBox(width: 12),
          // Titre
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      _currentPresetName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.4,
                      ),
                    ),
                    if (_availablePresets.length > 1) ...[
                      Theme(
                        data: Theme.of(context).copyWith(
                          cardColor: const Color(0xFF1E293B),
                        ),
                        child: PopupMenuButton<String>(
                          padding: EdgeInsets.zero,
                          icon: const Icon(Icons.arrow_drop_down_rounded, color: AppColors.gold, size: 22),
                          tooltip: "Basculer entre les répartitions",
                          onSelected: (id) => _switchPreset(id),
                          itemBuilder: (ctx) => _availablePresets.map((p) {
                            final isCur = p.id == _currentPresetId;
                            return PopupMenuItem<String>(
                              value: p.id,
                              child: Row(
                                children: [
                                  Icon(
                                    p.isOfficial ? Icons.verified_rounded : Icons.folder_outlined,
                                    color: p.isOfficial ? AppColors.gold : Colors.white70,
                                    size: 16,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      p.name,
                                      style: TextStyle(
                                        color: isCur ? AppColors.gold : Colors.white,
                                        fontWeight: isCur ? FontWeight.bold : FontWeight.normal,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                  if (p.isOfficial)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                      decoration: BoxDecoration(
                                        color: Colors.green.withValues(alpha: 0.2),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(color: Colors.greenAccent.withValues(alpha: 0.5)),
                                      ),
                                      child: const Text("OFFICIELLE", style: TextStyle(color: Colors.greenAccent, fontSize: 8, fontWeight: FontWeight.bold)),
                                    ),
                                ],
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                    if (_currentPresetIsOfficial)
                      Container(
                        margin: const EdgeInsets.only(left: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: Colors.green.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: Colors.greenAccent.withValues(alpha: 0.5)),
                        ),
                        child: const Text(
                          "OFFICIELLE",
                          style: TextStyle(color: Colors.greenAccent, fontSize: 8, fontWeight: FontWeight.bold),
                        ),
                      ),
                  ],
                ),
                Text(
                  widget.tournament.name,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: 11,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          // Bouton Horaires & Pauses (JAT)
          if (widget.isAuthorized)
            IconButton(
              tooltip: "Horaires, Durées & Pauses JAT",
              icon: const Icon(Icons.access_time_rounded, color: AppColors.gold, size: 20),
              onPressed: _showScheduleTimeConfigDialog,
            ),
          // Bouton Config
          IconButton(
            tooltip: "Paramètres terrains & tableaux",
            icon: const Icon(Icons.tune_rounded, color: Colors.white70, size: 20),
            onPressed: _showConfigDialog,
          ),
          // Bouton Bascule Vue Grille / Vue Tableur
          IconButton(
            tooltip: _isTableView ? "Vue Cartes Terrains" : "Vue Tableur Global",
            icon: Icon(_isTableView ? Icons.dashboard_rounded : Icons.table_chart_rounded, color: AppColors.gold, size: 20),
            onPressed: () => setState(() => _isTableView = !_isTableView),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: Colors.black.withValues(alpha: 0.25),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.gold.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AppColors.gold.withValues(alpha: 0.4)),
                ),
                child: Text(
                  "$_numCourts Terrains Mutualisés",
                  style: const TextStyle(color: AppColors.gold, fontSize: 10.5, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.blue.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Colors.blue.withValues(alpha: 0.4)),
                ),
                child: Text(
                  _selectedCategories.join(' + '),
                  style: const TextStyle(color: Colors.lightBlueAccent, fontSize: 10.5, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          InkWell(
            onTap: widget.isAuthorized ? _showScheduleTimeConfigDialog : null,
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.green.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Colors.greenAccent.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.access_time_rounded, color: Colors.greenAccent, size: 14),
                  const SizedBox(width: 4),
                  Text(
                    "${_startHour}h${_startMinute.toString().padLeft(2, '0')} · ${_rotationDurationMinutes}m/rot${_lunchBreakDurationMinutes > 0 ? " · ☕ ${_lunchBreakDurationMinutes}m" : ""}${_delayOffsetMinutes > 0 ? " (+$_delayOffsetMinutes m)" : ""}",
                    style: const TextStyle(color: Colors.greenAccent, fontSize: 10.5, fontWeight: FontWeight.bold),
                  ),
                  if (widget.isAuthorized) ...[
                    const SizedBox(width: 4),
                    const Icon(Icons.edit, color: Colors.greenAccent, size: 11),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRotationSelector(List<Map<String, dynamic>> rotations) {
    return Container(
      height: 60,
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        scrollDirection: Axis.horizontal,
        itemCount: rotations.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final rot = rotations[index];
          final isSelected = _selectedRotationIndex == index;
          final showBreakAfter = _lunchBreakDurationMinutes > 0 && _lunchBreakAfterRotation == index + 1;

          final rotWidget = InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _selectedRotationIndex = index);
            },
            borderRadius: BorderRadius.circular(12),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: isSelected
                    ? AppColors.gold.withValues(alpha: 0.25)
                    : Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isSelected ? AppColors.gold : Colors.white.withValues(alpha: 0.12),
                  width: isSelected ? 1.5 : 1.0,
                ),
                boxShadow: isSelected
                    ? [BoxShadow(color: AppColors.gold.withValues(alpha: 0.2), blurRadius: 8)]
                    : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    "Rot. ${index + 1}",
                    style: TextStyle(
                      color: isSelected ? AppColors.gold : Colors.white60,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    rot['time'].toString().split(' - ')[0],
                    style: TextStyle(
                      color: isSelected ? Colors.white : Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          );

          if (showBreakAfter) {
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                rotWidget,
                const SizedBox(width: 8),
                InkWell(
                  onTap: widget.isAuthorized ? _showScheduleTimeConfigDialog : null,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.amberAccent.withValues(alpha: 0.6)),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.coffee_rounded, color: Colors.amberAccent, size: 12),
                            SizedBox(width: 4),
                            Text("PAUSE", style: TextStyle(color: Colors.amberAccent, fontSize: 9.5, fontWeight: FontWeight.bold)),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              "$_lunchBreakDurationMinutes min",
                              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900),
                            ),
                            if (widget.isAuthorized) ...[
                              const SizedBox(width: 5),
                              InkWell(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    _lunchBreakDurationMinutes += 10;
                                  });
                                  _savePresetCustomSchedule();
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text("☕ Pause rallongée de 10 min (Nouvelle durée : $_lunchBreakDurationMinutes min)"),
                                      duration: const Duration(seconds: 2),
                                      backgroundColor: Colors.amber.shade800,
                                    ),
                                  );
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: Colors.amberAccent.withValues(alpha: 0.35),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: Colors.amberAccent, width: 0.8),
                                  ),
                                  child: const Text("+10m", style: TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.bold)),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          }
          return rotWidget;
        },
      ),
    );
  }

  Widget _buildCategoryFilterChips() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Row(
        children: [
          _buildPill("Tous", 'all'),
          if (_selectedCategories.contains('DH')) ...[
            const SizedBox(width: 6),
            _buildPill("🎾 DH", 'DH'),
          ],
          if (_selectedCategories.contains('DD')) ...[
            const SizedBox(width: 6),
            _buildPill("🎽 DD", 'DD'),
          ],
          if (_selectedCategories.contains('DX')) ...[
            const SizedBox(width: 6),
            _buildPill("⭐ DX", 'DX'),
          ],
          const SizedBox(width: 6),
          _buildPill("🏆 Finales", 'Final'),
        ],
      ),
    );
  }

  Widget _buildPill(String label, String key) {
    final isSelected = _activeCategoryFilter == key;
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _activeCategoryFilter = key);
      },
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white.withValues(alpha: 0.2) : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? Colors.white : Colors.white.withValues(alpha: 0.15),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.white : Colors.white54,
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  Widget _buildCourtsView(List<Map<String, dynamic>> courts, Map<String, dynamic> rotation) {
    if (courts.isEmpty) {
      return const Center(
        child: Text(
          "Aucun match correspondant à ce filtre sur ce créneau",
          style: TextStyle(color: Colors.white54, fontSize: 13),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                rotation['title'],
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
              ),
              Text(
                rotation['desc'],
                style: const TextStyle(color: Colors.white54, fontSize: 11),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(14),
            itemCount: courts.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final c = courts[index];
              return _buildCourtCard(c);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCourtCard(Map<String, dynamic> c) {
    Color typeColor = Colors.blue;
    Color typeBg = Colors.blue.withValues(alpha: 0.15);
    String typeLabel = "DH ${widget.tournament.category}";

    if (c['type'] == 'DD') {
      typeColor = Colors.pinkAccent;
      typeBg = Colors.pinkAccent.withValues(alpha: 0.15);
      typeLabel = "DD ${widget.tournament.category}";
    } else if (c['type'] == 'DX') {
      typeColor = Colors.purpleAccent;
      typeBg = Colors.purpleAccent.withValues(alpha: 0.15);
      typeLabel = "DX ${widget.tournament.category}";
    } else if (c['type'] == 'Poule') {
      typeColor = Colors.amber;
      typeBg = Colors.amber.withValues(alpha: 0.15);
      typeLabel = "POULE";
    } else if (c['type'] == 'Final') {
      typeColor = Colors.greenAccent;
      typeBg = Colors.greenAccent.withValues(alpha: 0.15);
      typeLabel = "🏆 FINALE";
    } else if (c['type'] == 'Libre') {
      typeColor = Colors.white38;
      typeBg = Colors.white.withValues(alpha: 0.05);
      typeLabel = "COURT LIBRE";
    } else if (c['type'] == 'Ceremonie') {
      typeColor = Colors.deepPurpleAccent;
      typeBg = Colors.deepPurpleAccent.withValues(alpha: 0.15);
      typeLabel = "🎖️ CÉRÉMONIE";
    }

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // En-tête de la carte
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
              border: Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08))),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: typeColor.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Icon(Icons.sports_tennis_rounded, color: typeColor, size: 14),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      c['courtName'],
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: typeBg,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: typeColor.withValues(alpha: 0.5)),
                  ),
                  child: Text(
                    typeLabel,
                    style: TextStyle(color: typeColor, fontSize: 9.5, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),

          // Contenu du match
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      c['tour'],
                      style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                    if (c['score'] != null && c['score'].toString().isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.gold.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: AppColors.gold.withValues(alpha: 0.3)),
                        ),
                        child: Text(
                          c['score'],
                          style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.bold, fontSize: 11),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),

                // Paires
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Icon(
                            c['winner'] == 1 ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
                            color: c['winner'] == 1 ? Colors.greenAccent : Colors.white30,
                            size: 14,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              c['p1'],
                              style: TextStyle(
                                color: c['winner'] == 1 ? Colors.white : Colors.white70,
                                fontWeight: c['winner'] == 1 ? FontWeight.bold : FontWeight.normal,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 4),
                        child: Divider(color: Colors.white10, height: 1),
                      ),
                      Row(
                        children: [
                          Icon(
                            c['winner'] == 2 ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
                            color: c['winner'] == 2 ? Colors.greenAccent : Colors.white30,
                            size: 14,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              c['p2'],
                              style: TextStyle(
                                color: c['winner'] == 2 ? Colors.white : Colors.white70,
                                fontWeight: c['winner'] == 2 ? FontWeight.bold : FontWeight.normal,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 10),

                // Repos et Suite
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.timer_outlined, color: Colors.greenAccent, size: 12),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  c['pause'] ?? "Repos conforme",
                                  style: const TextStyle(color: Colors.greenAccent, fontSize: 10.5, fontWeight: FontWeight.w600),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              const Icon(Icons.arrow_forward_rounded, color: Colors.lightBlueAccent, size: 12),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  c['next'] ?? "",
                                  style: const TextStyle(color: Colors.white54, fontSize: 10),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (widget.isAuthorized && c['type'] != 'Ceremonie') ...[
                      const SizedBox(width: 8),
                      if (c['matchId'] != null) ...[
                        InkWell(
                          onTap: () => _showMoveMatchDialog(c, _selectedRotationIndex, c['court']),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.swap_horiz_rounded, color: Colors.white70, size: 14),
                                SizedBox(width: 4),
                                Text("Déplacer", style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                        ),
                      ],
                      InkWell(
                        onTap: () => _callPlayersToCourt(c),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: AppColors.gold.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppColors.gold.withValues(alpha: 0.5)),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.campaign_rounded, color: AppColors.gold, size: 14),
                              SizedBox(width: 4),
                              Text("Appeler", style: TextStyle(color: AppColors.gold, fontSize: 11, fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Vue Tableur Global
  Widget _buildGlobalMatrixView(List<Map<String, dynamic>> rotations) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      scrollDirection: Axis.vertical,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowColor: WidgetStateProperty.all(Colors.white.withValues(alpha: 0.08)),
          dataRowColor: WidgetStateProperty.all(Colors.white.withValues(alpha: 0.03)),
          headingTextStyle: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.bold, fontSize: 12),
          dataTextStyle: const TextStyle(color: Colors.white, fontSize: 11),
          columns: [
            const DataColumn(label: Text("Horaire")),
            for (int i = 1; i <= _numCourts; i++)
              DataColumn(label: Text("Court $i")),
          ],
          rows: rotations.map((rot) {
            final courts = rot['courts'] as List<Map<String, dynamic>>;
            return DataRow(
              cells: [
                DataCell(
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(rot['time'].toString().split(' - ')[0], style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.gold)),
                      Text("Rot. ${rot['id'] + 1}", style: const TextStyle(fontSize: 9.5, color: Colors.white54)),
                    ],
                  ),
                ),
                for (int i = 1; i <= _numCourts; i++) ...[
                  DataCell(
                    Builder(
                      builder: (_) {
                        final c = courts.firstWhere((item) => item['court'] == i, orElse: () => {});
                        if (c.isEmpty) return const Text("—", style: TextStyle(color: Colors.white24));

                        return Container(
                          constraints: const BoxConstraints(maxWidth: 160),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(c['tour'] ?? "", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10, color: Colors.lightBlueAccent), overflow: TextOverflow.ellipsis),
                              Text("${c['p1']} vs ${c['p2']}", style: const TextStyle(fontSize: 9.5, color: Colors.white70), overflow: TextOverflow.ellipsis),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            );
          }).toList(),
        ),
      ),
    );
  }
}
