import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/beachy_service.dart';
import '../utils/l10n_helper.dart';
import '../theme/colors.dart';

class BeachyChatMessage {
  final String text;
  final bool isUser;
  final DateTime timestamp;
  final BeachyAction? action;

  const BeachyChatMessage({
    required this.text,
    required this.isUser,
    required this.timestamp,
    this.action,
  });
}

class BeachyChatModal extends StatefulWidget {
  final Function(BeachyAction action)? onActionSelected;

  const BeachyChatModal({super.key, this.onActionSelected});

  static Future<void> show(BuildContext context, {Function(BeachyAction action)? onActionSelected}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (ctx) => BeachyChatModal(onActionSelected: onActionSelected),
    );
  }

  @override
  State<BeachyChatModal> createState() => _BeachyChatModalState();
}

class _BeachyChatModalState extends State<BeachyChatModal> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final BeachyService _beachyService = BeachyService();

  final List<BeachyChatMessage> _messages = [];
  bool _isThinking = false;

  bool _initialMessageAdded = false;

  @override
  void initState() {
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialMessageAdded) {
      _initialMessageAdded = true;
      final welcomeText = AppL10n.tr(
        context,
        fr: "👋 Salut champion ! Je suis **Beachy**, ton guide officiel dans l'application BeachMatch ! 🏖️\n\n"
            "Tu te sens un peu perdu ou tu cherches une fonctionnalité ? **Je peux t'orienter pas à pas et t'emmener au bon endroit :**\n\n"
            "• 🎾 **Trouver ou créer une partie**\n"
            "• 🏆 **Consulter les tournois et classements FFT**\n"
            "• 🗺️ **Trouver un terrain libre ou un club**\n"
            "• 👥 **Rejoindre des clubs & groupes de discussion**\n"
            "• ⚖️ **Régler un litige de règle en plein match**\n\n"
            "Dis-moi simplement ce que tu cherches ou clique sur un raccourci ci-dessous !",
        en: "👋 Hey champion! I'm **Beachy**, your official BeachMatch guide! 🏖️\n\n"
            "Looking for a feature or need quick directions? **I can guide you step by step:**\n\n"
            "• 🎾 **Find or schedule a match**\n"
            "• 🏆 **Explore tournaments and official rankings**\n"
            "• 🗺️ **Find courts and beach spots**\n"
            "• 👥 **Join clubs & group lounges**\n"
            "• ⚖️ **Settle rule questions during matches**\n\n"
            "Just tell me what you're looking for or tap a quick shortcut below!",
        pt: "👋 Fala, campeão! Sou o **Beachy**, seu guia oficial no app BeachMatch! 🏖️\n\n"
            "Procurando alguma funcionalidade ou com dúvidas? **Posso te orientar passo a passo:**\n\n"
            "• 🎾 **Encontrar ou criar partidas**\n"
            "• 🏆 **Ver torneios e rankings oficiais**\n"
            "• 🗺️ **Achar quadras e arenas no mapa**\n"
            "• 👥 **Entrar em clubes e resenhas**\n"
            "• ⚖️ **Tirar dúvidas sobre as regras do jogo**\n\n"
            "Me diga o que você precisa ou toque num atalho abaixo!",
        es: "👋 ¡Hola campeón! Soy **Beachy**, tu guía oficial en BeachMatch! 🏖️\n\n"
            "¿Buscas una función o te sientes perdido? **Puedo orientarte paso a paso:**\n\n"
            "• 🎾 **Buscar o crear un partido**\n"
            "• 🏆 **Consultar torneos y clasificaciones oficiales**\n"
            "• 🗺️ **Encontrar pistas y playas libres**\n"
            "• 👥 **Unirte a clubes y salas de charla**\n"
            "• ⚖️ **Resolver dudas sobre las reglas de juego**\n\n"
            "¡Dime qué buscas o toca un acceso directo abajo!",
        it: "👋 Ciao campione! Sono **Beachy**, la tua guida ufficiale in BeachMatch! 🏖️\n\n"
            "Cerchi una funzionalità o ti senti perso? **Posso guidarti passo dopo passo:**\n\n"
            "• 🎾 **Trova o crea una partita**\n"
            "• 🏆 **Consulta tornei e classifiche ufficiali**\n"
            "• 🗺️ **Trova campi e spiagge libere**\n"
            "• 👥 **Unisciti ai circoli e gruppi di discussione**\n"
            "• ⚖️ **Risolvi dubbi sulle regole di gioco**\n\n"
            "Dimmi cosa cerchi o tocca una scorciatoia qui sotto!",
      );
      _messages.add(
        BeachyChatMessage(
          text: welcomeText,
          isUser: false,
          timestamp: DateTime.now(),
        ),
      );
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<void> _handleSubmitted(String text) async {
    final query = text.trim();
    if (query.isEmpty) return;

    HapticFeedback.selectionClick();
    _textController.clear();

    setState(() {
      _messages.add(
        BeachyChatMessage(
          text: query,
          isUser: true,
          timestamp: DateTime.now(),
        ),
      );
      _isThinking = true;
    });
    _scrollToBottom();

    // Léger délai réaliste de 280ms
    await Future.delayed(const Duration(milliseconds: 280));
    if (!mounted) return;

    final response = _beachyService.answerQuery(query, lang: AppL10n.code(context));

    setState(() {
      _isThinking = false;
      _messages.add(
        BeachyChatMessage(
          text: response.text,
          isUser: false,
          timestamp: DateTime.now(),
          action: response.action,
        ),
      );
    });
    _scrollToBottom();
  }

  void _resetChat() {
    HapticFeedback.mediumImpact();
    setState(() {
      _messages.clear();
      _messages.add(
        BeachyChatMessage(
          text: AppL10n.tr(
            context,
            fr: "Conversation réinitialisée ! 🏖️ Que souhaites-tu savoir ?",
            en: "Conversation reset! 🏖️ What would you like to know?",
            pt: "Conversa reiniciada! 🏖️ O que você gostaria de saber?",
            es: "¡Conversación reiniciada! 🏖️ ¿Qué te gustaría saber?",
            it: "Conversazione reimpostata! 🏖️ Cosa vorresti sapere?",
          ),
          isUser: false,
          timestamp: DateTime.now(),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final keyboardHeight = MediaQuery.of(context).viewInsets.bottom;
    final totalHeight = MediaQuery.of(context).size.height;

    return Container(
      height: (totalHeight * 0.82) + (keyboardHeight > 0 ? keyboardHeight * 0.4 : 0),
      margin: EdgeInsets.only(bottom: keyboardHeight),
      decoration: const BoxDecoration(
        color: Color(0xFF0D1826),
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  const Color(0xFF16253B).withValues(alpha: 0.95),
                  const Color(0xFF0A121E).withValues(alpha: 0.98),
                ],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.15),
                width: 1.5,
              ),
            ),
            child: Column(
              children: [
                _buildHeader(),
                Expanded(child: _buildMessageList()),
                if (_isThinking) _buildThinkingIndicator(),
                _buildQuickChips(),
                _buildInputBar(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.25),
        border: Border(
          bottom: BorderSide(
            color: Colors.white.withValues(alpha: 0.08),
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          // Avatar Beachy
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.coral, AppColors.gold],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.coral.withValues(alpha: 0.4),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    )
                  ],
                ),
                child: const Center(
                  child: Text("🏖️", style: TextStyle(fontSize: 22)),
                ),
              ),
              Positioned(
                bottom: 0,
                right: 0,
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981),
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xFF0D1826), width: 2),
                  ),
                ),
              )
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Text(
                      "Beachy",
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 17,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.gold.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.gold.withValues(alpha: 0.5), width: 0.8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.explore_rounded, color: AppColors.gold, size: 10),
                          const SizedBox(width: 3),
                          Text(
                            AppL10n.tr(
                              context,
                              fr: "Guide & Arbitre IA",
                              en: "AI Guide & Referee",
                              pt: "Guia & Árbitro IA",
                              es: "Guía & Árbitro IA",
                              it: "Guida & Arbitro IA",
                            ),
                            style: const TextStyle(
                              color: AppColors.gold,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    )
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  AppL10n.tr(
                    context,
                    fr: "Orientation dans l'application · Règles officielles",
                    en: "App navigation · Official rules",
                    pt: "Navegação no app · Regras oficiais",
                    es: "Navegación en la app · Reglas oficiales",
                    it: "Guida nell'app · Regole ufficiali",
                  ),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.refresh_rounded, color: Colors.white.withValues(alpha: 0.6), size: 20),
            tooltip: "Effacer la conversation",
            onPressed: _resetChat,
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, color: Colors.white, size: 22),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageList() {
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      itemCount: _messages.length,
      itemBuilder: (context, index) {
        final msg = _messages[index];
        return _buildMessageBubble(msg);
      },
    );
  }

  Widget _buildMessageBubble(BeachyChatMessage msg) {
    if (msg.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12, left: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [AppColors.coral, Color(0xFFD64531)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(18),
              topRight: Radius.circular(18),
              bottomLeft: Radius.circular(18),
              bottomRight: Radius.circular(4),
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.coral.withValues(alpha: 0.3),
                blurRadius: 8,
                offset: const Offset(0, 3),
              )
            ],
          ),
          child: Text(
            msg.text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
          ),
        ),
      );
    }

    // Bulle Beachy
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14, right: 36),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 30,
              height: 30,
              margin: const EdgeInsets.only(top: 2, right: 8),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.coral, AppColors.gold],
                ),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white.withValues(alpha: 0.3), width: 1),
              ),
              child: const Center(
                child: Text("🏖️", style: TextStyle(fontSize: 15)),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1B2A3F).withValues(alpha: 0.85),
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(4),
                        topRight: Radius.circular(18),
                        bottomLeft: Radius.circular(18),
                        bottomRight: Radius.circular(18),
                      ),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.12),
                        width: 1,
                      ),
                    ),
                    child: _buildRichText(msg.text),
                  ),
                  if (msg.action != null) ...[
                    const SizedBox(height: 8),
                    _buildActionButton(msg.action!),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRichText(String text) {
    // Rend le texte lisible avec gras et sauts de lignes soignés
    final List<TextSpan> spans = [];
    final lines = text.split('\n');

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.isEmpty) {
        spans.add(const TextSpan(text: '\n'));
        continue;
      }

      // Traitement basique du gras **texte**
      final parts = line.split('**');
      for (int j = 0; j < parts.length; j++) {
        final isBold = j.isOdd;
        spans.add(
          TextSpan(
            text: parts[j],
            style: TextStyle(
              color: isBold ? Colors.white : Colors.white.withValues(alpha: 0.9),
              fontSize: 13.5,
              fontWeight: isBold ? FontWeight.w800 : FontWeight.normal,
              height: 1.4,
            ),
          ),
        );
      }
      if (i < lines.length - 1) {
        spans.add(const TextSpan(text: '\n'));
      }
    }

    return RichText(
      text: TextSpan(children: spans),
    );
  }

  Widget _buildActionButton(BeachyAction action) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.of(context).pop();
        if (widget.onActionSelected != null) {
          widget.onActionSelected!(action);
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [AppColors.gold, AppColors.goldDark],
          ),
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: AppColors.gold.withValues(alpha: 0.35),
              blurRadius: 8,
              offset: const Offset(0, 2),
            )
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              action.label,
              style: const TextStyle(
                color: Color(0xFF0F172A),
                fontWeight: FontWeight.w900,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(width: 5),
            const Icon(Icons.arrow_forward_rounded, color: Color(0xFF0F172A), size: 14),
          ],
        ),
      ),
    );
  }

  Widget _buildThinkingIndicator() {
    return Padding(
      padding: const EdgeInsets.only(left: 48, bottom: 8),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF1B2A3F).withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(AppColors.gold.withValues(alpha: 0.8)),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  AppL10n.tr(
                    context,
                    fr: "Beachy réfléchit...",
                    en: "Beachy is thinking...",
                    pt: "Beachy pensando...",
                    es: "Beachy está pensando...",
                    it: "Beachy sta pensando...",
                  ),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.6),
                    fontSize: 11.5,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }


  List<String> _getLocalizedQuickQuestions() {
    final lang = AppL10n.code(context);
    switch (lang) {
      case 'en':
        return const [
          "🧭 Guide me through the app",
          "👤 View & edit my profile",
          "🎾 How to find or create a match?",
          "🏆 Where to see tournaments & rankings?",
          "🏖️ How to find courts on the map?",
          "👥 How to join a club or group?",
        ];
      case 'es':
        return const [
          "🧭 Guíame en la aplicación",
          "👤 Ver y editar mi perfil",
          "🎾 ¿Cómo buscar o crear un partido?",
          "🏆 ¿Dónde ver torneos y rankings?",
          "🏖️ ¿Cómo encontrar pistas en el mapa?",
          "👥 ¿Cómo unirme a un club o grupo?",
        ];
      case 'it':
        return const [
          "🧭 Guidami nell'app",
          "👤 Vedi & modifica il profilo",
          "🎾 Come trovare o creare una partita?",
          "🏆 Dove vedere tornei e classifiche?",
          "🏖️ Come trovare campi sulla mappa?",
          "👥 Come unirsi a un circolo o gruppo?",
        ];
      case 'pt':
        return const [
          "🧭 Me guie pelo aplicativo",
          "👤 Ver e editar meu perfil",
          "🎾 Como achar ou criar uma partida?",
          "🏆 Onde ver torneios e ranking?",
          "🏖️ Como achar quadras no mapa?",
          "👥 Como entrar em um clube ou arena?",
        ];
      default:
        return BeachyService.quickQuestions;
    }
  }

  Widget _buildQuickChips() {
    final questions = _getLocalizedQuickQuestions();
    return Container(
      height: 38,
      margin: const EdgeInsets.only(bottom: 10),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        itemCount: questions.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final question = questions[index];
          return GestureDetector(
            onTap: () => _handleSubmitted(question),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.16),
                  width: 1,
                ),
              ),
              child: Center(
                child: Text(
                  question,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 11.5,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildInputBar() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.only(left: 16, right: 16, bottom: 12),
        child: Row(
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF16253B).withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.18),
                    width: 1,
                  ),
                ),
                child: TextField(
                  controller: _textController,
                  style: const TextStyle(color: Colors.white, fontSize: 13.5),
                  textInputAction: TextInputAction.send,
                  onSubmitted: _handleSubmitted,
                  decoration: InputDecoration(
                    hintText: AppL10n.tr(
                      context,
                      fr: "Pose ta question à Beachy...",
                      en: "Ask Beachy a question...",
                      pt: "Pergunte ao Beachy...",
                      es: "Haz tu pregunta a Beachy...",
                      it: "Fai una domanda a Beachy...",
                    ),
                    hintStyle: TextStyle(
                      color: Colors.white.withValues(alpha: 0.45),
                      fontSize: 13,
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                    border: InputBorder.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () => _handleSubmitted(_textController.text),
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.coral, AppColors.gold],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.coral.withValues(alpha: 0.35),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    )
                  ],
                ),
                child: const Icon(
                  Icons.send_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
