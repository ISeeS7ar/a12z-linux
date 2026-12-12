// /etc/firefox-esr/a12z-hwdec.js: hardware video decoding through VA-API.
// Works only together with MOZ_DISABLE_RDD_SANDBOX=1 (set in /etc/environment.d/50-a12z-va.conf): the sandbox of
// Firefox's decoder process blocks /dev/media0 and /dev/video0. Without it Firefox falls back to software by itself.
pref("media.ffmpeg.vaapi.enabled", true);
pref("media.hardware-video-decoding.force-enabled", true);
// The decoder has no AV1. With AV1 off, sites such as YouTube send VP9 or H.264, which it has.
pref("media.av1.enabled", false);
