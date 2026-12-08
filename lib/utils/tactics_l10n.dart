import 'package:flutter/widgets.dart';
import 'l10n_helper.dart';

/// Textes du Générateur de Tactique 3D en 5 langues (fr, en, es, it, pt).
class TL {
  static String of(BuildContext context, String key, {Map<String, String> args = const {}}) {
    return resolve(AppL10n.code(context), key, args: args);
  }

  static String resolve(String lang, String key, {Map<String, String> args = const {}}) {
    final entry = _t[key];
    if (entry == null) return key;
    var s = entry[lang] ?? entry['en'] ?? entry['fr'] ?? key;
    args.forEach((k, v) => s = s.replaceAll('{$k}', v));
    return s;
  }

  static const Map<String, Map<String, String>> _t = {
    // Accueil
    'home_title': {
      'fr': 'Générateur de Tactique 3D',
      'en': '3D Tactics Generator',
      'es': 'Generador de Táctica 3D',
      'it': 'Generatore di Tattica 3D',
      'pt': 'Gerador de Tática 3D',
    },
    'home_sub': {
      'fr': 'Prépare ton prochain match : une vidéo 3D sur-mesure avec ta paire et tes adversaires.',
      'en': 'Prepare your next match: a custom 3D video with your pair and your opponents.',
      'es': 'Prepara tu próximo partido: un vídeo 3D a medida con tu pareja y tus rivales.',
      'it': 'Prepara la tua prossima partita: un video 3D su misura con la tua coppia e gli avversari.',
      'pt': 'Prepare seu próximo jogo: um vídeo 3D sob medida com sua dupla e seus adversários.',
    },
    'home_cta': {
      'fr': 'Générer ma tactique',
      'en': 'Generate my tactic',
      'es': 'Generar mi táctica',
      'it': 'Genera la mia tattica',
      'pt': 'Gerar minha tática',
    },
    'home_history': {
      'fr': 'Mes tactiques',
      'en': 'My tactics',
      'es': 'Mis tácticas',
      'it': 'Le mie tattiche',
      'pt': 'Minhas táticas',
    },
    'login_needed': {
      'fr': 'Connecte-toi pour générer ta tactique 3D.',
      'en': 'Sign in to generate your 3D tactic.',
      'es': 'Inicia sesión para generar tu táctica 3D.',
      'it': 'Accedi per generare la tua tattica 3D.',
      'pt': 'Entre para gerar sua tática 3D.',
    },
    'bracket_cta': {
      'fr': 'Tactique 3D',
      'en': '3D Tactic',
      'es': 'Táctica 3D',
      'it': 'Tattica 3D',
      'pt': 'Tática 3D',
    },
    // Questionnaire
    'modal_title': {
      'fr': 'Ma tactique 3D',
      'en': 'My 3D tactic',
      'es': 'Mi táctica 3D',
      'it': 'La mia tattica 3D',
      'pt': 'Minha tática 3D',
    },
    'step_n': {
      'fr': 'Étape {n}/3',
      'en': 'Step {n}/3',
      'es': 'Paso {n}/3',
      'it': 'Passo {n}/3',
      'pt': 'Etapa {n}/3',
    },
    'format': {'fr': 'Format du match', 'en': 'Match format', 'es': 'Formato del partido', 'it': 'Formato della partita', 'pt': 'Formato da partida'},
    'fmt_dh': {'fr': 'Double Hommes · 1m80', 'en': "Men's Doubles · 1m80", 'es': 'Dobles Masculino · 1m80', 'it': 'Doppio Maschile · 1m80', 'pt': 'Duplas Masculino · 1m80'},
    'fmt_dd': {'fr': 'Double Dames · 1m70', 'en': "Women's Doubles · 1m70", 'es': 'Dobles Femenino · 1m70', 'it': 'Doppio Femminile · 1m70', 'pt': 'Duplas Feminino · 1m70'},
    'fmt_dx': {'fr': 'Double Mixte · 1m70', 'en': 'Mixed Doubles · 1m70', 'es': 'Dobles Mixto · 1m70', 'it': 'Doppio Misto · 1m70', 'pt': 'Duplas Misto · 1m70'},
    'your_pair': {'fr': 'Ta paire', 'en': 'Your pair', 'es': 'Tu pareja', 'it': 'La tua coppia', 'pt': 'Sua dupla'},
    'opp_pair': {'fr': 'Paire adverse', 'en': 'Opposing pair', 'es': 'Pareja rival', 'it': 'Coppia avversaria', 'pt': 'Dupla adversária'},
    'you': {'fr': 'Toi', 'en': 'You', 'es': 'Tú', 'it': 'Tu', 'pt': 'Você'},
    'partner': {'fr': 'Ton partenaire', 'en': 'Your partner', 'es': 'Tu compañero/a', 'it': 'Il tuo compagno/a', 'pt': 'Seu parceiro(a)'},
    'opp1': {'fr': 'Adversaire 1', 'en': 'Opponent 1', 'es': 'Rival 1', 'it': 'Avversario 1', 'pt': 'Adversário 1'},
    'opp2': {'fr': 'Adversaire 2', 'en': 'Opponent 2', 'es': 'Rival 2', 'it': 'Avversario 2', 'pt': 'Adversário 2'},
    'name_hint': {
      'fr': 'Tape un nom (suggestions BeachMatch, FFT, ITF)',
      'en': 'Type a name (BeachMatch, FFT, ITF suggestions)',
      'es': 'Escribe un nombre (sugerencias BeachMatch, FFT, ITF)',
      'it': 'Scrivi un nome (suggerimenti BeachMatch, FFT, ITF)',
      'pt': 'Digite um nome (sugestões BeachMatch, FFT, ITF)',
    },
    'side_label': {'fr': 'Côté', 'en': 'Side', 'es': 'Lado', 'it': 'Lato', 'pt': 'Lado'},
    'side_left': {'fr': 'Gauche', 'en': 'Left', 'es': 'Izquierda', 'it': 'Sinistra', 'pt': 'Esquerda'},
    'side_right': {'fr': 'Droite', 'en': 'Right', 'es': 'Derecha', 'it': 'Destra', 'pt': 'Direita'},
    'side_unknown': {'fr': '?', 'en': '?', 'es': '?', 'it': '?', 'pt': '?'},
    'hand_label': {'fr': 'Main', 'en': 'Hand', 'es': 'Mano', 'it': 'Mano', 'pt': 'Mão'},
    'hand_right': {'fr': 'Droitier', 'en': 'Right-handed', 'es': 'Diestro', 'it': 'Destrorso', 'pt': 'Destro'},
    'hand_left': {'fr': 'Gaucher', 'en': 'Left-handed', 'es': 'Zurdo', 'it': 'Mancino', 'pt': 'Canhoto'},
    'hand_unknown': {'fr': '?', 'en': '?', 'es': '?', 'it': '?', 'pt': '?'},
    'conditions': {'fr': 'Conditions de jeu', 'en': 'Playing conditions', 'es': 'Condiciones de juego', 'it': 'Condizioni di gioco', 'pt': 'Condições de jogo'},
    'cond_calm': {'fr': '☀️ Extérieur calme', 'en': '☀️ Calm outdoor', 'es': '☀️ Exterior sin viento', 'it': '☀️ Esterno senza vento', 'pt': '☀️ Ao ar livre sem vento'},
    'cond_wind': {'fr': '💨 Vent', 'en': '💨 Windy', 'es': '💨 Viento', 'it': '💨 Vento', 'pt': '💨 Vento'},
    'cond_indoor': {'fr': '🏠 Indoor', 'en': '🏠 Indoor', 'es': '🏠 Indoor', 'it': '🏠 Indoor', 'pt': '🏠 Indoor'},
    'our_strengths': {'fr': 'Points forts de votre paire', 'en': "Your pair's strengths", 'es': 'Puntos fuertes de vuestra pareja', 'it': 'Punti di forza della vostra coppia', 'pt': 'Pontos fortes da sua dupla'},
    'st_power': {'fr': '🔥 Puissance / Smash', 'en': '🔥 Power / Smash', 'es': '🔥 Potencia / Remate', 'it': '🔥 Potenza / Smash', 'pt': '🔥 Força / Smash'},
    'st_defense': {'fr': '🧱 Défense / Lobs', 'en': '🧱 Defense / Lobs', 'es': '🧱 Defensa / Globos', 'it': '🧱 Difesa / Pallonetti', 'pt': '🧱 Defesa / Lobs'},
    'st_serve': {'fr': '🎯 Service tactique', 'en': '🎯 Tactical serve', 'es': '🎯 Saque táctico', 'it': '🎯 Servizio tattico', 'pt': '🎯 Saque tático'},
    'st_net': {'fr': '⚡ Jeu rapide au filet', 'en': '⚡ Fast net play', 'es': '⚡ Juego rápido en la red', 'it': '⚡ Gioco rapido a rete', 'pt': '⚡ Jogo rápido na rede'},
    'our_weaknesses': {'fr': 'Points faibles de votre paire', 'en': "Your pair's weaknesses", 'es': 'Puntos débiles de vuestra pareja', 'it': 'Punti deboli della vostra coppia', 'pt': 'Pontos fracos da sua dupla'},
    'wk_backhand': {'fr': '🛡️ Revers fragile', 'en': '🛡️ Weak backhand', 'es': '🛡️ Revés frágil', 'it': '🛡️ Rovescio debole', 'pt': '🛡️ Backhand frágil'},
    'wk_lobs': {'fr': '🎈 Gênés par les lobs', 'en': '🎈 Struggling vs lobs', 'es': '🎈 Sufriendo con globos', 'it': '🎈 In difficoltà sui lob', 'pt': '🎈 Dificuldade com lobs'},
    'wk_return': {'fr': '🎾 Retour irrégulier', 'en': '🎾 Shaky return', 'es': '🎾 Resto irregular', 'it': '🎾 Risposta incerta', 'pt': '🎾 Devolução irregular'},
    'wk_net': {'fr': '⚡ Débordés au filet', 'en': '⚡ Exposed at net', 'es': '⚡ Superados en la red', 'it': '⚡ Esposti a rete', 'pt': '⚡ Expostos na rede'},
    'wk_middle': {'fr': '🎯 Zone du milieu ouverte', 'en': '🎯 Open middle zone', 'es': '🎯 Centro abierto', 'it': '🎯 Centro scoperto', 'pt': '🎯 Meio aberto'},
    'opp_known': {'fr': 'Ce que vous savez des adversaires', 'en': 'What you know about the opponents', 'es': 'Lo que sabéis de los rivales', 'it': 'Cosa sapete degli avversari', 'pt': 'O que vocês sabem dos adversários'},
    'op_unknown': {'fr': '❓ Je ne les connais pas', 'en': "❓ I don't know them", 'es': '❓ No los conozco', 'it': '❓ Non li conosco', 'pt': '❓ Não os conheço'},
    'op_favorites': {'fr': '🏆 Favoris / mieux classés', 'en': '🏆 Favorites / higher ranked', 'es': '🏆 Favoritos / mejor clasificados', 'it': '🏆 Favoriti / meglio classificati', 'pt': '🏆 Favoritos / melhor ranqueados'},
    'op_smash': {'fr': '💥 Gros smasheur', 'en': '💥 Heavy smasher', 'es': '💥 Gran rematador', 'it': '💥 Grande smashatore', 'pt': '💥 Grande smashador'},
    'op_serve': {'fr': '🎯 Gros service', 'en': '🎯 Big serve', 'es': '🎯 Gran saque', 'it': '🎯 Grande servizio', 'pt': '🎯 Grande saque'},
    'op_lobs': {'fr': '🎈 Beaucoup de lobs', 'en': '🎈 Lots of lobs', 'es': '🎈 Muchos globos', 'it': '🎈 Molti pallonetti', 'pt': '🎈 Muitos lobs'},
    'op_fragile': {'fr': '⚠️ Un joueur plus fragile', 'en': '⚠️ One weaker player', 'es': '⚠️ Un jugador más débil', 'it': '⚠️ Un giocatore più fragile', 'pt': '⚠️ Um jogador mais fraco'},
    'note_hint': {'fr': 'Note libre (optionnel)', 'en': 'Free note (optional)', 'es': 'Nota libre (opcional)', 'it': 'Nota libera (opzionale)', 'pt': 'Nota livre (opcional)'},
    'choose_depth': {'fr': 'Choisis ta tactique 3D', 'en': 'Choose your 3D tactic', 'es': 'Elige tu táctica 3D', 'it': 'Scegli la tua tattica 3D', 'pt': 'Escolha sua tática 3D'},
    'd1_title': {'fr': '⚡ 1 schéma · Express', 'en': '⚡ 1 pattern · Express', 'es': '⚡ 1 esquema · Exprés', 'it': '⚡ 1 schema · Express', 'pt': '⚡ 1 esquema · Expresso'},
    'd1_sub': {'fr': 'La clé n°1 du match', 'en': 'The #1 key of the match', 'es': 'La clave n.º 1 del partido', 'it': 'La chiave n°1 della partita', 'pt': 'A chave nº 1 do jogo'},
    'd2_title': {'fr': '🎯 2 schémas · Essentiel', 'en': '🎯 2 patterns · Essential', 'es': '🎯 2 esquemas · Esencial', 'it': '🎯 2 schemi · Essenziale', 'pt': '🎯 2 esquemas · Essencial'},
    'd2_sub': {'fr': 'Votre service + votre retour', 'en': 'Your serve + your return', 'es': 'Vuestro saque + vuestro resto', 'it': 'Il vostro servizio + la vostra risposta', 'pt': 'Seu saque + sua devolução'},
    'd3_title': {'fr': '🔥 3 schémas · Stratégique', 'en': '🔥 3 patterns · Strategic', 'es': '🔥 3 esquemas · Estratégico', 'it': '🔥 3 schemi · Strategico', 'pt': '🔥 3 esquemas · Estratégico'},
    'd3_sub': {'fr': 'Service + retour + contre le point fort adverse', 'en': 'Serve + return + counter their strength', 'es': 'Saque + resto + contra su punto fuerte', 'it': 'Servizio + risposta + contro il loro punto forte', 'pt': 'Saque + devolução + contra o ponto forte deles'},
    'd4_title': {'fr': '🏆 4 schémas · Plan complet', 'en': '🏆 4 patterns · Full plan', 'es': '🏆 4 esquemas · Plan completo', 'it': '🏆 4 schemi · Piano completo', 'pt': '🏆 4 esquemas · Plano completo'},
    'd4_sub': {'fr': 'Les 4 rotations + les 3 règles d\'or (recommandé)', 'en': 'The 4 rotations + the 3 golden rules (recommended)', 'es': 'Las 4 rotaciones + las 3 reglas de oro (recomendado)', 'it': 'Le 4 rotazioni + le 3 regole d\'oro (consigliato)', 'pt': 'As 4 rotações + as 3 regras de ouro (recomendado)'},
    'wait_about': {'fr': 'Attente ~{s}', 'en': 'Wait ~{s}', 'es': 'Espera ~{s}', 'it': 'Attesa ~{s}', 'pt': 'Espera ~{s}'},
    'video_lang': {'fr': 'Langue de la vidéo', 'en': 'Video language', 'es': 'Idioma del vídeo', 'it': 'Lingua del video', 'pt': 'Idioma do vídeo'},
    'generate': {'fr': '🎬 Générer ma tactique 3D (~{s})', 'en': '🎬 Generate my 3D tactic (~{s})', 'es': '🎬 Generar mi táctica 3D (~{s})', 'it': '🎬 Genera la mia tattica 3D (~{s})', 'pt': '🎬 Gerar minha tática 3D (~{s})'},
    'next': {'fr': 'Suivant', 'en': 'Next', 'es': 'Siguiente', 'it': 'Avanti', 'pt': 'Próximo'},
    'back': {'fr': 'Retour', 'en': 'Back', 'es': 'Atrás', 'it': 'Indietro', 'pt': 'Voltar'},
    'need_names': {'fr': 'Renseigne au moins un prénom pour chaque joueur.', 'en': 'Enter at least a first name for each player.', 'es': 'Indica al menos un nombre para cada jugador.', 'it': 'Inserisci almeno un nome per ogni giocatore.', 'pt': 'Informe pelo menos um nome para cada jogador.'},
    // Progression
    'prog_title': {'fr': 'Ta tactique 3D se prépare…', 'en': 'Your 3D tactic is being prepared…', 'es': 'Tu táctica 3D se está preparando…', 'it': 'La tua tattica 3D è in preparazione…', 'pt': 'Sua tática 3D está sendo preparada…'},
    'stage_queued': {'fr': 'En file d\'attente', 'en': 'Queued', 'es': 'En cola', 'it': 'In coda', 'pt': 'Na fila'},
    'stage_analyzing': {'fr': 'Analyse des 4 joueurs', 'en': 'Analyzing the 4 players', 'es': 'Analizando a los 4 jugadores', 'it': 'Analisi dei 4 giocatori', 'pt': 'Analisando os 4 jogadores'},
    'stage_voice': {'fr': 'Voix & consignes', 'en': 'Voice & instructions', 'es': 'Voz e instrucciones', 'it': 'Voce e istruzioni', 'pt': 'Voz e instruções'},
    'stage_rendering': {'fr': 'Construction 3D', 'en': '3D rendering', 'es': 'Construcción 3D', 'it': 'Costruzione 3D', 'pt': 'Construção 3D'},
    'stage_uploading': {'fr': 'Finalisation', 'en': 'Finalizing', 'es': 'Finalizando', 'it': 'Finalizzazione', 'pt': 'Finalizando'},
    'continue_app': {'fr': 'Continuer dans l\'app (notif dès que c\'est prêt)', 'en': 'Keep using the app (notified when ready)', 'es': 'Seguir en la app (aviso cuando esté listo)', 'it': 'Continua nell\'app (notifica quando è pronto)', 'pt': 'Continuar no app (aviso quando estiver pronto)'},
    // Lecteur
    'share_link': {'fr': 'Partager le lien', 'en': 'Share the link', 'es': 'Compartir el enlace', 'it': 'Condividi il link', 'pt': 'Compartilhar o link'},
    'send_video': {'fr': 'Envoyer la vidéo', 'en': 'Send the video', 'es': 'Enviar el vídeo', 'it': 'Invia il video', 'pt': 'Enviar o vídeo'},
    'golden_rules': {'fr': 'Les 3 règles d\'or', 'en': 'The 3 golden rules', 'es': 'Las 3 reglas de oro', 'it': 'Le 3 regole d\'oro', 'pt': 'As 3 regras de ouro'},
    'available_days': {'fr': 'Vidéo disponible {d} jour(s)', 'en': 'Video available {d} more day(s)', 'es': 'Vídeo disponible {d} día(s)', 'it': 'Video disponibile {d} giorno/i', 'pt': 'Vídeo disponível por {d} dia(s)'},
    'expired': {'fr': 'Cette vidéo n\'est plus disponible (5 jours). Les 3 règles d\'or restent ci-dessous.', 'en': 'This video is no longer available (5 days). The 3 golden rules remain below.', 'es': 'Este vídeo ya no está disponible (5 días). Las 3 reglas de oro siguen abajo.', 'it': 'Questo video non è più disponibile (5 giorni). Le 3 regole d\'oro restano qui sotto.', 'pt': 'Este vídeo não está mais disponível (5 dias). As 3 regras de ouro continuam abaixo.'},
    'regenerate': {'fr': 'Régénérer', 'en': 'Regenerate', 'es': 'Regenerar', 'it': 'Rigenera', 'pt': 'Gerar de novo'},
    'error_msg': {'fr': 'La génération a échoué. Réessaie dans un instant.', 'en': 'Generation failed. Please try again shortly.', 'es': 'La generación falló. Inténtalo de nuevo en un momento.', 'it': 'Generazione non riuscita. Riprova tra poco.', 'pt': 'A geração falhou. Tente novamente em instantes.'},
    'history_title': {'fr': 'Mes tactiques', 'en': 'My tactics', 'es': 'Mis tácticas', 'it': 'Le mie tattiche', 'pt': 'Minhas táticas'},
    'empty_history': {'fr': 'Aucune tactique pour le moment. Génère ta première tactique 3D !', 'en': 'No tactics yet. Generate your first 3D tactic!', 'es': 'Aún no hay tácticas. ¡Genera tu primera táctica 3D!', 'it': 'Nessuna tattica per ora. Genera la tua prima tattica 3D!', 'pt': 'Nenhuma tática ainda. Gere sua primeira tática 3D!'},
    'status_generating': {'fr': 'En cours…', 'en': 'In progress…', 'es': 'En curso…', 'it': 'In corso…', 'pt': 'Em andamento…'},
    'status_archived': {'fr': 'Archivé', 'en': 'Archived', 'es': 'Archivado', 'it': 'Archiviato', 'pt': 'Arquivado'},
    'share_msg': {
      'fr': '🎬 Voici notre plan de match en 3D pour {match} !\n👉 {url}\n\nCrée le tien gratuitement sur BeachMatch :',
      'en': '🎬 Here is our 3D match plan for {match}!\n👉 {url}\n\nCreate yours for free on BeachMatch:',
      'es': '🎬 ¡Este es nuestro plan de partido en 3D para {match}!\n👉 {url}\n\nCrea el tuyo gratis en BeachMatch:',
      'it': '🎬 Ecco il nostro piano di gara in 3D per {match}!\n👉 {url}\n\nCrea il tuo gratis su BeachMatch:',
      'pt': '🎬 Aqui está nosso plano de jogo em 3D para {match}!\n👉 {url}\n\nCrie o seu grátis no BeachMatch:',
    },
  };
}
