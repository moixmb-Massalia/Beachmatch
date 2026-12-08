import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../models/tactical_video.dart';
import '../../services/tactical_video_service.dart';
import '../../theme/colors.dart';
import '../../utils/tactics_l10n.dart';
import 'tactical_video_player_screen.dart';
import 'tactics_generator_modal.dart';

class TacticalHistoryScreen extends StatelessWidget {
  const TacticalHistoryScreen({super.key});

  static const _bg = Color(0xFF0F141E);

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(TL.of(context, 'history_title'), style: const TextStyle(fontWeight: FontWeight.w900)),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => TacticsGeneratorModal.show(context),
        backgroundColor: AppColors.gold,
        foregroundColor: const Color(0xFF0F141E),
        icon: const Text('🎬'),
        label: Text(TL.of(context, 'home_cta'), style: const TextStyle(fontWeight: FontWeight.w900)),
      ),
      body: uid == null
          ? Center(child: Text(TL.of(context, 'login_needed'), style: const TextStyle(color: Colors.white70)))
          : StreamBuilder<List<TacticalVideoModel>>(
              stream: TacticalVideoService.watchUserVideos(uid),
              builder: (context, snap) {
                if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: AppColors.gold));
                final list = snap.data!;
                if (list.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(30),
                      child: Text(TL.of(context, 'empty_history'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, height: 1.4)),
                    ),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final v = list[i];
                    final generating = !v.isReady && !v.isError;
                    String badge;
                    Color badgeColor;
                    if (v.isError) {
                      badge = '⚠️';
                      badgeColor = AppColors.coral;
                    } else if (generating) {
                      badge = TL.of(context, 'status_generating');
                      badgeColor = AppColors.gold;
                    } else if (v.isExpired) {
                      badge = TL.of(context, 'status_archived');
                      badgeColor = Colors.white54;
                    } else {
                      badge = TL.of(context, 'available_days', args: {'d': '${v.daysLeft}'});
                      badgeColor = AppColors.primaryLight;
                    }
                    return GestureDetector(
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => TacticalVideoPlayerScreen(videoId: v.id))),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: const Color(0xFF1E2638), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white10)),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: SizedBox(
                                width: 52,
                                height: 72,
                                child: v.posterUrl.isNotEmpty && !v.isExpired
                                    ? Image.network(v.posterUrl, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: Colors.black26, child: const Center(child: Text('🎬'))))
                                    : Container(color: Colors.black26, child: const Center(child: Text('🎬', style: TextStyle(fontSize: 22)))),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    v.matchTitle.isNotEmpty ? v.matchTitle : TL.of(context, 'modal_title'),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(badge, style: TextStyle(color: badgeColor, fontWeight: FontWeight.w700, fontSize: 12)),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right_rounded, color: Colors.white38),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
    );
  }
}
