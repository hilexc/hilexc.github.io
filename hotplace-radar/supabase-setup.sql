-- 핫플 레이더 Supabase 백엔드 (우리집 캘린더와 같은 프로젝트에 hr_* 표 추가)
-- Supabase 대시보드 > SQL Editor > New query 에 전체 붙여넣고 Run. 여러 번 실행해도 안전합니다.
-- 잠금 구조: 개인 데이터 표(hr_profile, hr_card_state, hr_region_favorites, hr_routes)는
-- 익명 직접 접근을 차단하고, 어드민 비밀번호로 잠금을 해제해 받은 세션 토큰 RPC로만 읽고 쓴다.
-- 공개 데이터 표(hr_influencers, hr_candidates, hr_cards, hr_popup_meta, hr_kids_meta,
-- hr_collection_jobs)는 기존대로 anon 읽기·쓰기를 유지한다(Space 동기화 호환, 잠금 대상 아님).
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
-- 잠금 해제 세션: 토큰을 아는 사람만 개인 데이터를 읽고 쓴다 (30일 만료)
create table if not exists public.hr_sessions (
  token uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now()+interval '30 days');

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

-- ── 비밀번호 잠금: 잠금 비밀번호 = 어드민 비밀번호(별도 비밀번호 없음) ──
-- hr_unlock은 hr_admin_login과 실패 카운트·5회 실패 5분 잠금을 공유한다.
create or replace function public.hr_unlock(pw text) returns text
language plpgsql security definer set search_path=public as $$
declare r hr_admin_settings%rowtype; t uuid;
begin
  delete from hr_sessions where expires_at<=now();
  select * into r from hr_admin_settings where id=1;
  if r.locked_until is not null and r.locked_until>now() then return null; end if;
  if r.password_hash=crypt(pw,r.password_hash) then
    update hr_admin_settings set failed_attempts=0,locked_until=null where id=1;
    insert into hr_sessions default values returning token into t;
    return t::text;
  end if;
  update hr_admin_settings set failed_attempts=failed_attempts+1,
    locked_until=case when failed_attempts+1>=5 then now()+interval '5 minutes' else locked_until end where id=1;
  return null;
end $$;
create or replace function public.hr_lock_check(token text) returns boolean
language plpgsql security definer set search_path=public as $$
begin
  return exists(select 1 from hr_sessions
    where hr_sessions.token=hr_lock_check.token::uuid and expires_at>now());
exception when invalid_text_representation then return false;
end $$;
create or replace function public.hr_lock_revoke(token text) returns boolean
language plpgsql security definer set search_path=public as $$
begin
  delete from hr_sessions where hr_sessions.token=hr_lock_revoke.token::uuid;
  return found;
exception when invalid_text_representation then return false;
end $$;
-- 개인 데이터 전체 읽기: 토큰이 무효면 null
create or replace function public.hr_personal_get(token text) returns jsonb
language plpgsql security definer set search_path=public as $$
begin
  if not hr_lock_check(token) then return null; end if;
  return jsonb_build_object(
    'profile', (select to_jsonb(p) from hr_profile p where p.id=1),
    'card_state', coalesce((select jsonb_agg(to_jsonb(c) order by c.place_key) from hr_card_state c), '[]'::jsonb),
    'favorites', coalesce((select jsonb_agg(f.region order by f.region) from hr_region_favorites f), '[]'::jsonb),
    'routes', coalesce((select jsonb_agg(to_jsonb(r) order by r.updated_at desc) from hr_routes r), '[]'::jsonb));
end $$;
-- 개인 데이터 쓰기: kind별 payload, updated_at은 서버 now()로 갱신. 토큰이 무효면 false
create or replace function public.hr_personal_put(token text, kind text, payload jsonb) returns boolean
language plpgsql security definer set search_path=public as $$
begin
  if not hr_lock_check(token) then return false; end if;
  if kind='profile' then
    insert into hr_profile(id,onboarded,age_group,marital,child_count,child_ages,home_region,
        interest_regions,interests,collection_window_days,updated_at)
      values(1, coalesce((payload->>'onboarded')::boolean,false), coalesce(payload->>'age_group',''),
        coalesce(payload->>'marital',''), coalesce((payload->>'child_count')::int,0),
        coalesce(payload->>'child_ages',''), coalesce(payload->>'home_region',''),
        coalesce(payload->'interest_regions','[]'::jsonb), coalesce(payload->'interests','[]'::jsonb),
        coalesce((payload->>'collection_window_days')::int,90), now())
      on conflict(id) do update set onboarded=excluded.onboarded, age_group=excluded.age_group,
        marital=excluded.marital, child_count=excluded.child_count, child_ages=excluded.child_ages,
        home_region=excluded.home_region, interest_regions=excluded.interest_regions,
        interests=excluded.interests, collection_window_days=excluded.collection_window_days,
        updated_at=now();
  elsif kind='card_state' then
    insert into hr_card_state(place_key,bookmarked,visited,updated_at)
      values(payload->>'place_key', coalesce((payload->>'bookmarked')::boolean,false),
        coalesce((payload->>'visited')::boolean,false), now())
      on conflict(place_key) do update set bookmarked=excluded.bookmarked,
        visited=excluded.visited, updated_at=now();
  elsif kind='favorite' then
    if coalesce((payload->>'favorite')::boolean,false) then
      insert into hr_region_favorites(region) values(payload->>'region') on conflict(region) do nothing;
    else
      delete from hr_region_favorites where region=payload->>'region';
    end if;
  elsif kind='route_save' then
    insert into hr_routes(id,name,start,pins,updated_at)
      values(payload->>'id', coalesce(payload->>'name',''), coalesce(payload->>'start',''),
        coalesce(payload->'pins','[]'::jsonb), now())
      on conflict(id) do update set name=excluded.name, start=excluded.start,
        pins=excluded.pins, updated_at=now();
  elsif kind='route_delete' then
    delete from hr_routes where id=payload->>'id';
  else
    return false;
  end if;
  return true;
end $$;
grant execute on function public.hr_unlock(text), public.hr_lock_check(text),
  public.hr_lock_revoke(text), public.hr_personal_get(text),
  public.hr_personal_put(text,text,jsonb) to anon,authenticated;

-- RLS: 공개 데이터 표는 웹/Space(publishable 키) 읽기·쓰기 유지.
-- 개인 데이터 표와 어드민·세션 표는 익명 직접 접근 차단(정책 없음 + 권한 회수),
-- 개인 데이터는 잠금 해제 토큰 RPC(hr_personal_get/put)로만 접근한다.
do $$ declare t text;
begin
  foreach t in array array['hr_influencers','hr_candidates','hr_cards','hr_popup_meta','hr_kids_meta',
    'hr_profile','hr_card_state','hr_region_favorites','hr_collection_jobs','hr_routes',
    'hr_admin_settings','hr_sessions'] loop
    execute format('alter table public.%I enable row level security',t);
  end loop;
  foreach t in array array['hr_influencers','hr_candidates','hr_cards','hr_popup_meta','hr_kids_meta',
    'hr_collection_jobs'] loop
    execute format('grant select,insert,update,delete on public.%I to anon,authenticated',t);
    execute format('drop policy if exists %I on public.%I',t||'_all',t);
    execute format('create policy %I on public.%I for all to anon,authenticated using(true) with check(true)',t||'_all',t);
  end loop;
  foreach t in array array['hr_profile','hr_card_state','hr_region_favorites','hr_routes',
    'hr_admin_settings','hr_sessions'] loop
    execute format('drop policy if exists %I on public.%I',t||'_all',t);
    execute format('revoke all on public.%I from anon,authenticated',t);
  end loop;
end $$;
grant all on all tables in schema public to service_role;
grant usage,select on all sequences in schema public to anon,authenticated,service_role;

-- 실시간 동기화: 공개 데이터 표만. 개인 표는 publication에서 제외한다(이전 실행으로
-- 들어가 있으면 뺀다). 이미 들어 있거나 없으면 무시.
do $$ declare t text;
begin
  foreach t in array array['hr_influencers','hr_cards','hr_collection_jobs'] loop
    begin execute format('alter publication supabase_realtime add table public.%I',t);
    exception when duplicate_object then null; end;
  end loop;
  foreach t in array array['hr_profile','hr_card_state','hr_region_favorites','hr_routes','hr_sessions'] loop
    begin execute format('alter publication supabase_realtime drop table public.%I',t);
    exception when undefined_object then null; end;
  end loop;
end $$;
