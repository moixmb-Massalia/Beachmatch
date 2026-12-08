import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../theme/colors.dart';
import '../utils/l10n_helper.dart';
import 'tournaments/tournament_list_screen.dart';
import 'tournaments/beach_score_hub_screen.dart';
import 'fft_rankings_screen.dart';
import 'tournaments/tournament_radar_screen.dart';

class CompetitionScreen extends StatelessWidget {
  final int initialTabIndex;
  const CompetitionScreen({super.key, this.initialTabIndex = 0});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      initialIndex: initialTabIndex.clamp(0, 3),
      child: Scaffold(
        backgroundColor: const Color(0xFF0F172A),
        appBar: AppBar(
          backgroundColor: const Color(0xFF0F172A),
          elevation: 0,
          centerTitle: false,
          title: Row(
            children: [
              const Icon(Icons.emoji_events_rounded, color: AppColors.gold, size: 22),
              const SizedBox(width: 8),
              Text(
                AppL10n.tr(context,
                  fr: "Compétition",
                  en: "Competition",
                  pt: "Competição",
                  es: "Competición",
                  it: "Competizione",
                ),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 20,
                  letterSpacing: -0.3,
                ),
              ),
            ],
          ),
          bottom: TabBar(
            indicatorColor: AppColors.gold,
            indicatorWeight: 3,
            labelPadding: const EdgeInsets.symmetric(horizontal: 4),
            labelColor: AppColors.gold,
            unselectedLabelColor: Colors.white70,
            labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
            unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 11),
            tabs: [
              Tab(
                icon: const Icon(Icons.calendar_month, size: 18),
                text: AppL10n.tr(context,
                  fr: "Tournois",
                  en: "Tournaments",
                  pt: "Torneios",
                  es: "Torneos",
                  it: "Tornei",
                ),
              ),
              const Tab(
                icon: Icon(Icons.scoreboard_rounded, size: 18),
                text: "BeachScore",
              ),
              Tab(
                icon: const Icon(Icons.leaderboard_rounded, size: 18),
                text: AppL10n.tr(context,
                  fr: "Classement",
                  en: "Rankings",
                  pt: "Ranking",
                  es: "Clasificación",
                  it: "Classifica",
                ),
              ),
              const Tab(
                icon: Icon(Icons.radar, size: 18),
                text: "Radar 360°",
              ),
            ],
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: kIsWeb ? 960 : double.infinity),
            child: const TabBarView(
              children: [
                TournamentListScreen(showHeader: false),
                BeachScoreHubScreen(isEmbedded: true),
                FftRankingsScreen(isEmbedded: true),
                TournamentRadarScreen(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
