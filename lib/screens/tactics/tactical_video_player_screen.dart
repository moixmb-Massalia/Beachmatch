import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import '../../models/tactical_video.dart';
import '../../services/tactical_video_service.dart';
import '../../services/whatsapp_share_service.dart';
import '../../theme/colors.dart';
import '../../utils/tactics_l10n.dart';
import 'tactics_generator_modal.dart';

/// Écran d'avancement (attente active) puis lecteur vidéo vertical + partage.
class TacticalVideoPlayerScreen extends StatelessWidget {
  final String videoId;
  const TacticalVideoPlayerScreen({super.key, required this.videoId});

  static const _bg = Color(0xFF0F141E);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(TL.of(context, 'modal_title'), style: const TextStyle(fontWeight: FontWeight.w900)),
      ),
      body: StreamBuilder<TacticalVideoModel?>(
        stream: TacticalVideoService.watchVideo(videoId),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
            return const Center(child: CircularProgressIndicator(color: AppColors.gold));
          }
          final v = snap.data;
          if (v == null) {
            return Center(child: Text(TL.of(context, 'error_msg'), style: const TextStyle(color: Colors.white70)));
          }
          if (v.isError) return _ErrorView(video: v);
          if (v.isReady) return _ReadyView(key: ValueKey(v.videoUrl), video: v);
          return _ProgressView(video: v);
        },
      ),
    );
  }
}

class _ProgressView extends StatelessWidget {
  final TacticalVideoModel video;
  const _ProgressView({required this.video});

  @override
  Widget build(BuildContext context) {
    final stages = [
      ['analyzing', 'stage_analyzing'],
      ['voice', 'stage_voice'],
      ['rendering', 'stage_rendering'],
      ['uploading', 'stage_uploading'],
    ];
    final order = {'queued': -1, 'analyzing': 0, 'voice': 1, 'rendering': 2, 'uploading': 3};
    final cur = order[video.step] ?? -1;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text('🎬', style: TextStyle(fontSize: 54)),
          const SizedBox(height: 14),
          Text(TL.of(context, 'prog_title'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 19)),
          const SizedBox(height: 18),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(value: (video.progress.clamp(5, 100)) / 100.0, minHeight: 8, backgroundColor: Colors.white12, color: AppColors.gold),
          ),
          const SizedBox(height: 22),
          if (cur < 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('⏳ ${TL.of(context, 'stage_queued')}', style: const TextStyle(color: Colors.white70)),
            ),
          ...List.generate(stages.length, (i) {
            final done = i < cur;
            final active = i == cur;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Icon(
                    done ? Icons.check_circle_rounded : (active ? Icons.autorenew_rounded : Icons.radio_button_unchecked),
                    color: done ? AppColors.primaryLight : (active ? AppColors.gold : Colors.white24),
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    TL.of(context, stages[i][1]),
                    style: TextStyle(color: (done || active) ? Colors.white : Colors.white38, fontWeight: active ? FontWeight.w800 : FontWeight.w600),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 28),
          OutlinedButton(
            onPressed: () => Navigator.of(context).maybePop(),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white24),
              padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 18),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: Text(TL.of(context, 'continue_app'), textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final TacticalVideoModel video;
  const _ErrorView({required this.video});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded, color: AppColors.coral, size: 52),
            const SizedBox(height: 12),
            Text(TL.of(context, 'error_msg'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            const SizedBox(height: 18),
            ElevatedButton(
              onPressed: () {
                final rootContext = Navigator.of(context, rootNavigator: true).context;
                Navigator.of(context).pop();
                if (rootContext.mounted) {
                  TacticsGeneratorModal.show(rootContext);
                }
              },
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.gold, foregroundColor: const Color(0xFF0F141E)),
              child: Text(TL.of(context, 'regenerate')),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadyView extends StatefulWidget {
  final TacticalVideoModel video;
  const _ReadyView({super.key, required this.video});

  @override
  State<_ReadyView> createState() => _ReadyViewState();
}

class _ReadyViewState extends State<_ReadyView> {
  VideoPlayerController? _ctrl;
  bool _initFailed = false;
  bool _muted = false;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _initPlayer();
  }

  Future<void> _initPlayer() async {
    final v = widget.video;
    if (v.videoUrl.isEmpty || v.isExpired) return;
    final old = _ctrl;
    final c = VideoPlayerController.networkUrl(Uri.parse(v.videoUrl));
    _ctrl = c;
    if (old != null) await old.dispose();
    if (!mounted) return;
    setState(() => _initFailed = false);
    c.addListener(() {
      if (mounted) setState(() {});
    });
    try {
      await c.initialize();
      await c.setLooping(false);
      await c.setVolume(_muted ? 0.0 : 1.0);
      if (!kIsWeb) {
        try {
          await c.play();
        } catch (_) {}
      }
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('Tactical video init error: $e');
      if (mounted) setState(() => _initFailed = true);
    }
  }

  Future<void> _toggleMute() async {
    final c = _ctrl;
    setState(() => _muted = !_muted);
    if (c != null && c.value.isInitialized) {
      await c.setVolume(_muted ? 0.0 : 1.0);
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  String _shareText() {
    final v = widget.video;
    return '${TL.resolve(v.lang, 'share_msg', args: {'match': v.matchTitle, 'url': v.shareUrl})}\n${WhatsAppShareService.universalDownloadUrl}';
  }

  Future<void> _shareLink() async {
    await WhatsAppShareService.shareToWhatsAppOrNative(text: _shareText(), subject: widget.video.matchTitle);
  }

  Future<void> _sendVideo() async {
    final v = widget.video;
    if (kIsWeb) {
      await launchUrl(Uri.parse(v.videoUrl), mode: LaunchMode.externalApplication);
      return;
    }
    setState(() => _sending = true);
    try {
      final res = await http.get(Uri.parse(v.videoUrl));
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/BeachMatch_Tactique_${v.id}.mp4');
      await file.writeAsBytes(res.bodyBytes);
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], text: _shareText()));
    } catch (_) {
      await _shareLink();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.video;
    final c = _ctrl;
    final playable = c != null && c.value.isInitialized && !_initFailed;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      children: [
        if (v.matchTitle.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(v.matchTitle, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
          ),
        if (v.isExpired)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: const Color(0xFF1E2638), borderRadius: BorderRadius.circular(16)),
            child: Text(TL.of(context, 'expired'), style: const TextStyle(color: Colors.white70, height: 1.4)),
          )
        else
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 380, maxHeight: MediaQuery.of(context).size.height * 0.62),
              child: AspectRatio(
                aspectRatio: 9 / 16,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    color: Colors.black,
                    child: playable
                        ? Stack(
                            alignment: Alignment.bottomCenter,
                            children: [
                              GestureDetector(
                                onTap: () => c.value.isPlaying ? c.pause() : c.play(),
                                child: SizedBox.expand(child: VideoPlayer(c)),
                              ),
                              Positioned(
                                top: 10,
                                right: 10,
                                child: CircleAvatar(
                                  radius: 18,
                                  backgroundColor: Colors.black54,
                                  child: IconButton(
                                    padding: EdgeInsets.zero,
                                    iconSize: 18,
                                    color: Colors.white,
                                    icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded),
                                    onPressed: _toggleMute,
                                  ),
                                ),
                              ),
                              if (!c.value.isPlaying)
                                Center(
                                  child: IconButton(
                                    iconSize: 64,
                                    color: Colors.white,
                                    icon: Icon(c.value.position >= c.value.duration && c.value.duration > Duration.zero ? Icons.replay_rounded : Icons.play_circle_fill_rounded),
                                    onPressed: () {
                                      if (c.value.position >= c.value.duration) c.seekTo(Duration.zero);
                                      c.play();
                                    },
                                  ),
                                ),
                              VideoProgressIndicator(c, allowScrubbing: true, colors: const VideoProgressColors(playedColor: AppColors.gold, bufferedColor: Colors.white24, backgroundColor: Colors.white12)),
                            ],
                          )
                        : (_initFailed
                            ? Stack(
                                fit: StackFit.expand,
                                children: [
                                  if (v.posterUrl.isNotEmpty) Image.network(v.posterUrl, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                                  Container(color: Colors.black45),
                                  Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          iconSize: 64,
                                          color: AppColors.gold,
                                          icon: const Icon(Icons.play_circle_fill_rounded),
                                          onPressed: () => launchUrl(Uri.parse(v.videoUrl), mode: LaunchMode.externalApplication),
                                        ),
                                        TextButton.icon(
                                          onPressed: _initPlayer,
                                          icon: const Icon(Icons.refresh_rounded, color: Colors.white70, size: 18),
                                          label: const Text('Reload', style: TextStyle(color: Colors.white70)),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              )
                            : Stack(
                                fit: StackFit.expand,
                                children: [
                                  if (v.posterUrl.isNotEmpty) Image.network(v.posterUrl, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                                  const Center(child: CircularProgressIndicator(color: AppColors.gold)),
                                ],
                              )),
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _shareLink,
                icon: const Icon(Icons.share_rounded, size: 18),
                label: Text(TL.of(context, 'share_link'), style: const TextStyle(fontWeight: FontWeight.w800)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF25D366),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            if (!v.isExpired) ...[
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _sending ? null : _sendVideo,
                  icon: _sending
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.ios_share_rounded, size: 18),
                  label: Text(TL.of(context, 'send_video'), style: const TextStyle(fontWeight: FontWeight.w800)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white30),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
            ],
          ],
        ),
        if (!v.isExpired) ...[
          const SizedBox(height: 10),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(12)),
              child: Text(
                TL.of(context, 'available_days', args: {'d': '${v.daysLeft}'}),
                style: const TextStyle(color: Colors.white60, fontSize: 11.5, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
        if (v.goldenRules.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text('📋 ${TL.of(context, 'golden_rules')}', style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.w900, fontSize: 15)),
          const SizedBox(height: 10),
          ...List.generate(v.goldenRules.length.clamp(0, 3), (i) {
            final r = v.goldenRules[i];
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(color: const Color(0xFF1E2638), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white10)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: AppColors.gold, borderRadius: BorderRadius.circular(8)),
                    child: Text('${i + 1}', style: const TextStyle(color: Color(0xFF0F141E), fontWeight: FontWeight.w900)),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r['title'] ?? '', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13.5)),
                        const SizedBox(height: 2),
                        Text(r['desc'] ?? '', style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.35)),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
        if (v.isExpired) ...[
          const SizedBox(height: 14),
          ElevatedButton(
            onPressed: () => TacticsGeneratorModal.show(context),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.gold,
              foregroundColor: const Color(0xFF0F141E),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: Text('🎬 ${TL.of(context, 'regenerate')}', style: const TextStyle(fontWeight: FontWeight.w900)),
          ),
        ],
      ],
    );
  }
}
