import 'package:cloud_firestore/cloud_firestore.dart';

/// Joueur saisi dans le questionnaire de tactique 3D.
/// Le classement (rank/circuit) est transmis à l'IA uniquement : jamais affiché ni prononcé dans la vidéo.
class TacticalPlayerInput {
  String displayName;
  String firstName;
  String lastName;
  String rank;
  String circuit;
  String side; // left | right | any
  String hand; // right | left | unknown
  String? userId;

  TacticalPlayerInput({
    this.displayName = '',
    this.firstName = '',
    this.lastName = '',
    this.rank = '',
    this.circuit = '',
    this.side = 'any',
    this.hand = 'right',
    this.userId,
  });

  bool get isFilled => displayName.trim().isNotEmpty;

  Map<String, dynamic> toMap() {
    var fn = firstName.trim();
    var ln = lastName.trim();
    final disp = displayName.trim();
    if (fn.isEmpty && disp.isNotEmpty) {
      final parts = disp.split(RegExp(r'\s+'));
      fn = parts.first;
      if (parts.length > 1 && ln.isEmpty) ln = parts.sublist(1).join(' ');
    }
    return {
      'displayName': disp,
      'firstName': fn,
      'lastName': ln,
      'rank': rank,
      'circuit': circuit,
      'side': side,
      'hand': hand,
      if (userId != null) 'userId': userId,
    };
  }
}

/// Suggestion de joueur renvoyée par la recherche (BeachMatch + FFT + ITF).
class PlayerSuggestion {
  final String id;
  final String firstName;
  final String lastName;
  final String displayName;
  final String rank;
  final String circuit;
  final String gender;
  final String preferredPosition;
  final String club;

  PlayerSuggestion({
    required this.id,
    required this.firstName,
    required this.lastName,
    required this.displayName,
    required this.rank,
    required this.circuit,
    required this.gender,
    required this.preferredPosition,
    required this.club,
  });

  factory PlayerSuggestion.fromMap(Map<dynamic, dynamic> m) {
    String s(String k) => (m[k] ?? '').toString();
    final fn = s('firstName');
    final ln = s('lastName');
    var disp = s('displayName');
    if (disp.isEmpty) disp = '$fn $ln'.trim();
    return PlayerSuggestion(
      id: s('id'),
      firstName: fn,
      lastName: ln,
      displayName: disp,
      rank: s('rank'),
      circuit: s('circuit'),
      gender: s('gender'),
      preferredPosition: s('preferredPosition'),
      club: s('club'),
    );
  }
}

class TacticalVideoModel {
  final String id;
  final String userId;
  final String status; // queued | processing | ready | error
  final String step;
  final int progress;
  final String matchTitle;
  final String videoUrl;
  final String posterUrl;
  final String shareUrl;
  final String lang;
  final String format;
  final int schemaCount;
  final List<Map<String, String>> goldenRules;
  final DateTime? createdAt;
  final DateTime? expiresAt;
  final String errorMessage;

  TacticalVideoModel({
    required this.id,
    required this.userId,
    required this.status,
    required this.step,
    required this.progress,
    required this.matchTitle,
    required this.videoUrl,
    required this.posterUrl,
    required this.shareUrl,
    required this.lang,
    required this.format,
    required this.schemaCount,
    required this.goldenRules,
    required this.createdAt,
    required this.expiresAt,
    required this.errorMessage,
  });

  bool get isReady => status == 'ready';
  bool get isError => status == 'error';
  bool get isExpired => expiresAt != null && expiresAt!.isBefore(DateTime.now());
  int get daysLeft {
    if (expiresAt == null) return 0;
    final d = expiresAt!.difference(DateTime.now()).inHours / 24.0;
    return d <= 0 ? 0 : d.ceil();
  }

  factory TacticalVideoModel.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final m = doc.data() ?? <String, dynamic>{};
    DateTime? ts(dynamic v) => v is Timestamp ? v.toDate() : null;
    final rules = <Map<String, String>>[];
    final raw = m['goldenRules'];
    if (raw is List) {
      for (final r in raw) {
        if (r is Map) {
          rules.add({'title': (r['title'] ?? '').toString(), 'desc': (r['desc'] ?? '').toString()});
        }
      }
    }
    return TacticalVideoModel(
      id: doc.id,
      userId: (m['userId'] ?? '').toString(),
      status: (m['status'] ?? 'queued').toString(),
      step: (m['step'] ?? 'queued').toString(),
      progress: (m['progress'] is num) ? (m['progress'] as num).toInt() : 0,
      matchTitle: (m['matchTitle'] ?? '').toString(),
      videoUrl: (m['videoUrl'] ?? '').toString(),
      posterUrl: (m['posterUrl'] ?? '').toString(),
      shareUrl: (m['shareUrl'] ?? 'https://beach-tennis-216f4.web.app/tactique/${doc.id}').toString(),
      lang: (m['lang'] ?? 'fr').toString(),
      format: (m['format'] ?? 'dh').toString(),
      schemaCount: (m['schemaCount'] is num) ? (m['schemaCount'] as num).toInt() : 1,
      goldenRules: rules,
      createdAt: ts(m['createdAt']),
      expiresAt: ts(m['expiresAt']),
      errorMessage: (m['errorMessage'] ?? '').toString(),
    );
  }
}
