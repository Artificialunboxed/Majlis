# Majlis – Play

Arabic and English Flutter client with shared Rust game rules, an Axum API, PostgreSQL, Redis and LiveKit. This is a development build. The release checklist below records what still needs validation.

## Majlis 2.0 · Android test release

[Download Majlis-2.0.apk (20.1 MB)](https://raw.githubusercontent.com/Artificialunboxed/Majlis/0b59e2bf41c2a59a958e975e3344593b602c8f4b/Majlis-2.0.apk) · [SHA-256 checksum](https://raw.githubusercontent.com/Artificialunboxed/Majlis/0b59e2bf41c2a59a958e975e3344593b602c8f4b/Majlis-2.0.apk.sha256)

Play 11 games offline in Arabic or English. Tap the trophy on the home screen to enter the Majlis Cup. Win two of three rounds across Baloot, Jackaroo and Ludo to earn a trophy.

### Install on Android

1. On an ARM64 phone running Android 8.0 or later, download the APK above. If updating the matching v1.3 test build, keep it installed to retain local saves.
2. Open **Files → Downloads → Majlis-2.0.apk**. If prompted, allow your browser or file manager to install unknown apps for this installation, then turn that permission off again.
3. Tap **Install** or **Update**, then **Open**. Choose a language and tap **Continue offline**. Returning guests go straight to the library.

### Changes since v1.3

- Multiplayer rejects duplicate turns and ignores stale updates.
- Private tables support retrying voice and video. Backgrounding the app requests microphone and camera shutdown.
- Nearby players can join using a private network address and six-digit PIN. Use trusted Wi-Fi.
- Solo profiles track XP, streaks, trophies and per-game results on the device.
- The API includes liveness and readiness checks. This build disables purchases.

### Screenshots

Arabic library | Solo profile and cup | Baloot | Jackaroo
---|---|---|---
<img alt="Arabic library" width="175" src="https://raw.githubusercontent.com/Artificialunboxed/Majlis/v2.0.0/apps/mobile/test/goldens/hub_ar_402.0.png"> | <img alt="Majlis Cup" width="175" src="https://raw.githubusercontent.com/Artificialunboxed/Majlis/v2.0.0/apps/mobile/test/goldens/cup_en.png"> | <img alt="Baloot" width="175" src="https://raw.githubusercontent.com/Artificialunboxed/Majlis/v2.0.0/apps/mobile/test/goldens/baloot_ar.png"> | <img alt="Jackaroo" width="175" src="https://raw.githubusercontent.com/Artificialunboxed/Majlis/v2.0.0/apps/mobile/test/goldens/jackaroo_en.png">

These previews come from Flutter widget tests.

### Testing limits

This APK uses a development certificate. Online sign-in, multiplayer and media target a development server through the Android emulator. Use test details only. Nearby hosting requires a signed host pass. Real-device media, network switching and performance still need validation.

APK SHA-256 is `887cd6d483bb47fa7cffc6514435a8c21d62cb2a6a9e5e6913a0ad0795697cea`.

## Local development

Use Rust stable with edition 2024 support, Flutter 3.29.3, Python 3.11+, OpenSSL, Docker Compose v2 and a Bash shell. Install the Python dependencies in a virtual environment. Android ARM64 uses JDK 21, SDK 36, NDK 27.0.12077973 and API 26+. An iOS device build requires macOS, Xcode, CocoaPods and iOS 16+.

```sh
python3 -m pip install -r tools/pack-builder/requirements.txt
tools/dev up
tools/dev android
tools/dev run
```

The first command after installation generates a private local .env, signs packs, builds the server and starts Compose. Keep that file private and preserve it across restarts. The launcher passes only public verification keys into Flutter. For a physical iPhone, substitute `tools/dev ios` for the Android step. The iOS linker configuration targets arm64 devices, not simulators.

For an Android ARM64 emulator the API, LiveKit and pack URLs default to 10.0.2.2 on ports 8080, 7880 and 9000. For devices set CDN_URL to the reachable packs directory before generating the catalog, and pass `--dart-define=API=https://your-api` and `--dart-define=LIVEKIT=wss://your-sfu` to the run command. Compose binds HTTP to loopback. Use a private development tunnel or reverse proxy for devices. Do not expose dev OTP publicly.

Choose English or Arabic first. Choose Continue offline to play any of the eleven games solo without downloading packs. For sandbox sign-in request a code for a test number and enter 123456. This code is accepted only with ENV=dev and a fresh challenge. Private table invites copy a majlis://join link. Hold a downloaded game tile to remove its files. The host subscription is required only for nearby hosting. A guest joins over Wi-Fi via QR or discovery.

### Playing at the table

Tap a card to play it or narrow the available moves. Tap a highlighted marble or square to choose a board move. Use the music icon to mute or restore table sounds. Run `python3 tools/sounds.py` from the repository root to regenerate the six WAV cues.

Baloot starts with five cards per player and one exposed card. The first bidding round offers Hokom in the exposed suit. The final two bidders can choose Ashkal to give their partner the upcard and the Sun contract. The second round offers Hokom in the other suits. Eight consecutive passes trigger a redeal. Jackaroo treats occupied starts protected by their owner as barriers. These are house rules for playtesting.

The engine tests cover 550 four-player games and 205 games across supported player counts. Focused cases cover Ashkal, redeals, protected starts and a winning split seven.

## Checks

```sh
tools/dev rust
tools/dev test
```

The Rust integration test writes test accounts and rooms. Use disposable local databases. It exercises OTP replay prevention, membership, media claims, two-client state synchronization, stale revisions, chat rejection and offline signatures. The engine runs 50 seeded four-player simulations per game. The Flutter tests use a Linux shared library built from the same crate. They exercise signed pack resume, checksum failure, installation, removal, host passes, four loopback sockets and localized screen goldens. The pack test requires the public key generated by tools/dev packs.

## Operations and release checklist

* Build the API image with the checked-in Dockerfile. The Compose file is for local development. In production set ENV to production, inject DATABASE_URL and REDIS_URL, and set MANIFEST to the mounted catalog. Provide independent random SESSION_KEY, PHONE_SALT, HOST_SEED, LIVEKIT_API_KEY and LIVEKIT_API_SECRET values of at least 32 characters. Protect the offline signing seed and use PACK_SEED only in the pack build environment. Pin both public keys in the mobile build. Use TLS and restrict database and Redis access to the API.
* For SMS configure UNIFONIC_SID and UNIFONIC_SENDER, plus TWILIO_SID, TWILIO_TOKEN and TWILIO_SERVICE for fallback. Verify sender registration and consent requirements in KSA. Contact sync accepts SHA-256 hex of the supplied salt concatenated with an E.164 number.
* Register majlis_host_monthly and majlis_host_yearly on both stores. Configure APPLE_BUNDLE and GOOGLE_PACKAGE with the application identifiers. The backend expects fresh APPLE_STORE_TOKEN and GOOGLE_PUBLISHER_TOKEN bearer credentials. Automate renewal before deployment. Test real purchases, refunds, cancellation and store notification reconciliation before enabling paid access. The current Apple verifier reads production subscription status directly over HTTPS. Store notifications and independent Apple JWS chain validation are outstanding.
* Deploy to a measured Gulf region. AWS me-central-1 is UAE and me-south-1 is Bahrain. Benchmark both from Saudi networks. Place LiveKit close to clients with public ICE candidates, UDP media, TCP fallback, TLS signaling and TURN/TLS on a dedicated public endpoint with a valid certificate. Use the same issuer credentials as the API. Test restricted-network calls, microphone shutdown and pre-encode blur on real devices. The included LiveKit YAML is for local testing.
* The pack builder produces signed data-only ZIP files, localized metadata, WebP felt artwork and a trivia expansion. Nginx serves them locally. Upload dist to a range-capable CDN for production. The packs still need game-specific art, sound and fuller integration into play.
* Review local variants, team scoring, bid and project edge cases, game-specific bot strategy and bilingual question quality with Saudi players and teachers. The simulation and structural tests do not establish curriculum accuracy or rule completeness.
* Field-test BLE and mDNS. Android currently uses the test manufacturer identifier 0xffff. Obtain a production identifier before distribution. QR and mDNS use local IP and PIN. Harden invitation authentication, session recovery, device binding, transport encryption and background hosting before release. Production contact-picker UI, full platform permission localization, open-mic settings and latency measurements remain outstanding.
* Build and sign using the store-owned keys outside the repository. Check APK size with `flutter build apk --release --target-platform android-arm64 --analyze-size` including the public-key and endpoint defines above. Archive and measure an IPA separately on macOS. Never ship a debug certificate or the local Compose credentials.

## Build evidence and limitations

The cloud checks used Flutter 3.29.3, a JDK 21 toolchain, PostgreSQL 16, Redis 7 and an Android ARM64 toolchain. Gradle 8.11.1 and AGP 8.10.1 are pinned. In this cloud session Google's Flutter Maven endpoint and JitPack returned HTTP 403. The local container used its installed Flutter engine JARs and compiled the AudioSwitch source at commit 89582c47c9a04c62f90aa5e57251af4800a62c9a. Those temporary Gradle repository overrides are environment-specific. Standard builds require access to the configured upstream repositories. Rebuild with the normal repositories before distributing.

Run `python3 apps/mobile/l10n/generate.py` after editing the paired ARB catalogs, then format lib/messages.dart. Some labels and the game titles still live beside their widgets. The tests include an Arabic solo smoke check for all eleven games and additional simulations across supported seat counts. Golden files are regression baselines from this implementation. The Ludo table fixture uses the standard dark Material theme to isolate the board.

The signed test APK is for internal evaluation. It targets 64-bit ARM Android devices. Online services default to the development emulator host. On a standalone phone, use Continue offline and a bundled title to try the game without a backend. The standalone package does not contain development server credentials. It is not provisioned for store distribution.

### Android 1.2 playtest

Continue offline remembers guest entry on this device. Use the sign-in icon to return to the account screen. The home banner opens the most recent solo game, defaulting to Baloot. The settings button controls sounds and haptics independently. Swipe up on a card with a single direct play or use tap controls. The restart arrow asks before replacing a saved game.

Solo saves are device-local and shared by anyone using that installation. Each game keeps its latest unfinished match in SharedPreferences. A versioned move log records the deal seed, player input, elapsed times and bot difficulty at each move. Restoring runs those moves through the same engine, yielding every 24 entries. The active turn timer starts over on resume. Changed engine semantics require save migration or a version bump. Longer games require more replay time. Online games and nearby tables use their existing connection flows.

Run test/solo_test.dart to compare restored views after switching games and test/return_test.dart for guest entry and Baloot recovery through the UI. Linux test timings cannot establish Android startup time, battery consumption or frame rate.

### Android 1.3 playtest

Hard solo turns in Baloot, Tarneeb, Jackaroo and Ludo use strategy 13. Each new bot request records that policy in the local log. Requests without a policy still use the original decision rules so 1.2 saves replay consistently. The Rust tactical test runs 20 seeds for each of the four games.

The table keeps the last received view read-only after a disconnect, retries after 1, 2, 4 and 8 seconds, then offers manual retry. Nearby clients reuse the in-memory seat ticket while the host and app remain open. Joining a new socket requests fresh state and never resubmits a previous play. This does not recover a stopped host, an expired online token, or a terminated app. Check Wi-Fi changes, voice and video on physical devices before distribution. Default online URLs still point to the Android emulator host.

### 2.0 Android test release

This is a development-signed ARM64 build for Android 8 or later. The standalone test path is language selection → Continue offline → trophy → Start cup. A returning offline player goes straight to the library. Keep the previous app installed when updating so Android retains local game logs. Clearing app storage removes progress.

| Checkpoint | Behaviour to check |
| --- | --- |
| 1.4 | Tap a multiplayer action twice. Only one command should leave the phone. A missing acknowledgment after eight seconds starts recovery. No command is automatically repeated. |
| 1.5 | In a private room, background the app while holding the talk control. Check on a second device that the camera and microphone stop. Resume and re-enable deliberately. Invite codes copy a private link. |
| 1.6 | Open the host QR dialog and join with its IP and PIN on the same trusted Wi-Fi. Reject expired or unknown reconnect tickets. Nearby play still uses unencrypted local WebSockets and requires a signed hosting pass. |
| 1.7 | Open the trophy panel. Pick a portrait and start the three-round solo cup. Complete Baloot, Jackaroo and Ludo in order. Two wins earn one trophy. Each completed solo match adds 10 XP, plus 15 for a win. Each 100 XP adds a level. Stats are shared on the device. |
| 1.8 | Test builds disable store interactions. Enabling the purchase path requires an HTTPS API and an explicit ENABLE_BILLING=true compile-time define. The API must verify the purchase and return a signed host pass. Keep billing disabled until store testing and reconciliation are complete. |
| 2.0 | Verify the next-round control, XP summary, saved-match replay, Arabic and English layouts, and installation over the last test build. |

GET /health/live returns 204 when the API responds. GET /health/ready returns 204 when Postgres and Redis answer within two seconds and 503 otherwise. The readiness probe excludes LiveKit, SMS and stores. API request bodies are capped at 256 KiB. The default development endpoints target the Android emulator host. Online rooms require an accessible server, signed catalog and valid credentials. This package does not provision external services.

For release validation run tools/dev rust against disposable development data, then tools/dev test with Flutter and the generated pack keys. The mobile tests include stubbed privacy shutdown checks, a four-client loopback table, stale revision handling and a complete native solo cup. Test real background behaviour, Wi-Fi switching, microphone and camera controls, thermal performance, signup, entitlement expiry and store signing on devices before public distribution.
