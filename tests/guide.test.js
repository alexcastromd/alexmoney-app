import test from 'node:test';
import assert from 'node:assert/strict';
import * as G from '../app/guide.js';
import * as E from '../app/engine.js';
import { starter } from '../app/seed.js';
import { merge, toState, restorePatch } from '../app/store.js';

const today = '2026-12-24', docs = starter(today);
const answers = (more = {}) => ({ ...G.newGuide(today),
  cash: [{ id: 'a', name: 'Banco', v: '3.000,00', neg: false }, { id: 'b', name: 'Carteira', v: '', neg: false }],
  cards: [{ id: 'c', name: 'Nubank', close: '3', due: '10', prev: '', open: '500' }],
  income: [{ id: 'r', desc: 'Salário', v: '4000', day: '28', acc: 'a', pj: false }, { id: 'q', desc: 'PJ', v: '1000', day: '5', acc: '', pj: true }],
  loans: [{ id: 'l', name: 'Faculdade', parcel: '420', left: '90', day: '28' }],
  pots: { alu: { v: '1800', done: true }, mer: { v: '900', done: false } }, extra: [{ id: 'x', name: 'Cachorro', v: '200', done: false }], ...more });

test('guia: monta contas, fatura, renda, empréstimo e metas', () => {
  const { state: s, money, plan, coming, keys } = G.preview(answers(), docs, today);
  assert.equal(money, 300000);
  assert.deepEqual(plan, { 'card:c': 50000, lc: 42000, mer: 90000, x: 20000 });     // aluguel já pago não pede dinheiro
  assert.deepEqual(keys, ['card:c', 'alu', 'mer', 'x', 'lc']);
  assert.equal(E.invoices(s, 'c', today).list.find((i) => i.total).inv, '2027-01');
  assert.deepEqual([s.recs.r.next, s.recs.q.next, s.recs.q.acc, s.recs.q.tax], ['2026-12-28', '2027-01-05', 'a', 15000]);
  assert.equal(coming, 400000);
  assert.equal(docs.base.cats.mer.target, null);                                    // não altera o que recebeu
});

test('guia: o distribuído vai para o mês, e o começo pode ser no dia 1', () => {
  const s = toState(G.finish(answers({ from: 'month', give: { mer: '900', 'card:c': '500', x: '' } }), docs, today));
  assert.deepEqual(s.assigned['2026-12'], { mer: 90000, 'card:c': 50000 });
  assert.deepEqual([s.tx.as.date, s.tx.bs.v, s.tx.co.date], ['2026-12-01', 0, today]);
  assert.equal(E.free(E.compute(s, '2027-12'), '2026-12'), 160000);
});

test('guia: aponta o que falta em cada etapa', () => {
  const g = answers();
  for (let i = 0; i < 7; i++) assert.equal(G.problem(g, i), null);
  assert.match(G.problem(G.newGuide(today), 1), /pelo menos uma conta/);
  for (const i of [2, 3, 4, 5]) assert.equal(G.problem(G.newGuide(today), i), null);   // etapas opcionais
  assert.match(G.problem({ ...g, cards: [{ ...g.cards[0], due: '3' }] }, 2), /mesmo dia/);
  assert.match(G.problem({ ...g, income: [{ ...g.income[0], day: '32' }] }, 3), /dia/);
  assert.match(G.problem({ ...g, cash: [{ ...g.cash[0], v: 'abc' }] }, 1), /saldo/);
});

const apply = (cur, patch) => Object.fromEntries([...new Set([...Object.keys(cur), ...Object.keys(patch)])].map((k) => [k, merge(cur[k], patch[k] || {})]));
test('exportar e importar tudo devolve o mesmo orçamento', () => {
  const full = apply(docs, G.finish(answers({ give: { mer: '900' } }), docs, today)), copy = JSON.parse(JSON.stringify(full));
  assert.deepEqual(toState(apply({}, restorePatch({}, copy, false))), toState(full));
  const later = apply(full, { base: { cats: { novo: { name: 'Novo' } } }, 'm-2026-12': { tx: { z: { kind: 'expense', v: 1, date: today }, as: null }, assigned: { alu: 5 } }, 'm-2026-11': { tx: { as: { ...full['m-2026-12'].tx.as, date: '2026-11-30' } } } });
  const kept = toState(apply(later, restorePatch(later, copy, false)));
  assert.ok(kept.tx.z && kept.cats.novo); assert.equal(kept.tx.as.date, today);
  const same = toState(apply(later, restorePatch(later, copy, true)));
  assert.deepEqual([same.tx, same.cats, same.accounts], [toState(full).tx, toState(full).cats, toState(full).accounts]);
  assert.equal(same.assigned['2026-12'].alu, null);
});
