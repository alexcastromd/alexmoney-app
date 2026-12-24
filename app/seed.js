// Categorias iniciais e dados fictícios da demonstração.
import { addM, monthOf, dayIn, iso, invoiceOf } from './engine.js';

export function starter(today) {
  
  const c = {}, groups = [];
  const add = (group, rows) => { groups.push(group); for (const [id, name, words = ''] of rows) c[id] = { name, group, words, ord: Object.keys(c).length, hidden: false, target: null }; };
  add('Casa', [['alu', 'Aluguel e condomínio', 'aluguel,condominio'], ['con', 'Luz, água e internet', 'luz,agua,internet,energia,vivo,claro,tim'], ['cas', 'Coisas da casa', 'geladeira,movel,amazon']]);
  add('Dia a dia', [['mer', 'Mercado', 'mercado,supermercado,padaria,feira,hortifruti,atacad'], ['com', 'Comer fora', 'ifood,restaurante,almoco,jantar,lanche,cafe,bar,pizza'], ['tra', 'Transporte', 'uber,99,gasolina,posto,combustivel,estacionamento,onibus,metro'], ['sau', 'Saúde', 'farmacia,drogaria,remedio,consulta,academia']]);
  add('Pessoal', [['laz', 'Lazer', 'cinema,show,ingresso,jogo'], ['rou', 'Roupas', 'tenis,roupa,camisa,calca,sapato'], ['ass', 'Assinaturas', 'netflix,spotify,icloud,apple,google,claude'], ['pre', 'Presentes', 'presente']]);
  add('Profissão', [['crm', 'Conselho e anuidades', 'crm,anuidade,sociedade'], ['est', 'Cursos e livros', 'curso,livro,congresso'], ['imp', 'Impostos e contador (PJ)', 'das,contador,contabilidade,iss,darf']]);
  add('Gastos anuais', [['car', 'IPVA e seguro', 'ipva,seguro,licenciamento'], ['irp', 'Imposto de renda', 'irpf'], ['via', 'Viagens', 'viagem,passagem,hotel,airbnb']]);
  add('Dívidas', [['jur', 'Juros e tarifas', 'juros,iof,tarifa,multa,encargos'], ['par', 'Parcelamento de fatura', 'parcelamento']]);
  add('Guardar', [['res', 'Reserva de emergência', '']]);
  return { base: { v: 1, settings: { taxCat: 'imp', taxPct: 15 }, groups, cats: c, accounts: {}, loans: {} } };
}

export function demo(today) {
  const docs = starter(today), b = docs.base, m = monthOf(today), day = +today.slice(8);
  b.accounts = {
    a1: { name: 'Nubank conta', type: 'cash', ord: 0, archived: false }, a2: { name: 'Banco do Brasil', type: 'cash', ord: 1, archived: false },
    c1: { name: 'Nubank', type: 'card', close: 3, due: 10, ord: 2, archived: false }, c2: { name: 'Itaú', type: 'card', close: 25, due: 5, ord: 3, archived: false },
  };
  const goal = (t, v, by = null, rep = null) => ({ t, v, by, rep, since: addM(m, -1) });
  const T = { alu: goal('month', 180000), con: goal('month', 32000), mer: goal('refill', 90000), com: goal('refill', 45000), tra: goal('refill', 30000), sau: goal('refill', 15000), laz: goal('refill', 25000), ass: goal('month', 9000), crm: goal('by', 90000, addM(m, 3), 12), car: goal('by', 240000, addM(m, 5), 12), res: goal('month', 30000) };
  for (const [k, v] of Object.entries(T)) b.cats[k].target = v;
  b.cats.fie = { name: 'FIES', group: 'Dívidas', words: 'fies', ord: 40, hidden: false, target: goal('month', 42000) };
  b.loans = { l1: { name: 'FIES', cat: 'fie', parcel: 42000, left: 96, rate: 0.3, day: 15, since: dayIn(addM(m, -1), 1) } };
  let i = 0;
  const put = (mm, d, t) => { const date = dayIn(mm, d); (docs['m-' + mm] ||= { assigned: {}, tx: {} }).tx['d' + i++] = { to: null, cat: null, desc: '', n: 1, first: 1, inv: null, ref: null, tax: 0, taxCat: null, split: null, clr: mm !== m, ...t, date }; };
  const p = addM(m, -1);
  put(p, 1, { kind: 'start', acc: 'a1', v: 210000, desc: 'Saldo inicial' });
  put(p, 1, { kind: 'start', acc: 'a2', v: 90000, desc: 'Saldo inicial' });
  put(p, 1, { kind: 'start', acc: 'c1', v: 138000, desc: 'Fatura que já existia' });
  const flow = (mm, last) => {
    const go = (d, t) => d <= last && put(mm, d, t);
    go(5, { kind: 'income', acc: 'a2', v: 410000, desc: 'Bolsa de mestrado' });
    go(8, { kind: 'income', acc: 'a1', v: 520000, tax: 78000, taxCat: 'imp', desc: 'Trabalhos (PJ)' });
    go(6, { kind: 'expense', acc: 'a2', cat: 'alu', v: 180000, desc: 'Aluguel' });
    go(9, { kind: 'expense', acc: 'a1', cat: 'con', v: 28740, desc: 'Luz e internet' });
    go(4, { kind: 'expense', acc: 'c1', cat: 'mer', v: 31280, desc: 'Supermercado' });
    go(12, { kind: 'expense', acc: 'c1', cat: 'com', v: 18650, desc: 'iFood' });
    go(14, { kind: 'expense', acc: 'c2', cat: 'tra', v: 16500, desc: 'Posto' });
    go(15, { kind: 'expense', acc: 'a2', cat: 'fie', v: 42000, desc: 'FIES' });
    go(16, { kind: 'expense', acc: 'c1', cat: 'mer', v: 42390, desc: 'Atacado' });
    go(18, { kind: 'expense', acc: 'c1', cat: 'ass', v: 8970, desc: 'Assinaturas' });
    go(20, { kind: 'expense', acc: 'a1', cat: 'imp', v: 62000, desc: 'DAS e contador' });
  };
  flow(p, 31); flow(m, day);
  put(p, 10, { kind: 'transfer', acc: 'a1', to: 'c1', v: 260000, desc: 'Pagamento da fatura' });
  put(m, Math.min(day, 4), { kind: 'transfer', acc: 'a2', to: 'c2', v: 26500, desc: 'Pagamento da fatura' });
  put(p, 11, { kind: 'expense', acc: 'c1', cat: 'cas', v: 319900, n: 10, desc: 'Geladeira' });
  put(p, 22, { kind: 'expense', acc: 'c2', cat: 'rou', v: 60000, n: 6, desc: 'Tênis' });
  put(m, Math.min(day, 2), { kind: 'expense', acc: 'c1', cat: 'com', v: 36420, desc: 'Jantar' });
  Object.assign(docs['m-' + p].assigned, { alu: 180000, con: 32000, mer: 90000, com: 20000, tra: 30000, ass: 9000, fie: 42000, cas: 31990, rou: 10000, crm: 15000, car: 34000, 'card:c1': 200000 });
  b.recs = { r1: { kind: 'expense', acc: 'a2', to: null, cat: 'alu', v: 180000, desc: 'Aluguel', n: 1, first: 1, tax: 0, taxCat: null, clr: false, freq: 'month', day: 6, next: dayIn(day < 6 ? m : addM(m, 1), 6) }, r2: { kind: 'income', acc: 'a2', to: null, cat: null, v: 410000, desc: 'Bolsa de mestrado', n: 1, first: 1, tax: 0, taxCat: null, clr: false, freq: 'month', day: 5, next: dayIn(day < 5 ? m : addM(m, 1), 5) } };
  (docs['m-' + m] ||= { assigned: {}, tx: {} }).assigned = { alu: 180000, con: 32000, fie: 42000 };
  return docs;
}
