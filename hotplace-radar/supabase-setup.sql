-- 핫플 레이더 Supabase 백엔드 (우리집 캘린더와 같은 프로젝트에 hr_* 표 추가)
-- Supabase 대시보드 > SQL Editor > New query 에 전체 붙여넣고 Run. 여러 번 실행해도 안전합니다.
create extension if not exists pgcrypto;

create table if not exists public.hr_influencers (
  id bigint primary key, handle text not null unique, name text not null default '',
  specialty text not null default '', region_group text not null default '그 외',
  kind text not null default '일반', followers bigint,
  is_custom boolean not null default false, hidden boolean not null default false,
  last_checked_at timestamptz, added_via text not null default '', added_at timestamptz,
  profile_blob_key text not null default '', replaced_handle text not null default '',
  updated_at timestamptz not null default now());
create table if not exists public.hr_candidates (
  id bigint primary key, handle text not null unique, specialty text not null default '',
  region_group text not null default '그 외', kind text not null default '일반',
  followers bigint, sort_order int not null default 0, updated_at timestamptz not null default now());
create table if not exists public.hr_cards (
  id bigint primary key, place_key text not null, influencer_id bigint not null,
  category text not null, tags jsonb not null default '[]', title text not null,
  summary text not null default '', region text not null, area text not null default '',
  address text not null default '', detail text not null default '',
  source_url text not null default '', thumbnail_blob_key text not null default '',
  is_example boolean not null default false, sponsored boolean not null default false,
  posted_at text not null default '', created_at timestamptz not null default now(),
  updated_at timestamptz not null default now());
create index if not exists hr_cards_place on public.hr_cards(place_key);
create table if not exists public.hr_popup_meta (
  place_key text primary key, start_date text not null default '', end_date text not null default '',
  reservation_required boolean not null default false, updated_at timestamptz not null default now());
create table if not exists public.hr_kids_meta (
  place_key text primary key, has_parking boolean not null default false,
  stroller_ok boolean not null default false, nursing_room boolean not null default false,
  age_range text not null default '', updated_at timestamptz not null default now());
create table if not exists public.hr_profile (
  id int primary key, onboarded boolean not null default false, age_group text not null default '',
  marital text not null default '', child_count int not null default 0, child_ages text not null default '',
  home_region text not null default '', interest_regions jsonb not null default '[]',
  interests jsonb not null default '[]', collection_window_days int not null default 90,
  updated_at timestamptz not null default now());
create table if not exists public.hr_card_state (
  place_key text primary key, bookmarked boolean not null default false,
  visited boolean not null default false, updated_at timestamptz not null default now());
create table if not exists public.hr_region_favorites (
  region text primary key, created_at timestamptz not null default now());
create table if not exists public.hr_collection_jobs (
  id bigint generated always as identity primary key, influencer_id bigint not null,
  handle text not null, status text not null default 'queued', progress int not null default 0,
  message text not null default '', posts_found int not null default 0, cards_added int not null default 0,
  requested_from text not null default 'web', started_at timestamptz not null default now(),
  updated_at timestamptz not null default now(), finished_at timestamptz);
create table if not exists public.hr_routes (
  id text primary key, name text not null default '', start text not null default '',
  pins jsonb not null default '[]', updated_at timestamptz not null default now());
create table if not exists public.hr_admin_settings (
  id int primary key, password_hash text not null, failed_attempts int not null default 0,
  locked_until timestamptz, updated_at timestamptz not null default now());
insert into public.hr_admin_settings(id,password_hash)
  values(1,crypt('1234',gen_salt('bf'))) on conflict(id) do nothing;

-- 어드민 비밀번호 확인/변경은 해시를 노출하지 않는 RPC로만
create or replace function public.hr_admin_login(pw text) returns boolean
language plpgsql security definer set search_path=public as $$
declare r hr_admin_settings%rowtype;
begin
  select * into r from hr_admin_settings where id=1;
  if r.locked_until is not null and r.locked_until>now() then return false; end if;
  if r.password_hash=crypt(pw,r.password_hash) then
    update hr_admin_settings set failed_attempts=0,locked_until=null where id=1; return true;
  end if;
  update hr_admin_settings set failed_attempts=failed_attempts+1,
    locked_until=case when failed_attempts+1>=5 then now()+interval '5 minutes' else locked_until end where id=1;
  return false;
end $$;
create or replace function public.hr_admin_change_password(old_pw text,new_pw text) returns boolean
language plpgsql security definer set search_path=public as $$
begin
  if not hr_admin_login(old_pw) then return false; end if;
  update hr_admin_settings set password_hash=crypt(new_pw,gen_salt('bf')),updated_at=now() where id=1;
  return true;
end $$;
grant execute on function public.hr_admin_login(text), public.hr_admin_change_password(text,text) to anon,authenticated;

-- RLS: 데이터 표는 웹/Space(publishable 키) 읽기·쓰기, 어드민 표는 잠금
do $$ declare t text;
begin
  foreach t in array array['hr_influencers','hr_candidates','hr_cards','hr_popup_meta','hr_kids_meta',
    'hr_profile','hr_card_state','hr_region_favorites','hr_collection_jobs','hr_routes','hr_admin_settings'] loop
    execute format('alter table public.%I enable row level security',t);
  end loop;
  foreach t in array array['hr_influencers','hr_candidates','hr_cards','hr_popup_meta','hr_kids_meta',
    'hr_profile','hr_card_state','hr_region_favorites','hr_collection_jobs','hr_routes'] loop
    execute format('grant select,insert,update,delete on public.%I to anon,authenticated',t);
    execute format('drop policy if exists %I on public.%I',t||'_all',t);
    execute format('create policy %I on public.%I for all to anon,authenticated using(true) with check(true)',t||'_all',t);
  end loop;
end $$;
revoke all on public.hr_admin_settings from anon,authenticated;
grant all on all tables in schema public to service_role;
grant usage,select on all sequences in schema public to anon,authenticated,service_role;

-- 실시간 동기화 (이미 들어 있으면 무시)
do $$ declare t text;
begin
  foreach t in array array['hr_influencers','hr_cards','hr_profile','hr_card_state','hr_region_favorites','hr_collection_jobs','hr_routes'] loop
    begin execute format('alter publication supabase_realtime add table public.%I',t);
    exception when duplicate_object then null; end;
  end loop;
end $$;
