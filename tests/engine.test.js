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

test('empréstimo: conta parcelas pelo valor pago no mês', () => {
  const l = { cat: 'fin', parcel: 42000, left: 10, since: '2026-01-01' }, paid = (...t) => l.left - E.loanStatus(mk(t), l).left;
  const p = (v, d = '2026-02-10', more = {}) => buy('cc', 'fin', v, d, more);
  assert.equal(paid(p(84000)), 2);                                   // duas juntas
  assert.equal(paid(p(42000), p(1000)), 1);                          // parcela e multa
  assert.equal(paid(p(21000), p(21000, '2026-02-20')), 1);           // paga em duas metades
  assert.equal(paid(p(43500), p(43500, '2026-03-10')), 2);           // valor que varia um pouco
  assert.equal(paid(p(42000), p(42000, '2026-02-12', { kind: 'refund' })), 0);
  assert.equal(paid(p(50000, '2026-02-10', { cat: null, split: [{ cat: 'fin', v: 42000 }, { cat: 'mer', v: 8000 }] })), 1);
  assert.equal(paid(p(42000, '2025-12-10')), 0);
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
        () => { const n = 1 + r(10); return { ...buy(card, cat, v, date(), { n, first: 1 + r(n) }), kind: 'refund' }; }, () => ({ ...buy('cc', cat, v, date()), kind: 'refund' }),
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
  assert.deepEqual(['100+50*2', '200-100/2', '+10*2', '/2', '*3', '100/3*3'].map((t) => E.mathAmount(t, 1000, read)), [20000, 15000, 3000, 500, 3000, 10000]);
  const s = mk([start(10000), buy('cc', 'mer', 2000, '2026-01-11', { clr: true }), buy('cc', 'mer', 1000, '2026-01-21'), { kind: 'income', acc: 'cc', date: '2026-01-05', v: 7000 }]);
  assert.equal(E.clearedBalance(s, 'cc'), 8000);
  assert.equal(E.moneyAge(s), 15);
  const r = E.report(E.compute(s, '2026-01'), ['2026-01']);
  assert.deepEqual([r.cats, r.flow[0].in, r.flow[0].out], [{ mer: 3000 }, 7000, 3000]);
});

test('fatura coberta com dívida sem dinheiro separado', () => {
  // 1000 no cartão antes do fechamento, com dinheiro no pote; outros 1000 depois dele, sem dinheiro.
  const s = mk([start(100000), buy('nu', 'mer', 100000, '2026-01-02'), buy('nu', 'laz', 100000, '2026-01-04')], { '2026-01': { mer: 100000 } });
  const c = E.cardStatus(s, E.compute(s, '2026-02'), 'nu', '2026-01-05');
  assert.deepEqual([c.toPay, c.set, c.missing, c.uncovered], [100000, 100000, 0, 100000]);
  // Parcelas dos próximos meses ainda não são dívida deste mês.
  const p = mk([start(100000), buy('nu', 'mer', 120000, '2026-01-02', { n: 12 })], { '2026-01': { mer: 10000 } });
  assert.equal(E.cardStatus(p, E.compute(p, '2026-02'), 'nu', '2026-01-05').uncovered, 0);
});

test('empréstimo: amortizar tira o extra inteiro do saldo e encurta o prazo', () => {
  const l = { cat: 'fin', parcel: 100000, left: 48, since: '2026-01-01', rate: 2 }, st = (...t) => E.loanStatus(mk(t), l);
  assert.deepEqual([st().left, st().balance], [48, 3067312]);
  const a = st(buy('cc', 'fin', 1100000, '2026-01-10'));             // parcela + 10.000 de amortização
  assert.deepEqual([a.left, a.balance], [27, 2028658]);
  assert.equal(st(buy('cc', 'fin', 200000, '2026-02-10')).left, 46); // duas atrasadas pagas juntas
  assert.equal(st(buy('cc', 'fin', 9000000, '2026-01-10')).balance, 0);
  // Editar sem mudar as parcelas não mexe no total; mudar acerta o que falta.
  const s = mk([buy('cc', 'fin', 1100000, '2026-01-10')]);
  assert.equal(E.loanTotal(s, l, 27), 48);
  assert.equal(E.loanStatus(s, { ...l, left: E.loanTotal(s, l, 20) }).left, 20);
});

test('pote da PJ: o imposto que entrou direto conta como distribuído', () => {
  const s = mk([{ kind: 'income', acc: 'cc', date: '2026-01-05', v: 1000000, tax: 100000, taxCat: 'imp' }], {}, { imp: { name: 'Impostos', target: { t: 'month', v: 162000, since: '2026-01' } } });
  const calc = E.compute(s, '2026-02');
  assert.equal(E.targetNeed({ ...s.cats.imp, id: 'imp' }, calc, '2026-01').need, 62000);
  const g = { id: 'imp', target: { t: 'by', v: 300000, by: '2026-03', since: '2026-01' } };
  assert.equal(E.targetNeed(g, calc, '2026-01').need, 0);
  assert.equal(E.targetNeed(g, calc, '2026-02').need, 100000);
  s.tx.t0001 = buy('cc', 'imp', 90000, '2025-12-10');
  assert.equal(E.assignLike(s, E.compute(s, '2026-02'), '2026-01', 'spent').imp, undefined);
});

test('mudar o fechamento não mexe nas faturas já fechadas', () => {
  const s = mk([buy('nu', 'mer', 1000, '2026-01-02'), buy('nu', 'mer', 2000, '2026-01-05'), buy('nu', 'mer', 3000, '2026-02-04')]);
  const card = { ...s.accounts.nu, close: 1 };
  assert.deepEqual(E.pinInvoices(s, 'nu', card, '2026-01-10'), { t0000: '2026-01' });
  assert.deepEqual(E.pinInvoices(s, 'nu', s.accounts.nu, '2026-03-10'), {});
});

test('distribuir na ordem de vencimento', () => {
  const goal = (t, v, more) => ({ t, v, since: '2026-01', ...more });
  const rec = (cat, v, next) => ({ kind: 'expense', acc: 'cc', cat, v, freq: 'month', day: +next.slice(8), next });
  const s = mk([start(0), { kind: 'start', acc: 'nu', date: '2026-01-04', v: 40000 }], {}, {
    mer: { name: 'Mercado', ord: 0, target: goal('month', 50000) }, alu: { name: 'Aluguel', ord: 1 }, fin: { name: 'Faculdade', ord: 2, target: goal('month', 20000) }, ipva: { name: 'IPVA', ord: 3, target: goal('by', 30000, { by: '2026-01' }) },
  }, { recs: { r: rec('alu', 100000, '2026-01-20') }, loans: { l: { cat: 'fin', parcel: 20000, left: 10, day: 15, since: '2026-01-01' } } });
  const plan = (v) => { s.tx.t0000.v = v; return E.autoAssign(s, '2026-01', '2026-01-05'); };
  assert.deepEqual(plan(20000), { fin: 20000 });                                         // vence dia 15
  assert.deepEqual(plan(130000), { fin: 20000, alu: 100000, ipva: 10000 });              // dia 20, depois o fim do mês
  assert.deepEqual(plan(200000), { fin: 20000, alu: 100000, ipva: 30000, 'card:nu': 40000, mer: 10000 });   // fatura de fevereiro, depois a meta sem data
  s.tx.t0001.date = '2025-12-04'; s.tx.t0001.inv = '2025-12';
  assert.deepEqual(plan(40000), { 'card:nu': 40000 });                                   // fatura vencida vem antes de tudo
});

test('de onde tirar: sem meta, com meta e, por último, o que já tem compromisso', () => {
  const s = mk([start(100000)], { '2026-01': { a: 10000, b: 30000, c: 20000, d: 5000 } }, {
    a: { name: 'A', ord: 2 }, b: { name: 'B', ord: 3, target: { t: 'refill', v: 30000, since: '2026-01' } }, c: { name: 'C', ord: 4, target: { t: 'by', v: 90000, by: '2026-06', since: '2026-01' } }, d: { name: 'D', ord: 5 },
  }, { recs: { r: { kind: 'expense', acc: 'cc', cat: 'a', v: 4000, freq: 'month', day: 20, next: '2026-01-20' } } });
  const c = E.compute(s, '2026-02');
  assert.deepEqual(E.sources(s, c, '2026-01', 'd').map((x) => [x.key, x.v, x.locked]), [['a', 10000, false], ['b', 30000, false], ['c', 20000, true]]);
  assert.deepEqual(E.takeBack(s, c, '2026-01', '2026-01-05'), {});
  s.tx.t0000.v = 25000;                                       // distribuiu 40.000 a mais: o agendado de A fica guardado
  assert.deepEqual(E.takeBack(s, E.compute(s, '2026-02'), '2026-01', '2026-01-05'), { a: -6000, d: -5000, b: -29000 });
});

test('virada do mês, metas do mês e renda de um mês comum', () => {
  const s = mk([start(100000), buy('cc', 'mer', 30000, '2026-01-10'), buy('nu', 'laz', 5000, '2026-01-10'), buy('cc', 'x', 2000, '2026-01-12'), { kind: 'income', acc: 'cc', date: '2026-01-05', v: 60000 }],
    { '2026-01': { mer: 50000 } }, { mer: { name: 'Mercado', target: { t: 'refill', v: 40000, since: '2026-01' } }, x: { name: 'X', ord: 3, target: { t: 'by', v: 30000, by: '2026-03', since: '2026-02' } } });
  const c = E.compute(s, '2026-04');
  assert.deepEqual(E.turnover(c, '2026-02'), { kept: 20000, cash: 2000, card: 5000 });
  assert.equal(E.turnover(c, '2026-01'), null);
  assert.equal(E.goalTotal(s, c, '2026-02'), 40000 + 15000);
  assert.equal(E.goalTotal(s, c, '2026-04'), 40000);          // a data já passou: não pede mais
  assert.equal(E.usualIncome(s, c, '2026-02'), 60000);
  s.recs = { r: { kind: 'income', acc: 'cc', v: 30000, freq: 'week', next: '2026-03-01' }, y: { kind: 'income', acc: 'cc', v: 12000, freq: 'year', next: '2026-05-01' } };
  assert.equal(E.usualIncome(s, c, '2026-02'), 131000);
  assert.equal(E.usualCost(s, c, '2026-02'), 37000);
  assert.equal(E.usualCost(s, c, '2026-01'), 40000);
});

test('guardar todo mês até juntar um total; se usar, volta a pedir', () => {
  const s = mk([start(500000), buy('cc', 'res', 20000, '2026-03-10')], { '2026-01': { res: 30000 }, '2026-02': { res: 30000 } }, { res: { name: 'Reserva', target: { t: 'month', v: 30000, cap: 70000, since: '2026-01' } } });
  const need = (m) => { const n = E.targetNeed({ ...s.cats.res, id: 'res' }, E.compute(s, m), m); return [n.need, n.ask]; };
  assert.deepEqual(need('2026-02'), [0, 30000]);
  assert.deepEqual(need('2026-03'), [10000, 10000]);
  s.assigned['2026-03'] = { res: 10000 };
  assert.deepEqual(need('2026-03'), [0, 10000]);
  assert.deepEqual(need('2026-04'), [20000, 20000]);
  s.assigned['2026-04'] = { res: 20000 };
  assert.deepEqual(need('2026-05'), [0, 0]);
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

test('renda agendada uma vez não conta como renda de todo mês', () => {
  const s = mk([start(100000)], {}, {}, { recs: { a: { kind: 'income', acc: 'cc', v: 90000, freq: 'once', next: '2026-01-20' } } });
  assert.equal(E.usualIncome(s, E.compute(s, '2026-02'), '2026-01'), 0);
});

test('estorno em cartão já pago não negativa a reserva nem cria dinheiro fantasma', () => {
  const s = mk([
    start(100000),
    buy('nu', 'mer', 30000, '2026-01-02'),
    pay('nu', 30000, '2026-01-10'),
    { ...buy('nu', 'mer', 30000, '2026-02-05'), kind: 'refund' },
  ], { '2026-01': { mer: 30000 } });
  const calc = E.compute(s, '2026-03');
  const feb = calc.months['2026-02'];
  const mar = calc.months['2026-03'];
  assert.equal(feb.cats.mer.avail, 0);
  assert.equal(feb.cats['card:nu'].avail, 0);
  assert.equal(feb.cats['card:nu'].overCash, 0);
  assert.equal(mar.rta, 70000);
  assert.equal(E.invoices(s, 'nu', '2026-02-15').credit, 30000);
  for (const m of Object.values(calc.months)) {
    const envelopes = Object.values(m.cats).reduce((a, c) => a + c.avail, 0);
    assert.equal(m.rta + envelopes + m.overCard, m.cash);
  }
});

test('estorno maior que a reserva libera só o disponível e mantém o restante como crédito na fatura', () => {
  const s = mk([
    start(100000),
    buy('nu', 'mer', 10000, '2026-01-02'),
    { ...buy('nu', 'mer', 30000, '2026-02-05'), kind: 'refund' },
  ], { '2026-01': { mer: 10000 } });
  const calc = E.compute(s, '2026-03');
  const feb = calc.months['2026-02'];
  assert.equal(feb.cats.mer.avail, 10000);
  assert.equal(feb.cats['card:nu'].avail, 0);
  assert.equal(feb.cats['card:nu'].overCash, 0);
  assert.equal(calc.months['2026-03'].rta, 90000);
  assert.equal(E.invoices(s, 'nu', '2026-02-15').credit, 20000);
  for (const m of Object.values(calc.months)) {
    const envelopes = Object.values(m.cats).reduce((a, c) => a + c.avail, 0);
    assert.equal(m.rta + envelopes + m.overCard, m.cash);
  }
});

test('estornos em vários potes no mesmo cartão respeitam a reserva de forma determinística', () => {
  const s = mk([
    start(100000),
    buy('nu', 'mer', 15000, '2026-01-02'),
    { ...buy('nu', 'mer', 10000, '2026-02-05'), kind: 'refund' },
    { ...buy('nu', 'laz', 10000, '2026-02-06'), kind: 'refund' },
  ], { '2026-01': { mer: 15000 } });
  const calc = E.compute(s, '2026-03');
  const feb = calc.months['2026-02'];
  assert.equal(feb.cats.laz.avail, 10000);
  assert.equal(feb.cats.mer.avail, 5000);
  assert.equal(feb.cats['card:nu'].avail, 0);
  assert.equal(feb.cats['card:nu'].overCash, 0);
  for (const m of Object.values(calc.months)) {
    const envelopes = Object.values(m.cats).reduce((a, c) => a + c.avail, 0);
    assert.equal(m.rta + envelopes + m.overCard, m.cash);
  }
});
