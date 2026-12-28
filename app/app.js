import * as E from './engine.js';
import * as I from './import.js';
import * as G from './guide.js';
import { createStore, restorePatch } from './store.js';
import { starter, demo } from './seed.js';
import { icon, catIcon, cardColors, CATICONS, COLOR } from './icons.js';

const $ = (id) => document.getElementById(id);
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
const nf = new Intl.NumberFormat('pt-BR', { style: 'currency', currency: 'BRL' });
const fmt = (v) => nf.format((v || 0) / 100);
const plainNum = (v) => (v / 100).toFixed(2).replace('.', ',');
const MES = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];
const mShort = (m) => `${MES[+m.slice(5) - 1]}/${m.slice(2, 4)}`;
const mLong = (m) => new Date(+m.slice(0, 4), +m.slice(5) - 1, 1).toLocaleDateString('pt-BR', { month: 'long', year: 'numeric' });
const dShort = (d) => `${+d.slice(8)}\u00a0${MES[+d.slice(5, 7) - 1]}`;
const cap = (t) => t[0].toUpperCase() + t.slice(1);
const newId = () => Date.now().toString(36) + Math.random().toString(36).slice(2, 7);
const today = () => E.iso(new Date());
const now = () => E.monthOf(today());

let S = null, calc = null, info = { mode: 'loading' }, undoPatch = null, toastTimer;
let ui = { tab: 'mes', month: now(), card: null, inv: null, q: '', acc: '', f: '', span: 1 };

const store = createStore((x) => {
  info = x; S = x.state;
  recalc(); render(); postDue();
});
function recalc() { const top = E.addM(now(), 12); calc = E.compute(S, ui.month > top ? ui.month : top); }

// Lança o que estava agendado e já venceu, só depois de confirmar os dados do banco.
function postDue() {
  if (!(info.mode === 'demo' || info.live) || !ready()) return;
  const patch = duePatch(S); if (patch) store.commit(patch);
}
function duePatch(state) {
  const due = E.dueRecs(state, today()); if (!due.length) return null;
  const patch = { base: { recs: {} } };
  for (const { rec, next, dates } of due) {
    patch.base.recs[rec.id] = next ? { ...(state === S ? {} : state.recs[rec.id]), next } : null;
    const { id: _, freq, next: n2, day: d2, ...t } = rec;
    for (const { id, date } of dates) for (const [k, x] of Object.entries(txPatch(id, { ...t, date }))) (patch[k] ||= { tx: {} }).tx = { ...patch[k].tx, ...x.tx };
  }
  return patch;
}
const accs = (type) => E.accList(S).filter((a) => !a.archived && (!type || a.type === type));
const cats = () => E.catList(S).filter((c) => !c.hidden);
const catName = (id) => (id && id !== E.NONE ? S.cats[id]?.name || 'Pote removido' : 'Sem pote');
const envName = (key) => (key.startsWith('card:') ? 'Fatura ' + S.accounts[key.slice(5)]?.name : catName(key));
const ready = () => Object.keys(S?.cats || {}).length > 0;

// ---------- gravação ----------
function save(patch, msg) { undoPatch = store.commit(patch); if (msg) toast(msg, true); }
function toast(msg, undo) {
  clearTimeout(toastTimer);
  $('toast').innerHTML = `<span>${esc(msg)}</span>${undo ? '<button data-do="undo">Desfazer</button>' : ''}`;
  $('toast').hidden = false; toastTimer = setTimeout(() => ($('toast').hidden = true), 7000);
}
const TX = { kind: 'expense', acc: null, to: null, cat: null, v: 0, date: null, desc: '', n: 1, first: 1, inv: null, ref: null, tax: 0, taxCat: null, split: null, clr: false, note: '' };
function txPatch(id, tx, old) {
  const p = {};
  if (old && (!tx || E.monthOf(old.date) !== E.monthOf(tx.date))) p['m-' + E.monthOf(old.date)] = { tx: { [id]: null } };
  if (tx) (p['m-' + E.monthOf(tx.date)] ||= { tx: {} }).tx[id] = { ...TX, ...tx, id: undefined };
  return JSON.parse(JSON.stringify(p));
}
const assignPatch = (m, map) => {
  const a = {};
  for (const [k, d] of Object.entries(map)) a[k] = (S.assigned[m]?.[k] || 0) + d;
  return { ['m-' + m]: { assigned: a } };
};

// ---------- telas ----------
// Atualiza só o que mudou: mantém o teclado aberto, a rolagem e deixa os níveis se moverem.
function morph(a, b) {
  if (a.nodeType !== b.nodeType || a.nodeName !== b.nodeName || a.id !== b.id) { a.replaceWith(b); return; }
  if (a.nodeType === 3) { if (a.data !== b.data) a.data = b.data; return; }
  if (a.nodeType !== 1) return;
  for (const x of [...a.attributes]) if (!b.hasAttribute(x.name)) a.removeAttribute(x.name);
  for (const x of b.attributes) if (a.getAttribute(x.name) !== x.value) a.setAttribute(x.name, x.value);
  if (a.nodeName === 'INPUT') { if (a !== document.activeElement) a.value = b.getAttribute('value') ?? ''; return; }
  const p = [...a.childNodes], q = [...b.childNodes];
  q.forEach((n, i) => (p[i] ? morph(p[i], n) : a.append(n)));
  p.slice(q.length).forEach((n) => n.remove());
}
const paint = (el, html) => { const t = document.createElement(el.nodeName); t.innerHTML = html; const p = [...el.childNodes], q = [...t.childNodes]; q.forEach((n, i) => (p[i] ? morph(p[i], n) : el.append(n))); p.slice(q.length).forEach((n) => n.remove()); };

const VIEWS = [['mes', 'Mês'], ['log', 'Movimentos'], ['more', 'Contas'], ['data', 'Análise']];
function render() {
  $('notice').innerHTML = info.error ? `<span>${esc(info.error)}</span><button data-do="retry">Tentar de novo</button>`
    : info.mode === 'demo' ? '<span>Dados fictícios, nada é salvo</span><button data-do="leave">Usar os meus</button>'
      : info.mode === 'offline' ? '<span>Sem banco de dados: o que você fizer aqui não será salvo.</span>' : '';
  const ok = info.mode !== 'loading' && ready();
  $('dock').hidden = !ok || !E.accList(S).length;
  if (info.mode === 'loading') { paint($('main'), '<p class="load">Abrindo seu orçamento…</p>'); return; }
  $('dock').hidden ||= !!guide;
  if (guide) { paint($('main'), guideView()); return; }
  if (!ok) { paint($('main'), welcome()); return; }
  if (!{ mes, log, more, data, bill }[ui.tab]) ui.tab = 'mes';
  coming = E.upcoming(S, ui.month, today());
  paint($('main'), { mes, log, more, data, bill }[ui.tab]());
  const hz = $('hz'), on = hz?.querySelector('[aria-pressed=true]');
  if (on && hzAt !== on.dataset.v + ui.tab) { hz.scrollLeft = on.offsetLeft - hz.clientWidth / 2 + on.offsetWidth / 2; hzAt = on.dataset.v + ui.tab; }
}
let coming = {}, hzAt = '';

// peças
const num = (v) => (v / 100).toLocaleString('pt-BR', { minimumFractionDigits: 2, maximumFractionDigits: 2 }).replace('-', '−');
const big = (v) => { const [a, b] = num(Math.abs(v)).split(','); return `<span class="money">${v < 0 ? '−' : ''}<small>R$</small>${a}<small>,${b}</small></span>`; };
const tint = (key) => (key.startsWith('card:') ? cardColors(S.accounts[key.slice(5)]?.name || '', S.accounts[key.slice(5)]?.ord || 0)[0] : key === E.NONE ? COLOR.gray : COLOR[CATICONS[catIcon(key, S.cats[key])] || 'mint']);
const seal = (key) => `<span class="seal" style="--c:${tint(key)}">${icon(key.startsWith('card:') ? 'card' : key === E.NONE ? 'warn' : catIcon(key, S.cats[key]))}</span>`;
const mark = (ic, c) => `<span class="seal" style="--c:${COLOR[c]}">${icon(ic)}</span>`;
const row = ({ ic = '', name, sub = '', val: v = '', attr }) => `<li><button type="button" class="item" ${attr}>${ic}<span class="name">${name}${sub ? `<small>${sub}</small>` : ''}</span><span class="val">${v}</span></button></li>`;
const block = (t, inner, foot2 = '') => `<section>${t ? `<h2>${t}</h2>` : ''}<ul class="lines">${inner}</ul>${foot2 ? `<p class="foot">${foot2}</p>` : ''}</section>`;
const pill = (c) => { const v = c?.avail || 0; return `<span class="pill ${v > 0 ? 'has' : !v ? 'zero' : c.overCash ? 'cash' : 'credit'}">${num(v)}</span>`; };
const cardStates = () => accs('card').map((a) => E.cardStatus(S, calc, a.id, today())).sort((a, b) => (a.next.due < b.next.due ? -1 : 1));
const pivot = () => `<div class="pivot" role="navigation" aria-label="Principal">${VIEWS.map(([k, t]) => `<button data-do="tab" data-v="${k}" ${ui.tab === k ? 'aria-current="page"' : ''}>${t}</button>`).join('')}</div>`;
const wave = (pct) => `<div class="water" aria-hidden="true" style="height:${pct}%"><svg viewBox="0 0 1200 40" preserveAspectRatio="none"><path d="M0 20Q75 0 150 20T300 20T450 20T600 20T750 20T900 20T1050 20T1200 20V40H0z"/></svg></div>`;
const band = (inner, pct = 0, style = '') => `<header class="band" ${style ? `style="${style}"` : ''}>${wave(pct)}<div class="in">${inner}</div></header>`;

const welcome = () => `<div class="hello"><div class="jars" aria-hidden="true">${[[62, 'orange'], [88, 'mint'], [35, 'pink']].map(([h, c]) => `<i style="--c:${COLOR[c]}"><b style="height:${h}%"></b></i>`).join('')}</div>
<h1>Cada real no seu pote</h1><p>Distribua o dinheiro que já tem, veja o que falta para cada fatura e quanto dos próximos meses as parcelas já ocuparam.</p>
<button class="save" data-do="guide">${S.guide ? 'Continuar de onde parei' : 'Montar meu orçamento'}</button><button class="ghost" data-do="sheet" data-v="restore">Importar uma cópia</button><button class="ghost" data-do="demo">Ver com dados fictícios</button><button class="ghost" data-do="begin">Começar sem o guia</button>
<p class="foot">Só a sua conta abre estes dados. Não guarde senhas nem números de cartão aqui.</p></div>`;

// ---------- guia do começo ----------
// Respostas em andamento. Só viram orçamento na última etapa; o rascunho é salvo a cada etapa.
let guide = null;
const guideDocs = () => { const d = store.docs(); return ready() ? d : { ...d, base: { ...starter(today()).base } }; };
const gin = (path, id, label, v, attrs = '') => field(id, label, v, `data-g="${path}" ${attrs}`);
const gsw = (path, id, label, on) => sw(id, label, on).replace('class="sw"', `class="sw" data-g="${path}"`);
const MONEY = 'inputmode="decimal" placeholder="0,00"', DAY = 'inputmode="numeric" placeholder="1 a 31"';
function gRows(list, title, more, draw) {
  return guide[list].map((r, i) => { const f = (k, label, attrs) => gin(`${list}.${i}.${k}`, `g-${r.id}-${k}`, label, r[k], attrs), s = (k, label) => gsw(`${list}.${i}.${k}`, `g-${r.id}-${k}`, label, r[k]);
    return `<section id="g-${r.id}"><h2>${esc(title)} ${guide[list].length > 1 ? i + 1 : ''}${guide[list].length > 1 || list === 'extra' ? `<button type="button" class="rm" data-do="gdel" data-v="${list}" data-a="${i}" aria-label="Tirar ${esc(title.toLowerCase())} ${i + 1}">Tirar</button>` : ''}</h2>${box(...draw(f, s, r, i))}</section>`; }).join('') + `<button type="button" class="ghost" data-do="gadd" data-v="${list}">${more}</button>`;
}
const gChoice = (v, name, sub2) => `<button type="button" class="choice" data-do="gfrom" data-v="${v}" aria-pressed="${guide.from === v}"><b>${name}</b><span>${sub2}</span></button>`;
// Bancos mais comuns no Brasil. O nome da conta diz que é conta, para não se confundir com o cartão do mesmo banco.
const BANKS = ['Nubank', 'Itaú', 'Bradesco', 'Caixa', 'Banco do Brasil', 'Santander', 'Inter', 'C6', 'Mercado Pago', 'PicPay', 'Sicoob', 'Sicredi'], WALLET = 'Carteira';
const banks = (card, used, act) => `<p class="foot">${act === 'gbank' ? 'Marque os que você usa.' : 'Qual banco?'} Não achou o seu? Escreva o nome abaixo.</p><div class="chips all">${[...BANKS, ...(card ? ['XP'] : ['PagBank', WALLET])].map((b, i) => { const n = card || b === WALLET ? b : `${b} conta`; return `<button type="button" data-do="${act}" data-v="${n}" data-a="${card ? 'cards' : 'cash'}" aria-pressed="${used.includes(n)}"><i style="background:${b === WALLET ? COLOR.green : cardColors(b, i)[0]}"></i>${b}</button>`; }).join('')}</div>`;
const GUIDE = [
  () => [`Estamos em ${mLong(now())}`, 'Escolha de quando você quer acompanhar o seu dinheiro.',
    gChoice('today', `De hoje, ${dShort(today())}`, 'Você informa o que tem agora e segue daqui para frente. É o mais simples.')
    + gChoice('month', `Do dia 1 de ${MES[+now().slice(5) - 1]}`, 'Você informa o saldo do começo do dia 1 e depois importa o extrato e as faturas do mês.')],
  () => ['Quanto você tem em cada conta?', guide.from === 'month' ? 'Use o saldo do começo do dia 1.' : 'Use o saldo que aparece no banco agora. Dinheiro na carteira também conta.',
    banks(false, guide.cash.map((r) => r.name), 'gbank') + gRows('cash', 'Conta', 'Mais uma conta', (f, s) => [f('name', 'Nome', 'placeholder="Nubank conta"'), f('v', guide.from === 'month' ? 'Saldo no dia 1' : 'Saldo de hoje', MONEY), s('neg', 'Está no cheque especial')])],
  () => ['Quais cartões você usa?', `Se não usa cartão, siga em frente. ${guide.from === 'month' ? 'Deixe os valores em branco se for importar as faturas.' : 'Pegue os valores no app do banco.'}`,
    banks(true, guide.cards.map((r) => r.name), 'gbank') + gRows('cards', 'Cartão', 'Mais um cartão', (f) => [f('name', 'Nome', 'placeholder="Nubank"'), f('close', 'Dia do fechamento', DAY), f('due', 'Dia do vencimento', DAY), f('prev', 'Fatura fechada a pagar', MONEY), f('open', 'Fatura aberta até agora', MONEY)])],
  () => ['O que entra todo mês?', 'Salário, bolsa, aluguel recebido. O app lança sozinho quando o dia chegar; até lá, não conta como dinheiro seu.',
    gRows('income', 'Renda', 'Mais uma renda', (f, s, r, i) => { const l = G.rows(guide, 'cash'); return [f('desc', 'De onde vem', 'placeholder="Salário"'), f('v', 'Valor', MONEY), f('day', 'Dia em que cai', DAY), l.length > 1 ? pick(`g-${r.id}-acc`, 'Cai em', options(l, r.acc), `data-g="income.${i}.acc"`) : '', s('pj', `É da PJ (separa ${String(guideDocs().base.settings?.taxPct ?? 0).replace('.', ',')}% de imposto)`)]; })],
  () => ['Tem empréstimo ou financiamento?', 'Faculdade, carro, casa. Se não tem, siga em frente. Compras parceladas no cartão não entram aqui.',
    gRows('loans', 'Empréstimo', 'Mais um empréstimo', (f) => [f('name', 'Nome', 'placeholder="Faculdade"'), f('parcel', 'Valor da parcela', MONEY), f('left', 'Parcelas que faltam', 'inputmode="numeric" placeholder="0"'), f('day', 'Dia do vencimento', DAY)])],
  () => { const base = guideDocs().base, l = G.askable(base).map(([id, c]) => ({ ...c, id })), gs = [...new Set(l.map((c) => c.group))];
    const one = (path, id, label, p, ic) => `<div class="gpot">${ic}${gin(`${path}.v`, `g-${id}-v`, label, p?.v || '', MONEY)}<label><input type="checkbox" id="g-${id}-done" data-g="${path}.done" ${p?.done ? 'checked' : ''}>Já paguei</label></div>`;
    return ['Quanto você gasta por mês?', `Uma ideia já serve, e dá para mudar depois. Deixe em branco o que não usa. Marque "Já paguei" no que está resolvido em ${mLong(now()).split(' ')[0]}.`,
      gs.map((g) => `<section><h2>${esc(g)}</h2><div class="grp">${l.filter((c) => c.group === g).map((c) => one(`pots.${c.id}`, c.id, esc(c.name), guide.pots[c.id], `<span class="seal" style="--c:${COLOR[CATICONS[catIcon(c.id, c)] || 'mint']}">${icon(catIcon(c.id, c))}</span>`)).join('')}</div></section>`).join('')
      + gRows('extra', 'Pote novo', 'Criar outro pote', (f, s) => [f('name', 'Nome', 'placeholder="Cachorro"'), f('v', 'Por mês', MONEY), s('done', 'Já paguei este mês')])]; },
  () => { const p = guide.view, name = (k) => (k.startsWith('card:') ? 'Fatura ' + p.state.accounts[k.slice(5)].name : p.state.cats[k].name);
    return ['Dê um destino a cada real', `Você tem ${fmt(p.money)}. Já sugeri uma divisão: primeiro o que vence antes, depois os outros potes. Mude o que quiser.`,
      `<p class="gleft" id="gleft" role="status">${gLeft()}</p>${p.coming ? note(`Ainda entram ${fmt(p.coming)} este mês. Distribua esse dinheiro quando ele cair.`) : ''}
${p.keys.length ? box(...p.keys.map((k, i) => { const goal = k.startsWith('card:') ? E.cardStatus(p.state, E.compute(p.state, E.addM(now(), 1)), k.slice(5), today()).toPay : p.state.cats[k].target?.v || 0, done = p.state.cats[k]?.snooze === now(); return gin(`give.${k}`, `g-give-${i}`, `${esc(name(k))}<small>${done ? 'Já pago este mês' : goal ? `Precisa de ${num(goal)}` : 'Nada a pagar'}</small>`, guide.give[k] || '', MONEY); })) : note('Você ainda não disse quanto cada pote precisa. Volte uma etapa ou conclua e distribua depois.')}
${guide.from === 'month' ? note('Depois de concluir, vá em Contas e use "Importar extrato" para trazer o que aconteceu desde o dia 1.') : ''}`]; },
];
const gSum = () => Object.values(guide.give).reduce((a, x) => a + (I.money(x) || 0), 0);
const gLeft = () => { const d = guide.view.money - gSum(); return d < 0 && gSum() > 0 ? `<b class="miss">Passou ${fmt(-d)} do que você tem</b>` : d < 0 ? `<b class="miss">Suas contas estão ${fmt(-d)} no vermelho</b>` : `<b>${fmt(d)}</b> ainda sem destino`; };
function guideView() {
  const n = guide.step, last = G.STEPS.length - 1, [title, text, body] = GUIDE[n]();
  return band(`<div class="pivot"><button data-do="gback" class="bk" aria-label="${n ? 'Etapa anterior' : 'Sair do guia'}">${icon('left')}</button><button aria-current="step">${G.STEPS[n]}</button></div><div class="steps" role="img" aria-label="Etapa ${n + 1} de ${last + 1}">${G.STEPS.map((_, i) => `<i class="${i <= n ? 'on' : ''}"></i>`).join('')}</div><h1>${title}</h1><p class="sm">${text}</p>`, 6)
    + `<form class="page guide" data-submit="guide" id="gs${n}" novalidate>${body}${err}<div class="gend"><button class="save">${n === last ? 'Concluir' : 'Continuar'}</button></div></form>`;
}
function guideStep(n) {
  guide.step = n;
  if (n === G.STEPS.length - 1) {
    guide.view = G.preview(guide, guideDocs(), today());
    guide.give = Object.fromEntries(guide.view.keys.map((k) => [k, guide.view.plan[k] ? plainNum(guide.view.plan[k]) : '']));
  }
  const { view, give, ...draft } = guide;
  store.commit({ base: { guide: JSON.parse(JSON.stringify(draft)) } });
  render(); scrollTo(0, 0);
}

// Linha dos meses: o peso das faturas de cada mês, e também a navegação.
function horizon(sel, lists, pickDo) {
  const sum = {};
  for (const l of lists) for (const i of l) sum[i.inv] = (sum[i.inv] || 0) + Math.max(0, i.total);
  const from = [E.addM(now(), -3), sel].sort()[0], to = [E.addM(now(), 11), sel].sort()[1], ms = [];
  for (let m = from; m <= to; m = E.addM(m, 1)) ms.push(m);
  const top = Math.max(1, ...ms.map((m) => sum[m] || 0));
  return `<div class="hz" id="hz">${ms.map((m) => `<button data-do="${pickDo}" data-v="${m}" aria-pressed="${m === sel}" class="${m < now() ? 'past' : m === now() ? 'now' : ''}" aria-label="${mLong(m)}, faturas de ${fmt(sum[m])}"><span><i style="height:${sum[m] ? Math.max(6, (sum[m] / top) * 100) : 0}%"></i></span>${MES[+m.slice(5) - 1]}${m.endsWith('-01') ? `<em>${m.slice(2, 4)}</em>` : ''}</button>`).join('')}</div>`;
}

const FILTERS = [['', 'Todos'], ['need', 'Faltando'], ['over', 'No vermelho'], ['has', 'Com dinheiro']];
const needOf = (c, m) => E.targetNeed(c, calc, m, now(), coming[c.id] || 0);
function subText(c, m) {
  const n = needOf(c, m), x = calc.months[m]?.cats[c.id];
  if (x?.avail < 0) return `<span class="miss">${x.overCash ? 'Sai do mês que vem' : 'Sem cobertura na fatura'}</span>`;
  if (n.used) return `${n.need ? `<span class="miss">Falta ${num(n.need)}</span>` : 'Meta cumprida'}, já usou ${num(n.used)}`;
  if (n.need) return `<span class="miss">Falta ${num(n.need)}</span>${n.due ? `, para ${mShort(n.due)}` : ''}`;
  if (c.target && c.snooze === m) return 'Meta adiada';
  return c.target?.cap && x?.avail < c.target.cap ? `Juntou ${num(x?.avail || 0)} de ${num(c.target.cap)}` : c.target ? 'Meta cumprida' : '';
}
// Uma linha da tabela: o fundo é o nível do pote; o distribuído se edita aqui mesmo.
function line(key, name, sub, cells, pct, go) {
  const a = calc.months[ui.month]?.cats[key]?.assigned || 0;
  return `<li class="pot" style="--c:${tint(key)}"><i class="lvl" style="width:${Math.max(0, Math.min(100, pct))}%"></i><button class="who" data-do="${go[0]}" data-v="${go[1]}">${seal(key)}<span class="name">${name}<small>${sub}</small></span></button><span class="cell"><input id="a-${esc(key)}" data-assign="${esc(key)}" aria-label="Distribuído em ${name}" inputmode="text" enterkeyhint="next" autocomplete="off" value="${a ? num(a) : ''}" placeholder="0"></span><button class="cell" tabindex="-1" data-do="${go[0]}" data-v="${go[1]}">${cells[0]}</button><button class="cell" tabindex="-1" data-do="env" data-v="${esc(key)}">${cells[1]}</button></li>`;
}
function mes() {
  const m = ui.month, r = calc.months[m]?.cats || {}, fr = E.free(calc, m), cards = accs('card');
  const lists = cards.map((a) => E.invoices(S, a.id, today()).list), due = lists.flat().filter((i) => i.inv === m).reduce((a, i) => a + Math.max(0, i.total), 0);
  if (!E.accList(S).length) return band(pivot() + '<h1>Primeiro, suas contas</h1>', 14) + `<div class="page"><button class="save" data-do="guide">${S.guide ? 'Continuar o guia' : 'Montar com o guia'}</button>${block('Ou adicione uma por uma', row({ ic: mark('bank', 'mint'), name: 'Adicionar conta', sub: 'Com o saldo de hoje', attr: 'data-do="sheet" data-v="acc" data-a="cash"' }) + row({ ic: mark('card', 'indigo'), name: 'Adicionar cartão', sub: 'Com o que já está na fatura', attr: 'data-do="sheet" data-v="acc" data-a="card"' }), 'Cadastre todas antes de distribuir o dinheiro.')}</div>`;
  const cash = calc.months[m]?.cash || 0, pct = fr > 0 && cash > 0 ? 14 + Math.min(1, fr / cash) * 46 : 8;
  const loose = E.txList(S).filter(E.noPot).length, hole = m >= now() ? E.shortfall(calc, m) : 0;
  const cs = m === now() ? Object.fromEntries(cardStates().map((c) => [c.card.id, c])) : {};
  const cardRows = cards.map((a, i) => {
    const c = cs[a.id], inv = lists[i].find((x) => x.inv === m), x = r[E.cardKey(a.id)] || {}, owe = c ? c.toPay : Math.max(0, inv?.total || 0);
    const sub = c ? (c.missing ? `<span class="miss">Falta ${num(c.missing)}</span>` : c.uncovered ? `Coberta. <span class="miss">Faltam ${num(c.uncovered)} para as próximas</span>` : 'Coberta') : m > now() ? (owe ? 'Já comprometido' : 'Nada ainda') : inv?.open ? `Ficou ${num(inv.open)} em aberto` : 'Paga';
    return { need: c?.missing, over: x.avail < 0, has: x.avail > 0, html: line(E.cardKey(a.id), esc(a.name), (c ? `Vence ${dShort(c.next.due)}<br>` : '') + sub, [num(owe), pill(x)], owe ? ((x.avail || 0) / owe) * 100 : 0, ['card', a.id]) };
  });
  const catRow = (c) => {
    const x = r[c.id] || {}, full = Math.max(c.target?.cap || c.target?.v || 0, (x.carry || 0) + (x.assigned || 0) + (x.inflow || 0));
    return { need: needOf(c, m).need, over: x.avail < 0, has: x.avail > 0, html: line(c.id, esc(c.name), subText(c, m), [num(x.spent || 0), pill(x)], full ? ((x.avail || 0) / full) * 100 : 0, ['env', c.id]) };
  };
  const keep = (l) => l.filter((x) => !ui.f || (ui.f === 'need' ? x.need > 0 : ui.f === 'over' ? x.over : x.has)).map((x) => x.html).join('');
  const names = [...(S.groups || [])];
  for (const c of E.catList(S)) if (!names.includes(c.group)) names.push(c.group);
  const all = E.catList(S).filter((c) => !c.hidden || r[c.id]?.avail || r[c.id]?.spent), over = all.filter((c) => r[c.id]?.avail < 0);
  const table = (g, html, l) => (html ? `<section class="tbl"><h2>${g}<span class="sums"><span>${num(l.reduce((a, k) => a + (r[k]?.assigned || 0), 0))}</span><span></span><span>${num(l.reduce((a, k) => a + (r[k]?.avail || 0), 0))}</span></span></h2><ul>${html}</ul></section>` : '');
  const body = table('Faturas', keep(cardRows), cards.map((a) => E.cardKey(a.id))) + names.map((g) => { const l = all.filter((c) => c.group === g); return table(esc(g), keep(l.map(catRow)), l.map((c) => c.id)); }).join('');
  return band(`${pivot()}${horizon(m, lists, 'month')}
<div class="free ${fr < 0 ? 'neg' : ''}"><div><p>${fr < 0 ? 'Distribuído a mais em' : 'Livre em'} ${mLong(m)}</p>${big(fr)}<p class="sm">${due ? `Faturas do mês: ${fmt(due)}` : 'Nenhuma fatura neste mês'}</p></div><button class="pour" data-do="sheet" data-v="auto" ${fr < 0 ? 'data-a="fix"' : ''}>${fr < 0 ? 'Corrigir' : 'Distribuir'}</button></div>`, pct)
    + `<div class="page">${turned(m, fr)}${loose ? `<button class="alert" data-do="nocat">${icon('warn')}<span>${loose === 1 ? '1 lançamento sem pote' : `${loose} lançamentos sem pote`}</span><b>Escolher</b></button>` : ''}${hole ? `<p class="alert">${icon('warn')}<span>Cubra os estouros: sem isso, faltam ${fmt(hole)} em ${mLong(E.addM(m, 1))}</span></p>` : ''}
<div class="chips">${FILTERS.map(([k, t]) => `<button data-do="filter" data-v="${k}" aria-pressed="${(ui.f || '') === k}">${t}${k === 'over' && over.length ? ` <b class="n">${over.length}</b>` : ''}</button>`).join('')}</div>
<div class="cols" aria-hidden="true"><span>Distribuído</span><span>Gasto</span><span>Disponível</span></div>
${body || '<p class="none">Nenhum pote neste filtro</p>'}<button class="ghost" data-do="sheet" data-v="cat">Novo pote</button></div>`;
}

// Nos primeiros dias do mês, conta como o anterior terminou. Some depois de vista.
const seen = { get: () => { try { return localStorage.getItem('virada'); } catch { return ui.turned; } }, set: (m) => { ui.turned = m; try { localStorage.setItem('virada', m); } catch { /* sem armazenamento, vale até recarregar */ } } };
function turned(m, fr) {
  const t = m === now() && +today().slice(8) <= 10 && seen.get() !== m && E.turnover(calc, m); if (!t) return '';
  const li = (name, v, c = '') => (v ? `<li><span>${name}</span><b class="${c}">${fmt(v)}</b></li>` : '');
  return `<section class="turn"><h2>${cap(mLong(E.addM(m, -1)).split(' ')[0])} terminou</h2><ul class="facts">${li('Sobrou nos potes e continua neles', t.kept)}${li('Estouro que saiu do dinheiro livre', t.cash, 'miss')}${li('Estouro que ficou no cartão', t.card, 'miss')}${li('Livre para distribuir agora', Math.max(0, fr))}</ul><button class="ghost" data-do="turned">Entendi</button></section>`;
}

const invTitle = { open: 'aberta', closed: 'fechada', late: 'vencida em aberto', past: 'paga', future: 'futura' };
function bill() {
  const a = S.accounts[ui.card]; if (!a) { ui.tab = 'mes'; return mes(); }
  const c = E.cardStatus(S, calc, ui.card, today()), [c1, c2] = cardColors(a.name, a.ord || 0), sel = ui.inv || c.next.inv;
  const i = c.list.find((x) => x.inv === sel) || { inv: sel, total: 0, open: 0, paid: 0, items: [], due: E.dueDate(a, sel), close: E.closeDate(a, sel), status: 'future' };
  const isNext = i.inv === c.next.inv, act2 = (ic, t, at) => `<button ${at}>${icon(ic)}${t}</button>`;
  return band(`<div class="pivot"><button data-do="tab" data-v="mes" class="bk" aria-label="Voltar ao mês">${icon('left')}</button><button aria-current="page">${esc(a.name)}</button></div>${horizon(sel, [c.list], 'inv')}
<div class="free"><div><p>${isNext ? (c.missing ? 'Falta separar' : 'Fatura coberta') : `Fatura ${invTitle[i.status]}`}</p>${big(isNext ? c.missing || c.toPay : i.total)}<p class="sm">${isNext ? `${fmt(Math.min(c.set, c.toPay))} separados de ${fmt(c.toPay)}. ` : ''}Vence ${dShort(i.due)}${today() < i.close ? `, fecha ${dShort(i.close)}` : ''}</p></div>${isNext ? '<button class="pour" data-do="sheet" data-v="tx" data-a="pay">Pagar</button>' : ''}</div>`, isNext ? (c.toPay ? Math.min(100, (c.set / c.toPay) * 100) * 0.8 : 80) : 8, `--band:${c2};--water:${c1}`)
    + `<div class="page"><div class="tools">${act2('envelope', 'Separar', `data-do="env" data-v="${E.cardKey(ui.card)}"`)}${act2('split', 'Parcelei', 'data-do="sheet" data-v="refi"')}${act2('percent', 'Juros', 'data-do="sheet" data-v="tx" data-a="interest"')}${act2('check', 'Conferir', 'data-do="sheet" data-v="check"')}</div>
${isNext && c.rolled ? `<p class="alert">${icon('warn')}<span>Inclui ${fmt(c.rolled)} de fatura vencida em aberto</span></p>` : ''}
<section><h2>Fatura de ${mLong(i.inv)}<span>${fmt(i.total)}</span></h2><ul class="lines">${i.items.slice().reverse().map((l) => txRow(l.tx, { v: l.out, cat: l.cat, sub: `${dShort(l.date)}${l.n > 1 ? `, parcela ${l.k} de ${l.n}` : ''}` })).join('') || '<li class="none">Nada lançado</li>'}</ul></section>
<ul class="facts"><li><span>Dívida até a fatura aberta</span><b>${fmt(c.owed)}</b></li><li><span>Parcelas depois dela</span><b>${fmt(c.future)}</b></li>${c.uncovered ? `<li><span>Dívida sem dinheiro separado</span><b class="miss">${fmt(c.uncovered)}</b></li>` : ''}${c.spare ? `<li><span>Separado a mais</span><b>${fmt(c.spare)}</b></li>` : ''}</ul></div>`;
}

const KIND = { start: 'Saldo inicial', adjust: 'Ajuste', income: 'Renda', transfer: 'Transferência' };
const KTILE = { start: ['bank', 'gray'], adjust: ['check', 'gray'], income: ['down', 'mint'], transfer: ['swap', 'blue'] };
function txRow(t, o = {}) {
  const card = S.accounts[t.acc]?.type === 'card', parts = t.split?.length;
  const v = o.v ?? (t.kind === 'expense' || t.kind === 'transfer' || (card && (t.kind === 'start' || t.kind === 'adjust')) ? -t.v : t.v);
  const sub = o.sub ?? [S.accounts[t.acc]?.name, t.kind === 'transfer' ? 'para ' + S.accounts[t.to]?.name : KIND[t.kind] ? '' : parts ? `${parts} potes` : catName(t.cat), t.n > 1 ? `${t.n}x` : '', t.note].filter(Boolean).join(', ');
  const main2 = row({ ic: KTILE[t.kind] ? mark(...KTILE[t.kind]) : seal(o.cat || (parts ? t.split[0].cat : t.cat) || E.NONE), name: esc(t.desc || KIND[t.kind] || catName(t.cat)), sub: esc(sub), val: `<span class="${t.kind === 'income' ? 'good' : ''}">${t.kind === 'income' ? '+' : ''}${num(v)}</span>`, attr: `data-do="sheet" data-v="tx" data-a="${t.id}"` });
  return o.clr ? main2.replace('</li>', `<button class="clr" data-do="clr" data-v="${t.id}" aria-pressed="${!!t.clr}" aria-label="Conferido com o banco">${icon('check')}</button></li>`).replace('<li>', '<li class="two">') : main2;
}
function logRows() {
  const q = I.plain(ui.q);
  const l = E.txList(S).reverse().filter((t) => (!ui.acc || (ui.acc === '_' ? E.noPot(t) : t.acc === ui.acc || t.to === ui.acc))
    && (!q || I.plain([t.desc, t.note, catName(t.cat), ...(t.split || []).map((x) => catName(x.cat)), plainNum(t.v)].join(' ')).includes(q)));
  const days = {};
  for (const t of l.slice(0, 200)) (days[t.date] ||= []).push(t);
  let mm = '';
  return Object.entries(days).sort((a, b) => (a[0] < b[0] ? 1 : -1)).map(([d, ts]) => { const m = E.monthOf(d), h = m !== mm ? `<h2>${cap(mLong(m))}</h2>` : ''; mm = m; return `${h}<div class="day"><time datetime="${d}"><b>${+d.slice(8)}</b>${new Date(d + 'T12:00').toLocaleDateString('pt-BR', { weekday: 'short' }).slice(0, 3)}</time><ul class="lines">${ts.map((t) => txRow(t, { clr: true })).join('')}</ul></div>`; }).join('')
    + (l.length > 200 ? `<p class="foot">Mostrando 200 de ${l.length}. Use a busca para achar os outros.</p>` : !l.length ? '<p class="none">Nenhum lançamento encontrado</p>' : '');
}
const FREQ = { once: 'uma vez', week: 'toda semana', month: 'todo mês', year: 'todo ano' };
const recs = () => Object.entries(S.recs || {}).filter(([, r]) => r).map(([id, r]) => ({ ...r, id })).sort((a, b) => (a.next < b.next ? -1 : 1));
function log() {
  const list = recs(), chip = (k, t) => `<button data-do="acc" data-v="${k}" aria-pressed="${(ui.acc || '') === k}">${esc(t)}</button>`;
  const a = S.accounts[ui.acc];
  return band(`${pivot()}<label class="search">${icon('search')}<input id="q" aria-label="Buscar" placeholder="Nome, pote ou valor" value="${esc(ui.q)}" autocomplete="off"></label><div class="chips">${chip('', 'Tudo')}${chip('_', 'Sem pote')}${E.accList(S).map((x) => chip(x.id, x.name)).join('')}</div>${a?.type === 'cash' ? `<div class="bal"><p>Saldo<b>${fmt(E.accountBalance(S, ui.acc))}</b></p><p>Conferido<b>${fmt(E.clearedBalance(S, ui.acc))}</b></p><button data-do="sheet" data-v="rec" data-a="${ui.acc}">Conferir</button></div>` : ''}`, 6)
    + `<div class="page">${list.length && !ui.acc && !ui.q ? `<section><h2>Agendados</h2><ul class="lines">${list.map((r) => row({ ic: r.kind === 'expense' || r.kind === 'refund' ? seal(r.cat || E.NONE) : mark(...KTILE[r.kind]), name: esc(r.desc || KIND[r.kind] || catName(r.cat)), sub: `${dShort(r.next)}, ${FREQ[r.freq]}`, val: num(r.kind === 'income' || r.kind === 'refund' ? r.v : -r.v), attr: `data-do="sheet" data-v="tx" data-a="rec:${r.id}"` })).join('')}</ul></section>` : ''}<div id="rows">${logRows()}</div></div>`;
}

function more() {
  const cash = accs('cash'), total = cash.reduce((a, x) => a + E.accountBalance(S, x.id), 0), loans = Object.entries(S.loans).map(([id, l]) => ({ ...l, id }));
  const old = E.accList(S).filter((a) => a.archived), add = (t, v, a = '') => `<li><button class="item add" data-do="sheet" data-v="${v}" data-a="${a}">${icon('plus')}${t}</button></li>`;
  const debt = accs('card').map((a) => [a, E.cardStatus(S, calc, a.id, today())]);
  return band(`${pivot()}<div class="free"><div><p>Nas suas contas</p>${big(total)}</div></div>`, 22)
    + `<div class="page wide2">${block('Contas', cash.map((a) => { const v = E.accountBalance(S, a.id), d = v - E.clearedBalance(S, a.id); return row({ ic: mark('bank', 'mint'), name: esc(a.name), sub: d ? `${num(d)} a conferir` : a.checked ? `Conferida em ${dShort(a.checked)}` : '', val: num(v), attr: `data-do="open" data-v="${a.id}"` }); }).join('') + add('Conta', 'acc', 'cash'))}
${block('Cartões', debt.map(([a, c]) => row({ ic: seal(E.cardKey(a.id)), name: esc(a.name), sub: `Fecha dia ${a.close}, vence dia ${a.due}`, val: num(-(c.owed + c.future)), attr: `data-do="card" data-v="${a.id}"` })).join('') + add('Cartão', 'acc', 'card'), debt.length ? 'Toda a dívida, com as parcelas futuras.' : '')}
${block('Empréstimos', loans.map((l) => { const s = E.loanStatus(S, l); return row({ ic: seal(l.cat), name: esc(l.name), sub: `${s.left} parcelas de ${num(l.parcel)}`, val: num(-s.balance), attr: `data-do="sheet" data-v="loan" data-a="${l.id}"` }); }).join('') + add('Empréstimo', 'loan'), loans.length ? 'O saldo é uma estimativa.' : '')}
<section><h2>Ajustes</h2><div class="tools grid">${[['down', 'Importar extrato', 'data-do="sheet" data-v="import"'], ['bank', `Imposto PJ ${String(S.settings.taxPct ?? 0).replace('.', ',')}%`, 'data-do="sheet" data-v="pj"'], ['card', 'Editar contas', 'data-do="sheet" data-v="accs"'], ['doc', 'Exportar tudo', 'data-do="backup"'], ['box', 'Importar cópia', 'data-do="sheet" data-v="restore"']].map(([i, t, a]) => `<button ${a}>${icon(i)}${t}</button>`).join('')}</div><p class="foot">"Exportar tudo" gera um arquivo com contas, potes, metas e lançamentos. Com ele, "Importar cópia" traz tudo de volta.</p></section>
${old.length ? block('Encerradas', old.map((a) => row({ ic: mark('box', 'gray'), name: esc(a.name), attr: `data-do="sheet" data-v="acc" data-a="${a.id}"` })).join('')) : ''}</div>`;
}

function data() {
  const n = ui.span || 1, ms = Array.from({ length: n }, (_, i) => E.addM(now(), i - n + 1)), r = E.report(calc, ms), age = E.moneyAge(S);
  const six = E.report(calc, Array.from({ length: 6 }, (_, i) => E.addM(now(), i - 5))).flow, top = Math.max(1, ...six.flatMap((x) => [x.in, x.out]));
  const list = Object.entries(r.cats).filter(([, v]) => v > 0).sort((a, b) => b[1] - a[1]), max = list[0]?.[1] || 1;
  const goals = E.goalTotal(S, calc, now()), usual = E.usualIncome(S, calc, now());
  const cash = E.accList(S).filter((a) => a.type === 'cash').reduce((a, x) => a + E.accountBalance(S, x.id), 0), cards = accs('card').reduce((a, x) => { const c = E.cardStatus(S, calc, x.id, today()); return a + c.owed + c.future; }, 0), loans = Object.values(S.loans).reduce((a, l) => a + E.loanStatus(S, l).balance, 0);
  return band(`${pivot()}<div class="free"><div><p>Patrimônio</p>${big(cash - cards - loans)}<p class="sm">${fmt(cash)} em contas, ${fmt(cards + loans)} em dívidas</p></div></div>`, 18)
    + `<div class="page wide2"><section><h2>Gastos por pote<span>${fmt(r.total)}</span></h2><div class="chips">${[[1, 'Este mês'], [3, '3 meses'], [12, '12 meses']].map(([k, t]) => `<button data-do="span" data-v="${k}" aria-pressed="${n === k}">${t}</button>`).join('')}</div><ul class="rank">${list.map(([k, v]) => `<li style="--c:${tint(k)}"><span>${esc(catName(k))}</span><b>${num(v)}</b><i style="width:${(v / max) * 100}%"></i></li>`).join('') || '<li class="none">Nenhum gasto no período</li>'}</ul></section>
${goals ? `<section><h2>Metas e renda</h2><ul class="facts"><li><span>Suas metas pedem por mês</span><b>${fmt(goals)}</b></li><li><span>Costuma entrar por mês</span><b>${usual ? fmt(usual) : 'Sem dados'}</b></li></ul>${usual ? `<p class="foot ${goals > usual ? 'miss' : ''}">${goals > usual ? `Faltam ${fmt(goals - usual)} por mês para cumprir todas. Diminua ou adie alguma.` : `Cabem na sua renda e sobram ${fmt(usual - goals)}.`}</p>` : ''}</section>` : ''}
<section><h2>Renda e gastos</h2><div class="flow">${six.map((x) => `<div><span><i style="height:${(x.in / top) * 100}%"></i><i class="o" style="height:${(Math.max(0, x.out) / top) * 100}%"></i></span>${MES[+x.m.slice(5) - 1]}</div>`).join('')}</div><p class="foot"><i class="dot"></i>Renda <i class="dot o"></i>Gastos. Saldos iniciais não entram.</p>
<h2>Idade do dinheiro</h2><p class="age"><b>${age ?? '–'}</b> ${age === 1 ? 'dia' : 'dias'}</p><p class="foot">Quanto tempo, em média, o dinheiro fica na conta antes de ser gasto. Acima de 30, você já vive da renda do mês passado.</p></section></div>`;
}

// ---------- janelas ----------
const options = (l, sel) => l.map((x) => `<option value="${esc(x.id)}" ${x.id === sel ? 'selected' : ''}>${esc(x.name)}</option>`).join('');
const catOptions = (sel) => `<option value="">Sem pote</option>` + [...new Set(E.catList(S).map((c) => c.group))].map((g) => { const l = E.catList(S).filter((c) => c.group === g && (!c.hidden || c.id === sel)); return l.length ? `<optgroup label="${esc(g)}">${options(l, sel)}</optgroup>` : ''; }).join('');
const field = (id, label, val2 = '', attrs = '') => `<label class="f"><span>${label}</span><input id="${id}" value="${esc(val2)}" autocomplete="off" ${attrs}></label>`;
const pick = (id, label, opts, attrs = '') => `<label class="f"><span>${label}</span><select id="${id}" ${attrs}>${opts}</select></label>`;
const sw = (id, label, on, attrs = '') => `<label class="f" ${attrs}><span>${label}</span><input type="checkbox" class="sw" id="${id}" ${on ? 'checked' : ''}></label>`;
const cash$ = (id, label, v, huge) => (huge
  ? `<label class="huge"><span>${label}</span><span class="amt">R$<input id="${id}" value="${v ? esc(plainNum(v)) : ''}" inputmode="decimal" autocomplete="off" placeholder="0,00"></span></label>`
  : field(id, label, v ? plainNum(v) : '', 'inputmode="decimal" placeholder="0,00"'));
const box = (...x) => `<div class="grp">${x.join('')}</div>`;
const head = (t) => `<div class="bar"><h2>${esc(t)}</h2><button type="button" class="round" data-do="close" aria-label="Fechar">${icon('x')}</button></div>`;
const err = '<p class="err" id="err" role="alert"></p>';
const save$ = (t = 'Salvar', more2 = '') => `<div class="end"><button class="save" ${more2}>${t}</button></div>`;
const del = (x) => (x ? `<button type="button" class="ghost danger" data-do="${x[0]}">${x[1]}</button>` : '');
const note = (t) => `<p class="foot">${t}</p>`;
let cur = null;    // janela aberta: { name, arg, ... }
const val = (id) => $(id)?.value.trim() ?? '';
const amt = (id) => I.money(val(id));
const fail = (m) => { $('err').textContent = m; $('err').scrollIntoView({ block: 'center' }); };
function openSheet(name, arg, draft) {
  $('toast').hidden = true; cur = { name, arg, draft }; $('sheet').innerHTML = sheets[name](arg, draft);
  if (!$('sheet').open) $('sheet').showModal();
  if (name === 'say') $('say').focus(); else document.activeElement?.blur?.();
  $('sheet').scrollTop = 0; after[name]?.();
}
const closeSheet = () => { if ($('sheet').open) $('sheet').close(); };
$('sheet').addEventListener('close', () => { cur = null; $('sheet').innerHTML = ''; });
$('sheet').addEventListener('click', (e) => { if (e.target === $('sheet')) closeSheet(); });

const lineOf = (t) => ({ expense: 'Gasto', income: 'Renda', transfer: 'Transferência', refund: 'Estorno' })[t.kind];
const sheets = {
  // Uma frase vira lançamento: a pessoa vê o que foi entendido antes de confirmar.
  say: () => `<form data-submit="say">${head('O que aconteceu?')}<input id="say" class="say" aria-label="Descreva o lançamento" placeholder="tênis 600 em 6x nubank" autocomplete="off" enterkeyhint="done"><div id="got" class="got" aria-live="polite"></div>${err}${save$('Lançar')}<button type="button" class="ghost" data-do="byhand">Preencher campo a campo</button></form>`,
  tx(arg, draft) {
    const rec = arg?.startsWith?.('rec:') ? S.recs[arg.slice(4)] : null, old = rec ? { ...rec, date: rec.next } : S.tx[arg];
    let t = { ...TX, date: today(), acc: (accs('card')[0] || accs()[0])?.id, ...draft, ...old };
    if (arg === 'pay') { const c = E.cardStatus(S, calc, ui.card, today()); t = { ...t, kind: 'transfer', acc: accs('cash')[0]?.id, to: ui.card, v: c.toPay, desc: 'Pagamento da fatura' }; }
    if (arg === 'interest') t = { ...t, acc: ui.card, cat: S.cats.jur ? 'jur' : null, desc: 'Juros' };
    cur.kind = t.kind; cur.t = t; cur.rec = rec;
    const fixed = t.kind === 'start' || t.kind === 'adjust';
    const seg = [['expense', 'Gasto'], ['income', 'Renda'], ['transfer', 'Transferir'], ['refund', 'Estorno']].filter(([k]) => !rec || k === t.kind);
    return `<form data-submit="tx">${head(rec ? 'Agendado' : old ? 'Editar' : 'Novo lançamento')}
${fixed ? note(`${KIND[t.kind]} de ${esc(S.accounts[t.acc]?.name)}`) : rec ? '' : `<div class="seg" id="seg">${seg.map(([k, n]) => `<button type="button" data-do="kind" data-v="${k}" aria-pressed="${k === t.kind}">${n}</button>`).join('')}</div>`}
<div id="fields">${txFields(t)}</div>${err}${old && !rec && t.kind === 'expense' ? '<button type="button" class="ghost" data-do="giveback">Estornar esta compra</button>' : ''}${del(old && ['deltx', rec ? (rec.freq === 'once' ? 'Apagar agendamento' : 'Parar de repetir') : 'Apagar lançamento'])}${save$()}</form>`;
  },
  env(key) {
    const m = ui.month, c = calc.months[m]?.cats[key] || {}, isCard = key.startsWith('card:'), cat = S.cats[key], fr = E.free(calc, m);
    const st = isCard && m === now() ? E.cardStatus(S, calc, key.slice(5), today()) : null;
    const need = isCard ? st?.missing || 0 : cat ? needOf({ ...cat, id: key }, m).need : 0, lack = Math.max(0, -(c.avail || 0)), used = cat?.target ? needOf({ ...cat, id: key }, m).used || 0 : 0;
    const base = (c.carry || 0) + (isCard ? c.funded || 0 : c.inflow || 0), pot = base + (c.assigned || 0), spent = Math.max(0, c.spent || 0), goal = isCard ? (st ? st.toPay + spent : 0) : cat?.target?.cap || cat?.target?.v || 0;
    const hole = isCard ? need : lack, from = hole ? [...(fr > 0 ? [{ key: '', v: fr }] : []), ...E.sources(S, calc, m, key)] : [];
    Object.assign(cur, { base, spent, goal, free: fr, was: c.assigned || 0, max: Math.max(goal, pot, spent, base + 10000) * 1.2 });
    const acts = E.txList(S).flatMap((t) => (t.kind === 'expense' || t.kind === 'refund' ? E.expand(t, S.accounts).filter((l) => l.m === m && l.cat === key) : []));
    const others = [...cats().map((x) => ({ id: x.id, name: x.name })), ...accs('card').map((a) => ({ id: E.cardKey(a.id), name: 'Fatura ' + a.name }))].filter((x) => x.id !== key);
    return `<form data-submit="env" style="--c:${tint(key)}">${head(envName(key))}
<div class="potv"><div id="vessel" class="vessel" role="slider" tabindex="0" aria-label="Nível do pote" aria-valuemin="0"><i id="lv"></i>${spent ? `<u style="height:${(spent / cur.max) * 100}%"></u>` : ''}${goal ? `<s style="bottom:${(goal / cur.max) * 100}%"></s>` : ''}</div>
<div class="side">${cash$('assign', `Distribuído em ${mLong(m)}`, c.assigned, true)}<ul class="facts"><li><span>Veio de antes</span><b>${num(base)}</b></li><li><span>${isCard ? 'Pago' : 'Gasto'}</span><b>${num(c.spent || 0)}</b></li><li><span>Disponível</span><b id="av"></b></li><li><span>Livre no mês</span><b id="fr"></b></li></ul></div></div>
${note(`Arraste o nível ou digite. ${spent ? 'A parte listrada já saiu. ' : ''}${goal ? `O traço é a ${isCard ? 'fatura' : 'meta'}: ${fmt(goal)}.` : ''}`)}
${used ? `<p class="foot">Já saíram ${fmt(used)} do que você juntou para esta meta. Se não foi para ela, peça esse valor de novo.</p><button type="button" class="ghost" data-do="again">Repor o que saiu</button>` : ''}${need ? `<div class="pair"><button type="button" class="ghost" data-do="fill" data-v="${need}">Completar com ${fmt(need)}</button></div>` : ''}${err}
${from.length ? `<h3>Cobrir os ${fmt(hole)} que faltam</h3>${box(pick('cvfrom', 'Tirar de', from.map((x) => `<option value="${esc(x.key)}">${x.key ? esc(catName(x.key)) : 'Dinheiro livre'}: ${num(x.v)}${x.locked ? ' (já tem compromisso)' : ''}</option>`).join('')))}<button type="button" class="ghost" data-do="cover" data-v="${hole}">Cobrir</button>` : ''}
<h3>Passar para outro pote</h3>${box(cash$('mv', 'Valor'), pick('mvto', 'Para', options(others)))}<button type="button" class="ghost" data-do="move">Mover</button>
${cat?.note ? `<h3>Anotação</h3><p class="memo">${esc(cat.note)}</p>` : ''}
${acts.length ? `<h3>Gastos do mês</h3><ul class="lines">${acts.map((l) => txRow(l.tx, { v: -l.out, cat: key, sub: `${dShort(l.date)}, ${S.accounts[l.acc]?.name}${l.n > 1 ? `, parcela ${l.k} de ${l.n}` : ''}` })).join('')}</ul>` : ''}
${cat ? `<div class="tools">${cat.target ? `<button type="button" data-do="snooze">${icon('left')}${cat.snooze === m ? 'Retomar meta' : 'Adiar meta'}</button>` : ''}<button type="button" data-do="up">${icon('up')}Subir</button><button type="button" data-do="editcat">${icon('tag')}Editar pote</button></div>` : ''}${save$()}</form>`;
  },
  cat(id) {
    const c = S.cats[id] || { name: '', group: S.groups?.[0] || 'Geral', words: '' }, t = c.target || { t: '', v: 0, by: E.addM(now(), 6), rep: null };
    const groups = [...new Set([...(S.groups || []), ...E.catList(S).map((x) => x.group)])], ic = catIcon(id, c);
    cur.icon = c.icon || null;
    return `<form data-submit="cat">${head(id ? 'Editar pote' : 'Novo pote')}
<div class="icons" role="group" aria-label="Ícone">${Object.keys(CATICONS).map((k) => `<button type="button" data-do="icon" data-v="${k}" aria-label="Ícone ${k}" aria-pressed="${k === ic}">${mark(k, CATICONS[k])}</button>`).join('')}</div>
${box(field('cname', 'Nome', c.name, 'placeholder="Mercado"'), pick('cgroup', 'Grupo', groups.map((g) => `<option ${g === c.group ? 'selected' : ''}>${esc(g)}</option>`).join('') + '<option value="+">Novo grupo…</option>'), `<div id="newg" hidden>${field('cnew', 'Nome do grupo')}</div>`)}
${box(pick('ct', 'Meta', [['', 'Sem meta'], ['month', 'Guardar todo mês'], ['refill', 'Completar até'], ['by', 'Juntar até uma data']].map(([k, n]) => `<option value="${k}" ${k === t.t ? 'selected' : ''}>${n}</option>`).join('')), `<div id="goal" ${t.t ? '' : 'hidden'}>${cash$('cv', 'Valor', t.v)}</div>`, `<div id="goalcap" ${t.t === 'month' ? '' : 'hidden'}>${cash$('ccap', 'Parar quando juntar', t.cap)}</div>`, `<div id="goalby" ${t.t === 'by' ? '' : 'hidden'}>${field('cby', 'Até o mês', t.by || E.addM(now(), 6), 'type="month"')}${sw('crep', 'Repete todo ano', t.rep)}${sw('cbal', 'Repor o que sair antes da data', t.bal)}</div>`)}
<p class="foot" id="chelp">${GOAL[t.t] || ''}</p>
${reserve(t)}
${box(field('cwords', 'Palavras', c.words || '', 'placeholder="padaria, feira"'), field('cnote', 'Anotação', c.note || '', 'placeholder="Opcional"'))}${note('Lançamentos com estas palavras caem neste pote. Separe por vírgula.')}${err}${del(id && !loanOf(id) && id !== S.settings.taxCat && ['delcat', 'Remover pote'])}${save$()}</form>`;
  },
  accs: () => `<form>${head('Editar contas')}<ul class="lines">${accs().map((a) => row({ ic: a.type === 'card' ? seal(E.cardKey(a.id)) : mark('bank', 'mint'), name: esc(a.name), attr: `data-do="sheet" data-v="acc" data-a="${a.id}"` })).join('')}</ul></form>`,
  acc(arg) {
    const old = S.accounts[arg], type = old?.type || arg, a = old || { name: '', close: '', due: '' }, isCard = type === 'card';
    cur.type = type;
    return `<form data-submit="acc">${head(old ? old.name : isCard ? 'Novo cartão' : 'Nova conta')}
${old ? '' : banks(isCard, [], 'bank')}
${box(field('aname', 'Nome', a.name, `placeholder="${isCard ? 'Nubank' : 'Nubank conta'}"`), isCard ? field('aclose', 'Dia do fechamento', a.close, 'inputmode="numeric" placeholder="1 a 31"') + field('adue', 'Dia do vencimento', a.due, 'inputmode="numeric" placeholder="1 a 31"') : '')}
${old ? '' : isCard ? `${box(cash$('aprev', 'Fatura fechada a pagar', 0), cash$('aopen', 'Fatura aberta até agora', 0))}${note('Informe só o total e as compras anteriores a hoje não entram de novo ao importar. Se quiser ver compra por compra, deixe os dois em branco e importe as faturas. Lançando à mão uma compra parcelada em andamento, não inclua a parcela dela aqui.')}`
    : box(field('adate', 'Começar em', today(), `type="date" max="${today()}"`), cash$('abal', 'Saldo nesse dia', 0), sw('aneg', 'Está no cheque especial'))}${note('Começando no meio do mês, use hoje e o saldo de agora. Se quiser ver o mês inteiro, use o dia 1, com o saldo do começo daquele dia, e importe o extrato desde então.')}
${err}${del(old && ['arch', old.archived ? 'Reabrir' : 'Encerrar'])}${save$()}</form>`;
  },
  rec(arg) {
    const wait = E.txList(S).filter((t) => !t.clr && t.kind !== 'start' && t.kind !== 'adjust' && (t.acc === arg || t.to === arg) && t.date <= today());
    return `<form data-submit="rec">${head('Conferir ' + S.accounts[arg].name)}${cash$('rbal', 'Saldo no banco agora', 0, true)}${sw('rneg', 'Saldo negativo', false, 'style="border-radius:16px"')}${note(`No app: ${fmt(E.clearedBalance(S, arg))} já conferidos. Marque abaixo o que já aparece no banco.`)}
<ul class="lines">${wait.map((t) => `<li class="imp"><input type="checkbox" data-clr="${t.id}" checked aria-label="Já está no banco"><span class="name">${esc(t.desc || KIND[t.kind] || catName(t.cat))}<small>${dShort(t.date)}</small></span><span>${num(t.to === arg || t.kind === 'income' || t.kind === 'refund' ? t.v : -t.v)}</span></li>`).join('') || '<li class="none">Tudo já está conferido</li>'}</ul><p id="rdiff" class="foot"></p>${err}${save$('Concluir')}</form>`;
  },
  loan(id) {
    const l = S.loans[id] || {};
    return `<form data-submit="loan">${head(id ? l.name : 'Novo empréstimo')}${box(field('lname', 'Nome', l.name, 'placeholder="Faculdade"'), cash$('lparcel', 'Valor da parcela', l.parcel), field('lleft', 'Parcelas que faltam', id ? E.loanStatus(S, l).left : '', 'inputmode="numeric" placeholder="0"'), field('lday', 'Dia do vencimento', l.day, 'inputmode="numeric" placeholder="1 a 31"'), field('lrate', 'Juros ao mês, em %', l.rate ? String(l.rate).replace('.', ',') : '', 'inputmode="decimal" placeholder="0"'))}
${note(`${id ? 'O app conta as parcelas pelo total gasto neste pote em cada mês. ' : 'Vou criar um pote com a parcela como meta mensal. '}O saldo é estimado pela tabela Price; o valor do contrato pode variar.`)}${err}${del(id && ['delloan', 'Remover'])}${save$()}</form>`;
  },
  check() {
    const i = E.cardStatus(S, calc, ui.card, today()).next;
    return `<form data-submit="check">${head('Conferir fatura')}${cash$('ctotal', 'Total que aparece no banco', 0, true)}${note(`No app, a fatura que vence em ${dShort(i.due)} soma ${fmt(i.total)}. Se for diferente, o melhor é achar o lançamento que falta. Ao salvar, crio um ajuste com a diferença, sem pote.`)}${err}${save$()}</form>`;
  },
  refi() {
    const c = E.cardStatus(S, calc, ui.card, today());
    return `<form data-submit="refi">${head('Parcelei a fatura')}${cash$('rv', 'Valor parcelado pelo banco', c.toPay, true)}${box(field('rn', 'Número de parcelas', '', 'inputmode="numeric" placeholder="0"'), cash$('rp', 'Valor de cada parcela', 0))}<p id="rsum" class="foot miss"></p>${note('Esse valor sai da fatura atual e as parcelas novas entram nas próximas.')}${err}${save$()}</form>`;
  },
  pj: () => `<form data-submit="pj">${head('Imposto da PJ')}${box(field('pct', 'Separar de cada recebimento, em %', String(S.settings.taxPct ?? 0).replace('.', ','), 'inputmode="decimal"'))}${note('Inclua imposto e contador. Confirme a porcentagem com seu contador: depende do regime da empresa. Só vale para os próximos recebimentos.')}${err}${save$()}</form>`,
  import() {
    if (!E.accList(S).length) return `<form>${head('Importar')}${note('Cadastre primeiro a conta ou o cartão.')}</form>`;
    return `<form data-submit="import">${head('Importar')}${box(pick('iacc', 'Conta ou cartão', options(accs(), cur.acc)))}<label class="file">${icon('down')}<span id="fname">Escolher arquivo OFX, CSV ou JSON</span><input type="file" id="ifile" accept=".ofx,.csv,.txt,.json,text/csv,application/json"></label>
<details class="paste"><summary>Colar JSON</summary><textarea id="ipaste" aria-label="JSON com os lançamentos" rows="5" spellcheck="false" autocapitalize="off" placeholder="Cole aqui"></textarea><button type="button" class="ghost" data-do="paste">Ler</button>
${note('Só data e valor são obrigatórios. "conta" e "pote" usam os nomes do app; sem "conta", vale a escolhida acima. Em "parcelas", o valor é o total da compra.')}<pre>${esc(JSON.stringify([{ data: today(), valor: 85.9, descricao: 'Padaria', conta: accs()[0].name, pote: cats()[0]?.name }, { data: today(), valor: 600, descricao: 'Tênis', conta: (accs('card')[0] || accs()[0]).name, parcelas: 6 }], null, 1))}</pre></details><div id="irows"></div>${err}${save$('Importar', 'id="igo" disabled')}</form>`;
  },
  restore: () => `<form data-submit="restore">${head('Importar cópia')}<label class="file">${icon('doc')}<span id="fname">Escolher o arquivo exportado</span><input type="file" id="rfile" accept=".json,application/json"></label><p class="foot" id="rinfo" role="status"></p>${ready() ? box(sw('rall', 'Apagar o que não está na cópia', false)) + note('Desligado, os itens da cópia substituem os atuais e o que você criou depois continua. Ligado, o app fica igual ao dia da cópia.') : ''}${err}${save$('Importar')}</form>`,
  auto(kind) {
    kind ||= 'need'; cur.plan = kind === 'need' ? E.autoAssign(S, ui.month, today()) : kind === 'fix' ? E.takeBack(S, calc, ui.month, today()) : E.assignLike(S, calc, ui.month, kind);
    const l = Object.entries(cur.plan), fix = kind === 'fix'; cur.sign = Object.fromEntries(l.map(([k, v]) => [k, v < 0 ? -1 : 1]));
    const goals = E.goalTotal(S, calc, ui.month, now()), usual = E.usualIncome(S, calc, now());
    return `<form data-submit="auto">${head(fix ? 'Corrigir' : 'Distribuir')}${fix ? '' : `<div class="chips">${[['need', 'O que falta'], ['last', 'Como mês passado'], ['spent', 'Gasto do mês passado'], ['avg', 'Média de gasto'], ['zero', 'Zerar']].map(([k, t]) => `<button type="button" data-do="sheet" data-v="auto" data-a="${k}" aria-pressed="${k === kind}">${t}</button>`).join('')}</div>`}
${note({ fix: `Você distribuiu ${fmt(-E.free(calc, ui.month))} a mais do que tem. Estes potes são os que fazem menos falta; mude o que quiser.`, need: 'Primeiro os potes no vermelho, depois o que vence antes: agendados, empréstimos, faturas e metas com data. As outras metas vêm no fim. Nunca passa do dinheiro livre.', last: 'Repete o que você distribuiu no mês passado.', spent: 'Distribui o que cada pote gastou no mês passado.', avg: 'Usa a média de gasto dos últimos 3 meses.', zero: 'Tira tudo o que foi distribuído neste mês.' }[kind])}
${l.length ? `<ul class="lines">${l.map(([k, v]) => `<li class="item">${seal(k)}<span class="name">${esc(envName(k))}${v < 0 ? '<small>Sai deste pote</small>' : ''}</span><span class="val plan">${v < 0 ? '−' : '+'}<input data-plan="${esc(k)}" aria-label="${v < 0 ? 'Tirar de' : 'Pôr em'} ${esc(envName(k))}" inputmode="decimal" autocomplete="off" placeholder="0,00" value="${plainNum(Math.abs(v))}"></span></li>`).join('')}</ul><p class="foot" id="psumm" role="status"></p>${!fix && usual && goals > usual ? note(`Suas metas pedem ${fmt(goals)} por mês e costumam entrar ${fmt(usual)}. Vale diminuir alguma.`) : ''}${err}${save$('Distribuir', 'id="pgo"')}` : note(fix ? 'Nenhum pote tem dinheiro para devolver. Quando entrar renda, ela cobre a diferença.' : 'Nada a mudar agora. Crie metas nos potes para o app saber quanto cada um precisa.')}</form>`;
  },
};
const GOAL = { month: 'Pede o valor cheio todo mês e o dinheiro vai acumulando. Para uma reserva, diga também o total: ao chegar nele, a meta para de pedir.', refill: 'Pede só o que falta para voltar ao valor.', by: 'Divide o que falta pelos meses até a data. Se você paga em partes antes do prazo, deixe "Repor" desligado.' };
// Reserva: 3 ou 6 meses do gasto de um mês comum.
const reserve = (t) => { const v = E.usualCost(S, calc, now()); return v ? `<div class="pair two" id="capidea" ${t.t === 'month' ? '' : 'hidden'}>${[3, 6].map((n) => `<button type="button" class="ghost" data-do="cap" data-v="${n * v}">${n} meses de gastos: ${fmt(n * v)}</button>`).join('')}</div>` : ''; };
const loanOf = (cat) => Object.values(S.loans).some((l) => l.cat === cat);

function txFields(t) {
  const k = t.kind, card = S.accounts[t.acc]?.type === 'card', all = E.accList(S).filter((a) => !a.archived || a.id === t.acc || a.id === t.to);
  const cashAcc = all.filter((a) => a.type === 'cash'), buying = k === 'expense' || k === 'refund';
  let h = cash$('v', k === 'expense' && t.n > 1 ? 'Valor total da compra' : 'Valor', Math.abs(t.v || 0), true);
  const date = field('date', cur.rec && cur.rec.freq !== 'once' ? 'Próxima vez' : 'Data', t.date, 'type="date"');
  const memo = field('note', 'Observação', t.note, 'placeholder="Opcional"'), once = !cur.rec || cur.rec.freq === 'once';
  if (k === 'start' || k === 'adjust') return h + box(date, sw('neg', 'Valor negativo', t.v < 0), memo);
  const f = [field('desc', k === 'income' ? 'De onde veio' : 'Descrição', t.desc, 'placeholder="Opcional"')];
  if (buying && !t.split) f.push(pick('cat', 'Pote', catOptions(t.cat) + (k === 'expense' && once ? '<option value="+">Dividir em vários potes…</option>' : '')));
  if (k === 'transfer') f.push(pick('acc', 'De', options(cashAcc, t.acc)), pick('to', 'Para', options(all, t.to)));
  else f.push(pick('acc', k === 'income' ? 'Entrou em' : 'Conta ou cartão', options(k === 'income' ? cashAcc : all, t.acc)));
  h += box(...f, date);
  if (buying && t.split) h += `<h3>Dividir em potes</h3>${box(...t.split.map((p, i) => `<div class="f part"><select id="sc${i}" aria-label="Pote da parte ${i + 1}">${catOptions(p.cat)}</select><input id="sv${i}" aria-label="Valor da parte ${i + 1}" inputmode="decimal" placeholder="0,00" value="${p.v ? plainNum(p.v) : ''}"></div>`))}<p id="left" class="foot"></p><div class="pair two"><button type="button" class="ghost" data-do="addpart">Mais um pote</button><button type="button" class="ghost" data-do="unsplit">Não dividir</button></div>`;
  if (buying && card) {
    const c = S.accounts[t.acc], auto = E.invoiceOf(c, t.date || today()), sel = t.inv || auto;
    const opts = [...new Set([-1, 0, 1].map((d) => E.addM(auto, d)).concat(sel))].sort();
    if (once) h += box(field('n', k === 'expense' ? 'Parcelas' : 'Parcelas da compra', t.n || 1, 'inputmode="numeric"') + field('first', k === 'expense' ? 'Começar na parcela' : 'Quantas já caíram, com a deste mês', t.first || 1, 'inputmode="numeric"'),
      pick('inv', 'Fatura', opts.map((o) => `<option value="${o}" ${o === sel ? 'selected' : ''}>Vence ${dShort(E.dueDate(c, o))}</option>`).join(''), `data-auto="${auto}"`)) + '<p id="psum" class="foot"></p>';
  }
  if (k === 'income') h += box(sw('pj', 'Veio da PJ', t.tax), `<div id="pjrow" ${t.tax ? '' : 'hidden'}>${cash$('tax', 'Separar para impostos', t.tax)}</div>`);
  if (k !== 'refund' && !t.split && (cur.rec || !S.tx[cur.arg])) h += box(pick('freq', 'Repetir', [cur.rec ? ['once', 'Uma vez'] : ['', 'Não repete'], ['week', 'Toda semana'], ['month', 'Todo mês'], ['year', 'Todo ano']].map(([x, n]) => `<option value="${x}" ${x === (t.freq || '') ? 'selected' : ''}>${n}</option>`).join('')));
  return h + box(memo);
}
function readTx() {
  const t = { ...cur.t, kind: cur.kind }, neg = $('neg')?.checked;
  t.v = (amt('v') || 0) * (neg ? -1 : 1);
  for (const f of ['desc', 'note', 'date', 'acc', 'to', 'cat']) if ($(f)) t[f] = val(f) || (f === 'desc' || f === 'note' ? '' : null);
  if (t.cat === '+') t.cat = null;
  if (t.split) t.split = t.split.map((p, i) => ({ cat: val('sc' + i) || null, v: amt('sv' + i) || 0 }));
  if (!['expense', 'refund'].includes(t.kind)) t.split = null;
  if ($('freq')) t.freq = val('freq');
  t.n = $('n') ? parseInt(val('n')) || 1 : 1; t.first = $('first') ? parseInt(val('first')) || 1 : 1;
  t.inv = $('inv') && val('inv') !== $('inv').dataset.auto ? val('inv') : ['start', 'adjust'].includes(t.kind) ? t.inv : null;
  t.tax = $('pj')?.checked ? amt('tax') || 0 : 0; t.taxCat = t.tax ? S.settings.taxCat : null;
  return t;
}
function txHint() {
  if ($('left')) { const t = readTx(), d = t.v - t.split.reduce((a, p) => a + p.v, 0); $('left').textContent = d ? (d > 0 ? `Falta dividir ${fmt(d)}` : `Passou ${fmt(-d)}`) : 'Tudo dividido'; $('left').className = 'foot' + (d ? ' miss' : ''); }
  if (!$('psum')) return;
  const t = readTx();
  if (t.kind === 'refund') { $('psum').textContent = t.n > 1 ? 'Informe o valor total da compra. O que já caiu volta agora para o pote; as parcelas que ainda viriam são canceladas mês a mês.' : ''; return; }
  $('psum').textContent = t.v && t.n > 1 && t.n <= 48 ? `${t.n} parcelas de ${fmt(E.parcels(t.v, t.n)[1])}. Cada mês do orçamento recebe só a sua.` : '';
}
const redraw = (t) => { cur.t = t; $('fields').innerHTML = txFields(t); txHint(); };
// Pote grande: arrastar o nível muda o valor distribuído.
function level() {
  const a = val('assign') ? amt('assign') || 0 : 0, pot = cur.base + a, av = pot - cur.spent, fr = cur.free - (a - cur.was);
  $('lv').style.height = `${Math.max(0, Math.min(100, (pot / cur.max) * 100))}%`;
  $('av').textContent = num(av); $('av').className = av < 0 ? 'miss' : ''; $('fr').textContent = num(fr); $('fr').className = fr < 0 ? 'miss' : '';
  $('vessel').setAttribute('aria-valuenow', Math.round(pot / 100)); $('vessel').setAttribute('aria-valuemax', Math.round(cur.max / 100)); $('vessel').setAttribute('aria-valuetext', fmt(pot));
}
function vessel() {
  const el = $('vessel'), step = cur.max > 200000 ? 5000 : cur.max > 50000 ? 1000 : 500;
  const set = (a) => { $('assign').value = a ? plainNum(a) : ''; level(); };
  const to = (e) => { const b = el.getBoundingClientRect(), pot = Math.max(0, Math.min(1, (b.bottom - e.clientY) / b.height)) * cur.max; set(Math.round((pot - cur.base) / step) * step); };
  el.onpointerdown = (e) => { el.setPointerCapture(e.pointerId); el.classList.add('drag'); to(e); };
  el.onpointermove = (e) => { if (el.hasPointerCapture(e.pointerId)) to(e); };
  el.onpointerup = el.onpointercancel = () => el.classList.remove('drag');
  el.onkeydown = (e) => { const d = { ArrowUp: 1, ArrowRight: 1, ArrowDown: -1, ArrowLeft: -1 }[e.key]; if (d) { e.preventDefault(); set((amt('assign') || 0) + d * step); } };
  level();
}
function heard() {
  const text = val('say'), t = text ? I.parseText(S, text, today()) : null; cur.t = t;
  const chip = (x, miss) => `<span class="${miss ? 'miss' : ''}">${x}</span>`;
  $('got').innerHTML = !t ? '' : [chip(lineOf(t)), t.v ? chip(fmt(t.v)) : chip('Qual valor?', 1), t.n > 1 && t.v ? chip(`${t.n}x de ${fmt(E.parcels(t.v, t.n)[1])}`) : '', chip(esc(S.accounts[t.acc]?.name)), t.kind === 'expense' ? chip(esc(catName(t.cat)), !t.cat) : '', chip(t.date === today() ? 'hoje' : dShort(t.date))].join('');
}
function recDiff() {
  if (!$('rbal')) return 0;
  const on = [...document.querySelectorAll('[data-clr]')].filter((x) => x.checked).map((x) => S.tx[x.dataset.clr]);
  const sum = E.clearedBalance(S, cur.arg) + on.reduce((a, t) => a + (t.to === cur.arg || t.kind === 'income' || t.kind === 'refund' ? t.v : -t.v), 0);
  const bank = (amt('rbal') || 0) * ($('rneg').checked ? -1 : 1), d = bank - sum;
  $('rdiff').textContent = val('rbal') ? (d ? `Diferença de ${fmt(d)}. Se concluir assim, crio um ajuste.` : 'Bateu com o banco.') : ''; $('rdiff').className = 'foot' + (d ? ' miss' : '');
  return d;
}
// Soma o que está nos campos de Distribuir. Devolve null se algum valor não dá para entender.
function readPlan() {
  const plan = {}; let bad = false;
  for (const x of document.querySelectorAll('[data-plan]')) { const v = x.value.trim() ? I.money(x.value) : 0; if (v === null || v < 0) bad = true; else if (v) plan[x.dataset.plan] = v * cur.sign[x.dataset.plan]; }
  if ($('psumm')) {
    const sum = Object.values(plan).reduce((a, b) => a + b, 0), left = E.free(calc, ui.month) - sum;
    $('psumm').textContent = left < 0 ? `Ainda passa ${fmt(-left)} do que você tem.` : `Continuam livres ${fmt(left)}.`; $('psumm').className = 'foot' + (left < 0 ? ' miss' : '');
    $('pgo').textContent = sum >= 0 ? `Distribuir ${fmt(sum)}` : `Devolver ${fmt(-sum)}`; $('pgo').disabled = !Object.keys(plan).length;
  }
  return bad ? null : plan;
}
const after = { auto: readPlan, tx: txHint, env: vessel, import() { cur.rows = null; } };

// ---------- salvar ----------
// Agendado: guarda o modelo; se a data já chegou, o primeiro lançamento entra na hora.
function repeat(t) {
  const id = cur.rec ? cur.arg.slice(4) : newId(), { id: _, date, inv, ref, split, next, ...rest } = t, freq = t.freq || cur.rec?.freq || 'once', once = freq === 'once';
  if (!once && t.n > 1) return fail('Compra parcelada não pode repetir.');
  if (!once && t.split) return fail('Compra dividida não pode repetir.');
  if (!once && cur.rec && date <= today()) return fail('A próxima vez precisa ser uma data futura.');
  const recs = { [id]: JSON.parse(JSON.stringify({ ...rest, ...(once ? { inv, split } : { n: 1, first: 1, inv: null, split: null }), freq, next: date, day: cur.rec?.next === date ? cur.rec.day || +date.slice(8) : +date.slice(8), clr: false })) };
  const patch = duePatch({ recs }) || { base: { recs } }, old = !cur.rec && S.tx[cur.arg];
  if (old) for (const [k, x] of Object.entries(txPatch(cur.arg, null, old))) (patch[k] ||= { tx: {} }).tx = { ...patch[k].tx, ...x.tx };   // o lançamento virou agendado
  save(patch, !once ? 'Agendado' : date > today() ? `Agendado para ${dShort(date)}` : 'Lançado'); closeSheet();
}
const submit = {
  guide() {
    const bad = G.problem(guide); if (bad) return fail(bad);
    if (guide.step < G.STEPS.length - 1) return guideStep(guide.step + 1);
    if (Object.values(guide.give).some((x) => x.trim() && !(I.money(x) >= 0))) return fail('Há um valor que não entendi.');
    if (gSum() > 0 && gSum() > guide.view.money) return fail('Você distribuiu mais do que tem. Diminua algum valor.');
    const patch = G.finish(guide, guideDocs(), today()); guide = null; ui = { ...ui, tab: 'mes', month: now(), f: '' };
    save(patch, 'Orçamento montado'); scrollTo(0, 0);
  },
  say() {
    const t = cur.t; if (!t?.v) return fail('Escreva também o valor, como em "mercado 85".');
    save(txPatch(newId(), t), 'Lançado'); closeSheet();
  },
  rec() {
    if (!val('rbal')) return fail('Informe o saldo que aparece no banco.');
    const d = recDiff(), patch = { base: { accounts: { [cur.arg]: { checked: today() } } } };
    const add = (p) => { for (const [k, x] of Object.entries(p)) (patch[k] ||= { tx: {} }).tx = { ...patch[k].tx, ...x.tx }; };
    for (const x of document.querySelectorAll('[data-clr]')) if (x.checked) add(txPatch(x.dataset.clr, { ...S.tx[x.dataset.clr], clr: true }));
    if (d) add(txPatch(newId(), { kind: 'adjust', acc: cur.arg, v: d, date: today(), desc: 'Ajuste de conferência', clr: true }));
    save(patch, d ? 'Conta conferida, com ajuste' : 'Conta conferida'); closeSheet();
  },
  tx() {
    const t = readTx(), old = S.tx[cur.arg], id = old ? cur.arg : newId(), card = S.accounts[t.acc]?.type === 'card';
    if (!t.v && t.kind !== 'start') return fail('Informe um valor maior que zero.');
    if (!/^\d{4}-\d\d-\d\d$/.test(t.date || '') || t.date < '2000') return fail('Informe a data.');
    if (!t.acc) return fail('Escolha a conta.');
    if (t.kind === 'transfer' && (!t.to || t.to === t.acc)) return fail('Escolha duas contas diferentes.');
    if (t.split && t.split.reduce((a, p) => a + p.v, 0) !== t.v) return fail('As partes precisam somar o valor total.');
    if (t.n < 1 || t.n > 48) return fail('Use de 1 a 48 parcelas.');
    if (t.first < 1 || t.first > t.n) return fail('A parcela inicial precisa estar dentro do total.');
    if (t.tax > t.v) return fail('O imposto não pode passar do valor recebido.');
    if (cur.rec || t.freq || (t.date > today() && !['start', 'adjust'].includes(t.kind))) return repeat(t);   // data futura: só entra quando chegar
    if (t.kind !== 'income' || !card) save(txPatch(id, t, old), old ? 'Alterado' : 'Lançado');
    closeSheet();
  },
  env() { const v = val('assign') ? amt('assign') : 0; if (v === null) return fail('Valor inválido.'); save({ ['m-' + ui.month]: { assigned: { [cur.arg]: v } } }, 'Pote atualizado'); closeSheet(); },
  cat() {
    const id = cur.arg || newId(), old = S.cats[cur.arg], name = val('cname'), t = val('ct'), v = amt('cv') || 0;
    const group = val('cgroup') === '+' ? val('cnew') : val('cgroup');
    if (!name || !group) return fail('Dê um nome para o pote e para o grupo.');
    if (t && v <= 0) return fail('Informe o valor da meta.');
    const top = t === 'month' && val('ccap') ? amt('ccap') : 0;
    if (top === null || top < 0) return fail('Não entendi o total a juntar.');
    if (t === 'by' && !(val('cby') >= now())) return fail('Escolha o mês atual ou um mês futuro.');
    const ended = t === 'by' && !old?.target?.rep && old?.target?.by < now();   // a data já passou: a contagem recomeça
    const keep = old?.target && old.target.t === t && !ended && old.target.since;
    const target = t ? { t, v, by: t === 'by' ? val('cby') : null, rep: t === 'by' && $('crep').checked ? 12 : null, bal: t === 'by' && $('cbal').checked, since: keep || now(), cap: top || null } : null;
    const base = { cats: { [id]: { name, group, target, icon: cur.icon, note: val('cnote'), words: I.plain(val('cwords')).replace(/\s*,\s*/g, ','), hidden: false, ord: old?.ord ?? E.catList(S).length + 50 } } };
    if (!S.groups?.includes(group)) base.groups = [...(S.groups || []), group];
    save({ base }, 'Pote salvo'); closeSheet();
  },
  acc() {
    const old = S.accounts[cur.arg], id = old ? cur.arg : newId(), name = val('aname'), isCard = cur.type === 'card';
    if (!name) return fail('Dê um nome.');
    const a = { name, type: cur.type, ord: old?.ord ?? E.accList(S).length, archived: old?.archived || false };
    const patch = { base: { accounts: { [id]: a } } }, d = today();
    const add = (t) => { const p = txPatch(newId(), { date: d, ...t, acc: id }); for (const [k, x] of Object.entries(p)) patch[k] = { tx: { ...patch[k]?.tx, ...x.tx } }; };
    if (isCard) {
      if (old) a.checked = null;
      a.close = parseInt(val('aclose')); a.due = parseInt(val('adue'));
      if (!(a.close >= 1 && a.close <= 31 && a.due >= 1 && a.due <= 31)) return fail('Informe os dias de fechamento e vencimento, de 1 a 31.');
      if (a.close === a.due) return fail('Fechamento e vencimento não podem ser no mesmo dia.');
      if (old) for (const [k, inv] of Object.entries(E.pinInvoices(S, id, a, d))) ((patch['m-' + E.monthOf(S.tx[k].date)] ||= { tx: {} }).tx[k] = { inv });
      const open = E.invoiceOf(a, d);
      if (amt('aprev') > 0) add({ kind: 'start', v: amt('aprev'), inv: E.addM(open, -1), desc: 'Fatura fechada que já existia' });
      if (amt('aopen') > 0) add({ kind: 'start', v: amt('aopen'), inv: open, desc: 'Fatura aberta que já existia' });
    } else if (old) {
      a.checked = old.checked || null;
    } else {
      // Mesmo com saldo zero: é a data daqui que diz o que o extrato já traz contado.
      const from = val('adate');
      if (!/^\d{4}-\d\d-\d\d$/.test(from) || from < '2000' || from > d) return fail('Comece hoje ou em um dia que já passou.');
      add({ kind: 'start', date: from, v: Math.abs(amt('abal') || 0) * ($('aneg').checked ? -1 : 1), desc: 'Saldo inicial' });
    }
    save(patch, 'Conta salva'); closeSheet();
  },
  loan() {
    const old = S.loans[cur.arg], id = old ? cur.arg : newId(), parcel = amt('lparcel'), left = parseInt(val('lleft')), day = parseInt(val('lday')) || 1, rate = parseFloat(val('lrate').replace(',', '.')) || 0;
    if (!val('lname') || !(parcel > 0) || !(left > 0)) return fail('Preencha nome, valor da parcela e quantas faltam.');
    if (rate < 0 || rate > 30) return fail('Confira os juros: use a taxa ao mês.');
    const cat = old?.cat || newId(), group = 'Dívidas';
    // `left` vale a partir de agora: pagamentos já lançados não descontam de novo.
    const since = old?.since || today(), total = E.loanTotal(S, { cat, parcel, rate, since, left: old?.left ?? left }, left);
    const base = { loans: { [id]: { name: val('lname'), cat, parcel, left: total, rate, day, since } },
      cats: { [cat]: { ...(old ? { name: val('lname') } : { name: val('lname'), group, words: I.plain(val('lname')), ord: 60, hidden: false }), target: { t: 'month', v: parcel, by: null, rep: null, since: S.cats[cat]?.target?.since || now() } } } };
    if (!S.groups?.includes(group)) base.groups = [...(S.groups || []), group];
    save({ base }, 'Empréstimo salvo'); closeSheet();
  },
  check() {
    const i = E.cardStatus(S, calc, ui.card, today()).next, v = amt('ctotal');
    if (v === null) return fail('Informe o total.');
    if (v !== i.total) save(txPatch(newId(), { kind: 'adjust', acc: ui.card, v: v - i.total, inv: i.inv, date: today(), desc: 'Ajuste de conferência' }), 'Ajuste criado'); else toast('A fatura bate com o banco');
    closeSheet();
  },
  refi() {
    const c = E.cardStatus(S, calc, ui.card, today()), v = amt('rv'), n = parseInt(val('rn')), p = amt('rp');
    if (!(v > 0) || v > c.toPay) return fail(`O valor parcelado precisa ficar entre zero e ${fmt(c.toPay)}.`);
    if (!(n >= 1 && n <= 48) || !(p > 0)) return fail('Informe o número e o valor das parcelas.');
    const d = today(), a = txPatch(newId(), { kind: 'adjust', acc: ui.card, v: -v, inv: c.next.inv, date: d, desc: 'Fatura parcelada' });
    const b = txPatch(newId(), { kind: 'expense', acc: ui.card, cat: S.cats.par ? 'par' : null, v: n * p, n, inv: E.addM(c.next.inv, 1), date: d, desc: 'Parcelamento de fatura' });
    const k = 'm-' + E.monthOf(d);
    save({ [k]: { tx: { ...a[k].tx, ...b[k].tx } } }, 'Fatura parcelada'); closeSheet();
  },
  pj() { const v = parseFloat(val('pct').replace(',', '.')); if (!(v >= 0 && v <= 60)) return fail('Use um valor de 0 a 60.'); save({ base: { settings: { taxPct: v } } }, 'Porcentagem salva'); closeSheet(); },
  auto() {
    const plan = readPlan(); if (!plan) return fail('Há um valor que não entendi.');
    const row = calc.months[ui.month]?.cats || {}, bad = cur.arg === 'fix' && Object.keys(plan).find((k) => -plan[k] > (row[k]?.avail || 0));
    if (bad) return fail(`${envName(bad)} só tem ${fmt(row[bad].avail)}.`);
    if (!Object.keys(plan).length) return; save(assignPatch(ui.month, plan), cur.arg === 'fix' ? 'Corrigido' : 'Dinheiro distribuído'); closeSheet();
  },
  import() {
    const patch = {}; let n = 0;
    for (const r of cur.rows || []) if (r.on && !r.block) { const [[k, x]] = Object.entries(txPatch(r.join || newId() + n, r.tx, r.join ? S.tx[r.join] : null)); n++; (patch[k] ||= { tx: {} }); Object.assign(patch[k].tx, x.tx); }
    if (!n) return fail('Nenhum lançamento selecionado.');
    save(patch, `${n} lançamentos importados`); closeSheet();
  },
  restore() {
    if (!cur.copy) return fail('Escolha o arquivo que você exportou.');
    const patch = restorePatch(store.docs(), cur.copy.docs, !!$('rall')?.checked);
    ui = { ...ui, tab: 'mes', month: now(), card: null }; save(patch, 'Cópia importada'); closeSheet();
  },
};

async function readCopy(file) {
  cur.copy = null; $('rinfo').textContent = ''; $('err').textContent = '';
  try {
    const d = JSON.parse(await file.text()), isObj = (x) => x && typeof x === 'object' && !Array.isArray(x);
    if (d.app !== 'alexmoney' || !isObj(d.docs?.base?.cats) || Object.entries(d.docs).some(([k, x]) => !/^(base|m-\d{4}-\d\d)$/.test(k) || !isObj(x))) throw 0;
    if (d.docs.base.v > 1) return fail('Esta cópia é de uma versão mais nova do app. Atualize antes de importar.');
    const live = (o) => Object.values(o || {}).filter(Boolean).length, n = Object.values(d.docs).reduce((a, x) => a + live(x.tx), 0);
    cur.copy = d; $('rinfo').textContent = `Cópia${/^\d{4}-\d\d-\d\d$/.test(d.date) ? ` de ${dShort(d.date)} de ${d.date.slice(0, 4)}` : ''}: ${live(d.docs.base.accounts)} contas, ${live(d.docs.base.cats)} potes e ${n} lançamentos.`;
  } catch { fail('Este arquivo não é uma cópia do Alexmoney.'); }
}
function readImport(text) {
  const all = I.parseFile(text);
  cur.raw = all.filter((r) => !r.bad); cur.bad = all.length - cur.raw.length; delete cur.flipSet; $('err').textContent = '';
  if (cur.raw.length) return importRows();
  cur.raw = cur.rows = null; $('irows').innerHTML = ''; $('igo').disabled = true; $('igo').textContent = 'Importar';
  fail(/"app"\s*:\s*"alexmoney"/.test(text) ? 'Isto é uma cópia do Alexmoney. Use "Importar cópia", em Contas.' : cur.bad ? 'Nenhum item tem data e valor que eu consiga ler.' : 'Não encontrei lançamentos. Use um extrato em OFX ou CSV, ou um JSON válido; PDF ainda não funciona.');
}
function importRows() {
  if (!cur?.raw) return;
  const acc = val('iacc'), card = S.accounts[acc].type === 'card';
  const loose = cur.raw.filter((r) => !r.kind), canFlip = loose.length && (card || loose[0].json);
  cur.flip = canFlip && (cur.flipSet ?? loose.filter((r) => r.v > 0).length > loose.length / 2);
  cur.rows = I.propose(S, acc, cur.raw, cur.flip, today()); cur.acc = acc;
  const sum = () => cur.rows.filter((r) => r.on).length;
  $('irows').innerHTML = `${canFlip ? box(sw('iflip', 'Gasto é valor positivo', cur.flip)) : ''}<p class="foot">${cur.rows.length} linhas, ${cur.rows.filter((r) => r.skip).length} já lançadas ou ignoradas.${cur.bad ? ` Mais ${cur.bad} sem data ou valor válido.` : ''}</p><ul class="lines">${cur.rows.map((r, i) => {
    const t = r.tx, k = t.kind, par = t.n > 1 ? E.parcels(t.v, t.n)[t.first - 1] : t.v;
    const sel = k === 'income' ? `<option value="">Renda</option><option value="pj">Renda da PJ</option>` : k === 'transfer' ? `<option>Pagamento: ${esc(S.accounts[t.to]?.name)}</option>` : catOptions(t.cat);
    return `<li class="imp"><input type="checkbox" data-imp="${i}" aria-label="Importar" ${r.on ? 'checked' : ''} ${r.block ? 'disabled' : ''}><span class="name">${esc(t.desc)}<small>${dShort(t.date)}${t.n > 1 ? `, parcela ${t.first} de ${t.n}` : ''}${t.acc !== acc ? `, ${esc(S.accounts[t.acc].name)}` : ''}${r.skip || r.warn ? `, ${esc(r.skip || r.warn)}` : ''}</small></span><span>${fmt(k === 'expense' || k === 'transfer' ? -par : par)}</span>${r.block ? '' : `<select data-impcat="${i}" aria-label="Pote">${sel}</select>`}</li>`;
  }).join('')}</ul>`;
  $('igo').disabled = !sum(); $('igo').textContent = `Importar ${sum()}`;
}

// ---------- eventos ----------
const act = {
  tab: (v) => { if (v === 'log') { ui.acc = ''; ui.q = ''; } ui.tab = v; recalc(); render(); scrollTo(0, 0); },
  month: (v) => { ui.month = v; recalc(); render(); },
  inv: (v) => { ui.inv = v; render(); },
  filter: (v) => { ui.f = v; render(); },
  span: (v) => { ui.span = +v; render(); },
  acc: (v) => { ui.acc = v; render(); },
  open: (v) => { ui.tab = 'log'; ui.acc = v; ui.q = ''; render(); scrollTo(0, 0); },
  card: (v) => { ui.card = v; ui.inv = null; ui.tab = 'bill'; render(); scrollTo(0, 0); },
  clr: (v) => { const t = S.tx[v]; save(txPatch(v, { ...t, clr: !t.clr })); },
  byhand: () => { const t = cur.t; openSheet('tx', null, t ? { ...t, v: t.v || 0 } : undefined); },
  giveback: () => openSheet('tx', null, E.refundOf(S.tx[cur.arg], S.accounts, today())),
  addpart: () => { const t = readTx(); t.split.push({ cat: null, v: Math.max(0, t.v - t.split.reduce((a, p) => a + p.v, 0)) }); redraw(t); },
  unsplit: () => { const t = readTx(); t.cat = t.split[0].cat; t.split = null; redraw(t); },
  snooze: () => { const c = S.cats[cur.arg], on = c.snooze !== ui.month; save({ base: { cats: { [cur.arg]: { snooze: on ? ui.month : null } } } }, on ? 'Meta adiada neste mês' : 'Meta retomada'); closeSheet(); },
  up: () => {
    const l = E.catList(S), c = S.cats[cur.arg], g = l.filter((x) => x.group === c.group), i = g.findIndex((x) => x.id === cur.arg);
    if (i < 1) return toast('Este pote já é o primeiro do grupo');
    [g[i - 1], g[i]] = [g[i], g[i - 1]]; const order = Object.fromEntries(g.map((x, k) => [x.id, { ord: Math.min(...g.map((y) => y.ord || 0)) + k / 100 }]));
    save({ base: { cats: order } }, 'Pote subiu uma posição'); closeSheet();
  },
  sheet: (v, a) => openSheet(v, a),
  env: (v) => { if (ui.tab !== 'mes') { ui.month = now(); recalc(); coming = E.upcoming(S, ui.month, today()); } openSheet('env', v); },
  nocat: () => { ui.tab = 'log'; ui.acc = '_'; ui.q = ''; render(); scrollTo(0, 0); },
  close: closeSheet,
  paste: () => { if (!val('ipaste')) return fail('Cole o JSON primeiro.'); $('ifile').value = ''; $('fname').textContent = 'Escolher arquivo OFX, CSV ou JSON'; readImport(val('ipaste')); if (cur.raw) document.querySelector('.paste').open = false; },
  icon: (v) => { cur.icon = v; for (const b of document.querySelectorAll('.icons button')) b.setAttribute('aria-pressed', b.dataset.v === v); },
  undo: () => { if (undoPatch) store.commit(undoPatch); undoPatch = null; $('toast').hidden = true; },
  retry: () => store.retry(),
  guide: () => {
    guide = S.guide ? structuredClone(S.guide) : G.newGuide(today()); guide.give = {};
    if (guide.day !== today()) Object.assign(guide, { day: today(), step: Math.min(guide.step, 1) });   // outro dia: os saldos precisam ser revistos
    guideStep(guide.step);
  },
  gback: () => { if (guide.step) guideStep(guide.step - 1); else { guide = null; render(); scrollTo(0, 0); } },
  gfrom: (v) => { guide.from = v; render(); },
  bank: (v) => { $('aname').value = v; for (const b of document.querySelectorAll('[data-do=bank]')) b.setAttribute('aria-pressed', b.dataset.v === v); },
  // Marcar preenche a linha vazia ou cria outra. Desmarcar só tira a linha que ainda não tem valores.
  gbank: (v, list) => {
    const l = guide[list], i = l.findIndex((r) => r.name === v), blank = l.find((r) => !G.filled(r));
    if (i < 0) { if (blank) blank.name = v; else l.push({ ...G.newRow(list), name: v }); } else if (!G.filled({ ...l[i], name: '' })) { l.splice(i, 1); if (!l.length) l.push(G.newRow(list)); }
    render();
  },
  gadd: (v) => { const r = G.newRow(v); guide[v].push(r); render(); $(`g-${r.id}`)?.querySelector('input')?.focus(); },
  gdel: (v, i) => { guide[v].splice(+i, 1); render(); },
  begin: () => { store.commit(starter(today())); },
  demo: () => { guide = null; ui = { ...ui, tab: 'mes', month: now(), card: null, f: '' }; store.demo(demo(today())); },
  leave: () => { guide = null; ui.tab = 'mes'; ui.card = null; store.exitDemo(); },
  kind: (v) => { const t = readTx(); cur.kind = v; t.kind = v; if ((v === 'income' || v === 'transfer') && S.accounts[t.acc]?.type !== 'cash') t.acc = accs('cash')[0]?.id; if (v === 'transfer' && !t.to) t.to = accs('card')[0]?.id; for (const b of $('seg').children) b.setAttribute('aria-pressed', b.dataset.v === v); redraw(t); },
  deltx: () => { if (cur.rec) { save({ base: { recs: { [cur.arg.slice(4)]: null } } }, cur.rec.freq === 'once' ? 'Agendamento apagado' : 'Não repete mais'); return closeSheet(); } save(txPatch(cur.arg, null, S.tx[cur.arg]), 'Apagado'); closeSheet(); },
  fill: (v) => { $('assign').value = plainNum((amt('assign') || 0) + +v); level(); },
  // Se a origem não basta, a janela reabre com o que ainda falta.
  cover: (hole) => { const m = ui.month, src = val('cvfrom'), key = cur.arg, have = src ? calc.months[m].cats[src].avail : E.free(calc, m), v = Math.min(+hole, have); save(assignPatch(m, { [key]: v, ...(src ? { [src]: -v } : {}) }), v < hole ? `Faltam ${fmt(hole - v)}` : 'Coberto'); if (v < hole) setTimeout(() => openSheet('env', key), 60); else closeSheet(); },
  turned: () => { seen.set(now()); render(); },
  move: () => { const v = amt('mv'), av = calc.months[ui.month].cats[cur.arg]?.avail || 0; if (!(v > 0)) return fail('Informe o valor a mover.'); if (v > av) return fail(`Este pote só tem ${fmt(Math.max(0, av))}.`); save(assignPatch(ui.month, { [cur.arg]: -v, [val('mvto')]: v }), 'Movido'); closeSheet(); },
  cap: (v) => { $('ccap').value = plainNum(+v); },
  again: () => { save({ base: { cats: { [cur.arg]: { target: { bal: true } } } } }, 'A meta voltou a pedir o que saiu'); closeSheet(); },
  editcat: () => openSheet('cat', cur.arg),
  delcat: () => {
    const id = cur.arg, used = Object.values(S.recs || {}).some((t) => t?.cat === id) || Object.values(S.tx).some((t) => t.cat === id || t.split?.some((p) => p.cat === id) || t.taxCat === id) || Object.values(S.assigned).some((a) => a[id]);
    if (Object.values(calc.months[now()].cats[id] || {}).length && calc.months[now()].cats[id].avail) return fail('Este pote ainda tem saldo. Mova o dinheiro ou cubra o estouro antes.');
    save({ base: { cats: { [id]: used ? { hidden: true, target: null } : null } } }, used ? 'Pote escondido; o histórico continua' : 'Pote removido'); closeSheet();
  },
  arch: () => {
    const a = S.accounts[cur.arg];
    if (!a.archived) {
      const left = a.type === 'cash' ? E.accountBalance(S, cur.arg) : E.invoices(S, cur.arg, today()).list.reduce((x, i) => x + i.open, 0) || calc.months[now()].cats[E.cardKey(cur.arg)]?.avail;
      if (left) return fail(a.type === 'cash' ? 'Zere o saldo antes de encerrar.' : 'Este cartão ainda tem fatura em aberto ou dinheiro separado.');
    }
    save({ base: { accounts: { [cur.arg]: { archived: !a.archived } } } }, a.archived ? 'Reaberta' : 'Encerrada'); closeSheet();
  },
  delloan: () => { save({ base: { loans: { [cur.arg]: null }, cats: { [S.loans[cur.arg].cat]: { target: null } } } }, 'Removido; o pote continua'); closeSheet(); },
  async backup() {
    const data = JSON.stringify({ app: 'alexmoney', date: today(), docs: store.docs() }), filename = `alexmoney-${today()}.json`;
    try {
      const d = await window.claude?.use?.('downloads'); if (d) return void await d.save({ filename, data });
      const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([data], { type: 'application/json' })); a.download = filename; a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 60000);
    } catch { toast('A cópia não foi salva.'); }
  },
};
document.addEventListener('click', (e) => { const b = e.target.closest('[data-do]'); if (b) act[b.dataset.do]?.(b.dataset.v, b.dataset.a); });
document.addEventListener('submit', (e) => { e.preventDefault(); submit[e.target.dataset.submit]?.(); });
document.addEventListener('input', (e) => {
  const id = e.target.id;
  if ($('err')) $('err').textContent = '';
  if (e.target.dataset.g && guide) {
    const path = e.target.dataset.g.split('.'), last = path.pop(); let o = guide;
    for (const k of path) o = o[k] ||= {};
    o[last] = e.target.type === 'checkbox' ? e.target.checked : e.target.value;
    if (path[0] === 'give') $('gleft').innerHTML = gLeft();
  }
  if (id === 'q') { ui.q = e.target.value; $('rows').innerHTML = logRows(); }
  if (id === 'v' || id === 'n' || /^sv\d/.test(id)) txHint();
  if (id === 'say') heard();
  if (e.target.dataset.plan) readPlan();
  if (id === 'assign') level();
  if (id === 'rbal') recDiff();
  if (id === 'v' && $('pj')?.checked) $('tax').value = plainNum(Math.round(((amt('v') || 0) * (S.settings.taxPct || 0)) / 100));
  if (['rv', 'rn', 'rp'].includes(id)) { const x = parseInt(val('rn')) * amt('rp') - amt('rv'); $('rsum').textContent = x > 0 ? `Você vai pagar ${fmt(x)} a mais de juros e encargos.` : ''; }
});
document.addEventListener('change', async (e) => {
  const el = e.target, id = el.id;
  if (el.dataset.assign) {
    const k = el.dataset.assign, now2 = calc.months[ui.month]?.cats[k]?.assigned || 0, v = E.mathAmount(el.value, now2, I.money);
    if (v === null) { toast('Não entendi esse valor'); el.value = now2 ? num(now2) : ''; return; }
    el.value = v ? num(v) : ''; if (v !== now2) save({ ['m-' + ui.month]: { assigned: { [k]: v } } }, `${envName(k)}: ${fmt(v)}`);
  }
  if (id === 'rneg' || el.dataset.clr) recDiff();
  if (cur?.name === 'tx' && id === 'cat' && el.value === '+') { const t = readTx(); t.split = [{ cat: null, v: t.v }, { cat: null, v: 0 }]; return redraw(t); }
  if (cur?.name === 'tx' && (id === 'acc' || id === 'date') && $('fields') && !['start', 'adjust'].includes(cur.kind)) { const t = readTx(); t.inv = null; redraw(t); }
  if (cur?.name === 'tx' && id === 'desc' && $('cat') && !val('cat')) { const g = I.guessCat(S, val('desc')); if (g) $('cat').value = g; }
  if (id === 'pj') { $('pjrow').hidden = !el.checked; $('tax').value = plainNum(Math.round(((amt('v') || 0) * (S.settings.taxPct || 0)) / 100)); }
  if (id === 'cgroup') $('newg').hidden = el.value !== '+';
  if (id === 'ct') { $('goal').hidden = !el.value; $('goalby').hidden = el.value !== 'by'; $('goalcap').hidden = el.value !== 'month'; if ($('capidea')) $('capidea').hidden = el.value !== 'month'; $('chelp').textContent = GOAL[el.value] || ''; }
  if (el.type === 'file' && el.files[0]) $('fname').textContent = el.files[0].name;
  if (id === 'rfile' && el.files[0]) await readCopy(el.files[0]);
  if (id === 'iacc') { delete cur.flipSet; importRows(); }
  if (id === 'iflip') { cur.flipSet = el.checked; importRows(); }
  if (id === 'ifile' && el.files[0]) readImport(I.decode(await el.files[0].arrayBuffer()));
  if (el.dataset.imp) { cur.rows[el.dataset.imp].on = el.checked; const n = cur.rows.filter((r) => r.on).length; $('igo').disabled = !n; $('igo').textContent = `Importar ${n}`; }
  if (el.dataset.impcat) { const t = cur.rows[el.dataset.impcat].tx; if (t.kind === 'income') { t.tax = el.value === 'pj' ? Math.round((t.v * (S.settings.taxPct || 0)) / 100) : 0; t.taxCat = t.tax ? S.settings.taxCat : null; } else if (t.kind !== 'transfer') t.cat = el.value || null; }
});
document.addEventListener('keydown', (e) => {   // Enter na tabela passa para o pote seguinte
  if (e.key !== 'Enter' || !e.target.dataset.assign) return;
  e.preventDefault(); const l = [...document.querySelectorAll('[data-assign]')], n = l[l.indexOf(e.target) + 1]; n ? n.focus() : e.target.blur();
});
document.addEventListener('focusin', (e) => { if (e.target.dataset.assign) e.target.select(); });
// Ao voltar para o app no dia seguinte, as datas precisam andar.
let day = today();
document.addEventListener('visibilitychange', () => { if (!document.hidden && today() !== day && !cur) { day = today(); ui.month = now(); if (S) { recalc(); render(); postDue(); } } });

// Uma nova versão recarrega a página: guarda a tela e o formulário em andamento.
const hot = window.claude?.hot;
hot?.snapshot?.(() => ({ ui, guide: guide && { ...guide, view: null }, demo: info.mode === 'demo', sheet: cur && ['tx'].includes(cur.name) && $('v') ? { arg: cur.arg ?? null, t: readTx() } : null }));
const boot = (d) => {
  if (d?.ui) ui = { ...ui, ...d.ui };
  if (d?.demo) store.demo(demo(today())); else store.open();
  if (d?.guide) { const wait = setInterval(() => { if (S && info.mode !== 'loading') { clearInterval(wait); guide = d.guide; if (guide.step === G.STEPS.length - 1) guide.view = G.preview(guide, guideDocs(), today()); render(); } }, 200); setTimeout(() => clearInterval(wait), 15000); }
  if (d?.sheet) { const wait = setInterval(() => { if (S && ready() && info.mode !== 'loading') { clearInterval(wait); openSheet('tx', d.sheet.arg, d.sheet.t); } }, 200); setTimeout(() => clearInterval(wait), 15000); }
};
if (hot?.ready) hot.ready(boot); else boot(hot?.data);
