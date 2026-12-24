// 홈페이지 견적 요청이 오면 대표 기기로 알림. 아직 안 알린 요청만 보내므로 누가 여러 번 불러도 중복 알림 없음.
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
  if (jobs.length) {
    const k = await keys(db);
    webpush.setVapidDetails('https://arohatour.github.io/hangang-seolbi/', k.pub, k.priv);
    const { data: own } = await db.from('seolbi_members').select('user_id').eq('role', 'owner');
    const { data: subs } = await db.from('seolbi_push').select('*').in('user_id', (own ?? []).map((o) => o.user_id));
    const body = jobs.length > 1 ? `${jobs.length}건이 들어왔어요` : `${jobs[0].work_type ?? '작업 종류 미선택'} · 장부에서 확인해 주세요`;
    await Promise.all((subs ?? []).map((s) => webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, JSON.stringify({ title: '새 견적 요청', body }))
      .catch(async (e) => { console.error(e.statusCode); if (e.statusCode === 404 || e.statusCode === 410) await db.from('seolbi_push').delete().eq('endpoint', s.endpoint); })));
  }
  return new Response('ok', { headers: cors });
});
