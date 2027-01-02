// 현재 시즌(JD_programs.is_current)을 읽어 페이지의 시즌 이름·신청 버튼을 맞춘다. ?season=시즌 10 으로 미리 볼 수 있다.
window.JD = (() => {
  const SU = 'https://dvlrzbckneucpvlacdll.supabase.co';
  const SK = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImR2bHJ6YmNrbmV1Y3B2bGFjZGxsIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzQ5ODE0OTUsImV4cCI6MjA5MDU1NzQ5NX0.ofzGfyjndiT-FAIcG9TCFtUSXsagTBYOnhsP91vx0sE';
  const root = new URL('.', document.currentScript.src).href;
  const asked = new URLSearchParams(location.search).get('season');
  const filter = asked ? 'badge=eq.' + encodeURIComponent(asked) : 'is_current=eq.true';
  const get = q => fetch(SU + '/rest/v1/JD_programs?select=*&limit=1&' + q, { headers: { apikey: SK, Authorization: 'Bearer ' + SK }, cache: 'no-store' })
    .then(r => r.ok ? r.json() : []).then(r => r[0] || null);
  const season = get(filter).then(p => p || (asked ? get('is_current=eq.true') : null)).catch(() => null);

  const today = () => new Date(Date.now() + 9 * 3600e3).toISOString().slice(0, 10);
  const dow = d => '일월화수목금토'[new Date(d + 'T00:00:00Z').getUTCDay()] || '';
  // open: 첫 모임 전(모집) / running: 진행 중 / ended: 마지막 모임이 지남
  function phase(p) {
    const s = p.sessions || [], ds = s.map(x => x.d).filter(Boolean).sort();
    if (!ds.length || today() < ds[0]) return 'open';
    return ds.length < s.length || today() <= ds[ds.length - 1] ? 'running' : 'ended';
  }
  function period(p) {
    const ds = (p.sessions || []).map(x => x.d).filter(Boolean).sort();
    if (!ds.length) return '일정 준비 중';
    const [a, b] = [ds[0], ds[ds.length - 1]].map(d => d.split('-').map(Number));
    return `${a[0]}년 ${a[1]}월 ~ ${b[0] !== a[0] ? b[0] + '년 ' : ''}${b[1]}월`;
  }

  const ready = new Promise(ok => document.readyState === 'loading' ? document.addEventListener('DOMContentLoaded', ok) : ok());
  Promise.all([season, ready]).then(([p]) => {
    if (!p) return;
    const name = p.badge, ph = phase(p), q = asked ? '?season=' + encodeURIComponent(name) : '';
    const swap = t => t.replace(/시즌\s?\d+/g, name);
    const fill = (sel, text) => document.querySelectorAll(sel).forEach(e => { e.textContent = text; });
    fill('[data-season="name"]', name);
    fill('[data-season="period"]', period(p));
    fill('[data-season="count"]', (p.sessions || []).length);
    fill('[data-season="status"]', name + { open: ' 모집 중', running: ' 진행 중', ended: ' 마무리' }[ph]);
    fill('[data-season="invite"]', ph === 'ended' ? name + ' 여정이 끝났습니다. 다음 시즌 소식을 준비하고 있어요.' : `조니딥의 ${name} 멤버를 모집합니다.`);
    document.querySelectorAll('.nav-cta-btn, [data-season="cta"]').forEach(a => {
      a.textContent = ph === 'ended' ? name + ' 활동 보기 →' : name + ' 신청 →';
      a.href = root + (ph === 'ended' ? 'community/jd-s9.html' : 'join/s9.html') + q;
    });
    // 메뉴 이름은 각 페이지가 설정값으로 나중에 덮어쓰므로 바뀔 때마다 다시 맞춘다
    document.querySelectorAll('[data-navchild="jd-s9"], [data-navchild="jd-s9-act"]').forEach(el => {
      const fix = () => { const t = swap(el.textContent); if (t !== el.textContent) el.textContent = t; };
      fix(); new MutationObserver(fix).observe(el, { childList: true, characterData: true, subtree: true });
    });
    if (/시즌\s?\d+/.test(document.title)) document.title = swap(document.title);
  });
  return { season, phase, period, today, dow };
})();
