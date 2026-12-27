/* 말로 장부 쓰기 — 말한 문장에서 날짜·손님·주소·작업·돈을 찾아 새 현장 칸을 채움.
   AI·서버를 쓰지 않는 규칙 방식(사용료 0원). 말에 있는 숫자만 넣고, 저장은 사람이 누름. */
(function(root){
const NUM = { 일:1, 이:2, 삼:3, 사:4, 오:5, 육:6, 칠:7, 팔:8, 구:9 };
const han = s => { let t = 0, n = 0; for (const c of s){ if (NUM[c]) n = NUM[c]; else if (c === '십'){ t += (n||1)*10; n = 0; } else if (c === '백'){ t += (n||1)*100; n = 0; } } return t + n; };
const dig = s => +String(s).replace(/,/g,'');
const val = s => /\d/.test(s) ? dig(s) : han(s);
const MONEY = /(?:(?<![\d.,])(\d[\d,]*(?:\.\d+)?)|(?<![가-힣])([일이삼사오육칠팔구십백]{1,6})(?=\s*만\s*(?:[일이삼사오육칠팔구\d]\s*천\s*)?원))\s*만(?:\s*(\d[\d,]*|[일이삼사오육칠팔구])\s*(천)?\s*원|\s*([1-9]|[일이삼사오육칠팔구])\s*천|\s*원)?|(?<![\d.,])(\d[\d,]*)\s*(천)?\s*원|(?<![가-힣])([일이삼사오육칠팔구])\s*천\s*원/g;
const COST = [['material_cost', /자재|부속|재료|부품/], ['labor_cost', /인건비|일당|품값|품삯|조수|보조/], ['other_cost', /기름|주유|주차|톨비|통행료|식대|밥값|경비|폐기물/]];
const REGION = '서울|인천|김포|부천|고양|일산|파주|광명|시흥|안양|의정부|양주|하남|성남|강화|검단|청라|송도|마곡';
const GU = '강서|양천|마포|영등포|구로|금천|은평|서대문|종로|용산|동작|관악|서초|강남|송파|강동|광진|성동|성북|강북|도봉|노원|중랑|동대문|계양|부평|미추홀|연수|남동|덕양|일산동|일산서|만안|동안|서|중|남|동|북';
const NOT_DONG = /^(자동|이동|작동|운동|활동|행동|연동|수동|전동|진동|가동|공동|합동|충동|감동|변동|반자동|전자동)$/;
const PLACE = /^(.*(아파트|빌라|주택|상가|오피스텔|단지|마을|타운|빌딩|맨션|자이|푸르지오|래미안|힐스테이트|롯데캐슬|아이파크|더샵|e편한세상)|\d+-\d+|\d+(동|호|층|번지|단지|길|번길)|[가-힣]{2,}\d*(로|대로)\d*(번?길)?)$/;
const SUR = '김이박최정강조윤장임한오서신권황안송류홍전고문양손배백허남심노유';
const iso = ms => new Date(ms).toISOString().slice(0,10);

function parse(raw, today, set){
  let s = ' ' + String(raw||'').replace(/\s+/g,' ').trim() + ' ';
  const o = {}, ask = [], T0 = Date.parse(today + 'T00:00:00Z'), DAY = 864e5;
  const cut = (re, f) => { let m = null; s = s.replace(re, (...a) => { if (m) return a[0]; m = a; const r = f(a); if (r === false){ m = null; return a[0]; } return ' '; }); return m; };

  /* 연락처 */
  cut(/(01\d)[-\s]?(\d{3,4})[-\s]?(\d{4})(?!\d)|(0\d{1,2})-(\d{3,4})-(\d{4})/, a => { o.phone = a.slice(1,7).filter(Boolean).join('-'); });

  /* 날짜 */
  const mon = T0 - ((new Date(T0).getUTCDay() + 6) % 7) * DAY, W = '월화수목금토일';
  const set1 = ms => { o.job_date = iso(ms); };
  const J = '(?:에|날|은|는)?(?=[\\s,.])';
  cut(new RegExp('(다다음|다음|담|이번|요번|지난|저번)\\s*주\\s*([월화수목금토일])(?:요일)?' + J), a => set1(mon + ({다다음:14,다음:7,담:7,이번:0,요번:0,지난:-7,저번:-7})[a[1]]*DAY + W.indexOf(a[2])*DAY))
  || cut(/(\d{1,2})\s*월\s*(\d{1,2})\s*일(?:에|날)?/, a => { const y = +today.slice(0,4), mk = yy => Date.UTC(yy, a[1]-1, a[2]); if (+a[1] < 1 || +a[1] > 12 || +a[2] < 1 || +a[2] > 31) return false; const c = [mk(y-1), mk(y), mk(y+1)]; set1(c.sort((x,z) => Math.abs(x-T0) - Math.abs(z-T0))[0]); })
  || cut(/(\d{1,2})\s*일\s*(뒤|후|전)에?/, a => set1(T0 + (a[2] === '전' ? -1 : 1) * a[1]*DAY))
  || cut(new RegExp('(그저께|그제|엊그제|어제|오늘|내일|모레|글피)' + J), a => set1(T0 + ({그저께:-2,그제:-2,엊그제:-2,어제:-1,오늘:0,내일:1,모레:2,글피:3})[a[1]]*DAY))
  || cut(new RegExp('([월화수목금토일])요일' + J), a => { const past = /했|갈았|교체함|완료|끝났/.test(s); let d = mon + W.indexOf(a[1])*DAY; if (past ? d > T0 : d < T0) d += past ? -7*DAY : 7*DAY; set1(d); })
  || cut(/(?<![\d월])\s(\d{1,2})일(?:에|날)?\s(?=(?:오전|오후|아침|저녁|\d{1,2}시|방문|예약|작업))/, a => { if (+a[1] < 1 || +a[1] > 31) return false; const n = new Date(T0); let d = Date.UTC(n.getUTCFullYear(), n.getUTCMonth(), a[1]); if (d < T0) d = Date.UTC(n.getUTCFullYear(), n.getUTCMonth()+1, a[1]); set1(d); });

  /* 방문 시간: 오전·오후를 안 말하면 1~6시는 오후로 봄 */
  let time = '';
  cut(/(오전|오후|아침|저녁|낮|밤)?\s*(\d{1,2}|한|두|세|네|다섯|여섯|일곱|여덟|아홉|열|열한|열두)\s*시(?!간|공|설)\s*(반|\d{1,2}\s*분)?(?:에|쯤|정도|까지)*/, a => { time = [a[1], a[2]+'시', a[3]].filter(Boolean).join(' ');
    let h = /\d/.test(a[2]) ? +a[2] : ['','한','두','세','네','다섯','여섯','일곱','여덟','아홉','열','열한','열두'].indexOf(a[2]); const m = a[3] === '반' ? 30 : parseInt(a[3]) || 0;
    if (/오전|아침/.test(a[1]) || a[1] === '밤' && h === 12) h = h === 12 ? 0 : h; else if (h < 12 && (/오후|저녁|밤|낮/.test(a[1]) && !(a[1] === '낮' && h > 9) || !a[1] && h >= 1 && h <= 6)) h += 12;
    if (h < 24 && m < 60) o.job_time = String(h).padStart(2,'0') + ':' + String(m).padStart(2,'0'); });

  /* 돈 */
  const mm = [...s.matchAll(MONEY)].map(m => {
    const man = m[1] || m[2]; let v;
    if (man){ v = Math.round(val(man)*10000); if (m[3]) v += val(m[3]) * (m[4] ? 1000 : 1); if (m[5]) v += val(m[5])*1000; }
    else v = m[6] ? dig(m[6]) * (m[7] ? 1000 : 1) : val(m[8])*1000;
    return { v, i:m.index, e:m.index + m[0].length };
  });
  const NOPAY = /못\s*받|안\s*받|아직|나중에|미수|외상|받기로|받을/, PAID = /(?:받았|받음|받고|입금\s*(?:했|됐|받|완료|됨)|수금\s*(?:했|완료)|완납)/;
  let partial = false, disc = false;
  mm.forEach((x, k) => {
    const before = s.slice(k ? mm[k-1].e : 0, x.i), nx = mm[k+1] ? mm[k+1].i : s.length, after = s.slice(x.e, nx);
    let key = '', at = -1;
    COST.forEach(([c, re]) => { const g = [...before.matchAll(new RegExp(re.source,'g'))].pop(); if (g && g.index > at && !/작업비|총|합계/.test(before.slice(g.index))) { at = g.index; key = c; } });
    if (key && k && x.i - (mm[k-1].e + at) > 16) key = '';
    if (!key && !/^[^,.]{0,14}$/.test(mm[k+1] ? after : 'x'.repeat(20))) COST.forEach(([c, re]) => { if (!key && new RegExp('^\\s*(?:은|는|이|어치|짜리)?\\s*(?:' + re.source + ')').test(after)) key = c; });
    if (!key && /^(?:은|을|이|정도)?\s*(?:을|만)?\s*(?:깎|할인|빼|서비스)/.test(after)){ ask.push(`${x.v.toLocaleString('ko-KR')}원 할인 (받을 금액·받은 돈에 반영 안 됨)`); disc = true; return; }
    if (key){ o[key] = (o[key]||0) + x.v; return; }
    if (/계약금|선금|착수금/.test(before.slice(-8)) || (o.amount && /^\s*(?:은|만|을|는)?\s*(?:먼저|일단|우선)?\s*(?:받았|받고|입금)/.test(after))){ if (!NOPAY.test(after.slice(0,8))) { o.paid_amount = (o.paid_amount||0) + x.v; partial = true; } return; }
    if (!o.amount) o.amount = x.v; else if (o.amount !== x.v) ask.push(`${x.v.toLocaleString('ko-KR')}원`);
  });
  const noPhone = s.replace(/(전화|연락|문의|의뢰|예약|견적|소개)\s*(?:을|를)?\s*받\S*/g,' ');
  const paidAll = PAID.test(noPhone) && !NOPAY.test(noPhone);

  /* 상태 */
  const fut = o.job_date && o.job_date > today, dw = /했어|했음|했습|완료|끝났|끝냄|갈았|갈아\s*줬|해\s*줬|교체함|설치함/.test(s);
  o.status = /견적/.test(s) && !dw && !paidAll ? 'quote' : fut || (/예약|예정|하기로|가기로|잡혔|잡았/.test(s) && !dw) ? 'booked' : 'done';
  if (o.status === 'done' && paidAll && !partial && !disc && o.amount) o.paid_amount = o.amount;
  if (o.paid_amount) o.paid_date = o.status === 'done' && o.job_date ? o.job_date : today;

  /* 받는 방법 · 증빙 */
  if (/(자재|부속|재료)[^,.]{0,18}(카드|세금계산서)/.test(s)) o.material_doc = true;
  const p = s.replace(/(자재|부속|재료)[^,.]{0,18}(카드|세금계산서)(?:로|으로)?/g,' ');
  if (/현금\s*영수증/.test(p)) o.receipt = '현금영수증'; else if (/세금\s*계산서/.test(p)) o.receipt = '세금계산서'; else if (/카드/.test(p)) o.receipt = '카드 결제';
  if (/카드/.test(p)) o.pay_method = '카드'; else if (/현금(?!\s*영수증)/.test(p)) o.pay_method = '현금'; else if (/계좌|이체|통장|입금/.test(p)) o.pay_method = '계좌이체';

  /* 작업 종류 · 들어온 곳 (설정에 있는 이름 중에서만) */
  const wt = (...k) => (set.work_types||[]).find(t => k.every(x => t.includes(x)));
  o.work_type = /보일러|난방/.test(s) ? wt('보일러') : /정화조/.test(s) ? wt('정화조') : /누수|물이?\s*(새|샌)/.test(s) ? wt('누수') : /수전|세면대|변기|수도꼭지|샤워기/.test(s) ? wt('수전') : /배관|하수관|수도관/.test(s) ? (/교체|갈|바꾸|바꿨|노후/.test(s) ? wt('배관','교체') : wt('배관','설치')) : undefined;
  const sr = k => (set.sources||[]).find(t => t.includes(k));
  o.source = /숨고/.test(s) ? sr('숨고') : /블로그/.test(s) ? sr('블로그') : /네이버\s*(지도|플레이스)|플레이스/.test(s) ? sr('지도') : /홈페이지/.test(s) ? sr('홈페이지') : /소개/.test(s) ? sr('소개') : /단골|재방문/.test(s) ? sr('재방문') : /전화\s*(로|문의|왔|받)/.test(s) ? sr('전화') : undefined;

  /* 주소: 지역 이름 뒤로 이어지는 아파트·동·호까지 */
  const w = s.trim().split(' '), bare = x => x.replace(/[,.]$/,'').replace(/(에서|에|으로|이고|인데)$/,'');
  const isR = x => new RegExp(`^(${REGION})(시|구)?$|^(${GU})구$|^[가-힣]{2,4}(군|읍)$|^(대곶|월곶|하성)면$`).test(x) || (/^[가-힣]{1,4}\d?동$/.test(x) && !NOT_DONG.test(x)) || /^[가-힣]{2,3}신도시$/.test(x);
  let a0 = w.findIndex(x => isR(bare(x))); let a1 = a0;
  if (a0 < 0) a0 = a1 = w.findIndex(x => /^[가-힣]+\d*(아파트|빌라|오피스텔)$/.test(bare(x)) && bare(x).length > 4);
  if (a0 >= 0){ while (a1+1 < w.length && !/[,.]$/.test(w[a1]) && (isR(bare(w[a1+1])) || PLACE.test(bare(w[a1+1])) || /^[가-힣]{2,3}리$/.test(bare(w[a1+1])) && /[읍면]$/.test(bare(w[a1])))) a1++;
    o.address = w.slice(a0, a1+1).map(bare).join(' '); }
  const rest = w.map((x,i) => a0 >= 0 && i >= a0 && i <= a1 ? '\u0001' : x);
  let r = rest.join(' ');

  /* 손님 */
  const nm = r.match(/(?:^|[\s\u0001])([가-힣]{0,4}?)\s?(사장님?|사모님|고객님?|손님|소장님?|아주머니|아저씨|할머니|할아버지)(?=[\s,.은는이가네집댁께한]|$)/) , nm2 = r.match(/(?:^|[\s\u0001])([가-힣]{2,4})(님|씨)(?=[\s,.은는이가네집댁]|$)/);
  if (nm2 && !/사장|사모|고객|소장|기사/.test(nm2[1])) { o.customer_name = nm2[1]; r = r.replace(nm2[1]+nm2[2], ' '); }
  else if (nm && nm[1]) { const plain = /^(고객|손님)/.test(nm[2]) && nm[1].length > 1; o.customer_name = plain ? nm[1] : nm[1] + (nm[1].length > 1 ? ' ' : '') + nm[2]; r = r.replace(nm[0], ' '); }
  else { const g = r.match(new RegExp(`(?:^|\\u0001 )([${SUR}][가-힣]{2})(?= )`)); if (g && !/[집방관배실교번금주시전체님]|하[고는]/.test(g[1].slice(1)) && !/^(전부|이번|오전|오후|정화|배수|수전|고장|문의|안방|한번|신규)/.test(g[1])){ o.customer_name = g[1]; r = r.replace(g[1],' '); } }

  /* 작업 내용: 돈·수금·예약 같은 말을 뺀 나머지 */
  const d = r.replace(MONEY,'\u0002').replace(/(계약금|선금|잔금|돈|전액|현금|카드|계좌이체|이체)?(으로|로|은|는|을|도)?\s*(다|전부|전액|아직|못|안|먼저)?\s*(다|못|안)?\s*(받(았\S*|음|고|기로\S*)|입금(됐\S*|했\S*|됨|완료))/g,'\u0002').split(/[,.]|\u0002(?:에|으로|이고|은|는|을)?/).map(x => x.replace(/\u0001/g,' ')
      .replace(/(^|\s)(은|는|이|가|네|집|댁|에|께서|한테|에서|님|씨)(?=\s|$)/g,'$1').replace(/^[은는이가네집댁]\s/,'')
      .replace(/(숨고|네이버|블로그|플레이스|홈페이지|소개|전화|연락)\S*/g,' ').replace(/(^|\s)온(?=\s)/g,' ').replace(/(총|합계|전부\s*해서|금액|작업비)(은|는|이)?(?=\s|$)/g,' ')
      .replace(/(견적|예약|방문)\S*(\s*(보러|보내|잡\S*|가기로|왔\S*|받\S*|했\S*|가야\S*|해야\S*))*/g,' ').replace(/하기로\s*(했\S*|함)?|할\s*예정\S*/g,' ').replace(/\s+/g,' ').trim())
    .filter(x => /[가-힣]{2}/.test(x) && !/받|입금|현금|카드|계좌|이체|영수증|계산서|자재|부속|재료|인건비|일당|기름|주유|주차|경비|수금|미수|외상|깎|할인|계약금|선금/.test(x) && !/^(들었\S*|들어\S*|썼\S*|줬\S*|나왔\S*|했\S*|중에?|그리고|이랑|하고|정도)$/.test(x))
    .map(x => x.replace(/\s*(했어|했어요|했음|했습니다|해줬어|해 줬어|함|하고|이요|이야|요)$/,'')).filter(Boolean);
  if (d.length) o.detail = d.join(', ');
  o.memo = (time && !o.job_time ? `시간: ${time}\n` : '') + `말한 내용: ${String(raw).trim()}`;
  if (o.status !== 'quote' && !o.amount) ask.unshift('금액');
  if (!o.customer_name) ask.push('손님 이름');
  Object.keys(o).forEach(k => o[k] === undefined && delete o[k]);
  return { o, ask, time, paidAll };
}

/* 이미 있는 현장 고치기: 말한 것만 바꾸고 나머지는 그대로 둠. 말한 문장은 메모 끝에 남김 */
function upd(raw, today, set, job){
  const sched = /바꿔|바꾸|바꿨|변경|옮겨|옮기|옮겼|미뤄|미루|미뤘|당겨|당기|당겼|연기|예약|잡았|잡혔|잡아/.test(raw);
  const t = String(raw).replace(/(내일|모레|글피|오늘|요일)(?:으로|로)(?=\s|$)/g,'$1 ').replace(/(\d{1,2}일)(?:으로|로|에)?(?=\s|$)/g, sched ? '$1 방문' : '$1');
  const { o, ask:a0, paidAll } = parse(t, today, set), u = {}, ask = a0.filter(x => /원/.test(x) && x !== '금액');
  if (sched){ if (o.job_date) u.job_date = o.job_date; if (o.job_time) u.job_time = o.job_time; }
  ['material_cost','labor_cost','other_cost'].forEach(k => { if (o[k]) u[k] = o[k] + (/추가|더\s*(들|썼|샀|나)/.test(raw) ? job[k]||0 : 0); });
  /* 받은 돈: 전에 받은 것이 있고 합쳐도 총액을 안 넘으면 더함 (계약금 → 잔금) */
  const had = job.paid_amount||0, pay = v => { u.paid_amount = had && had + v <= (job.amount||0) ? had + v : v; };
  if (o.amount){
    if (paidAll && job.amount && !/총|받을\s*금액|견적|금액/.test(raw)) pay(o.amount);
    else { u.amount = o.amount; if (o.paid_amount) u.paid_amount = o.paid_amount; }
  } else if (o.paid_amount) pay(o.paid_amount);
  else if (paidAll){ if (job.amount) u.paid_amount = job.amount; else ask.push('받은 금액'); }
  if (u.paid_amount) u.paid_date = o.job_date && !sched && o.job_date <= today ? o.job_date : today;
  if (o.material_doc) u.material_doc = true;
  if (o.receipt) u.receipt = o.receipt;
  if (o.pay_method && (u.paid_amount || o.receipt)) u.pay_method = o.pay_method;
  const w = String(raw).replace(/(입금|수금|예약|연락|전화|변경|결제|약속|주문|견적)\S*\s*(했|완료)\S*/g,' ');
  if (/취소(?!\s*(안|아니))/.test(raw)) u.status = 'cancel';
  else if (/완료|끝났|끝냈|끝냄|마쳤|갈았|고쳤|(교체|설치|수리|작업|공사)\S{0,2}\s*(다\s*)?(했|함)/.test(w)) u.status = 'done';
  else if (/예약|잡았|잡혔|잡아/.test(raw)) u.status = 'booked';
  if (u.status === job.status) delete u.status;
  if (u.status === 'done' && (u.job_date || job.job_date) > today) ask.push('작업 날짜 (아직 안 온 날짜예요)');
  if (u.paid_amount && !u.status && job.status === 'booked' && job.job_date <= today) ask.push("작업도 끝났으면 아래에서 '완료'를 눌러 주세요");
  if (o.phone) u.phone = o.phone;
  if (o.address && (!job.address || /주소/.test(raw))) u.address = o.address;
  ['customer_name','work_type','source'].forEach(k => { if (o[k] && !job[k]) u[k] = o[k]; });
  if (!Object.keys(u).length) ask.push('바꿀 내용을 못 알아들어서 메모에만 적었어요');
  u.memo = (job.memo ? job.memo + '\n' : '') + `${+today.slice(5,7)}/${+today.slice(8)} 말한 내용: ${String(raw).trim()}`;
  return { o:u, ask };
}

/* 말한 문장에 맞는 현장 찾기: 손님 이름·연락처·동네·날짜 */
function find(raw, today, set, jobs){
  const ns = String(raw).replace(/\s/g,''), { o } = parse(raw, today, set), num = ns.replace(/-/g,'');
  return jobs.filter(j => j.status !== 'cancel').map(j => {
    let p = 0; const n = (j.customer_name||'').replace(/\s/g,'').replace(/님$/,'');
    if (n.length > 1 && ns.includes(n)) p += 5;
    const ph = (j.phone||'').replace(/\D/g,''); if (ph.length > 8 && (num.includes(ph) || new RegExp('(^|\\D)' + ph.slice(-4) + '(?=번|\\s|$)').test(raw))) p += 5;
    let ad = 0; (j.address||'').split(/\s+/).forEach(x => { if (/^[가-힣]{2,}\d*(동|읍|면|리|아파트|빌라|마을|단지|타운)$/.test(x) && ns.includes(x.replace(/아파트$/,''))) ad += 2; }); p += Math.min(ad, 4);
    if (o.job_date && o.job_date === j.job_date) p += 2;
    if (p && o.work_type && o.work_type === j.work_type) p += 1;
    return { j, p };
  }).filter(x => x.p > 1).sort((a,b) => b.p - a.p || Math.abs(Date.parse(a.j.job_date) - Date.parse(today)) - Math.abs(Date.parse(b.j.job_date) - Date.parse(today))).slice(0,5).map(x => x.j);
}
if (typeof module !== 'undefined') { module.exports = { parse, upd, find }; return; }

/* ---------- 새 현장 화면의 '말로 쓰기' 칸 ---------- */
const st = document.createElement('style');
st.textContent = `.say{background:#fffbe6;border:2px solid var(--y);border-radius:12px;padding:12px;margin-bottom:14px}.say b{font-size:15px}.say textarea{margin:8px 0;min-height:64px;font-size:16px}
.say .bt{display:flex;gap:8px}.say .bt .btn{flex:1;padding:12px}.say .btn.rec{background:var(--r);color:#fff;border-color:var(--r)}.say .rs{margin-top:10px;font-size:14px;line-height:1.6}.say .rs .no{color:var(--r);font-weight:600}
.filled{background:#fff4c2!important;border-color:var(--y)!important}`;
document.head.append(st);
const SR = root.SpeechRecognition || root.webkitSpeechRecognition;
const LB = { job_date:'날짜', job_time:'방문 시간', work_type:'작업 종류', customer_name:'손님', phone:'연락처', address:'주소', detail:'작업 내용', source:'들어온 곳', amount:'받을 금액', material_cost:'자재비', labor_cost:'인건비', other_cost:'기타 경비', paid_amount:'받은 돈', pay_method:'받는 방법', receipt:'증빙' };
const cur1 = () => sayJob ? '예: 돈 다 받았어 / 1월 20일 오후 3시로 바꿔줘' : '예: 구래동 김사장님 수전 교체 15만 원, 자재 3만 원, 돈 받았어';
const micB = '<button type="button" class="btn s" id="sayr">🎤 말하기</button>';
root.sayBox = id => { sayJob = id || null; return `<div class="say"><b>말로 ${id ? '고치기' : '쓰기'}</b> <span class="muted">${id ? '말한 것만 바뀌어요' : '말하면 아래 칸이 채워져요'}</span>
  <textarea id="sayt" maxlength="500" placeholder="${cur1()}"></textarea>
  <div class="bt">${SR ? micB : ''}<button type="button" class="btn y" id="sayf">칸 채우기</button></div><div class="rs" id="says"></div></div>`; };
let last = [], rec = null, sayJob = null;
root.sayStop = () => { if (rec) try { rec.abort(); } catch(e){} rec = null; };
root.sayFill = () => {
  const t = $('#sayt').value.trim(); if (!t) return $('#sayt').focus();
  const e = $('#jf').elements, money = /amount|cost/, got = [], hand = [];
  /* 다시 채울 때: 지난번에 말로 채운 칸만 되돌리고, 손으로 고친 칸은 그대로 둠 */
  last.forEach(([k, v, was]) => { const x = e[k]; if (!x) return; if (x.type === 'checkbox') x.checked = was; else if (x.value === v) x.value = was; x.classList.remove('filled'); }); last = [];
  const job = sayJob && JOBS.find(x => x.id === sayJob), { o, ask, time } = job ? upd(t, today(), S, job) : parse(t, today(), S);
  const show = (k, v) => money.test(k) ? won(String(v).replace(/,/g,'')) : v;
  Object.entries(o).forEach(([k, v]) => {
    const x = e[k]; if (k === 'status' || !x || (!isOwner && x.closest('.own'))) return;
    const was = x.type === 'checkbox' ? x.checked : x.value;
    if (x.dataset.hand === '1'){ if (LB[k]) hand.push(LB[k]); return; }
    if (x.type === 'checkbox') x.checked = v; else x.value = money.test(k) ? v.toLocaleString('ko-KR') : v;
    if (job && was === (x.type === 'checkbox' ? x.checked : x.value)) return;
    last.push([k, x.value, was]); x.classList.add('filled');
    if (LB[k]) got.push(`${LB[k]} ${job && was ? `<span class="muted">${esc(show(k, was))} →</span> ` : ''}<b>${esc(show(k, x.value))}</b>`);
  });
  const st1 = o.status || (job && job.status); /* 말에 상태가 없으면 원래대로 */
  if (isOwner) $('#stc').querySelectorAll('button').forEach(b => b.classList.toggle('on', b.dataset.v === st1));
  calc();
  if (isOwner && (!job || o.status)) got.unshift(`${job ? '상태 ' : ''}<b>${ST[o.status]}</b>`);
  $('#says').innerHTML = `${got.join(' · ')}${time && !o.job_time ? ` · 시간 <b>${esc(time)}</b> (메모)` : ''}${ask.length ? `<div class="no">확인해 주세요: ${esc(ask.join(', '))}</div>` : ''}${hand.length ? `<div class="muted">직접 쓰신 칸은 그대로 뒀어요: ${hand.join(', ')}</div>` : ''}<div class="muted">노란 칸을 확인하고 [저장]을 눌러 주세요.</div>
    <button type="button" class="btn y" style="width:100%;margin-top:8px" onclick="$('#sv').click()">저장</button>`;
};
/* 말하기 버튼: 끝나면 done 실행 */
function mic(done){
  const b = $('#sayr'); if (!b) return;
  b.onclick = () => {
    if (rec) return rec.stop();
    const t = $('#sayt'), base = t.value.trim(); let ok = false;
    const r = rec = new SR(); r.lang = 'ko-KR'; r.interimResults = true; r.continuous = false;
    b.classList.add('rec'); b.textContent = '듣는 중…';
    r.onresult = ev => { t.value = (base ? base + ', ' : '') + [...ev.results].map(x => x[0].transcript).join('').trim(); ok = true; };
    r.onerror = ev => { if (ev.error === 'not-allowed') alert('마이크가 막혀 있어요. 주소창 옆 설정에서 마이크를 허용해 주세요.'); };
    r.onend = () => { if (rec === r) rec = null; if (!b.isConnected) return; b.classList.remove('rec'); b.textContent = '🎤 더 말하기'; if (ok) done(); };
    try { r.start(); } catch(e){ rec = null; b.classList.remove('rec'); b.textContent = '🎤 말하기'; }
  };
}
root.sayBind = () => {
  last = []; if (!$('#sayt')) return;
  $('#jf').addEventListener('input', ev => { if (ev.target.name && ev.isTrusted){ ev.target.dataset.hand = ev.target.value || ev.target.type === 'checkbox' ? '1' : ''; ev.target.classList.remove('filled'); } });
  $('#sayf').onclick = sayFill; mic(sayFill);
};
/* 바깥 🎤 버튼: 바로 듣고, 맞는 현장이 있으면 고르게 함 */
root.sayOpen = () => {
  modal(`<div class="say" style="margin:0"><b>말하기</b> <span class="muted">새 현장도, 적어 둔 현장도 돼요</span>
    <textarea id="sayt" maxlength="500" placeholder="예: 구래동 김사장님 돈 다 받았어"></textarea>
    <div class="bt">${SR ? micB : ''}<button type="button" class="btn y" id="sayf">다음</button></div></div><div id="says"></div>
    <div class="act"><button type="button" class="btn s" onclick="closeM()">닫기</button></div>`);
  $('#sayf').onclick = sayPick; mic(sayPick);
  if (SR) $('#sayr').click(); else $('#sayt').focus();
};
root.sayPick = () => {
  const t = $('#sayt').value.trim(); if (!t) return $('#sayt').focus();
  sayStop();
  const c = find(t, today(), S, JOBS); if (!c.length) return sayGo('');
  $('#says').innerHTML = `<div class="sec">어느 현장이에요?</div>${c.map(j => `<div class="row" onclick="sayGo('${j.id}')"><div><div>${esc(j.customer_name || '이름 없음')} <span class="tag ${j.status==='done'?'g':'y'}">${ST[j.status]}</span></div>
    <div class="s">${dt(j.job_date, j.job_time)} · ${esc(j.work_type || '')}${j.address ? ' · ' + esc(j.address.split(' ').slice(0,3).join(' ')) : ''}</div></div><div class="a">${won(j.amount)}</div></div>`).join('')}
    <button type="button" class="btn s" style="width:100%;margin-top:10px" onclick="sayGo('')">이 중에 없어요 · 새 현장으로 적기</button>`;
};
root.sayGo = id => { const t = $('#sayt').value; jobM(id || undefined); $('#sayt').value = t; sayFill(); $('#modal').scrollTop = 0; };
})(typeof window !== 'undefined' ? window : globalThis);
