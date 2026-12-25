// Guia do começo: guarda as respostas como a pessoa digitou e monta o orçamento inicial. Funções puras.
import { addM, monthOf, dayIn, invoiceOf, autoAssign, compute, free, cardKey } from './engine.js';
import { money, plain } from './import.js';
import { toState } from './store.js';

export const STEPS = ['Quando começar', 'Suas contas', 'Seus cartões', 'O que entra', 'Empréstimos', 'Seus potes', 'Distribuir'];
export const BLANK = {
  cash: { name: '', v: '', neg: false }, cards: { name: '', close: '', due: '', prev: '', open: '' },
  income: { desc: '', v: '', day: '', acc: '', pj: false }, loans: { name: '', parcel: '', left: '', day: '' }, extra: { name: '', v: '', done: false },
};
const uid = () => Date.now().toString(36) + Math.random().toString(36).slice(2, 7);
export const newRow = (list, id = uid()) => ({ id, ...BLANK[list] });
export const newGuide = (today) => ({ step: 0, day: today, from: 'today', pots: {}, give: {}, extra: [], ...Object.fromEntries(['cash', 'cards', 'income', 'loans'].map((k) => [k, [newRow(k)]])) });
// Linha em branco é ignorada; a conta em que a renda cai não conta como preenchida.
export const filled = (row) => Object.entries(row).some(([k, x]) => k !== 'id' && k !== 'acc' && (typeof x === 'string' ? x.trim() : x));
export const rows = (g, list) => (g[list] || []).filter(filled);
// Potes que têm dinheiro por regra própria não entram na pergunta "quanto por mês".
export const askable = (base) => Object.entries(base.cats || {}).filter(([id, c]) => c && !c.hidden && !['jur', 'par', base.settings?.taxCat].includes(id)).sort((a, b) => (a[1].ord || 0) - (b[1].ord || 0));

const day = (x) => (/^\d{1,2}$/.test(String(x).trim()) && +x >= 1 && +x <= 31 ? +x : null);
const amount = (x) => (String(x || '').trim() ? money(x) : 0);
const wrong = (x) => { const v = amount(x); return v === null || v < 0 || v > 1e12; };

// Devolve o que falta corrigir na etapa, ou null.
export function problem(g, step = g.step) {
  if (step === 1) {
    if (!rows(g, 'cash').length) return 'Informe pelo menos uma conta. Dinheiro na carteira também vale.';
    for (const a of rows(g, 'cash')) { if (!a.name.trim()) return 'Dê um nome para cada conta.'; if (wrong(a.v)) return `Confira o saldo de ${a.name}.`; }
  }
  if (step === 2) for (const c of rows(g, 'cards')) {
    if (!c.name.trim()) return 'Dê um nome para cada cartão.';
    if (!day(c.close) || !day(c.due)) return `Informe os dias de fechamento e vencimento de ${c.name}, de 1 a 31.`;
    if (day(c.close) === day(c.due)) return `Em ${c.name}, fechamento e vencimento não podem ser no mesmo dia.`;
    if (wrong(c.prev) || wrong(c.open)) return `Confira os valores da fatura de ${c.name}.`;
  }
  if (step === 3) for (const r of rows(g, 'income')) if (wrong(r.v) || !amount(r.v) || !day(r.day)) return 'Informe o valor e o dia de cada renda.';
  if (step === 4) for (const l of rows(g, 'loans')) if (!l.name.trim() || wrong(l.parcel) || !amount(l.parcel) || !(+l.left >= 1 && +l.left <= 1200 && Number.isInteger(+l.left)) || (l.day && !day(l.day))) return 'Preencha nome, valor da parcela e quantas parcelas faltam.';
  if (step === 5) {
    if (Object.values(g.pots).some((p) => wrong(p.v))) return 'Há um valor de pote que não entendi.';
    for (const p of rows(g, 'extra')) if (!p.name.trim() || wrong(p.v)) return 'Dê um nome e um valor para cada pote novo.';
  }
  return null;
}

// Só estes acumulam de um mês para o outro; os do dia a dia pedem o que falta para voltar ao valor.
const REFILL = new Set(['mer', 'com', 'tra', 'sau', 'laz', 'rou', 'pre', 'est']);
const model = { to: null, cat: null, desc: '', n: 1, first: 1, inv: null, ref: null, tax: 0, taxCat: null, split: null, clr: false };

// Monta { idDoDocumento: campos } a partir das respostas. `docs` traz as categorias já existentes.
export function build(g, docs, today) {
  const m = monthOf(today), old = docs.base, base = structuredClone({ settings: {}, groups: [], ...old, accounts: {}, loans: {}, recs: {}, guide: null }), tx = {};
  const begin = g.from === 'month' ? `${m}-01` : today;
  const put = (id, t) => { (tx[monthOf(t.date)] ||= {})[id] = { ...model, ...t }; };
  let ord = 0;
  for (const a of rows(g, 'cash')) {
    base.accounts[a.id] = { name: a.name.trim(), type: 'cash', ord: ord++, archived: false, checked: null };
    put(a.id + 's', { kind: 'start', acc: a.id, date: begin, v: (amount(a.v) || 0) * (a.neg ? -1 : 1), desc: 'Saldo inicial' });
  }
  for (const c of rows(g, 'cards')) {
    const card = { name: c.name.trim(), type: 'card', close: day(c.close), due: day(c.due), ord: ord++, archived: false, checked: null }, inv = invoiceOf(card, today);
    base.accounts[c.id] = card;
    if (amount(c.prev)) put(c.id + 'p', { kind: 'start', acc: c.id, date: today, v: amount(c.prev), inv: addM(inv, -1), desc: 'Fatura fechada que já existia' });
    if (amount(c.open)) put(c.id + 'o', { kind: 'start', acc: c.id, date: today, v: amount(c.open), inv, desc: 'Fatura aberta que já existia' });
  }
  const cash = rows(g, 'cash').map((a) => a.id);
  for (const r of rows(g, 'income')) {
    const v = amount(r.v), d = day(r.day), here = dayIn(m, d), { inv, ref, split, ...rest } = model;
    const tax = r.pj && base.settings.taxCat ? Math.round((v * (base.settings.taxPct || 0)) / 100) : 0;
    base.recs[r.id] = { ...rest, kind: 'income', acc: cash.includes(r.acc) ? r.acc : cash[0], v, desc: r.desc.trim() || 'Renda', tax, taxCat: tax ? base.settings.taxCat : null, freq: 'month', day: d, next: here > today ? here : dayIn(addM(m, 1), d) };
  }
  const goal = (t, v) => ({ t, v, by: null, rep: null, since: m }), group = (name) => { if (!base.groups.includes(name)) base.groups.push(name); return name; };
  for (const l of rows(g, 'loans')) {
    const name = l.name.trim(), parcel = amount(l.parcel), cat = l.id + 'c';
    base.loans[l.id] = { name, cat, parcel, left: +l.left, rate: 0, day: day(l.day) || 1, since: today };
    base.cats[cat] = { name, group: group('Dívidas'), words: plain(name), ord: 60, hidden: false, target: goal('month', parcel) };
    if (day(l.day) && dayIn(m, day(l.day)) < today) base.cats[cat].snooze = m;      // a parcela deste mês já passou
  }
  for (const [id, p] of Object.entries(g.pots)) if (base.cats[id] && amount(p.v)) Object.assign(base.cats[id], { target: goal(REFILL.has(id) ? 'refill' : 'month', amount(p.v)), snooze: p.done ? m : null });
  rows(g, 'extra').forEach((p, i) => { base.cats[p.id] = { name: p.name.trim(), group: group('Pessoal'), words: '', ord: 50 + i, hidden: false, target: amount(p.v) ? goal('month', amount(p.v)) : null, snooze: p.done ? m : null }; });
  const out = { base };
  for (const [k, x] of Object.entries(tx)) out['m-' + k] = { tx: x };
  return out;
}

// Quanto há para distribuir e a sugestão do app: faturas, empréstimos e depois os potes.
export function preview(g, docs, today) {
  const m = monthOf(today), s = toState(build(g, docs, today)), calc = compute(s, addM(m, 12)), plan = autoAssign(s, m, today);
  const cards = rows(g, 'cards').map((c) => cardKey(c.id));
  const pots = Object.entries(s.cats).filter(([id, c]) => c.target || plan[id]).sort((a, b) => (a[1].ord || 0) - (b[1].ord || 0)).map(([id]) => id);
  const coming = Object.values(s.recs).filter((r) => monthOf(r.next) === m).reduce((a, r) => a + r.v - r.tax, 0);
  return { state: s, money: free(calc, m), plan, keys: [...cards, ...pots], coming };
}

// Junta o que a pessoa distribuiu ao orçamento montado.
export function finish(g, docs, today) {
  const out = build(g, docs, today), k = 'm-' + monthOf(today);
  const assigned = Object.fromEntries(Object.entries(g.give).map(([id, x]) => [id, amount(x)]).filter(([, v]) => v));
  out[k] = { tx: {}, ...out[k], assigned };
  return out;
}
