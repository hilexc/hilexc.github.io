-- 핫플 레이더 Supabase 백엔드 (핫플 레이더 전용 프로젝트 hotplace-radar에 hr_* 표 추가)
-- Supabase 대시보드 > SQL Editor > New query 에 전체 붙여넣고 Run. 여러 번 실행해도 안전합니다.
-- 잠금 구조: 개인 데이터 표(hr_profile, hr_card_state, hr_region_favorites, hr_routes)는
-- 익명 직접 접근을 차단하고, 어드민 비밀번호로 잠금을 해제해 받은 세션 토큰 RPC로만 읽고 쓴다.
-- 회원 구조: hr_members + 회원별 개인 표(hr_member_card_state, hr_member_favorites,
-- hr_member_routes)도 익명 직접 접근을 차단하고, 회원 로그인 토큰 RPC로만 읽고 쓴다.
-- 비밀번호는 bcrypt 해시만 저장한다. 기존 어드민 잠금(hr_sessions)과 독립적으로 공존한다.
-- 비밀번호 재설정 메일 발송은 아직 연동되지 않았다: hr_member_request_reset은 요청만
-- 기록하고 email_sent=false를 돌려준다(가짜 성공 표시 금지). 재설정은 메일 링크용
-- hr_member_reset_password(토큰) 또는 어드민이 hr_admin_reset_member_password로 처리한다.
-- 공개 데이터 표(hr_influencers, hr_candidates, hr_cards, hr_popup_meta, hr_kids_meta,
-- hr_collection_jobs)는 기존대로 anon 읽기·쓰기를 유지한다(Space 동기화 호환, 잠금 대상 아님).
create extension if not exists pgcrypto with schema extensions;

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
language plpgsql security definer set search_path=public,extensions as $$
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
language plpgsql security definer set search_path=public,extensions as $$
begin
  if not hr_admin_login(old_pw) then return false; end if;
  update hr_admin_settings set password_hash=crypt(new_pw,gen_salt('bf')),updated_at=now() where id=1;
  return true;
end $$;
grant execute on function public.hr_admin_login(text), public.hr_admin_change_password(text,text) to anon,authenticated;

-- ── 비밀번호 잠금: 잠금 비밀번호 = 어드민 비밀번호(별도 비밀번호 없음) ──
-- hr_unlock은 hr_admin_login과 실패 카운트·5회 실패 5분 잠금을 공유한다.
create or replace function public.hr_unlock(pw text) returns text
language plpgsql security definer set search_path=public,extensions as $$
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
language plpgsql security definer set search_path=public,extensions as $$
begin
  return exists(select 1 from hr_sessions
    where hr_sessions.token=hr_lock_check.token::uuid and expires_at>now());
exception when invalid_text_representation then return false;
end $$;
create or replace function public.hr_lock_revoke(token text) returns boolean
language plpgsql security definer set search_path=public,extensions as $$
begin
  delete from hr_sessions where hr_sessions.token=hr_lock_revoke.token::uuid;
  return found;
exception when invalid_text_representation then return false;
end $$;
-- 개인 데이터 전체 읽기: 토큰이 무효면 null
create or replace function public.hr_personal_get(token text) returns jsonb
language plpgsql security definer set search_path=public,extensions as $$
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
language plpgsql security definer set search_path=public,extensions as $$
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

-- ── 회원 로그인·회원가입 ──
create table if not exists public.hr_members (
  id uuid primary key default gen_random_uuid(),
  username text not null, password_hash text not null,
  name text not null default '', email text not null default '',
  gender text not null default '', marital text not null default '',
  child_count int not null default 0, child_ages text not null default '',
  age_group text not null default '', home_region text not null default '',
  interest_regions jsonb not null default '[]', interests jsonb not null default '[]',
  onboarded boolean not null default true,
  terms_agreed_at timestamptz, privacy_agreed_at timestamptz,
  failed_attempts int not null default 0, locked_until timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create unique index if not exists hr_members_username_lower on public.hr_members(lower(username));
create unique index if not exists hr_members_email_lower on public.hr_members(lower(email)) where email<>'';
create table if not exists public.hr_member_sessions (
  token uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.hr_members(id) on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now()+interval '30 days');
create table if not exists public.hr_member_card_state (
  member_id uuid not null references public.hr_members(id) on delete cascade,
  place_key text not null, bookmarked boolean not null default false,
  visited boolean not null default false, updated_at timestamptz not null default now(),
  primary key(member_id,place_key));
create table if not exists public.hr_member_favorites (
  member_id uuid not null references public.hr_members(id) on delete cascade,
  region text not null, created_at timestamptz not null default now(),
  primary key(member_id,region));
create table if not exists public.hr_member_routes (
  member_id uuid not null references public.hr_members(id) on delete cascade,
  id text not null, name text not null default '', start text not null default '',
  pins jsonb not null default '[]', updated_at timestamptz not null default now(),
  primary key(member_id,id));
create table if not exists public.hr_password_resets (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.hr_members(id) on delete cascade,
  token_hash text not null, created_at timestamptz not null default now(),
  expires_at timestamptz not null default now()+interval '1 hour', used_at timestamptz);

-- 회원 공개 정보(해시 제외) JSON. 내부용이라 anon 실행 권한을 주지 않는다.
create or replace function public.hr_member_json(m public.hr_members) returns jsonb
language sql stable security definer set search_path=public,extensions as $$
  select jsonb_build_object(
    'id',m.id,'username',m.username,'name',m.name,'email',m.email,'gender',m.gender,
    'marital',m.marital,'child_count',m.child_count,'child_ages',m.child_ages,
    'age_group',m.age_group,'home_region',m.home_region,
    'interest_regions',m.interest_regions,'interests',m.interests,
    'onboarded',m.onboarded,'created_at',m.created_at)
$$;
revoke execute on function public.hr_member_json(public.hr_members) from public,anon,authenticated;

create or replace function public.hr_member_check_username(username text) returns boolean
language plpgsql security definer set search_path=public,extensions as $$
begin
  if username is null or username !~ '^[A-Za-z0-9_]{4,20}$' then return false; end if;
  return not exists(select 1 from hr_members where lower(hr_members.username)=lower(hr_member_check_username.username));
end $$;

create or replace function public.hr_member_signup(
  username text, pw text, name text, email text, gender text, marital text,
  child_count int, child_ages text, age_group text, home_region text,
  interest_regions jsonb, interests jsonb, terms_agreed boolean, privacy_agreed boolean)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare m hr_members%rowtype; t uuid;
begin
  if not coalesce(terms_agreed,false) or not coalesce(privacy_agreed,false) then
    return jsonb_build_object('ok',false,'error','terms_required'); end if;
  if username is null or username !~ '^[A-Za-z0-9_]{4,20}$' then
    return jsonb_build_object('ok',false,'error','invalid_username'); end if;
  if pw is null or length(pw)<8 then
    return jsonb_build_object('ok',false,'error','weak_password'); end if;
  if coalesce(trim(name),'')='' then
    return jsonb_build_object('ok',false,'error','invalid_name'); end if;
  if email is null or email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    return jsonb_build_object('ok',false,'error','invalid_email'); end if;
  if exists(select 1 from hr_members where lower(hr_members.username)=lower(hr_member_signup.username)) then
    return jsonb_build_object('ok',false,'error','username_taken'); end if;
  if exists(select 1 from hr_members where lower(hr_members.email)=lower(hr_member_signup.email)) then
    return jsonb_build_object('ok',false,'error','email_taken'); end if;
  insert into hr_members(username,password_hash,name,email,gender,marital,child_count,child_ages,
      age_group,home_region,interest_regions,interests,terms_agreed_at,privacy_agreed_at)
    values(username,crypt(pw,gen_salt('bf')),trim(name),trim(email),coalesce(gender,''),
      coalesce(marital,''),greatest(0,least(9,coalesce(child_count,0))),coalesce(child_ages,''),
      coalesce(age_group,''),coalesce(home_region,''),
      case when jsonb_typeof(interest_regions)='array'
        then (select coalesce(jsonb_agg(v),'[]'::jsonb) from (select v from jsonb_array_elements(interest_regions) v limit 3) s)
        else '[]'::jsonb end,
      case when jsonb_typeof(interests)='array' then interests else '[]'::jsonb end,
      now(),now())
    returning * into m;
  insert into hr_member_sessions(member_id) values(m.id) returning token into t;
  return jsonb_build_object('ok',true,'token',t::text,'member',hr_member_json(m));
exception when unique_violation then
  return jsonb_build_object('ok',false,'error','username_taken');
end $$;

create or replace function public.hr_member_login(username text, pw text) returns jsonb
language plpgsql security definer set search_path=public,extensions as $$
declare m hr_members%rowtype; t uuid;
begin
  delete from hr_member_sessions where expires_at<=now();
  select * into m from hr_members where lower(hr_members.username)=lower(coalesce(hr_member_login.username,''));
  if not found then return jsonb_build_object('ok',false,'error','invalid_credentials'); end if;
  if m.locked_until is not null and m.locked_until>now() then
    return jsonb_build_object('ok',false,'error','locked'); end if;
  if m.password_hash=crypt(coalesce(pw,''),m.password_hash) then
    update hr_members set failed_attempts=0,locked_until=null where id=m.id;
    insert into hr_member_sessions(member_id) values(m.id) returning token into t;
    return jsonb_build_object('ok',true,'token',t::text,'member',hr_member_json(m));
  end if;
  update hr_members set failed_attempts=failed_attempts+1,
    locked_until=case when failed_attempts+1>=5 then now()+interval '5 minutes' else locked_until end
    where id=m.id;
  return jsonb_build_object('ok',false,'error','invalid_credentials');
end $$;

create or replace function public.hr_member_logout(token text) returns boolean
language plpgsql security definer set search_path=public,extensions as $$
begin
  delete from hr_member_sessions where hr_member_sessions.token=hr_member_logout.token::uuid;
  return found;
exception when invalid_text_representation then return false;
end $$;

-- 토큰 -> 회원 id (내부용)
create or replace function public.hr_member_id_of(token text) returns uuid
language plpgsql security definer set search_path=public,extensions as $$
declare mid uuid;
begin
  select member_id into mid from hr_member_sessions
    where hr_member_sessions.token=hr_member_id_of.token::uuid and expires_at>now();
  return mid;
exception when invalid_text_representation then return null;
end $$;
revoke execute on function public.hr_member_id_of(text) from public,anon,authenticated;

-- 내 회원 정보 + 개인 데이터 전체. 토큰이 무효면 null (hr_personal_get과 같은 모양 + member)
create or replace function public.hr_member_me(token text) returns jsonb
language plpgsql security definer set search_path=public,extensions as $$
declare mid uuid; m hr_members%rowtype;
begin
  mid:=hr_member_id_of(token);
  if mid is null then return null; end if;
  select * into m from hr_members where id=mid;
  if not found then return null; end if;
  return jsonb_build_object(
    'member', hr_member_json(m),
    'profile', jsonb_build_object('onboarded',m.onboarded,'age_group',m.age_group,
      'marital',m.marital,'child_count',m.child_count,'child_ages',m.child_ages,
      'home_region',m.home_region,'interest_regions',m.interest_regions,'interests',m.interests),
    'card_state', coalesce((select jsonb_agg(jsonb_build_object('place_key',c.place_key,
        'bookmarked',c.bookmarked,'visited',c.visited) order by c.place_key)
      from hr_member_card_state c where c.member_id=mid),'[]'::jsonb),
    'favorites', coalesce((select jsonb_agg(f.region order by f.region)
      from hr_member_favorites f where f.member_id=mid),'[]'::jsonb),
    'routes', coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'name',r.name,
        'start',r.start,'pins',r.pins) order by r.updated_at desc)
      from hr_member_routes r where r.member_id=mid),'[]'::jsonb));
end $$;

-- 회원 개인 데이터 쓰기: kind/payload는 hr_personal_put과 동일. 토큰이 무효면 false
create or replace function public.hr_member_personal_put(token text, kind text, payload jsonb) returns boolean
language plpgsql security definer set search_path=public,extensions as $$
declare mid uuid;
begin
  mid:=hr_member_id_of(token);
  if mid is null then return false; end if;
  if kind='profile' then
    update hr_members set onboarded=true,
      age_group=coalesce(payload->>'age_group',age_group),
      marital=coalesce(payload->>'marital',marital),
      child_count=coalesce((payload->>'child_count')::int,child_count),
      child_ages=coalesce(payload->>'child_ages',child_ages),
      home_region=coalesce(payload->>'home_region',home_region),
      interest_regions=coalesce(payload->'interest_regions',interest_regions),
      interests=coalesce(payload->'interests',interests), updated_at=now()
      where id=mid;
  elsif kind='card_state' then
    insert into hr_member_card_state(member_id,place_key,bookmarked,visited,updated_at)
      values(mid,payload->>'place_key',coalesce((payload->>'bookmarked')::boolean,false),
        coalesce((payload->>'visited')::boolean,false),now())
      on conflict(member_id,place_key) do update set bookmarked=excluded.bookmarked,
        visited=excluded.visited,updated_at=now();
  elsif kind='favorite' then
    if coalesce((payload->>'favorite')::boolean,false) then
      insert into hr_member_favorites(member_id,region) values(mid,payload->>'region')
        on conflict(member_id,region) do nothing;
    else
      delete from hr_member_favorites where member_id=mid and region=payload->>'region';
    end if;
  elsif kind='route_save' then
    insert into hr_member_routes(member_id,id,name,start,pins,updated_at)
      values(mid,payload->>'id',coalesce(payload->>'name',''),coalesce(payload->>'start',''),
        coalesce(payload->'pins','[]'::jsonb),now())
      on conflict(member_id,id) do update set name=excluded.name,start=excluded.start,
        pins=excluded.pins,updated_at=now();
  elsif kind='route_delete' then
    delete from hr_member_routes where member_id=mid and id=payload->>'id';
  else
    return false;
  end if;
  return true;
end $$;

-- 비밀번호 찾기 요청: 아이디+이메일이 맞으면 재설정 토큰을 기록한다.
-- 메일 발송 연동 전이라 email_sent=false를 정직하게 돌려준다(토큰 원문은 반환하지 않음).
create or replace function public.hr_member_request_reset(username text, email text) returns jsonb
language plpgsql security definer set search_path=public,extensions as $$
declare m hr_members%rowtype; raw text;
begin
  select * into m from hr_members
    where lower(hr_members.username)=lower(coalesce(hr_member_request_reset.username,''))
      and lower(hr_members.email)=lower(coalesce(hr_member_request_reset.email,''));
  if not found then return jsonb_build_object('ok',false,'email_sent',false); end if;
  raw:=encode(gen_random_bytes(24),'hex');
  insert into hr_password_resets(member_id,token_hash)
    values(m.id,encode(digest(raw,'sha256'),'hex'));
  return jsonb_build_object('ok',true,'email_sent',false);
end $$;

-- 메일 링크 토큰으로 재설정(발송 연동 후 사용). 성공 시 기존 세션 전부 만료.
create or replace function public.hr_member_reset_password(reset_token text, new_pw text) returns boolean
language plpgsql security definer set search_path=public,extensions as $$
declare r hr_password_resets%rowtype;
begin
  if new_pw is null or length(new_pw)<8 then return false; end if;
  select * into r from hr_password_resets
    where token_hash=encode(digest(coalesce(reset_token,''),'sha256'),'hex')
      and used_at is null and expires_at>now() order by created_at desc limit 1;
  if not found then return false; end if;
  update hr_members set password_hash=crypt(new_pw,gen_salt('bf')),
    failed_attempts=0,locked_until=null,updated_at=now() where id=r.member_id;
  update hr_password_resets set used_at=now() where id=r.id;
  delete from hr_member_sessions where member_id=r.member_id;
  return true;
end $$;

-- 어드민 회원 목록(Space 어드민·웹 어드민 팝업 공용): 어드민 비밀번호 확인 후에만.
-- 비밀번호 해시는 포함하지 않는다. 실패 시 null.
create or replace function public.hr_admin_list_members(pw text) returns jsonb
language plpgsql security definer set search_path=public,extensions as $$
begin
  if not hr_admin_login(pw) then return null; end if;
  return coalesce((select jsonb_agg(x order by x->>'created_at' desc) from (
    select hr_member_json(m) || jsonb_build_object(
      'bookmark_count',(select count(*) from hr_member_card_state c where c.member_id=m.id and c.bookmarked),
      'visited_count',(select count(*) from hr_member_card_state c where c.member_id=m.id and c.visited),
      'favorite_count',(select count(*) from hr_member_favorites f where f.member_id=m.id),
      'route_count',(select count(*) from hr_member_routes r where r.member_id=m.id),
      'reset_requested_at',(select max(pr.created_at) from hr_password_resets pr
        where pr.member_id=m.id and pr.used_at is null)) as x
    from hr_members m) s),'[]'::jsonb);
end $$;

-- 어드민이 회원 비밀번호를 직접 재설정(메일 발송 연동 전 재설정 경로)
create or replace function public.hr_admin_reset_member_password(pw text, username text, new_pw text) returns boolean
language plpgsql security definer set search_path=public,extensions as $$
declare mid uuid;
begin
  if new_pw is null or length(new_pw)<8 then return false; end if;
  if not hr_admin_login(pw) then return false; end if;
  select id into mid from hr_members
    where lower(hr_members.username)=lower(coalesce(hr_admin_reset_member_password.username,''));
  if mid is null then return false; end if;
  update hr_members set password_hash=crypt(new_pw,gen_salt('bf')),
    failed_attempts=0,locked_until=null,updated_at=now() where id=mid;
  update hr_password_resets set used_at=now() where member_id=mid and used_at is null;
  delete from hr_member_sessions where member_id=mid;
  return true;
end $$;

grant execute on function public.hr_member_check_username(text),
  public.hr_member_signup(text,text,text,text,text,text,int,text,text,text,jsonb,jsonb,boolean,boolean),
  public.hr_member_login(text,text), public.hr_member_logout(text),
  public.hr_member_me(text), public.hr_member_personal_put(text,text,jsonb),
  public.hr_member_request_reset(text,text), public.hr_member_reset_password(text,text),
  public.hr_admin_list_members(text), public.hr_admin_reset_member_password(text,text,text)
  to anon,authenticated;

-- RLS: 공개 데이터 표는 웹/Space(publishable 키) 읽기·쓰기 유지.
-- 개인 데이터 표와 어드민·세션 표는 익명 직접 접근 차단(정책 없음 + 권한 회수),
-- 개인 데이터는 잠금 해제 토큰 RPC(hr_personal_get/put)로만 접근한다.
do $$ declare t text;
begin
  foreach t in array array['hr_influencers','hr_candidates','hr_cards','hr_popup_meta','hr_kids_meta',
    'hr_profile','hr_card_state','hr_region_favorites','hr_collection_jobs','hr_routes',
    'hr_admin_settings','hr_sessions','hr_members','hr_member_sessions','hr_member_card_state',
    'hr_member_favorites','hr_member_routes','hr_password_resets'] loop
    execute format('alter table public.%I enable row level security',t);
  end loop;
  foreach t in array array['hr_influencers','hr_candidates','hr_cards','hr_popup_meta','hr_kids_meta',
    'hr_collection_jobs'] loop
    execute format('grant select,insert,update,delete on public.%I to anon,authenticated',t);
    execute format('drop policy if exists %I on public.%I',t||'_all',t);
    execute format('create policy %I on public.%I for all to anon,authenticated using(true) with check(true)',t||'_all',t);
  end loop;
  foreach t in array array['hr_profile','hr_card_state','hr_region_favorites','hr_routes',
    'hr_admin_settings','hr_sessions','hr_members','hr_member_sessions','hr_member_card_state',
    'hr_member_favorites','hr_member_routes','hr_password_resets'] loop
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
  foreach t in array array['hr_profile','hr_card_state','hr_region_favorites','hr_routes','hr_sessions',
    'hr_members','hr_member_sessions','hr_member_card_state','hr_member_favorites',
    'hr_member_routes','hr_password_resets'] loop
    begin execute format('alter publication supabase_realtime drop table public.%I',t);
    exception when undefined_object then null; end;
  end loop;
end $$;

-- ── 카카오 로그인 (Supabase Auth 카카오 프로바이더) ──
-- 동의항목 = 회원가입 항목과 일치: 프로필 닉네임·이름·카카오계정(이메일)·성별·연령대 필수.
-- 프로필 사진은 수집하지 않으므로 동의항목에서 요청하지 않는다.
-- 결혼 유무·자녀·사는 지역(필수), 관심 지역·관심사(선택)는 가입 완료 단계에서 직접 입력.
-- 카카오 회원은 hr_members에 provider='kakao'로 저장되고 어드민 회원 목록에 함께 보인다.
alter table public.hr_members add column if not exists provider text not null default 'password';
alter table public.hr_members add column if not exists kakao_id text;
alter table public.hr_members add column if not exists supabase_user_id uuid;
alter table public.hr_members add column if not exists nickname text not null default '';
create unique index if not exists hr_members_kakao_id on public.hr_members(kakao_id) where kakao_id is not null;
create unique index if not exists hr_members_supabase_user on public.hr_members(supabase_user_id) where supabase_user_id is not null;

-- hr_member_json에 provider 포함 (기존 함수 교체)
create or replace function public.hr_member_json(m public.hr_members) returns jsonb
language sql stable security definer set search_path=public,extensions as $$
  select jsonb_build_object(
    'id',m.id,'username',m.username,'name',m.name,'email',m.email,'gender',m.gender,
    'marital',m.marital,'child_count',m.child_count,'child_ages',m.child_ages,
    'age_group',m.age_group,'home_region',m.home_region,
    'interest_regions',m.interest_regions,'interests',m.interests,
    'onboarded',m.onboarded,'created_at',m.created_at,'provider',m.provider)
$$;
revoke execute on function public.hr_member_json(public.hr_members) from public,anon,authenticated;

-- 현재 Supabase Auth 사용자의 카카오 identity (내부용)
create or replace function public.hr_kakao_identity() returns jsonb
language plpgsql security definer set search_path=public,extensions as $$
declare uid uuid; ident jsonb; em text;
begin
  uid := auth.uid();
  if uid is null then return null; end if;
  select i.identity_data into ident from auth.identities i
    where i.user_id=uid and i.provider='kakao' limit 1;
  if ident is null then return null; end if;
  select u.email into em from auth.users u where u.id=uid;
  return jsonb_build_object('uid',uid,'kakao_id',ident->>'sub',
    'email',coalesce(em, ident->>'email',''),
    'nickname',coalesce(ident->>'nickname', ident->>'name',''));
end $$;
revoke execute on function public.hr_kakao_identity() from public,anon,authenticated;

-- 카카오 로그인: 이미 가입한 카카오 회원이면 세션 토큰 발급, 아니면 needs_signup
create or replace function public.hr_kakao_login() returns jsonb
language plpgsql security definer set search_path=public,extensions as $$
declare ident jsonb; m hr_members%rowtype; t uuid;
begin
  ident := hr_kakao_identity();
  if ident is null then return jsonb_build_object('ok',false,'error','not_kakao'); end if;
  select * into m from hr_members
    where supabase_user_id=(ident->>'uid')::uuid or kakao_id=ident->>'kakao_id'
    limit 1;
  if not found then
    if coalesce(ident->>'email','')<>'' and exists(
      select 1 from hr_members where lower(email)=lower(ident->>'email')) then
      return jsonb_build_object('ok',false,'error','email_taken');
    end if;
    return jsonb_build_object('ok',false,'needs_signup',true);
  end if;
  update hr_members set supabase_user_id=(ident->>'uid')::uuid,
    nickname=coalesce(nullif(ident->>'nickname',''),nickname), updated_at=now()
    where id=m.id returning * into m;
  insert into hr_member_sessions(member_id) values(m.id) returning token into t;
  return jsonb_build_object('ok',true,'token',t::text,'member',hr_member_json(m));
end $$;

-- 카카오 가입 완료: 필수 맞춤 항목 + 약관·개인정보 동의 후 회원 생성
create or replace function public.hr_kakao_signup(
  name text, email text, gender text, marital text, child_count int, child_ages text,
  age_group text, home_region text, interest_regions jsonb, interests jsonb,
  terms_agreed boolean, privacy_agreed boolean)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare ident jsonb; m hr_members%rowtype; t uuid; uname text;
begin
  ident := hr_kakao_identity();
  if ident is null then return jsonb_build_object('ok',false,'error','not_kakao'); end if;
  if not coalesce(terms_agreed,false) or not coalesce(privacy_agreed,false) then
    return jsonb_build_object('ok',false,'error','terms_required'); end if;
  if coalesce(trim(name),'')='' then
    return jsonb_build_object('ok',false,'error','invalid_name'); end if;
  if email is null or email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    return jsonb_build_object('ok',false,'error','invalid_email'); end if;
  select * into m from hr_members
    where supabase_user_id=(ident->>'uid')::uuid or kakao_id=ident->>'kakao_id' limit 1;
  if found then
    insert into hr_member_sessions(member_id) values(m.id) returning token into t;
    return jsonb_build_object('ok',true,'token',t::text,'member',hr_member_json(m));
  end if;
  if exists(select 1 from hr_members where lower(hr_members.email)=lower(hr_kakao_signup.email)) then
    return jsonb_build_object('ok',false,'error','email_taken'); end if;
  uname := 'kakao_' || substr(md5(ident->>'kakao_id'),1,12);
  insert into hr_members(username,password_hash,name,email,gender,marital,child_count,child_ages,
      age_group,home_region,interest_regions,interests,terms_agreed_at,privacy_agreed_at,
      provider,kakao_id,supabase_user_id,nickname)
    values(uname,crypt(encode(gen_random_bytes(24),'hex'),gen_salt('bf')),
      trim(name),trim(email),coalesce(gender,''),coalesce(marital,''),
      greatest(0,least(9,coalesce(child_count,0))),coalesce(child_ages,''),
      coalesce(age_group,''),coalesce(home_region,''),
      case when jsonb_typeof(interest_regions)='array'
        then (select coalesce(jsonb_agg(v),'[]'::jsonb) from (select v from jsonb_array_elements(interest_regions) v limit 3) s)
        else '[]'::jsonb end,
      case when jsonb_typeof(interests)='array' then interests else '[]'::jsonb end,
      now(),now(),'kakao',ident->>'kakao_id',(ident->>'uid')::uuid,
      coalesce(ident->>'nickname',''))
    returning * into m;
  insert into hr_member_sessions(member_id) values(m.id) returning token into t;
  return jsonb_build_object('ok',true,'token',t::text,'member',hr_member_json(m));
exception when unique_violation then
  return jsonb_build_object('ok',false,'error','email_taken');
end $$;

-- 회원 탈퇴: 개인 데이터는 FK cascade로 함께 삭제
create or replace function public.hr_member_delete(token text) returns boolean
language plpgsql security definer set search_path=public,extensions as $$
declare mid uuid;
begin
  mid := hr_member_id_of(token);
  if mid is null then return false; end if;
  delete from hr_members where id=mid;
  return true;
end $$;

revoke execute on function public.hr_kakao_login(),
  public.hr_kakao_signup(text,text,text,text,int,text,text,text,jsonb,jsonb,boolean,boolean)
  from public,anon;
grant execute on function public.hr_kakao_login(),
  public.hr_kakao_signup(text,text,text,text,int,text,text,text,jsonb,jsonb,boolean,boolean)
  to authenticated;
grant execute on function public.hr_member_delete(text) to anon,authenticated;
