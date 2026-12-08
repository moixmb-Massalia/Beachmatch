# -*- coding: utf-8 -*-
"""
BeachMatch Cloud Function (Python 3.12 / Cloud Run) :
Triggers on creation of Firestore `tactical_videos/{videoId}` and generates a pro
720x1280 3D broadcast tactical match video, uploads MP4 + poster to Firebase Storage
(`tactical_videos/{videoId}/`, auto-deleted after 5 days by GCS lifecycle rule),
updates Firestore progress in real time, and sends a localized FCM notification.
"""

from datetime import datetime, timedelta, timezone
import os
import shutil
import traceback
from firebase_admin import initialize_app
from firebase_functions import firestore_fn, options

initialize_app()

BUCKET_NAME = "beach-tennis-216f4.firebasestorage.app"
PUBLIC_SHARE_BASE = "https://beach-tennis-216f4.web.app/tactique"


def _set_progress(doc_ref, **fields):
    doc_ref.update(fields)


@firestore_fn.on_document_created(
    document="tactical_videos/{videoId}",
    region="europe-west1",
    memory=options.MemoryOption.GB_8,
    cpu=4,
    timeout_sec=300,
    secrets=["GEMINI_API_KEY"],
)
def on_tactical_video_created(event: firestore_fn.Event[firestore_fn.DocumentSnapshot | None]):
    from firebase_admin import firestore, messaging, storage
    from tactics_ai import LOCALES, build_parallel_audio, generate_tactical_plan
    from tactics_renderer import render_tactical_video

    snap = event.data
    if snap is None or not snap.exists:
        return

    video_id = event.params["videoId"]
    data = snap.to_dict() or {}
    if data.get("status") not in (None, "queued"):
        return

    db = firestore.client()
    doc_ref = db.collection("tactical_videos").document(video_id)
    work_dir = os.path.join("/tmp", f"tactic_{video_id}")
    os.makedirs(work_dir, exist_ok=True)

    lang = (data.get("lang") or "fr").lower()
    if lang not in LOCALES:
        lang = "fr"
    loc = LOCALES[lang]
    raw_format = str(data.get("format") or "dh").strip().lower()
    if raw_format in ("dd", "df", "double_dames", "dames", "women"):
        match_format = "dd"
    elif raw_format in ("dx", "double_mixtes", "double_mixte", "mixte", "mixed"):
        match_format = "dx"
    else:
        match_format = "dh"
    conditions = data.get("conditions") or "calm"
    share_url = f"{PUBLIC_SHARE_BASE}/{video_id}"

    try:
        _set_progress(doc_ref, status="processing", step="analyzing", progress=15)

        plan, first_names = generate_tactical_plan(data)
        _set_progress(
            doc_ref,
            step="voice",
            progress=35,
            matchTitle=plan["matchTitle"],
            playerFirstNames=first_names,
            goldenRules=plan["goldenRules"],
            schemasSummary=[
                {"title": s["title"], "badge": s["badge"], "text": s["voiceText"]}
                for s in plan["schemas"]
            ],
        )

        tl, mix_wav = build_parallel_audio(plan, work_dir, lang=lang, use_gemini_tts=False)
        _set_progress(doc_ref, step="rendering", progress=60)

        out_mp4 = os.path.join(work_dir, "plan.mp4")
        poster_jpg = os.path.join(work_dir, "poster.jpg")
        stats = render_tactical_video(
            plan=plan,
            tl=tl,
            mix_wav=mix_wav,
            out_mp4=out_mp4,
            poster_jpg=poster_jpg,
            match_format=match_format,
            conditions=conditions,
            lang=lang,
            share_url=share_url,
            max_workers=4,
        )

        _set_progress(doc_ref, step="uploading", progress=90)

        bucket = storage.bucket(BUCKET_NAME)
        mp4_blob = bucket.blob(f"tactical_videos/{video_id}/plan.mp4")
        mp4_blob.cache_control = "public, max-age=432000"
        mp4_blob.upload_from_filename(out_mp4, content_type="video/mp4")
        mp4_blob.make_public()
        video_url = mp4_blob.public_url

        poster_url = ""
        if os.path.exists(poster_jpg):
            p_blob = bucket.blob(f"tactical_videos/{video_id}/poster.jpg")
            p_blob.cache_control = "public, max-age=432000"
            p_blob.upload_from_filename(poster_jpg, content_type="image/jpeg")
            p_blob.make_public()
            poster_url = p_blob.public_url

        expires_at = datetime.now(timezone.utc) + timedelta(days=5)
        _set_progress(
            doc_ref,
            status="ready",
            step="ready",
            progress=100,
            videoUrl=video_url,
            posterUrl=poster_url,
            shareUrl=share_url,
            durationSec=stats["duration_sec"],
            renderSec=stats["render_sec"],
            sizeMb=stats["size_mb"],
            expiresAt=expires_at,
            completedAt=firestore.SERVER_TIMESTAMP,
        )

        # Send localized FCM notification if user has an FCM token
        uid = data.get("userId")
        if uid:
            try:
                user_doc = db.collection("users").document(uid).get()
                fcm_token = (user_doc.to_dict() or {}).get("fcmToken") if user_doc.exists else None
                if fcm_token:
                    msg = messaging.Message(
                        notification=messaging.Notification(
                            title=loc["notif_title"],
                            body=loc["notif_body"].format(match=plan["matchTitle"]),
                        ),
                        data={
                            "type": "tactical_video_ready",
                            "videoId": video_id,
                            "route": f"/tactique/{video_id}",
                        },
                        token=fcm_token,
                    )
                    messaging.send(msg)
            except Exception as push_err:
                print(f"[FCM WARNING] {push_err}", flush=True)

    except Exception as exc:
        traceback.print_exc()
        doc_ref.update({
            "status": "error",
            "step": "error",
            "errorMessage": str(exc)[:400],
        })
    finally:
        shutil.rmtree(work_dir, ignore_errors=True)
