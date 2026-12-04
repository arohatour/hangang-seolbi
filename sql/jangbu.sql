-- 한강제일설비 장부 DB (아로하와 별도 Supabase 프로젝트). 처음 가입·로그인한 사람이 대표(owner).
create schema if not exists private;
create table public.seolbi_members (user_id uuid primary key references auth.users(id) on delete cascade, email text, role text not null default 'member' check (role in ('owner','member')), created_at timestamptz default now());
create or replace function private.can_seolbi() returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.seolbi_members where user_id = auth.uid());
$$;
create or replace function private.is_owner() returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.seolbi_members where user_id = auth.uid() and role = 'owner');
$$;
grant usage on schema private to authenticated;
grant execute on function private.can_seolbi(), private.is_owner() to authenticated;

create or replace function public.seolbi_claim_first() returns void language plpgsql security definer set search_path to '' as $$
begin
  perform pg_advisory_xact_lock(4242);
  if auth.uid() is not null and not exists (select 1 from public.seolbi_members) then
    insert into public.seolbi_members(user_id, email, role) select id, email, 'owner' from auth.users where id = auth.uid();
  end if;
end $$;
revoke all on function public.seolbi_claim_first() from public, anon;
grant execute on function public.seolbi_claim_first() to authenticated;

create table public.seolbi_jobs (
  id uuid primary key default gen_random_uuid(),
  job_date date not null default (now() at time zone 'Asia/Seoul')::date,
  status text not null default 'done' check (status in ('quote','booked','done','cancel')),
  customer_name text, phone text, address text, work_type text, detail text, source text,
  amount integer not null default 0, material_cost integer not null default 0, material_doc boolean not null default false,
  labor_cost integer not null default 0, other_cost integer not null default 0,
  pay_method text, paid_amount integer not null default 0, paid_date date,
  receipt text, as_until date, memo text, photos text[] not null default '{}',
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create index on public.seolbi_jobs (job_date desc);
create table public.seolbi_settings (id int primary key default 1 check (id = 1), data jsonb not null default '{}', updated_at timestamptz default now());
insert into public.seolbi_settings(id, data) values (1, jsonb_build_object(
  'work_types', jsonb_build_array('배관 설치','배관 교체','누수 탐지·수리','막힘 뚫음','수전·세면대 교체','변기 교체','보일러 배관','하수 배관','기타'),
  'sources', jsonb_build_array('숨고','네이버 블로그','네이버 지도','전화 문의','소개','재방문','기타'),
  'as_months', 12));

alter table public.seolbi_members enable row level security;
alter table public.seolbi_jobs enable row level security;
alter table public.seolbi_settings enable row level security;
create policy m_read on public.seolbi_members for select to authenticated using (private.can_seolbi() or user_id = auth.uid());
create policy j_all on public.seolbi_jobs for all to authenticated using (private.can_seolbi()) with check (private.can_seolbi());
create policy s_all on public.seolbi_settings for all to authenticated using (private.can_seolbi()) with check (private.can_seolbi());
revoke all on public.seolbi_jobs, public.seolbi_members, public.seolbi_settings from anon;
grant select, insert, update, delete on public.seolbi_jobs to authenticated;
grant select, update on public.seolbi_settings to authenticated;
grant select on public.seolbi_members to authenticated;

create or replace function public.seolbi_set_member(p_email text, p_add boolean) returns text language plpgsql security definer set search_path to '' as $$
declare u uuid;
begin
  if not private.is_owner() then return '대표만 할 수 있어요'; end if;
  select id into u from auth.users where lower(email) = lower(btrim(p_email));
  if u is null then return '그 이메일로 가입한 계정이 없어요. 먼저 장부 화면에서 가입해야 해요'; end if;
  if p_add then insert into public.seolbi_members(user_id, email) values (u, lower(btrim(p_email))) on conflict do nothing;
  else delete from public.seolbi_members where user_id = u and role <> 'owner'; end if;
  return 'ok';
end $$;
revoke all on function public.seolbi_set_member(text, boolean) from public, anon;
grant execute on function public.seolbi_set_member(text, boolean) to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('seolbi','seolbi', false, 10485760, array['image/jpeg','image/png','image/webp']) on conflict do nothing;
create policy o_sel on storage.objects for select to authenticated using (bucket_id = 'seolbi' and private.can_seolbi());
create policy o_ins on storage.objects for insert to authenticated with check (bucket_id = 'seolbi' and private.can_seolbi());
create policy o_del on storage.objects for delete to authenticated using (bucket_id = 'seolbi' and private.can_seolbi());

-- 견적서 (2026-12-05)
alter table public.seolbi_jobs add column items jsonb not null default '[]'::jsonb, add column vat_separate boolean not null default true, add column quote_note text;
-- 설정에 사업자 정보(biz)·견적 유효기간·기본 안내 문구 추가 (seolbi_settings.data)
