# ClassChat server

Backend for ClassChat: a small classroom chat app. REST + WebSocket, implementing
**ClassChat API contract v1**. No build step — TypeScript is executed directly with `tsx`.

- **Stack:** Node 25 (ESM), TypeScript 5.9 (strict), Express 5, `ws` 8, Zod 4,
  `google-auth-library`, SQLite via the built-in `node:sqlite` module.
- **Storage:** a single SQLite file (WAL mode). No external database, no migrations tool —
  `src/schema.sql` is applied with `CREATE TABLE IF NOT EXISTS` on every start.

## Quick start

```bash
cd server
npm install
cp .env.example .env        # .env MUST exist: `node --env-file=.env` fails without it
npm start
```

```
[classchat] listening on http://127.0.0.1:8080  (ws://127.0.0.1:8080/ws)
[classchat] dev login ENABLED (POST /auth/dev is open — do not expose this server)
```

| Command             | What it does                                                        |
| ------------------- | ------------------------------------------------------------------- |
| `npm start`         | `node --env-file=.env --import tsx src/index.ts`                     |
| `npm run dev`       | same, plus `--watch` (restarts on file change)                       |
| `npm test`          | `node --import tsx --test "test/*.test.ts"` — 92 tests, no network   |
| `npm run typecheck` | `tsc --noEmit`                                                       |

`node:sqlite` prints `ExperimentalWarning: SQLite is an experimental feature` on start.
That is expected on Node 25 and harmless.

## Reaching the server from the Android client

| Client                     | Base URL                  | WebSocket                  |
| -------------------------- | ------------------------- | -------------------------- |
| Host machine / curl        | `http://127.0.0.1:8080`   | `ws://127.0.0.1:8080/ws`   |
| Android **emulator**       | `http://10.0.2.2:8080`    | `ws://10.0.2.2:8080/ws`    |
| **Physical phone on LAN**  | `http://<host-lan-ip>:8080` | `ws://<host-lan-ip>:8080/ws` |

`10.0.2.2` is the emulator's alias for the host loopback, so `HOST=127.0.0.1` is enough for
the emulator. **For a physical phone you must set `HOST=0.0.0.0`** (otherwise the server only
binds loopback and the phone gets connection-refused), put the phone on the same Wi-Fi, and
use the host's LAN IP. Android also blocks cleartext HTTP by default — the app needs a
network-security config permitting cleartext to that host for local development.

## Environment

Read from `.env` by `node --env-file`. Commit `.env.example`, never `.env`.

| Variable           | Default                | Meaning                                                                                     |
| ------------------ | ---------------------- | ------------------------------------------------------------------------------------------- |
| `PORT`             | `8080`                 | TCP port for HTTP and WebSocket (same port).                                                 |
| `HOST`             | `127.0.0.1`            | Bind address. Use `0.0.0.0` for a physical phone on the LAN.                                 |
| `GOOGLE_CLIENT_ID` | *(empty)*              | Google **Web** OAuth client ID, used as the ID-token audience. Empty ⇒ `/auth/google` → 503. |
| `TEACHER_EMAILS`   | *(empty)*              | Comma-separated teacher emails. Trimmed, case-insensitive. Re-evaluated on **every** login.  |
| `ALLOW_DEV_LOGIN`  | `false` unless `true`  | Enables `POST /auth/dev`. Forced off when `NODE_ENV=production`.                             |
| `DB_PATH`          | `./data/classchat.db`  | SQLite file. `:memory:` allowed. The parent directory is created on start.                   |
| `SESSION_TTL_DAYS` | `30`                   | Session lifetime.                                                                             |
| `NODE_ENV`         | `development`          | `production` disables dev login regardless of `ALLOW_DEV_LOGIN`.                              |

## Endpoints

All routes except `GET /health`, `POST /auth/google` and `POST /auth/dev` require
`Authorization: Bearer <sessionToken>`.

| Method | Path                              | Summary                                                                        |
| ------ | --------------------------------- | ------------------------------------------------------------------------------ |
| GET    | `/health`                         | `{ok, devLogin, version}` — no auth, tells the client if dev login is offered.  |
| POST   | `/auth/google`                    | Verify a Google ID token → `{token, user}`. Requires a verified email.          |
| POST   | `/auth/dev`                       | Password-less login for development → `{token, user}`. 404 when disabled.       |
| POST   | `/auth/logout`                    | 204. Deletes the calling session.                                               |
| GET    | `/me`                             | The calling `User`.                                                             |
| GET    | `/classes`                        | `{classes}` the caller belongs to, newest created first.                        |
| POST   | `/classes`                        | 201 `Class`. Requires `users.role == "teacher"`. Creator becomes class teacher. |
| POST   | `/classes/join`                   | Join by code. Accepts a bare code or `classchat://join?code=XXXXXXXX`.          |
| GET    | `/classes/:id`                    | One `Class`. 404 for non-members.                                               |
| PATCH  | `/classes/:id`                    | Update `chatMode`/`name`/`section`/`description`/`color`. Class teacher only.   |
| POST   | `/classes/:id/join-code/rotate`   | New join code. Class teacher only.                                              |
| GET    | `/classes/:id/members`            | `{members}` — teachers first, then students, alphabetical inside each group.    |
| GET    | `/classes/:id/messages`           | `{messages, hasMore}`. `?limit=1..100` (default 50), `?before=<ISO>`.           |
| POST   | `/classes/:id/messages`           | 201 `Message`. Body 1–2000 chars; optional `parentId`, `kind`.                  |
| DELETE | `/messages/:id`                   | 204. Soft delete. Author or a teacher of that class.                            |
| PUT    | `/messages/:id/vote`              | `{value: -1\|0\|1}` → `{messageId, upvotes, downvotes, score, myVote}`.         |

### Errors

Every failure — including unknown routes — returns
`{"error":{"code":"<CODE>","message":"<text>"}}`.

| Code                   | HTTP |
| ---------------------- | ---- |
| `VALIDATION`           | 400  |
| `UNAUTHORIZED`         | 401  |
| `FORBIDDEN`            | 403  |
| `CHAT_REACT_ONLY`      | 403  |
| `NOT_FOUND`            | 404  |
| `INVALID_JOIN_CODE`    | 404  |
| `ALREADY_MEMBER`       | 409  |
| `RATE_LIMITED`         | 429  |
| `GOOGLE_NOT_CONFIGURED`| 503  |
| `INTERNAL`             | 500  |

Malformed JSON and bodies over the 64 kb limit are reported as `400 VALIDATION`.
Unexpected exceptions are logged server-side with their stack and returned as
`500 {"error":{"code":"INTERNAL","message":"Internal error"}}`.

## WebSocket protocol (`/ws`)

Upgrades on any path other than `/ws` are destroyed. **The session token is never in the URL.**

Client → server:

| Frame                                    | Notes                                                                |
| ---------------------------------------- | -------------------------------------------------------------------- |
| `{"type":"auth","token":"..."}`          | **Must be the first frame, within 5 s**, else the server closes 4001. |
| `{"type":"subscribe","classId":"..."}`   | Requires membership; otherwise an `error`/`FORBIDDEN` frame.          |
| `{"type":"unsubscribe","classId":"..."}` | No acknowledgement frame is sent.                                     |
| `{"type":"ping"}`                        | Answered with `{"type":"pong"}`.                                      |

Server → client: `ready`, `subscribed`, `message.created`, `message.deleted`, `vote.updated`,
`class.updated`, `member.joined`, and `{"type":"error","code":"...","message":"..."}` with
code `UNAUTHORIZED`, `FORBIDDEN` or `BAD_REQUEST`.

Broadcasts go to every socket subscribed to that class, **including the originator**:

- `message.created` carries `myVote: 0` for everyone; top-level messages carry `replies: []`,
  replies carry no `replies` key. Clients should re-read their own vote state from REST.
- `class.updated` carries the `Class` **without `joinCode` and without `myRole`**.
- `member.joined` carries the `Member` **without `email`**.

Close code `4001` means "authentication failed or timed out". The server pings every 30 s and
terminates sockets that miss the pong, so clients should reconnect on close.

## Security notes — what is enforced, and where

| Rule                                                                          | Where                                                    |
| ----------------------------------------------------------------------------- | -------------------------------------------------------- |
| Bearer token required on every non-public route                               | `auth.requireAuth`, attached per route in `src/routes/*` |
| Session tokens: 32 random bytes, only the **sha256 hex** is stored             | `src/auth.ts`                                            |
| Expired sessions rejected and deleted; bulk purge at most once a minute        | `src/auth.ts` (`lookupSession` / `purgeExpired`)         |
| Membership checked server-side on every class/message route                    | `requireMembership` in `src/access.ts`                   |
| Non-members get **404, never 403** — class existence is never leaked           | `requireMembership`                                      |
| Teacher-only class actions check `memberships.role_in_class`, not `users.role` | `requireClassTeacher` in `src/access.ts`                 |
| `users.role == "teacher"` is checked **only** for class creation               | `POST /classes` in `src/routes/classes.ts`               |
| `joinCode` is emitted only when the viewer's `myRole == "teacher"`             | `buildClassDto` in `src/dto.ts`                          |
| Member `email` is emitted only to a teacher **of that class**                  | `GET /classes/:id/members`                               |
| Google login requires `email_verified === true`                                | `POST /auth/google`                                      |
| Google ID tokens verified against `GOOGLE_CLIENT_ID` as the audience           | `src/google.ts`                                          |
| Dev login 404s unless `ALLOW_DEV_LOGIN=true` **and** `NODE_ENV != production`  | `POST /auth/dev`                                         |
| Every request body validated with Zod; JSON limited to 64 kb                   | `src/validate.ts`, `express.json({limit:'64kb'})`        |
| 30 posts per minute per user (in-memory sliding window)                        | `src/ratelimit.ts`                                       |
| WebSocket auth by frame, never by URL; 5 s deadline; membership per subscribe  | `src/ws.ts`                                              |
| SQL is always parameterised (`?` placeholders)                                 | `src/db.ts` helpers                                      |

### ⚠️ Dev-login warning

`POST /auth/dev` issues a **real session for any email and any role, with no password**. Anyone
who can reach the port can mint a teacher account. It exists purely so the Flutter app can be
developed without Google OAuth set up.

- Keep `ALLOW_DEV_LOGIN=false` on anything reachable from outside your machine.
- It is force-disabled when `NODE_ENV=production`, but do not rely on that alone.
- Combined with `HOST=0.0.0.0`, everyone on your Wi-Fi can create teacher accounts.
- `GET /health` reports `devLogin`, so the client can show/hide its dev-login button.

## Layout

```
src/
  index.ts        entry point: env -> config -> db -> app -> listen
  app.ts          createApp({db, config, verifyGoogleToken}) -> {httpServer, wss, close()}
  config.ts       env parsing, teacher-email matching
  db.ts           node:sqlite open + PRAGMAs + schema, typed query helpers
  schema.sql      CREATE TABLE IF NOT EXISTS ...
  auth.ts         session issue/lookup/revoke + requireAuth middleware
  access.ts       requireMembership / requireClassTeacher (404 vs 403 policy)
  dto.ts          every wire shape — REST and WebSocket share these builders
  errors.ts       ApiError + the error/404 middleware
  ratelimit.ts    in-memory sliding window
  validate.ts     Zod -> VALIDATION error adapter, route-param narrowing
  google.ts       real OAuth2Client verifier (injected, so tests can fake it)
  ws.ts           WebSocket hub: auth, subscriptions, broadcast, heartbeat
  routes/         auth.ts, classes.ts, messages.ts
test/             node:test suites; each opens a fresh :memory: DB on port 0
```
