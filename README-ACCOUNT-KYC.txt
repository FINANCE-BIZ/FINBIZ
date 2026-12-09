FIN BIZ Account + CCCD verification

1. Upload all files in this project to the existing FIN-BIZ GitHub repository, preserving folders.
2. Run supabase/account-identity.sql in Supabase SQL Editor.
3. Enable Email sign-in in Supabase Auth and configure redirect/site URLs.
4. Register the administrator and promote its email using the SQL comment at the end of account-identity.sql.
5. Complete privacy.html placeholders before collecting identity images.
6. Test with customer and admin accounts.

Never put administrator passwords or the Supabase service_role key in browser files. CCCD photos are sensitive data and remain in a private bucket.
