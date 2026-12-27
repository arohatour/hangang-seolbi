-- 각자 장부 + 같이 하기 요청 (2026-12-27)
-- 업체(org)마다 장부가 나뉘고, 요청해서 수락한 현장만 양쪽에 보임. 나중에 합칠 때는 members.org 를 바꾸면 됨.
begin;
create table public.seolbi_orgs (id uuid primary key default gen_random_uuid(), name text not null, home boolean not null default false, active boolean not null default true, created_at timestamptz not null default now());
create unique index on public.seolbi_orgs (home) where home;
insert into public.seolbi_orgs(name, home) values ('한강제일설비', true);

alter table public.seolbi_members add column org uuid references public.seolbi_orgs(id);
update public.seolbi_members set org = (select id from public.seolbi_orgs where home);
alter table public.seolbi_members alter column org set not null;

create or replace function private.my_org() returns uuid language sql stable security definer set search_path to '' as $$
  select m.org from public.seolbi_members m join public.seolbi_orgs o on o.id = m.org and o.active where m.user_id = auth.uid();
$$;
create or replace function private.can_seolbi() returns boolean language sql stable security definer set search_path to '' as $$ select private.my_org() is not null $$;
create or replace function private.is_owner() returns boolean language sql stable security definer set search_path to '' as $$
  select private.my_org() is not null and exists (select 1 from public.seolbi_members where user_id = auth.uid() and role = 'owner');
$$;
create or replace function private.is_home() returns boolean language sql stable security definer set search_path to '' as $$
  select private.is_owner() and exists (select 1 from public.seolbi_orgs where id = private.my_org() and home);
$$;
revoke all on function private.my_org(), private.is_home() from public;
grant execute on function private.my_org(), private.is_home() to authenticated;

-- 현장·설정을 업체별로
alter table public.seolbi_jobs add column org uuid references public.seolbi_orgs(id), add column job_time time;
update public.seolbi_jobs set org = (select id from public.seolbi_orgs where home);
alter table public.seolbi_jobs alter column org set default private.my_org(), alter column org set not null;
create index on public.seolbi_jobs (org, job_date desc);
alter table public.seolbi_settings add column org uuid references public.seolbi_orgs(id);
update public.seolbi_settings set org = (select id from public.seolbi_orgs where home);
alter table public.seolbi_settings alter column org set not null, drop constraint seolbi_settings_pkey;
alter table public.seolbi_settings alter column id drop not null, alter column id drop default, add primary key (org), add unique (id);

drop policy j_owner on public.seolbi_jobs; drop policy j_staff_sel on public.seolbi_jobs; drop policy j_staff_ins on public.seolbi_jobs; drop policy j_staff_upd on public.seolbi_jobs;
create policy j_owner on public.seolbi_jobs for all to authenticated using (org = (select private.my_org()) and (select private.is_owner())) with check (org = (select private.my_org()) and (select private.is_owner()));
create policy j_staff_sel on public.seolbi_jobs for select to authenticated using (org = (select private.my_org()) and status = 'quote');
create policy j_staff_ins on public.seolbi_jobs for insert to authenticated with check (org = (select private.my_org()) and status = 'quote');
create policy j_staff_upd on public.seolbi_jobs for update to authenticated using (org = (select private.my_org()) and status = 'quote') with check (org = (select private.my_org()) and status = 'quote');
drop policy s_sel on public.seolbi_settings; drop policy s_upd on public.seolbi_settings;
create policy s_sel on public.seolbi_settings for select to authenticated using (org = private.my_org());
create policy s_upd on public.seolbi_settings for update to authenticated using (org = private.my_org() and private.is_owner()) with check (org = private.my_org() and private.is_owner());
drop policy m_read on public.seolbi_members;
create policy m_read on public.seolbi_members for select to authenticated using (user_id = auth.uid() or (org = private.my_org() and private.is_owner()));
-- 사진: 내 업체 현장에 붙은 것과 내가 올린 것만 (현장 표의 규칙이 그대로 적용됨)
drop policy o_sel on storage.objects; drop policy o_del on storage.objects;
create policy o_sel on storage.objects for select to authenticated using (bucket_id = 'seolbi' and private.can_seolbi() and (owner_id = auth.uid()::text or exists (select 1 from public.seolbi_jobs j where objects.name = any(j.photos))));
create policy o_del on storage.objects for delete to authenticated using (bucket_id = 'seolbi' and private.is_owner() and (owner_id = auth.uid()::text or exists (select 1 from public.seolbi_jobs j where objects.name = any(j.photos))));

-- 같이 하기 요청
create table public.seolbi_shares (
  id uuid primary key default gen_random_uuid(), job_id uuid references public.seolbi_jobs(id) on delete set null,
  from_org uuid not null references public.seolbi_orgs(id), to_org uuid not null references public.seolbi_orgs(id) check (to_org <> from_org),
  status text not null default 'pending' check (status in ('pending','accepted','declined','cancelled')),
  job_date date not null, job_time time, work_type text, area text not null, pay integer not null default 0 check (pay >= 0), note text,
  prev_date date, prev_time time, moved boolean not null default false, -- 수락한 뒤 날짜가 바뀌어 다시 묻는 중
  done_at timestamptz, unseen uuid, -- 마지막 소식을 아직 안 본 업체
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create unique index on public.seolbi_shares (job_id, to_org) where status in ('pending','accepted');
create index on public.seolbi_shares (to_org); create index on public.seolbi_shares (from_org);
create table public.seolbi_notices (id bigint generated always as identity primary key, org uuid not null references public.seolbi_orgs(id) on delete cascade, title text not null, body text not null, created_at timestamptz not null default now());
-- 세 표는 화면에서 직접 못 봄 (아래 함수로만)
alter table public.seolbi_orgs enable row level security; alter table public.seolbi_shares enable row level security; alter table public.seolbi_notices enable row level security;
revoke all on public.seolbi_orgs, public.seolbi_shares, public.seolbi_notices from anon, authenticated;
grant select on public.seolbi_orgs to service_role; grant select, delete on public.seolbi_notices to service_role;

create or replace function private.share_note(p_org uuid, p_title text, s public.seolbi_shares) returns void language sql security definer set search_path to '' as $$
  insert into public.seolbi_notices(org, title, body) values (p_org, p_title, to_char(s.job_date,'FMMM/FMDD') || coalesce(' ' || to_char(s.job_time,'HH24:MI'),'') || ' · ' || s.area || coalesce(' · ' || s.work_type,''));
$$;
revoke all on function private.share_note(uuid,text,public.seolbi_shares) from public;

create or replace function public.seolbi_me() returns json language sql stable security definer set search_path to '' as $$
  select json_build_object('org', o.id, 'name', o.name, 'home', o.home, 'role', m.role) from public.seolbi_members m join public.seolbi_orgs o on o.id = m.org and o.active where m.user_id = auth.uid();
$$;
create or replace function public.seolbi_partners() returns table(id uuid, name text) language sql stable security definer set search_path to '' as $$
  select o.id, o.name from public.seolbi_orgs o where private.is_owner() and o.active and o.id <> private.my_org() order by o.created_at;
$$;
-- 받은 쪽은 수락한 뒤에만 손님 정보가 보임. 총금액·마진·메모는 언제나 안 보냄
create or replace function public.seolbi_share_list() returns table(id uuid, dir text, job_id uuid, other text, status text, job_date date, job_time time, work_type text, area text, pay integer, note text,
  prev_date date, prev_time time, moved boolean, done_at timestamptz, unseen boolean, customer_name text, phone text, address text, detail text, updated_at timestamptz) language sql stable security definer set search_path to '' as $$
  select s.id, case when s.from_org = me.org then 'out' else 'in' end, case when s.from_org = me.org then s.job_id end, o.name, s.status, s.job_date, s.job_time, s.work_type, s.area, s.pay, s.note,
    s.prev_date, s.prev_time, s.moved, s.done_at, coalesce(s.unseen = me.org, false),
    case when ok.v then j.customer_name end, case when ok.v then j.phone end, case when ok.v then j.address end, case when ok.v then j.detail end, s.updated_at
  from (select private.my_org() org where private.is_owner()) me
  join public.seolbi_shares s on me.org in (s.from_org, s.to_org)
  join public.seolbi_orgs o on o.id = case when s.from_org = me.org then s.to_org else s.from_org end
  left join public.seolbi_jobs j on j.id = s.job_id
  cross join lateral (select s.to_org = me.org and s.status = 'accepted' v) ok
  order by s.job_date, s.job_time nulls last;
$$;
create or replace function public.seolbi_share_send(p_job uuid, p_to uuid, p_area text, p_pay integer, p_note text) returns text language plpgsql security definer set search_path to '' as $$
declare j public.seolbi_jobs; s public.seolbi_shares; me uuid := private.my_org();
begin
  if not private.is_owner() then return '대표만 할 수 있어요'; end if;
  select * into j from public.seolbi_jobs where id = p_job and org = me for update;
  if j.id is null then return '현장을 못 찾았어요'; end if;
  if j.status <> 'booked' then return '예약 상태인 현장만 요청할 수 있어요'; end if;
  if p_to = me or not exists (select 1 from public.seolbi_orgs where id = p_to and active) then return '같이 할 분을 골라 주세요'; end if;
  if coalesce(btrim(p_area),'') = '' or length(p_area) > 40 then return '지역을 40자 안으로 넣어 주세요'; end if;
  if coalesce(p_pay,0) < 0 or length(coalesce(p_note,'')) > 300 then return '내용을 확인해 주세요'; end if;
  if exists (select 1 from public.seolbi_shares where job_id = p_job and to_org = p_to and status in ('pending','accepted')) then return '이미 요청한 분이에요'; end if;
  insert into public.seolbi_shares(job_id, from_org, to_org, job_date, job_time, work_type, area, pay, note)
    values (p_job, me, p_to, j.job_date, j.job_time, j.work_type, btrim(p_area), coalesce(p_pay,0), nullif(btrim(p_note),'')) returning * into s;
  perform private.share_note(p_to, (select name from public.seolbi_orgs where id = me) || ' · 같이 하기 요청', s);
  return 'ok';
end $$;
-- p_date·p_time: 화면에서 본 날짜. 그사이 바뀌었으면 수락되지 않음
create or replace function public.seolbi_share_answer(p_id uuid, p_ok boolean, p_date date, p_time time) returns text language plpgsql security definer set search_path to '' as $$
declare s public.seolbi_shares; me uuid := private.my_org();
begin
  if not private.is_owner() then return '대표만 할 수 있어요'; end if;
  select * into s from public.seolbi_shares where id = p_id and to_org = me and status = 'pending' for update;
  if s.id is null then return '이미 끝났거나 취소된 요청이에요'; end if;
  if p_ok and (s.job_date, s.job_time) is distinct from (p_date, p_time) then return '그사이 날짜나 시간이 바뀌었어요. 다시 확인해 주세요'; end if;
  update public.seolbi_shares set status = case when p_ok then 'accepted' else 'declined' end, moved = false, prev_date = null, prev_time = null, unseen = s.from_org, updated_at = now() where id = p_id;
  perform private.share_note(s.from_org, (select name from public.seolbi_orgs where id = me) || case when p_ok then ' · 수락했어요' else ' · 거절했어요' end, s);
  return 'ok';
end $$;
create or replace function public.seolbi_share_cancel(p_id uuid) returns text language plpgsql security definer set search_path to '' as $$
declare s public.seolbi_shares; me uuid := private.my_org(); other uuid;
begin
  if not private.is_owner() then return '대표만 할 수 있어요'; end if;
  select * into s from public.seolbi_shares where id = p_id and me in (from_org, to_org) and status in ('pending','accepted') for update;
  if s.id is null then return '이미 끝난 요청이에요'; end if;
  if s.done_at is not null then return '이미 작업이 끝난 현장이에요'; end if;
  other := case when me = s.from_org then s.to_org else s.from_org end;
  update public.seolbi_shares set status = 'cancelled', unseen = other, updated_at = now() where id = p_id;
  perform private.share_note(other, (select name from public.seolbi_orgs where id = me) || ' · 같이 하기 취소', s);
  return 'ok';
end $$;
create or replace function public.seolbi_share_done(p_id uuid) returns text language plpgsql security definer set search_path to '' as $$
declare s public.seolbi_shares; me uuid := private.my_org();
begin
  if not private.is_owner() then return '대표만 할 수 있어요'; end if;
  update public.seolbi_shares set done_at = now(), unseen = from_org, updated_at = now() where id = p_id and to_org = me and status = 'accepted' and done_at is null returning * into s;
  if s.id is null then return '이미 끝났거나 취소된 현장이에요'; end if;
  perform private.share_note(s.from_org, (select name from public.seolbi_orgs where id = me) || ' · 작업 끝', s);
  return 'ok';
end $$;
create or replace function public.seolbi_share_seen(p_id uuid) returns text language plpgsql security definer set search_path to '' as $$
begin
  if not private.is_owner() then return '대표만 할 수 있어요'; end if;
  update public.seolbi_shares set unseen = null where id = p_id and unseen = private.my_org(); return 'ok';
end $$;

-- 현장 날짜·시간이 바뀌면 다시 확인, 현장을 취소·삭제하면 요청도 취소
create or replace function private.share_sync() returns trigger language plpgsql security definer set search_path to '' as $$
declare s public.seolbi_shares; r public.seolbi_shares; nm text := (select name from public.seolbi_orgs where id = old.org);
begin
  for s in select * from public.seolbi_shares where job_id = old.id and status in ('pending','accepted') and done_at is null for update loop
    if tg_op = 'DELETE' or (tg_op = 'UPDATE' and new.status = 'cancel') then
      update public.seolbi_shares set status = 'cancelled', unseen = s.to_org, updated_at = now() where id = s.id;
      perform private.share_note(s.to_org, nm || ' · 같이 하기 취소', s);
    elsif new.status = 'done' then
      update public.seolbi_shares set job_date = new.job_date, job_time = new.job_time, work_type = new.work_type where id = s.id;
    elsif (new.job_date, new.job_time) is distinct from (old.job_date, old.job_time) then
      update public.seolbi_shares set job_date = new.job_date, job_time = new.job_time, work_type = new.work_type, status = 'pending', unseen = null, updated_at = now(),
        moved = s.moved or s.status = 'accepted', prev_date = case when s.status = 'accepted' then s.job_date else s.prev_date end, prev_time = case when s.status = 'accepted' then s.job_time else s.prev_time end
        where id = s.id returning * into r;
      perform private.share_note(s.to_org, nm || ' · 날짜가 바뀌었어요', r);
    elsif new.work_type is distinct from old.work_type then
      update public.seolbi_shares set work_type = new.work_type where id = s.id;
    end if;
  end loop;
  if tg_op = 'DELETE' then return old; end if; return new;
end $$;
revoke all on function private.share_sync() from public;
create trigger share_upd after update of job_date, job_time, status, work_type on public.seolbi_jobs for each row execute function private.share_sync();
create trigger share_del before delete on public.seolbi_jobs for each row execute function private.share_sync();

-- 따로 쓰는 기사님 추가·멈추기 (한강제일설비 대표만)
create or replace function public.seolbi_org_list() returns table(id uuid, name text, email text, active boolean) language sql stable security definer set search_path to '' as $$
  select o.id, o.name, (select m.email from public.seolbi_members m where m.org = o.id and m.role = 'owner' limit 1), o.active from public.seolbi_orgs o where private.is_home() and not o.home order by o.created_at;
$$;
create or replace function public.seolbi_org_add(p_email text, p_name text) returns text language plpgsql security definer set search_path to '' as $$
declare u uuid; em text; o uuid;
begin
  if not private.is_home() then return '한강제일설비 대표만 할 수 있어요'; end if;
  if coalesce(btrim(p_name),'') = '' or length(p_name) > 30 then return '상호나 이름을 30자 안으로 넣어 주세요'; end if;
  select id, email into u, em from auth.users where lower(email) = lower(btrim(p_email));
  if u is null then return '그 이메일로 가입한 계정이 없어요. 먼저 장부 화면에서 가입해야 해요'; end if;
  if exists (select 1 from public.seolbi_members where user_id = u) then return '이미 장부를 쓰고 있는 분이에요'; end if;
  insert into public.seolbi_orgs(name) values (btrim(p_name)) returning id into o;
  insert into public.seolbi_members(user_id, email, role, org) values (u, em, 'owner', o);
  insert into public.seolbi_settings(org, data) select o, jsonb_build_object('work_types', data->'work_types', 'sources', (data->'sources') - '홈페이지', 'as_months', 12, 'biz', jsonb_build_object('name', btrim(p_name))) from public.seolbi_settings where id = 1;
  return 'ok';
end $$;
create or replace function public.seolbi_org_active(p_org uuid, p_on boolean) returns text language plpgsql security definer set search_path to '' as $$
begin
  if not private.is_home() then return '한강제일설비 대표만 할 수 있어요'; end if;
  update public.seolbi_orgs set active = p_on where id = p_org and not home;
  if not p_on then update public.seolbi_shares set status = 'cancelled', unseen = case when from_org = p_org then to_org else from_org end, updated_at = now() where p_org in (from_org, to_org) and status in ('pending','accepted') and done_at is null; end if;
  return 'ok';
end $$;

create or replace function public.seolbi_set_member(p_email text, p_add boolean) returns text language plpgsql security definer set search_path to '' as $$
declare u uuid;
begin
  if not private.is_owner() then return '대표만 할 수 있어요'; end if;
  select id into u from auth.users where lower(email) = lower(btrim(p_email));
  if u is null then return '그 이메일로 가입한 계정이 없어요. 먼저 장부 화면에서 가입해야 해요'; end if;
  if p_add then
    if exists (select 1 from public.seolbi_members where user_id = u) then return '이미 장부를 쓰고 있는 분이에요'; end if;
    insert into public.seolbi_members(user_id, email, org) values (u, lower(btrim(p_email)), private.my_org());
  else delete from public.seolbi_members where user_id = u and role <> 'owner' and org = private.my_org(); end if;
  return 'ok';
end $$;
-- 첫 가입자 자동 대표는 이미 끝났으므로 끔 (옛 화면이 불러도 아무 일 없음)
create or replace function public.seolbi_claim_first() returns void language sql set search_path to '' as $$ select $$;

-- 홈페이지 견적 요청은 한강제일설비 장부로만
create or replace function public.seolbi_request(p_name text, p_phone text, p_address text, p_work_type text, p_detail text, p_wish text, p_photos text[])
returns text language plpgsql security definer set search_path to '' as $$
declare ph text := regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g'); h uuid := (select id from public.seolbi_orgs where home);
begin
  if length(ph) < 9 or length(ph) > 12 then return '연락처를 확인해 주세요'; end if;
  if length(coalesce(p_detail,'')) > 1000 or length(coalesce(p_address,'')) > 200 or length(coalesce(p_name,'')) > 40 or length(coalesce(p_work_type,'')) > 40 or length(coalesce(p_wish,'')) > 40 then return '내용이 너무 길어요'; end if;
  if coalesce(array_length(p_photos,1),0) > 5 or exists (select 1 from unnest(coalesce(p_photos,'{}')) x where x !~ '^req/[0-9a-z-]+\.jpg$') then return '사진을 다시 올려 주세요'; end if;
  if (select count(*) from public.seolbi_jobs where org = h and source = '홈페이지' and created_at > now() - interval '10 minutes') >= 5
     or exists (select 1 from public.seolbi_jobs where org = h and phone = ph and created_at > now() - interval '10 minutes') then
    return '이미 접수됐어요. 잠시 후 연락드릴게요';
  end if;
  insert into public.seolbi_jobs(org, status, customer_name, phone, address, work_type, detail, source, memo, photos, is_new, created_by)
  values (h, 'quote', nullif(btrim(p_name),''), ph, nullif(btrim(p_address),''), nullif(btrim(p_work_type),''), nullif(btrim(p_detail),''), '홈페이지',
          case when nullif(btrim(p_wish),'') is not null then '희망 일정: ' || btrim(p_wish) end, coalesce(p_photos,'{}'), true, null);
  return 'ok';
end $$;

do $$ declare f text; begin
  foreach f in array array['seolbi_me()','seolbi_partners()','seolbi_share_list()','seolbi_share_send(uuid,uuid,text,integer,text)','seolbi_share_answer(uuid,boolean,date,time)','seolbi_share_cancel(uuid)','seolbi_share_done(uuid)','seolbi_share_seen(uuid)','seolbi_org_list()','seolbi_org_add(text,text)','seolbi_org_active(uuid,boolean)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon'; execute 'grant execute on function public.' || f || ' to authenticated';
  end loop; end $$;
commit;
