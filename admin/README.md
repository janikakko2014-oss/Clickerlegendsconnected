# PUPPE ADMIN — Clicker Legends 3D

A responsive administrator dashboard for the Clicker Legends 3D backend.

## Enable the web dashboard

1. Open the repository on GitHub.
2. Go to Settings → Pages.
3. Under Build and deployment, set Source to GitHub Actions.
4. Merge the feature/complete-game-expansion pull request into main.
5. Open Actions → Deploy PUPPE ADMIN and check that the deployment succeeds.
6. GitHub Pages will show the website URL in the deployment job and in Settings → Pages.

## Sign in

Use an account that already has a server-stored admin or moderator role in Supabase Auth. The page never stores the account password; it keeps the access token in memory only for the open page session.

## Security model

- The browser uses only the Supabase publishable key.
- The admin API validates the Supabase access token and checks the public.admin_roles table on every request.
- Moderator and administrator permissions are different.
- Moderation actions are recorded on the server with an audit entry.
- Server settings and announcements are writable only by a server-verified administrator.
- A moderation sanction is a database record. A real-time game host must consume active sanctions to disconnect or restrict a live session.
- Do not place a service-role key, database password, or other server secret in this folder or in the Android app.

## Current limitations

The dashboard can read and write the backend records covered by the deployed admin-api function. It is not a full multiplayer game host, and it cannot show accurate live CPU, RAM, player counts, or room counts until a server process publishes authenticated heartbeats.