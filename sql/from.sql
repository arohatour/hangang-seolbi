-- 홈페이지 견적 요청: 어디서 들어온 손님인지 구분 (2026-12-29) — 링크 끝에 ?from=blog 처럼 붙임
begin;
drop function public.seolbi_request(text,text,text,text,text,text,text[]);
create function public.seolbi_request(p_name text, p_phone text, p_address text, p_work_type text, p_detail text, p_wish text, p_photos text[], p_from text default null)
returns text language plpgsql security definer set search_path to '' as $$
declare ph text := regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g'); h uuid := (select id from public.seolbi_orgs where home);
  src text := case p_from when 'blog' then '네이버 블로그' when 'place' then '네이버 지도' when 'daangn' then '당근' when 'soomgo' then '숨고' when 'card' then '명함' else '홈페이지' end;
begin
  if length(ph) < 9 or length(ph) > 12 then return '연락처를 확인해 주세요'; end if;
  if length(coalesce(p_detail,'')) > 1000 or length(coalesce(p_address,'')) > 200 or length(coalesce(p_name,'')) > 40 or length(coalesce(p_work_type,'')) > 40 or length(coalesce(p_wish,'')) > 40 then return '내용이 너무 길어요'; end if;
  if coalesce(array_length(p_photos,1),0) > 5 or exists (select 1 from unnest(coalesce(p_photos,'{}')) x where x !~ '^req/[0-9a-z-]+\.jpg$') then return '사진을 다시 올려 주세요'; end if;
  -- 홈페이지로 들어온 것은 created_by 가 비어 있음
  if (select count(*) from public.seolbi_jobs where org = h and created_by is null and created_at > now() - interval '10 minutes') >= 5
     or exists (select 1 from public.seolbi_jobs where org = h and phone = ph and created_at > now() - interval '10 minutes') then
    return '이미 접수됐어요. 잠시 후 연락드릴게요';
  end if;
  insert into public.seolbi_jobs(org, status, customer_name, phone, address, work_type, detail, source, memo, photos, is_new, created_by)
  values (h, 'quote', nullif(btrim(p_name),''), ph, nullif(btrim(p_address),''), nullif(btrim(p_work_type),''), nullif(btrim(p_detail),''), src,
          case when nullif(btrim(p_wish),'') is not null then '희망 일정: ' || btrim(p_wish) end, coalesce(p_photos,'{}'), true, null);
  return 'ok';
end $$;
revoke all on function public.seolbi_request(text,text,text,text,text,text,text[],text) from public;
grant execute on function public.seolbi_request(text,text,text,text,text,text,text[],text) to anon, authenticated;
update public.seolbi_settings s set data = jsonb_set(data, '{sources}', (data->'sources') || (select coalesce(jsonb_agg(v), '[]') from unnest(array['당근','명함']) v where not (data->'sources') ? v))
  from public.seolbi_orgs o where o.id = s.org and o.home;
commit;
