import 'package:cloud_firestore/cloud_firestore.dart';

class ChatService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // Generate a unique chat room ID for two users
  String getChatRoomId(String userId1, String userId2) {
    List<String> ids = [userId1, userId2];
    ids.sort();
    return ids.join('_');
  }

  String _getChatRoomId(String userId1, String userId2) => getChatRoomId(userId1, userId2);

  String getClubChatRoomId(String clubId) {
    return clubId.startsWith('club_') ? clubId : 'club_$clubId';
  }

  String _getClubChatRoomId(String clubId) => getClubChatRoomId(clubId);

  String getTournamentChatRoomId(String tournamentId) {
    return tournamentId.startsWith('tournament_') ? tournamentId : 'tournament_$tournamentId';
  }

  // Send a message (1-on-1) avec système de Demande de Message (Option A)
  Future<void> sendMessage(String senderId, String receiverId, String text, {String? imageUrl, Map<String, dynamic>? replyTo}) async {
    final String chatRoomId = _getChatRoomId(senderId, receiverId);
    
    final message = {
      'senderId': senderId,
      'receiverId': receiverId,
      'text': text,
      'timestamp': FieldValue.serverTimestamp(),
      if (imageUrl != null) 'imageUrl': imageUrl,
      if (replyTo != null) 'replyTo': replyTo,
    };

    final String lastMsg = (imageUrl != null && text.isEmpty) ? "📷 Photo" : text;

    // Déterminer si c'est une nouvelle demande de message (Option A)
    bool isRequest = false;
    String status = 'accepted';
    String? requestSenderId;
    String? requestReceiverId;

    try {
      final chatDoc = await _firestore.collection('chats').doc(chatRoomId).get();
      if (!chatDoc.exists) {
        // Premier message entre ces deux joueurs : devient une demande en attente
        isRequest = true;
        status = 'pending';
        requestSenderId = senderId;
        requestReceiverId = receiverId;
      } else {
        final data = chatDoc.data() ?? {};
        final existingStatus = data['status'] as String?;
        if (existingStatus == 'pending') {
          if (data['requestReceiverId'] == senderId) {
            // Le destinataire répond -> validation automatique de la discussion
            isRequest = false;
            status = 'accepted';
          } else {
            isRequest = true;
            status = 'pending';
            requestSenderId = data['requestSenderId'] ?? senderId;
            requestReceiverId = data['requestReceiverId'] ?? receiverId;
          }
        } else {
          isRequest = false;
          status = 'accepted';
        }
      }
    } catch (_) {}

    // Update the recent chat doc for the inbox view FIRST
    await _firestore.collection('chats').doc(chatRoomId).set({
      'users': [senderId, receiverId],
      'isGroup': false,
      'isRequest': isRequest,
      'status': status,
      if (requestSenderId != null) 'requestSenderId': requestSenderId,
      if (requestReceiverId != null) 'requestReceiverId': requestReceiverId,
      'lastMessage': lastMsg,
      'lastTimestamp': FieldValue.serverTimestamp(),
      'unreadBy': FieldValue.arrayUnion([receiverId]),
    }, SetOptions(merge: true));

    await _firestore
        .collection('chats')
        .doc(chatRoomId)
        .collection('messages')
        .add(message);
  }

  // Accepter une demande de message (Option A)
  Future<void> acceptMessageRequest(String currentUserId, String otherUserId) async {
    final String chatRoomId = _getChatRoomId(currentUserId, otherUserId);
    await _firestore.collection('chats').doc(chatRoomId).set({
      'status': 'accepted',
      'isRequest': false,
    }, SetOptions(merge: true));
  }

  // Refuser une demande de message (Option A)
  Future<void> rejectMessageRequest(String currentUserId, String otherUserId) async {
    final String chatRoomId = _getChatRoomId(currentUserId, otherUserId);
    try {
      await _firestore.collection('chats').doc(chatRoomId).delete();
    } catch (_) {}
  }

  // Send a message to a Club Group Chat
  Future<void> sendGroupMessage(String clubId, String senderId, String senderName, String text, String clubName, String? clubBannerUrl, {String? imageUrl, String? audioUrl, Map<String, dynamic>? poll, Map<String, dynamic>? replyTo}) async {
    final String chatRoomId = _getClubChatRoomId(clubId);
    
    final message = {
      'senderId': senderId,
      'senderName': senderName,
      'text': text,
      'timestamp': FieldValue.serverTimestamp(),
      if (imageUrl != null) 'imageUrl': imageUrl,
      if (audioUrl != null) 'audioUrl': audioUrl,
      if (poll != null) 'poll': poll,
      if (replyTo != null) 'replyTo': replyTo,
    };

    String lastMsg = text;
    if (imageUrl != null && text.isEmpty) lastMsg = "📷 Photo";
    if (audioUrl != null) lastMsg = "🎙️ Message vocal";
    if (poll != null) lastMsg = "📊 Sondage: ${poll['question']}";

    // Get current chat doc to find other members for unreadBy
    List<String> unreadMembers = [];
    try {
      final chatDoc = await _firestore.collection('chats').doc(chatRoomId).get();
      if (chatDoc.exists) {
        final existingUsers = List<String>.from(chatDoc.data()?['users'] ?? []);
        unreadMembers = existingUsers.where((u) => u != senderId).toList();
      }
    } catch (_) {}

    // Update the recent chat doc
    await _firestore.collection('chats').doc(chatRoomId).set({
      'isGroup': true,
      'groupName': clubName,
      'groupIcon': clubBannerUrl,
      'lastMessage': lastMsg,
      'lastTimestamp': FieldValue.serverTimestamp(),
      'users': FieldValue.arrayUnion([senderId]), // Ensure sender is in users array
      if (unreadMembers.isNotEmpty) 'unreadBy': FieldValue.arrayUnion(unreadMembers),
    }, SetOptions(merge: true));

    await _firestore
        .collection('chats')
        .doc(chatRoomId)
        .collection('messages')
        .add(message);
  }

  // Send a message to a Tournament Group Chat
  Future<void> sendTournamentMessage(
    String tournamentId,
    String senderId,
    String senderName,
    String text,
    String tournamentName, {
    String? imageUrl,
    String? videoUrl,
    Map<String, dynamic>? poll,
    Map<String, dynamic>? replyTo,
  }) async {
    final String chatRoomId = getTournamentChatRoomId(tournamentId);

    final message = {
      'senderId': senderId,
      'senderName': senderName,
      'text': text,
      'timestamp': FieldValue.serverTimestamp(),
      if (imageUrl != null) 'imageUrl': imageUrl,
      if (videoUrl != null) 'videoUrl': videoUrl,
      if (poll != null) 'poll': poll,
      if (replyTo != null) 'replyTo': replyTo,
    };

    String lastMsg = text;
    if (imageUrl != null && text.isEmpty) lastMsg = "📷 Photo";
    if (videoUrl != null && text.isEmpty) lastMsg = "🎥 Vidéo";
    if (poll != null) lastMsg = "📊 Sondage: ${poll['question']}";

    // Update the recent chat doc for tournament
    await _firestore.collection('chats').doc(chatRoomId).set({
      'isGroup': true,
      'isTournament': true,
      'tournamentId': tournamentId,
      'groupName': tournamentName,
      'lastMessage': lastMsg,
      'lastTimestamp': FieldValue.serverTimestamp(),
      'users': FieldValue.arrayUnion([senderId]),
    }, SetOptions(merge: true));

    await _firestore
        .collection('chats')
        .doc(chatRoomId)
        .collection('messages')
        .add(message);
  }

  // Get stream of tournament messages
  Stream<QuerySnapshot> getTournamentMessages(String tournamentId) {
    final String chatRoomId = getTournamentChatRoomId(tournamentId);
    return _firestore
        .collection('chats')
        .doc(chatRoomId)
        .collection('messages')
        .orderBy('timestamp', descending: false)
        .snapshots();
  }

  // Mark chat as read
  Future<void> markAsRead(String currentUserId, String otherUserId) async {
    final String chatRoomId = _getChatRoomId(currentUserId, otherUserId);
    try {
      await _firestore.collection('chats').doc(chatRoomId).update({
        'unreadBy': FieldValue.arrayRemove([currentUserId]),
      });
    } catch (_) {
      // Chat document does not exist yet — do not create a phantom doc before first message.
    }
  }

  // Get stream of unread chats count
  Stream<int> getUnreadCount(String userId) {
    return _firestore
        .collection('chats')
        .where('unreadBy', arrayContains: userId)
        .snapshots()
        .map((snapshot) => snapshot.docs.length);
  }

  // Get stream of messages
  Stream<QuerySnapshot> getMessages(String userId1, String userId2, {bool isGroup = false, String? clubId}) {
    final String chatRoomId = isGroup ? _getClubChatRoomId(clubId!) : _getChatRoomId(userId1, userId2);
    
    if (!isGroup) {
      markAsRead(userId1, userId2); // auto mark as read when entering conversation
    } else {
      markGroupAsRead(userId1, clubId!);
    }
    
    return _firestore
        .collection('chats')
        .doc(chatRoomId)
        .collection('messages')
        .orderBy('timestamp', descending: false)
        .snapshots();
  }
  
  // Get stream of recent chats for a user
  Stream<QuerySnapshot> getRecentChats(String userId) {
    return _firestore
        .collection('chats')
        .where('users', arrayContains: userId)
        .snapshots();
  }

  // Delete chat conversation (masquage non-destructif pour l'autre utilisateur)
  Future<void> deleteChat(String userId1, String userId2, {bool isGroup = false, String? clubId, String? tournamentId}) async {
    final String chatRoomId = tournamentId != null
        ? getTournamentChatRoomId(tournamentId)
        : (isGroup 
            ? _getClubChatRoomId(clubId!)
            : _getChatRoomId(userId1, userId2));
    
    try {
      final doc = await _firestore.collection('chats').doc(chatRoomId).get();
      if (!doc.exists) return;
      
      final data = doc.data() ?? {};
      final List<dynamic> users = List.from(data['users'] ?? []);
      users.remove(userId1);

      if (isGroup || tournamentId != null) {
        // Pour un club ou un tournoi, on retire l'utilisateur de la liste
        await _firestore.collection('chats').doc(chatRoomId).update({
          'users': FieldValue.arrayRemove([userId1]),
          'unreadBy': FieldValue.arrayRemove([userId1]),
        });
      } else {
        if (users.isEmpty) {
          // Si les deux utilisateurs ont supprimé la discussion, effacement du document
          await _firestore.collection('chats').doc(chatRoomId).delete();
        } else {
          // L'autre utilisateur conserve la discussion dans sa boîte de réception
          await _firestore.collection('chats').doc(chatRoomId).update({
            'users': FieldValue.arrayRemove([userId1]),
            'unreadBy': FieldValue.arrayRemove([userId1]),
          });
        }
      }
    } catch (_) {
      await _firestore.collection('chats').doc(chatRoomId).update({
        'users': FieldValue.arrayRemove([userId1]),
      }).catchError((_) {});
    }
  }

  // Join a Club Group Chat
  Future<void> joinClubChat(String userId, String clubId, String clubName, String? clubBannerUrl) async {
    final String chatRoomId = _getClubChatRoomId(clubId);
    await _firestore.collection('chats').doc(chatRoomId).set({
      'isGroup': true,
      'groupName': clubName,
      'groupIcon': clubBannerUrl,
      'users': FieldValue.arrayUnion([userId]),
    }, SetOptions(merge: true));
  }

  // Join a Tournament Group Chat
  Future<void> joinTournamentChat(String userId, String tournamentId, String tournamentName) async {
    final String chatRoomId = getTournamentChatRoomId(tournamentId);
    await _firestore.collection('chats').doc(chatRoomId).set({
      'isGroup': true,
      'isTournament': true,
      'tournamentId': tournamentId,
      'groupName': tournamentName,
      'users': FieldValue.arrayUnion([userId]),
    }, SetOptions(merge: true));
  }

  // Leave a Club Group Chat
  Future<void> leaveClubChat(String userId, String clubId) async {
    final String chatRoomId = _getClubChatRoomId(clubId);
    await _firestore.collection('chats').doc(chatRoomId).update({
      'users': FieldValue.arrayRemove([userId]),
      'unreadBy': FieldValue.arrayRemove([userId]),
    }).catchError((_) {});
  }

  // Mark group chat as read
  Future<void> markGroupAsRead(String userId, String clubId) async {
    final String chatRoomId = _getClubChatRoomId(clubId);
    await _firestore.collection('chats').doc(chatRoomId).set({
      'unreadBy': FieldValue.arrayRemove([userId]),
    }, SetOptions(merge: true));
  }

  // Supprimer un message individuel
  Future<void> deleteMessage(String chatRoomId, String messageId) async {
    await _firestore
        .collection('chats')
        .doc(chatRoomId)
        .collection('messages')
        .doc(messageId)
        .delete();
  }

  // Modifier un message individuel (style WhatsApp)
  Future<void> editMessage({
    required String chatRoomId,
    required String messageId,
    required String newText,
  }) async {
    final trimmed = newText.trim();
    if (trimmed.isEmpty) return;

    final msgRef = _firestore
        .collection('chats')
        .doc(chatRoomId)
        .collection('messages')
        .doc(messageId);

    await msgRef.update({
      'text': trimmed,
      'isEdited': true,
      'editedAt': FieldValue.serverTimestamp(),
    });

    // Mettre à jour lastMessage sur le salon si ce message était le plus récent
    try {
      final chatDocRef = _firestore.collection('chats').doc(chatRoomId);
      final latestSnap = await _firestore
          .collection('chats')
          .doc(chatRoomId)
          .collection('messages')
          .orderBy('timestamp', descending: true)
          .limit(1)
          .get();
      if (latestSnap.docs.isNotEmpty && latestSnap.docs.first.id == messageId) {
        await chatDocRef.update({'lastMessage': trimmed});
      }
    } catch (_) {}
  }

  // Ajouter ou retirer une réaction emoji sur un message (style WhatsApp)
  Future<void> toggleReaction({
    required String chatRoomId,
    required String messageId,
    required String userId,
    required String emoji,
  }) async {
    final msgRef = _firestore
        .collection('chats')
        .doc(chatRoomId)
        .collection('messages')
        .doc(messageId);

    final snap = await msgRef.get();
    if (!snap.exists) return;
    final data = snap.data() ?? {};
    final reactions = Map<String, dynamic>.from(data['reactions'] ?? {});
    final List<dynamic> usersForEmoji = List<dynamic>.from(reactions[emoji] ?? []);

    if (usersForEmoji.contains(userId)) {
      usersForEmoji.remove(userId);
      if (usersForEmoji.isEmpty) {
        reactions.remove(emoji);
      } else {
        reactions[emoji] = usersForEmoji;
      }
    } else {
      // 1 réaction active par utilisateur par message
      reactions.forEach((k, v) {
        if (v is List) {
          v.remove(userId);
        }
      });
      reactions.removeWhere((k, v) => (v is List) && v.isEmpty);
      usersForEmoji.add(userId);
      reactions[emoji] = usersForEmoji;
    }

    await msgRef.update({'reactions': reactions});
  }
}
