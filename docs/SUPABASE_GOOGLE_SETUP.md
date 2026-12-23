# Due and Dough – Supabase, Google OAuth & Android Setup Guide

This guide covers all external dashboard settings, SQL migrations, OAuth client IDs, SHA fingerprints, redirect URLs, and build flags required to run **Due and Dough** with live Supabase Auth, PostgreSQL, Storage, and native Google Sign-In.

---

## 1. Required Flutter Dependencies

Already added to `pubspec.yaml`:

- `supabase_flutter: ^2.18.5`
- `google_sign_in: ^7.2.0`
- `image_picker: ^1.2.2`
- `get: ^4.7.2`
- `get_storage: ^2.1.1`

---

## 2. Supabase Project & Database Setup

1. Create a project in [Supabase Dashboard](https://supabase.com/dashboard).
2. In **Project Settings → API**, copy:
   - **Project URL** (`SUPABASE_URL`)
   - **Publishable (anon) key** (`SUPABASE_PUBLISHABLE_KEY`)
   > Never place your `service_role` / `secret` key anywhere in the Flutter codebase.
3. Run all SQL migration files in **SQL Editor** (in exact order) or via Supabase CLI (`supabase db push`):
   - `supabase/migrations/20261222000001_initial_schema.sql`
   - `supabase/migrations/20261222000002_rls_and_storage_policies.sql`
   - `supabase/migrations/20261223000003_authenticated_table_grants.sql`
   - `supabase/migrations/20261223000004_fix_delete_own_account.sql`

These migrations create:
- Tables: `profiles`, `wallets`, `tasks`, `transactions`, `borrowed_money`, `borrowed_repayments`, `money_to_receive`, `money_to_receive_repayments`, `budgets`, `recurring_transactions`, `savings_goals`, `reminders`, and `migration_logs`.
- Trigger `on_auth_user_created` (`public.handle_new_user()`) that safely creates a `profiles` row once (`ON CONFLICT (id) DO UPDATE`) for both Email and Google users.
- Row Level Security (`auth.uid() = user_id`) and authenticated table privileges on every table (`SELECT`, `INSERT`, `UPDATE`, `DELETE`).
- Private Storage bucket `profile-photos` with folder-scoped policies (`(storage.foldername(name))[1] = auth.uid()::text`).

### Deploy the `delete-account` Edge Function

Account deletion uses `supabase/functions/delete-account/index.ts` so user Storage files are deleted via the official Storage API (never direct SQL on `storage.objects`) and the Auth user is deleted server-side via the Admin API:

```powershell
supabase functions deploy delete-account
```

Ensure `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` are configured in your Supabase Edge Function environment/secrets (automatically injected on hosted Supabase projects). Never place `SUPABASE_SERVICE_ROLE_KEY` in Flutter or `config/supabase.local.json`.

---

## 3. Supabase Auth & Redirect URL Configuration

In **Authentication → URL Configuration**:

1. Set **Site URL** (e.g., your web URL or `com.example.todoapp://login-callback`).
2. Add **Redirect URLs**:
   - `com.example.todoapp://login-callback`
3. In **Authentication → Providers → Email**:
   - Enable **Confirm email** so email registration uses the email verification flow.

Android manifest (`android/app/src/main/AndroidManifest.xml`) is already configured with:
```xml
<intent-filter>
    <action android:name="android.intent.action.VIEW"/>
    <category android:name="android.intent.category.DEFAULT"/>
    <category android:name="android.intent.category.BROWSABLE"/>
    <data
        android:scheme="com.example.todoapp"
        android:host="login-callback"/>
</intent-filter>
```

---

## 4. Google Sign-In & OAuth Setup (Android + Supabase)

Native `google_sign_in` v7 uses an Android OAuth client (for SHA verification) plus a **Web Application** OAuth client (`GOOGLE_WEB_CLIENT_ID`) passed as `serverClientId` so Google returns a verifiable `idToken` for Supabase `signInWithIdToken`.

### Step A: Get Android SHA-1 & SHA-256 Fingerprints
Run from `android/`:
```powershell
cd android
.\gradlew signingReport
```
Or for the debug keystore directly:
```powershell
keytool -list -v -keystore "$env:USERPROFILE\.android\debug.keystore" -alias androiddebugkey -storepass android -keypass android
```
Record both **SHA-1** and **SHA-256** for debug and release keystores.

### Step B: Create OAuth 2.0 Client IDs in Google Cloud Console
1. Open [Google Cloud Console → APIs & Services → Credentials](https://console.cloud.google.com/apis/credentials).
2. Configure the **OAuth consent screen** (External/Internal, scopes `email`, `profile`, `openid`).
3. Create **Android** OAuth Client ID:
   - Package name: `com.example.todo_app` (matches `applicationId` in `android/app/build.gradle.kts`)
   - SHA-1 fingerprint from Step A (repeat for release SHA-1 before publishing).
4. Create **Web application** OAuth Client ID:
   - Copy the **Client ID** → pass as `GOOGLE_WEB_CLIENT_ID`.
   - Copy the **Client Secret** → paste **only** into Supabase Dashboard (never in Flutter!).
   - Authorized redirect URI in Google Console: `https://<YOUR_PROJECT_REF>.supabase.co/auth/v1/callback`

### Step C: Enable Google Provider in Supabase
1. Open **Supabase Dashboard → Authentication → Providers → Google**.
2. Toggle **Enable Sign in with Google**.
3. Paste the **Web Client ID** and **Web Client Secret** from Step B.
4. Also add the **Android Client ID** under **Authorized Client IDs** (comma-separated if listing Web + Android + iOS client IDs) so Supabase accepts ID tokens issued for Android.

---

## 5. Running / Building with Environment Variables

### Option A: Local Config File (Recommended for Antigravity, VS Code & CLI)

1. Copy the non-secret template to the gitignored local file:
   ```powershell
   Copy-Item config/supabase.example.json config/supabase.local.json
   ```
2. Fill in your real `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, and `GOOGLE_WEB_CLIENT_ID` in `config/supabase.local.json` (never commit `config/supabase.local.json`).
3. Both `.vscode/launch.json` and `.vscode/settings.json` are preconfigured to pass `--dart-define-from-file=config/supabase.local.json` automatically in Antigravity and VS Code, or run from CLI:
   ```powershell
   flutter run --dart-define-from-file=config/supabase.local.json
   ```

### Option B: Explicit `--dart-define` Flags

Pass credentials at run or build time using `--dart-define`:

```powershell
flutter run -d emulator-5554 `
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co `
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_SUPABASE_PUBLISHABLE_KEY `
  --dart-define=GOOGLE_WEB_CLIENT_ID=YOUR_WEB_CLIENT_ID.apps.googleusercontent.com `
  --dart-define=AUTH_REDIRECT_URL=com.example.todoapp://login-callback
```

For release APK/AAB:
```powershell
flutter build appbundle --release `
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co `
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_SUPABASE_PUBLISHABLE_KEY `
  --dart-define=GOOGLE_WEB_CLIENT_ID=YOUR_WEB_CLIENT_ID.apps.googleusercontent.com
```
