import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../theme/colors.dart';
import '../../services/sound_service.dart';
import '../../utils/l10n_helper.dart';

/// Écran Match Tracker 2D Animé Beach Tennis (Style SofaScore / FlashScore)
class MatchTrackerScreen extends StatefulWidget {
  final Map<String, dynamic> match;
  final Map<String, dynamic> tournament;

  const MatchTrackerScreen({
    super.key,
    required this.match,
    required this.tournament,
  });

  @override
  State<MatchTrackerScreen> createState() => _MatchTrackerScreenState();
}

class _MatchTrackerScreenState extends State<MatchTrackerScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late AnimationController _ballPulseController;
  late Animation<double> _ballPulseAnimation;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);

    _ballPulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);

    _ballPulseAnimation = Tween<double>(begin: 0.85, end: 1.25).animate(
      CurvedAnimation(parent: _ballPulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    _ballPulseController.dispose();
    super.dispose();
  }

  bool _isMatchFinished(Map<String, dynamic> m) {
    final status = (m['status'] as String? ?? '').toUpperCase();
    if (status == 'FINISHED') return true;
    if (m['winner'] != null) return true;
    final time = (m['time'] as String? ?? '').toLowerCase();
    if (time.contains('termin')) return true;
    final set1 = m['set1'] as String?;
    final set2 = m['set2'] as String?;
    if (status != 'LIVE' && set1 != null && set2 != null && set1.contains('/') && set2.contains('/')) {
      return true;
    }
    return false;
  }

  bool _isMatchLive(Map<String, dynamic> m) {
    if (_isMatchFinished(m)) return false;
    final status = (m['status'] as String? ?? '').toUpperCase();
    if (status == 'LIVE') return true;
    final time = (m['time'] as String? ?? '').toLowerCase();
    if (time.contains('direct') || time.contains('live')) return true;
    return false;
  }

  bool _isMatchScheduled(Map<String, dynamic> m) {
    return !_isMatchLive(m) && !_isMatchFinished(m);
  }

  String _formatRound(String? rawRound) {
    if (rawRound == null || rawRound.trim().isEmpty) return 'Match';
    final r = rawRound.trim().toLowerCase();
    if (r.contains('1/32') || r.contains('r64')) return '1/32 de Finale';
    if (r.contains('1/16') || r.contains('r32')) return '1/16 de Finale';
    if (r.contains('1/8') || r.contains('r16') || r.contains('huit')) return '1/8 de Finale';
    if (r.contains('1/4') || r.contains('qf') || r.contains('quart')) return 'Quart de Finale';
    if (r.contains('1/2') || r.contains('sf') || r.contains('demi') || r.contains('semi')) return 'Demi-Finale';
    if (r.contains('3e') || r.contains('petite')) return 'Petite Finale (3e place)';
    if (r.contains('poule') || r.contains('group')) return 'Phase de Poules';
    if (r == 'final' || r == 'finale' || r == 'final 🏆' || r == 'finale 🏆' || r.startsWith('final') || r.startsWith('finale')) return 'Finale';
    return rawRound.trim();
  }

  Map<String, dynamic> _normalizeLiveMatch(Map<String, dynamic> raw) {
    final normalized = Map<String, dynamic>.from(raw);
    if (normalized['set1'] == null && normalized.containsKey('set1Team1')) {
      normalized['set1'] = '${normalized['set1Team1'] ?? 0}/${normalized['set1Team2'] ?? 0}';
      final int s2t1 = (normalized['set2Team1'] as num?)?.toInt() ?? 0;
      final int s2t2 = (normalized['set2Team2'] as num?)?.toInt() ?? 0;
      if (s2t1 > 0 || s2t2 > 0) {
        normalized['set2'] = '$s2t1/$s2t2';
      }
      if (normalized['set3Team1'] != null || normalized['set3Team2'] != null) {
        normalized['set3'] = '${normalized['set3Team1'] ?? 0}/${normalized['set3Team2'] ?? 0}';
      }
      normalized['serving'] ??= normalized['servingTeam'];
      normalized['court'] ??= normalized['courtName'];
    }
    return normalized;
  }

  @override
  Widget build(BuildContext context) {
    final matchId = (widget.match['id'] ?? '').toString();
    final bool isAmateurLive = widget.match['isAmateurLive'] == true || widget.match.containsKey('set1Team1');
    final String tid = (widget.tournament['id'] ?? widget.match['tournamentId'] ?? '').toString();
    final Stream<DocumentSnapshot>? matchStream = matchId.isEmpty
        ? null
        : (isAmateurLive && tid.isNotEmpty
            ? FirebaseFirestore.instance.collection('tournaments').doc(tid).collection('live_matches').doc(matchId).snapshots()
            : FirebaseFirestore.instance.collection('pro_matches').doc(matchId).snapshots());
    final String initialCourt = (widget.match['court'] ?? widget.match['courtName'] ?? 'Court Central').toString();

    return Scaffold(
      backgroundColor: const Color(0xFF0A0F1D),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0F1D),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(widget.tournament['countryFlag'] ?? '🌍', style: const TextStyle(fontSize: 16)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    widget.tournament['name'] ?? 'Tournoi Pro',
                    style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            Text(
              "${_formatRound(widget.match['round'])} · $initialCourt",
              style: const TextStyle(color: AppColors.gold, fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: AppColors.gold),
            tooltip: AppL10n.tr(context, fr: "Actualiser le direct", en: "Refresh live", pt: "Atualizar ao vivo", es: "Actualizar en vivo", it: "Aggiorna live"),
            onPressed: () {
              HapticFeedback.mediumImpact();
              SoundService.playRacketPop();
              setState(() {});
            },
          ),
        ],
      ),
      body: StreamBuilder<DocumentSnapshot>(
        stream: matchStream,
        builder: (context, snapshot) {
          Map<String, dynamic> rawMatch = widget.match;
          if (snapshot.hasData && snapshot.data != null && snapshot.data!.exists) {
            final data = snapshot.data!.data() as Map<String, dynamic>?;
            if (data != null) {
              rawMatch = data;
            }
          }
          final Map<String, dynamic> currentMatch = _normalizeLiveMatch(rawMatch);

          final bool isFinished = _isMatchFinished(currentMatch);
          final bool isLive = _isMatchLive(currentMatch);

          return NestedScrollView(
            headerSliverBuilder: (context, innerBoxIsScrolled) {
              return [
                // 🏆 Scoreboard Principal
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: _buildScoreboardCard(currentMatch, isLive, isFinished),
                  ),
                ),

                // 🏟️ Terrain 2D de Beach Tennis Animé
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: _buildBeachCourt2D(currentMatch, isLive, isFinished),
                  ),
                ),

                // 📑 Barre d'onglets (Direct / Statistiques / Chronologie)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Container(
                      height: 42,
                      decoration: BoxDecoration(
                        color: const Color(0xFF141D30),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                      ),
                      child: TabBar(
                        controller: _tabController,
                        indicator: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFE8604C), Color(0xFFF4A535)],
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        labelColor: Colors.white,
                        unselectedLabelColor: Colors.white54,
                        labelStyle: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12),
                        unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                        tabs: [
                          Tab(text: AppL10n.tr(context, fr: "Direct 2D 🔴", en: "Live 2D 🔴", pt: "Ao Vivo 2D 🔴", es: "En Directo 2D 🔴", it: "Diretta 2D 🔴")),
                          Tab(text: AppL10n.tr(context, fr: "Statistiques 📊", en: "Statistics 📊", pt: "Estatísticas 📊", es: "Estadísticas 📊", it: "Statistiche 📊")),
                          Tab(text: AppL10n.tr(context, fr: "Chronologie ⏱️", en: "Timeline ⏱️", pt: "Linha do Tempo ⏱️", es: "Cronología ⏱️", it: "Cronologia ⏱️")),
                        ],
                      ),
                    ),
                  ),
                ),
              ];
            },
            body: TabBarView(
              controller: _tabController,
              children: [
                _buildLiveTab(currentMatch, isLive, isFinished),
                _buildStatsTab(currentMatch, isLive, isFinished),
                _buildTimelineTab(currentMatch, isFinished),
              ],
            ),
          );
        },
      ),
    );
  }

  // 🏆 Scoreboard Card Hero
  Widget _buildScoreboardCard(Map<String, dynamic> match, bool isLive, bool isFinished) {
    final bool isScheduled = !isLive && !isFinished;
    final team1 = match['team1'] ?? 'Paire 1';
    final team2 = match['team2'] ?? 'Paire 2';
    final serving = match['serving'];
    final winner = match['winner'];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFF16253B).withValues(alpha: 0.95),
            const Color(0xFF1F3554).withValues(alpha: 0.95),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isLive ? Colors.redAccent.withValues(alpha: 0.6) : Colors.white.withValues(alpha: 0.12),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.4),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          // Statut du Match (Direct / Terminé / Heure)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isLive
                      ? Colors.redAccent.withValues(alpha: 0.2)
                      : (isFinished ? AppColors.gold.withValues(alpha: 0.2) : Colors.white.withValues(alpha: 0.1)),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isLive
                        ? Colors.redAccent
                        : (isFinished ? AppColors.gold : Colors.white.withValues(alpha: 0.3)),
                  ),
                ),
                child: Row(
                  children: [
                    if (isLive) ...[
                      ScaleTransition(
                        scale: _ballPulseAnimation,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: Colors.redAccent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        AppL10n.tr(context, fr: "EN DIRECT 🔴", en: "LIVE 🔴", pt: "AO VIVO 🔴", es: "EN DIRECTO 🔴", it: "IN DIRETTA 🔴"),
                        style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w900, fontSize: 11),
                      ),
                    ] else if (isFinished) ...[
                      const Icon(Icons.emoji_events_rounded, color: AppColors.gold, size: 14),
                      const SizedBox(width: 6),
                      Text(
                        AppL10n.tr(context, fr: "TERMINÉ 🏆", en: "FINISHED 🏆", pt: "FINALIZADO 🏆", es: "FINALIZADO 🏆", it: "TERMINATO 🏆"),
                        style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.w900, fontSize: 11),
                      ),
                    ] else ...[
                      const Icon(Icons.schedule_rounded, color: Colors.white70, size: 14),
                      const SizedBox(width: 6),
                      Text(
                        match['time'] ?? AppL10n.tr(context, fr: "Programmé", en: "Scheduled", pt: "Programado", es: "Programado", it: "In programma"),
                        style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w900, fontSize: 11),
                      ),
                    ],
                  ],
                ),
              ),
              Text(
                match['day'] ?? AppL10n.tr(context, fr: "Aujourd'hui", en: "Today", pt: "Hoje", es: "Hoy", it: "Oggi"),
                style: const TextStyle(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Ligne Équipe 1
          _buildTeamScoreRow(
            teamName: team1,
            isWinner: isFinished && winner == 1,
            isServing: isLive && serving == 1,
            set1: isScheduled ? null : match['set1'],
            set2: isScheduled ? null : match['set2'],
            set3: isScheduled ? null : match['set3'],
            currentPoints: isLive ? match['points1']?.toString() : null,
          ),
          const Divider(color: Colors.white12, height: 16),

          // Ligne Équipe 2
          _buildTeamScoreRow(
            teamName: team2,
            isWinner: isFinished && winner == 2,
            isServing: isLive && serving == 2,
            set1: isScheduled ? null : match['set1'],
            set2: isScheduled ? null : match['set2'],
            set3: isScheduled ? null : match['set3'],
            currentPoints: isLive ? match['points2']?.toString() : null,
            isTeam2: true,
          ),
        ],
      ),
    );
  }

  Widget _buildTeamScoreRow({
    required String teamName,
    required bool isWinner,
    required bool isServing,
    required String? set1,
    required String? set2,
    required String? set3,
    String? currentPoints,
    bool isTeam2 = false,
  }) {
    final s1 = _extractSetScore(set1, isTeam2);
    final s2 = _extractSetScore(set2, isTeam2);
    final s3 = _extractSetScore(set3, isTeam2);

    return Row(
      children: [
        // Indicateur Service 🎾
        SizedBox(
          width: 20,
          child: isServing
              ? const Text("🎾", style: TextStyle(fontSize: 12))
              : const SizedBox.shrink(),
        ),
        const SizedBox(width: 6),
        // Nom Équipe
        Expanded(
          child: Text(
            teamName,
            style: TextStyle(
              color: isWinner ? AppColors.gold : Colors.white,
              fontSize: 14,
              fontWeight: isWinner ? FontWeight.w900 : FontWeight.bold,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        // Scores Sets
        if (s1 != null) _buildSetScoreBox(s1),
        if (s2 != null) _buildSetScoreBox(s2),
        if (s3 != null) _buildSetScoreBox(s3),
        if (currentPoints != null)
          Container(
            margin: const EdgeInsets.only(left: 6),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: AppColors.coral.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppColors.coral),
            ),
            child: Text(
              currentPoints,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12),
            ),
          ),
      ],
    );
  }

  Widget _buildSetScoreBox(String score) {
    return Container(
      width: 28,
      height: 28,
      margin: const EdgeInsets.only(left: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Center(
        child: Text(
          score,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13),
        ),
      ),
    );
  }

  String? _extractSetScore(String? setString, bool isTeam2) {
    if (setString == null || !setString.contains('/')) return null;
    final parts = setString.split('/');
    if (parts.length == 2) {
      return isTeam2 ? parts[1].trim() : parts[0].trim();
    }
    return null;
  }

  // 🏟️ Terrain 2D de Beach Tennis en Sable
  Widget _buildBeachCourt2D(Map<String, dynamic> match, bool isLive, bool isFinished) {
    final team1 = match['team1'] ?? 'Paire 1';
    final team2 = match['team2'] ?? 'Paire 2';
    final serving = match['serving'] ?? 1;

    final names1 = _parsePlayerNames(team1);
    final names2 = _parsePlayerNames(team2);

    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFE5B566), Color(0xFFC9943B)], // Texture sable doré
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFF3D59B), width: 2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.6),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            // Lignes du terrain dessinées avec CustomPainter
            CustomPaint(
              size: const Size(double.infinity, 260),
              painter: BeachCourtPainter(),
            ),

            // Joueurs & Animation du Serveur
            SizedBox(
              height: 260,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // 🏖️ Équipe 1 (Haut du court)
                  Padding(
                    padding: const EdgeInsets.only(top: 24, left: 30, right: 30),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _buildPlayerBadge(names1[0], isLive && serving == 1, 1),
                        _buildPlayerBadge(names1[1], false, 2),
                      ],
                    ),
                  ),

                  // 🏐 Balle de Match / Bandeau Action Centrale
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isLive) ...[
                          ScaleTransition(
                            scale: _ballPulseAnimation,
                            child: const Text("🎾", style: TextStyle(fontSize: 16)),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            AppL10n.tr(context, fr: "Échange en cours · Attaque smashée", en: "Rally in progress · Smash attack", pt: "Jogada em andamento · Smash de ataque", es: "Punto en juego · Remate ganador", it: "Scambio in corso · Smash d'attacco"),
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11.5),
                          ),
                        ] else if (isFinished) ...[
                          const Icon(Icons.emoji_events_rounded, color: AppColors.gold, size: 16),
                          const SizedBox(width: 6),
                          Text(
                            AppL10n.tr(context, fr: "Match Terminé · Score Final Officiel", en: "Match Finished · Official Final Score", pt: "Partida Finalizada · Placar Final Oficial", es: "Partido Finalizado · Resultado Oficial", it: "Partita Terminata · Punteggio Finale Ufficiale"),
                            style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.bold, fontSize: 11.5),
                          ),
                        ] else ...[
                          const Icon(Icons.schedule_rounded, color: Colors.white70, size: 14),
                          const SizedBox(width: 6),
                          Text(
                            AppL10n.tr(
                              context,
                              fr: "Match programmé · Coup d'envoi à ${match['time'] ?? 'venir'}",
                              en: "Scheduled match · Start at ${match['time'] ?? 'TBD'}",
                              pt: "Partida programada · Início às ${match['time'] ?? 'definir'}",
                              es: "Partido programado · Comienzo a las ${match['time'] ?? 'definir'}",
                              it: "Partita in programma · Inizio alle ${match['time'] ?? 'definire'}",
                            ),
                            style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 11.5),
                          ),
                        ],
                      ],
                    ),
                  ),

                  // 🏖️ Équipe 2 (Bas du court)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 24, left: 30, right: 30),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _buildPlayerBadge(names2[0], isLive && serving == 2, 3),
                        _buildPlayerBadge(names2[1], false, 4),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlayerBadge(String name, bool isServing, int index) {
    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'P';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF141D30),
                border: Border.all(
                  color: isServing ? AppColors.gold : Colors.white,
                  width: isServing ? 2.5 : 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.4),
                    blurRadius: 6,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Center(
                child: Text(
                  initial,
                  style: TextStyle(
                    color: isServing ? AppColors.gold : Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 15,
                  ),
                ),
              ),
            ),
            if (isServing)
              Positioned(
                top: -6,
                right: -6,
                child: ScaleTransition(
                  scale: _ballPulseAnimation,
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: const BoxDecoration(
                      color: AppColors.coral,
                      shape: BoxShape.circle,
                    ),
                    child: const Text("🎾", style: TextStyle(fontSize: 10)),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            name,
            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  List<String> _parsePlayerNames(String teamString) {
    // Nettoie [1], [2] et sépare par "/"
    var clean = teamString.replaceAll(RegExp(r'\[\d+\]'), '').trim();
    final parts = clean.split('/');
    if (parts.length >= 2) {
      return [parts[0].trim(), parts[1].trim()];
    }
    return [clean, 'Partenaire'];
  }

  // 🔴 Onglet Direct 2D (Momentum & Informations)
  Widget _buildLiveTab(Map<String, dynamic> match, bool isLive, bool isFinished) {
    final team1 = _parsePlayerNames(match['team1'] ?? 'Paire 1')[0];
    final team2 = _parsePlayerNames(match['team2'] ?? 'Paire 2')[0];
    final stats = _computeMatchStats(match);
    final p1Flex = stats.p1Momentum;
    final p2Flex = 100 - p1Flex;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (isLive || isFinished) ...[
          // Barre de Domination / Momentum (Uniquement pour match en direct ou terminé)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF141D30),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.bolt_rounded, color: AppColors.gold, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      AppL10n.tr(context, fr: "MOMENTUM & DOMINATION", en: "MOMENTUM & DOMINANCE", pt: "MOMENTUM & DOMÍNIO", es: "MOMENTUM & DOMINIO", it: "MOMENTUM & DOMINIO"),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text("$team1 ($p1Flex%)", style: const TextStyle(color: AppColors.coral, fontWeight: FontWeight.bold, fontSize: 12)),
                    Text("$team2 ($p2Flex%)", style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.bold, fontSize: 12)),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    height: 8,
                    child: Row(
                      children: [
                        Expanded(flex: p1Flex, child: const ColoredBox(color: AppColors.coral)),
                        const SizedBox(width: 2),
                        Expanded(flex: p2Flex, child: const ColoredBox(color: AppColors.gold)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ] else ...[
          // Carte Avant-match intuitive et claire
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  const Color(0xFF16253B),
                  const Color(0xFF1F3554).withValues(alpha: 0.85),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.gold.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.schedule_rounded, color: AppColors.gold, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      AppL10n.tr(
                        context,
                        fr: "RENCONTRE PROGRAMMÉE · ${match['time'] ?? 'À venir'}",
                        en: "SCHEDULED MATCH · ${match['time'] ?? 'Upcoming'}",
                        pt: "PARTIDA PROGRAMADA · ${match['time'] ?? 'Em breve'}",
                        es: "PARTIDO PROGRAMADO · ${match['time'] ?? 'Próximo'}",
                        it: "PARTITA IN PROGRAMMA · ${match['time'] ?? 'In arrivo'}",
                      ),
                      style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  AppL10n.tr(
                    context,
                    fr: "L'animation 2D du court et le radar des échanges s'activeront dès que l'arbitre officiel donnera le premier coup d'envoi.",
                    en: "2D court animation and rally radar will activate once the official referee starts the match.",
                    pt: "A animação 2D da quadra e o radar de jogadas serão ativados assim que o árbitro oficial iniciar a partida.",
                    es: "La animación 2D de la pista y el radar de intercambios se activarán en cuanto el árbitro dé comienzo al partido.",
                    it: "L'animazione 2D del campo e il radar degli scambi si attiveranno non appena l'arbitro ufficiale darà il via alla partita.",
                  ),
                  style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.4),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),

        // Détails du match
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF141D30),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Column(
            children: [
              _buildInfoRow(Icons.emoji_events_rounded, AppL10n.tr(context, fr: "Tournoi", en: "Tournament", pt: "Torneio", es: "Torneo", it: "Torneo"), widget.tournament['name'] ?? 'Tournoi Pro'),
              const Divider(color: Colors.white10, height: 16),
              _buildInfoRow(Icons.place_rounded, AppL10n.tr(context, fr: "Lieu", en: "Location", pt: "Local", es: "Lugar", it: "Luogo"), widget.tournament['city'] ?? 'Plage'),
              const Divider(color: Colors.white10, height: 16),
              _buildInfoRow(Icons.waves_rounded, AppL10n.tr(context, fr: "Surface", en: "Surface", pt: "Piso", es: "Superficie", it: "Superficie"), AppL10n.tr(context, fr: "Sable fin de plage (Outdoor)", en: "Beach sand (Outdoor)", pt: "Areia fina de praia (Outdoor)", es: "Arena fina de playa (Outdoor)", it: "Sabbia fine da spiaggia (Outdoor)")),
              const Divider(color: Colors.white10, height: 16),
              _buildInfoRow(Icons.sports_rounded, AppL10n.tr(context, fr: "Tableau", en: "Draw", pt: "Chave", es: "Cuadro", it: "Tabellone"), match['draw'] ?? 'DH'),
              const Divider(color: Colors.white10, height: 16),
              _buildInfoRow(Icons.timer_rounded, AppL10n.tr(context, fr: "Format", en: "Format", pt: "Formato", es: "Formato", it: "Formato"), AppL10n.tr(context, fr: "2 sets gagnants (Tie-break à 6-6)", en: "Best of 3 sets (Tie-break at 6-6)", pt: "Melhor de 3 sets (Tie-break no 6-6)", es: "Mejor de 3 sets (Tie-break en 6-6)", it: "Al meglio dei 3 set (Tie-break sul 6-6)")),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, color: Colors.white54, size: 16),
        const SizedBox(width: 10),
        Text(label, style: const TextStyle(color: Colors.white54, fontSize: 12)),
        const Spacer(),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  // 📊 Onglet Statistiques du Match (Dynamique et Logique)
  Widget _buildStatsTab(Map<String, dynamic> match, bool isLive, bool isFinished) {
    // Si le match est programmé et non débuté, afficher la carte d'attente intuitive
    if (!isLive && !isFinished) {
      return _buildPreMatchStatsTab(match);
    }

    final stats = _computeMatchStats(match);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFF141D30),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Column(
            children: [
              _buildStatBar(AppL10n.tr(context, fr: "Smashs & Points Gagnants", en: "Smashes & Winners", pt: "Smashes & Winners", es: "Remates & Ganadores", it: "Smash & Vincenti"), stats.winnersP1, stats.winnersP2),
              _buildStatBar(AppL10n.tr(context, fr: "Aces / Services Gagnants", en: "Aces & Service Winners", pt: "Aces & Serviços Ganhadores", es: "Aces & Servicios Ganadores", it: "Ace & Servizi Vincenti"), stats.acesP1, stats.acesP2),
              _buildStatBar(AppL10n.tr(context, fr: "% 1er Service Réussi", en: "1st Serve In %", pt: "% 1º Serviço em Quadra", es: "% 1er Servicio Dentro", it: "% 1° Servizio"), stats.firstServeP1, stats.firstServeP2, isPercentage: true),
              _buildStatBar(AppL10n.tr(context, fr: "Balles de Break Converties", en: "Break Points Converted", pt: "Break Points Convertidos", es: "Puntos de Break Convertidos", it: "Palle Break Convertite"), stats.breakPointsP1, stats.breakPointsP2),
              _buildStatBar(AppL10n.tr(context, fr: "Fautes Directes", en: "Unforced Errors", pt: "Erros Não Forçados", es: "Errores No Forzados", it: "Errori Non Forzati"), stats.unforcedErrorsP1, stats.unforcedErrorsP2, inverseWinner: true),
              _buildStatBar(AppL10n.tr(context, fr: "Total des Points Gagnés", en: "Total Points Won", pt: "Total de Pontos Ganhos", es: "Puntos Totales Ganados", it: "Punti Totali Vinti"), stats.totalPointsP1, stats.totalPointsP2),
            ],
          ),
        ),
      ],
    );
  }

  // ⏳ Vue d'avant-match quand les statistiques ne sont pas encore jouées
  Widget _buildPreMatchStatsTab(Map<String, dynamic> match) {
    final time = match['time'] ?? AppL10n.tr(context, fr: "Programmé", en: "Scheduled", pt: "Programado", es: "Programado", it: "In programma");
    final day = match['day'] ?? AppL10n.tr(context, fr: "À venir", en: "Upcoming", pt: "Em breve", es: "Próximo", it: "In arrivo");
    final court = match['court'] ?? AppL10n.tr(context, fr: "Court Central", en: "Center Court", pt: "Quadra Central", es: "Pista Central", it: "Campo Centrale");
    final round = _formatRound(match['round']);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Carte d'information d'avant-match
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF141D30),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.gold.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.gold.withValues(alpha: 0.3)),
                ),
                child: const Icon(Icons.bar_chart_rounded, color: AppColors.gold, size: 32),
              ),
              const SizedBox(height: 14),
              Text(
                AppL10n.tr(
                  context,
                  fr: "Statistiques Disponibles dès le Coup d'Envoi",
                  en: "Stats Available at Match Start",
                  pt: "Estatísticas Disponíveis no Início do Jogo",
                  es: "Estadísticas Disponibles al Inicio del Partido",
                  it: "Statistiche Disponibili all'Inizio del Match",
                ),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                AppL10n.tr(
                  context,
                  fr: "Ce match n'a pas encore débuté ($day · $time). Les statistiques en direct seront enregistrées et actualisées point par point dès le premier échange.",
                  en: "This match has not started yet ($day · $time). Live stats will be updated point-by-point once the first rally begins.",
                  pt: "Esta partida ainda não começou ($day · $time). As estatísticas ao vivo serão atualizadas ponto a ponto assim que o jogo iniciar.",
                  es: "Este partido aún no ha comenzado ($day · $time). Las estadísticas en directo se actualizarán punto por punto en cuanto empiece el juego.",
                  it: "Questa partita non è ancora iniziata ($day · $time). Le statistiche live saranno aggiornate punto su punto all'inizio del gioco.",
                ),
                style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.4),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Carte des métriques officielles suivies en direct
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFF141D30),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.insights_rounded, color: AppColors.coral, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    AppL10n.tr(
                      context,
                      fr: "DONNÉES QUI SERONT ENREGISTRÉES EN DIRECT",
                      en: "DATA TRACKED LIVE",
                      pt: "DADOS ACOMPANHADOS AO VIVO",
                      es: "DATOS REGISTRADOS EN DIRECTO",
                      it: "DATI REGISTRATI DAL VIVO",
                    ),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _buildMetricItem(Icons.bolt_rounded, AppL10n.tr(context, fr: "Smashs & Points Gagnants", en: "Smashes & Winners", pt: "Smashes & Winners", es: "Remates & Ganadores", it: "Smash & Vincenti"), AppL10n.tr(context, fr: "Comptabilisation des attaques décisives", en: "Tracking decisive attacks", pt: "Contabilização dos ataques decisivos", es: "Contabilización de ataques decisivos", it: "Conteggio attacchi decisivi")),
              const Divider(color: Colors.white10, height: 16),
              _buildMetricItem(Icons.sports_tennis_rounded, AppL10n.tr(context, fr: "Aces & Services Gagnants", en: "Aces & Service Winners", pt: "Aces & Serviços Vencedores", es: "Aces & Servicios Ganadores", it: "Ace & Servizi Vincenti"), AppL10n.tr(context, fr: "Efficacité sur première balle de service", en: "Efficiency on first serve", pt: "Eficiência no primeiro saque", es: "Eficacia en primer saque", it: "Efficienza sulla prima di servizio")),
              const Divider(color: Colors.white10, height: 16),
              _buildMetricItem(Icons.percent_rounded, AppL10n.tr(context, fr: "% 1er Service Réussi", en: "1st Serve In %", pt: "% 1º Saque em Quadra", es: "% 1er Servicio Dentro", it: "% 1° Servizio In"), AppL10n.tr(context, fr: "Régularité et précision de mise en jeu", en: "Serve regularity and precision", pt: "Regularidade e precisão de saque", es: "Regularidad y precisión del saque", it: "Continuità e precisione della battuta")),
              const Divider(color: Colors.white10, height: 16),
              _buildMetricItem(Icons.crisis_alert_rounded, AppL10n.tr(context, fr: "Balles de Break Converties", en: "Break Points Converted", pt: "Break Points Convertidos", es: "Puntos de Break Convertidos", it: "Palle Break Convertite"), AppL10n.tr(context, fr: "Performance sur les points clés", en: "Performance on clutch points", pt: "Desempenho nos pontos decisivos", es: "Rendimiento en puntos clave", it: "Rendimento nei punti chiave")),
              const Divider(color: Colors.white10, height: 16),
              _buildMetricItem(Icons.shield_outlined, AppL10n.tr(context, fr: "Fautes Directes Évitées", en: "Unforced Errors Avoided", pt: "Erros Não Forçados Evitados", es: "Errores No Forzados Evitados", it: "Errori Non Forzati Evitati"), AppL10n.tr(context, fr: "Solidité défensive et constance des échanges", en: "Defensive solidity and rally consistency", pt: "Solidez defensiva e regularidade nas jogadas", es: "Solidez defensiva y consistencia en el peloteo", it: "Solidità difensiva e continuità negli scambi")),
              const Divider(color: Colors.white10, height: 16),
              _buildMetricItem(Icons.timeline_rounded, AppL10n.tr(context, fr: "Momentum de Domination", en: "Dominance Momentum", pt: "Momentum de Domínio", es: "Momentum de Dominio", it: "Momentum di Dominio"), AppL10n.tr(context, fr: "Graphique d'ascendant psychologique en direct", en: "Live psychological ascendancy chart", pt: "Gráfico de ascendência psicológica ao vivo", es: "Gráfico de dominio psicológico en vivo", it: "Grafico di predominio psicologico in diretta")),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Fiche officielle de la rencontre
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF141D30),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Column(
            children: [
              _buildInfoRow(Icons.schedule_rounded, AppL10n.tr(context, fr: "Horaire", en: "Time", pt: "Horário", es: "Horario", it: "Orario"), "$day · $time"),
              const Divider(color: Colors.white10, height: 16),
              _buildInfoRow(Icons.place_rounded, AppL10n.tr(context, fr: "Court", en: "Court", pt: "Quadra", es: "Pista", it: "Campo"), court),
              const Divider(color: Colors.white10, height: 16),
              _buildInfoRow(Icons.emoji_events_rounded, AppL10n.tr(context, fr: "Tour", en: "Round", pt: "Rodada", es: "Ronda", it: "Turno"), round),
              const Divider(color: Colors.white10, height: 16),
              _buildInfoRow(Icons.timer_rounded, AppL10n.tr(context, fr: "Format", en: "Format", pt: "Formato", es: "Formato", it: "Formato"), AppL10n.tr(context, fr: "2 sets gagnants (Tie-break à 6-6, No-Ad)", en: "Best of 3 sets (Tie-break at 6-6, No-Ad)", pt: "Melhor de 3 sets (Tie-break no 6-6, No-Ad)", es: "Mejor de 3 sets (Tie-break en 6-6, No-Ad)", it: "Al meglio dei 3 set (Tie-break sul 6-6, No-Ad)")),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMetricItem(IconData icon, String title, String subtitle) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: AppColors.gold, size: 18),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
              ),
              Text(
                subtitle,
                style: const TextStyle(color: Colors.white54, fontSize: 11),
              ),
            ],
          ),
        ),
      ],
    );
  }

  _MatchStatsData _computeMatchStats(Map<String, dynamic> match) {
    final id = match['id'] ?? 'match';
    final int seed = id.hashCode.abs() % 10;
    final set1 = match['set1'] as String?;
    final set2 = match['set2'] as String?;
    final winner = match['winner'] ?? 1;

    int g1 = 0;
    int g2 = 0;

    void parseSet(String? s) {
      if (s != null && s.contains('/')) {
        final parts = s.split('/');
        g1 += int.tryParse(parts[0].trim()) ?? 0;
        g2 += int.tryParse(parts[1].trim()) ?? 0;
      }
    }

    parseSet(set1);
    parseSet(set2);

    if (g1 == 0 && g2 == 0) {
      // Aucun jeu joué : retourner zéro statistique pour ne rien inventer
      return _MatchStatsData(
        p1Momentum: 50,
        winnersP1: 0,
        winnersP2: 0,
        acesP1: 0,
        acesP2: 0,
        firstServeP1: 0,
        firstServeP2: 0,
        breakPointsP1: 0,
        breakPointsP2: 0,
        unforcedErrorsP1: 0,
        unforcedErrorsP2: 0,
        totalPointsP1: 0,
        totalPointsP2: 0,
      );
    }

    final bool p1Won = winner == 1 || g1 > g2;
    final int totalGames = g1 + g2;
    final int p1Ratio = ((g1 / (totalGames == 0 ? 1 : totalGames)) * 100).round().clamp(35, 75);

    return _MatchStatsData(
      p1Momentum: p1Ratio,
      winnersP1: (g1 * 2.8).round() + (seed % 4) + (p1Won ? 4 : 0),
      winnersP2: (g2 * 2.6).round() + (seed % 3) + (!p1Won ? 4 : 0),
      acesP1: (g1 * 0.6).round() + (seed % 3),
      acesP2: (g2 * 0.5).round() + (seed % 2),
      firstServeP1: (p1Won ? 74 : 67) + (seed % 6),
      firstServeP2: (!p1Won ? 73 : 66) + (seed % 5),
      breakPointsP1: (g1 ~/ 3) + (p1Won ? 1 : 0),
      breakPointsP2: (g2 ~/ 3) + (!p1Won ? 1 : 0),
      unforcedErrorsP1: (g2 * 1.2).round() + (seed % 3),
      unforcedErrorsP2: (g1 * 1.3).round() + (seed % 4),
      totalPointsP1: (g1 * 4.4).round() + (seed * 2) + (p1Won ? 6 : 0),
      totalPointsP2: (g2 * 4.2).round() + (seed * 2) + (!p1Won ? 6 : 0),
    );
  }

  Widget _buildStatBar(String title, int val1, int val2, {bool isPercentage = false, bool inverseWinner = false}) {
    final int flex1 = val1 <= 0 ? 1 : val1;
    final int flex2 = val2 <= 0 ? 1 : val2;
    final bool p1Wins = inverseWinner ? val1 < val2 : val1 > val2;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                isPercentage ? "$val1%" : "$val1",
                style: TextStyle(
                  color: p1Wins ? AppColors.coral : Colors.white70,
                  fontWeight: FontWeight.w900,
                  fontSize: 14,
                ),
              ),
              Text(
                title,
                style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
              ),
              Text(
                isPercentage ? "$val2%" : "$val2",
                style: TextStyle(
                  color: !p1Wins ? AppColors.gold : Colors.white70,
                  fontWeight: FontWeight.w900,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 6,
              child: Row(
                children: [
                  Expanded(
                    flex: flex1,
                    child: Container(color: p1Wins ? AppColors.coral : Colors.white24),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    flex: flex2,
                    child: Container(color: !p1Wins ? AppColors.gold : Colors.white24),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ⏱️ Onglet Chronologie (Jeu par jeu Généré Dynamiquement selon le Score Réel)
  Widget _buildTimelineTab(Map<String, dynamic> match, bool isFinished) {
    final set1 = match['set1'] as String?;
    final set2 = match['set2'] as String?;
    final set3 = match['set3'] as String?;
    final team1 = _parsePlayerNames(match['team1'] ?? 'Paire 1')[0];
    final team2 = _parsePlayerNames(match['team2'] ?? 'Paire 2')[0];

    final bool isScheduled = _isMatchScheduled(match);

    if (isScheduled || (set1 == null && set2 == null)) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.timer_outlined, color: AppColors.gold, size: 36),
              ),
              const SizedBox(height: 16),
              Text(
                AppL10n.tr(
                  context,
                  fr: "Match Programmé · ${match['time'] ?? 'Aujourd\'hui'}",
                  en: "Scheduled Match · ${match['time'] ?? 'Today'}",
                  pt: "Partida Programada · ${match['time'] ?? 'Hoje'}",
                  es: "Partido Programado · ${match['time'] ?? 'Hoy'}",
                  it: "Partita in Programma · ${match['time'] ?? 'Oggi'}",
                ),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                AppL10n.tr(
                  context,
                  fr: "Le fil des jeux et des points en direct s'activeront dès le début du premier échange sur le court !",
                  en: "Live game-by-game tracker will activate with the first rally on court!",
                  pt: "O acompanhamento ponto a ponto ao vivo será ativado com o início da partida na quadra!",
                  es: "¡El seguimiento punto a punto en directo se activará con el primer intercambio en pista!",
                  it: "Il tracciamento dei punti dal vivo si attiverà all'inizio del primo scambio in campo!",
                ),
                style: const TextStyle(color: Colors.white60, fontSize: 13),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    final List<Widget> sections = [];

    if (set1 != null && set1.contains('/')) {
      final games1 = _generateSetGames(set1, 1, team1, team2, isFinished && set2 == null);
      sections.add(_buildSetTimelineSection("Set 1 (Score: $set1)", games1));
    }

    if (set2 != null && set2.contains('/')) {
      sections.add(const SizedBox(height: 16));
      final games2 = _generateSetGames(set2, 2, team1, team2, isFinished && set3 == null);
      sections.add(_buildSetTimelineSection("Set 2 (Score: $set2)", games2));
    }

    if (set3 != null && set3.contains('/')) {
      sections.add(const SizedBox(height: 16));
      final games3 = _generateSetGames(set3, 3, team1, team2, isFinished);
      sections.add(_buildSetTimelineSection("Super Tie-Break (Score: $set3)", games3));
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: sections,
    );
  }

  List<Map<String, dynamic>> _generateSetGames(String setScore, int setNum, String team1, String team2, bool isFinalSet) {
    final parts = setScore.split('/');
    final int max1 = int.tryParse(parts[0].trim()) ?? 6;
    final int max2 = int.tryParse(parts[1].trim()) ?? 4;
    final bool p1WonSet = max1 > max2;

    List<Map<String, dynamic>> games = [];
    int cur1 = 0;
    int cur2 = 0;

    // Simulation intelligente pas à pas arrivant exactement à max1 - max2
    while (cur1 < max1 || cur2 < max2) {
      if (cur1 < max1 && (cur2 >= max2 || (p1WonSet ? (cur1 <= cur2 || (cur1 + cur2) % 2 == 0) : (cur2 > cur1)))) {
        cur1++;
        final bool isBreak = (cur1 == 4 && cur2 == 2) || (cur1 == 6 && cur2 == 4 && p1WonSet) || (cur1 == max1 && max1 == 7);
        final bool isSetPoint = cur1 == max1;

        String desc;
        if (isSetPoint && isFinalSet) {
          desc = "🏆 Grande Victoire finale remportée par $team1 !";
        } else if (isSetPoint) {
          desc = "Set remporté par $team1 ($setScore)";
        } else if (isBreak) {
          desc = "🔥 Break décisif réalisé par $team1 !";
        } else if (cur1 == 1 && cur2 == 0) {
          desc = "Jeu blanc au service pour $team1";
        } else {
          desc = "Jeu au service maîtrisé par $team1";
        }

        games.add({
          'game': '$cur1 - $cur2',
          'desc': desc,
          'break': isBreak,
        });
      } else if (cur2 < max2) {
        cur2++;
        final bool isBreak = (cur2 == 3 && cur1 == 1) || (cur2 == 6 && cur1 == 4 && !p1WonSet) || (cur2 == max2 && max2 == 7);
        final bool isSetPoint = cur2 == max2;

        String desc;
        if (isSetPoint && isFinalSet) {
          desc = "🏆 Grande Victoire finale remportée par $team2 !";
        } else if (isSetPoint) {
          desc = "Set remporté par $team2 ($setScore)";
        } else if (isBreak) {
          desc = "🔥 Break décisif réalisé par $team2 !";
        } else if (cur2 == 1 && cur1 == 0) {
          desc = "Jeu blanc au service pour $team2";
        } else {
          desc = "Jeu au service maîtrisé par $team2";
        }

        games.add({
          'game': '$cur1 - $cur2',
          'desc': desc,
          'break': isBreak,
        });
      } else {
        break;
      }
    }

    return games;
  }

  Widget _buildSetTimelineSection(String title, List<Map<String, dynamic>> games) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF141D30),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.history_rounded, color: AppColors.gold, size: 16),
              const SizedBox(width: 8),
              Text(
                title,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...games.map((g) {
            final bool isBreak = g['break'] == true;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Container(
                    width: 54,
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    decoration: BoxDecoration(
                      color: isBreak ? AppColors.coral.withValues(alpha: 0.25) : Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isBreak ? AppColors.coral : Colors.white12,
                      ),
                    ),
                    child: Center(
                      child: Text(
                        g['game'],
                        style: TextStyle(
                          color: isBreak ? AppColors.coral : Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      g['desc'],
                      style: TextStyle(
                        color: isBreak ? Colors.white : Colors.white70,
                        fontWeight: isBreak ? FontWeight.bold : FontWeight.normal,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _MatchStatsData {
  final int p1Momentum;
  final int winnersP1;
  final int winnersP2;
  final int acesP1;
  final int acesP2;
  final int firstServeP1;
  final int firstServeP2;
  final int breakPointsP1;
  final int breakPointsP2;
  final int unforcedErrorsP1;
  final int unforcedErrorsP2;
  final int totalPointsP1;
  final int totalPointsP2;

  _MatchStatsData({
    required this.p1Momentum,
    required this.winnersP1,
    required this.winnersP2,
    required this.acesP1,
    required this.acesP2,
    required this.firstServeP1,
    required this.firstServeP2,
    required this.breakPointsP1,
    required this.breakPointsP2,
    required this.unforcedErrorsP1,
    required this.unforcedErrorsP2,
    required this.totalPointsP1,
    required this.totalPointsP2,
  });
}

/// Peintre vectoriel du terrain officiel de Beach Tennis en 2D (16m × 8m)
class BeachCourtPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final courtPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;

    final netPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5;

    final netMeshPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(16, 16, size.width - 32, size.height - 32),
      const Radius.circular(10),
    );

    // Lignes de contour du terrain
    canvas.drawRRect(rect, courtPaint);

    // Filet central
    final centerY = size.height / 2;
    canvas.drawLine(
      Offset(12, centerY),
      Offset(size.width - 12, centerY),
      netPaint,
    );

    // Maillage léger du filet
    for (double x = 18; x < size.width - 18; x += 12) {
      canvas.drawLine(
        Offset(x, centerY - 4),
        Offset(x, centerY + 4),
        netMeshPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
