import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import '../../providers/app_state.dart';
import '../../services/chat_service.dart';
import '../../theme/colors.dart';
import '../../models/user.dart';
import '../../models/club.dart';
import '../../widgets/club_invite_dialog.dart';
import 'package:flutter/cupertino.dart';
import '../public_profile_screen.dart';
import '../login_screen.dart';
import '../../widgets/feature_discovery_bubble.dart';
import '../../widgets/chat_enhancements.dart';
import '../../utils/l10n_helper.dart';

class GroupChatDetailScreen extends StatefulWidget {
  final String clubId;
  final String clubName;
  final String? clubBannerUrl;

  const GroupChatDetailScreen({
    super.key, 
    required this.clubId,
    required this.clubName,
    this.clubBannerUrl,
  });

  @override
  State<GroupChatDetailScreen> createState() => _GroupChatDetailScreenState();
}

class _GroupChatDetailScreenState extends State<GroupChatDetailScreen> {
  final TextEditingController _controller = TextEditingController();
  final ChatService _chatService = ChatService();
  bool _isSending = false;
  late final AudioRecorder _audioRecorder;
  bool _isRecording = false;
  Map<String, dynamic>? _replyingTo;
  String? _editingMessageId;
  String? _editingOriginalText;
  Stream<QuerySnapshot>? _groupMessagesStream;
  String? _groupMessagesStreamKey;

  Stream<QuerySnapshot> _getGroupMessagesStream(String userId) {
    final key = '$userId:${widget.clubId}';
    if (_groupMessagesStream == null || _groupMessagesStreamKey != key) {
      _groupMessagesStreamKey = key;
      _groupMessagesStream = _chatService.getMessages(
        userId,
        '',
        isGroup: true,
        clubId: widget.clubId,
      );
    }
    return _groupMessagesStream!;
  }

  /// The canonical chat room ID in `chats` collection (e.g. `club_marseille`, `club_a906f38d5e10`)
  String get _chatRoomId => _chatService.getClubChatRoomId(widget.clubId);

  /// The raw club ID without `club_` prefix (e.g. `marseille`, `a906f38d5e10`)
  String get _rawClubId => widget.clubId.startsWith('club_') ? widget.clubId.substring(5) : widget.clubId;

  /// Candidate IDs for queries in `clubs` and `users` (handles both prefixed and unprefixed formats)
  List<String> get _clubCandidateIds => {_chatRoomId, widget.clubId, _rawClubId}.toList();

  bool get _isMontmeyran => _chatRoomId == 'club_6cf0dd19a384' || _rawClubId == '6cf0dd19a384';

  @override
  void initState() {
    super.initState();
    _audioRecorder = AudioRecorder();
  }

  @override
  void dispose() {
    _controller.dispose();
    _audioRecorder.dispose();
    super.dispose();
  }

  void _sendMessage(UserModel currentUser) async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;

    if (_editingMessageId != null) {
      final msgId = _editingMessageId!;
      setState(() {
        _isSending = true;
        _editingMessageId = null;
        _editingOriginalText = null;
      });
      _controller.clear();

      try {
        await _chatService.editMessage(
          chatRoomId: _chatRoomId,
          messageId: msgId,
          newText: text,
        );
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Erreur lors de la modification.")));
        }
      } finally {
        if (mounted) setState(() => _isSending = false);
      }
      return;
    }

    final reply = _replyingTo;
    setState(() {
      _isSending = true;
      _replyingTo = null;
    });
    try {
      await _chatService.sendGroupMessage(
        widget.clubId, 
        currentUser.id,
        currentUser.displayName, 
        text,
        widget.clubName,
        widget.clubBannerUrl,
        replyTo: reply,
      );
      _controller.clear();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Erreur lors de l'envoi.")));
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Future<void> _pickAndSendImage(UserModel currentUser) async {
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1200,
      maxHeight: 1200,
      imageQuality: 75,
    );
    if (pickedFile == null) return;

    if (!mounted) return;
    setState(() => _isSending = true);
    try {
      final ext = pickedFile.name.split('.').last;
      final fileName = '${const Uuid().v4()}.$ext';
      final ref = FirebaseStorage.instance.ref().child('chats/${widget.clubId}/$fileName');
      
      if (kIsWeb) {
        final bytes = await pickedFile.readAsBytes();
        await ref.putData(bytes, SettableMetadata(contentType: 'image/$ext'));
      } else {
        await ref.putFile(File(pickedFile.path));
      }
      final downloadUrl = await ref.getDownloadURL();

      await _chatService.sendGroupMessage(
        widget.clubId, 
        currentUser.id,
        currentUser.displayName, 
        "",
        widget.clubName,
        widget.clubBannerUrl,
        imageUrl: downloadUrl,
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Erreur d'envoi de l'image.")));
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  void _openUserProfile(String userId, {String? displayName, String? photoUrl}) {
    PublicProfileScreen.open(
      context,
      userId: userId,
      displayName: displayName,
      photoUrl: photoUrl,
    );
  }

  void _showClubMembersBottomSheet(BuildContext context, UserModel currentUser) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.8,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          builder: (sheetCtx, scrollController) {
            return Container(
              decoration: const BoxDecoration(
                color: Color(0xFF131D2E),
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: FirebaseFirestore.instance.collection('chats').doc(_chatRoomId).snapshots(),
                builder: (context, chatSnap) {
                  final chatData = chatSnap.data?.data();
                  final rawMembers = <String>{};
                  if (chatData != null && chatData['users'] is List) {
                    rawMembers.addAll(List<String>.from(chatData['users']));
                  }

                  return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                    stream: FirebaseFirestore.instance.collection('clubs').doc(_chatRoomId).snapshots(),
                    builder: (context, clubSnap) {
                      final clubData = clubSnap.data?.data() ?? {};
                      final adminId = clubData['adminId']?.toString();
                      final presidentEmails = List<String>.from(clubData['presidentEmails'] ?? []);
                      
                      if (clubData['membersIds'] is List) {
                        rawMembers.addAll(List<String>.from(clubData['membersIds']));
                      }
                      if (clubData['memberIds'] is List) {
                        rawMembers.addAll(List<String>.from(clubData['memberIds']));
                      }
                      if (adminId != null && adminId.isNotEmpty && adminId != 'admin_user_id') {
                        rawMembers.add(adminId);
                      }

                      return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                        stream: FirebaseFirestore.instance.collection('users').where('clubId', whereIn: _clubCandidateIds).snapshots(),
                        builder: (context, usersByClubSnap) {
                          if (usersByClubSnap.hasData) {
                            for (final doc in usersByClubSnap.data!.docs) {
                              rawMembers.add(doc.id);
                            }
                          }
                          // Condition stricte : Maria Carolina ne doit jamais figurer dans le club de Montmeyran
                          if (_isMontmeyran) {
                            rawMembers.remove('QTm5SkYm9CXpGzCZ4lcirhZm6lh2');
                          }
                          final memberIdsList = rawMembers.toList();

                          return Column(
                            children: [
                              Center(
                                child: Container(
                                  margin: const EdgeInsets.only(top: 12, bottom: 8),
                                  width: 44,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: Colors.white24,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 52,
                                      height: 52,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(color: AppColors.gold, width: 2),
                                      ),
                                      child: ClipOval(
                                        child: (widget.clubBannerUrl != null && widget.clubBannerUrl!.trim().isNotEmpty && widget.clubBannerUrl!.startsWith('http'))
                                            ? Image.network(widget.clubBannerUrl!.trim(), fit: BoxFit.cover, errorBuilder: (_, __, ___) => Image.asset(_getClubPhotoAsset(widget.clubName), fit: BoxFit.cover))
                                            : Image.asset(_getClubPhotoAsset(widget.clubName), fit: BoxFit.cover),
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            widget.clubName,
                                            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            "${memberIdsList.length} membre${memberIdsList.length > 1 ? 's' : ''} dans le salon",
                                            style: const TextStyle(color: AppColors.gold, fontSize: 13, fontWeight: FontWeight.w600),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.close, color: Colors.white70),
                                      onPressed: () => Navigator.pop(ctx),
                                    ),
                                  ],
                                ),
                              ),
                              const Divider(color: Colors.white12, height: 1),
                              InkWell(
                                onTap: () {
                                  Navigator.pop(ctx);
                                  showClubInviteDialog(
                                    context,
                                    clubId: widget.clubId,
                                    clubName: widget.clubName,
                                    bannerUrl: widget.clubBannerUrl,
                                  );
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 44,
                                        height: 44,
                                        decoration: BoxDecoration(
                                          color: AppColors.coral.withValues(alpha: 0.2),
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(Icons.person_add_alt_1_rounded, color: AppColors.coral, size: 22),
                                      ),
                                      const SizedBox(width: 14),
                                      const Text(
                                        "Inviter des membres dans le club",
                                        style: TextStyle(color: AppColors.coral, fontSize: 15, fontWeight: FontWeight.bold),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const Divider(color: Colors.white12, height: 1),
                              Expanded(
                                child: memberIdsList.isEmpty
                                    ? const Center(
                                        child: Text("Aucun membre trouvé dans ce salon", style: TextStyle(color: Colors.white54)),
                                      )
                                    : ListView.separated(
                                        controller: scrollController,
                                        padding: const EdgeInsets.symmetric(vertical: 8),
                                        itemCount: memberIdsList.length,
                                        separatorBuilder: (_, __) => const Divider(color: Colors.white10, height: 1, indent: 76),
                                        itemBuilder: (context, index) {
                                          final memberId = memberIdsList[index];
                                          return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                                            future: FirebaseFirestore.instance.collection('users').doc(memberId).get(),
                                            builder: (context, userSnap) {
                                              final userData = userSnap.data?.data();
                                              final name = userData?['displayName']?.toString() ?? userData?['name']?.toString() ?? "Joueur";
                                              final photo = userData?['photoUrl']?.toString();
                                              final isMe = memberId == currentUser.id;
                                              final isPresident = (adminId != null && adminId == memberId) ||
                                                  (userData?['email'] != null && presidentEmails.contains(userData!['email']));
                                              final isJat = userData?['isReferee'] == true || userData?['role'] == 'JAT';
                                              final ranking = userData?['ranking']?.toString();

                                              return ListTile(
                                                contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                                                leading: CircleAvatar(
                                                  radius: 22,
                                                  backgroundColor: AppColors.coral,
                                                  backgroundImage: (photo != null && photo.trim().isNotEmpty) ? NetworkImage(photo) : null,
                                                  child: (photo == null || photo.trim().isEmpty)
                                                      ? Text(
                                                          name.isNotEmpty ? name[0].toUpperCase() : "?",
                                                          style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                                                        )
                                                      : null,
                                                ),
                                                title: Row(
                                                  children: [
                                                    Flexible(
                                                      child: Text(
                                                        isMe ? "$name (Vous)" : name,
                                                        style: TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 15,
                                                          fontWeight: isMe ? FontWeight.bold : FontWeight.w600,
                                                        ),
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                    ),
                                                    if (isPresident) ...[
                                                      const SizedBox(width: 6),
                                                      Container(
                                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                        decoration: BoxDecoration(
                                                          color: AppColors.gold.withValues(alpha: 0.2),
                                                          borderRadius: BorderRadius.circular(6),
                                                          border: Border.all(color: AppColors.gold, width: 0.8),
                                                        ),
                                                        child: const Text("👑 Président", style: TextStyle(color: AppColors.gold, fontSize: 10, fontWeight: FontWeight.bold)),
                                                      ),
                                                    ] else if (isJat) ...[
                                                      const SizedBox(width: 6),
                                                      Container(
                                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                        decoration: BoxDecoration(
                                                          color: Colors.blueAccent.withValues(alpha: 0.2),
                                                          borderRadius: BorderRadius.circular(6),
                                                          border: Border.all(color: Colors.blueAccent, width: 0.8),
                                                        ),
                                                        child: const Text("🎾 JAT", style: TextStyle(color: Colors.blueAccent, fontSize: 10, fontWeight: FontWeight.bold)),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                                subtitle: Text(
                                                  (ranking != null && ranking.isNotEmpty && ranking != 'NC')
                                                      ? "Classement FFT #$ranking"
                                                      : (userData?['location']?.toString() ?? "Membre du club"),
                                                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                                                ),
                                                trailing: const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white30, size: 14),
                                                onTap: () {
                                                  Navigator.pop(ctx);
                                                  _openUserProfile(memberId, displayName: name, photoUrl: photo);
                                                },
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
                },
              ),
            );
          },
        );
      },
    );
  }

  String _getClubPhotoAsset(String name) => ClubModel.getClubPhotoAsset(name);

  void _confirmDeleteChat(BuildContext context, UserModel currentUser) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16253B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.delete_outline, color: AppColors.coral),
            SizedBox(width: 8),
            Text("Supprimer la discussion", style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Text(
          "Voulez-vous retirer le chat de '${widget.clubName}' de votre boîte de réception ?",
          style: const TextStyle(color: Colors.white70, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Annuler", style: TextStyle(color: Colors.white60)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () async {
              final nav = Navigator.of(context);
              final messenger = ScaffoldMessenger.of(context);
              Navigator.pop(ctx);
              await _chatService.deleteChat(currentUser.id, '', isGroup: true, clubId: widget.clubId);
              if (mounted) {
                nav.pop();
                messenger.showSnackBar(
                  SnackBar(
                    content: Text("Chat '${widget.clubName}' retiré de vos messages."),
                    backgroundColor: const Color(0xFF16253B),
                  ),
                );
              }
            },
            child: const Text("Supprimer", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = context.watch<AppState>().currentUser;
    if (currentUser == null) {
      return Scaffold(
        backgroundColor: const Color(0xFF0F141E),
        appBar: AppBar(
          backgroundColor: AppColors.primary,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white, size: 20),
            onPressed: () => Navigator.pop(context),
          ),
          title: Text(widget.clubName, style: const TextStyle(color: Colors.white, fontSize: 16)),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(CupertinoIcons.person_3_fill, size: 48, color: AppColors.gold),
                const SizedBox(height: 16),
                const Text("Connexion requise", style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                const Text("Connectez-vous pour rejoindre le chat de ce club.", style: TextStyle(color: Colors.white70, fontSize: 14), textAlign: TextAlign.center),
                const SizedBox(height: 20),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.coral, foregroundColor: Colors.white),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LoginScreen())),
                  child: const Text("Se connecter"),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final photoAsset = _getClubPhotoAsset(widget.clubName);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        elevation: 0,
        title: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _showClubMembersBottomSheet(context, currentUser),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [Color(0xFFE8604C), Color(0xFFF4A535)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.8), width: 1.5),
                  ),
                  child: ClipOval(
                    child: (widget.clubBannerUrl != null && widget.clubBannerUrl!.trim().isNotEmpty && widget.clubBannerUrl!.startsWith('http'))
                        ? Image.network(
                            widget.clubBannerUrl!.trim(),
                            width: 40,
                            height: 40,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Image.asset(
                              photoAsset,
                              width: 40,
                              height: 40,
                              fit: BoxFit.cover,
                              cacheWidth: 100,
                              errorBuilder: (_, __, ___) => const Center(
                                child: Icon(Icons.sports_tennis, color: Colors.white, size: 20),
                              ),
                            ),
                          )
                        : Image.asset(
                            photoAsset,
                            width: 40,
                            height: 40,
                            fit: BoxFit.cover,
                            cacheWidth: 100,
                            errorBuilder: (_, __, ___) => const Center(
                              child: Icon(Icons.sports_tennis, color: Colors.white, size: 20),
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              widget.clubName,
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white70, size: 18),
                        ],
                      ),
                      StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                        stream: FirebaseFirestore.instance.collection('chats').doc(_chatRoomId).snapshots(),
                        builder: (context, chatSnap) {
                          final chatUsers = List<String>.from(chatSnap.data?.data()?['users'] ?? []);
                          return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                            stream: FirebaseFirestore.instance.collection('clubs').doc(_chatRoomId).snapshots(),
                            builder: (context, clubSnap) {
                              final clubData = clubSnap.data?.data();
                              final clubMembers = List<String>.from(clubData?['memberIds'] ?? clubData?['membersIds'] ?? []);
                              final allMembers = {...chatUsers, ...clubMembers};
                              if (_isMontmeyran) {
                                allMembers.remove('QTm5SkYm9CXpGzCZ4lcirhZm6lh2');
                              }
                              final count = allMembers.length;
                              return Text(
                                count > 0 ? "$count membres · voir les infos" : "Chat du club · voir les membres",
                                style: const TextStyle(fontSize: 11, color: AppColors.gold, fontWeight: FontWeight.w500),
                                overflow: TextOverflow.ellipsis,
                              );
                            },
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.people_alt_rounded, color: AppColors.gold),
            tooltip: "Membres du salon",
            onPressed: () => _showClubMembersBottomSheet(context, currentUser),
          ),
          IconButton(
            icon: const Icon(Icons.group_add_rounded, color: Colors.white),
            tooltip: "Inviter des joueurs",
            onPressed: () => showClubInviteDialog(
              context,
              clubId: widget.clubId,
              clubName: widget.clubName,
              bannerUrl: widget.clubBannerUrl,
            ),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.white),
            color: const Color(0xFF16253B),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            onSelected: (value) {
              if (value == 'members') {
                _showClubMembersBottomSheet(context, currentUser);
              } else if (value == 'invite') {
                showClubInviteDialog(
                  context,
                  clubId: widget.clubId,
                  clubName: widget.clubName,
                  bannerUrl: widget.clubBannerUrl,
                );
              } else if (value == 'delete') {
                _confirmDeleteChat(context, currentUser);
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'members',
                child: Row(
                  children: [
                    Icon(Icons.people_alt_rounded, color: AppColors.gold, size: 20),
                    SizedBox(width: 10),
                    Text("Membres du salon", style: TextStyle(color: Colors.white, fontSize: 14)),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'invite',
                child: Row(
                  children: [
                    Icon(Icons.group_add_rounded, color: AppColors.gold, size: 20),
                    SizedBox(width: 10),
                    Text("Inviter des joueurs", style: TextStyle(color: Colors.white, fontSize: 14)),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'delete',
                child: Row(
                  children: [
                    Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 20),
                    SizedBox(width: 10),
                    Text("Supprimer la discussion", style: TextStyle(color: Colors.redAccent, fontSize: 14)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          FeatureDiscoveryBubble(
            featureKey: 'club_tavern_tip',
            title: AppL10n.tr(
              context,
              fr: "La Taverne de votre Club 🍻",
              en: "Your Club Lounge 💬",
              pt: "A Taverna do seu Clube 🍻",
              es: "El Salón de tu Club 💬",
              it: "La Taverna del tuo Club 💬",
            ),
            message: AppL10n.tr(
              context,
              fr: "Échangez avec tous les membres du club, lancez des sondages (icône sondage en bas) et suivez les annonces officielles épinglées !",
              en: "Chat with all club members, run quick polls (poll icon below), and follow pinned official announcements!",
              pt: "Converse com todos os membros do clube, crie enquetes rápidas e acompanhe os comunicados oficiais fixados !",
              es: "¡Habla con todos los miembros del club, crea encuestas y sigue los anuncios oficiales fijados!",
              it: "Chatta con tutti i membri del club, crea sondaggi e segui gli annunci ufficiali in evidenza!",
            ),
            icon: Icons.forum_rounded,
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          ),

          // Bandeau Annonce Épinglée par le Président
          _buildPinnedAnnouncementBanner(currentUser),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: _getGroupMessagesStream(currentUser.id),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator(color: AppColors.coral));
                }
                
                final rawMessages = snapshot.data?.docs.reversed.toList() ?? [];
                final blockedIds = context.watch<AppState>().currentUser?.blockedUserIds ?? [];
                final messages = rawMessages.where((doc) {
                  final d = doc.data() as Map<String, dynamic>;
                  return !blockedIds.contains(d['senderId']);
                }).toList();
                
                if (messages.isEmpty) {
                  return const Center(child: Text("Bienvenue dans le Chat interne du club !\nSoyez le premier à envoyer un message.", textAlign: TextAlign.center, style: TextStyle(color: AppColors.textMuted, height: 1.5)));
                }

                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(16),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final data = messages[index].data() as Map<String, dynamic>;
                    final messageId = messages[index].id;
                    final isMe = data['senderId'] == currentUser.id;
                    final senderName = data['senderName'] ?? "Joueur Inconnu";
                    
                    return _buildMessageBubble(data, messageId, isMe, senderName, currentUser.id);
                  },
                );
              },
            ),
          ),
          _buildMessageInput(currentUser),
        ],
      ),
    );
  }

  Widget _buildPinnedAnnouncementBanner(UserModel currentUser) {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('chats').doc(_chatRoomId).snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData || !snapshot.data!.exists) return const SizedBox.shrink();
        final chatData = snapshot.data!.data() as Map<String, dynamic>?;
        if (chatData == null) return const SizedBox.shrink();
        
        final pinned = chatData['pinnedAnnouncement'] as Map<String, dynamic>?;
        if (pinned == null || pinned['isPinned'] != true) return const SizedBox.shrink();

        final title = pinned['title'] as String? ?? "Annonce";
        final content = pinned['content'] as String? ?? "";
        final authorName = pinned['authorName'] as String? ?? "Président";

        return Container(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                const Color(0xFFF4A535).withValues(alpha: 0.22),
                const Color(0xFFE8604C).withValues(alpha: 0.18),
              ],
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.gold.withValues(alpha: 0.5), width: 1.2),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: AppColors.gold.withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.push_pin_rounded, color: AppColors.gold, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    showDialog(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        backgroundColor: const Color(0xFF1E293B),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                        title: Row(
                          children: [
                            const Icon(Icons.campaign_rounded, color: AppColors.gold),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                title,
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
                              ),
                            ),
                          ],
                        ),
                        content: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(content, style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.4)),
                            const SizedBox(height: 14),
                            Text("Publié par $authorName", style: const TextStyle(color: Colors.white54, fontSize: 12, fontStyle: FontStyle.italic)),
                          ],
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text("Fermer", style: TextStyle(color: AppColors.gold, fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                    );
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            title,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        content,
                        style: const TextStyle(color: Colors.white70, fontSize: 11),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
              // Bouton Désépingler
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                icon: const Icon(Icons.close_rounded, color: Colors.white54, size: 18),
                tooltip: "Désépingler",
                onPressed: () async {
                  await FirebaseFirestore.instance.collection('chats').doc(_chatRoomId).set({
                    'pinnedAnnouncement': {
                      'isPinned': false,
                    }
                  }, SetOptions(merge: true));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text("Annonce désépinglée")),
                    );
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }


  Widget _buildMessageBubble(Map<String, dynamic> data, String messageId, bool isMe, String senderName, String currentUserId) {
    final text = data['text'] ?? '';
    final imageUrl = data['imageUrl']?.toString();
    final poll = data['poll'] is Map ? (data['poll'] as Map).cast<String, dynamic>() : null;
    final dynamic rawTs = data['timestamp'];
    final DateTime? tsDate = rawTs is Timestamp
        ? rawTs.toDate()
        : (rawTs is String ? DateTime.tryParse(rawTs) : null);
    final timeStr = tsDate != null ? DateFormat('HH:mm').format(tsDate) : '';

    if (poll != null) {
      return Align(
        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12, left: 16, right: 16),
          child: Column(
            crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              if (!isMe)
                GestureDetector(
                  onTap: () => _openUserProfile(data['senderId'] ?? '', displayName: senderName),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 4.0, bottom: 4.0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircleAvatar(
                          radius: 11,
                          backgroundColor: AppColors.coral,
                          child: Text(
                            senderName.isNotEmpty ? senderName[0].toUpperCase() : '?',
                            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(senderName, style: const TextStyle(color: AppColors.gold, fontSize: 12, fontWeight: FontWeight.bold)),
                        const SizedBox(width: 4),
                        const Icon(Icons.info_outline_rounded, color: AppColors.gold, size: 12),
                      ],
                    ),
                  ),
                ),
              _buildPollWidget(poll, messageId, currentUserId, isMe, timeStr),
            ],
          ),
        ),
      );
    }

    final replyTo = data['replyTo'] as Map<String, dynamic>?;
    final reactions = data['reactions'] as Map<String, dynamic>?;
    final chatRoomId = _chatRoomId;

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8, left: 16, right: 16),
        child: Column(
          crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            if (!isMe)
              GestureDetector(
                onTap: () => _openUserProfile(data['senderId'] ?? '', displayName: senderName),
                child: Padding(
                  padding: const EdgeInsets.only(left: 4.0, bottom: 4.0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 11,
                        backgroundColor: AppColors.coral,
                        child: Text(
                          senderName.isNotEmpty ? senderName[0].toUpperCase() : '?',
                          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(senderName, style: const TextStyle(color: AppColors.gold, fontSize: 12, fontWeight: FontWeight.bold)),
                      const SizedBox(width: 4),
                      const Icon(Icons.info_outline_rounded, color: AppColors.gold, size: 12),
                    ],
                  ),
                ),
              ),
            GestureDetector(
              onLongPress: () {
                ChatMessageActionsModal.show(
                  context,
                  text: text,
                  senderName: isMe ? 'Vous' : senderName,
                  isMe: isMe,
                  onReactionSelected: (emoji) {
                    _chatService.toggleReaction(
                      chatRoomId: chatRoomId,
                      messageId: messageId,
                      userId: currentUserId,
                      emoji: emoji,
                    );
                  },
                  onReply: () {
                    setState(() {
                      _replyingTo = {
                        'id': messageId,
                        'senderName': isMe ? 'Vous' : senderName,
                        'text': text,
                      };
                    });
                  },
                  onEdit: () {
                    setState(() {
                      _editingMessageId = messageId;
                      _editingOriginalText = text;
                      _replyingTo = null;
                      _controller.text = text;
                      _controller.selection = TextSelection.fromPosition(
                        TextPosition(offset: _controller.text.length),
                      );
                    });
                  },
                  onDelete: () {
                    _chatService.deleteMessage(chatRoomId, messageId);
                  },
                );
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: isMe ? AppColors.coral : AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(16).copyWith(
                    bottomLeft: isMe ? const Radius.circular(16) : const Radius.circular(0),
                    bottomRight: isMe ? const Radius.circular(0) : const Radius.circular(16),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (replyTo != null)
                      QuotedMessagePreview(
                        replyTo: replyTo,
                        isMe: isMe,
                      ),
                    if (imageUrl != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8.0),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.network(imageUrl, width: 200, fit: BoxFit.cover),
                        ),
                      ),
                    if (data['audioUrl'] != null)
                      _buildAudioWidget(data['audioUrl'] as String, isMe),
                    if (text.isNotEmpty)
                      Text(text, style: TextStyle(color: isMe ? Colors.white : AppColors.textMain, fontSize: 15)),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (data['isEdited'] == true) ...[
                          Text(
                            "modifié • ",
                            style: TextStyle(
                              color: isMe ? Colors.white60 : AppColors.textMuted,
                              fontSize: 10,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ],
                        Text(timeStr, style: TextStyle(color: isMe ? Colors.white70 : AppColors.textMuted, fontSize: 10)),
                        if (isMe) ...[
                          const SizedBox(width: 4),
                          const Icon(Icons.done_all_rounded, size: 12, color: Colors.white70),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
            ChatReactionsRow(
              reactions: reactions,
              currentUserId: currentUserId,
              isMe: isMe,
              onReactionTapped: (emoji) {
                _chatService.toggleReaction(
                  chatRoomId: chatRoomId,
                  messageId: messageId,
                  userId: currentUserId,
                  emoji: emoji,
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageInput(UserModel currentUser) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_editingMessageId != null)
          ActiveEditBanner(
            originalText: _editingOriginalText ?? '',
            onCancel: () => setState(() {
              _editingMessageId = null;
              _editingOriginalText = null;
              _controller.clear();
            }),
          ),
        if (_replyingTo != null)
          ActiveReplyBanner(
            replyTo: _replyingTo!,
            onCancel: () => setState(() => _replyingTo = null),
          ),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.background,
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 10, offset: const Offset(0, -2))
            ],
          ),
      child: SafeArea(
        child: Row(
          children: [
            if (_isRecording)
              const Expanded(child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 16.0),
                child: Text("🎙️ Enregistrement en cours...", style: TextStyle(color: AppColors.coral, fontWeight: FontWeight.bold)),
              ))
            else ...[
              IconButton(
                icon: const Icon(Icons.add_photo_alternate, color: AppColors.primary),
                onPressed: _isSending ? null : () => _pickAndSendImage(currentUser),
              ),
              IconButton(
                icon: const Icon(Icons.poll, color: AppColors.primary),
                onPressed: _isSending ? null : () => _showPollDialog(currentUser),
              ),
              Expanded(
                child: Container(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: TextField(
                  controller: _controller,
                  style: const TextStyle(color: AppColors.textMain),
                  decoration: const InputDecoration(
                    hintText: "Écrire dans le groupe...",
                    hintStyle: TextStyle(color: AppColors.textMuted),
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  ),
                ),
              ),
            ),
            ],
            const SizedBox(width: 12),
            GestureDetector(
              onLongPress: _isSending ? null : () => _startRecording(),
              onLongPressEnd: _isSending ? null : (details) => _stopRecordingAndSend(currentUser),
              onTap: _isSending || _isRecording ? null : () => _sendMessage(currentUser),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _isRecording ? Colors.red : AppColors.coral,
                  shape: BoxShape.circle,
                ),
                child: _isSending 
                    ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : Icon(_isRecording ? Icons.mic : Icons.send, color: Colors.white, size: 24),
              ),
            ),
          ],
        ),
      ),
    ),
  ],
);
}

  Widget _buildPollWidget(Map<String, dynamic> poll, String messageId, String currentUserId, bool isMe, String timeStr) {
    final question = poll['question'] as String;
    final options = List<String>.from(poll['options'] ?? []);
    final votes = Map<String, dynamic>.from(poll['votes'] ?? {});

    // Compter les votes
    final optionCounts = List<int>.filled(options.length, 0);
    int totalVotes = 0;
    votes.forEach((userId, optionIndex) {
      final idx = optionIndex is int ? optionIndex : int.tryParse(optionIndex.toString()) ?? -1;
      if (idx >= 0 && idx < options.length) {
        optionCounts[idx]++;
        totalVotes++;
      }
    });

    final hasVoted = votes.containsKey(currentUserId);
    final myVoteRaw = hasVoted ? votes[currentUserId] : -1;
    final myVote = myVoteRaw is int ? myVoteRaw : int.tryParse(myVoteRaw.toString()) ?? -1;

    return Container(
      width: 280,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16).copyWith(
          bottomLeft: isMe ? const Radius.circular(16) : const Radius.circular(0),
          bottomRight: isMe ? const Radius.circular(0) : const Radius.circular(16),
        ),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.15), blurRadius: 10, offset: const Offset(0, 3)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // En-tête vert foncé authentique style WhatsApp (#008069 / #075E54)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: const BoxDecoration(
              color: Color(0xFFE6F5F2),
              borderRadius: BorderRadius.only(topLeft: Radius.circular(16), topRight: Radius.circular(16)),
            ),
            child: Row(
              children: [
                const Icon(Icons.poll_rounded, color: Color(0xFF008069), size: 20),
                const SizedBox(width: 8),
                const Text(
                  "SONDAGE",
                  style: TextStyle(
                    color: Color(0xFF008069),
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                    letterSpacing: 1.2,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF008069).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    "$totalVotes vote${totalVotes > 1 ? 's' : ''}",
                    style: const TextStyle(color: Color(0xFF008069), fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
                if (isMe || Provider.of<AppState>(context, listen: false).currentUser?.isAdmin == true) ...[
                  const SizedBox(width: 4),
                  PopupMenuButton<String>(
                    padding: EdgeInsets.zero,
                    icon: const Icon(Icons.more_vert_rounded, color: Color(0xFF008069), size: 20),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    onSelected: (action) {
                      if (action == 'edit') {
                        _showEditPollDialog(messageId, poll);
                      } else if (action == 'delete') {
                        _confirmDeletePoll(messageId);
                      }
                    },
                    itemBuilder: (ctx) => [
                      const PopupMenuItem(
                        value: 'edit',
                        child: Row(
                          children: [
                            Icon(Icons.edit_rounded, color: Color(0xFF008069), size: 18),
                            SizedBox(width: 10),
                            Text("Modifier le sondage", style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 18),
                            SizedBox(width: 10),
                            Text("Supprimer le sondage", style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w600, fontSize: 13)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          // Question du sondage
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Text(
              question,
              style: const TextStyle(
                color: Color(0xFF1E293B),
                fontWeight: FontWeight.bold,
                fontSize: 16,
                height: 1.3,
              ),
            ),
          ),
          // Options de vote
          ...List.generate(options.length, (index) {
            final count = optionCounts[index];
            final percent = totalVotes > 0 ? count / totalVotes : 0.0;
            final isMyVote = myVote == index;
            final percentLabel = "${(percent * 100).round()}%";

            return InkWell(
              onTap: () => _votePoll(messageId, index, currentUserId),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        // Indicateur de vote (Cercle vert foncé avec check si coché)
                        Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isMyVote ? const Color(0xFF008069) : Colors.transparent,
                            border: Border.all(
                              color: isMyVote ? const Color(0xFF008069) : const Color(0xFFCBD5E1),
                              width: 2,
                            ),
                          ),
                          child: isMyVote
                              ? const Icon(Icons.check, size: 14, color: Colors.white)
                              : null,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            options[index],
                            style: TextStyle(
                              color: isMyVote ? const Color(0xFF0F172A) : const Color(0xFF334155),
                              fontWeight: isMyVote ? FontWeight.bold : FontWeight.w500,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (hasVoted)
                          Text(
                            percentLabel,
                            style: TextStyle(
                              color: isMyVote ? const Color(0xFF008069) : const Color(0xFF64748B),
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    // Barre de progression
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: hasVoted ? percent : 0.0,
                        backgroundColor: const Color(0xFFF1F5F9),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          isMyVote ? const Color(0xFF008069) : const Color(0xFF94A3B8),
                        ),
                        minHeight: 6,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
          // Bas de carte (Action + Heure)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  hasVoted ? "Appuyez pour changer" : "Appuyez pour voter",
                  style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11, fontStyle: FontStyle.italic),
                ),
                if (timeStr.isNotEmpty)
                  Text(
                    timeStr,
                    style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _votePoll(String messageId, int optionIndex, String currentUserId) async {
    final chatRoomId = _chatRoomId;
    final msgRef = FirebaseFirestore.instance.collection('chats').doc(chatRoomId).collection('messages').doc(messageId);
    
    await msgRef.set({
      'poll': {
        'votes': {
          currentUserId: optionIndex
        }
      }
    }, SetOptions(merge: true));
  }

  void _showPollDialog(UserModel currentUser) {
    final TextEditingController questionCtrl = TextEditingController();
    final List<TextEditingController> optionsCtrls = [TextEditingController(), TextEditingController()];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom + 16,
                left: 20,
                right: 20,
                top: 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Barre grise pour fermer
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFFCBD5E1),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    // Titre Modal
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE6F5F2),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.poll_rounded, color: Color(0xFF008069), size: 22),
                        ),
                        const SizedBox(width: 12),
                        const Text(
                          "Nouveau Sondage",
                          style: TextStyle(
                            color: Color(0xFF0F172A),
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    // Champ Question
                    const Text(
                      "Question",
                      style: TextStyle(color: Color(0xFF334155), fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: questionCtrl,
                      style: const TextStyle(color: Color(0xFF0F172A), fontSize: 15),
                      decoration: InputDecoration(
                        hintText: "Posez votre question...",
                        hintStyle: const TextStyle(color: Color(0xFF94A3B8)),
                        filled: true,
                        fillColor: const Color(0xFFF8FAFC),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: Color(0xFF008069), width: 1.5),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    // Options
                    const Text(
                      "Options",
                      style: TextStyle(color: Color(0xFF334155), fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    ...List.generate(optionsCtrls.length, (index) => Padding(
                      padding: const EdgeInsets.only(bottom: 10.0),
                      child: TextField(
                        controller: optionsCtrls[index],
                        style: const TextStyle(color: Color(0xFF0F172A), fontSize: 14),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.radio_button_unchecked, size: 18, color: Color(0xFF94A3B8)),
                          hintText: "Option ${index + 1}",
                          hintStyle: const TextStyle(color: Color(0xFF94A3B8)),
                          filled: true,
                          fillColor: const Color(0xFFF8FAFC),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: Color(0xFF008069), width: 1.5),
                          ),
                        ),
                      ),
                    )),
                    if (optionsCtrls.length < 6)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () {
                            setModalState(() {
                              optionsCtrls.add(TextEditingController());
                            });
                          },
                          icon: const Icon(Icons.add_circle, color: Color(0xFF008069), size: 20),
                          label: const Text(
                            "Ajouter une option",
                            style: TextStyle(color: Color(0xFF008069), fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    // Bouton Envoyer
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF008069),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        elevation: 0,
                      ),
                      onPressed: () {
                        final question = questionCtrl.text.trim();
                        final options = optionsCtrls.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList();
                        if (question.isNotEmpty && options.length >= 2) {
                          Navigator.pop(context);
                          _sendPoll(currentUser, question, options);
                        }
                      },
                      child: const Text("Créer le sondage", style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 10),
                  ],
                ),
              ),
            );
          }
        );
      },
    );
  }

  Future<void> _sendPoll(UserModel currentUser, String question, List<String> options) async {
    setState(() => _isSending = true);
    try {
      await _chatService.sendGroupMessage(
        widget.clubId, 
        currentUser.id,
        currentUser.displayName, 
        "",
        widget.clubName,
        widget.clubBannerUrl,
        poll: {
          'question': question,
          'options': options,
          'votes': {},
        },
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Erreur d'envoi du sondage.")));
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  void _confirmDeletePoll(String messageId) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.delete_forever_rounded, color: Colors.redAccent),
            SizedBox(width: 8),
            Text("Supprimer le sondage", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17)),
          ],
        ),
        content: const Text(
          "Êtes-vous sûr de vouloir supprimer définitivement ce sondage ?",
          style: TextStyle(color: Colors.white70, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Annuler", style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () async {
              Navigator.pop(ctx);
              await FirebaseFirestore.instance
                  .collection('chats')
                  .doc(_chatRoomId)
                  .collection('messages')
                  .doc(messageId)
                  .delete();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text("Sondage supprimé")),
                );
              }
            },
            child: const Text("Supprimer", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showEditPollDialog(String messageId, Map<String, dynamic> poll) {
    final questionController = TextEditingController(text: poll['question'] as String? ?? '');
    final List<TextEditingController> optionControllers = (poll['options'] as List<dynamic>? ?? [])
        .map((opt) => TextEditingController(text: opt.toString()))
        .toList();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: const Color(0xFF1E293B),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Row(
              children: [
                Icon(Icons.edit_rounded, color: Color(0xFF008069)),
                SizedBox(width: 8),
                Text("Modifier le sondage", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text("Question", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: questionController,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.08),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text("Options", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 6),
                    ...List.generate(optionControllers.length, (idx) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8.0),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: optionControllers[idx],
                                style: const TextStyle(color: Colors.white),
                                decoration: InputDecoration(
                                  filled: true,
                                  fillColor: Colors.white.withValues(alpha: 0.08),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                ),
                              ),
                            ),
                            if (optionControllers.length > 2)
                              IconButton(
                                icon: const Icon(Icons.remove_circle_outline, color: Colors.redAccent, size: 20),
                                onPressed: () {
                                  setDialogState(() {
                                    optionControllers.removeAt(idx);
                                  });
                                },
                              ),
                          ],
                        ),
                      );
                    }),
                    if (optionControllers.length < 8)
                      TextButton.icon(
                        icon: const Icon(Icons.add, color: Color(0xFF008069), size: 18),
                        label: const Text("Ajouter une option", style: TextStyle(color: Color(0xFF008069), fontWeight: FontWeight.bold, fontSize: 13)),
                        onPressed: () {
                          setDialogState(() {
                            optionControllers.add(TextEditingController());
                          });
                        },
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text("Annuler", style: TextStyle(color: Colors.white54)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF008069),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () async {
                  final newQuestion = questionController.text.trim();
                  final newOptions = optionControllers.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList();

                  if (newQuestion.isEmpty || newOptions.length < 2) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text("Une question et au moins 2 options sont nécessaires.")),
                    );
                    return;
                  }

                  final messenger = ScaffoldMessenger.of(context);
                  Navigator.pop(ctx);
                  await FirebaseFirestore.instance
                      .collection('chats')
                      .doc(_chatRoomId)
                      .collection('messages')
                      .doc(messageId)
                      .update({
                    'poll.question': newQuestion,
                    'poll.options': newOptions,
                  });

                  if (mounted) {
                    messenger.showSnackBar(
                      const SnackBar(content: Text("Sondage modifié avec succès ! ✨"), backgroundColor: Color(0xFF008069)),
                    );
                  }
                },
                child: const Text("Enregistrer", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
  }

  // AUDIO RECORDING LOGIC
  Future<void> _startRecording() async {
    try {
      if (await _audioRecorder.hasPermission()) {
        final Directory tempDir = await getTemporaryDirectory();
        final String path = '${tempDir.path}/audio_${DateTime.now().millisecondsSinceEpoch}.m4a';
        await _audioRecorder.start(const RecordConfig(), path: path);
        setState(() => _isRecording = true);
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text("🎙️ Accès au micro refusé. Veuillez l'activer dans les réglages pour envoyer un message vocal."),
              backgroundColor: AppColors.coral,
              duration: Duration(seconds: 4),
            ),
          );
        }
      }
    } catch (e) {
      debugPrint("Erreur d'enregistrement: $e");
    }
  }

  Future<void> _stopRecordingAndSend(UserModel currentUser) async {
    try {
      final String? path = await _audioRecorder.stop();
      setState(() => _isRecording = false);
      if (path != null) {
        setState(() => _isSending = true);
        final file = File(path);
        final fileName = '${const Uuid().v4()}.m4a';
        final ref = FirebaseStorage.instance.ref().child('chats/${widget.clubId}/$fileName');
        
        await ref.putFile(file);
        final downloadUrl = await ref.getDownloadURL();

        await _chatService.sendGroupMessage(
          widget.clubId, 
          currentUser.id,
          currentUser.displayName, 
          "",
          widget.clubName,
          widget.clubBannerUrl,
          audioUrl: downloadUrl,
        );
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Erreur d'envoi du message vocal.")));
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Widget _buildAudioWidget(String audioUrl, bool isMe) {
    return _AudioBubble(audioUrl: audioUrl, isMe: isMe);
  }
}

class _AudioBubble extends StatefulWidget {
  final String audioUrl;
  final bool isMe;

  const _AudioBubble({required this.audioUrl, required this.isMe});

  @override
  State<_AudioBubble> createState() => _AudioBubbleState();
}

class _AudioBubbleState extends State<_AudioBubble> {
  final AudioPlayer _audioPlayer = AudioPlayer();
  bool _isPlaying = false;
  Duration _duration = Duration.zero;
  Duration _position = Duration.zero;

  @override
  void initState() {
    super.initState();
    _audioPlayer.onPlayerStateChanged.listen((state) {
      if (mounted) {
        setState(() {
          _isPlaying = state == PlayerState.playing;
        });
      }
    });
    _audioPlayer.onDurationChanged.listen((newDuration) {
      if (mounted) setState(() => _duration = newDuration);
    });
    _audioPlayer.onPositionChanged.listen((newPosition) {
      if (mounted) setState(() => _position = newPosition);
    });
    _audioPlayer.onPlayerComplete.listen((event) {
      if (mounted) {
        setState(() {
          _isPlaying = false;
          _position = Duration.zero;
        });
      }
    });
  }

  @override
  void dispose() {
    _audioPlayer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 200,
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: widget.isMe ? Colors.white.withValues(alpha: 0.15) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: widget.isMe ? null : Border.all(color: AppColors.surfaceAlt),
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: () async {
              if (_isPlaying) {
                await _audioPlayer.pause();
              } else {
                await _audioPlayer.play(UrlSource(widget.audioUrl));
              }
            },
            child: Icon(
              _isPlaying ? Icons.pause_circle_filled : Icons.play_circle_fill,
              color: widget.isMe ? Colors.white : AppColors.primary,
              size: 32,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                trackHeight: 2,
              ),
              child: Builder(
                builder: (_) {
                  final maxMs = _duration.inMilliseconds.toDouble() > 0 ? _duration.inMilliseconds.toDouble() : 1.0;
                  final currentMs = _position.inMilliseconds.toDouble().clamp(0.0, maxMs);
                  return Slider(
                    value: currentMs,
                    max: maxMs,
                    activeColor: widget.isMe ? Colors.white : AppColors.primary,
                    inactiveColor: widget.isMe ? Colors.white30 : AppColors.surfaceAlt,
                    onChanged: (value) {
                      _audioPlayer.seek(Duration(milliseconds: value.toInt()));
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
