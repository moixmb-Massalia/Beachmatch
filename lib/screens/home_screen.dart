import 'package:flutter/foundation.dart';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme/colors.dart';
import '../providers/app_state.dart';
import '../models/user.dart';
import '../models/tournament.dart';
import '../models/news_item.dart';
import '../services/news_service.dart';
import '../widgets/beach_weather_widget.dart';
import '../l10n/app_localizations.dart';
import '../utils/l10n_helper.dart';
import '../widgets/home_radar_card.dart';
import '../widgets/home_tournament_3d_globe.dart';
import '../services/jat_reminder_service.dart';
import '../widgets/home_weekend_ritual_card.dart';
import '../widgets/feature_discovery_bubble.dart';
import 'create_match_screen.dart';
import 'profile_screen.dart';
import '../widgets/home_fft_licence_banner.dart';
import '../widgets/home_tactics_3d_card.dart';
import 'tutorial_screen.dart';
import 'tournaments/tournament_bracket_screen.dart';
import 'tournaments/court_schedule_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final Stream<List<NewsItemModel>> _newsStream;
  int _selectedJatTourneyIndex = 0;

  @override
  void initState() {
    super.initState();
    _newsStream = NewsService().getNewsStream();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkJatEveReminder();
    });
  }

  void _checkJatEveReminder() {
    final appState = context.read<AppState>();
    final user = appState.currentUser;
    if (user == null) return;

    final eveTourney = JatReminderService.findEveTournamentForJat(
      tournaments: appState.tournaments,
      user: user,
    );

    if (eveTourney != null && mounted) {
      JatReminderService.showEveReminderBanner(
        context,
        tournament: eveTourney,
        user: user,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AppState>().currentUser;
    final courts = context.watch<AppState>().courts;
    final pos = context.watch<AppState>().currentPosition;
    final tournaments = context.watch<AppState>().tournaments;
    final isPt = Localizations.localeOf(context).languageCode == 'pt';
    final isBr = (user?.isBrazilian == true) || isPt;

    return Scaffold(
      backgroundColor: const Color(0xFF0F141E),
      body: Stack(
        children: [
          // Immersion Beach Background
          Positioned.fill(
            child: Image.asset(
              'assets/images/beach_court_aerial_1785052250131.jpg',
              fit: BoxFit.cover,
              cacheWidth: 1080,
            ),
          ),
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.4),
                    Colors.black.withValues(alpha: 0.7),
                  ],
                ),
              ),
            ),
          ),

          SafeArea(
            child: RefreshIndicator(
              color: AppColors.coral,
              backgroundColor: const Color(0xFF1E2638),
              onRefresh: () async {
                await context.read<AppState>().loadData();
              },
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: kIsWeb ? 940 : double.infinity),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
                children: [
                  _buildHeader(user),
                  if (!isPt && user != null && (user.country.toUpperCase() == 'FR' || user.country.toUpperCase() == 'RE' || user.country.toUpperCase() == 'ANT') && (user.licenceNumber == null || user.licenceNumber!.trim().isEmpty)) ...[
                    const SizedBox(height: 14),
                    const HomeFftLicenceBanner(),
                  ],
                  if (user != null && isBr && (user.cbtCategory == null || user.cbtCategory!.isEmpty)) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xFF007A33),
                            Color(0xFF002776),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: AppColors.gold.withValues(alpha: 0.6)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.25),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.15),
                              shape: BoxShape.circle,
                            ),
                            child: const Text("🇧🇷", style: TextStyle(fontSize: 22)),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Bem-vindo(a) ao BeachMatch !",
                                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13.5),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  "Faça o tour completo de todos os 5 menus do app.",
                                  style: TextStyle(color: Colors.white70, fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(builder: (_) => const TutorialScreen(isReplay: true)),
                              );
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.gold,
                              foregroundColor: const Color(0xFF0F141E),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            child: const Text("Ver Tour", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                          ),
                        ],
                      ),
                    ),
                  ],
                  FeatureDiscoveryBubble(
                    featureKey: 'home_overview',
                    title: (user?.isBrazilian == true || Localizations.localeOf(context).languageCode == 'pt')
                        ? "Bem-vindo ao BeachMatch !"
                        : (Localizations.localeOf(context).languageCode == 'es'
                            ? "¡Bienvenido a BeachMatch!"
                            : (Localizations.localeOf(context).languageCode == 'it'
                                ? "Benvenuto su BeachMatch!"
                                : (Localizations.localeOf(context).languageCode == 'en'
                                    ? "Welcome to BeachMatch!"
                                    : "Bienvenue sur votre Accueil !"))),
                    message: (user?.isBrazilian == true || Localizations.localeOf(context).languageCode == 'pt')
                        ? "Consulte o clima ao vivo, descubra as quadras e partidas perto de você e conecte-se com seus parceiros em um toque."
                        : (Localizations.localeOf(context).languageCode == 'es'
                            ? "Consulta el clima en vivo, descubre pistas y partidos cerca de ti y únete a tus compañeros con un solo toque."
                            : (Localizations.localeOf(context).languageCode == 'it'
                                ? "Controlla il meteo in tempo reale, scopri i campi e le partite vicino a te e unisciti ai tuoi compagni con un tocco."
                                : (Localizations.localeOf(context).languageCode == 'en'
                                    ? "Check real-time beach weather, discover courts and matches nearby, and team up with your partners in one tap."
                                    : "Consultez la météo des plages en direct, découvrez les parties autour de vous et rejoignez vos partenaires en un clic."))),
                    icon: Icons.wb_sunny_rounded,
                    margin: const EdgeInsets.only(top: 14, bottom: 4),
                  ),
                  const SizedBox(height: 14),
                  HomeRadarCard(user: user, courts: courts),
                  const SizedBox(height: 14),
                  const HomeTactics3dCard(),
                  const SizedBox(height: 14),
                  const HomeWeekendRitualCard(),
                  const SizedBox(height: 14),

                  // 🏆 Cockpit JAT en Direct & Bac à Sable permanent (Visible pour Arbitres & Admins)
                  () {
                    final authEmail = (FirebaseAuth.instance.currentUser?.email ?? user?.email ?? '').toLowerCase().trim();
                    final isSuperAdmin = authEmail == 'moixmb@gmail.com' || (user != null && user.isAdmin);
                    final isReferee = (user != null && user.isReferee) || isSuperAdmin;

                    if (!isReferee) return const SizedBox.shrink();

                    final activeJats = JatReminderService.findActiveTournamentsForJat(
                      tournaments: tournaments,
                      user: user,
                    );
                    if (activeJats.isNotEmpty && user != null) {
                      return _buildJatCockpitCard(context, activeJats, user);
                    }
                    return _buildJatSandboxCockpitCard(context, user, tournaments);
                  }(),

                  HomeTournament3dGlobe(
                    tournaments: tournaments,
                    user: user,
                    userPosition: pos,
                  ),
                  const SizedBox(height: 24),
                  _buildWeatherCard(user, pos),
                  const SizedBox(height: 24),
                  _buildWorldNewsSection(context),
                  const SizedBox(height: 120), // Bottom nav & FAB space
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 95.0),
        child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.coral.withValues(alpha: 0.5),
                      blurRadius: 16,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: FloatingActionButton(
                  heroTag: "home_create_match_fab",
                  backgroundColor: AppColors.coral,
                  tooltip: AppLocalizations.of(context).homeCreateMatchButton,
                  onPressed: () {
                    Navigator.push(context, MaterialPageRoute(builder: (context) => const CreateMatchScreen()));
                  },
                  child: const Icon(Icons.add_rounded, color: Colors.white, size: 30),
                ),
              ),
            ),
    );
  }

  Widget _buildGlassContainer({required Widget child, EdgeInsetsGeometry? padding, double borderRadius = 24}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: padding ?? const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(color: Colors.white.withValues(alpha: 0.25), width: 1.5),
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _buildHeader(user) {
    return _buildGlassContainer(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () {
                Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileScreen()));
              },
              behavior: HitTestBehavior.opaque,
              child: Row(
                children: [
                  Stack(
                    children: [
                      Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.gold, width: 2),
                          image: (user?.photoUrl != null && user!.photoUrl!.isNotEmpty) 
                              ? DecorationImage(image: NetworkImage(user.photoUrl!), fit: BoxFit.cover) 
                              : null,
                        ),
                        child: (user?.photoUrl == null || user!.photoUrl!.isEmpty)
                            ? Center(child: Text((user?.displayName != null && user!.displayName.isNotEmpty) ? user.displayName[0].toUpperCase() : "?", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 20)))
                            : null,
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.all(3.5),
                          decoration: const BoxDecoration(
                            gradient: AppColors.brandGradient,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.edit_rounded, size: 11, color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "${AppLocalizations.of(context).homeHeaderGreeting} ${(user != null && user.displayName.isNotEmpty) ? user.displayName.split(' ').first : ''} 🎾",
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            const Icon(Icons.location_on, color: AppColors.gold, size: 12),
                            const SizedBox(width: 3),
                            Expanded(
                              child: Text(
                                user?.location ?? (((user?.isBrazilian == true) || Localizations.localeOf(context).languageCode == 'pt') ? 'Brasil' : 'France'),
                                style: const TextStyle(fontSize: 11.5, color: Colors.white70),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Bouton évident "Mon Profil"
          GestureDetector(
            onTap: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileScreen()));
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.coral, Color(0xFFF97316)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.coral.withValues(alpha: 0.45),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.person_rounded, color: Colors.white, size: 15),
                  const SizedBox(width: 4),
                  Text(
                    AppL10n.tr(
                      context,
                      fr: "Mon Profil",
                      en: "My Profile",
                      pt: "Meu Perfil",
                      es: "Mi Perfil",
                      it: "Il Mio Profilo",
                    ),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeatherCard(UserModel? user, Position? pos) {
    final (lat, lon) = pos != null
        ? (pos.latitude, pos.longitude)
        : getUserCoordinates(user?.location, isBrazilian: (user?.isBrazilian == true) || Localizations.localeOf(context).languageCode == 'pt');
    return BeachWeatherWidget(
      latitude: lat,
      longitude: lon,
    );
  }

  Widget _buildWorldNewsSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      AppLocalizations.of(context).homeNewsTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white),
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Text("🌍", style: TextStyle(fontSize: 18)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.gold.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.gold, width: 1),
              ),
              child: Row(
                children: [
                  const Icon(Icons.stars_rounded, color: AppColors.gold, size: 12),
                  const SizedBox(width: 4),
                  Text(AppLocalizations.of(context).homeDirectNews, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 0.5)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: kIsWeb ? 300 : 220,
          child: StreamBuilder<List<NewsItemModel>>(
            initialData: NewsService.getCuratedNews(),
            stream: _newsStream,
            builder: (context, snapshot) {
              final newsList = (snapshot.hasData && snapshot.data != null && snapshot.data!.isNotEmpty)
                  ? snapshot.data!
                  : NewsService.getCuratedNews();
                  
              return ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: newsList.length,
                itemBuilder: (context, index) {
                  return _buildNewsCard(context, newsList[index]);
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildNewsCard(BuildContext context, NewsItemModel item) {
    Color badgeColor = AppColors.gold;
    String badgeText = AppLocalizations.of(context).homeNewsBadgeDefault;
    IconData badgeIcon = Icons.newspaper;

    if (item.type == NewsType.live) {
      badgeColor = Colors.redAccent;
      badgeText = AppLocalizations.of(context).homeNewsBadgeLive;
      badgeIcon = Icons.live_tv;
    } else if (item.type == NewsType.tutorial) {
      badgeColor = Colors.greenAccent;
      badgeText = AppLocalizations.of(context).homeNewsBadgeTuto;
      badgeIcon = Icons.play_circle_fill;
    }

    final bool isAsset = item.imageUrl.startsWith('assets/');

    return GestureDetector(
      onTap: () => _showNewsDetailModal(context, item),
      child: Container(
        width: kIsWeb ? 380 : 260,
        margin: const EdgeInsets.only(right: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withValues(alpha: 0.2), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.3),
              blurRadius: 10,
              offset: const Offset(0, 4),
            )
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(
            children: [
              // Background Image (Asset or Network)
              Positioned.fill(
                child: isAsset
                    ? Image.asset(
                        item.imageUrl,
                        fit: BoxFit.cover,
                        cacheWidth: 600,
                      )
                    : Image.network(
                        item.imageUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (ctx, _, __) => Container(color: Colors.black54),
                      ),
              ),
              // Dark Gradient Overlay for Maximum Readability
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.2),
                        Colors.black.withValues(alpha: 0.85),
                      ],
                    ),
                  ),
                ),
              ),
              // Play Icon Overlay for Videos/Lives
              if (item.videoUrl != null)
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.9),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(color: badgeColor.withValues(alpha: 0.5), blurRadius: 15)
                      ],
                    ),
                    child: Icon(
                      item.type == NewsType.live ? Icons.play_arrow_rounded : Icons.play_arrow,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
                ),
              // Content Info
              Positioned(
                bottom: 12,
                left: 14,
                right: 14,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: badgeColor,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(badgeIcon, size: 11, color: item.type == NewsType.tutorial ? Colors.black : Colors.white),
                          const SizedBox(width: 4),
                          Text(
                            badgeText,
                            style: TextStyle(
                              color: item.type == NewsType.tutorial ? Colors.black : Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: kIsWeb ? 16 : 14,
                        fontWeight: FontWeight.bold,
                        height: 1.2,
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
  }

  void _showNewsDetailModal(BuildContext context, NewsItemModel item) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: const Color(0xFF141923).withValues(alpha: 0.95), // Deep dark solid background for maximum contrast
              borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
              border: Border.all(color: Colors.white.withValues(alpha: 0.25), width: 1.5),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(color: Colors.white38, borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: item.type == NewsType.live 
                            ? Colors.redAccent 
                            : (item.type == NewsType.tutorial ? Colors.greenAccent : AppColors.gold),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        item.category,
                        style: TextStyle(
                          color: item.type == NewsType.tutorial ? Colors.black : Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white70),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  item.title,
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900, height: 1.3),
                ),
                const SizedBox(height: 16),
                Text(
                  item.description,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 15, height: 1.5, fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 28),
                if (item.videoUrl != null)
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: item.type == NewsType.live ? Colors.redAccent : AppColors.gold,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        elevation: 6,
                      ),
                      icon: const Icon(Icons.play_circle_fill, size: 24),
                      label: Text(
                        item.type == NewsType.live ? AppLocalizations.of(context).homeNewsBtnLive : AppLocalizations.of(context).homeNewsBtnTuto,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                      ),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        final uri = Uri.parse(item.videoUrl!);
                        if (await canLaunchUrl(uri)) {
                          await launchUrl(uri, mode: LaunchMode.externalApplication);
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 🏆 Carte VIP Cockpit JAT en Direct (Visible uniquement par les arbitres accrédités)
  Widget _buildJatCockpitCard(BuildContext context, List<TournamentModel> activeTourneys, UserModel user) {
    final safeIndex = _selectedJatTourneyIndex.clamp(0, activeTourneys.length - 1);
    final tourney = activeTourneys[safeIndex];
    final hasMultiple = activeTourneys.length > 1;

    final categoryCounts = <String, int>{};
    if (hasMultiple) {
      for (final t in activeTourneys) {
        final key = t.category.trim().toLowerCase();
        if (key.isNotEmpty) {
          categoryCounts[key] = (categoryCounts[key] ?? 0) + 1;
        }
      }
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF1E1B4B),
            Color(0xFF0F172A),
          ],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.gold, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: AppColors.gold.withValues(alpha: 0.25),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.gold.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.gold.withValues(alpha: 0.6)),
                    ),
                    child: const Icon(Icons.sports_tennis_rounded, color: AppColors.gold, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              AppL10n.tr(
                                context,
                                fr: "ESPACE ARBITRAGE (JAT)",
                                en: "REFEREE HUB (JAT)",
                                pt: "ÁREA DE ARBITRAGEM",
                                es: "ÁREA DE ARBITRAJE",
                                it: "AREA ARBITRI",
                              ),
                              style: const TextStyle(
                                color: AppColors.gold,
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.8,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: Colors.redAccent.withValues(alpha: 0.3),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                AppL10n.tr(
                                  context,
                                  fr: "EN DIRECT",
                                  en: "LIVE",
                                  pt: "AO VIVO",
                                  es: "EN DIRECTO",
                                  it: "IN DIRETTA",
                                ),
                                style: const TextStyle(color: Colors.redAccent, fontSize: 8, fontWeight: FontWeight.w900),
                              ),
                            ),
                            if (hasMultiple)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                decoration: BoxDecoration(
                                  color: AppColors.gold.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: AppColors.gold.withValues(alpha: 0.5), width: 0.8),
                                ),
                                child: Text(
                                  AppL10n.tr(
                                    context,
                                    fr: "${activeTourneys.length} TOURNOIS",
                                    en: "${activeTourneys.length} EVENTS",
                                    pt: "${activeTourneys.length} TORNEIOS",
                                    es: "${activeTourneys.length} TORNEOS",
                                    it: "${activeTourneys.length} TORNEI",
                                  ),
                                  style: const TextStyle(color: AppColors.gold, fontSize: 8, fontWeight: FontWeight.w900),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tourney.name,
                          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (hasMultiple) ...[
                const SizedBox(height: 12),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: List.generate(activeTourneys.length, (i) {
                      final t = activeTourneys[i];
                      final isSelected = i == safeIndex;
                      final catKey = t.category.trim().toLowerCase();
                      final isUniqueCategory = catKey.isNotEmpty && (categoryCounts[catKey] ?? 0) == 1;
                      final pillLabel = isUniqueCategory ? t.category : t.name;

                      return Padding(
                        padding: EdgeInsets.only(right: i < activeTourneys.length - 1 ? 8 : 0),
                        child: GestureDetector(
                          onTap: () {
                            if (i == safeIndex) return;
                            HapticFeedback.selectionClick();
                            setState(() {
                              _selectedJatTourneyIndex = i;
                            });
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: isSelected ? AppColors.gold : const Color(0xFF1E293B),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: isSelected ? AppColors.gold : AppColors.gold.withValues(alpha: 0.4),
                                width: 1,
                              ),
                            ),
                            child: Text(
                              pillLabel,
                              style: TextStyle(
                                color: isSelected ? Colors.black : Colors.white.withValues(alpha: 0.9),
                                fontSize: 11.5,
                                fontWeight: isSelected ? FontWeight.w900 : FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                AppL10n.tr(
                  context,
                  fr: "Vous êtes le Juge-Arbitre officiel · ${tourney.club.isNotEmpty ? tourney.club : 'Tournoi en cours'}",
                  en: "You are the official referee · ${tourney.club.isNotEmpty ? tourney.club : 'Ongoing tournament'}",
                  pt: "Você é o Árbitro Geral oficial · ${tourney.club.isNotEmpty ? tourney.club : 'Torneio em andamento'}",
                  es: "Eres el Juez-Árbitro oficial · ${tourney.club.isNotEmpty ? tourney.club : 'Torneo en curso'}",
                  it: "Sei il Giudice Arbitro ufficiale · ${tourney.club.isNotEmpty ? tourney.club : 'Torneo in corso'}",
                ),
                style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        HapticFeedback.mediumImpact();
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => TournamentBracketScreen(
                              tournament: tourney,
                              isAuthorized: true,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.account_tree_rounded, size: 16, color: Colors.black),
                      label: Text(
                        AppL10n.tr(context, fr: "Tableau & Live", en: "Draw & Live", pt: "Chave & Ao Vivo", es: "Cuadro & En Vivo", it: "Tabellone & Live"),
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Colors.black),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.gold,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        HapticFeedback.mediumImpact();
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => CourtScheduleScreen(
                              tournament: tourney,
                              isAuthorized: true,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.stadium_rounded, size: 16, color: Colors.white),
                      label: Text(
                        AppL10n.tr(context, fr: "Terrains", en: "Courts", pt: "Quadras", es: "Pistas", it: "Campi"),
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1E293B),
                        side: const BorderSide(color: AppColors.gold, width: 1),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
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
  }

  /// 🏆 Carte VIP Cockpit JAT en Mode Bac à Sable / Permanent (Visible 100% du temps par les arbitres & admins)
  Widget _buildJatSandboxCockpitCard(BuildContext context, UserModel? user, List<TournamentModel> tournaments) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF1E1B4B),
            Color(0xFF0F172A),
          ],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.gold, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: AppColors.gold.withValues(alpha: 0.25),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.gold.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.gold.withValues(alpha: 0.6)),
                    ),
                    child: const Icon(Icons.sports_tennis_rounded, color: AppColors.gold, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              AppL10n.tr(
                                context,
                                fr: "ESPACE ARBITRAGE (JAT)",
                                en: "REFEREE HUB (JAT)",
                                pt: "ÁREA DE ARBITRAGEM",
                                es: "ÁREA DE ARBITRAJE",
                                it: "AREA ARBITRI",
                              ),
                              style: const TextStyle(
                                color: AppColors.gold,
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.8,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: AppColors.gold.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: AppColors.gold.withValues(alpha: 0.5), width: 0.8),
                              ),
                              child: Text(
                                AppL10n.tr(
                                  context,
                                  fr: "PRÊT",
                                  en: "READY",
                                  pt: "PRONTO",
                                  es: "LISTO",
                                  it: "PRONTO",
                                ),
                                style: const TextStyle(color: AppColors.gold, fontSize: 8.5, fontWeight: FontWeight.w900),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          AppL10n.tr(
                            context,
                            fr: "Cockpit & Table de Marque",
                            en: "Score Table & Cockpit",
                            pt: "Mesa de Controle & Cockpit",
                            es: "Mesa de Control & Cockpit",
                            it: "Tavolo di Controllo & Cockpit",
                          ),
                          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                AppL10n.tr(
                  context,
                  fr: "Aucun tournoi assigné en direct aujourd'hui · Créez votre tableau personnalisé ou pilotez un événement existant.",
                  en: "No live tournament assigned today · Create your custom draw or manage an event.",
                  pt: "Nenhum torneio ao vivo hoje · Crie sua chave personalizada ou gerencie um evento.",
                  es: "Ningún torneo asignado hoy · Crea tu cuadro personalizado o gestiona un evento.",
                  it: "Nessun torneo assegnato oggi · Crea il tuo tabellone o gestisci un evento.",
                ),
                style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    flex: 6,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        HapticFeedback.mediumImpact();
                        final sandboxTourney = TournamentModel(
                          id: 'sandbox_jat_${user?.id ?? "demo"}',
                          name: "Tableau Démo & Entraînement JAT",
                          club: (user?.clubName != null && user!.clubName!.isNotEmpty) ? user.clubName! : "Club Beach Tennis",
                          location: (user != null && user.location.isNotEmpty) ? user.location : "France",
                          dateString: "Aujourd'hui",
                          distance: 0.0,
                          category: "BT250",
                          formats: ["DH", "DD", "DX"],
                        );
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => TournamentBracketScreen(
                              tournament: sandboxTourney,
                              isAuthorized: true,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.account_tree_rounded, size: 16, color: Colors.black),
                      label: Text(
                        AppL10n.tr(context, fr: "Créer un Tableau", en: "Create a Draw", pt: "Criar uma Chave", es: "Crear un Cuadro", it: "Crea un Tabellone"),
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Colors.black),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.gold,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 5,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        HapticFeedback.mediumImpact();
                        _showTournamentSelectorModal(context, tournaments);
                      },
                      icon: const Icon(Icons.format_list_bulleted_rounded, size: 16, color: Colors.white),
                      label: Text(
                        AppL10n.tr(context, fr: "Mes Tournois", en: "My Tournaments", pt: "Meus Torneios", es: "Mis Torneos", it: "I Miei Tornei"),
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1E293B),
                        side: const BorderSide(color: AppColors.gold, width: 1),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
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
  }

  /// 📋 Modale de sélection rapide d'un tournoi pour la table de marque JAT
  void _showTournamentSelectorModal(BuildContext context, List<TournamentModel> tournaments) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.75,
          maxChildSize: 0.9,
          minChildSize: 0.4,
          builder: (context, scrollController) {
            return Column(
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 12, bottom: 8),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.sports_tennis_rounded, color: AppColors.gold, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          AppL10n.tr(
                            context,
                            fr: "Sélectionner un Tournoi",
                            en: "Select a Tournament",
                            pt: "Selecionar um Torneio",
                            es: "Seleccionar un Torneo",
                            it: "Seleziona un Torneo",
                          ),
                          style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, color: Colors.white70),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                const Divider(color: Colors.white12),
                if (tournaments.isEmpty)
                  Expanded(
                    child: Center(
                      child: Text(
                        AppL10n.tr(
                          context,
                          fr: "Aucun tournoi disponible",
                          en: "No tournament available",
                          pt: "Nenhum torneio disponível",
                          es: "Ningún torneo disponible",
                          it: "Nessun torneo disponibile",
                        ),
                        style: const TextStyle(color: Colors.white60),
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: ListView.separated(
                      controller: scrollController,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      itemCount: tournaments.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, idx) {
                        final t = tournaments[idx];
                        return ListTile(
                          tileColor: const Color(0xFF1E293B),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
                          ),
                          leading: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppColors.gold.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              t.category.isNotEmpty ? t.category : "BT",
                              style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.w900, fontSize: 11),
                            ),
                          ),
                          title: Text(
                            t.name,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            "${t.club.isNotEmpty ? t.club : t.location} · ${t.dateString}",
                            style: const TextStyle(color: Colors.white60, fontSize: 12),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.gold),
                          onTap: () {
                            Navigator.pop(ctx);
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => TournamentBracketScreen(
                                  tournament: t,
                                  isAuthorized: true,
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }

}
