// 홈페이지 견적 요청·같이 하기 소식을 대표 기기로 알림. 아직 안 알린 요청만 보내므로 누가 여러 번 불러도 중복 알림 없음.
import webpush from 'npm:web-push@3.6.7';
import { createClient } from 'npm:@supabase/supabase-js@2';
const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Methods': 'GET, POST, OPTIONS', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type' };
// 알림 키는 처음 한 번 만들어 DB에 보관
async function keys(db: any) {
  let { data } = await db.from('seolbi_vapid').select('pub,priv').maybeSingle();
  if (!data) {
    const k = webpush.generateVAPIDKeys();
    await db.from('seolbi_vapid').insert({ id: 1, pub: k.publicKey, priv: k.privateKey });
    ({ data } = await db.from('seolbi_vapid').select('pub,priv').single());
  }
  return data;
}
Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  if (req.method === 'GET') return Response.json({ key: (await keys(db)).pub }, { headers: cors });
  const { data: jobs, error } = await db.from('seolbi_jobs').update({ notified_at: new Date().toISOString() })
    .eq('is_new', true).eq('source', '홈페이지').is('notified_at', null).select('work_type');
  if (error) { console.error(error.message); return new Response('error', { status: 500, headers: cors }); }
  // 보낼 알림: 홈페이지 요청은 한강제일설비로, 같이 하기 소식은 상대 업체로 (지우면서 꺼내므로 중복 없음)
  const { data: out, error: e2 } = await db.from('seolbi_notices').delete().gt('id', 0).select('org,title,body');
  if (e2) console.error(e2.message);
  const list = [...(out ?? [])];
  if (jobs.length) {
    const { data: home } = await db.from('seolbi_orgs').select('id').eq('home', true).single();
    list.push({ org: home!.id, title: '새 견적 요청', body: jobs.length > 1 ? `${jobs.length}건이 들어왔어요` : `${jobs[0].work_type ?? '작업 종류 미선택'} · 장부에서 확인해 주세요` });
  }
  if (list.length) {
    const k = await keys(db);
    webpush.setVapidDetails('https://arohatour.github.io/hangang-seolbi/', k.pub, k.priv);
    const { data: own } = await db.from('seolbi_members').select('user_id,org').eq('role', 'owner').in('org', list.map((n) => n.org));
    const { data: subs } = await db.from('seolbi_push').select('*').in('user_id', (own ?? []).map((o) => o.user_id));
    await Promise.all(list.flatMap((n) => (subs ?? []).filter((s) => (own ?? []).some((o) => o.user_id === s.user_id && o.org === n.org)).map((s) =>
      webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, JSON.stringify({ title: n.title, body: n.body }))
        .catch(async (e) => { console.error(e.statusCode); if (e.statusCode === 404 || e.statusCode === 410) await db.from('seolbi_push').delete().eq('endpoint', s.endpoint); }))));
  }
  return new Response('ok', { headers: cors });
});
