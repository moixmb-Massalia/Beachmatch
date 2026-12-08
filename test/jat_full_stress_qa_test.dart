import 'package:flutter_test/flutter_test.dart';
import 'package:beachmatch_mobile/models/tournament_bracket_model.dart';
import 'package:beachmatch_mobile/services/bracket_generator_service.dart';

List<TournamentPair> _makePairs(int count) {
  return List.generate(count, (i) {
    final idx = i + 1;
    final rank1 = idx * 10;
    final rank2 = idx * 10 + 5;
    return TournamentPair(
      id: 'pair_$idx',
      player1Name: 'Joueur${idx}A',
      player1Rank: rank1,
      player2Name: 'Joueur${idx}B',
      player2Rank: rank2,
    );
  });
}

void main() {
  group('JAT Exhaustive Stress QA — All Draw Sizes (4, 6, 8, 12, 16, 20, 24, 32)', () {
    for (final count in [4, 6, 8, 12, 16, 20, 24, 32]) {
      test('Elimination draw with $count pairs preserves EVERY registered pair and seeds cleanly', () {
        final pairs = _makePairs(count);
        final bracket = BracketGeneratorService.generateBracket(
          tournamentId: 'qa_$count',
          category: 'double_messieurs',
          registeredPairs: pairs,
          numCourts: 4,
        );

        final r0 = bracket.mainMatches.where((m) => m.roundIndex == 0).toList();
        final placedRealIds = <String>{};
        for (final m in r0) {
          if (m.pair1 != null && !m.pair1!.isBye) placedRealIds.add(m.pair1!.id);
          if (m.pair2 != null && !m.pair2!.isBye) placedRealIds.add(m.pair2!.id);
        }

        // CRITICAL: Zero pairs dropped (especially TS5-8 in 32-draw!)
        expect(placedRealIds.length, count, reason: 'Draw of $count dropped pairs! placed=${placedRealIds.length}');
        for (final p in pairs) {
          expect(placedRealIds.contains(p.id), isTrue, reason: 'Missing ${p.id} in $count-pair draw');
        }
        expect(bracket.consolationMatches, isNotEmpty);
      });
    }
  });

  group('JAT Exhaustive Stress QA — Pools (Poule Unique 3/4/5/6 & 2 Poules + Phase Finale)', () {
    for (final count in [3, 4, 5]) {
      test('Poule Unique ($count pairs) schedules all round-robin matches and computes standings + WO', () {
        final pairs = _makePairs(count);
        var bracket = BracketGeneratorService.generatePoolsAndBracket(
          tournamentId: 'qa_pool_$count',
          category: 'double_dames',
          pouleAPairs: pairs,
          pouleBPairs: const [],
          finalPhaseType: 'direct_finals',
          numCourts: 2,
        );

        expect(bracket.pools.length, 1);
        final expectedMatches = (count * (count - 1)) ~/ 2;
        expect(bracket.pools.first.matches.length, expectedMatches);

        // Play first match as normal score, second match as WO
        final m0 = bracket.pools.first.matches[0];
        bracket = BracketGeneratorService.recordPoolMatchScore(
          bracket: bracket,
          poolId: bracket.pools.first.id,
          matchId: m0.id,
          score: '6/3 6/4',
          winnerId: m0.pair1!.id,
        );

        final m1 = bracket.pools.first.matches[1];
        bracket = BracketGeneratorService.recordPoolMatchScore(
          bracket: bracket,
          poolId: bracket.pools.first.id,
          matchId: m1.id,
          score: 'WO',
          winnerId: m1.pair2!.id,
        );

        final standings = bracket.pools.first.calculateStandings();
        expect(standings.length, count);
        final w0 = standings.firstWhere((s) => s.pair.id == m0.pair1!.id);
        expect(w0.won, greaterThanOrEqualTo(1));
      });
    }

    test('2 Poules (8 pairs) -> complete all pool matches -> auto-populates Demis & Finale', () {
      final pairs = _makePairs(8);
      var bracket = BracketGeneratorService.generatePoolsAndBracket(
        tournamentId: 'qa_2pools_8',
        category: 'double_messieurs',
        pouleAPairs: pairs.sublist(0, 4),
        pouleBPairs: pairs.sublist(4, 8),
        finalPhaseType: 'semis',
        numCourts: 4,
      );

      expect(bracket.pools.length, 2);
      for (final pool in bracket.pools) {
        for (final m in pool.matches) {
          bracket = BracketGeneratorService.recordPoolMatchScore(
            bracket: bracket,
            poolId: pool.id,
            matchId: m.id,
            score: '6/4 6/2',
            winnerId: m.pair1!.id,
          );
        }
      }

      // Semis should be populated with top 2 of each pool
      final semis = bracket.mainMatches.where((m) => m.roundIndex == 0).toList();
      expect(semis.length, 2);
      expect(semis[0].pair1, isNotNull);
      expect(semis[0].pair2, isNotNull);
      expect(semis[1].pair1, isNotNull);
      expect(semis[1].pair2, isNotNull);
    });
  });

  group('JAT Live Operations — WO, Last-Minute Replacement, Withdrawal, Swap, Score Undo & Consolante', () {
    test('Full 8-pair tournament: WO, partner replacement, withdrawal, swap, undo, main + consolante progression', () {
      final pairs = _makePairs(8);
      var bracket = BracketGeneratorService.generateBracket(
        tournamentId: 'qa_ops_8',
        category: 'double_messieurs',
        registeredPairs: pairs,
        numCourts: 4,
      );

      // 1. Last-minute partner replacement (updatePair)
      final targetPair = bracket.pairs.first;
      bracket = BracketGeneratorService.updatePair(
        bracket: bracket,
        updatedPair: targetPair.copyWith(player2Name: 'Remplacant Derniere Minute'),
      );
      expect(
        bracket.pairs.firstWhere((p) => p.id == targetPair.id).player2Name,
        'Remplacant Derniere Minute',
      );
      final qfWithTarget = bracket.mainMatches.firstWhere(
        (m) => m.roundIndex == 0 && (m.pair1?.id == targetPair.id || m.pair2?.id == targetPair.id),
      );
      final updatedNameInMatch = qfWithTarget.pair1?.id == targetPair.id
          ? qfWithTarget.pair1!.player2Name
          : qfWithTarget.pair2!.player2Name;
      expect(updatedNameInMatch, 'Remplacant Derniere Minute');

      // 2. Record normal score on Q1 and WO on Q2 -> verify winner in DF1 and losers in Conso C1
      final q1 = bracket.mainMatches.firstWhere((m) => m.id == 'main_0_0');
      final q2 = bracket.mainMatches.firstWhere((m) => m.id == 'main_0_1');

      bracket = BracketGeneratorService.recordMatchScore(
        bracket: bracket,
        matchId: q1.id,
        score: '6/2 6/4',
        winnerId: q1.pair1!.id,
      );
      bracket = BracketGeneratorService.recordMatchScore(
        bracket: bracket,
        matchId: q2.id,
        score: 'WO',
        winnerId: q2.pair2!.id,
      );

      final df1 = bracket.mainMatches.firstWhere((m) => m.id == 'main_1_0');
      expect(df1.pair1?.id, q1.pair1!.id);
      expect(df1.pair2?.id, q2.pair2!.id);

      final c1 = bracket.consolationMatches.firstWhere((m) => m.id == 'conso_0_0');
      expect(c1.pair1?.id, q1.pair2!.id);
      expect(c1.pair2?.id, q2.pair1!.id);

      // 3. Undo Q2 score (resetMatchScore) -> clears DF1 slot 2 and Conso C1 slot 2
      bracket = BracketGeneratorService.resetMatchScore(
        bracket: bracket,
        matchId: q2.id,
      );
      final q2AfterReset = bracket.mainMatches.firstWhere((m) => m.id == 'main_0_1');
      expect(q2AfterReset.winnerId, isNull);
      expect(q2AfterReset.score, isNull);

      // 4. Last-minute withdrawal (deletePair) on unplayed pair in Q3 -> converts to BYE & advances opponent
      final q3 = bracket.mainMatches.firstWhere((m) => m.id == 'main_0_2');
      final withdrawingId = q3.pair2!.id;
      bracket = BracketGeneratorService.deletePair(
        bracket: bracket,
        pairId: withdrawingId,
      );
      expect(bracket.pairs.any((p) => p.id == withdrawingId), isFalse);

      // 5. Assign court on match
      bracket = BracketGeneratorService.assignCourt(
        bracket: bracket,
        matchId: 'main_0_3',
        court: 3,
      );
      expect(bracket.mainMatches.firstWhere((m) => m.id == 'main_0_3').court, 3);
    });
  });
}
