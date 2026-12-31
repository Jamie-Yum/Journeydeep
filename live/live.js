// 라이브 덱 공통: 장표 그리기와 공개 함수 호출
window.LV = (() => {
  const SU = 'https://dvlrzbckneucpvlacdll.supabase.co';
  const SK = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImR2bHJ6YmNrbmV1Y3B2bGFjZGxsIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzQ5ODE0OTUsImV4cCI6MjA5MDU1NzQ5NX0.ofzGfyjndiT-FAIcG9TCFtUSXsagTBYOnhsP91vx0sE';
  const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  async function rpc(fn, args, token) {
    const r = await fetch(`${SU}/rest/v1/rpc/${fn}`, { method: 'POST', headers: { apikey: SK, Authorization: 'Bearer ' + (token || SK), 'Content-Type': 'application/json' }, body: JSON.stringify(args) });
    if (!r.ok) throw new Error((await r.json().catch(() => ({}))).message || 'HTTP ' + r.status);
    return r.json();
  }
  const mmss = s => { s = Math.max(0, Math.ceil(s)); return Math.floor(s / 60) + ':' + String(s % 60).padStart(2, '0'); };
  let tick;
  // at: 이 기기 시계로 환산한 장표 시작 시각(ms). null이면 타이머를 멈춘 채 보여 준다
  function draw(el, s, at) {
    clearInterval(tick);
    if (!s) { el.innerHTML = ''; return; }
    const sec = s.label ? `<div class="sec">${esc(s.label)}</div>` : '';
    if (s.k === 'img') el.innerHTML = `<div class="slide">${sec}<img src="${esc(/^https:\/\//.test(s.src) ? s.src : '')}" alt=""></div>`;
    else if (s.k === 'timer') {
      el.innerHTML = `<div class="slide"><div class="txt">${esc(s.text || '타이머')}</div><div class="big"></div></div>`;
      const big = el.querySelector('.big'), f = () => { const left = at == null ? s.min * 60 : (at + s.min * 60000 - Date.now()) / 1000; big.textContent = left > 0 ? mmss(left) : '시간 종료'; };
      f(); if (at != null) tick = setInterval(f, 250);
    } else el.innerHTML = `<div class="slide ${s.k === 'cover' ? 'cover' : ''} ${(s.text || '').length > 110 ? 'long' : ''}">${sec}<div class="txt">${esc(s.text)}</div></div>`;
    if (el.dataset.fit != null) fit(el.firstElementChild);
  }
  // 글이 길면 화면에 다 들어올 때까지 글자를 줄인다
  function fit(box) {
    for (let k = 1; k > .3 && box.scrollHeight > box.clientHeight + 1; k -= .06) box.style.fontSize = `calc(var(--fs, 1rem) * ${k.toFixed(2)})`;
  }
  // 발제문 HTML → 한 문장(한 항목)씩 장표로
  function fromProposal(html) {
    const doc = new DOMParser().parseFromString(html || '', 'text/html'), out = []; let label = '';
    const add = t => { t = t.replace(/[ \t\u00a0]+/g, ' ').trim(); if (t) out.push({ k: 'text', label, text: t }); };
    const BLOCK = 'P,DIV,LI,UL,OL,H1,H2,H3,H4,BLOCKQUOTE,TABLE';
    (function walk(node) {
      let buf = ''; const flush = () => { buf.split('\n').forEach(add); buf = ''; };
      node.childNodes.forEach(n => {
        if (n.nodeType === 3) { buf += n.textContent.replace(/\s+/g, ' '); return; }
        if (n.nodeType !== 1 || /^(SCRIPT|STYLE|IFRAME)$/.test(n.tagName)) return;
        if (/^H[1-3]$/.test(n.tagName)) { flush(); label = n.textContent.trim(); }
        else if (n.tagName === 'BR') buf += '\n';
        else if (n.tagName === 'IMG') { flush(); if (/^https:/.test(n.src)) out.push({ k: 'img', label, src: n.src }); }
        else if (n.matches(BLOCK) || n.querySelector(BLOCK + ',IMG')) { flush(); walk(n); }
        else buf += n.innerHTML.includes('<br') ? n.innerText : n.textContent;
      });
      flush();
    })(doc.body);
    return out;
  }
  const joinUrl = code => new URL('./?c=' + code, location.href).href;
  function qr(el, text) { el.innerHTML = ''; new QRCode(el, { text, width: 480, height: 480, correctLevel: QRCode.CorrectLevel.M }); el.removeAttribute('title'); }
  return { SU, SK, esc, rpc, draw, fromProposal, joinUrl, qr, mmss };
})();
