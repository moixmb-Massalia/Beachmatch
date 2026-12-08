# -*- coding: utf-8 -*-
"""
BeachMatch 3D Tactics AI + Parallel Studio Audio Engine.
- Uses Gemini 2.5 Flash to generate structured 3D tactical plans tailored to 4 players,
  format (DH/DD/DX), handedness, court sides, conditions (calm/wind/indoor), and 1..4 schemas.
- Hidden ranks guide AI tactics silently; spoken script, titles, and 3D labels strictly use
  FIRST NAMES ONLY (with surname initial only if two players share the same first name).
- Parallel TTS (Gemini 2.5 Flash TTS Orus -> fallback Edge TTS) + studio mix via FFmpeg.
"""

import asyncio
from concurrent.futures import ThreadPoolExecutor
import base64
from collections import Counter
import json
import os
import re
import subprocess
import unicodedata
import wave
import edge_tts
import imageio_ffmpeg
import numpy as np
import requests

SR = 44100
GEMINI_TEXT_MODEL = "gemini-2.5-flash"
GEMINI_TTS_MODEL = "gemini-2.5-flash-preview-tts"
BANNED_SUBSTRINGS = ("bresil", "bresilien", "pared", "coach")

LOCALES = {
    "fr": {
        "lang_name": "French",
        "tts_cue": "Parle en français de France naturel, rythmé et précis comme un analyste sportif de haut niveau : ",
        "edge_voice": "fr-FR-HenriNeural",
        "format": {"dh": "DOUBLE HOMMES", "dd": "DOUBLE DAMES", "dx": "DOUBLE MIXTE"},
        "badge_tactique": "TACTIQUE 3D",
        "footer": "beachmatch.app  ·  Tactique Beach Tennis",
        "synthesis_title": "LES 3 RÈGLES D'OR DU MATCH",
        "save_cta_top": "ENREGISTRE CETTE TACTIQUE POUR TON MATCH",
        "save_cta_sub": "Tournois FFT / ITF, terrains et partenaires sur BeachMatch",
        "outro_badge": "PRÊT POUR LE SABLE",
        "outro_next": "Partage ce plan avec ton partenaire !",
        "outro_l2": "Tournois FFT / ITF  ·  Terrains  ·  Partenaires",
        "outro_c1": "Scanne ou cherche « BeachMatch »",
        "outro_c2": "L'app n°1 de Beach Tennis",
        "notif_title": "🎬 Ta tactique 3D est prête !",
        "notif_body": "Ton plan de match pour {match} est prêt à regarder et partager.",
        "keywords": {
            "croise", "ligne", "lob", "attaque", "centre", "filet", "beachmatch",
            "corps", "revers", "vent", "cuillere", "rotation", "amortie", "fixation",
            "slice", "couloir", "pieds", "duel", "reset", "montee", "feinte", "smash",
            "angle", "bloc", "zone", "pression", "profond", "bas", "court", "diagonale",
        },
    },
    "en": {
        "lang_name": "English",
        "tts_cue": "Speak in crisp, energetic, natural sports broadcaster English: ",
        "edge_voice": "en-US-AndrewNeural",
        "format": {"dh": "MEN'S DOUBLES", "dd": "WOMEN'S DOUBLES", "dx": "MIXED DOUBLES"},
        "badge_tactique": "3D TACTICS",
        "footer": "beachmatch.app  ·  Beach Tennis Tactics",
        "synthesis_title": "3 GOLDEN MATCH RULES",
        "save_cta_top": "SAVE THIS TACTIC FOR YOUR NEXT MATCH",
        "save_cta_sub": "ITF / FFT tournaments, courts & partners on BeachMatch",
        "outro_badge": "READY FOR THE SAND",
        "outro_next": "Share this plan with your partner!",
        "outro_l2": "ITF / FFT Tournaments  ·  Courts  ·  Partners",
        "outro_c1": "Scan or search « BeachMatch »",
        "outro_c2": "The #1 Beach Tennis App",
        "notif_title": "🎬 Your 3D Tactic is Ready!",
        "notif_body": "Your match plan for {match} is ready to watch and share.",
        "keywords": {
            "cross", "line", "lob", "attack", "middle", "center", "net", "beachmatch",
            "body", "backhand", "wind", "underhand", "rotation", "drop", "pin", "slice",
            "alley", "feet", "duel", "reset", "approach", "fake", "smash", "angle",
            "block", "zone", "pressure", "deep", "low", "short", "diagonal",
        },
    },
    "es": {
        "lang_name": "Spanish",
        "tts_cue": "Habla en español natural, dinámico y preciso como un analista deportivo profesional: ",
        "edge_voice": "es-ES-AlvaroNeural",
        "format": {"dh": "DOBLES MASCULINO", "dd": "DOBLES FEMENINO", "dx": "DOBLES MIXTO"},
        "badge_tactique": "TÁCTICA 3D",
        "footer": "beachmatch.app  ·  Táctica Beach Tennis",
        "synthesis_title": "LAS 3 REGLAS DE ORO",
        "save_cta_top": "GUARDA ESTA TÁCTICA PARA TU PRÓXIMO PARTIDO",
        "save_cta_sub": "Torneos ITF / FFT, pistas y compañeros en BeachMatch",
        "outro_badge": "LISTO PARA LA ARENA",
        "outro_next": "¡Comparte este plan con tu pareja!",
        "outro_l2": "Torneos ITF / FFT  ·  Pistas  ·  Compañeros",
        "outro_c1": "Escanea o busca « BeachMatch »",
        "outro_c2": "La app #1 de Beach Tennis",
        "notif_title": "🎬 ¡Tu táctica 3D está lista!",
        "notif_body": "Tu plan para {match} está listo para ver y compartir.",
        "keywords": {
            "cruzado", "linea", "globo", "ataque", "centro", "red", "beachmatch",
            "cuerpo", "reves", "viento", "cuchara", "rotacion", "dejada", "fijar",
            "cortado", "pasillo", "pies", "duelo", "subida", "amague", "remate",
            "angulo", "bloqueo", "zona", "presion", "profundo", "bajo", "corto",
        },
    },
    "it": {
        "lang_name": "Italian",
        "tts_cue": "Parla in italiano naturale, ritmato e preciso come un commentatore sportivo professionista: ",
        "edge_voice": "it-IT-DiegoNeural",
        "format": {"dh": "DOPPIO MASCHILE", "dd": "DOPPIO FEMMINILE", "dx": "DOPPIO MISTO"},
        "badge_tactique": "TATTICA 3D",
        "footer": "beachmatch.app  ·  Tattica Beach Tennis",
        "synthesis_title": "LE 3 REGOLE D'ORO",
        "save_cta_top": "SALVA QUESTA TATTICA PER LA PROSSIMA PARTITA",
        "save_cta_sub": "Tornei ITF / FFT, campi e compagni su BeachMatch",
        "outro_badge": "PRONTO PER LA SABBIA",
        "outro_next": "Condividi questo piano con il tuo compagno!",
        "outro_l2": "Tornei ITF / FFT  ·  Campi  ·  Compagni",
        "outro_c1": "Scansiona o cerca « BeachMatch »",
        "outro_c2": "L'app n°1 di Beach Tennis",
        "notif_title": "🎬 La tua tattica 3D è pronta!",
        "notif_body": "Il tuo piano per {match} è pronto da guardare e condividere.",
        "keywords": {
            "incrociato", "lungolinea", "lob", "attacco", "centro", "rete", "beachmatch",
            "corpo", "rovescio", "vento", "sotto", "rotazione", "smorzata", "fissare",
            "tagliato", "corridoio", "piedi", "duello", "salita", "finta", "smash",
            "angolo", "muro", "zona", "pressione", "profondo", "basso", "corto",
        },
    },
    "pt": {
        "lang_name": "Portuguese",
        "tts_cue": "Fale em português natural, vibrante e objetivo como um comentarista esportivo profissional: ",
        "edge_voice": "pt-BR-AntonioNeural",
        "format": {"dh": "DUPLAS MASCULINO", "dd": "DUPLAS FEMININO", "dx": "DUPLAS MISTO"},
        "badge_tactique": "TÁTICA 3D",
        "footer": "beachmatch.app  ·  Tática Beach Tennis",
        "synthesis_title": "AS 3 REGRAS DE OURO",
        "save_cta_top": "SALVE ESSA TÁTICA PARA SEU PRÓXIMO JOGO",
        "save_cta_sub": "Torneios ITF, quadras e parceiros no BeachMatch",
        "outro_badge": "PRONTO PARA A AREIA",
        "outro_next": "Compartilhe esse plano com sua dupla!",
        "outro_l2": "Torneios ITF  ·  Quadras  ·  Parceiros",
        "outro_c1": "Escaneie ou busque « BeachMatch »",
        "outro_c2": "O app #1 de Beach Tennis",
        "notif_title": "🎬 Sua tática 3D está pronta!",
        "notif_body": "Seu plano para {match} está pronto para assistir e compartilhar.",
        "keywords": {
            "cruzada", "paralela", "lob", "ataque", "meio", "rede", "beachmatch",
            "corpo", "backhand", "vento", "baixo", "rotacao", "curta", "fixar",
            "slice", "corredor", "pes", "duelo", "subida", "finta", "smash",
            "angulo", "bloqueio", "zona", "pressao", "fundo", "curto", "diagonal",
        },
    },
}


def strip_accents(s):
    return "".join(
        c for c in unicodedata.normalize("NFD", str(s)) if unicodedata.category(c) != "Mn"
    ).lower()


def load_gemini_api_key():
    return (os.environ.get("GEMINI_API_KEY") or "").strip()


def _extract_first_and_last(player_dict, fallback_name):
    fn = (player_dict.get("firstName") or "").strip()
    ln = (player_dict.get("lastName") or "").strip()
    disp = (player_dict.get("displayName") or fallback_name or "").strip()
    if not fn and disp:
        parts = [p for p in disp.split() if p]
        if parts:
            fn = parts[0]
            if len(parts) > 1 and not ln:
                ln = " ".join(parts[1:])
    if not fn:
        fn = fallback_name
    fn = fn[:1].upper() + fn[1:] if len(fn) > 1 else fn.upper()
    return fn, ln


def resolve_first_names(players_raw, lang="fr"):
    """Returns 4 strict first-name labels (adds surname initial ONLY on duplicate first names)."""
    defaults = {
        "fr": ["Joueur 1", "Partenaire", "Adversaire 1", "Adversaire 2"],
        "en": ["Player 1", "Partner", "Opponent 1", "Opponent 2"],
        "es": ["Jugador 1", "Pareja", "Rival 1", "Rival 2"],
        "it": ["Giocatore 1", "Compagno", "Avversario 1", "Avversario 2"],
        "pt": ["Jogador 1", "Parceiro", "Adversário 1", "Adversário 2"],
    }.get(lang, ["Joueur 1", "Partenaire", "Adversaire 1", "Adversaire 2"])

    parsed = []
    for idx in range(4):
        raw = players_raw[idx] if idx < len(players_raw) else {}
        fn, ln = _extract_first_and_last(raw or {}, defaults[idx])
        parsed.append((fn, ln))

    counts = Counter(fn.lower() for fn, _ in parsed)
    labels = []
    for idx, (fn, ln) in enumerate(parsed):
        if counts[fn.lower()] > 1:
            suffix = f"{ln[0].upper()}." if ln else str(idx + 1)
            labels.append(f"{fn} {suffix}")
        else:
            labels.append(fn)
    return labels


def sanitize_text(text, lang="fr"):
    if not text:
        return ""
    # Strip any accidental ranking tokens like #152, n°152, N° 49, TS1, TS 2
    cleaned = re.sub(r"(#\s*\d+|\bTS\s*\d+\b|\bt[eê]te de s[eé]rie\s*\d*)", "", str(text), flags=re.IGNORECASE)
    # Strip double spaces introduced by cleanup
    cleaned = re.sub(r"\s{2,}", " ", cleaned).strip()
    # Replace banned French words cleanly only for French scripts (avoid corrupting EN/ES/IT/PT)
    if (lang or "fr").lower() == "fr":
        replacements = {
            "brésil": "circuit mondial",
            "bresil": "circuit mondial",
            "brésilien": "pro",
            "bresilien": "pro",
            "brésilienne": "pro",
            "bresilienne": "pro",
            "paredão": "mur de défense",
            "paredao": "mur de défense",
            "coach": "analyste",
        }
        for bad, good in replacements.items():
            cleaned = re.sub(re.escape(bad), good, cleaned, flags=re.IGNORECASE)
    return cleaned


def _clamp_court_xy(pt, is_near=None):
    x = max(-3.85, min(3.85, float(pt[0])))
    y = max(-8.4, min(8.4, float(pt[1])))
    if is_near is True:
        y = min(-1.15, max(-8.4, y))
    elif is_near is False:
        y = max(1.15, min(8.4, y))
    return [round(x, 2), round(y, 2)]


def _normalize_schema(raw_schema, idx, labels, is_wind=False):
    rally = raw_schema.get("rally") or {}
    raw_players = rally.get("players") or []
    # Sensible tactical defaults per rotation index
    default_keys = [
        [[-2.0, -8.3], [-1.8, -4.6], [-1.7, -2.3], [-1.7, -2.0]],
        [[1.7, -2.4], [1.0, -1.9], [1.3, -1.7], [1.4, -1.6]],
        [[1.9, 4.3], [0.8, 3.1], [0.6, 2.1], [0.7, 2.0]],
        [[-1.9, 4.2], [-2.1, 3.5], [-2.4, 2.5], [-2.5, 2.4]],
    ]
    if idx == 1:
        default_keys = [
            [[1.8, -2.3], [1.2, -1.9], [1.4, -1.7], [1.4, -1.6]],
            [[-1.9, -8.3], [-1.7, -4.4], [-1.6, -2.2], [-1.6, -2.0]],
            [[-1.8, 4.3], [-0.9, 3.0], [-0.8, 2.1], [-0.9, 2.0]],
            [[1.9, 4.1], [2.1, 3.2], [2.3, 2.4], [2.4, 2.4]],
        ]
    elif idx == 2:
        default_keys = [
            [[-1.8, -4.3], [-1.7, -3.5], [-1.6, -1.8], [-1.5, -1.5]],
            [[1.7, -4.2], [1.6, -2.5], [1.4, -1.5], [1.5, -1.4]],
            [[2.1, 8.3], [1.9, 4.3], [1.8, 2.2], [1.8, 2.1]],
            [[-1.7, 2.2], [-1.2, 1.8], [-1.5, 2.1], [-1.6, 2.2]],
        ]
    elif idx == 3:
        default_keys = [
            [[-1.8, -3.8], [-2.1, -5.0], [-1.9, -4.2], [-1.7, -2.3]],
            [[1.6, -3.0], [1.4, -4.4], [1.5, -3.6], [1.5, -2.0]],
            [[1.8, 1.8], [1.9, 1.7], [2.1, 3.9], [2.3, 5.2]],
            [[-1.8, 2.2], [-1.7, 2.0], [-2.0, 5.4], [-2.2, 6.4]],
        ]

    players_norm = []
    for p_idx in range(4):
        is_near = p_idx < 2
        keys = default_keys[p_idx]
        if p_idx < len(raw_players):
            cand = raw_players[p_idx]
            if isinstance(cand, dict):
                cand = cand.get("keys") or keys
            if isinstance(cand, list) and len(cand) >= 2:
                pts = [_clamp_court_xy(k, is_near=is_near) for k in cand[:4]]
                while len(pts) < 4:
                    pts.append(pts[-1])
                keys = pts
        players_norm.append({
            "name": labels[p_idx],
            "team": 0 if is_near else 1,
            "keys": keys,
        })

    raw_shots = rally.get("shots") or []
    shots_norm = []
    for s_idx, rs in enumerate(raw_shots[:3]):
        try:
            fpt = rs.get("from") or [-1.8, -4.5, 1.8]
            tpt = rs.get("to") or [1.2, 2.8, 0.9]
            fx, fy = _clamp_court_xy(fpt[:2])
            tx, ty = _clamp_court_xy(tpt[:2])
            fz = max(0.3, min(3.0, float(fpt[2]) if len(fpt) > 2 else 1.5))
            tz = max(0.15, min(2.6, float(tpt[2]) if len(tpt) > 2 else 1.0))
            arc_h = max(0.35, min(3.8, float(rs.get("arc_h", 1.15))))
            t0f = max(0.0, min(0.85, float(rs.get("t0_frac", s_idx / 3.0))))
            t1f = max(t0f + 0.15, min(1.0, float(rs.get("t1_frac", (s_idx + 1) / 3.0))))
            col = rs.get("color", "gold")
            if col not in ("gold", "sky", "emerald", "coral"):
                col = "gold"
            shots_norm.append({
                "from": [fx, fy, round(fz, 2)],
                "to": [tx, ty, round(tz, 2)],
                "arc_h": round(arc_h, 2),
                "t0_frac": round(t0f, 3),
                "t1_frac": round(t1f, 3),
                "color": col,
            })
        except Exception:
            continue

    if not shots_norm:
        p0 = players_norm[0]["keys"][0]
        p2 = players_norm[2]["keys"][1]
        p1 = players_norm[1]["keys"][2]
        p3 = players_norm[3]["keys"][3]
        shots_norm = [
            {"from": [p0[0], p0[1], 2.0], "to": [p2[0], p2[1], 1.0], "arc_h": 1.1, "t0_frac": 0.0, "t1_frac": 0.35, "color": "gold"},
            {"from": [p2[0], p2[1], 1.0], "to": [p1[0], p1[1], 1.3], "arc_h": 1.0, "t0_frac": 0.35, "t1_frac": 0.68, "color": "sky"},
            {"from": [p1[0], p1[1], 1.3], "to": [p3[0], max(1.5, p3[1] + 0.6), 0.2], "arc_h": 0.9, "t0_frac": 0.68, "t1_frac": 1.0, "color": "emerald"},
        ]

    # Ensure strictly continuous timeline coverage [0..1]
    shots_norm[0]["t0_frac"] = 0.0
    shots_norm[-1]["t1_frac"] = 1.0
    for k in range(len(shots_norm) - 1):
        mid = round((shots_norm[k]["t1_frac"] + shots_norm[k + 1]["t0_frac"]) * 0.5, 3)
        shots_norm[k]["t1_frac"] = mid
        shots_norm[k + 1]["t0_frac"] = mid

    tpoly = None
    if isinstance(rally.get("target_poly"), list) and len(rally["target_poly"]) >= 3:
        tpoly = [_clamp_court_xy(p) for p in rally["target_poly"][:4]]
    else:
        last_to = shots_norm[-1]["to"]
        cx, cy = last_to[0], max(1.6, min(6.6, last_to[1]))
        tpoly = [[cx - 1.1, cy - 1.1], [cx + 1.1, cy - 1.1], [cx + 1.1, cy + 1.1], [cx - 1.1, cy + 1.1]]

    dpoly = None
    if isinstance(rally.get("danger_poly"), list) and len(rally["danger_poly"]) >= 3:
        dpoly = [_clamp_court_xy(p) for p in rally["danger_poly"][:4]]

    spot = rally.get("spotlight") or {"player_idx": 1, "tag": "IMPACT"}
    sp_idx = max(0, min(3, int(spot.get("player_idx", 1))))
    sp_tag = sanitize_text(spot.get("tag", "IMPACT")).upper()[:14]

    cam = rally.get("cam") or {}
    cam_norm = {
        "elev_start": float(cam.get("elev_start", 25.0)),
        "elev_end": float(cam.get("elev_end", 30.0)),
        "azim_start": float(cam.get("azim_start", -14.0 if idx % 2 == 0 else 14.0)),
        "azim_end": float(cam.get("azim_end", 12.0 if idx % 2 == 0 else -12.0)),
        "dist_start": float(cam.get("dist_start", 17.8)),
        "dist_end": float(cam.get("dist_end", 16.5)),
    }

    return {
        "id": f"s{idx + 1}",
        "title": sanitize_text(raw_schema.get("title") or f"SCHEMA {idx + 1}").upper()[:34],
        "badge": sanitize_text(raw_schema.get("badge") or "PLAN A").upper()[:22],
        "board_title": sanitize_text(raw_schema.get("board_title") or raw_schema.get("title") or f"ROTATION {idx + 1}").upper()[:32],
        "voiceText": sanitize_text(raw_schema.get("voiceText") or ""),
        "rally": {
            "players": players_norm,
            "shots": shots_norm,
            "target_poly": tpoly,
            "danger_poly": dpoly,
            "spotlight": {"player_idx": sp_idx, "tag": sp_tag},
            "cam": cam_norm,
            "wind": bool(is_wind),
        },
    }


def _fallback_plan(labels, match_format, conditions, schema_count, lang):
    p1, p2, o1, o2 = labels
    is_dx = match_format == "dx"
    is_wind = conditions == "wind"

    templates = {
        "fr": [
            (
                f"SERVICE {p1.upper()}",
                "PRISE DE FILET",
                f"Premier schéma sur l'engagement de {p1}. "
                + ("En mixte, service rasant à la cuillère sur l'extérieur pour priver l'adversaire d'angle, " if is_dx else "Service slicé court vers le centre pour couper les angles adverses, ")
                + f"pendant que {p2} verrouille le milieu et termine en volée croisée devant {o2}.",
            ),
            (
                f"RETOUR ACTIF · {p2.upper()}",
                "BLOC À 4 MÈTRES",
                f"Sur le service adverse de {o1}, {p2} rentre dans la balle pour plonger un retour bas sous la bande du filet. "
                f"{p1} et {p2} montent ensemble en bloc à quatre mètres et reprennent immédiatement l'initiative !",
            ),
            (
                f"CONTRE & FIXATION",
                "ZONE OUVERTE",
                f"Troisième schéma : face à la pression de {o1} au filet, fixez d'abord dans les pieds, "
                + ("puis jouez un lob tendu contre le vent " if is_wind else "puis déclenchez un lob croisé profond ")
                + f"derrière {o2} pour libérer tout le couloir droit !",
            ),
            (
                f"PIÈGE EN FORMATION I",
                "EFFET DE SURPRISE",
                f"Quatrième rotation : {p2} serre volontairement vers le T avant de fermer le couloir pendant que {p1} lance une accélération sèche long de ligne. "
                f"Restez solidaires jusqu'au dernier point !",
            ),
        ],
        "en": [
            (
                f"{p1.upper()} SERVE PLAN",
                "NET CONTROL",
                f"First pattern on {p1}'s serve. "
                + ("Keep the underhand serve low and wide to limit angles, " if is_dx else "Slice a short serve toward the middle to cut off return angles, ")
                + f"while {p2} closes the center and punches the volley away from {o2}.",
            ),
            (
                f"ACTIVE RETURN · {p2.upper()}",
                "HOLD THE LINE",
                f"Against {o1}'s serve, {p2} steps in and drives a low return below tape level. "
                f"{p1} and {p2} move forward together as a solid wall to take over the net immediately!",
            ),
            (
                "PRESSURE & RESET",
                "OPEN ALLEY",
                f"Third pattern: when {o1} crowds the net, target their feet first, "
                + ("then lift a controlled wind lob " if is_wind else "then launch a deep diagonal lob ")
                + f"over {o2} to open the entire sideline!",
            ),
            (
                "I-FORMATION TRAP",
                "SURPRISE SWITCH",
                f"Fourth rotation: {p2} pinches toward the T and poaches across while {p1} drives down the open line. "
                f"Stay compact and disciplined through the finish!",
            ),
        ],
        "es": [
            (
                f"SAQUE DE {p1.upper()}",
                "CONTROL DE RED",
                f"Primer esquema al saque de {p1}. "
                + ("Saque de cuchara raso y abierto para quitar ángulos, " if is_dx else "Saque cortado al centro para cerrar los ángulos rivales, ")
                + f"mientras {p2} cierra el medio y define en volea delante de {o2}.",
            ),
            (
                f"RESTO ACTIVO · {p2.upper()}",
                "BLOQUE COMPACTO",
                f"Sobre el saque de {o1}, {p2} entra a la bola con un resto muy bajo debajo de la cinta. "
                f"{p1} y {p2} suben juntos en bloque para tomar la red al instante.",
            ),
            (
                "CONTRAATAQUE Y GLOBO",
                "PASILLO LIBRE",
                f"Tercer esquema: cuando {o1} aprieta en la red, bloquea abajo a los pies y lanza un globo profundo detrás de {o2} para abrir el pasillo.",
            ),
            (
                "TRAMPA EN FORMACIÓN I",
                "SORPRESA",
                f"Cuarta rotación: {p2} amaga al centro y cruza con decisión mientras {p1} acelera por la línea. ¡Máxima solidez hasta el final!",
            ),
        ],
        "it": [
            (
                f"SERVIZIO {p1.upper()}",
                "CONTROLLO RETE",
                f"Primo schema sul servizio di {p1}. "
                + ("Servizio da sotto basso e stretto per togliere angoli, " if is_dx else "Servizio tagliato verso il centro per chiudere gli angoli, ")
                + f"mentre {p2} chiude il mezzo e chiude la volée su {o2}.",
            ),
            (
                f"RISPOSTA ATTIVA · {p2.upper()}",
                "SALITA A RETE",
                f"Sul servizio di {o1}, {p2} entra sulla palla con una risposta bassa sotto il nastro. "
                f"{p1} e {p2} salgono compatti prendendo subito la rete!",
            ),
            (
                "DIFESA E PALLONETTO",
                "CORRIDOIO LIBERO",
                f"Terzo schema: contro la pressione di {o1}, gioca basso ai piedi e poi lancia un lob profondo alle spalle di {o2} per aprire il lungolinea!",
            ),
            (
                "FORMAZIONE A I",
                "EFFETTO SORPRESA",
                f"Quarta rotazione: {p2} stringe verso il centro e intercetta mentre {p1} spinge lungo la linea.",
            ),
        ],
        "pt": [
            (
                f"SAQUE DE {p1.upper()}",
                "DOMÍNIO DE REDE",
                f"Primeiro esquema no saque de {p1}. "
                + ("Saque por baixo curto e aberto para tirar os ângulos, " if is_dx else "Saque slice curto no meio para fechar os ângulos, ")
                + f"enquanto {p2} fecha o centro e define no voleio longe de {o2}.",
            ),
            (
                f"DEVOLUÇÃO ATIVA · {p2.upper()}",
                "SUBIDA EM BLOCO",
                f"No saque de {o1}, {p2} avança na bola com uma devolução baixa na linha da fita. "
                f"{p1} e {p2} sobem juntos para assumir a rede na hora!",
            ),
            (
                "CONTRA-ATAQUE & LOB",
                "CORREDOR ABERTO",
                f"Terceiro esquema: quando {o1} pressiona na rede, jogue firme nos pés e solte um lob profundo nas costas de {o2} para abrir a paralela!",
            ),
            (
                "FORMAÇÃO EM I",
                "SURPRESA NA REDE",
                f"Quarta rotação: {p2} fecha no meio e intercepta enquanto {p1} acelera firme na paralela!",
            ),
        ],
    }.get(lang)

    if not templates:
        templates = [
            (f"PLAN {p1.upper()}", "NET CONTROL", f"{p1} and {p2} hold the net together against {o1} and {o2}."),
            (f"RETURN {p2.upper()}", "PRESSURE", f"{p2} attacks low on return to take control."),
            ("LOB & RESET", "OPEN ALLEY", f"Use a deep lob over {o2} to open the sideline."),
            ("I-FORMATION", "SWITCH", f"{p2} crosses at the net while {p1} drives down the line."),
        ]

    chosen = templates[:schema_count]
    schemas = []
    for idx, (title, badge, voice) in enumerate(chosen):
        schemas.append(_normalize_schema({
            "title": title,
            "badge": badge,
            "board_title": title,
            "voiceText": voice,
        }, idx, labels, is_wind=is_wind))

    rules_map = {
        "fr": [
            {"title": "BALLES BASSES", "desc": f"Garder le retour sous la bande face à {o1} et {o2}"},
            {"title": "DUO SOUDÉ", "desc": f"{p1} et {p2} avancent ensemble à 4 mètres"},
            {"title": "VARIER L'ANGLE", "desc": "Alterner fixation au centre, pieds et lob profond"},
        ],
        "en": [
            {"title": "LOW RETURNS", "desc": f"Keep returns below net tape against {o1} & {o2}"},
            {"title": "COMPACT PAIR", "desc": f"{p1} & {p2} move forward together to the net"},
            {"title": "MIX TARGETS", "desc": "Alternate middle control, feet shots & deep lobs"},
        ],
        "es": [
            {"title": "BOLAS BAJAS", "desc": f"Mantener el resto bajo ante {o1} y {o2}"},
            {"title": "PAREJA COMPACTA", "desc": f"{p1} y {p2} avanzan juntos a la red"},
            {"title": "VARIAR ZONAS", "desc": "Alternar centro, pies y globo profundo"},
        ],
        "it": [
            {"title": "PALLE BASSE", "desc": f"Risposte tese sotto il nastro su {o1} e {o2}"},
            {"title": "COPPIA COMPATTA", "desc": f"{p1} e {p2} salgono insieme a rete"},
            {"title": "VARIARE GLI ANGOLI", "desc": "Alternare centro, piedi e lob profondo"},
        ],
        "pt": [
            {"title": "BOLAS BAIXAS", "desc": f"Manter a devolução baixa contra {o1} e {o2}"},
            {"title": "DUPLA COMPACTA", "desc": f"{p1} e {p2} avançam juntos para a rede"},
            {"title": "VARIAR ALVOS", "desc": "Alternar meio, pés e lob profundo"},
        ],
    }

    return {
        "matchTitle": f"{p1} & {p2} vs {o1} & {o2}",
        "goldenRules": rules_map.get(lang, rules_map["fr"]),
        "schemas": schemas,
    }


def generate_tactical_plan(req):
    lang = req.get("lang", "fr")
    if lang not in LOCALES:
        lang = "fr"
    loc = LOCALES[lang]
    match_format = req.get("format", "dh")
    if match_format not in ("dh", "dd", "dx"):
        match_format = "dh"
    conditions = req.get("conditions", "calm")
    schema_count = max(1, min(4, int(req.get("schemaCount", 4))))
    players_raw = req.get("players") or []
    labels = resolve_first_names(players_raw, lang=lang)
    is_wind = conditions == "wind"

    api_key = load_gemini_api_key()
    if not api_key:
        return _fallback_plan(labels, match_format, conditions, schema_count, lang), labels

    # Prepare rich internal prompt (including hidden ranks for tactical calibration ONLY)
    internal_profiles = []
    roles = ["You (near team)", "Partner (near team)", "Opponent 1 (far team)", "Opponent 2 (far team)"]
    for i in range(4):
        pr = players_raw[i] if i < len(players_raw) else {}
        r_info = f"rank={pr.get('rank') or 'unknown'} ({pr.get('circuit') or 'open'})"
        internal_profiles.append(
            f"- {roles[i]}: first_name='{labels[i]}', side={pr.get('side', 'any')}, hand={pr.get('hand', 'right')}, INTERNAL_ONLY_{r_info}"
        )

    strengths = ", ".join(req.get("ourStrengths") or ["balanced"])
    weaknesses = ", ".join(req.get("ourWeaknesses") or ["none"])
    opp_traits = ", ".join(req.get("oppTraits") or ["unknown"])
    custom_note = (req.get("note") or "").strip()[:140]
    net_h = "1.80m" if match_format == "dh" else "1.70m"
    dx_rule = "In Mixed Doubles, male players MUST serve underhand (cuillère)." if match_format == "dx" else ""

    prompt = f"""You are an elite Beach Tennis tactical analyst designing a broadcast 3D tactical match plan.
LANGUAGE FOR ALL OUTPUT TEXT: {loc['lang_name']} ({lang}).

MATCH CONTEXT:
- Format: {loc['format'][match_format]} (net {net_h}). {dx_rule}
- Court conditions: {conditions} (if wind: favor low drives & wind-adjusted lobs; if indoor: no wind/sun, crisp fast play).
- Our strengths: {strengths}
- Our weaknesses to protect: {weaknesses}
- Known opponent profile: {opp_traits}
- Player note: {custom_note or 'None'}
- Number of schemas to generate: EXPLICITLY {schema_count} (not more, not fewer).

PLAYERS (4):
{chr(10).join(internal_profiles)}

CRITICAL PRIVACY & PRO STYLE RULES:
1. NEVER mention any player's ranking, numbers, points, seeds ("TS1", "tête de série"), or last name in `title`, `badge`, `voiceText`, `goldenRules`, or `spotlight.tag`. Use ONLY their exact `first_name` strings: {labels}.
2. NEVER use forbidden words like "coach", "Brazil"/"Brésil", or "Paredão".
3. Write punchy, energetic, concrete spoken scripts (`voiceText`, ~28-42 words each, 11-16 seconds spoken) referencing exact player first names.
4. Provide realistic 3D Beach Tennis coordinates (court width x in [-3.8, 3.8], near team y in [-8.3, -1.3], far team y in [1.3, 8.3], net at y=0):
   - Near team = player index 0 ({labels[0]}) and index 1 ({labels[1]}).
   - Far team = player index 2 ({labels[2]}) and index 3 ({labels[3]}).
   - Each schema has 4 keyframes per player and 2-3 sequential ball shots covering t0_frac 0.0 -> t1_frac 1.0.

Return ONLY valid JSON with this exact schema:
{{
  "matchTitle": "{labels[0]} & {labels[1]} vs {labels[2]} & {labels[3]}",
  "goldenRules": [
    {{"title": "2-3 WORDS UPPERCASE", "desc": "max 56 chars actionable rule"}},
    {{"title": "2-3 WORDS UPPERCASE", "desc": "max 56 chars actionable rule"}},
    {{"title": "2-3 WORDS UPPERCASE", "desc": "max 56 chars actionable rule"}}
  ],
  "schemas": [
    {{
      "title": "SHORT TITLE (max 28 chars)",
      "badge": "TAG (max 18 chars)",
      "board_title": "3D BOARD HEADER (max 28 chars)",
      "voiceText": "Energetic spoken script using ONLY first names",
      "rally": {{
        "players": [
          [[-2.0, -8.3], [-1.8, -4.6], [-1.7, -2.3], [-1.7, -2.0]],
          [[1.7, -2.4], [1.0, -1.9], [1.3, -1.7], [1.4, -1.6]],
          [[1.9, 4.3], [0.8, 3.1], [0.6, 2.1], [0.7, 2.0]],
          [[-1.9, 4.2], [-2.1, 3.5], [-2.4, 2.5], [-2.5, 2.4]]
        ],
        "shots": [
          {{"from": [-2.0, -8.3, 2.1], "to": [0.7, 3.0, 1.0], "arc_h": 1.1, "t0_frac": 0.0, "t1_frac": 0.35, "color": "gold"}},
          {{"from": [0.7, 3.0, 1.0], "to": [1.0, -1.9, 1.3], "arc_h": 0.9, "t0_frac": 0.35, "t1_frac": 0.68, "color": "sky"}},
          {{"from": [1.0, -1.9, 1.3], "to": [-2.6, 5.4, 0.2], "arc_h": 0.9, "t0_frac": 0.68, "t1_frac": 1.0, "color": "emerald"}}
        ],
        "target_poly": [[-3.3, 4.2], [-1.7, 4.2], [-1.7, 6.4], [-3.3, 6.4]],
        "danger_poly": null,
        "spotlight": {{"player_idx": 1, "tag": "INTERCEPTION"}}
      }}
    }}
  ]
}}"""

    payload = {
        "contents": [{"parts": [{"text": prompt}]}],
        "generationConfig": {
            "responseMimeType": "application/json",
            "temperature": 0.65,
        },
    }

    try:
        data = None
        last_exc = None
        for model_name, tmo in ((GEMINI_TEXT_MODEL, 12), ("gemini-2.5-flash-lite", 10)):
            try:
                resp = requests.post(
                    f"https://generativelanguage.googleapis.com/v1beta/models/{model_name}:generateContent",
                    headers={"Content-Type": "application/json", "x-goog-api-key": api_key},
                    json=payload,
                    timeout=tmo,
                )
                resp.raise_for_status()
                data = resp.json()
                break
            except Exception as e:
                last_exc = e
        if data is None:
            raise last_exc
        raw_txt = data["candidates"][0]["content"]["parts"][0]["text"]
        parsed = json.loads(raw_txt)

        raw_schemas = parsed.get("schemas") or []
        if not raw_schemas:
            raise ValueError("Empty schemas from Gemini")

        fb = _fallback_plan(labels, match_format, conditions, schema_count, lang)
        schemas = []
        for idx in range(schema_count):
            src = raw_schemas[idx] if idx < len(raw_schemas) else fb["schemas"][idx]
            norm = _normalize_schema(src, idx, labels, is_wind=is_wind)
            if not norm["voiceText"]:
                norm["voiceText"] = fb["schemas"][idx]["voiceText"]
            schemas.append(norm)

        rules = []
        for idx, gr in enumerate((parsed.get("goldenRules") or [])[:3]):
            rules.append({
                "title": sanitize_text(gr.get("title") or fb["goldenRules"][idx]["title"]).upper()[:26],
                "desc": sanitize_text(gr.get("desc") or fb["goldenRules"][idx]["desc"])[:62],
            })
        while len(rules) < 3:
            rules.append(fb["goldenRules"][len(rules)])

        return {
            "matchTitle": f"{labels[0]} & {labels[1]} vs {labels[2]} & {labels[3]}",
            "goldenRules": rules,
            "schemas": schemas,
        }, labels
    except Exception as exc:
        print(f"[AI FALLBACK] {exc}", flush=True)
        return _fallback_plan(labels, match_format, conditions, schema_count, lang), labels


def _call_gemini_tts_clip(text, api_key, cue, out_wav):
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{GEMINI_TTS_MODEL}:generateContent"
    payload = {
        "contents": [{"parts": [{"text": f"{cue}{text}"}]}],
        "generationConfig": {
            "responseModalities": ["AUDIO"],
            "speechConfig": {
                "voiceConfig": {"prebuiltVoiceConfig": {"voiceName": "Orus"}}
            },
        },
    }
    resp = requests.post(
        url,
        headers={"Content-Type": "application/json", "x-goog-api-key": api_key},
        json=payload,
        timeout=14,
    )
    resp.raise_for_status()
    data = resp.json()
    part = data["candidates"][0]["content"]["parts"][0]
    inline = part.get("inlineData") or part.get("inline_data")
    if not inline or not inline.get("data"):
        raise RuntimeError("Empty Gemini TTS audio")
    pcm = base64.b64decode(inline["data"])
    mime = inline.get("mimeType") or inline.get("mime_type") or "audio/L16;rate=24000"
    m = re.search(r"rate=(\d+)", mime)
    rate = int(m.group(1)) if m else 24000
    with wave.open(out_wav, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(rate)
        wf.writeframes(pcm)
    return []


async def _edge_tts_clip(text, voice_name, out_mp3):
    comm = edge_tts.Communicate(text, voice_name, rate="+4%")
    events = []
    with open(out_mp3, "wb") as f:
        async for chunk in comm.stream():
            if chunk["type"] == "audio":
                f.write(chunk["data"])
            elif chunk["type"] == "WordBoundary":
                events.append({
                    "text": chunk["text"],
                    "start_s": chunk["offset"] / 1e7,
                    "dur_s": chunk["duration"] / 1e7,
                })
    return events


def _trim_silence(arr, thr_db=-44.0):
    mono = np.max(np.abs(arr), axis=1)
    thr = 10.0 ** (thr_db / 20.0)
    idx = np.where(mono > thr)[0]
    if len(idx) == 0:
        return arr, 0.0
    pad_l = int(0.03 * SR)
    pad_r = int(0.06 * SR)
    i0 = max(0, int(idx[0]) - pad_l)
    i1 = min(len(arr), int(idx[-1]) + pad_r)
    return arr[i0:i1], i0 / float(SR)


def _load_wav_stereo(path):
    with wave.open(path, "rb") as wf:
        ch = wf.getnchannels()
        n = wf.getnframes()
        raw = wf.readframes(n)
    arr = np.frombuffer(raw, dtype=np.int16).astype(np.float32) / 32768.0
    arr = arr.reshape(-1, ch)
    if ch == 1:
        arr = np.repeat(arr, 2, axis=1)
    return arr


def _build_word_timings(events, raw_text, dur_s, lead_trim):
    tokens = [t for t in raw_text.split() if t.strip()]
    if not tokens:
        return []
    if events and len(events) >= max(2, int(len(tokens) * 0.5)):
        words = []
        for ev in events:
            st = max(0.0, ev["start_s"] - lead_trim)
            ed = min(dur_s, st + max(0.08, ev["dur_s"]))
            words.append({"text": ev["text"], "start": round(st, 4), "end": round(ed, 4)})
        return words

    weights = [max(2.0, len(re.sub(r"[^\w]", "", t)) + 1.2) for t in tokens]
    tot_w = sum(weights)
    words = []
    cur = 0.05
    usable = max(0.4, dur_s - 0.10)
    for tok, w in zip(tokens, weights):
        wd = usable * (w / tot_w)
        clean_tok = tok.strip(".,?!:;") or tok
        words.append({
            "text": clean_tok,
            "start": round(cur, 4),
            "end": round(min(dur_s, cur + wd), 4),
        })
        cur += wd
    return words


def _synth_studio_bed(dur_s):
    """Lightweight upbeat beach-sports underscore bed + sub bass."""
    n = int(round(dur_s * SR))
    t = np.arange(n, dtype=np.float32) / SR
    beat = (t * 2.0) % 1.0  # 120 BPM
    kick = np.sin(2 * np.pi * (55.0 + 75.0 * np.exp(-beat * 26.0)) * beat) * np.exp(-beat * 9.5) * 0.24
    chords = np.zeros(n, dtype=np.float32)
    prog = [(220.0, 277.18, 329.63), (174.61, 220.0, 261.63), (196.0, 246.94, 293.66), (164.81, 207.65, 246.94)]
    bar = (t // 2.0).astype(int) % 4
    for idx_c, freqs in enumerate(prog):
        mask = bar == idx_c
        if np.any(mask):
            tt = t[mask]
            val = sum(np.sin(2 * np.pi * f * tt) for f in freqs) / 3.0
            chords[mask] = val * 0.085
    env = np.clip(t / 0.4, 0.0, 1.0) * np.clip((dur_s - t) / 0.8, 0.0, 1.0)
    mono = (kick + chords) * env
    return np.stack([mono, mono], axis=1)


def _synth_whoosh(dur_s=0.35):
    n = int(round(dur_s * SR))
    rng = np.random.default_rng(17)
    noise = rng.normal(0.0, 0.14, n).astype(np.float32)
    t = np.linspace(0.0, 1.0, n, dtype=np.float32)
    env = np.clip(np.sin(t * np.pi), 0.0, 1.0) ** 1.6
    # Simple moving average lowpass sweep
    k = np.ones(12, dtype=np.float32) / 12.0
    sm = np.convolve(noise, k, mode="same") * env
    return np.stack([sm, sm], axis=1)


def build_parallel_audio(plan, work_dir, lang="fr", use_gemini_tts=True):
    """Synthesizes voice clips in parallel, normalizes, and produces mix.wav + timeline."""
    os.makedirs(work_dir, exist_ok=True)
    ffmpeg_exe = imageio_ffmpeg.get_ffmpeg_exe()
    loc = LOCALES.get(lang, LOCALES["fr"])
    api_key = load_gemini_api_key() if use_gemini_tts else ""
    schemas = plan["schemas"]
    n_schemas = len(schemas)

    def synth_one(idx, sc):
        seg_id = sc["id"]
        txt = sc["voiceText"]
        raw_wav = os.path.join(work_dir, f"{seg_id}_raw.wav")
        raw_mp3 = os.path.join(work_dir, f"{seg_id}_raw.mp3")
        clean_wav = os.path.join(work_dir, f"{seg_id}_clean.wav")
        events = []

        used_input = None
        if api_key:
            try:
                events = _call_gemini_tts_clip(txt, api_key, loc["tts_cue"], raw_wav)
                used_input = raw_wav
            except Exception as exc:
                print(f"[TTS FALLBACK {seg_id}] {exc}", flush=True)

        if used_input is None:
            events = asyncio.run(_edge_tts_clip(txt, loc["edge_voice"], raw_mp3))
            used_input = raw_mp3

        af_voice = (
            "highpass=f=85,equalizer=f=220:t=q:w=1.2:g=1.6,"
            "equalizer=f=3100:t=q:w=1.4:g=2.0,"
            "acompressor=threshold=-18dB:ratio=2.3:attack=10:release=110"
        )
        res = subprocess.run(
            [ffmpeg_exe, "-y", "-i", used_input, "-af", af_voice, "-ar", str(SR), "-ac", "2", clean_wav],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
        )
        if res.returncode != 0:
            raise RuntimeError(f"FFmpeg audio normalize failed for {seg_id}: {res.stderr.decode('utf-8', 'ignore')[-400:]}")
        arr = _load_wav_stereo(clean_wav)
        trimmed, lead_trim = _trim_silence(arr)
        return idx, seg_id, trimmed, lead_trim, events

    clips = [None] * n_schemas
    with ThreadPoolExecutor(max_workers=min(4, max(1, n_schemas))) as pool:
        futs = [pool.submit(synth_one, i, sc) for i, sc in enumerate(schemas)]
        for fut in futs:
            idx, seg_id, trimmed, lead_trim, events = fut.result()
            clips[idx] = (seg_id, trimmed, lead_trim, events)

    cur_t = 0.25
    inter_gap = 0.24
    include_synthesis = n_schemas >= 3
    syn_dur = 4.2 if include_synthesis else 0.0
    outro_dur = 2.4

    tl_segs = []
    voice_placements = []
    for idx, (sc, clip) in enumerate(zip(schemas, clips)):
        seg_id, trimmed, lead_trim, events = clip
        dur_s = max(3.5, len(trimmed) / float(SR))
        fade_n = min(int(0.01 * SR), len(trimmed) // 4)
        if fade_n > 0:
            trimmed[:fade_n] *= np.linspace(0.0, 1.0, fade_n)[:, None]
            trimmed[-fade_n:] *= np.linspace(1.0, 0.0, fade_n)[:, None]
        t0 = round(cur_t, 4)
        t1 = round(cur_t + dur_s, 4)
        words = _build_word_timings(events, sc["voiceText"], dur_s, lead_trim)
        for w in words:
            w["abs_start"] = round(t0 + w["start"], 4)
            w["abs_end"] = round(min(t1, t0 + w["end"]), 4)
        tl_segs.append({
            "id": seg_id,
            "title": sc["title"],
            "text": sc["voiceText"],
            "t0": t0,
            "t1": t1,
            "dur": round(dur_s, 4),
            "words": words,
        })
        voice_placements.append((t0, trimmed))
        cur_t = t1 + (inter_gap if idx < n_schemas - 1 else 0.14)

    synthesis_start = round(cur_t, 4)
    outro_start = round(synthesis_start + syn_dur, 4)
    total_dur = round(outro_start + outro_dur, 3)

    # Mix voice + bed + transitions
    total_n = int(round(total_dur * SR)) + 2048
    bed = _synth_studio_bed(total_n / float(SR))
    mix = bed.copy()
    voice_env = np.zeros(total_n, dtype=np.float32)

    for t0, arr in voice_placements:
        s0 = int(round(t0 * SR))
        s1 = min(total_n, s0 + len(arr))
        if s1 > s0:
            mix[s0:s1] *= 0.42
            mix[s0:s1] += arr[:s1 - s0] * 0.94
            voice_env[s0:s1] = 1.0

    whoosh = _synth_whoosh(0.32)
    for seg in tl_segs[1:]:
        w0 = max(0, int(round((seg["t0"] - 0.16) * SR)))
        w1 = min(total_n, w0 + len(whoosh))
        if w1 > w0:
            mix[w0:w1] += whoosh[:w1 - w0]

    mix = np.nan_to_num(mix, nan=0.0, posinf=0.0, neginf=0.0)
    peak = float(np.max(np.abs(mix)))
    if peak > 0.94:
        mix *= 0.94 / peak

    mix_wav = os.path.join(work_dir, "mix.wav")
    pcm16 = (np.clip(mix[:int(round(total_dur * SR))], -1.0, 1.0) * 32767.0).astype(np.int16)
    with wave.open(mix_wav, "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(pcm16.tobytes())

    return {
        "total_duration": total_dur,
        "synthesis_start": synthesis_start,
        "include_synthesis": include_synthesis,
        "outro_start": outro_start,
        "segments": tl_segs,
    }, mix_wav
