import 'dart:ui';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../theme/colors.dart';
import 'home_screen.dart';
import 'map_screen.dart';
import 'competition_screen.dart';
import 'community_screen.dart';
import 'messages_screen.dart';
import 'profile_screen.dart';
import 'tutorial_screen.dart';
import 'create_match_screen.dart';
import '../services/chat_service.dart';
import '../services/beachy_service.dart';
import '../widgets/beachy_floating_bubble.dart';
import '../l10n/app_localizations.dart';
import '../services/app_update_service.dart';

class MainNavigationScreen extends StatefulWidget {
  final int initialIndex;
  const MainNavigationScreen({super.key, this.initialIndex = 0});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> with WidgetsBindingObserver {
  late int _currentIndex;
  Stream<int>? _unreadCountStream;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentIndex = widget.initialIndex.clamp(0, 4);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppUpdateService.checkUpdate(context);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      AppUpdateService.checkUpdate(context, silent: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final currentUser = context.watch<AppState>().currentUser;
    if (currentUser != null && _unreadCountStream == null) {
      _unreadCountStream = ChatService().getUnreadCount(currentUser.id);
    } else if (currentUser == null) {
      _unreadCountStream = null;
    }

  }

  final List<Widget> _screens = [
    const HomeScreen(),
    const MapScreen(),
    const CompetitionScreen(),
    const CommunityScreen(),
    const MessagesScreen(),
  ];

  void _handleBeachyAction(BeachyAction action) {
    switch (action.type) {
      case BeachyActionType.openHome:
        setState(() => _currentIndex = 0);
        break;
      case BeachyActionType.openMap:
        setState(() => _currentIndex = 1);
        break;
      case BeachyActionType.openTournaments:
      case BeachyActionType.openRankings:
        setState(() => _currentIndex = 2);
        break;
      case BeachyActionType.openCommunity:
        setState(() => _currentIndex = 3);
        break;
      case BeachyActionType.openMessages:
        setState(() => _currentIndex = 4);
        break;
      case BeachyActionType.createMatch:
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => const CreateMatchScreen()),
        );
        break;
      case BeachyActionType.openProfile:
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => const ProfileScreen()),
        );
        break;
      case BeachyActionType.none:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = context.watch<AppState>().currentUser;
    if (currentUser != null && !currentUser.hasSeenTutorial) {
      return const TutorialScreen();
    }

    return Scaffold(
      extendBody: true, // Body flows behind the bottom nav bar
      body: Stack(
        children: [
          IndexedStack(
            index: _currentIndex,
            children: _screens,
          ),
          BeachyFloatingBubble(
            onActionSelected: _handleBeachyAction,
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(left: 12, right: 12, bottom: 14, top: 4),
          child: Container(
            height: 68,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(32),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 25,
                  spreadRadius: 2,
                  offset: const Offset(0, 10),
                )
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: Builder(
                builder: (context) {
                  final bool disableBlurForAndroidMap =
                      !kIsWeb && defaultTargetPlatform == TargetPlatform.android && _currentIndex == 1;
                  final navContent = Container(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: disableBlurForAndroidMap ? 0.88 : 0.50),
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.25), width: 1.5),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _buildNavItem(0, CupertinoIcons.home, CupertinoIcons.house_fill, AppLocalizations.of(context).navHome),
                        ),
                        Expanded(
                          child: _buildNavItem(1, CupertinoIcons.map, CupertinoIcons.map_fill, AppLocalizations.of(context).navCourts),
                        ),
                        Expanded(
                          child: _buildNavItem(2, Icons.emoji_events_outlined, Icons.emoji_events, AppLocalizations.of(context).navTournaments),
                        ),
                        Expanded(
                          child: _buildNavItem(
                            3,
                            CupertinoIcons.person_3,
                            CupertinoIcons.person_3_fill,
                            (currentUser?.isBrazilian == true || Localizations.localeOf(context).languageCode == 'pt')
                                ? "Comunidade"
                                : (Localizations.localeOf(context).languageCode == 'es'
                                    ? "Comunidad"
                                    : (Localizations.localeOf(context).languageCode == 'it' || Localizations.localeOf(context).languageCode == 'en'
                                        ? "Community"
                                        : "Communauté")),
                          ),
                        ),
                        Expanded(
                          child: StreamBuilder<int>(
                            stream: _unreadCountStream ?? const Stream.empty(),
                            builder: (context, snapshot) {
                              final unreadCount = snapshot.data ?? 0;
                              return _buildNavItem(
                                4,
                                CupertinoIcons.chat_bubble_2,
                                CupertinoIcons.chat_bubble_2_fill,
                                AppLocalizations.of(context).navChat,
                                badgeCount: unreadCount,
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  );
                  if (disableBlurForAndroidMap) {
                    return navContent;
                  }
                  return BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                    child: navContent,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(int index, IconData icon, IconData activeIcon, String label, {int badgeCount = 0}) {
    final isSelected = _currentIndex == index;
    return GestureDetector(
      onTap: () {
        if (_currentIndex != index) {
          HapticFeedback.selectionClick();
          setState(() => _currentIndex = index);
        }
      },
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.symmetric(horizontal: isSelected ? 12 : 6, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.coral.withValues(alpha: 0.25) : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          border: isSelected ? Border.all(color: AppColors.coral.withValues(alpha: 0.5), width: 1) : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 150),
                  transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: child),
                  child: Icon(
                    isSelected ? activeIcon : icon,
                    key: ValueKey<bool>(isSelected),
                    color: isSelected ? AppColors.gold : Colors.white70,
                    size: isSelected ? 24 : 22,
                  ),
                ),
                if (badgeCount > 0)
                  Positioned(
                    top: -4,
                    right: -7,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: const BoxDecoration(
                        color: Colors.redAccent,
                        shape: BoxShape.circle,
                      ),
                      constraints: const BoxConstraints(
                        minWidth: 15,
                        minHeight: 15,
                      ),
                      child: Center(
                        child: Text(
                          badgeCount > 99 ? '99+' : '$badgeCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 8.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: isSelected ? FontWeight.w900 : FontWeight.w600,
                color: isSelected ? Colors.white : Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
