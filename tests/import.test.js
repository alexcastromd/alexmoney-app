import test from 'node:test';
import assert from 'node:assert/strict';
import * as I from '../app/import.js';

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

test('lançamento por texto', () => {
  const f = (t) => { const r = I.parseText(state, t, '2026-01-15'); return [r.kind, r.v, r.n, r.acc, r.date, r.desc, r.cat]; };
  assert.deepEqual(f('tênis 600 em 6x nubank'), ['expense', 60000, 6, 'nu', '2026-01-15', 'Tênis', 'rou']);
  assert.deepEqual(f('mercado 85,90 no pix ontem'), ['expense', 8590, 1, 'nuc', '2026-01-14', 'Mercado', 'mer']);
  assert.deepEqual(f('padaria 12 débito nubank dia 20'), ['expense', 1200, 1, 'nuc', '2025-12-20', 'Padaria', 'mer']);
  assert.deepEqual(f('geladeira 10x de 250'), ['expense', 250000, 10, 'nu', '2026-01-15', 'Geladeira', null]);
  assert.deepEqual(f('recebi 4.100 bolsa'), ['income', 410000, 1, 'nuc', '2026-01-15', 'Bolsa', null]);
});
