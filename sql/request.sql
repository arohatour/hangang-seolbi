-- 홈페이지 견적 요청 (2026-12-14) — 손님이 랜딩페이지에서 보낸 요청이 장부에 '견적만' 상태로 들어감
alter table public.seolbi_jobs add column if not exists is_new boolean not null default false;

create or replace function public.seolbi_request(p_name text, p_phone text, p_address text, p_work_type text, p_detail text, p_wish text, p_photos text[])
returns text language plpgsql security definer set search_path to '' as $$
declare ph text := regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g');
begin
  if length(ph) < 9 or length(ph) > 12 then return '연락처를 확인해 주세요'; end if;
  if length(coalesce(p_detail,'')) > 1000 or length(coalesce(p_address,'')) > 200 or length(coalesce(p_name,'')) > 40 or length(coalesce(p_work_type,'')) > 40 or length(coalesce(p_wish,'')) > 40 then return '내용이 너무 길어요'; end if;
  if coalesce(array_length(p_photos,1),0) > 5 or exists (select 1 from unnest(coalesce(p_photos,'{}')) x where x !~ '^req/[0-9a-z-]+\.jpg$') then return '사진을 다시 올려 주세요'; end if;
  if (select count(*) from public.seolbi_jobs where source = '홈페이지' and created_at > now() - interval '10 minutes') >= 5
     or exists (select 1 from public.seolbi_jobs where phone = ph and created_at > now() - interval '10 minutes') then
    return '이미 접수됐어요. 잠시 후 연락드릴게요';
  end if;
  insert into public.seolbi_jobs(status, customer_name, phone, address, work_type, detail, source, memo, photos, is_new, created_by)
  values ('quote', nullif(btrim(p_name),''), ph, nullif(btrim(p_address),''), nullif(btrim(p_work_type),''), nullif(btrim(p_detail),''), '홈페이지',
          case when nullif(btrim(p_wish),'') is not null then '희망 일정: ' || btrim(p_wish) end, coalesce(p_photos,'{}'), true, null);
  return 'ok';
end $$;
revoke all on function public.seolbi_request(text,text,text,text,text,text,text[]) from public;
grant execute on function public.seolbi_request(text,text,text,text,text,text,text[]) to anon, authenticated;

-- 손님은 req/ 폴더에 사진 올리기만 가능 (보기·삭제 불가)
create policy o_req_ins on storage.objects for insert to anon with check (bucket_id = 'seolbi' and name ~ '^req/[0-9a-z-]+\.jpg$');

-- 일감 들어온 곳 목록에 '홈페이지' 추가
update public.seolbi_settings set data = jsonb_set(data, '{sources}', (data->'sources') || '["홈페이지"]'::jsonb)
  where id = 1 and not (data->'sources') ? '홈페이지';

-- 무료 요금제 잠들기 방지용 (GitHub Actions가 매일 호출)
create or replace function public.seolbi_ping() returns int language sql stable as $$ select 1 $$;
grant execute on function public.seolbi_ping() to anon;
