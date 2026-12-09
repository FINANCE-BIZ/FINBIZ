-- FIN BIZ account + CCCD verification migration
-- Run this in Supabase SQL Editor after checking the privacy notice and admin email.

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  username text not null default 'Thành viên' check (char_length(username) between 1 and 80),
  phone text not null default '' check (char_length(phone) <= 30),
  zalo text not null default '' check (char_length(zalo) <= 255),
  facebook_url text not null default '' check (char_length(facebook_url) <= 255),
  role text not null default 'user' check (role in ('user','admin')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists profiles_email_lower_idx on public.profiles (lower(email));
alter table public.profiles enable row level security;
revoke all on public.profiles from anon;
grant select on public.profiles to authenticated;
grant update (username, phone, zalo, facebook_url, updated_at) on public.profiles to authenticated;

create or replace function public.is_finbiz_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.role = 'admin'
  );
$$;
revoke all on function public.is_finbiz_admin() from public, anon;
grant execute on function public.is_finbiz_admin() to authenticated;


-- CCCD collection is disabled by default until the operator completes the privacy notice.
create table if not exists public.finbiz_identity_settings (
  singleton boolean primary key default true check (singleton = true),
  kyc_enabled boolean not null default false,
  updated_at timestamptz not null default now()
);
insert into public.finbiz_identity_settings (singleton, kyc_enabled)
values (true, false)
on conflict (singleton) do nothing;
alter table public.finbiz_identity_settings enable row level security;
revoke all on public.finbiz_identity_settings from public, anon, authenticated;

create or replace function public.finbiz_kyc_is_enabled()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select s.kyc_enabled from public.finbiz_identity_settings s where s.singleton = true), false);
$$;
revoke all on function public.finbiz_kyc_is_enabled() from public, anon;
grant execute on function public.finbiz_kyc_is_enabled() to authenticated;

drop policy if exists "Members read own profile or admins read all" on public.profiles;
create policy "Members read own profile or admins read all"
  on public.profiles for select to authenticated
  using (id = (select auth.uid()) or public.is_finbiz_admin());

drop policy if exists "Members update own contact profile" on public.profiles;
create policy "Members update own contact profile"
  on public.profiles for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

create or replace function public.handle_new_finbiz_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, email, username, phone, zalo, facebook_url)
  values (
    new.id,
    coalesce(new.email, ''),
    coalesce(nullif(new.raw_user_meta_data->>'username',''), split_part(coalesce(new.email,''),'@',1), 'Thành viên'),
    coalesce(new.raw_user_meta_data->>'phone',''),
    coalesce(new.raw_user_meta_data->>'zalo',''),
    coalesce(new.raw_user_meta_data->>'facebook_url','')
  )
  on conflict (id) do update set email = excluded.email, updated_at = now();
  return new;
end;
$$;

drop trigger if exists on_finbiz_auth_user_created on auth.users;
create trigger on_finbiz_auth_user_created
after insert on auth.users
for each row execute procedure public.handle_new_finbiz_user();

-- Backfill users who already existed before this migration.
insert into public.profiles (id, email, username)
select u.id, coalesce(u.email,''), coalesce(nullif(u.raw_user_meta_data->>'username',''), split_part(coalesce(u.email,''),'@',1), 'Thành viên')
from auth.users u
on conflict (id) do nothing;

create table if not exists public.identity_verifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  front_path text not null,
  back_path text not null,
  front_name text not null check (char_length(front_name) between 1 and 180),
  back_name text not null check (char_length(back_name) between 1 and 180),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  consent_at timestamptz not null,
  submitted_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users(id),
  review_note text check (review_note is null or char_length(review_note) <= 500)
);
create index if not exists identity_verifications_user_submitted_idx on public.identity_verifications(user_id, submitted_at desc);
create index if not exists identity_verifications_status_submitted_idx on public.identity_verifications(status, submitted_at desc);
create unique index if not exists identity_one_pending_per_user_idx on public.identity_verifications(user_id) where status = 'pending';

alter table public.identity_verifications enable row level security;
revoke all on public.identity_verifications from anon, authenticated;
grant select, insert on public.identity_verifications to authenticated;

drop policy if exists "Users insert their own pending identity verification" on public.identity_verifications;
create policy "Users insert their own pending identity verification"
  on public.identity_verifications for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and public.finbiz_kyc_is_enabled()
    and status = 'pending'
    and reviewed_at is null
    and reviewed_by is null
    and front_path like (select auth.uid())::text || '/%'
    and back_path like (select auth.uid())::text || '/%'
  );

drop policy if exists "Users and admins read identity verification metadata" on public.identity_verifications;
create policy "Users and admins read identity verification metadata"
  on public.identity_verifications for select to authenticated
  using (user_id = (select auth.uid()) or public.is_finbiz_admin());

-- Private bucket: never make identity documents public.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('identity-documents','identity-documents',false,8388608,array['image/jpeg','image/png'])
on conflict (id) do update set public=false,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;

drop policy if exists "Users upload identity images to own private folder" on storage.objects;
create policy "Users upload identity images to own private folder"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'identity-documents'
    and public.finbiz_kyc_is_enabled()
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists "Owners and admins read private identity images" on storage.objects;
create policy "Owners and admins read private identity images"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'identity-documents'
    and (
      (storage.foldername(name))[1] = (select auth.uid())::text
      or public.is_finbiz_admin()
    )
  );

drop policy if exists "Owners clean up unreferenced identity uploads" on storage.objects;
create policy "Owners clean up unreferenced identity uploads"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'identity-documents'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and not exists (
      select 1 from public.identity_verifications v
      where v.front_path = storage.objects.name or v.back_path = storage.objects.name
    )
  );

create or replace function public.review_identity_verification(
  p_verification_id uuid,
  p_status text,
  p_note text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_finbiz_admin() then
    raise exception 'Only FIN BIZ administrators may review identity verification';
  end if;
  if p_status not in ('approved','rejected') then
    raise exception 'Invalid review status';
  end if;
  update public.identity_verifications
  set status = p_status,
      review_note = nullif(left(coalesce(p_note,''),500),''),
      reviewed_at = now(),
      reviewed_by = (select auth.uid())
  where id = p_verification_id;
  if not found then raise exception 'Identity verification not found'; end if;
end;
$$;
revoke all on function public.review_identity_verification(uuid,text,text) from public, anon;
grant execute on function public.review_identity_verification(uuid,text,text) to authenticated;

-- ADMIN SETUP (run only after the intended administrator has registered once):
-- Replace the email below with the administrator's exact sign-up email, then run:
-- update public.profiles set role = 'admin', updated_at = now() where lower(email) = lower('YOUR_ADMIN_EMAIL');
-- Verify:
-- select email, role from public.profiles where role = 'admin';
-- After completing privacy.html, explicitly enable CCCD intake:
-- update public.finbiz_identity_settings set kyc_enabled = true, updated_at = now() where singleton = true;
