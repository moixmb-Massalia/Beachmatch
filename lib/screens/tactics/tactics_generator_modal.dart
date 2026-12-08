import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/tactical_video.dart';
import '../../providers/app_state.dart';
import '../../services/tactical_video_service.dart';
import '../../theme/colors.dart';
import '../../utils/l10n_helper.dart';
import '../../utils/tactics_l10n.dart';
import 'tactical_video_player_screen.dart';

/// Questionnaire en 3 étapes pour générer une tactique 3D (UX/UI Stadium Glass).
class TacticsGeneratorModal extends StatefulWidget {
  final String? initialFormat; // dh | dd | dx
  final List<TacticalPlayerInput>? initialPlayers; // 4 joueurs : toi, partenaire, adv1, adv2
  final bool initialIsIndoor;
  final String? tournamentId;

  const TacticsGeneratorModal({
    super.key,
    this.initialFormat,
    this.initialPlayers,
    this.initialIsIndoor = false,
    this.tournamentId,
  });

  static Future<void> show(
    BuildContext context, {
    String? initialFormat,
    List<TacticalPlayerInput>? initialPlayers,
    bool initialIsIndoor = false,
    String? tournamentId,
  }) {
    if (FirebaseAuth.instance.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(TL.of(context, 'login_needed'))));
      return Future.value();
    }
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TacticsGeneratorModal(
        initialFormat: initialFormat,
        initialPlayers: initialPlayers,
        initialIsIndoor: initialIsIndoor,
        tournamentId: tournamentId,
      ),
    );
  }

  @override
  State<TacticsGeneratorModal> createState() => _TacticsGeneratorModalState();
}

class _TacticsGeneratorModalState extends State<TacticsGeneratorModal> {
  static const _card = Color(0xFF152033);
  static const _emerald = Color(0xFF10B981);

  int _step = 1;
  String _format = 'dx';
  String _conditions = 'calm';
  int _schemaCount = 4;
  String _lang = 'fr';
  bool _langInit = false;
  bool _submitting = false;

  late final List<TacticalPlayerInput> _players;
  late final List<TextEditingController> _ctrls;
  final Set<String> _strengths = {};
  final Set<String> _weaknesses = {};
  final Set<String> _oppTraits = {};
  final TextEditingController _noteCtrl = TextEditingController();

  int _activeField = -1;
  bool _searching = false;
  List<PlayerSuggestion> _suggestions = [];
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    unawaited(TacticalVideoService.warmUpSearch());
    _format = widget.initialFormat ?? 'dx';
    if (widget.initialIsIndoor) _conditions = 'indoor';
    final init = widget.initialPlayers;
    _players = List.generate(4, (i) {
      if (init != null && i < init.length) return init[i];
      return TacticalPlayerInput(side: i == 0 ? 'left' : (i == 1 ? 'right' : 'any'));
    });
    _ctrls = _players.map((p) => TextEditingController(text: p.displayName)).toList();

    if (_players[0].displayName.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final u = context.read<AppState>().currentUser;
        if (u != null && _ctrls[0].text.isEmpty) {
          final name = u.displayName.trim();
          setState(() {
            _ctrls[0].text = name;
            _players[0].displayName = name;
            _players[0].firstName = (u.firstName ?? '').trim();
            _players[0].lastName = (u.lastName ?? '').trim();
            _players[0].rank = (u.ranking ?? '').toString();
            _players[0].userId = u.id;
            final pos = AppL10n.normalizePositionId(u.preferredPosition);
            if (pos == 'LEFT') {
              _players[0].side = 'left';
              _players[1].side = 'right';
            } else if (pos == 'RIGHT') {
              _players[0].side = 'right';
              _players[1].side = 'left';
            }
          });
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_langInit) {
      _lang = AppL10n.code(context);
      _langInit = true;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    for (final c in _ctrls) {
      c.dispose();
    }
    _noteCtrl.dispose();
    super.dispose();
  }

  String get _genderFilter {
    if (_format == 'dh') return 'M';
    if (_format == 'dd') return 'F';
    return '';
  }

  void _onNameChanged(int idx, String text) {
    _players[idx].displayName = text;
    // Saisie libre : réinitialise la correspondance base précédente
    _players[idx]
      ..firstName = ''
      ..lastName = ''
      ..rank = ''
      ..circuit = ''
      ..userId = null;
    _activeField = idx;
    _debounce?.cancel();
    if (text.trim().length < 2) {
      setState(() {
        _searching = false;
        _suggestions = [];
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 220), () async {
      final res = await TacticalVideoService.searchPlayers(text, gender: _genderFilter);
      if (!mounted || _activeField != idx) return;
      setState(() {
        _searching = false;
        _suggestions = res.take(8).toList();
      });
    });
  }

  void _pickSuggestion(int idx, PlayerSuggestion s) {
    setState(() {
      _ctrls[idx].text = s.displayName;
      _players[idx]
        ..displayName = s.displayName
        ..firstName = s.firstName
        ..lastName = s.lastName
        ..rank = s.rank
        ..circuit = s.circuit
        ..userId = s.circuit == 'BEACHMATCH' ? s.id : null;
      final pos = AppL10n.normalizePositionId(s.preferredPosition);
      if (pos == 'LEFT') _players[idx].side = 'left';
      if (pos == 'RIGHT') _players[idx].side = 'right';
      _suggestions = [];
      _activeField = -1;
    });
    FocusScope.of(context).unfocus();
  }

  void _setSide(int idx, String side) {
    setState(() {
      _players[idx].side = side;
      if (side == 'left' || side == 'right') {
        final other = side == 'left' ? 'right' : 'left';
        final mate = idx == 0 ? 1 : (idx == 1 ? 0 : (idx == 2 ? 3 : 2));
        _players[mate].side = other;
      }
    });
  }

  int _estSeconds(int n) => const {1: 25, 2: 40, 3: 55, 4: 70}[n] ?? 55;

  String _estLabel(int n) {
    final lo = _estSeconds(n) - 5;
    final hi = _estSeconds(n) + 10;
    return '$lo–${hi}s';
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final id = await TacticalVideoService.createRequest(
        format: _format,
        conditions: _conditions,
        schemaCount: _schemaCount,
        lang: _lang,
        players: _players,
        ourStrengths: _strengths.toList(),
        ourWeaknesses: _weaknesses.toList(),
        oppTraits: _oppTraits.isEmpty ? ['unknown'] : _oppTraits.toList(),
        note: _noteCtrl.text,
        tournamentId: widget.tournamentId,
      );
      if (!mounted) return;
      final nav = Navigator.of(context);
      nav.pop();
      nav.push(MaterialPageRoute(builder: (_) => TacticalVideoPlayerScreen(videoId: id)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(TL.of(context, 'error_msg'))));
    }
  }

  void _next() {
    if (_step == 1 && !_players.every((p) => p.isFilled)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(TL.of(context, 'need_names'))));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _suggestions = [];
      _step += 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Container(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.93),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0C1424), Color(0xFF121D32), Color(0xFF090F1A)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              border: Border(top: BorderSide(color: AppColors.gold.withValues(alpha: 0.45), width: 1.5)),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.55), blurRadius: 28, offset: const Offset(0, -6))],
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  Container(width: 46, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4))),
                  _buildHeader(),
                  _buildStepper(),
                  const SizedBox(height: 8),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: KeyedSubtree(
                          key: ValueKey(_step),
                          child: _step == 1 ? _buildStep1() : (_step == 2 ? _buildStep2() : _buildStep3()),
                        ),
                      ),
                    ),
                  ),
                  _buildFooter(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 10, 8),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [AppColors.gold.withValues(alpha: 0.28), AppColors.primaryLight.withValues(alpha: 0.22)],
              ),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: AppColors.gold.withValues(alpha: 0.45)),
            ),
            child: const Text('🎬', style: TextStyle(fontSize: 20)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(TL.of(context, 'modal_title'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18)),
                const SizedBox(height: 2),
                Text(
                  TL.of(context, 'step_n', args: {'n': '$_step'}),
                  style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.w800, fontSize: 12),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), shape: BoxShape.circle),
              child: const Icon(Icons.close_rounded, color: Colors.white70, size: 18),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepper() {
    Widget node(int s) {
      final done = s < _step;
      final active = s == _step;
      return AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        width: 28,
        height: 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: active ? AppColors.goldGradient : null,
          color: done ? AppColors.primaryLight : (active ? null : Colors.white.withValues(alpha: 0.08)),
          border: Border.all(color: active ? AppColors.gold : (done ? AppColors.primaryLight : Colors.white24), width: 1.4),
          boxShadow: active ? [BoxShadow(color: AppColors.gold.withValues(alpha: 0.35), blurRadius: 10)] : null,
        ),
        child: done
            ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
            : Text('$s', style: TextStyle(color: active ? const Color(0xFF0B1220) : Colors.white60, fontWeight: FontWeight.w900, fontSize: 12)),
      );
    }

    Widget line(bool filled) => Expanded(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            height: 3,
            margin: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(3),
              color: filled ? AppColors.primaryLight : Colors.white12,
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 4),
      child: Row(children: [node(1), line(_step > 1), node(2), line(_step > 2), node(3)]),
    );
  }

  Widget _buildFooter() {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
      decoration: BoxDecoration(
        color: const Color(0xFF0A101C).withValues(alpha: 0.92),
        border: const Border(top: BorderSide(color: Colors.white10)),
      ),
      child: Row(
        children: [
          if (_step > 1)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: OutlinedButton.icon(
                onPressed: _submitting ? null : () => setState(() => _step -= 1),
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: Text(TL.of(context, 'back'), style: const TextStyle(fontWeight: FontWeight.w700)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white24),
                  padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                gradient: _submitting ? null : AppColors.goldGradient,
                color: _submitting ? AppColors.gold.withValues(alpha: 0.5) : null,
                borderRadius: BorderRadius.circular(14),
                boxShadow: _submitting ? null : [BoxShadow(color: AppColors.gold.withValues(alpha: 0.35), blurRadius: 14, offset: const Offset(0, 4))],
              ),
              child: ElevatedButton(
                onPressed: _submitting ? null : (_step < 3 ? _next : _submit),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  foregroundColor: const Color(0xFF0B1220),
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: _submitting
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Color(0xFF0B1220)))
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              _step < 3 ? TL.of(context, 'next') : TL.of(context, 'generate', args: {'s': '${_estSeconds(_schemaCount)}s'}),
                              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (_step < 3) ...[
                            const SizedBox(width: 6),
                            const Icon(Icons.arrow_forward_rounded, size: 18),
                          ],
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------- Étape 1 ----------
  Widget _buildStep1() {
    Widget fmtCard(String id, String icon, String netBadge, String trKey) {
      final sel = _format == id;
      final label = TL.of(context, trKey).split('·').first.trim();
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _format = id),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
            decoration: BoxDecoration(
              gradient: sel ? LinearGradient(colors: [AppColors.gold.withValues(alpha: 0.28), AppColors.gold.withValues(alpha: 0.10)]) : null,
              color: sel ? null : _card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: sel ? AppColors.gold : Colors.white12, width: sel ? 1.8 : 1),
            ),
            child: Column(
              children: [
                Text(icon, style: const TextStyle(fontSize: 18)),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: sel ? Colors.white : Colors.white70, fontWeight: FontWeight.w800, fontSize: 11.5),
                ),
                const SizedBox(height: 3),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: sel ? AppColors.gold : Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(netBadge, style: TextStyle(color: sel ? const Color(0xFF0B1220) : Colors.white60, fontWeight: FontWeight.w900, fontSize: 10)),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionBadge(TL.of(context, 'format'), AppColors.gold, Icons.sports_tennis_rounded),
        Row(children: [
          fmtCard('dh', '👬', '1m80', 'fmt_dh'),
          const SizedBox(width: 8),
          fmtCard('dd', '👭', '1m70', 'fmt_dd'),
          const SizedBox(width: 8),
          fmtCard('dx', '👫', '1m70', 'fmt_dx'),
        ]),
        const SizedBox(height: 18),
        _sectionBadge(TL.of(context, 'your_pair'), AppColors.primaryLight, Icons.shield_rounded),
        _playerBlock(0, TL.of(context, 'you'), isOpponent: false, accent: AppColors.primaryLight),
        _playerBlock(1, TL.of(context, 'partner'), isOpponent: false, accent: AppColors.primaryLight),
        const SizedBox(height: 12),
        _sectionBadge(TL.of(context, 'opp_pair'), AppColors.coral, Icons.bolt_rounded),
        _playerBlock(2, TL.of(context, 'opp1'), isOpponent: true, accent: AppColors.coral),
        _playerBlock(3, TL.of(context, 'opp2'), isOpponent: true, accent: AppColors.coral),
      ],
    );
  }

  Widget _playerBlock(int idx, String title, {required bool isOpponent, required Color accent}) {
    final p = _players[idx];
    final showList = _activeField == idx && _suggestions.isNotEmpty;
    final isMatchedDb = p.circuit.isNotEmpty || p.userId != null;
    final isFieldSearching = _activeField == idx && _searching;
    final initial = _ctrls[idx].text.trim().isNotEmpty ? _ctrls[idx].text.trim()[0].toUpperCase() : '${idx + 1}';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _activeField == idx ? accent.withValues(alpha: 0.7) : Colors.white12),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.22), blurRadius: 8, offset: const Offset(0, 3))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: accent.withValues(alpha: 0.2), shape: BoxShape.circle, border: Border.all(color: accent.withValues(alpha: 0.6))),
                child: Text(initial, style: TextStyle(color: accent, fontWeight: FontWeight.w900, fontSize: 11)),
              ),
              const SizedBox(width: 8),
              Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _ctrls[idx],
            onChanged: (t) => _onNameChanged(idx, t),
            onTap: () => setState(() => _activeField = idx),
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13.5),
            decoration: InputDecoration(
              hintText: TL.of(context, 'name_hint'),
              hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              filled: true,
              fillColor: Colors.black.withValues(alpha: 0.25),
              prefixIcon: Icon(Icons.person_search_rounded, color: accent.withValues(alpha: 0.85), size: 20),
              suffixIcon: isFieldSearching
                  ? const Padding(
                      padding: EdgeInsets.all(11),
                      child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.gold)),
                    )
                  : (isMatchedDb ? const Icon(Icons.verified_rounded, color: _emerald, size: 18) : null),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: const BorderSide(color: Colors.white10)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: BorderSide(color: accent, width: 1.4)),
            ),
          ),
          if (showList)
            Container(
              margin: const EdgeInsets.only(top: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF1F2C45),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                children: List.generate(_suggestions.length, (i) {
                  final s = _suggestions[i];
                  final isBm = s.circuit == 'BEACHMATCH';
                  final badge = isBm ? 'BeachMatch' : s.circuit;
                  final badgeCol = isBm ? AppColors.primaryLight : (s.circuit == 'ITF' ? _emerald : AppColors.gold);
                  return Column(
                    children: [
                      if (i > 0) const Divider(height: 1, color: Colors.white10),
                      InkWell(
                        onTap: () => _pickSuggestion(idx, s),
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(s.displayName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13.5)),
                                    if (s.club.isNotEmpty) Text(s.club, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 11)),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(color: badgeCol.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(8)),
                                child: Text(badge, style: TextStyle(color: badgeCol, fontWeight: FontWeight.w800, fontSize: 10.5)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                }),
              ),
            ),
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(
              width: 44,
              child: Text('${TL.of(context, 'side_label')} :', style: const TextStyle(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.w700)),
            ),
            _miniChip(TL.of(context, 'side_left'), p.side == 'left', accent, () => _setSide(idx, 'left')),
            _miniChip(TL.of(context, 'side_right'), p.side == 'right', accent, () => _setSide(idx, 'right')),
            if (isOpponent) _miniChip(TL.of(context, 'side_unknown'), p.side == 'any', accent, () => _setSide(idx, 'any')),
          ]),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(
              width: 44,
              child: Text('${TL.of(context, 'hand_label')} :', style: const TextStyle(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.w700)),
            ),
            _miniChip(TL.of(context, 'hand_right'), p.hand == 'right', AppColors.gold, () => setState(() => p.hand = 'right')),
            _miniChip(TL.of(context, 'hand_left'), p.hand == 'left', AppColors.gold, () => setState(() => p.hand = 'left')),
            if (isOpponent) _miniChip(TL.of(context, 'hand_unknown'), p.hand == 'unknown', AppColors.gold, () => setState(() => p.hand = 'unknown')),
          ]),
        ],
      ),
    );
  }

  // ---------- Étape 2 ----------
  Widget _buildStep2() {
    Widget condCard(String id, String emoji, String trKey) {
      final sel = _conditions == id;
      final txt = TL.of(context, trKey).replaceFirst(emoji, '').trim();
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _conditions = id),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
            decoration: BoxDecoration(
              gradient: sel ? LinearGradient(colors: [AppColors.primaryLight.withValues(alpha: 0.28), AppColors.primaryLight.withValues(alpha: 0.10)]) : null,
              color: sel ? null : _card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: sel ? AppColors.primaryLight : Colors.white12, width: sel ? 1.8 : 1),
            ),
            child: Column(
              children: [
                Text(emoji, style: const TextStyle(fontSize: 20)),
                const SizedBox(height: 4),
                Text(
                  txt,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: sel ? Colors.white : Colors.white70, fontWeight: FontWeight.w800, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      );
    }

    Widget multi(String key, Set<String> set, String tr, Color accent, {bool clearUnknown = false}) =>
        _colorChip(TL.of(context, tr), set.contains(key), accent, () {
          setState(() {
            if (clearUnknown) set.remove('unknown');
            if (!set.add(key)) set.remove(key);
          });
        });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionBadge(TL.of(context, 'conditions'), AppColors.primaryLight, Icons.wb_sunny_rounded),
        Row(children: [
          condCard('calm', '☀️', 'cond_calm'),
          const SizedBox(width: 8),
          condCard('wind', '💨', 'cond_wind'),
          const SizedBox(width: 8),
          condCard('indoor', '🏠', 'cond_indoor'),
        ]),
        const SizedBox(height: 18),
        _sectionBadge(TL.of(context, 'our_strengths'), _emerald, Icons.flash_on_rounded),
        Wrap(spacing: 8, runSpacing: 8, children: [
          multi('power_smash', _strengths, 'st_power', _emerald),
          multi('defense_lobs', _strengths, 'st_defense', _emerald),
          multi('tactical_serve', _strengths, 'st_serve', _emerald),
          multi('fast_net', _strengths, 'st_net', _emerald),
        ]),
        const SizedBox(height: 18),
        _sectionBadge(TL.of(context, 'our_weaknesses'), AppColors.coral, Icons.shield_outlined),
        Wrap(spacing: 8, runSpacing: 8, children: [
          multi('weak_backhand', _weaknesses, 'wk_backhand', AppColors.coral),
          multi('struggle_lobs', _weaknesses, 'wk_lobs', AppColors.coral),
          multi('shaky_return', _weaknesses, 'wk_return', AppColors.coral),
          multi('exposed_net', _weaknesses, 'wk_net', AppColors.coral),
          multi('open_middle', _weaknesses, 'wk_middle', AppColors.coral),
        ]),
        const SizedBox(height: 18),
        _sectionBadge(TL.of(context, 'opp_known'), AppColors.gold, Icons.visibility_rounded),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _colorChip(TL.of(context, 'op_unknown'), _oppTraits.contains('unknown'), AppColors.gold, () {
            setState(() {
              _oppTraits
                ..clear()
                ..add('unknown');
            });
          }),
          multi('higher_ranked', _oppTraits, 'op_favorites', AppColors.gold, clearUnknown: true),
          multi('heavy_smash', _oppTraits, 'op_smash', AppColors.gold, clearUnknown: true),
          multi('big_serve', _oppTraits, 'op_serve', AppColors.gold, clearUnknown: true),
          multi('lots_of_lobs', _oppTraits, 'op_lobs', AppColors.gold, clearUnknown: true),
          multi('weaker_player', _oppTraits, 'op_fragile', AppColors.gold, clearUnknown: true),
        ]),
        const SizedBox(height: 18),
        TextField(
          controller: _noteCtrl,
          maxLength: 140,
          style: const TextStyle(color: Colors.white, fontSize: 13.5),
          decoration: InputDecoration(
            hintText: TL.of(context, 'note_hint'),
            hintStyle: const TextStyle(color: Colors.white38, fontSize: 12.5),
            counterStyle: const TextStyle(color: Colors.white38, fontSize: 11),
            prefixIcon: const Icon(Icons.edit_note_rounded, color: Colors.white54),
            filled: true,
            fillColor: _card,
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Colors.white12)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.gold, width: 1.4)),
          ),
        ),
      ],
    );
  }

  // ---------- Étape 3 ----------
  Widget _buildStep3() {
    const emojis = {1: '⚡', 2: '🎯', 3: '🔥', 4: '🏆'};
    Widget depth(int n) {
      final selected = _schemaCount == n;
      final titleRaw = TL.of(context, 'd${n}_title').replaceFirst(emojis[n]!, '').trim();
      return GestureDetector(
        onTap: () => setState(() => _schemaCount = n),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: selected
                ? LinearGradient(colors: [AppColors.gold.withValues(alpha: 0.22), AppColors.gold.withValues(alpha: 0.06)])
                : null,
            color: selected ? null : _card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? AppColors.gold : Colors.white12, width: selected ? 2 : 1),
            boxShadow: selected ? [BoxShadow(color: AppColors.gold.withValues(alpha: 0.16), blurRadius: 12)] : null,
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? AppColors.gold : Colors.white.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(emojis[n]!, style: const TextStyle(fontSize: 20)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(titleRaw, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14)),
                        ),
                        if (n == 4)
                          const Padding(
                            padding: EdgeInsets.only(left: 4),
                            child: Icon(Icons.star_rounded, color: AppColors.gold, size: 16),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(TL.of(context, 'd${n}_sub'), style: const TextStyle(color: Colors.white60, fontSize: 12)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: selected ? AppColors.gold : Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '⏱ ${_estLabel(n)}',
                  style: TextStyle(color: selected ? const Color(0xFF0B1220) : Colors.white70, fontWeight: FontWeight.w900, fontSize: 11.5),
                ),
              ),
            ],
          ),
        ),
      );
    }

    const langs = {'fr': '🇫🇷 FR', 'en': '🇬🇧 EN', 'es': '🇪🇸 ES', 'it': '🇮🇹 IT', 'pt': '🇧🇷 PT'};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionBadge(TL.of(context, 'choose_depth'), AppColors.gold, Icons.layers_rounded),
        depth(1),
        depth(2),
        depth(3),
        depth(4),
        const SizedBox(height: 10),
        _sectionBadge(TL.of(context, 'video_lang'), AppColors.primaryLight, Icons.translate_rounded),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: langs.entries
              .map((e) => _colorChip(e.value, _lang == e.key, AppColors.primaryLight, () => setState(() => _lang = e.key)))
              .toList(),
        ),
      ],
    );
  }

  // ---------- Composants UI ----------
  Widget _sectionBadge(String title, Color accent, IconData icon) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(color: accent.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(8)),
              child: Icon(icon, color: accent, size: 15),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14)),
            ),
          ],
        ),
      );

  Widget _colorChip(String text, bool selected, Color accent, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.24) : _card,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? accent : Colors.white12, width: selected ? 1.6 : 1),
        ),
        child: Text(
          text,
          style: TextStyle(color: selected ? Colors.white : Colors.white70, fontWeight: selected ? FontWeight.w800 : FontWeight.w600, fontSize: 12.5),
        ),
      ),
    );
  }

  Widget _miniChip(String text, bool selected, Color accent, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? accent : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: selected ? accent : Colors.white10),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: selected ? (accent == AppColors.gold ? const Color(0xFF0B1220) : Colors.white) : Colors.white70,
            fontWeight: FontWeight.w800,
            fontSize: 11.5,
          ),
        ),
      ),
    );
  }
}
