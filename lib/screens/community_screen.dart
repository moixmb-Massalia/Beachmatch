import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/colors.dart';
import '../utils/l10n_helper.dart';
import 'players_screen.dart';
import 'clubs/club_list_screen.dart';
import 'profile_screen.dart';

class CommunityScreen extends StatelessWidget {
  const CommunityScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: const Color(0xFF0F172A),
        body: Stack(
          children: [
            // Background Image
            Positioned.fill(
              child: Image.asset(
                'assets/images/beach_sunset_players_1785052273648.jpg',
                fit: BoxFit.cover,
                cacheWidth: 1080,
              ),
            ),
            Positioned.fill(
              child: Container(
                color: Colors.black.withValues(alpha: 0.55),
              ),
            ),
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  // Top Header
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
                    child: Row(
                      children: [
                        const _CommunityHeaderIcon(),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                AppL10n.tr(context,
                                  fr: "Communauté",
                                  en: "Community",
                                  pt: "Comunidade",
                                  es: "Comunidad",
                                  it: "Comunità",
                                ),
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 24),
                              ),
                              Text(
                                AppL10n.tr(context,
                                  fr: "Joueurs & Clubs de Beach Tennis",
                                  en: "Beach Tennis Players & Clubs",
                                  pt: "Atletas & Arenas de Beach Tennis",
                                  es: "Jugadores y Clubes de Beach Tennis",
                                  it: "Giocatori e Club di Beach Tennis",
                                ),
                                style: const TextStyle(color: Colors.white70, fontSize: 13),
                              ),
                            ],
                          ),
                        ),
                        const _QuickProfileButton(),
                      ],
                    ),
                  ),

                  // Segmented Glass TabBar
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                    child: _CommunityTabBar(),
                  ),

                  const SizedBox(height: 4),

                  // Embedded Tab views
                  const Expanded(
                    child: TabBarView(
                      children: [
                        PlayersScreen(isEmbedded: true),
                        ClubListScreen(isEmbedded: true),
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
}

class _CommunityHeaderIcon extends StatelessWidget {
  const _CommunityHeaderIcon();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.coral, Color(0xFFF97316)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppColors.coral.withValues(alpha: 0.4),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: const Icon(Icons.people_alt_rounded, color: Colors.white, size: 24),
    );
  }
}

class _CommunityTabBar extends StatelessWidget {
  const _CommunityTabBar();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 46,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.60),
        borderRadius: BorderRadius.circular(23),
        border: Border.all(color: Colors.white.withValues(alpha: 0.30), width: 1.2),
      ),
      child: TabBar(
        onTap: (_) => HapticFeedback.lightImpact(),
        indicator: BoxDecoration(
          borderRadius: BorderRadius.circular(23),
          gradient: const LinearGradient(
            colors: [AppColors.coral, Color(0xFFF97316)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: [
            BoxShadow(
              color: AppColors.coral.withValues(alpha: 0.45),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        labelColor: Colors.white,
        unselectedLabelColor: Colors.white.withValues(alpha: 0.75),
        labelStyle: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
        tabs: [
          Tab(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.sports_tennis, size: 16),
                const SizedBox(width: 8),
                Text(
                  AppL10n.tr(context,
                    fr: "Joueurs",
                    en: "Players",
                    pt: "Atletas",
                    es: "Jugadores",
                    it: "Giocatori",
                  ),
                ),
              ],
            ),
          ),
          Tab(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.shield_outlined, size: 16),
                const SizedBox(width: 8),
                Text(
                  AppL10n.tr(context,
                    fr: "Clubs",
                    en: "Clubs",
                    pt: "Arenas & Clubes",
                    es: "Clubes",
                    it: "Club",
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickProfileButton extends StatelessWidget {
  const _QuickProfileButton();

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileScreen()));
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.gold.withValues(alpha: 0.6), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.person_rounded, color: AppColors.gold, size: 15),
            const SizedBox(width: 4),
            Text(
              AppL10n.tr(context,
                fr: "Mon Profil",
                en: "My Profile",
                pt: "Meu Perfil",
                es: "Mi Perfil",
                it: "Mio Profilo",
              ),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
