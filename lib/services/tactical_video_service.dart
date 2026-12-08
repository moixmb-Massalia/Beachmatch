import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import '../models/tactical_video.dart';

class TacticalVideoService {
  static final FirebaseFirestore _db = FirebaseFirestore.instance;

  /// Pré-charge en arrière-plan le cache joueurs dès l'ouverture du questionnaire.
  static Future<void> warmUpSearch() async {
    try {
      final callable = FirebaseFunctions.instanceFor(region: 'europe-west1').httpsCallable('searchPlayers');
      await callable.call(<String, dynamic>{
        'query': '__warmup__',
        'includeItf': true,
        'includeUsers': true,
      });
    } catch (_) {}
  }

  /// Suggestions de joueurs (comptes BeachMatch + classements FFT + ITF).
  static Future<List<PlayerSuggestion>> searchPlayers(String query, {String gender = ''}) async {
    final q = query.trim();
    if (q.length < 2) return [];
    try {
      final callable = FirebaseFunctions.instanceFor(region: 'europe-west1').httpsCallable('searchPlayers');
      final res = await callable.call(<String, dynamic>{
        'query': q,
        'includeItf': true,
        'includeUsers': true,
        if (gender.isNotEmpty) 'gender': gender,
      });
      final data = res.data;
      final list = (data is Map ? data['results'] : null);
      if (list is List) {
        return list.whereType<Map>().map((m) => PlayerSuggestion.fromMap(m)).toList();
      }
    } catch (e) {
      debugPrint('searchPlayers callable error: $e');
    }
    return _fallbackSearch(q, gender);
  }

  static Future<List<PlayerSuggestion>> _fallbackSearch(String q, String gender) async {
    try {
      final low = q.toLowerCase();
      final snap = await _db.collection('fft_rankings').orderBy('rank').limit(400).get();
      final out = <PlayerSuggestion>[];
      for (final d in snap.docs) {
        final m = d.data();
        final fn = (m['firstName'] ?? '').toString();
        final ln = (m['lastName'] ?? '').toString();
        final full = '$fn $ln'.toLowerCase();
        final g = (m['gender'] ?? '').toString().toUpperCase();
        if (gender.isNotEmpty && g.isNotEmpty && g != gender) continue;
        if (full.contains(low) || '$ln $fn'.toLowerCase().contains(low)) {
          out.add(PlayerSuggestion.fromMap({...m, 'id': d.id, 'circuit': 'FFT'}));
        }
        if (out.length >= 15) break;
      }
      return out;
    } catch (e) {
      debugPrint('fallback search error: $e');
      return [];
    }
  }

  /// Crée la demande : la Cloud Function génère ensuite la vidéo.
  static Future<String> createRequest({
    required String format,
    required String conditions,
    required int schemaCount,
    required String lang,
    required List<TacticalPlayerInput> players,
    required List<String> ourStrengths,
    List<String> ourWeaknesses = const [],
    required List<String> oppTraits,
    String note = '',
    String? tournamentId,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('not_signed_in');
    final ref = _db.collection('tactical_videos').doc();
    await ref.set({
      'userId': user.uid,
      'status': 'queued',
      'step': 'queued',
      'progress': 0,
      'format': format,
      'conditions': conditions,
      'schemaCount': schemaCount,
      'lang': lang,
      'players': players.map((p) => p.toMap()).toList(),
      'ourStrengths': ourStrengths,
      'ourWeaknesses': ourWeaknesses,
      'oppTraits': oppTraits,
      'note': note.trim(),
      if (tournamentId != null) 'tournamentId': tournamentId,
      'createdAt': FieldValue.serverTimestamp(),
      'expiresAt': Timestamp.fromDate(DateTime.now().add(const Duration(days: 5))),
    });
    return ref.id;
  }

  static Stream<TacticalVideoModel?> watchVideo(String id) {
    return _db.collection('tactical_videos').doc(id).snapshots().map((s) {
      if (!s.exists) return null;
      return TacticalVideoModel.fromDoc(s);
    });
  }

  static Stream<List<TacticalVideoModel>> watchUserVideos(String uid) {
    return _db.collection('tactical_videos').where('userId', isEqualTo: uid).limit(40).snapshots().map((snap) {
      final list = snap.docs.map((d) => TacticalVideoModel.fromDoc(d)).toList();
      list.sort((a, b) => (b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)).compareTo(a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)));
      return list;
    });
  }
}
