enum BeachyActionType {
  openHome,
  openMap,
  openTournaments,
  openRankings,
  openCommunity,
  openMessages,
  createMatch,
  openProfile,
  none,
}

class BeachyAction {
  final String label;
  final BeachyActionType type;

  const BeachyAction({required this.label, required this.type});
}

class BeachyResponse {
  final String text;
  final BeachyAction? action;

  const BeachyResponse({required this.text, this.action});
}

/// Service autonome d'intelligence, d'orientation et d'arbitrage de Beachy
class BeachyService {
  static final BeachyService _instance = BeachyService._internal();
  factory BeachyService() => _instance;
  BeachyService._internal();

  /// Questions rapides suggérées au démarrage
  static const List<String> quickQuestions = [
    "🧭 Guide-moi dans l'application",
    "👤 Voir & modifier mon profil",
    "🎾 Comment trouver ou créer un match ?",
    "🏆 Où voir les tournois et le classement ?",
    "🏖️ Comment trouver un terrain sur la carte ?",
    "👥 Comment rejoindre un club ou un salon ?",
    "⚖️ Litige : toucher le filet pendant le point ?",
    "⚡ Règle du No-Ad à 40-40",
  ];

  /// Analyse et répond instantanément à n'importe quelle requête
  BeachyResponse answerQuery(String query, {String lang = 'fr'}) {
    final q = _normalize(query);

    if (lang != 'fr') {
      return _answerMultilingualQuery(q, lang);
    }

    // 0. GUIDAGE DANS L'APPLI / CONFUSION / PERDU / OÙ ALLER
    if (q.contains('guide') || q.contains('perdu') || q.contains('confusion') || q.contains('aide') ||
        q.contains('comment ca marche') || q.contains('ou aller') || q.contains('navigation') ||
        q.contains('menu') || q.contains('tuto') || q.contains('fonctionnalite') || q.contains('je cherche')) {
      return const BeachyResponse(
        text: "🧭 **Pas de panique, je te guide partout dans BeachMatch !** 🏖️\n\n"
            "Voici les univers de l'application :\n\n"
            "• 🏠 **Accueil :** Tes parties du jour, ton niveau et rang FFT, météo des plages et bouton profil.\n"
            "• 🗺️ **Carte :** Localise les terrains autour de toi (spots libres ou clubs avec réservation).\n"
            "• 🏆 **Tournois :** Le calendrier des tournois FFT/ITF et le classement officiel Ten'Up.\n"
            "• 👥 **Communauté :** Découvre les joueurs et clubs de France, salons et partenaires.\n"
            "• 💬 **Messages :** Tes discussions privées et chats de parties.\n"
            "• 👤 **Profil :** Modifie ta photo, ton classement FFT, ta ville et tes disponibilités.\n\n"
            "Où souhaites-tu te rendre maintenant ?",
        action: BeachyAction(label: "Voir mon Profil 👤", type: BeachyActionType.openProfile),
      );
    }

    // 0.05 GUIDE JAT : GESTION DES TABLEAUX & TIRAGE AU SORT (Tournois Ten'Up automatiques)
    if (q.contains('jat') || q.contains('arbitre') || q.contains('tirage') || (q.contains('tableau') && q.contains('tournoi'))) {
      return const BeachyResponse(
        text: "⚖️ **Guide JAT & Arbitrage Officiel :** 🏖️\n\n"
            "Tout est synchronisé depuis Ten'Up, aucun double travail pour toi !\n\n"
            "• 👑 **Accès JAT Sécurisé :** Les droits d'arbitrage sont activés automatiquement pour les Juges-Arbitres officiels répertoriés dans la base BeachMatch.\n"
            "• 🎲 **Cérémonie du Tirage au Sort :** Réalise le tirage en direct avec le suspense officiel FFT (TS1 en bas, TS2 en haut pour la France) et génère le PV officiel horodaté.\n"
            "• 📊 **Gestion des Tableaux :** Pilote les poules, l'arbre final (DH, DD, DX) et la consolante avec filtres par tour (1/8, Quarts, Demis, Finale).\n"
            "• 📄 **Feuille & Règlement FFT :** Génère les PDF officiels FFT et le procès-verbal certifié prêts à imprimer ou partager.",
        action: BeachyAction(label: "Voir les Tableaux 🏆", type: BeachyActionType.openTournaments),
      );
    }

    // 0.1 PROFIL UTILISATEUR / MODIFIER INFOS / PHOTO / VILLE / LICENCE
    if (q.contains('profil') || q.contains('mon compte') || (q.contains('modifier') && (q.contains('info') || q.contains('photo') || q.contains('nom') || q.contains('ville') || q.contains('licence')))) {
      return const BeachyResponse(
        text: "👤 **Ton Profil Beach Tennis :**\n\n"
            "Tu peux consulter et modifier toutes tes infos en un clic :\n"
            "• 📸 Ta photo de profil\n"
            "• 📝 Ton pseudo & ta ville\n"
            "• 🎾 Ton numéro de licence FFT (pour synchroniser automatiquement ton classement Ten'Up)\n"
            "• 🤝 Ton statut de recherche de partenaire & ta position préférée\n\n"
            "Appuie ci-dessous pour ouvrir directement ton profil et le modifier !",
        action: BeachyAction(label: "Ouvrir mon Profil 👤", type: BeachyActionType.openProfile),
      );
    }

    // 1. RÈGLE : Toucher le filet
    if (q.contains('filet') && (q.contains('touch') || q.contains('contact') || q.contains('faute'))) {
      if (q.contains('apres') || q.contains('sol') || q.contains('sable') || q.contains('rebond')) {
        return const BeachyResponse(
          text: "⚖️ **Règle officielle FFT / ITF :**\n\n"
              "Si la balle a **déjà touché le sable**, le point est officiellement terminé ! "
              "Tout contact avec le filet intervenant *après* que la balle est morte n'est **PAS compté comme faute**.\n\n"
              "En revanche, si le joueur ou sa raquette touche le filet *pendant* que la balle est encore en jeu, il y a **faute immédiate** et perte du point.",
        );
      }
      return const BeachyResponse(
        text: "⚖️ **Règle FFT / ITF (Toucher de filet) :**\n\n"
            "• **Pendant l'échange :** Tout contact du joueur (corps, vêtements, raquette) avec le filet ou les poteaux est une **faute immédiate** (point pour l'adversaire).\n\n"
            "• **Après la fin du point :** Si la balle a déjà touché le sable adverse, le point est fini : toucher le filet après coup n'est pas pénalisé.",
      );
    }

    // 2. RÈGLE : Hauteur du filet
    if (q.contains('hauteur') && q.contains('filet')) {
      return const BeachyResponse(
        text: "📏 **Hauteur officielle du filet :**\n\n"
            "• **Seniors & Jeunes (U14/U18) :** Exactement **1,70 mètre** sur toute la largeur du terrain (Hommes, Dames et Mixte).\n"
            "• **Moins de 10 ans (U10) :** **1,50 mètre**.\n\n"
            "💡 *Astuce :* La tension du filet doit être constante pour éviter tout affaissement au centre.",
      );
    }

    // 3. RÈGLE : Dimensions du terrain
    if (q.contains('dimension') || q.contains('taille') || (q.contains('terrain') && (q.contains('longueur') || q.contains('largeur') || q.contains('metre')))) {
      return const BeachyResponse(
        text: "📐 **Dimensions officielles du terrain de Beach Tennis :**\n\n"
            "• **Double (le format standard) :** 16 mètres de long sur **8 mètres** de large.\n"
            "• **Simple :** 16 mètres de long sur **4,5 mètres** de large.\n"
            "• **Zone de dégagement :** Au moins 1,5 à 2 mètres de sable libre autour des lignes.",
      );
    }

    // 4. RÈGLE : Service (mordre la ligne, sauter, filet)
    if (q.contains('serv') || q.contains('engagement')) {
      if (q.contains('ligne') || q.contains('mord') || q.contains('saut') || q.contains('pied')) {
        return const BeachyResponse(
          text: "🎾 **Règles du Service (Ligne & Pieds) :**\n\n"
              "1. **Impulsion :** Les pieds doivent être entièrement situés **derrière la ligne de fond** au moment de l'impulsion.\n"
              "2. **Saut vers l'avant :** Vous avez le droit d'atterrir à l'intérieur du terrain, à condition que l'impulsion ait été prise en arrière de la ligne !\n"
              "3. **Un seul service :** Pas de second service au Beach Tennis.\n"
              "4. **Pas de let :** Si la balle touche le filet et retombe dans le camp adverse, le jeu continue.",
        );
      }
      return const BeachyResponse(
        text: "🎾 **Les Fondamentaux du Service :**\n\n"
            "• **1 seul essai :** Pas de deuxième balle de service.\n"
            "• **Pas de Let :** Si la balle effleure le filet et passe, le point continue normalement !\n"
            "• **Placement :** Le serveur peut se placer n'importe où derrière la ligne de fond et servir sur n'importe quel joueur adverse.",
      );
    }

    // 4b. RÈGLE : Type de balles & pression
    if (q.contains('balle') && (q.contains('type') || q.contains('pression') || q.contains('orange') || q.contains('stage'))) {
      return const BeachyResponse(
        text: "🎾 **Balles officielles de Beach Tennis :**\n\n"
            "• **Balles Stage 2 (Orange) :** Balles basse pression officielles homologuées ITF et FFT.\n"
            "• **Vitesse :** 50% plus lentes qu'une balle de tennis standard, adaptées au jeu sans rebond sur sable.\n"
            "• **Ne jamais utiliser :** Des balles de tennis classiques (jaunes standard sous pression), interdites et dangereuses !",
      );
    }

    // 5. RÈGLE : No-Ad et Super Tie-Break
    if (q.contains('no-ad') || q.contains('no ad') || q.contains('40-40') || q.contains('decisif') || q.contains('tie-break') || q.contains('tie break')) {
      return const BeachyResponse(
        text: "⚡ **Comptage des Points : No-Ad & Super Tie-Break**\n\n"
            "• **Le No-Ad à 40-40 :** Il n'y a pas d'avantage ! À 40-40, c'est **point décisif direct** (balle de jeu).\n"
            "• **En Double Mixte :** C'est le joueur du même sexe que le serveur qui doit obligatoirement relancer à 40-40.\n"
            "• **Super Tie-Break (3ème set) :** Se joue en **10 points** avec 2 points d'écart minimum.",
      );
    }

    // 6. RÈGLE : Balle qui touche le corps / raquette
    if (q.contains('corps') || q.contains('cadre') || q.contains('deux fois') || q.contains('double touche')) {
      return const BeachyResponse(
        text: "⚖️ **Contacts particuliers en Beach Tennis :**\n\n"
            "• **Balle touchant le corps :** Faute immédiate si la balle touche le joueur avant de tomber au sol.\n"
            "• **Double touche accidentelle :** Tolérée si elle s'inscrit dans un geste fluide et continu unique.\n"
            "• **Frappe avec le cadre de la raquette :** 100% valable tant que la balle est propulsée dans le camp adverse !",
      );
    }

    // 7. APP : Trouver un terrain
    if (q.contains('trouv') && (q.contains('terrain') || q.contains('spot') || q.contains('plage') || q.contains('carte'))) {
      return const BeachyResponse(
        text: "🏖️ **Trouver un terrain de Beach Tennis :**\n\n"
            "Rends-toi dans l'onglet **Carte (Spots)** en bas de l'écran. Tu peux filtrer en 1 clic entre les **plages libres gratuites** et les **clubs officiels éclairés** avec météo en direct !",
        action: BeachyAction(label: "Ouvrir la Carte 🗺️", type: BeachyActionType.openMap),
      );
    }

    // 8. APP : Tournois FFT
    if (q.contains('tournoi') || q.contains('competition') || q.contains('calendrier') || q.contains('bt25') || q.contains('bt100') || q.contains('bt250') || q.contains('bt2000')) {
      return const BeachyResponse(
        text: "🏆 **Calendrier National des Tournois FFT :**\n\n"
            "Retrouve tous les tournois homologués en France (du BT 25 au BT 2000), le radar géographique et le bouton **SOS Partenaire** dans l'onglet Compétition.",
        action: BeachyAction(label: "Voir les Tournois 🏆", type: BeachyActionType.openTournaments),
      );
    }

    // 9. APP : Classement FFT Ten'Up
    if (q.contains('classement') || q.contains('tenup') || q.contains('ten up') || q.contains('points fft') || q.contains('rang')) {
      return const BeachyResponse(
        text: "🥇 **Classement Officiel FFT Ten'Up :**\n\n"
            "L'onglet Classement regroupe plus de **3 300 joueurs et joueuses** licenciés en France. Tu peux rechercher n'importe quel partenaire par son nom ou son numéro de licence !",
        action: BeachyAction(label: "Consulter le Classement 🥇", type: BeachyActionType.openRankings),
      );
    }

    // 10. APP : Créer un match
    if (q.contains('creer') || (q.contains('organis') && q.contains('match')) || q.contains('partie') || q.contains('jouer')) {
      return const BeachyResponse(
        text: "🎾 **Créer une partie sur BeachMatch :**\n\n"
            "Appuie sur le bouton **'Créer un match'** depuis l'accueil ou choisis directement un terrain sur la carte. Tape simplement la ville ou le club pour auto-remplir le spot et partage l'invitation sur WhatsApp !",
        action: BeachyAction(label: "Créer une Partie 🎾", type: BeachyActionType.createMatch),
      );
    }

    // 10b. APP : Clubs & Communauté
    if (q.contains('club') || q.contains('communaute') || q.contains('adherent') || q.contains('groupe')) {
      return const BeachyResponse(
        text: "👥 **Clubs & Communauté :**\n\n"
            "Dans l'onglet **Communauté** (4ème icône en bas), découvre tous les clubs de Beach Tennis de France, rejoins leur salon pour discuter avec leurs joueurs et accède à l'espace président si tu diriges un club !",
        action: BeachyAction(label: "Explorer la Communauté 👥", type: BeachyActionType.openCommunity),
      );
    }

    // 10c. APP : Messagerie & Chats
    if (q.contains('message') || q.contains('chat') || q.contains('discussion') || q.contains('salon')) {
      return const BeachyResponse(
        text: "💬 **Messagerie & Chats de Match :**\n\n"
            "Rends-toi dans l'onglet **Messages** (5ème icône en bas) pour retrouver tes conversations privées avec d'autres joueurs et les canaux de discussion dédiés à tes matchs programmés.",
        action: BeachyAction(label: "Ouvrir mes Messages 💬", type: BeachyActionType.openMessages),
      );
    }

    // 11. MATÉRIEL : Choisir sa raquette
    if (q.contains('raquette') || q.contains('materiel') || q.contains('carbone') || q.contains('kevlar') || q.contains('fibre')) {
      return const BeachyResponse(
        text: "🎒 **Bien choisir sa raquette de Beach Tennis :**\n\n"
            "• **Débutant / Intermédiaire :** Privilégiez la **fibre de verre** ou le **Carbone 3K** avec un équilibre neutre ou en manche pour un maximum de tolérance et de contrôle.\n"
            "• **Joueur confirmé :** Le **Carbone 12K ou 15K** apporte une excellente rigidité pour la puissance au smash.\n"
            "• **Épaisseur :** 20 mm pour la maniabilité, 22 mm pour plus de puissance et de confort de frappe.",
      );
    }

    // 12. CONDITIONS : Vent & Météo
    if (q.contains('vent') || q.contains('meteo') || q.contains('rafale')) {
      return const BeachyResponse(
        text: "🌬️ **Jouer avec le vent au Beach Tennis :**\n\n"
            "• **Moins de 15 km/h :** Conditions parfaites, jeu fluide.\n"
            "• **15 à 30 km/h :** Vent modéré. Jouez impérativement plus au centre du terrain et évitez les lobs face au vent.\n"
            "• **Plus de 35 km/h :** Défi physique intense ! Privilégiez les trajectoires tendues et les amorties courtes contre le vent.",
      );
    }

    // 13. SALUTATIONS / GÉNÉRAL
    if (q.contains('bonjour') || q.contains('salut') || q.contains('hello') || q.contains('qui es-tu') || q.contains('qui es tu')) {
      return const BeachyResponse(
        text: "Salut champion ! ☀️ Je suis **Beachy**, ton guide officiel et arbitre sur BeachMatch.\n\n"
            "Je peux t'aider sur :\n"
            "• 🧭 **T'orienter dans l'application** si tu es perdu ou cherches un écran\n"
            "• ⚖️ L'arbitrage et les litiges de règles en match\n"
            "• 🏖️ Trouver des terrains et spots de plage libres\n"
            "• 🏆 T'orienter vers les tournois FFT et classements\n\n"
            "Pose-moi ta question ou choisis un raccourci ci-dessous !",
        action: BeachyAction(label: "Guide de l'App 🧭", type: BeachyActionType.openTournaments),
      );
    }

    // FALLBACK INTELLIGENT
    return BeachyResponse(
      text: "Je suis là pour t'aider et te guider ! 🧭\n\n"
          "Pour ta recherche « *$query* », voici ce que je peux faire pour toi :\n\n"
          "• **Te guider :** Tape *'guide-moi'* ou demande où trouver un écran\n"
          "• **Règles officielles :** Tape *'toucher le filet'*, *'hauteur filet'*, ou *'service'*\n"
          "• **Terrains :** Tape *'trouver un terrain'*\n"
          "• **Tournois & Matchs :** Tape *'tournois'* ou *'créer un match'*\n\n"
          "Que souhaites-tu explorer ?",
      action: const BeachyAction(label: "Ouvrir la Carte 🗺️", type: BeachyActionType.openMap),
    );
  }

  String _normalize(String input) {
    return input.toLowerCase()
        .replaceAll(RegExp(r'[éèêë]'), 'e')
        .replaceAll(RegExp(r'[àâä]'), 'a')
        .replaceAll(RegExp(r'[îï]'), 'i')
        .replaceAll(RegExp(r'[ôö]'), 'o')
        .replaceAll(RegExp(r'[ùûü]'), 'u')
        .replaceAll(RegExp(r'[ç]'), 'c')
        .trim();
  }

  BeachyResponse _answerMultilingualQuery(String q, String lang) {
    // English
    if (lang == 'en') {
      if (q.contains('guide') || q.contains('lost') || q.contains('help') || q.contains('how') || q.contains('where') || q.contains('menu')) {
        return const BeachyResponse(
          text: "🧭 **No worries, I'm here to guide you across BeachMatch!** 🏖️\n\n"
              "Here are the main sections:\n\n"
              "• 🏠 **Home:** Today's matches, beach weather, and profile access.\n"
              "• 🗺️ **Map:** Locate nearby courts, open beach spots and clubs.\n"
              "• 🏆 **Tournaments:** Official tournament calendar and rankings.\n"
              "• 👥 **Community:** Connect with players, clubs and discussion lounges.\n"
              "• 💬 **Messages:** Private chats and match conversations.\n"
              "• 👤 **Profile:** Edit your photo, ranking, city and preferences.\n\n"
              "Where would you like to go now?",
          action: BeachyAction(label: "Open Profile 👤", type: BeachyActionType.openProfile),
        );
      }
      if (q.contains('profil') || q.contains('account') || q.contains('photo') || q.contains('edit')) {
        return const BeachyResponse(
          text: "👤 **Your Beach Tennis Profile:**\n\n"
              "You can customize your profile anytime:\n"
              "• 📸 Profile picture\n"
              "• 📝 Username & city\n"
              "• 🎾 Official licence number & ranking\n"
              "• 🤝 Partner search preferences & preferred side\n\n"
              "Tap below to open your profile directly!",
          action: BeachyAction(label: "Open Profile 👤", type: BeachyActionType.openProfile),
        );
      }
      if (q.contains('match') || q.contains('play') || q.contains('game') || q.contains('create')) {
        return const BeachyResponse(
          text: "🎾 **Find or Schedule a Match:**\n\n"
              "• Check nearby courts on the **Map** 🗺️\n"
              "• Tap **Create Match** to schedule a match and invite players\n"
              "• Or browse the **Community** tab to find active beachers!",
          action: BeachyAction(label: "Create Match 🎾", type: BeachyActionType.createMatch),
        );
      }
      if (q.contains('tourn') || q.contains('rank') || q.contains('draw') || q.contains('score')) {
        return const BeachyResponse(
          text: "🏆 **Tournaments & Official Rankings:**\n\n"
              "• View official tournaments and register\n"
              "• Follow live tournament draws and match scores\n"
              "• Check national and ITF rankings",
          action: BeachyAction(label: "View Tournaments 🏆", type: BeachyActionType.openTournaments),
        );
      }
      if (q.contains('court') || q.contains('map') || q.contains('spot') || q.contains('beach') || q.contains('arena')) {
        return const BeachyResponse(
          text: "🏖️ **Courts & Arenas Map:**\n\n"
              "Locate free beach tennis courts and clubs around you with GPS navigation.",
          action: BeachyAction(label: "Open Map 🗺️", type: BeachyActionType.openMap),
        );
      }
      if (q.contains('club') || q.contains('communit') || q.contains('group')) {
        return const BeachyResponse(
          text: "👥 **Clubs & Community:**\n\n"
              "Join verified clubs, enter group discussion lounges, and chat with local beach tennis enthusiasts.",
          action: BeachyAction(label: "Open Community 👥", type: BeachyActionType.openCommunity),
        );
      }
      return const BeachyResponse(
        text: "🏖️ **I'm Beachy, your official BeachMatch assistant!**\n\n"
            "Ask me anything about app navigation, rules, matches, tournaments, or courts!",
        action: BeachyAction(label: "Explore Map 🗺️", type: BeachyActionType.openMap),
      );
    }

    // Spanish
    if (lang == 'es') {
      if (q.contains('guia') || q.contains('ayuda') || q.contains('como') || q.contains('donde')) {
        return const BeachyResponse(
          text: "🧭 **¡No te preocupes, te guío por BeachMatch!** 🏖️\n\n"
              "• 🏠 **Inicio:** Tus partidos, clima y perfil.\n"
              "• 🗺️ **Mapa:** Pistas cercanas y playas libres.\n"
              "• 🏆 **Torneos:** Calendario oficial y clasificaciones.\n"
              "• 👥 **Comunidad:** Jugadores, clubes y salas de charla.\n"
              "• 💬 **Mensajes:** Chats privados y de partidos.\n"
              "• 👤 **Perfil:** Foto, ranking, ciudad y preferencias.",
          action: BeachyAction(label: "Ver mi Perfil 👤", type: BeachyActionType.openProfile),
        );
      }
      return const BeachyResponse(
        text: "🏖️ **¡Soy Beachy, tu asistente oficial en BeachMatch!**\n\n"
            "¡Pregúntame sobre navegación, torneos, pistas o reglas del juego!",
        action: BeachyAction(label: "Explorar Mapa 🗺️", type: BeachyActionType.openMap),
      );
    }

    // Italian
    if (lang == 'it') {
      if (q.contains('guida') || q.contains('aiuto') || q.contains('come') || q.contains('dove')) {
        return const BeachyResponse(
          text: "🧭 **Niente paura, ti guido io in BeachMatch!** 🏖️\n\n"
              "• 🏠 **Home:** Le tue partite, meteo e profilo.\n"
              "• 🗺️ **Mappa:** Campi nelle vicinanze e spiagge libere.\n"
              "• 🏆 **Tornei:** Calendario ufficiale e classifiche.\n"
              "• 👥 **Community:** Giocatori, circoli e stanze di discussione.\n"
              "• 💬 **Messaggi:** Chat private e di gioco.\n"
              "• 👤 **Profilo:** Foto, classifica, città e preferenze.",
          action: BeachyAction(label: "Vedi Profilo 👤", type: BeachyActionType.openProfile),
        );
      }
      return const BeachyResponse(
        text: "🏖️ **Sono Beachy, la tua guida ufficiale in BeachMatch!**\n\n"
            "Chiedimi qualsiasi cosa su navigazione, tornei, campi o regole!",
        action: BeachyAction(label: "Esplora Mappa 🗺️", type: BeachyActionType.openMap),
      );
    }

    // Portuguese
    if (lang == 'pt') {
      if (q.contains('perfil') || q.contains('conta') || q.contains('foto') || q.contains('cbt') || (q.contains('editar') && q.contains('meu'))) {
        return const BeachyResponse(
          text: "👤 **Seu Perfil no Beach Tennis:**\n\n"
              "Você pode visualizar e editar tudo em um toque:\n"
              "• 📸 Foto de perfil\n"
              "• 📝 Apelido e cidade\n"
              "• 🎾 Categoria CBT (Open, A, B, C, D)\n"
              "• 🤝 Preferência de lado (esquerda/direita) e busca de dupla\n\n"
              "Toque abaixo para abrir e personalizar seu perfil!",
          action: BeachyAction(label: "Ver Perfil 👤", type: BeachyActionType.openProfile),
        );
      }
      if (q.contains('partida') || q.contains('jogo') || q.contains('jogar') || q.contains('criar')) {
        return const BeachyResponse(
          text: "🎾 **Encontrar ou Criar Partidas:**\n\n"
              "• Veja quadras disponíveis no **Mapa** 🗺️\n"
              "• Toque em **Criar Partida** para agendar um jogo e convidar atletas\n"
              "• Ou explore a aba **Comunidade** para achar duplas do seu nível!",
          action: BeachyAction(label: "Criar Partida 🎾", type: BeachyActionType.createMatch),
        );
      }
      if (q.contains('torneio') || q.contains('chave') || q.contains('ranking') || q.contains('campeonato') || q.contains('tabela')) {
        return const BeachyResponse(
          text: "🏆 **Torneios & Rankings Oficiais:**\n\n"
              "• Acompanhe o calendário de torneios CBT e mundiais ITF\n"
              "• Siga as chaves eliminatórias ao vivo ponto a ponto\n"
              "• Consulte o ranking oficial atualizado",
          action: BeachyAction(label: "Ver Torneios 🏆", type: BeachyActionType.openTournaments),
        );
      }
      if (q.contains('quadra') || q.contains('arena') || q.contains('mapa') || q.contains('praia') || q.contains('spot')) {
        return const BeachyResponse(
          text: "🏖️ **Mapa de Quadras & Arenas:**\n\n"
              "Localize praias livres gratuitas e arenas com iluminação perto de você com navegação GPS direta (Google Maps / Waze).",
          action: BeachyAction(label: "Abrir Mapa 🗺️", type: BeachyActionType.openMap),
        );
      }
      if (q.contains('clube') || q.contains('comunidade') || q.contains('resenha') || q.contains('grupo')) {
        return const BeachyResponse(
          text: "👥 **Arenas & Comunidade:**\n\n"
              "Descubra as arenas parceiras, participe das resenhas em grupo e marque jogos com beachers da sua região.",
          action: BeachyAction(label: "Ver Comunidade 👥", type: BeachyActionType.openCommunity),
        );
      }
      if (q.contains('rede') && (q.contains('tocar') || q.contains('falta') || q.contains('contato'))) {
        return const BeachyResponse(
          text: "⚖️ **Regra Oficial : Tocar na rede**\n\n"
              "No Beach Tennis oficial, **é proibido tocar na rede** com o corpo, raquete ou vestuário enquanto o ponto estiver em disputa. Qualquer toque constitui falta e ponto imediato para a dupla adversária !",
          action: BeachyAction(label: "Entendido 👍", type: BeachyActionType.none),
        );
      }
      if (q.contains('no-ad') || q.contains('40-40') || q.contains('ouro') || q.contains('decisivo')) {
        return const BeachyResponse(
          text: "⚡ **Regra : Ponto de Ouro (No-Ad)**\n\n"
              "No Beach Tennis, não existe vantagem ! Em 40-40, o próximo ponto define o game (Ponto Decisivo). A dupla recebedora escolhe quem vai recepcionar o saque.",
          action: BeachyAction(label: "Entendido 👍", type: BeachyActionType.none),
        );
      }
      if (q.contains('guia') || q.contains('ajuda') || q.contains('como') || q.contains('onde')) {
        return const BeachyResponse(
          text: "🧭 **Relaxa, eu te guio em todo o BeachMatch!** 🏖️\n\n"
              "• 🏠 **Início:** Suas partidas, clima e perfil.\n"
              "• 🗺️ **Mapa:** Arenas e quadras por perto.\n"
              "• 🏆 **Torneios:** Calendário CBT/ITF e chaves ao vivo.\n"
              "• 👥 **Comunidade:** Atletas, arenas e resenhas.\n"
              "• 💬 **Mensagens:** Suas conversas privadas.\n"
              "• 👤 **Perfil:** Foto, categoria CBT, cidade e preferências.",
          action: BeachyAction(label: "Ver Perfil 👤", type: BeachyActionType.openProfile),
        );
      }
      return const BeachyResponse(
        text: "🏖️ **Sou o Beachy, seu guia oficial no BeachMatch!**\n\n"
            "Me pergunte sobre quadras, torneios, partidas ou regras oficiais!",
        action: BeachyAction(label: "Abrir Mapa 🗺️", type: BeachyActionType.openMap),
      );
    }

    // Fallback English
    return const BeachyResponse(
      text: "🏖️ **I'm Beachy, your official BeachMatch assistant!**\n\n"
          "How can I help you today?",
      action: BeachyAction(label: "Open Map 🗺️", type: BeachyActionType.openMap),
    );
  }

}
