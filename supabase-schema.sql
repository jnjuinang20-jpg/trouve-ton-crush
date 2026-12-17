-- ============================================================================
-- Trouve ton crush — Schéma Supabase (Auth, Profils, Matchs, Messages, Photos)
-- ============================================================================

create extension if not exists pgcrypto;

-- 1. Profils des utilisateurs
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  name text not null check (char_length(trim(name)) between 1 and 30),
  age integer not null check (age between 18 and 99),
  gender text not null check (gender in ('w', 'm')),
  city text not null default '',
  job text not null default '',
  goal text not null default 'Faire connaissance',
  bio text not null default '',
  tags text[] not null default '{}',
  photo_url text,
  is_published boolean not null default true,
  show_online boolean not null default true,
  last_seen timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 2. Swipes (likes, super likes, passes)
create table if not exists public.swipes (
  id uuid primary key default gen_random_uuid(),
  swiper_id uuid not null references public.profiles(id) on delete cascade,
  target_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('like', 'pass', 'super')),
  created_at timestamptz not null default now(),
  constraint swipes_no_self check (swiper_id <> target_id),
  constraint swipes_unique_pair unique (swiper_id, target_id)
);

-- 3. Matchs mutuels
create table if not exists public.matches (
  id uuid primary key default gen_random_uuid(),
  user1_id uuid not null references public.profiles(id) on delete cascade,
  user2_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  constraint matches_ordered check (user1_id < user2_id),
  constraint matches_unique_pair unique (user1_id, user2_id)
);

-- 4. Messages en temps réel
create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  content text not null check (char_length(trim(content)) between 1 and 1000),
  read_at timestamptz,
  created_at timestamptz not null default now()
);

-- Index pour de bonnes performances
create index if not exists idx_profiles_published on public.profiles (is_published, gender);
create index if not exists idx_swipes_swiper on public.swipes (swiper_id);
create index if not exists idx_swipes_target on public.swipes (target_id, kind);
create index if not exists idx_matches_u1 on public.matches (user1_id);
create index if not exists idx_matches_u2 on public.matches (user2_id);
create index if not exists idx_messages_match_created on public.messages (match_id, created_at);
create index if not exists idx_messages_sender on public.messages (sender_id);

-- Mise à jour automatique de updated_at
create or replace function public.touch_updated_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists trg_profiles_updated_at on public.profiles;
create trigger trg_profiles_updated_at
  before update on public.profiles
  for each row execute function public.touch_updated_at();

-- Activation de la sécurité RLS
alter table public.profiles enable row level security;
alter table public.swipes enable row level security;
alter table public.matches enable row level security;
alter table public.messages enable row level security;

-- Règles RLS : profiles
drop policy if exists "profiles_select" on public.profiles;
create policy "profiles_select" on public.profiles
  for select to authenticated
  using (
    id = (select auth.uid())
    or is_published = true
    or exists (
      select 1 from public.matches m
      where (m.user1_id = (select auth.uid()) and m.user2_id = profiles.id)
         or (m.user2_id = (select auth.uid()) and m.user1_id = profiles.id)
    )
  );

drop policy if exists "profiles_insert" on public.profiles;
create policy "profiles_insert" on public.profiles
  for insert to authenticated
  with check (id = (select auth.uid()));

drop policy if exists "profiles_update" on public.profiles;
create policy "profiles_update" on public.profiles
  for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

-- Règles RLS : swipes
drop policy if exists "swipes_select" on public.swipes;
create policy "swipes_select" on public.swipes
  for select to authenticated
  using (swiper_id = (select auth.uid()));

drop policy if exists "swipes_insert" on public.swipes;
create policy "swipes_insert" on public.swipes
  for insert to authenticated
  with check (swiper_id = (select auth.uid()) and target_id <> (select auth.uid()));

drop policy if exists "swipes_update" on public.swipes;
create policy "swipes_update" on public.swipes
  for update to authenticated
  using (swiper_id = (select auth.uid()))
  with check (swiper_id = (select auth.uid()));

drop policy if exists "swipes_delete" on public.swipes;
create policy "swipes_delete" on public.swipes
  for delete to authenticated
  using (swiper_id = (select auth.uid()));

-- Règles RLS : matches
drop policy if exists "matches_select" on public.matches;
create policy "matches_select" on public.matches
  for select to authenticated
  using (user1_id = (select auth.uid()) or user2_id = (select auth.uid()));

-- Règles RLS : messages
drop policy if exists "messages_select" on public.messages;
create policy "messages_select" on public.messages
  for select to authenticated
  using (
    exists (
      select 1 from public.matches m
      where m.id = messages.match_id
        and (m.user1_id = (select auth.uid()) or m.user2_id = (select auth.uid()))
    )
  );

drop policy if exists "messages_insert" on public.messages;
create policy "messages_insert" on public.messages
  for insert to authenticated
  with check (
    sender_id = (select auth.uid())
    and exists (
      select 1 from public.matches m
      where m.id = messages.match_id
        and (m.user1_id = (select auth.uid()) or m.user2_id = (select auth.uid()))
    )
  );

drop policy if exists "messages_update_read" on public.messages;
create policy "messages_update_read" on public.messages
  for update to authenticated
  using (
    sender_id <> (select auth.uid())
    and exists (
      select 1 from public.matches m
      where m.id = messages.match_id
        and (m.user1_id = (select auth.uid()) or m.user2_id = (select auth.uid()))
    )
  )
  with check (
    sender_id <> (select auth.uid())
    and exists (
      select 1 from public.matches m
      where m.id = messages.match_id
        and (m.user1_id = (select auth.uid()) or m.user2_id = (select auth.uid()))
    )
  );

-- Fonction RPC pour swiper et créer un match mutuel en toute sécurité
create or replace function public.swipe_user(p_target_id uuid, p_kind text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_u1 uuid;
  v_u2 uuid;
  v_match_id uuid;
  v_reciprocal boolean := false;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;
  if p_target_id = v_uid then
    raise exception 'Cannot swipe yourself';
  end if;
  if p_kind not in ('like', 'pass', 'super') then
    raise exception 'Invalid swipe kind';
  end if;

  insert into public.swipes (swiper_id, target_id, kind)
  values (v_uid, p_target_id, p_kind)
  on conflict (swiper_id, target_id)
  do update set kind = excluded.kind, created_at = now();

  if p_kind in ('like', 'super') then
    select exists(
      select 1 from public.swipes
      where swiper_id = p_target_id
        and target_id = v_uid
        and kind in ('like', 'super')
    ) into v_reciprocal;

    if v_reciprocal then
      v_u1 := least(v_uid, p_target_id);
      v_u2 := greatest(v_uid, p_target_id);

      insert into public.matches (user1_id, user2_id)
      values (v_u1, v_u2)
      on conflict (user1_id, user2_id) do nothing;

      select id into v_match_id
      from public.matches
      where user1_id = v_u1 and user2_id = v_u2;

      return jsonb_build_object('matched', true, 'match_id', v_match_id);
    end if;
  end if;

  return jsonb_build_object('matched', false, 'match_id', null);
end;
$$;

revoke all on function public.swipe_user(uuid, text) from public, anon;
grant execute on function public.swipe_user(uuid, text) to authenticated;

-- Bucket Storage pour les photos de profil
insert into storage.buckets (id, name, public)
values ('avatars', 'avatars', true)
on conflict (id) do update set public = true;

drop policy if exists "avatars_public_read" on storage.objects;
create policy "avatars_public_read" on storage.objects
  for select to public
  using (bucket_id = 'avatars');

drop policy if exists "avatars_user_insert" on storage.objects;
create policy "avatars_user_insert" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists "avatars_user_update" on storage.objects;
create policy "avatars_user_update" on storage.objects
  for update to authenticated
  using (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists "avatars_user_delete" on storage.objects;
create policy "avatars_user_delete" on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

-- Temps réel sur les messages et les matchs
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'messages'
  ) then
    alter publication supabase_realtime add table public.messages;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'matches'
  ) then
    alter publication supabase_realtime add table public.matches;
  end if;
end $$;
