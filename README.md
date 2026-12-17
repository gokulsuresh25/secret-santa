# Secret Santa Club — deployable website starter

This is the shared-data version of the Secret Santa task game. It uses Supabase Auth + Postgres with row-level security, and can be hosted as a static site on Vercel.

## What it does

- One common URL for all participants; shared roster and game state.
- Participants create an account with display name, email and password.
- Roster displays names only. Email addresses are not queried or displayed in the app.
- Organizer is assigned explicitly in the database.
- Organizer draws a one-circle assignment (minimum 3), and registration closes automatically.
- Before reveal, each participant can read only the pairing where they are Santa; recipients cannot inspect their Santa's identity.
- A Santa can post one task per giftee per date; posting again that day updates the existing task.
- A giftee can see and mark their incoming tasks done.
- Organizer can reveal all pairings; after reveal, pairings become visible to all signed-in participants.
- Mobile-friendly festive design with light/dark toggle.

## Important limitations

- This starter does **not** send personal task emails or daily email notifications. Supabase Auth can send account confirmation/reset emails using its configured email service.
- The organizer can view account emails in the Supabase project dashboard (Auth > Users), but this app's public roster never exposes them.
- A website owner with Supabase project access is trusted with the database. Do not give project-owner credentials to participants.
- For a real event, enable email confirmation and configure Supabase SMTP/custom SMTP so account emails are delivered reliably.
- This is a starter implementation. Test with dummy accounts before using it for a live event.

## Step 1 — create Supabase project

1. Open https://supabase.com and create a free account.
2. Create a new project. Save the database password somewhere safe.
3. In the project, open **SQL Editor** and run all of `supabase-setup.sql`.
4. Open **Project Settings → API**. Copy the Project URL and the publishable key (or legacy anon public key).

## Step 2 — configure the website

1. Open `index.html` in a text editor.
2. Near the bottom, find:
   - `YOUR_SUPABASE_PROJECT_URL`
   - `YOUR_SUPABASE_PUBLISHABLE_OR_ANON_KEY`
3. Replace them with the Project URL and publishable/anon key from Supabase. Do not use a `service_role` or secret key in the website.

## Step 3 — deploy on Vercel

1. Open https://vercel.com and create a free account.
2. Create a new project and choose **Deploy** / **Upload** (or import a Git repository if you prefer).
3. Upload the configured `index.html` as a static site. If Vercel asks for a framework, choose **Other**; no build command is needed and the output directory is `.`.
4. Vercel will give you a public `https://...vercel.app` URL. Share that same URL with everyone.

## Step 4 — designate the organizer

1. Open the deployed website and create your account first using the email you want to own the game.
2. Confirm your email if Supabase asks you to.
3. Sign in once so your profile is created.
4. In Supabase → SQL Editor, run this statement, replacing the email with your exact signup email:

```sql
update public.game_state
set organizer_id = (select id from auth.users where lower(email) = lower('YOUR-ORGANIZER-EMAIL'))
where id = true;
```

5. Refresh the website. The Organizer controls panel should appear on your account.

## Step 5 — test before inviting everyone

1. Use three or more test email accounts to register.
2. Check that the organizer can draw and registration closes.
3. Sign in as each test participant in a separate browser/private window and verify each sees their own giftee and incoming tasks only.
4. Test a task, the done checkbox, and the reveal.
5. Once tested, reset the game by creating a fresh Supabase project for a fresh event. This starter intentionally does not expose a reset button.

## Privacy/security notes

- The frontend uses only the Supabase public publishable/anon key; database policies enforce access. Never paste the service-role key into `index.html`.
- The database never returns other players' emails to the browser. The organizer can see emails through the Supabase dashboard's Auth user list.
- Pairings are protected by row-level security until reveal. Organizer controls are protected by the organizer ID in the database.
- The SQL setup prevents new account/profile creation after the draw. If you need to remove a participant or redo the draw, do it before drawing or create a new event/project.
