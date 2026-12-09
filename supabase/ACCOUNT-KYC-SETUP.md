# FIN BIZ — Account & CCCD verification setup

## What's included
- Shared email/password signup and login on every main page.
- User account profile: username, phone, Zalo and Facebook link.
- CCCD front/back image submission with explicit consent and pending-review status.
- A separate `admin.html` page. Admin can view customer profile fields, private front/back images through short-lived signed URLs, and approve or reject verification.
- Private Supabase Storage bucket `identity-documents`; no public links.
- RLS policies and a server-side RPC for review actions.

## Important security facts
- The browser contains only the Supabase Project URL and public publishable/anon key. These are not service-role secrets.
- Never add a service-role key, database password, OAuth client secret, or admin password to repository code.
- CCCD photos are sensitive identity data. Before enabling uploads, complete and review `privacy.html`: fill in the data controller/contact and the retention/deletion schedule. Do not leave the placeholders in a live site. Only request the ID images if the verification is necessary for the service.
- The bucket is private. Users may read their own metadata and files; admins can read records/files. Admin file preview URLs expire after five minutes.
- The UI is not a substitute for a retention process. Establish a review timeframe and delete identity files when no longer needed.

## Deployment steps
1. Upload/replace the contents of this ZIP in the same GitHub repository. Keep the project root structure; do not upload the wrapper folder as an extra nesting level.
2. Confirm `assets/finbiz-supabase-config.js` points to the intended Supabase project and contains only the public publishable/anon key.
3. In Supabase Dashboard → SQL Editor, run `supabase/account-identity.sql`. The CCCD upload feature is disabled by default at database policy level.
4. In Supabase Authentication → Providers, enable Email. Decide whether email confirmation is required. Configure Site URL and allowed redirect URLs for the GitHub Pages domain.
5. Register the administrator using the website's account dialog. Verify the email if confirmation is enabled.
6. In SQL Editor, replace `YOUR_ADMIN_EMAIL` in the commented admin setup statement with that administrator's actual email and run the UPDATE statement. Do not place a password in SQL or website source.
7. Log out and log back in. The `Trang quản trị` link should now appear in the account dialog. Direct visits to `admin.html` are checked against the database role; RLS and the review RPC enforce server-side authorization.
8. Only after completing all placeholders in `privacy.html` and publishing the notice, enable collection by running: `update public.finbiz_identity_settings set kyc_enabled = true, updated_at = now() where singleton = true;`. Until then, the database rejects CCCD uploads.
9. Test with two ordinary accounts: each should see only its own identity submission and should not be able to fetch another user's files. Test admin access separately.

## Existing FIN BIZ capital portal
- `ket-noi-von.html` retains its existing Google OAuth workflow and existing private `capital-documents` bucket.
- It now uses the shared Supabase client to avoid initializing multiple browser auth clients with the same session storage.
- Email/password users can also open the capital portal once Supabase Email auth is enabled; Google sign-in remains available as before.

## User flow
- Register/login → account panel replaces the signed-out state.
- Save username/phone/Zalo/Facebook link.
- Choose front and back CCCD images (JPEG/PNG, up to 8 MB each) and tick the consent checkbox.
- Submit → row is created with `pending` status.
- Admin opens `admin.html`, views the private images and approves or requests resubmission.
- Customer sees the current verification status in their account panel.

## Admin authorization
The migration deliberately does not hard-code an admin email/password. First register the intended admin account, then promote its profile by running the SQL statement documented at the end of `supabase/account-identity.sql`. Role promotion must be done by the project owner in Supabase SQL Editor.

## Notes / limits
- The client currently accepts JPEG/PNG; bucket rules limit each image to 8 MB.
- Profile and customer list data are governed by Row Level Security. No public storage links are generated.
- Admin currently receives identity records and matching profile details; there is no export-all function.
- If you have no lawful need to retain CCCD images after verification, delete them promptly according to your published retention schedule.
