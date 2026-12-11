import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/news_item.dart';

class NewsService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // Stream of live YouTube channels for automatic live updating
  Stream<List<NewsItemModel>> getNewsStream() async* {
    try {
      await for (final snapshot in _firestore.collection('news').snapshots()) {
        if (snapshot.docs.isEmpty) {
          yield getCuratedNews();
          continue;
        }
        final items = snapshot.docs
            .map((doc) => NewsItemModel.fromMap(doc.data(), doc.id))
            .where((item) => item.type == NewsType.live || item.isLive)
            .toList();
        if (items.isEmpty) {
          yield getCuratedNews();
          continue;
        }
        items.sort((a, b) => b.publishedAt.compareTo(a.publishedAt));
        yield items;
      }
    } catch (_) {
      yield getCuratedNews();
    }
  }

  // Only the two official live YouTube channels (Arena Ace Sports & Programa PLAY BT)
  static List<NewsItemModel> getCuratedNews() {
    final now = DateTime.now();
    return [
      NewsItemModel(
        id: 'live_arena_ace',
        title: '🔴 DIRECT : Arena Ace Sports',
        description: 'Suivez en direct la World Cup et les plus grands tournois de Beach Tennis sur la chaîne officielle Arena Ace Sports.',
        category: 'DIRECT LIVE 🔴',
        type: NewsType.live,
        imageUrl: 'assets/images/hero_beach_tennis_1785051787379.jpg',
        videoUrl: 'https://www.youtube.com/@ArenaAceSports/live',
        publishedAt: now,
        isLive: true,
      ),
      NewsItemModel(
        id: 'live_play_bt',
        title: '🔴 DIRECT : Programa PLAY BT',
        description: 'La référence mondiale ! Suivez les directs, tournois et émissions du plus grand hub de Beach Tennis au monde (Programa PLAY BT).',
        category: 'DIRECT LIVE 🔴',
        type: NewsType.live,
        imageUrl: 'assets/images/beach_sunset_players_1785052273648.jpg',
        videoUrl: 'https://www.youtube.com/@ProgramaPLAYBT/live',
        publishedAt: now.subtract(const Duration(minutes: 1)),
        isLive: true,
      ),
    ];
  }
}
