# Demo build

`demo/main.dart` runs the real Zirr Invoice screens on made-up data kept in memory: no Supabase, no JoFotara. It exists
for the landing page's pictures and the demo video, and lives outside `lib/` so the app itself never runs on stand-in
data (ARCHITECTURE.md, rule 3; `tool/check_layers.sh` keeps it out of `lib/`).

JoFotara has no sandbox, so in this build "Send to JoFotara" answers *cleared* with a made-up QR after a short wait, and
Zirr Agent gives fixed answers to its three suggested questions. Anything shown from it is labelled as demo data.

```bash
flutter build web --release -t demo/main.dart --no-web-resources-cdn -o build/demo
cd build/demo && python3 -m http.server 8811
```

The recording scripts used for the January 2027 launch video (Playwright screencast at 1080p, Arabic captions, title
and end cards, ffmpeg) are kept in the Arandas Tech project files under `zirr-invoice/launch/video-tools/`.
