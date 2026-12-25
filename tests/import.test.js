import test from 'node:test';
import assert from 'node:assert/strict';
import * as I from '../app/import.js';
import { expand } from '../app/engine.js';

const state = {
  accounts: { nuc: { name: 'Nubank conta', type: 'cash' }, nu: { name: 'Nubank', type: 'card', close: 3, due: 10 }, bb: { name: 'Banco do Brasil', type: 'cash' } },
  cats: { mer: { name: 'Mercado', words: 'mercado,padaria' }, rou: { name: 'Roupas', words: 'tenis' } }, tx: {},
};

test('valores em formato brasileiro e americano', () => {
  for (const [t, v] of [['1.234,56', 123456], ['R$ 1.234,56', 123456], ['-12,5', -1250], ['1,234.56', 123456], ['1234.56', 123456], ['1.200', 120000], ['12.50', 1250], ['85', 8500], ['', null], ['abc', null]]) assert.equal(I.money(t), v, t);
});

test('OFX com e sem fechamento de tags', () => {
  const r = I.parseOFX('<OFX><BANKTRANLIST><STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20260110120000[-3:BRT]<TRNAMT>-45.90<FITID>a1<MEMO>PADARIA &amp; CIA\n</STMTTRN><STMTTRN><DTPOSTED>20260111</DTPOSTED><TRNAMT>100,00</TRNAMT><FITID>a2</FITID><NAME>PIX</NAME></STMTTRN></BANKTRANLIST></OFX>');
  assert.deepEqual(r, [{ date: '2026-01-10', v: -4590, desc: 'PADARIA & CIA', ref: 'a1' }, { date: '2026-01-11', v: 10000, desc: 'PIX', ref: 'a2' }]);
});

test('CSV: Nubank cartão, Nubank conta e banco com ponto e vírgula', () => {
  assert.deepEqual(I.parseCSV('date,title,amount\n2026-01-10,"Loja, X - Parcela 2/10",59.90\n')[0], { date: '2026-01-10', v: 5990, desc: 'Loja, X - Parcela 2/10', ref: null });
  assert.deepEqual(I.parseCSV('Data,Valor,Identificador,Descrição\n10/01/2026,-20.00,abc,Pix enviado\n')[0], { date: '2026-01-10', v: -2000, desc: 'Pix enviado', ref: 'abc' });
  const r = I.parseCSV('Extrato conta;;;\nData;Histórico;Valor;Saldo\n10/01/2026;SALDO ANTERIOR;;1.000,00\n11/01/2026;Mercado;-1.234,56;0\n');
  assert.deepEqual(r, [{ date: '2026-01-11', v: -123456, desc: 'Mercado', ref: null }]);
});

test('duplicados: por identificador, por valor e data, e parcela já projetada', () => {
  const s = { ...state, tx: {
    a: { kind: 'expense', acc: 'nu', cat: 'mer', v: 5000, date: '2026-01-10', desc: 'Mercado' },
    b: { kind: 'expense', acc: 'nu', cat: 'rou', v: 60000, n: 6, date: '2026-01-05', desc: 'Tenis' } } };
  const rows = [
    { date: '2026-01-11', v: 5000, desc: 'MERCADO SP' }, { date: '2026-01-11', v: 5000, desc: 'MERCADO SP' },
    { date: '2026-02-05', v: 10000, desc: 'Tenis - Parcela 2/6' }, { date: '2026-01-20', v: -7000, desc: 'Pagamento recebido' },
    { date: '2026-01-12', v: 3000, desc: 'Geladeira 3/10' }];
  const p = I.propose(s, 'nu', rows, true);
  assert.deepEqual(p.map((x) => x.on), [false, true, false, false, true]);
  assert.equal(p[1].tx.cat, 'mer');
  assert.deepEqual([p[4].tx.v, p[4].tx.n, p[4].tx.first], [30000, 10, 3]);
});

test('extrato: pagamento de fatura vira transferência para o cartão', () => {
  const p = I.propose(state, 'nuc', [{ date: '2026-01-10', v: -9000, desc: 'Pagamento de fatura Nubank' }], false)[0].tx;
  assert.deepEqual([p.kind, p.to, p.v], ['transfer', 'nu', 9000]);
});

const json = (x) => I.parseFile(JSON.stringify(x));

test('JSON: formatos aceitos e itens inválidos', () => {
  const r = json({ gastos: [{ data: '10/01/2026', valor: 85.9, 'Descrição': 'Padaria' }, { date: '2026-01-11', amount: '1.234,56', tipo: 'renda', id: 7 }] });
  assert.deepEqual(r.map((x) => [x.date, x.v, x.desc, x.kind, x.ref]), [['2026-01-10', 8590, 'Padaria', null, null], ['2026-01-11', 123456, '', 'income', '7']]);
  assert.equal(I.parseFile('```json\n[{"data":"2026-01-10","valor":5}]\n```')[0].v, 500);
  assert.equal(json({ data: '2026-01-10', valor: 5 }).length, 1);
  const bad = [{ valor: 5 }, { data: '2026-02-31', valor: 5 }, { data: '2026-01-10' }, { data: '2026-01-10', valor: 5, parcelas: 60 }, { data: '2026-01-10', valor: 5, parcelas: 3, parcela: 4 }, { data: '2026-01-10', valor: 5, fatura: 'janeiro' }, null, 3];
  assert.ok(json(bad).every((x) => x.bad));
  assert.deepEqual(I.parseFile('{quebrado'), []);
});

test('JSON: conta, pote, parcelas, fatura e tipo de cada item', () => {
  const p = I.propose(state, 'bb', json([
    { data: '2026-01-10', valor: 600, descricao: 'Presente', conta: 'nubank', pote: 'ROUPAS', parcelas: 6, fatura: '2026-03' },
    { data: '2026-01-10', valor: 50, descricao: 'Padaria' }, { data: '2026-01-10', valor: 90, tipo: 'renda' },
    { data: '2026-01-10', valor: 70, tipo: 'transferencia', para: 'Nubank' }, { data: '2026-01-10', valor: 70, tipo: 'transferencia', para: 'Inter' },
    { data: '2026-01-10', valor: 20, conta: 'Inter' }, { data: '2026-01-20', valor: 90, tipo: 'renda' }, { data: '2026-01-10', valor: 90, tipo: 'renda', conta: 'Nubank' }]), true, '2026-01-15');
  assert.deepEqual([p[0].tx.acc, p[0].tx.cat, p[0].tx.v, p[0].tx.n, p[0].tx.inv, p[0].tx.clr], ['nu', 'rou', 60000, 6, '2026-03', false]);
  assert.deepEqual([p[1].tx.acc, p[1].tx.kind, p[1].tx.cat], ['bb', 'expense', 'mer']);
  assert.deepEqual([p[2].tx.kind, p[3].tx.kind, p[3].tx.to], ['income', 'transfer', 'nu']);
  assert.deepEqual(p.map((x) => x.on), [true, true, true, true, false, false, false, false]);
  assert.deepEqual(p.map((x) => x.block), [false, false, false, false, true, false, true, true]);
});

test('JSON: importar de novo não duplica, nem compra parcelada', () => {
  const rows = json([{ data: '2026-01-10', valor: 600, conta: 'Nubank', parcelas: 6 }, { data: '2026-01-10', valor: 50 }]);
  const tx = Object.fromEntries(I.propose(state, 'bb', rows, true).map((x, i) => ['t' + i, x.tx]));
  assert.deepEqual(I.propose({ ...state, tx }, 'bb', rows, true).map((x) => x.skip), ['já lançado', 'já lançado']);
});

test('começo no meio do mês: não conta de novo o que já estava no saldo', () => {
  const s = { ...state, tx: {
    a: { kind: 'start', acc: 'nuc', v: 100000, date: '2026-01-15' },
    b: { kind: 'start', acc: 'nu', v: 80000, date: '2026-01-15', inv: '2026-02' } } };
  const conta = I.propose(s, 'nuc', [{ date: '2026-01-05', v: 400000, desc: 'Salário' }, { date: '2026-01-15', v: -1000, desc: 'Café' }, { date: '2026-01-16', v: -2000, desc: 'Almoço' }], false);
  assert.deepEqual(conta.map((x) => [x.on, x.skip || x.warn]), [[false, 'antes do saldo inicial'], [true, 'mesmo dia do saldo inicial'], [true, null]]);
  const rows = [{ date: '2025-12-20', v: 5000, desc: 'Mercado' }, { date: '2026-01-10', v: 3000, desc: 'Geladeira 3/10' }, { date: '2025-12-10', v: 3000, desc: 'Sofá 2/10' }, { date: '2026-01-10', v: 3000, desc: 'Fogão 10/10' }, { date: '2026-01-20', v: 4000, desc: 'Mercado' }];
  const fat = I.propose(s, 'nu', rows, true);
  assert.deepEqual(fat.map((x) => x.on), [false, true, true, false, true]);
  // Só as parcelas depois da fatura informada: a primeira nova vence em março.
  const lines = [1, 2].map((i) => expand({ ...fat[i].tx, id: 'x' }, state.accounts));
  assert.deepEqual(lines.map((l) => [l[0].k, l[0].inv, l.length]), [[4, '2026-03', 7], [4, '2026-03', 7]]);
  const tx = { ...s.tx, x1: fat[1].tx, x2: fat[2].tx, x4: fat[4].tx };
  assert.deepEqual(I.propose({ ...s, tx }, 'nu', rows, true).map((x) => x.on), [false, false, false, false, false]);
});

test('começo no meio do mês: fatura paga antes não abate a dívida informada depois', () => {
  const s = { ...state, tx: { a: { kind: 'start', acc: 'nuc', v: 0, date: '2026-01-01' }, b: { kind: 'start', acc: 'nu', v: 80000, date: '2026-01-15', inv: '2026-02' } } };
  const p = I.propose(s, 'nuc', [{ date: '2026-01-10', v: -9000, desc: 'Pagamento de fatura' }, { date: '2026-01-20', v: -9000, desc: 'Pagamento de fatura' }], false);
  assert.deepEqual(p.map((x) => [x.tx.kind, x.tx.to]), [['expense', null], ['transfer', 'nu']]);
});

test('lançamento por texto', () => {
  const f = (t) => { const r = I.parseText(state, t, '2026-01-15'); return [r.kind, r.v, r.n, r.acc, r.date, r.desc, r.cat]; };
  assert.deepEqual(f('tênis 600 em 6x nubank'), ['expense', 60000, 6, 'nu', '2026-01-15', 'Tênis', 'rou']);
  assert.deepEqual(f('mercado 85,90 no pix ontem'), ['expense', 8590, 1, 'nuc', '2026-01-14', 'Mercado', 'mer']);
  assert.deepEqual(f('padaria 12 débito nubank dia 20'), ['expense', 1200, 1, 'nuc', '2025-12-20', 'Padaria', 'mer']);
  assert.deepEqual(f('geladeira 10x de 250'), ['expense', 250000, 10, 'nu', '2026-01-15', 'Geladeira', null]);
  assert.deepEqual(f('recebi 4.100 bolsa'), ['income', 410000, 1, 'nuc', '2026-01-15', 'Bolsa', null]);
});

test('lançamento por texto: nomes, contas e valor digitado à mão', () => {
  const b = { accounts: { mp: { name: 'Mercado Pago', type: 'cash' }, it: { name: 'Itaú', type: 'card', close: 3, due: 10 }, nu: { name: 'Nubank', type: 'card', close: 3, due: 10 }, nuc: { name: 'Conta Nubank', type: 'cash' }, bi: { name: 'Banco Inter', type: 'cash' } },
    cats: { mer: { name: 'Mercado', words: 'mercado,padaria,pao' }, tra: { name: 'Transporte', words: 'uber,99' } }, tx: {} };
  const f = (t, v) => { const r = I.parseText(b, t, '2026-01-15', v); return [r.desc, r.v, r.acc, r.cat]; };
  assert.deepEqual(f('Mercado 45,90 no Itaú'), ['Mercado', 4590, 'it', 'mer']);
  assert.deepEqual(f('mercado 45 no mercado pago'), ['Mercado', 4500, 'mp', 'mer']);
  assert.deepEqual(f('Pão de Açúcar 120 no nubank'), ['Pão de Açúcar', 12000, 'nu', 'mer']);
  assert.deepEqual(f('gastei 45 com pão de queijo no itaú'), ['Pão de queijo', 4500, 'it', 'mer']);
  assert.deepEqual(f('luz 120 conta nubank'), ['Luz', 12000, 'nuc', null]);
  assert.deepEqual(f('conta de luz 120'), ['Conta de luz', 12000, 'it', null]);
  assert.deepEqual(f('padaria 12 inter'), ['Padaria', 1200, 'bi', 'mer']);
  assert.deepEqual(f('cinema 45 reais sala 3'), ['Cinema sala 3', 4500, 'it', null]);
  assert.deepEqual(f('99 23,50'), ['99', 2350, 'it', 'tra']);
  assert.deepEqual(f('almoço, 32,50'), ['Almoço', 3250, 'it', null]);
  assert.deepEqual(f('posto 24 horas'), ['Posto 24 horas', null, 'it', null]);
  assert.deepEqual(f('arroz 5 kg 32'), ['Arroz 5 kg', 3200, 'it', null]);
  assert.deepEqual(f('Posto 24 horas no nubank', 10000), ['Posto 24 horas', 10000, 'nu', null]);
  assert.deepEqual(f('Posto 100 no nubank', 10000), ['Posto', 10000, 'nu', null]);
});

test('sugestão de pote compara palavras inteiras', () => {
  const b = { ...state, tx: { a: { kind: 'expense', acc: 'nuc', cat: 'rou', v: 1, date: '2026-01-01', desc: 'Barbearia' }, b: { kind: 'expense', acc: 'nuc', cat: 'mer', v: 1, date: '2026-01-01', desc: 'Uber' } } };
  assert.equal(I.guessCat(b, 'Bar'), null);
  assert.equal(I.guessCat(b, 'UBER *TRIP'), 'mer');
});

test('extrato: Pix entre contas próprias vira uma transferência', () => {
  const b = { ...state, tx: { a: { kind: 'expense', acc: 'nuc', v: 50000, date: '2026-01-10', desc: 'Pix enviado Alex', ref: 'x' }, m: { kind: 'expense', acc: 'nuc', cat: 'mer', v: 50000, date: '2026-01-10', desc: 'Mercado' } } };
  const [r, again] = I.propose(b, 'bb', [{ date: '2026-01-11', v: 50000, desc: 'PIX RECEBIDO ALEX' }, { date: '2026-01-11', v: 50000, desc: 'PIX RECEBIDO MARIA' }], false);
  assert.deepEqual([r.join, r.tx.kind, r.tx.acc, r.tx.to, r.tx.date, r.on], ['a', 'transfer', 'nuc', 'bb', '2026-01-10', true]);
  assert.deepEqual([again.join, again.tx.kind], [null, 'income']);
  const after = { ...b, tx: { ...b.tx, a: r.tx } };
  assert.equal(I.propose(after, 'bb', [{ date: '2026-01-11', v: 50000, desc: 'PIX RECEBIDO ALEX' }], false)[0].skip, 'já lançado');
});

test('extrato: conta de consumo, data na descrição e repetido mais próximo', () => {
  const one = (acc, row, b = state) => I.propose(b, acc, [row], false)[0];
  assert.equal(one('nuc', { date: '2026-01-10', v: -9000, desc: 'PGTO FATURA VIVO' }).tx.kind, 'expense');
  assert.equal(one('nuc', { date: '2026-01-10', v: -9000, desc: 'Pagamento de fatura' }).tx.to, 'nu');
  assert.equal(one('nu', { date: '2026-12-06', v: -2000, desc: 'UBER 05/12' }).tx.n, undefined);
  assert.equal(one('nu', { date: '2026-06-06', v: -2000, desc: 'LOJA 05/12' }).tx.n, 12);
  assert.equal(I.parseCSV('Data;Documento;Descrição;Valor\n10/01/2026;1;A;-5,00\n11/01/2026;1;B;-6,00').filter((r) => r.ref).length, 0);
  const b = { ...state, tx: { a: { kind: 'expense', acc: 'nuc', v: 1000, date: '2026-01-08', desc: 'Café' }, z: { kind: 'expense', acc: 'nuc', v: 1000, date: '2026-01-10', desc: 'Café' } } };
  const rows = I.propose(b, 'nuc', [{ date: '2026-01-10', v: -1000, desc: 'Café' }, { date: '2026-01-06', v: -1000, desc: 'Café' }], false);
  assert.deepEqual(rows.map((r) => r.skip), ['já lançado', 'já lançado']);
});

test('frase: "no mercado" não escolhe a conta Mercado Pago', () => {
  const s = { accounts: { a: { name: 'Nubank', type: 'card', close: 1, due: 8, ord: 0 }, b: { name: 'Mercado Pago conta', type: 'cash', ord: 1 } }, cats: {}, tx: {} };
  const acc = (t) => I.parseText(s, t, '2026-01-15').acc;
  assert.equal(acc('50 no mercado'), 'a');
  assert.equal(acc('aluguel pago 1800'), 'a');
  assert.equal(acc('padaria 20 no mercado pago'), 'b');
});
