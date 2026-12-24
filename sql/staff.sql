-- 직원(member) 권한: '견적만' 상태 등록·수정만. 삭제·매출·설정 변경은 대표(owner)만 (2026-12-24)
drop policy j_all on public.seolbi_jobs;
create policy j_owner on public.seolbi_jobs for all to authenticated using (private.is_owner()) with check (private.is_owner());
create policy j_staff_sel on public.seolbi_jobs for select to authenticated using (private.can_seolbi() and status = 'quote');
create policy j_staff_ins on public.seolbi_jobs for insert to authenticated with check (private.can_seolbi() and status = 'quote');
create policy j_staff_upd on public.seolbi_jobs for update to authenticated using (private.can_seolbi() and status = 'quote') with check (private.can_seolbi() and status = 'quote');
drop policy s_all on public.seolbi_settings;
create policy s_sel on public.seolbi_settings for select to authenticated using (private.can_seolbi());
create policy s_upd on public.seolbi_settings for update to authenticated using (private.is_owner()) with check (private.is_owner());
drop policy m_read on public.seolbi_members;
create policy m_read on public.seolbi_members for select to authenticated using (private.is_owner() or user_id = auth.uid());
-- 사진: 직원은 견적에 붙은 사진과 본인이 올린 사진만 보기, 삭제는 대표만
drop policy o_sel on storage.objects;
create policy o_sel on storage.objects for select to authenticated using (bucket_id = 'seolbi' and (private.is_owner() or (private.can_seolbi() and (owner_id = auth.uid()::text or exists (select 1 from public.seolbi_jobs j where j.status = 'quote' and objects.name = any(j.photos))))));
drop policy o_del on storage.objects;
create policy o_del on storage.objects for delete to authenticated using (bucket_id = 'seolbi' and private.is_owner());

-- 견적 보낸 날 · 새 요청 알림 (2026-12-24)
alter table public.seolbi_jobs add column if not exists sent_at timestamptz, add column if not exists notified_at timestamptz;
create table public.seolbi_push (endpoint text primary key, user_id uuid not null default auth.uid() references auth.users(id) on delete cascade, p256dh text not null, auth text not null, created_at timestamptz not null default now());
alter table public.seolbi_push enable row level security;
revoke all on public.seolbi_push from anon;
grant select, insert, update, delete on public.seolbi_push to authenticated;
grant all on public.seolbi_push to service_role;
create policy p_own on public.seolbi_push for all to authenticated using (user_id = auth.uid() and private.is_owner()) with check (user_id = auth.uid() and private.is_owner());
-- 장부 작업 종류를 홈페이지와 맞춤 (막힘 뚫음은 안 하기로 함)
update public.seolbi_settings set data = jsonb_set(data, '{work_types}', '["신규 배관 설치","노후 배관 교체","수전·세면대·변기 교체","보일러 배관","간단한 누수","정화조 교체","기타"]'::jsonb) where id = 1;
-- 알림 키: 서버 함수만 읽음 (정책 없음 = 화면에서는 못 봄)
create table public.seolbi_vapid (id int primary key default 1 check (id = 1), pub text not null, priv text not null);
alter table public.seolbi_vapid enable row level security;
revoke all on public.seolbi_vapid from anon, authenticated;
grant select, insert on public.seolbi_vapid to service_role;
grant select, update on public.seolbi_jobs to service_role;
grant select on public.seolbi_members to service_role;
