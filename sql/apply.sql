-- 기사님 가입 신청 → 승인 · 상호 수정 (2026-12-28)
begin;
create table public.seolbi_applies (user_id uuid primary key references auth.users(id) on delete cascade, name text not null, status text not null default 'pending' check (status in ('pending','declined')), created_at timestamptz not null default now());
-- 화면에서 직접 못 봄 (아래 함수로만)
alter table public.seolbi_applies enable row level security;
revoke all on public.seolbi_applies from anon, authenticated;

-- 내 신청 상태: none(아직) / pending / declined / stopped(멈춤)
create or replace function public.seolbi_apply_me() returns json language sql stable security definer set search_path to '' as $$
  select json_build_object('state', case when exists (select 1 from public.seolbi_members where user_id = auth.uid()) then 'stopped' else coalesce(a.status,'none') end, 'name', a.name)
  from (select 1) x left join public.seolbi_applies a on a.user_id = auth.uid();
$$;
create or replace function public.seolbi_apply(p_name text) returns text language plpgsql security definer set search_path to '' as $$
declare u uuid := auth.uid(); n text := btrim(coalesce(p_name,'')); fresh boolean;
begin
  if u is null then return '먼저 로그인해 주세요'; end if;
  if n = '' or length(n) > 30 then return '상호나 이름을 30자 안으로 넣어 주세요'; end if;
  if exists (select 1 from public.seolbi_members where user_id = u) then return '이미 장부를 쓰고 있는 분이에요'; end if;
  if exists (select 1 from public.seolbi_applies where user_id = u and status = 'declined') then return '신청이 거절됐어요. 한강제일설비에 연락해 주세요'; end if;
  insert into public.seolbi_applies(user_id, name) values (u, n) on conflict (user_id) do update set name = excluded.name returning xmax = 0 into fresh;
  -- 상호만 고친 것은 다시 알리지 않음
  if fresh then insert into public.seolbi_notices(org, title, body) select id, '장부 가입 신청', n || ' · 장부에서 승인해 주세요' from public.seolbi_orgs where home; end if;
  return 'ok';
end $$;
-- 아래는 한강제일설비 대표만
create or replace function public.seolbi_apply_list() returns table(user_id uuid, name text, email text, created_at timestamptz) language sql stable security definer set search_path to '' as $$
  select a.user_id, a.name, u.email::text, a.created_at from public.seolbi_applies a join auth.users u on u.id = a.user_id where private.is_home() and a.status = 'pending' order by a.created_at;
$$;
create or replace function public.seolbi_apply_decline(p_user uuid) returns text language plpgsql security definer set search_path to '' as $$
begin
  if not private.is_home() then return '한강제일설비 대표만 할 수 있어요'; end if;
  update public.seolbi_applies set status = 'declined' where user_id = p_user; return 'ok';
end $$;
create or replace function public.seolbi_org_rename(p_org uuid, p_name text) returns text language plpgsql security definer set search_path to '' as $$
declare old text; n text := btrim(coalesce(p_name,''));
begin
  if not private.is_home() then return '한강제일설비 대표만 할 수 있어요'; end if;
  if n = '' or length(n) > 30 then return '상호나 이름을 30자 안으로 넣어 주세요'; end if;
  select name into old from public.seolbi_orgs where id = p_org and not home for update;
  if old is null then return '업체를 찾을 수 없어요'; end if;
  update public.seolbi_orgs set name = n where id = p_org;
  -- 견적서 상호는 그분이 직접 바꾸지 않았을 때만 같이 고침
  update public.seolbi_settings set data = jsonb_set(data, '{biz,name}', to_jsonb(n)) where org = p_org and data->'biz'->>'name' = old;
  return 'ok';
end $$;
-- 승인(또는 직접 추가)되면 신청은 자동으로 지움
create or replace function private.apply_clear() returns trigger language plpgsql security definer set search_path to '' as $$ begin delete from public.seolbi_applies where user_id = new.user_id; return new; end $$;
revoke all on function private.apply_clear() from public;
create trigger apply_clear after insert on public.seolbi_members for each row execute function private.apply_clear();

do $$ declare f text; begin
  foreach f in array array['seolbi_apply_me()','seolbi_apply(text)','seolbi_apply_list()','seolbi_apply_decline(uuid)','seolbi_org_rename(uuid,text)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon'; execute 'grant execute on function public.' || f || ' to authenticated';
  end loop; end $$;
commit;
