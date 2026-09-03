# Google sign-in checklist (ClubYou)

The code is already wired. The Web client ID is committed in
`lib/config/app_config.dart` and set in `server/.env`, so the **Sign in with
Google** button is live in a default build. What is left is console work that
only you can do, and it reuses the Google Cloud project you made for the email
triage app — **`Email Triage`** (see that repo's `SETUP_GMAIL.md`). Do not make
a new project.

Developer sign-in (the two preset buttons) keeps working the whole time and
needs none of this.

ClubYou asks Google for **identity only** — no Gmail, Drive or Calendar scope.
The app gets the account's ID token, the server verifies it, and the server
decides who you are.

---

## 1. Add the Android OAuth client for ClubYou

The `Email Triage` project has an Android client for *that* package name. Google
matches an app by **package name + SHA-1**, so ClubYou needs its own.

1. <https://console.cloud.google.com/> → project picker → **Email Triage**.
2. **APIs & Services** → **Credentials**.
3. **+ Create credentials** → **OAuth client ID**.
4. Application type: **Android**.
5. Name: `ClubYou debug (Joseph)`
6. Package name: `com.example.clubyou`
7. SHA-1 certificate fingerprint:
   `7C:FF:EB:01:4C:20:83:8F:33:85:B6:44:75:14:E7:DB:BA:8C:3D:64`
8. **Create**.

You never copy the Android client ID anywhere. Creating it is the whole step.

## 2. Check the consent screen and the test users

**APIs & Services** → **OAuth consent screen** (newer consoles call it
**Audience**).

- Publishing status must be **Testing**.
- Under **Test users**, **both** Google accounts you plan to sign in with must
  be listed — the one that will be the teacher and the one that will be the
  student. Add whichever is missing.

An account that is not on that list gets "Access blocked: … has not completed
the Google verification process".

## 3. No API to enable

Sign-in needs no enabled API. The Gmail API you turned on for the other app is
irrelevant here and does not have to be touched.

## 4. The Web client ID is already in place

Both halves already carry the `Email Triage` project's **Web** client ID:

- `lib/config/app_config.dart` → `_kDefaultServerClientId`
- `server/.env` → `GOOGLE_CLIENT_ID`

They must stay **identical**. If you ever move ClubYou to a new Google Cloud
project, create a **Web application** client there and replace the value in
*both* files (and redo step 1 in the new project).

## 5. Put a Google account on the device

`Pixel_10a` is a Google Play image, so it can hold real accounts.

**Settings** → **Passwords & accounts** → **Add account** → **Google** → sign
in. Repeat for the second account, or use one emulator plus your phone, or two
emulators — whatever is easier than switching accounts.

## 6. Name the teacher

`server/.env`:

```
TEACHER_EMAILS=the.teacher.account@gmail.com
```

Comma-separated for more than one. Restart the server — it reads this at
startup and re-evaluates the role on **every** login.

## 7. Run it

1. Start the server (`cd server && npm start`). The banner should say
   `google login configured`.
2. `flutter run` (Android Studio Run works too — no extra run args needed).
3. Tap **Sign in with Google** and pick the account.
4. The class list opens. The teacher account sees **+ Create class**; the
   student account does not.

## 8. Kasen

His machine has a different debug keystore, so the SHA-1 above is not his. He
adds a **second** Android client in the same `Email Triage` project — same
package name, his own fingerprint. Do not edit the one from step 1.

His fingerprint, in PowerShell (no Flutter, no Gradle, no Android Studio run —
just the JDK that ships with Android Studio):

```powershell
& 'C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe' -list -v -keystore "$env:USERPROFILE\.android\debug.keystore" -alias androiddebugkey -storepass android -keypass android
```

Copy the line that starts with `SHA1:` (colons included). The keystore is
created by the first successful Android build, so if the file does not exist
yet, build the app once first.

Then: **Credentials** → **+ Create credentials** → **OAuth client ID** →
**Android** → name `ClubYou debug (Kasen)` → package `com.example.clubyou` →
his SHA-1 → **Create**. He also has to be a test user (step 2).

---

## Troubleshooting

| What you see | What it means | Fix |
| --- | --- | --- |
| `ApiException: 10` / `DEVELOPER_ERROR` | Google cannot match the running app to any Android OAuth client. | Step 1. The package name must be exactly `com.example.clubyou`, the SHA-1 must belong to the keystore that actually signed *this* build, and the client must be in the same project as the Web client ID. |
| `Google returned no ID token — the Web client ID (serverClientId) is missing or wrong` | Google authenticated the user but issued nothing for a backend. | The value in `lib/config/app_config.dart` is not a valid **Web** client ID from this project (an Android client ID will not work here). |
| `The server rejected the Google token — GOOGLE_CLIENT_ID in server/.env must match the app's Web client ID` (401) | The server verified the token against a different audience. | Make `GOOGLE_CLIENT_ID` byte-for-byte equal to the app's value, restart the server. |
| `The server has no GOOGLE_CLIENT_ID set (server/.env)` (503) | The server's env var is empty. | Set it, restart the server. |
| `Access blocked` / "app not verified" | The account is not a test user while the consent screen is in **Testing**. | Step 2. |
| Signed in, but a student instead of a teacher | The email is not matching `TEACHER_EMAILS`. | Matching is case-insensitive and trimmed, but the address must otherwise be exact and comma-separated. Fix `server/.env`, restart the server, sign out and back in. |
| `Google sign-in is off in this build …` | The build was run with `--dart-define=GOOGLE_SERVER_CLIENT_ID=` (empty). | Drop the override; the committed default is the real ID. |
| The Google button does nothing / no account picker | The emulator image has no Google Play services. | Use `Pixel_10a` or another Play image. Developer sign-in works on any image. |
| Signed in fine a week ago, now it asks again | While the consent screen is in **Testing**, Google expires refresh tokens after **7 days**. | Sign in again. It only stops for good if the app goes through verification and is published. |
| `Can't reach the ClubYou server at http://10.0.2.2:8080` | The server is not running, or the device cannot see it. | `10.0.2.2` is the *emulator's* alias for the host. On a physical phone set `HOST=0.0.0.0` in `server/.env` and point `API_BASE_URL` at the PC's LAN IP. |
