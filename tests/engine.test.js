import test from 'node:test';
import assert from 'node:assert/strict';
import * as E from '../app/engine.js';

const accounts = {
  cc: { name: 'Conta', type: 'cash' },
  nu: { name: 'Nubank', type: 'card', close: 3, due: 10 },
  it: { name: 'Itaú', type: 'card', close: 25, due: 5 },
};
const mk = (txs, assigned = {}, cats = {}, extra = {}) => ({
  accounts, assigned, cats: { mer: { name: 'Mercado' }, laz: { name: 'Lazer' }, ...cats },
  tx: Object.fromEntries(txs.map((t, i) => ['t' + String(i).padStart(4, '0'), t])), ...extra,
});
const start = (v) => ({ kind: 'start', acc: 'cc', date: '2026-01-01', v });
const buy = (acc, cat, v, date, more) => ({ kind: 'expense', acc, cat, v, date, ...more });
const pay = (to, v, date) => ({ kind: 'transfer', acc: 'cc', to, v, date });
const at = (s, m, until = m) => E.compute(s, until).months[m];

test('gasto com dinheiro sai do envelope; o saldo passa para o mês seguinte', () => {
  const s = mk([start(100000), buy('cc', 'mer', 30000, '2026-01-10')], { '2026-01': { mer: 50000 } });
  assert.equal(at(s, '2026-01').rta, 50000);
  assert.equal(at(s, '2026-02').cats.mer.avail, 20000);
  assert.equal(at(s, '2026-02').rta, 50000);
});

test('estouro com dinheiro zera o envelope e é descontado do mês seguinte', () => {
  const s = mk([start(100000), buy('cc', 'mer', 60000, '2026-01-10')], { '2026-01': { mer: 50000 } });
  assert.equal(at(s, '2026-01').cats.mer.overCash, 10000);
  assert.equal(at(s, '2026-01').rta, 50000);
  assert.equal(at(s, '2026-02').rta, 40000);
  assert.equal(at(s, '2026-02').cats.mer?.avail || 0, 0);
});

test('compra no cartão com dinheiro no envelope move o valor para a fatura', () => {
  const s = mk([start(100000), buy('nu', 'mer', 7000, '2026-01-10')], { '2026-01': { mer: 10000 } });
  const m = at(s, '2026-01');
  assert.equal(m.cats.mer.avail, 3000);
  assert.equal(m.cats['card:nu'].avail, 7000);
  assert.equal(m.cash, 100000);
});

test('estouro no cartão vira dívida, não desconta do mês seguinte', () => {
  const s = mk([start(100000), buy('nu', 'mer', 15000, '2026-01-10')], { '2026-01': { mer: 10000 } });
  const m = at(s, '2026-01');
  assert.equal(m.cats.mer.overCard, 5000);
  assert.equal(m.cats.mer.overCash, 0);
  assert.equal(m.cats['card:nu'].avail, 10000);
  assert.equal(at(s, '2026-02').rta, 90000);
});

test('estouro misto: o dinheiro do envelope cobre primeiro o débito', () => {
  const s = mk([start(100000), buy('nu', 'mer', 4000, '2026-01-09'), buy('cc', 'mer', 6000, '2026-01-10')], { '2026-01': { mer: 5000 } });
  const c = at(s, '2026-01').cats.mer;
  assert.deepEqual([c.overCash, c.overCard], [1000, 4000]);
});

test('estorno no cartão volta para a categoria e sai da reserva da fatura', () => {
  const s = mk([start(100000), buy('nu', 'mer', 7000, '2026-01-10'), { ...buy('nu', 'mer', 2000, '2026-01-12'), kind: 'refund' }], { '2026-01': { mer: 10000 } });
  const m = at(s, '2026-01');
  assert.deepEqual([m.cats.mer.avail, m.cats['card:nu'].avail], [5000, 5000]);
});

test('pagar a fatura não é gasto; pagar mais que o separado estoura a reserva', () => {
  const s = mk([start(100000), buy('nu', 'mer', 7000, '2026-01-02'), pay('nu', 7000, '2026-01-10')], { '2026-01': { mer: 7000 } });
  assert.equal(at(s, '2026-01').cats['card:nu'].avail, 0);
  assert.equal(at(s, '2026-02').rta, 93000);
  const over = mk([start(100000), { kind: 'start', acc: 'nu', date: '2026-01-01', v: 9000 }, pay('nu', 9000, '2026-01-10')]);
  assert.equal(at(over, '2026-01').cats['card:nu'].overCash, 9000);
  assert.equal(at(over, '2026-02').rta, 91000);
});

test('12x ocupa uma parcela por mês e uma fatura por mês', () => {
  const s = mk([start(1000000), buy('nu', 'laz', 120000, '2026-01-10', { n: 12 })], { '2026-01': { laz: 10000 } });
  assert.equal(at(s, '2026-01').cats.laz.avail, 0);
  assert.equal(at(s, '2026-01').cats['card:nu'].avail, 10000);
  assert.equal(at(s, '2026-02').cats.laz.avail, -10000);
  const i = E.invoices(s, 'nu', '2026-01-15').list;
  assert.equal(i.length, 12);
  assert.equal(i[0].inv, '2026-02');
  assert.equal(i[11].inv, '2027-01');
  assert.ok(i.every((x) => x.total === 10000));
});

test('centavos das parcelas somam o total; parcela em andamento só conta as que faltam', () => {
  assert.deepEqual(E.parcels(10000, 3), [3334, 3333, 3333]);
  const l = E.expand({ ...buy('nu', 'laz', 100000, '2026-01-31', { n: 10, first: 8 }), id: 'x' }, accounts);
  assert.deepEqual(l.map((x) => [x.k, x.m, x.date]), [[8, '2026-01', '2026-01-31'], [9, '2026-02', '2026-02-28'], [10, '2026-03', '2026-03-31']]);
});

test('fatura certa conforme fechamento e vencimento', () => {
  assert.equal(E.invoiceOf(accounts.nu, '2026-01-02'), '2026-01');
  assert.equal(E.invoiceOf(accounts.nu, '2026-01-03'), '2026-02');
  assert.equal(E.invoiceOf(accounts.it, '2026-01-24'), '2026-02');
  assert.equal(E.invoiceOf(accounts.it, '2026-01-25'), '2026-03');
  assert.equal(E.closeDate(accounts.it, '2026-02'), '2026-01-25');
  assert.equal(E.invoiceOf({ close: 31, due: 10 }, '2026-02-28'), '2026-04');
  assert.equal(E.invoiceOf(accounts.it, '2026-12-26'), '2027-02');
});

test('pagamento parcial: o resto vencido soma na próxima fatura', () => {
  const s = mk([start(500000), buy('nu', 'mer', 100000, '2026-01-02'), pay('nu', 40000, '2026-01-10'), buy('nu', 'mer', 20000, '2026-01-20')]);
  const st = E.cardStatus(s, E.compute(s, '2026-01'), 'nu', '2026-01-21');
  assert.equal(st.rolled, 60000);
  assert.equal(st.next.inv, '2026-02');
  assert.equal(st.toPay, 80000);
});

test('separado e falta da próxima fatura', () => {
  const s = mk([start(500000), buy('nu', 'mer', 30000, '2026-01-10')], { '2026-01': { mer: 10000, 'card:nu': 5000 } });
  const st = E.cardStatus(s, E.compute(s, '2026-01'), 'nu', '2026-01-15');
  assert.deepEqual([st.toPay, st.set, st.missing], [30000, 15000, 15000]);
});

test('renda PJ: a fatia de imposto não fica livre', () => {
  const s = mk([{ kind: 'income', acc: 'cc', date: '2026-01-05', v: 1000000, tax: 100000, taxCat: 'imp' }], {}, { imp: { name: 'Impostos' } });
  const m = at(s, '2026-01');
  assert.deepEqual([m.rta, m.cats.imp.avail, m.cash], [900000, 100000, 1000000]);
});

test('distribuir em mês futuro reduz o livre de hoje, salvo renda daquele mês', () => {
  const s = mk([start(100000)], { '2026-01': { mer: 20000 }, '2026-02': { mer: 30000 } });
  assert.equal(E.free(E.compute(s, '2026-03'), '2026-01'), 50000);
  s.tx.z = { kind: 'income', acc: 'cc', date: '2026-02-05', v: 25000 };
  assert.equal(E.free(E.compute(s, '2026-03'), '2026-01'), 75000);
});

test('metas: guardar todo mês, completar até, e juntar até uma data', () => {
  const need = (target, assigned, m, txs = [start(1000000)]) =>
    E.targetNeed({ id: 'mer', target: { since: '2026-01', ...target } }, E.compute(mk(txs, assigned), m), m).need;
  assert.equal(need({ t: 'month', v: 10000 }, { '2026-01': { mer: 10000 } }, '2026-02'), 10000);
  assert.equal(need({ t: 'refill', v: 10000 }, { '2026-01': { mer: 7000 } }, '2026-02'), 3000);
  assert.equal(need({ t: 'by', v: 120000, by: '2026-12' }, {}, '2026-01'), 10000);
  assert.equal(need({ t: 'by', v: 120000, by: '2026-12' }, { '2026-01': { mer: 10000 } }, '2026-03'), 11000);
  assert.equal(need({ t: 'by', v: 120000, by: '2026-12' }, { '2026-01': { mer: 120000 } }, '2026-06',
    [start(1000000), buy('cc', 'mer', 50000, '2026-03-01')]), 0, 'pagar parte antes do prazo não reabre a meta');
  assert.equal(need({ t: 'by', v: 120000, by: '2026-02', rep: 12 }, { '2026-01': { mer: 120000 } }, '2026-03',
    [start(1000000), buy('cc', 'mer', 120000, '2026-02-01')]), 10000, 'meta anual recomeça');
});

test('completar até X: em mês futuro a sobra de agora não conta', () => {
  const s = mk([start(100000)], { '2026-01': { mer: 7000 } }), c = { id: 'mer', target: { t: 'refill', v: 10000, since: '2026-01' } };
  const calc = E.compute(s, '2026-02');
  assert.equal(E.targetNeed(c, calc, '2026-02', '2026-01').need, 10000);
  assert.equal(E.targetNeed(c, calc, '2026-02', '2026-02').need, 3000);
});

test('distribuição automática respeita prioridade e nunca passa do livre', () => {
  const s = mk([start(30000), buy('cc', 'laz', 5000, '2026-01-05'), { kind: 'start', acc: 'nu', date: '2026-01-02', v: 15000 }], {},
    { mer: { name: 'Mercado', target: { t: 'month', v: 50000, since: '2026-01' } } });
  s.tx.t0000.v = 30000;
  assert.deepEqual(E.autoAssign(s, '2026-01', '2026-01-06'), { laz: 5000, 'card:nu': 15000, mer: 10000 });
});

test('empréstimo: saldo pela tabela Price', () => {
  const s = mk([buy('cc', 'fin', 50000, '2026-01-10')]);
  const l = { cat: 'fin', parcel: 50000, left: 13, since: '2026-01-01', rate: 1 };
  assert.equal(E.loanStatus(s, l).left, 12);
  assert.equal(E.loanStatus(s, l).balance, 562754);
  assert.equal(E.loanStatus(s, { ...l, rate: 0 }).balance, 600000);
});

test('o dinheiro sempre fecha: 400 históricos aleatórios', () => {
  let seed = 7;
  const r = (n) => (seed = (seed * 48271) % 2147483647) % n;
  for (let k = 0; k < 400; k++) {
    const txs = [start(r(900000))], assigned = {};
    const date = () => `2026-${E.pad(1 + r(6))}-${E.pad(1 + r(28))}`;
    for (let i = 0; i < 25; i++) {
      const cat = ['mer', 'laz', null][r(3)], card = ['nu', 'it'][r(2)], v = 1 + r(60000);
      txs.push([
        () => buy('cc', cat, v, date()), () => buy(card, cat, v, date(), { n: 1 + r(10) }),
        () => ({ ...buy(card, cat, v, date()), kind: 'refund' }), () => ({ ...buy('cc', cat, v, date()), kind: 'refund' }),
        () => pay(card, v, date()), () => ({ kind: 'income', acc: 'cc', date: date(), v, tax: v >> 3, taxCat: 'laz' }),
        () => ({ kind: 'adjust', acc: ['cc', 'nu'][r(2)], date: date(), v: r(2000) - 1000 }),
      ][r(7)]());
    }
    for (let i = 0; i < 10; i++) (assigned['2026-0' + (1 + r(7))] ||= {})[['mer', 'laz', 'card:nu', 'card:it'][r(4)]] = r(40000) - 8000;
    const s = mk(txs, assigned);
    for (const m of Object.values(E.compute(s, '2026-12').months)) {
      const envelopes = Object.values(m.cats).reduce((a, c) => a + c.avail, 0);
      assert.equal(m.rta + envelopes + m.overCard, m.cash, `caso ${k}, mês ${m.m}`);
    }
    assert.equal(E.compute(s, '2026-12').months['2026-12'].cash, E.accountBalance(s, 'cc'));
    // toda compra aparece em alguma fatura, e pagamentos nunca somem
    for (const c of ['nu', 'it']) {
      const inv = E.invoices(s, c, '2026-06-15');
      const open = inv.list.reduce((a, i) => a + i.open, 0) - inv.credit;
      assert.equal(open, inv.list.reduce((a, i) => a + i.total, 0) - txs.filter((t) => t.to === c).reduce((a, t) => a + t.v, 0));
    }
  }
});

test('compra dividida: cada parte na sua categoria, com parcelas', () => {
  const s = mk([start(100000), buy('nu', null, 30000, '2026-01-10', { n: 2, split: [{ cat: 'mer', v: 20000 }, { cat: 'laz', v: 10000 }] })]);
  assert.deepEqual([at(s, '2026-01').cats.mer.spent, at(s, '2026-01').cats.laz.spent, at(s, '2026-02').cats.mer.spent], [10000, 5000, 10000]);
  assert.equal(E.invoices(s, 'nu', '2026-01-15').list[0].total, 15000);
});

test('agendados: vencem uma vez por data, respeitam o fim do mês e contam no que falta', () => {
  const r = { kind: 'expense', acc: 'cc', cat: 'mer', v: 5000, freq: 'month', day: 31, next: '2026-01-31' };
  const s = mk([start(100000)], {}, {}, { recs: { a: r } });
  const [d] = E.dueRecs(s, '2026-03-05');
  assert.deepEqual([d.dates.map((x) => x.date), d.next], [['2026-01-31', '2026-02-28'], '2026-03-31']);
  assert.equal(E.nextDate({ freq: 'week' }, '2026-12-28'), '2027-01-04');
  assert.deepEqual(E.upcoming(s, '2026-01', '2026-01-10'), { mer: 5000 });
  assert.deepEqual(E.autoAssign(s, '2026-01', '2026-01-10'), { mer: 5000 });
});

test('adiar a meta no mês; distribuir como no mês passado, pelo gasto, zerar', () => {
  const s = mk([start(100000), buy('cc', 'mer', 3000, '2026-01-10')], { '2026-01': { mer: 8000 }, '2026-02': { laz: 100 } });
  const calc = E.compute(s, '2026-02');
  assert.equal(E.targetNeed({ id: 'mer', snooze: '2026-02', target: { t: 'month', v: 9000, since: '2026-01' } }, calc, '2026-02').need, 0);
  assert.deepEqual(E.assignLike(s, calc, '2026-02', 'last'), { mer: 8000, laz: -100 });
  assert.deepEqual(E.assignLike(s, calc, '2026-02', 'spent'), { mer: 3000, laz: -100 });
  assert.deepEqual(E.assignLike(s, calc, '2026-02', 'zero'), { laz: -100 });
});

test('contas no campo, saldo conferido, idade do dinheiro e relatório', () => {
  const read = (x) => Math.round(parseFloat(x.replace(',', '.')) * 100);
  assert.deepEqual(['+50', '-20', '100+50', '1200/12', '10*3', '', 'x'].map((t) => E.mathAmount(t, 1000, read)), [6000, -1000, 15000, 10000, 3000, 0, null]);
  assert.equal(E.mathAmount('-5', -1000, read), -500);
  const s = mk([start(10000), buy('cc', 'mer', 2000, '2026-01-11', { clr: true }), buy('cc', 'mer', 1000, '2026-01-21'), { kind: 'income', acc: 'cc', date: '2026-01-05', v: 7000 }]);
  assert.equal(E.clearedBalance(s, 'cc'), 8000);
  assert.equal(E.moneyAge(s), 15);
  const r = E.report(E.compute(s, '2026-01'), ['2026-01']);
  assert.deepEqual([r.cats, r.flow[0].in, r.flow[0].out], [{ mer: 3000 }, 7000, 3000]);
});

test('cartão: fatura coberta ainda mostra a dívida sem dinheiro separado', () => {
  const s = mk([start(300000), { kind: 'start', acc: 'nu', date: '2026-01-04', v: 100000, inv: '2026-02' }, buy('nu', 'mer', 100000, '2026-02-05')], { '2026-02': { mer: 100000 } });
  const st = E.cardStatus(s, E.compute(s, '2026-02'), 'nu', '2026-02-06');
  assert.deepEqual([st.toPay, st.set, st.missing, st.bare], [100000, 100000, 0, 100000]);
  assert.deepEqual(E.autoAssign(s, '2026-02', '2026-02-06'), { 'card:nu': 100000 });
});

test('data futura: entra uma vez, com parcelas e divisão, e sai da lista', () => {
  const r = { kind: 'expense', acc: 'nu', cat: null, v: 20000, n: 2, split: [{ cat: 'mer', v: 12000 }, { cat: 'laz', v: 8000 }], freq: 'once', next: '2026-01-20' };
  const s = mk([start(100000)], {}, {}, { recs: { a: r } });
  assert.deepEqual(E.dueRecs(s, '2026-01-19'), []);
  assert.deepEqual(E.upcoming(s, '2026-01', '2026-01-10'), { mer: 6000, laz: 4000 });
  assert.deepEqual(E.upcoming(s, '2026-02', '2026-01-10'), { mer: 6000, laz: 4000 });
  const [d] = E.dueRecs(s, '2026-03-01');
  assert.deepEqual([d.dates.length, d.next], [1, null]);
});

test('estorno de compra parcelada não mexe no dinheiro livre', () => {
  const s = mk([start(300000), buy('nu', 'laz', 120000, '2026-01-05', { n: 12 })], { '2026-01': { laz: 10000 }, '2026-02': { laz: 10000 } });
  s.tx.z = E.refundOf({ ...s.tx.t0001, id: 't0001' }, accounts, '2026-02-05');
  assert.deepEqual([s.tx.z.v, s.tx.z.n, s.tx.z.first], [120000, 12, 2]);
  for (const m of ['2026-02', '2026-03', '2026-12']) assert.deepEqual([at(s, m).cats.laz.avail, at(s, m).cats['card:nu'].avail, at(s, m).rta], [20000, 0, 280000], m);
  const i = E.invoices(s, 'nu', '2026-02-06');
  assert.equal(i.list.reduce((a, x) => a + x.open, 0) - i.credit, 0);
  assert.equal(i.list.find((x) => x.total < 0).items.length, 1 + 1);   // a parcela do mês e o crédito inteiro
  // compra que entrou no app já na parcela 8 de 10: só o que foi lançado volta
  const t = E.refundOf({ ...buy('nu', null, 100000, '2026-01-10', { n: 10, first: 8, split: [{ cat: 'mer', v: 60000 }, { cat: 'laz', v: 40000 }] }), id: 'x' }, accounts, '2026-02-10');
  assert.deepEqual([t.v, t.n, t.first, t.split], [30000, 3, 2, [{ cat: 'mer', v: 18000 }, { cat: 'laz', v: 12000 }]]);
});

test('lançamento sem pote é achado também em compra dividida e em estorno', () => {
  assert.deepEqual([buy('cc', null, 1), buy('cc', 'mer', 1), { ...buy('cc', null, 1), kind: 'refund' }, buy('cc', null, 2, '', { split: [{ cat: 'mer', v: 1 }, { cat: null, v: 1 }] }), start(1)].map(E.noPot), [true, false, true, true, false]);
});

test('empréstimo: conta pelo valor pago, inclusive em compra dividida', () => {
  const l = { cat: 'fin', parcel: 50000, left: 12, since: '2026-01-01' }, left = (...t) => E.loanStatus(mk(t), l).left;
  assert.equal(left(buy('cc', 'fin', 1000, '2026-01-10')), 12);
  assert.equal(left(buy('cc', 'fin', 48000, '2026-01-10'), buy('cc', 'fin', 51000, '2026-02-10')), 10);
  assert.equal(left(buy('cc', 'fin', 25000, '2026-01-10'), buy('cc', 'fin', 25000, '2026-01-20')), 11);
  assert.equal(left(buy('cc', null, 60000, '2026-01-10', { split: [{ cat: 'fin', v: 50000 }, { cat: 'mer', v: 10000 }] })), 11);
  assert.equal(left(buy('cc', 'fin', 150000, '2026-01-10')), 9);
});

test('meta com data: avisa o que saiu e, se pedido, junta de novo', () => {
  const s = mk([start(1000000), buy('cc', 'laz', 60000, '2026-02-05')], { '2026-01': { laz: 60000 } }), calc = E.compute(s, '2026-06');
  const need = (bal) => E.targetNeed({ id: 'laz', target: { t: 'by', v: 120000, by: '2026-06', since: '2026-01', bal } }, calc, '2026-03');
  assert.deepEqual([need(false).need, need(false).used], [15000, 60000]);
  assert.deepEqual([need(true).need, need(true).used], [30000, 0]);
});

test('estouro de hoje aparece como falta do mês seguinte', () => {
  const tx = [start(100000), buy('cc', 'mer', 30000, '2026-01-05')], hole = (a, t = tx) => E.shortfall(E.compute(mk(t, a), '2026-04'), '2026-01');
  assert.equal(hole({ '2026-02': { laz: 100000 } }), 30000);
  assert.equal(hole({ '2026-02': { laz: 50000 } }), 0);
  assert.equal(hole({ '2026-02': { laz: 100000 } }, [tx[0]]), 0);
});

test('conta no campo: × e ÷ antes de + e −', () => {
  const read = (x) => Math.round(parseFloat(x) * 100);
  assert.deepEqual(['100+50*2', '+50*2', '200-100/4', '2*3*4'].map((t) => E.mathAmount(t, 1000, read)), [20000, 11000, 17500, 2400]);
});

test('resumo do mês: metas, falta, distribuído, gasto e próximos meses', () => {
  const goal = (t) => ({ target: { since: '2026-01', ...t } });
  const cats = { mer: { name: 'Mercado', ...goal({ t: 'month', v: 50000 }) }, laz: { name: 'Lazer', ...goal({ t: 'refill', v: 30000 }) }, via: { name: 'Viagem', ...goal({ t: 'by', v: 60000, by: '2026-06' }) } };
  const s = mk([start(1000000), buy('nu', 'mer', 60000, '2026-01-04'), buy('cc', null, 1000, '2026-01-04'), { kind: 'start', acc: 'nu', date: '2026-01-01', v: 20000 }], { '2026-01': { mer: 20000, laz: 5000 }, '2026-03': { mer: 7000 } }, cats);
  // mercado: 40.000 de estouro no cartão, que vence a meta; lazer: 25.000; viagem: 10.000; cartão: só a dívida antiga
  assert.deepEqual(E.summary(s, E.compute(s, '2027-01'), '2026-01', '2026-01-05'), { goals: 90000, missing: 95000, assigned: 25000, spent: 61000, ahead: [{ m: '2026-03', v: 7000 }] });
  // com dinheiro de sobra, Distribuir dá exatamente o que o resumo diz que falta
  let seed = 11; const r = (n) => (seed = (seed * 48271) % 2147483647) % n;
  for (let k = 0; k < 150; k++) {
    const date = () => `2026-0${1 + r(3)}-${E.pad(1 + r(28))}`, a = {};
    const txs = [start(900000000), ...Array.from({ length: 15 }, () => r(4) ? buy(['cc', 'nu', 'it'][r(3)], ['mer', 'laz', 'via', null][r(4)], 1 + r(60000), date(), { n: 1 + r(5) }) : pay(['nu', 'it'][r(2)], 1 + r(30000), date()))];
    for (let i = 0; i < 6; i++) (a['2026-0' + (1 + r(4))] ||= {})[['mer', 'laz', 'via', 'card:nu'][r(4)]] = r(40000);
    const x = mk(txs, a, cats), today = '2026-03-28', plan = E.autoAssign(x, '2026-03', today);
    assert.equal(Object.values(plan).reduce((p, v) => p + v, 0), E.summary(x, E.compute(x, '2027-03'), '2026-03', today).missing, 'caso ' + k);
  }
});
