import 'dart:ui';
import 'package:flutter/material.dart';
import '../../../models/tournament_bracket_model.dart';
import '../../../models/tactical_video.dart';
import '../../../theme/colors.dart';
import '../../../utils/tactics_l10n.dart';
import '../../tactics/tactics_generator_modal.dart';
import 'bracket_pair_row.dart';
import 'bracket_pair_slot.dart';

/// Carte de match officielle dans le tableau du tournoi (Principal ou Consolante)
/// avec Glassmorphism, statut dynamique, attribution de terrain, bouton d'appel,
/// affichage du score et actions JAT ultra-rapides.
class BracketMatchCard extends StatelessWidget {
  final BracketMatch match;
  final TournamentBracket bracket;
  final bool isConsolation;
  final bool isJat;
  final BracketPairSlot? selectedSwapSlot;
  final void Function({
    required int court,
    required String roundName,
    required String pair1Name,
    required String pair2Name,
  })? onBroadcastCourtCall;
  final VoidCallback? onQuickScore;
  final VoidCallback? onManualEdit;
  final void Function(BracketPairSlot slot)? onSwapSlotSelected;
  final VoidCallback? onSwapSlotCleared;
  final void Function({
    required BracketPairSlot source,
    required BracketPairSlot target,
    required TournamentBracket bracket,
  })? onExecuteSwap;

  const BracketMatchCard({
    super.key,
    required this.match,
    required this.bracket,
    this.isConsolation = false,
    this.isJat = false,
    this.selectedSwapSlot,
    this.onBroadcastCourtCall,
    this.onQuickScore,
    this.onManualEdit,
    this.onSwapSlotSelected,
    this.onSwapSlotCleared,
    this.onExecuteSwap,
  });

  @override
  Widget build(BuildContext context) {
    final borderColor = match.isCompleted
        ? Colors.greenAccent.withValues(alpha: 0.45)
        : (match.isInProgress
            ? AppColors.gold.withValues(alpha: 0.7)
            : Colors.white.withValues(alpha: 0.16));

    final isByeMatch = match.isBye;

    if (isByeMatch) {
      final realPair = match.pair1?.isBye == false
          ? match.pair1
          : (match.pair2?.isBye == false ? match.pair2 : null);
      final seedText = realPair?.seed != null ? " [TS${realPair!.seed}]" : "";
      final name = realPair?.displayName ?? "EXEMPT";
      return Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.03),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                match.roundName,
                style: const TextStyle(
                  color: Colors.white54,
                  fontSize: 9.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                "$name$seedText qualifié d'office",
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: AppColors.gold.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: AppColors.gold.withValues(alpha: 0.3), width: 0.8),
              ),
              child: const Text(
                "EXEMPT",
                style: TextStyle(
                  color: AppColors.gold,
                  fontSize: 9,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            decoration: BoxDecoration(
              color: match.isInProgress
                  ? AppColors.gold.withValues(alpha: 0.08)
                  : Colors.black.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: borderColor,
                width: 1.2,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Bandeau Statut & Court & Score
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.04),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(13)),
                    border: Border(
                      bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: match.isCompleted
                              ? Colors.greenAccent.withValues(alpha: 0.2)
                              : (match.isInProgress
                                  ? AppColors.gold.withValues(alpha: 0.2)
                                  : Colors.white.withValues(alpha: 0.08)),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          match.isCompleted
                              ? "TERMINÉ"
                              : (match.isInProgress ? "EN COURS" : "À VENIR"),
                          style: TextStyle(
                            color: match.isCompleted
                                ? Colors.greenAccent
                                : (match.isInProgress ? AppColors.gold : Colors.white60),
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      if (match.court != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.blueAccent.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                                color: Colors.blueAccent.withValues(alpha: 0.4), width: 0.8),
                          ),
                          child: Text(
                            "TERRAIN ${match.court}",
                            style: const TextStyle(
                              color: Colors.blueAccent,
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                      const Spacer(),
                      // Bouton Tactique 3D (pré-rempli dès que les 2 paires sont connues)
                      if (match.pair1 != null &&
                          match.pair2 != null &&
                          !match.pair1!.isBye &&
                          !match.pair2!.isBye &&
                          match.pair1!.player1Name.trim().isNotEmpty &&
                          match.pair2!.player1Name.trim().isNotEmpty) ...[
                        InkWell(
                          onTap: () {
                            final cat = bracket.category.toLowerCase();
                            final fmt = (cat.contains('dame') || cat.contains('fem') || cat.contains('dd'))
                                ? 'dd'
                                : (cat.contains('mix') || cat.contains('dx'))
                                    ? 'dx'
                                    : 'dh';
                            final p1 = match.pair1!;
                            final p2 = match.pair2!;
                            final players = <TacticalPlayerInput>[
                              TacticalPlayerInput(
                                displayName: p1.player1Name.trim(),
                                rank: p1.player1Rank > 0 ? '${p1.player1Rank}' : '',
                                circuit: 'FFT',
                                side: 'left',
                              ),
                              TacticalPlayerInput(
                                displayName: p1.player2Name.trim(),
                                rank: p1.player2Rank > 0 ? '${p1.player2Rank}' : '',
                                circuit: 'FFT',
                                side: 'right',
                              ),
                              TacticalPlayerInput(
                                displayName: p2.player1Name.trim(),
                                rank: p2.player1Rank > 0 ? '${p2.player1Rank}' : '',
                                circuit: 'FFT',
                              ),
                              TacticalPlayerInput(
                                displayName: p2.player2Name.trim(),
                                rank: p2.player2Rank > 0 ? '${p2.player2Rank}' : '',
                                circuit: 'FFT',
                              ),
                            ];
                            TacticsGeneratorModal.show(
                              context,
                              initialFormat: fmt,
                              initialPlayers: players,
                              tournamentId: bracket.tournamentId,
                            );
                          },
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                            margin: const EdgeInsets.only(right: 5),
                            decoration: BoxDecoration(
                              color: AppColors.primaryLight.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: AppColors.primaryLight.withValues(alpha: 0.5), width: 0.8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text('🎬', style: TextStyle(fontSize: 9.5)),
                                const SizedBox(width: 3),
                                Text(
                                  TL.of(context, 'bracket_cta'),
                                  style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      // Score (si match terminé) - Cliquable par le JAT pour modification rapide
                      if (match.score != null)
                        InkWell(
                          onTap: isJat && !isByeMatch ? onQuickScore : null,
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.gold.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                  color: AppColors.gold.withValues(alpha: 0.5), width: 0.8),
                            ),
                            child: Text(
                              match.score!,
                              style: const TextStyle(
                                color: AppColors.gold,
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                      // Bouton Action JAT Express (Saisir Score ou Modifier)
                      if (isJat && !isByeMatch) ...[
                        const SizedBox(width: 5),
                        InkWell(
                          onTap: onQuickScore,
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  AppColors.gold.withValues(alpha: 0.95),
                                  AppColors.gold,
                                ],
                              ),
                              borderRadius: BorderRadius.circular(6),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.gold.withValues(alpha: 0.3),
                                  blurRadius: 4,
                                  spreadRadius: 0.5,
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.bolt_rounded, size: 11, color: Colors.black),
                                const SizedBox(width: 2),
                                Text(
                                  match.isCompleted ? "Modifier" : "Saisir",
                                  style: const TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.black,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        IconButton(
                          icon: const Icon(Icons.edit_note, color: Colors.white70, size: 17),
                          tooltip: "Saisie libre JAT",
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: onManualEdit,
                        ),
                      ],
                    ],
                  ),
                ),

                // Paires 1 et 2
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Column(
                    children: [
                      BracketPairRow(
                        pair: match.pair1,
                        isWinner: match.winnerId == match.pair1?.id,
                        isCompleted: match.isCompleted,
                        fallbackLabel: "Paire 1",
                        match: match,
                        slot: 1,
                        bracket: bracket,
                        isJat: isJat,
                        selectedSwapSlot: selectedSwapSlot,
                        onSwapSlotSelected: onSwapSlotSelected,
                        onSwapSlotCleared: onSwapSlotCleared,
                        onExecuteSwap: onExecuteSwap,
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 4),
                        child: Divider(color: Colors.white10, height: 1),
                      ),
                      BracketPairRow(
                        pair: match.pair2,
                        isWinner: match.winnerId == match.pair2?.id,
                        isCompleted: match.isCompleted,
                        fallbackLabel: isByeMatch ? "EXEMPT (BYE)" : "Paire 2",
                        match: match,
                        slot: 2,
                        bracket: bracket,
                        isJat: isJat,
                        selectedSwapSlot: selectedSwapSlot,
                        onSwapSlotSelected: onSwapSlotSelected,
                        onSwapSlotCleared: onSwapSlotCleared,
                        onExecuteSwap: onExecuteSwap,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
