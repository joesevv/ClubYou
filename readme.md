Project by Kasen Sinclair and Joseph Severino

ClubYou

---

## What ClubYou is now

A classroom chat app. Teachers create a class and hand out an 8-character join
code; the class QR screen shows that same code, and any phone camera app reads
it, so the app needs no camera of its own. Students type the code to join, read
the feed, reply, and upvote/downvote. A teacher can flip a room to **Reactions
only**, which locks the composer for students but leaves voting on.
Announcements are highlighted.

Two halves in this one repo:

| Folder    | What it is                                                          |
| --------- | ------------------------------------------------------------------- |
| `lib/`    | The Flutter (Android) client — plain `StatefulWidget`, no state framework. |
| `server/` | Node 25 + TypeScript + Express 5 + `ws`, SQLite via `node:sqlite`.   |

The app reads over REST and then subscribes to one WebSocket for live
`message.created`, `message.deleted`, `vote.updated`, `class.updated` and
`member.joined` frames.

## Folder layout

```
ClubYou/
  lib/
    main.dart           (Kasen) app root; now titled ClubYou, opens SignInScreen
    class_model.dart    (Kasen) the class model, extended with the server fields
    home_screen.dart    (Kasen) "My Classes"; now loads from GET /classes
    chat_screen.dart    (Kasen) the class conversation; now the real backed chat
    config/             API base URL, Google client ID, class palette
    models/             user, member, message, chat_event (WebSocket frames)
    services/           REST client, WebSocket client, auth, locator, fakes
    screens/            sign_in, join_class, create_class, class_qr
    widgets/            composer, message_tile, members_drawer, avatar, …
    util/               join-code parsing, relative time, colour helpers
  test/                 96 unit + widget tests (fakes, no network)
  integration_test/     the real end-to-end flow (needs an emulator + server)
  server/
    src/                index, app, routes/, ws.ts, auth.ts, access.ts, dto.ts …
    test/               node:test suites (94 tests)
    .env.example        copy to .env before starting
  SETUP_GOOGLE.md       real Google sign-in, start to finish
```

`main.dart`, `class_model.dart`, `home_screen.dart` and `chat_screen.dart` are
Kasen's files. Everything under `config/`, `models/`, `services/`, `screens/`,
`widgets/`, `util/` and `server/` was added on top of them.

## Quick start

**1. Server**

```bash
cd server
npm install
cp .env.example .env      # .env MUST exist — node --env-file fails without it
npm start                 # http://127.0.0.1:8080  (ws://127.0.0.1:8080/ws)
```

`GET /health` should answer `{"ok":true,"devLogin":true,"version":"1.0.0"}`.

**2. App**

Open the **repo root** in Android Studio, pick the `Pixel_10a` AVD and press
Run. The default `API_BASE_URL` is `http://10.0.2.2:8080`, which is how the
emulator reaches the host's loopback — no configuration needed. From a terminal
it is `flutter run -d emulator-5554`.

**3. Sign in**

While the server reports `devLogin: true`, the sign-in screen offers a
**Developer sign-in** card: one-tap presets *Teacher — Ms. Rivera*
(`teacher@example.com`) and *Student — Alex Chen* (`alex@example.com`), plus a
custom name/email/role form. No Google Cloud setup needed for this path.

## How teachers are chosen

The **server** decides, from `TEACHER_EMAILS` in `server/.env` — a
comma-separated list, matched case-insensitively, re-evaluated on *every* login.
There is no "I am a teacher" switch in the app, on purpose. Out of the box:

```
TEACHER_EMAILS=teacher@example.com
```

Add your own address to that list to sign in as a teacher with real Google
sign-in.

## Google sign-in

Developer sign-in needs nothing. Real Google sign-in needs a Google Cloud
project, an Android OAuth client and a Web OAuth client — the whole procedure is
in [`SETUP_GOOGLE.md`](SETUP_GOOGLE.md). The Web client ID is already baked
into `lib/config/app_config.dart`, so a default build shows the **Sign in with
Google** button with no extra run args;
`--dart-define=GOOGLE_SERVER_CLIENT_ID=…apps.googleusercontent.com` is an
optional override.

## Testing with two accounts

One emulator is enough. Sign in with the **Teacher** preset, create a class,
open the QR screen and note the 8-character join code, then use the account
avatar in the app bar to **Sign out**. Sign back in with the **Student** preset,
tap the **+** (or the FAB), choose Join class, and type that code. Both accounts
share one device; the server does not care. Post as one, watch it arrive on the
other — the second screen updates from WebSocket frames alone.

## Running the tests

```bash
# server — 94 tests, no network, fresh in-memory DB per suite
cd server && npm run typecheck && npm test

# app — 96 unit + widget tests against hand-written fakes
flutter analyze && flutter test
```

The end-to-end pass needs a running server and a booted emulator. Blank the
Google client ID for it: the test drives the developer card, and on a device
that already holds a Google account the silent sign-in would otherwise succeed
on the first frame and skip straight past it.

```bash
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/app_flow_test.dart -d emulator-5554 --dart-define=GOOGLE_SERVER_CLIENT_ID=
```

## OneDrive build gotcha

This repo lives under OneDrive, which dehydrates files inside the Flutter
`build/` directory. Gradle then fails with `not a regular file` or an
`AccessDenied`. The fix, from the repo root:

```bash
rm -rf build && mkdir build
```

```powershell
attrib +P -U build      # mark it "always keep on this device"
```

then build again.
