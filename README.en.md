<div align="center">

<img src="docs/logo.png" width="112" alt="Watch & Shadow logo">

# 看片跟读 (Watch & Shadow)

**Understand an English video, then shadow it, and keep the words and sentences that matter.**

[![Release](https://img.shields.io/github/v/release/HenryHam88/vlog-english?color=8FA68B&label=release)](https://github.com/HenryHam88/vlog-english/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/HenryHam88/vlog-english/total?color=A3B1BD)](https://github.com/HenryHam88/vlog-english/releases)
[![License](https://img.shields.io/github/license/HenryHam88/vlog-english?color=D9CBB4)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Android%207.0%2B-8FA68B?logo=android&logoColor=white)](#download)
[![Flutter](https://img.shields.io/badge/Flutter-3.50-02569B?logo=flutter&logoColor=white)](https://flutter.dev)

[简体中文](README.md) | **English**

</div>

Watch & Shadow is an open-source Android app for learning English from video. First you watch for comprehensible input; shadowing is a separate module. Cards and favorites are created only when you choose to keep a word or a sentence. Learning data stays on the device. There is no login.

## Screenshots

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/1_home_light.png" width="190"><br><sub>Home (light)</sub></td>
    <td align="center"><img src="docs/screenshots/2_watch_light.png" width="190"><br><sub>Watch</sub></td>
    <td align="center"><img src="docs/screenshots/3_shadow_light.png" width="190"><br><sub>Shadowing</sub></td>
    <td align="center"><img src="docs/screenshots/4_flashcards_light.png" width="190"><br><sub>Flashcards</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/5_settings_light.png" width="190"><br><sub>Settings</sub></td>
    <td align="center"><img src="docs/screenshots/6_home_dark.png" width="190"><br><sub>Home (dark)</sub></td>
    <td align="center"><img src="docs/screenshots/7_watch_dark.png" width="190"><br><sub>Watch (dark)</sub></td>
    <td align="center"><img src="docs/screenshots/8_settings_dark.png" width="190"><br><sub>Settings (dark)</sub></td>
  </tr>
</table>

## Features

- **Watch only** — local video or YouTube, bilingual sentence cards synced to the player clock. Pasting a YouTube link tries public captions first, then transcribes the audio in the background if needed. No microphone on this screen.
- **Shadowing** — a separate entry. A line plays, then the app auto-pauses for a window slightly longer than that line. You can record and play your take against the original. No score; no auto-advance after recording. Optional single-sentence loop.
- **Flashcards** — a per-video deck and a de-duplicated master deck. Cards come only from a word you tapped, something you favorited, or an AI suggestion you confirmed.
- **CET-4 / CET-6** — built-in alphabetical lists extracted from ECDICT (MIT). See which words from this video, or from the whole list, you have not learned yet, in list order.
- **Favorites** — manual bookmarks only.
- **AI tutor** — a bottom sheet on watch and shadowing screens that keeps the video visible. Context is this video’s captions, the current sentence, and saved words from this video.
- Light, dark, and follow-system themes, with capsule-shaped buttons.
- A bundled demo clip so you can try the flow offline, with no API keys.

## Download

Get the latest build from [Releases](https://github.com/HenryHam88/vlog-english/releases/latest). Android 7.0+ is required. You can install over a previous build; local data is kept.

| Package | Devices |
| --- | --- |
| `vlog-english-<version>-arm64-v8a.apk` | **Most phones (recommended)** |
| `vlog-english-<version>-armeabi-v7a.apk` | Older 32-bit devices |
| `vlog-english-<version>-x86_64.apk` | Emulators and x86 tablets |

Signing certificate SHA-256: `0C:96:97:41:BC:ED:A1:A6:06:74:40:AD:CF:3A:46:04:4C:DF:8C:18:CD:5F:CA:A7:0C:65:1C:4B:47:D1:69:31`.

## Known limitations

- Importing or playing YouTube needs a network path to YouTube. The app first tries official/public captions; if none exist, it downloads audio-only media into the app sandbox and transcribes it (an ASR key must be set in Settings). Caption and audio endpoints are fragile and ToS/region sensitive. If audio cannot be fetched, fall back to a local video plus SRT/VTT — that is the fallback, not the default happy path after pasting a link.
- Local video does not need YouTube.
- DeepSeek and Alibaba Cloud Bailian usually work on mainland networks. OpenAI, Groq, Azure, and Deepgram need overseas reachability.
- Automatic translation needs a model assigned to “Organize & translate” (Me → Models → Model roles). Providers are configured once (DeepSeek, Bailian, OpenAI, Groq, Deepgram or any OpenAI-compatible custom endpoint), each with “Fetch models” and “Test connection”. Without one, English timed cards still work, and “Organize translation” remains available later.
- The app does not analyze video frames and does not score shadowing.
- Android only; no multi-device sync yet.

## Build from source

Flutter 3.50 (stable), the Android SDK, and JDK 17 are required.

```bash
git clone https://github.com/HenryHam88/vlog-english.git
cd vlog-english
flutter pub get
flutter test
flutter build apk --release --split-per-abi
```

Release signing is read from `android/key.properties` or the path in `VLOG_ENGLISH_KEY_PROPERTIES`. If that file is missing, the debug keystore is used. Never commit the keystore.

See [docs/architecture.md](docs/architecture.md) for a short map of the code.

## License

[MIT License](LICENSE). The CET lists come from [ECDICT](https://github.com/skywind3000/ECDICT) (MIT). The demo short *A Morning at the Harbor Cafe* is original CC0 artwork and script; spoken audio was synthesized with eSpeak NG (GPL-3.0 for the synthesizer).
