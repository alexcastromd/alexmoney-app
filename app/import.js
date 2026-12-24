// Leitura de extratos (OFX, CSV, JSON), duplicados e lançamento por texto. Funções puras.
import { expand, parcels, txList, monthOf, addM, diffM, dayIn, daysIn, invoiceOf } from './engine.js';

export function money(text) {
  let s = String(text ?? '').replace(/[R$\s\u00a0]/g, '').replace(/[−–]/g, '-');
  const neg = /^-|-$|^\(.*\)$/.test(s) || /D$/i.test(s);
  s = s.replace(/[^\d.,]/g, '');
  if (!/\d/.test(s)) return null;
  if (s.includes(',') && s.lastIndexOf(',') > s.lastIndexOf('.')) s = s.replace(/\./g, '').replace(',', '.');
  else if (s.includes(',')) s = s.replace(/,/g, '');
  else if (/^\d{1,3}(\.\d{3})+$/.test(s)) s = s.replace(/\./g, '');
  const v = Math.round(parseFloat(s) * 100);
  return Number.isFinite(v) ? (neg ? -v : v) : null;
}

export const plain = (s) => String(s || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/\s+/g, ' ').trim();

export function decode(bytes) {
  try { return new TextDecoder('utf-8', { fatal: true }).decode(bytes); } catch { return new TextDecoder('windows-1252').decode(bytes); }
}

function toDate(s) {
  s = String(s || '').trim();
  let m = s.match(/^(\d{4})-?(\d{2})-?(\d{2})/);
  if (!m) { const b = s.match(/^(\d{1,2})\/(\d{1,2})\/(\d{4}|\d{2})\b/); if (b) m = [0, b[3].length === 2 ? '20' + b[3] : b[3], b[2].padStart(2, '0'), b[1].padStart(2, '0')]; }
  return m && +m[2] >= 1 && +m[2] <= 12 && +m[3] >= 1 && +m[3] <= daysIn(`${m[1]}-${m[2]}`) ? `${m[1]}-${m[2]}-${m[3]}` : null;
}

export function parseOFX(text) {
  const get = (block, tag) => (block.match(new RegExp(`<${tag}>([^<\\r\\n]*)`, 'i')) || [])[1]?.trim()
    .replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&');
  return text.split(/<STMTTRN>/i).slice(1).map((b) => {
    b = b.split(/<\/STMTTRN>|<\/BANKTRANLIST>/i)[0];
    // OFX usa ponto decimal; alguns bancos brasileiros mandam vírgula.
    const raw = get(b, 'TRNAMT') || '';
    const v = raw.includes(',') ? money(raw) : Math.round(parseFloat(raw) * 100);
    return { date: toDate(get(b, 'DTPOSTED')), v, desc: get(b, 'MEMO') || get(b, 'NAME') || '', ref: get(b, 'FITID') || null };
  }).filter((r) => r.date && Number.isFinite(r.v) && r.v);
}

function csvRows(text) {
  const head = text.split(/\r?\n/).slice(0, 15).join('\n');
  const count = (c) => head.split(c).length;
  const sep = count(';') >= count(',') && count(';') > 1 ? ';' : count('\t') > count(',') ? '\t' : ',';
  const rows = []; let row = [], cell = '', q = false;
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (q) { if (c === '"') { if (text[i + 1] === '"') { cell += '"'; i++; } else q = false; } else cell += c; }
    else if (c === '"') q = true;
    else if (c === sep) { row.push(cell); cell = ''; }
    else if (c === '\n') { row.push(cell); rows.push(row); row = []; cell = ''; }
    else if (c !== '\r') cell += c;
  }
  if (cell || row.length) { row.push(cell); rows.push(row); }
  return rows;
}

export function parseCSV(text) {
  const rows = csvRows(text.replace(/^\ufeff/, ''));
  const find = (h, res) => { for (const re of res) { const i = h.findIndex((c) => re.test(c)); if (i >= 0) return i; } return -1; };
  for (let r = 0; r < Math.min(rows.length, 25); r++) {          // o cabeçalho pode vir depois de linhas de título
    const h = rows[r].map(plain);
    const d = find(h, [/^(date|data)\b/, /data/]), a = find(h, [/^(amount|valor)\b/, /valor|amount|montante/]);
    const cr = find(h, [/^credito/]), db = find(h, [/^debito/]);
    if (d < 0 || (a < 0 && cr < 0 && db < 0)) continue;
    const t = find(h, [/^(title|descricao|historico|lancamento|estabelecimento)/, /descri|histor|detalhe|estabelec/]);
    const id = find(h, [/^(identificador|id|documento)$/]), p = find(h, [/^parcela/]);
    return rows.slice(r + 1).map((c) => {
      const v = a >= 0 ? money(c[a]) : (money(c[cr]) || 0) - Math.abs(money(c[db]) || 0);
      return { date: toDate(c[d]), v, desc: (c[t] || '').trim() + (p >= 0 && /\d\s*(\/|de)\s*\d/.test(c[p] || '') ? ` (${c[p].trim()})` : ''), ref: (id >= 0 && c[id]?.trim()) || null };
    }).filter((x) => x.date && x.v && !/^saldo\b/.test(plain(x.desc)));
  }
  return [];
}

// JSON: uma lista de lançamentos, ou um objeto com a lista dentro. O formato está em docs/IMPORTAR.md.
// Item sem data ou valor que dê para ler volta como { bad: true }, para a tela contar.
const jsonRe = /^\ufeff?\s*(?:```\w*\s*)?(?=[[{])/;
const KINDS = { gasto: 'expense', despesa: 'expense', compra: 'expense', expense: 'expense', renda: 'income', receita: 'income', entrada: 'income', income: 'income', estorno: 'refund', refund: 'refund', transferencia: 'transfer', transfer: 'transfer' };
export function parseJSON(text) {
  let d;
  try { d = JSON.parse(text.replace(jsonRe, '').replace(/```\s*$/, '')); } catch { return []; }
  const list = Array.isArray(d) ? d : d && typeof d === 'object' ? Object.values(d).find(Array.isArray) || [d] : [];
  return list.map((raw) => {
    const o = Object.fromEntries(Object.entries(raw && typeof raw === 'object' ? raw : {}).map(([k, x]) => [plain(k), x]));
    const get = (...keys) => { const x = keys.map((k) => o[k]).find((y) => y !== undefined && y !== null && y !== ''); return typeof x === 'string' ? x.trim() : typeof x === 'number' ? x : null; };
    const str = (...keys) => { const x = get(...keys); return x === null ? null : String(x); };
    const amount = get('valor', 'value', 'amount'), date = toDate(get('data', 'date')), kind = KINDS[plain(get('tipo', 'type', 'kind'))] || null;
    let v = typeof amount === 'number' ? Math.round(amount * 100) : money(amount), desc = str('descricao', 'desc', 'title', 'description', 'nome') || '';
    if (kind) v = Math.abs(v) * (kind === 'expense' || kind === 'transfer' ? -1 : 1);
    const nth = str('parcela'), of = nth && parcelOf(nth), n = get('parcelas') === null ? null : +get('parcelas'), first = n && nth && !of ? +nth : 1, inv = str('fatura');
    if (of && n === null) desc += ` (${of.k}/${of.n})`;
    const whole = (x, max) => Number.isInteger(x) && x >= 1 && x <= max;
    if (!date || !v || Math.abs(v) > 1e12 || (n !== null && (!whole(n, 48) || !whole(of ? of.k : first, n))) || (inv && !/^\d{4}-(0[1-9]|1[0-2])$/.test(inv))) return { bad: true };
    return { json: true, date, v, desc, ref: str('id'), kind, acc: str('conta', 'cartao', 'account'), to: str('para', 'to'), cat: str('pote', 'categoria', 'category'), n, first: of ? of.k : first, inv };
  });
}

export const parseFile = (text) => (jsonRe.test(text) ? parseJSON(text) : /<OFX>|<STMTTRN>/i.test(text) ? parseOFX(text) : parseCSV(text));

const parcelRe = /(?:parcela|parc\.?)?\s*\(?\b(\d{1,2})\s*(?:\/|de)\s*(\d{1,2})\b\)?/i;
export function parcelOf(desc) {
  const m = desc.match(parcelRe);
  return m && +m[1] >= 1 && +m[2] >= 2 && +m[1] <= +m[2] && +m[2] <= 48 ? { k: +m[1], n: +m[2] } : null;
}
export const cleanName = (desc) => plain(desc).replace(parcelRe, ' ').replace(/[\d*#./-]+/g, ' ').replace(/\s+/g, ' ').trim();

// Aprende com o que já foi categorizado: mesmo nome → mesma categoria da última vez.
export function guessCat(state, desc) {
  const name = cleanName(desc);
  if (!name) return null;
  let loose = null;
  for (const t of txList(state).reverse()) {
    if (!t.cat || !t.desc || t.split?.length) continue;
    const other = cleanName(t.desc);
    if (other === name) return t.cat;
    if (!loose && other.length > 3 && (name.includes(other) || other.includes(name))) loose = t.cat;
  }
  if (loose) return loose;
  for (const [id, c] of Object.entries(state.cats || {})) {
    if (c && !c.hidden && (c.words || '').split(',').some((w) => w && new RegExp(`(^|\\W)${w.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}`).test(name))) return id;
  }
  return null;
}

const gap = (a, b) => Math.abs(new Date(a) - new Date(b)) / 864e5;

// Transforma linhas do arquivo em lançamentos propostos, marcando os que já existem.
// flip: gastos vêm como valores positivos (CSV do Nubank). Não vale para linhas de JSON com "tipo".
// Cada linha volta com skip (por que não entra), warn (entra, mas convém olhar) e block (não pode entrar).
export function propose(state, accId, rows, flip, today = '9999-12-31') {
  const open = Object.entries(state.accounts).filter(([, a]) => a && !a.archived), cards = open.filter(([, a]) => a.type === 'card');
  const named = (list, name) => list.find(([id, x]) => x && !x.hidden && (id === name || plain(x.name) === plain(name)))?.[0] || null;
  const txs = txList(state), cache = {};
  const about = (id) => (cache[id] ||= look(id));
  function look(id) {
    const a = state.accounts[id], refs = new Set(), known = [], start = { date: '', inv: '' };
    for (const t of txs) {
      if (t.ref && (t.acc === id || t.to === id)) refs.add(t.ref);
      if (t.kind === 'expense' || t.kind === 'refund') {
        if (t.acc === id) for (const l of expand(t, state.accounts)) known.push({ date: l.date, v: -l.out, n: l.n });
      } else {
        if (t.acc === id) known.push({ date: t.date, v: t.kind === 'transfer' ? -t.v : t.v, n: 1 });
        if (t.to === id) known.push({ date: t.date, v: t.v, n: 1 });
      }
      if (t.kind === 'start' && t.acc === id) {   // o que veio antes deste dia já está no valor informado
        if (t.date > start.date) start.date = t.date;
        const inv = a.type === 'card' ? t.inv || invoiceOf(a, t.date) : '';
        if (inv > start.inv) start.inv = inv;
      }
    }
    return { refs, known, start };
  }
  return rows.map((r) => {
    const own = r.acc ? named(open, r.acc) : accId, acc = own || accId, a = state.accounts[acc], card = a.type === 'card', { refs, known, start } = about(acc);
    const v = flip && !r.kind ? -r.v : r.v, name = plain(r.desc), cat = r.cat ? named(Object.entries(state.cats || {}), r.cat) : null;
    const tx = { kind: r.kind || (v < 0 ? 'expense' : card ? 'refund' : 'income'), acc, date: r.date, v: Math.abs(v), desc: r.desc, ref: r.ref, clr: !r.json };
    let skip = null, warn = null, block = false;
    if (card && tx.kind === 'expense') {
      const par = r.n ? null : parcelOf(r.desc);   // "3/10" na descrição: o valor é o da parcela
      if (par) Object.assign(tx, { n: par.n, first: par.k, v: tx.v * par.n }); else if (r.n) Object.assign(tx, { n: r.n, first: r.first });
    }
    if (card && r.inv) tx.inv = r.inv;
    if (card && !r.kind && v > 0 && /pagamento|pagto|pgto/.test(name)) { tx.kind = 'cardpay'; block = true; skip = 'pagamento: lance pela conta'; }
    if (!card && tx.kind === 'expense' && !cat && /fatura|cartao de credito|pagto cartao|pgto cartao/.test(name) && cards.length) {
      tx.kind = 'transfer';
      tx.to = (cards.find(([, c]) => name.includes(plain(c.name).split(' ')[0])) || cards[0])[0];
    }
    if (r.kind === 'transfer') tx.to = r.to ? named(open, r.to) : null;
    // Começo no meio do mês: a dívida do cartão e o saldo da conta já incluem o que veio antes.
    if (start.date && r.date < start.date) {
      if (!card) skip = 'antes do saldo inicial';
      else {
        const inv = tx.inv || invoiceOf(a, r.date), gone = diffM(inv, start.inv) + 1;
        if (gone > 0 && tx.n > 1 && tx.first + gone <= tx.n) {   // só as parcelas que ainda vão cair
          tx.first += gone; tx.date = dayIn(addM(monthOf(r.date), gone), +r.date.slice(8));
          if (tx.inv) tx.inv = addM(tx.inv, gone);
          warn = 'as anteriores já estão no valor inicial do cartão';
        } else if (gone > 0) skip ||= 'já está no valor inicial do cartão';
      }
    } else if (start.date && r.date === start.date) warn = 'mesmo dia do saldo inicial';
    if (tx.kind === 'transfer' && state.accounts[tx.to]?.type === 'card' && r.date < about(tx.to).start.date) {
      tx.kind = 'expense'; tx.to = null; warn = 'fatura de antes do começo no app';   // não abate a dívida informada depois
    }
    const many = tx.n > 1, one = many ? parcels(tx.v, tx.n)[tx.first - 1] : tx.v, sum = v < 0 || tx.kind === 'expense' || tx.kind === 'transfer' ? -one : one;
    const hit = known.findIndex((k) => { const loose = many && k.n > 1; return Math.abs(k.v - sum) <= (loose ? 2 : 0) && gap(k.date, tx.date) <= (loose ? 35 : 3); });
    if (hit >= 0) known.splice(hit, 1);          // cada lançamento existente só "consome" uma linha
    if (hit >= 0 || (r.ref && refs.has(r.ref))) skip = 'já lançado';
    if (tx.kind === 'transfer' && (card || !tx.to || tx.to === acc)) { block = true; skip = card ? 'transferência precisa sair de uma conta' : 'conta de destino não encontrada'; }
    if (tx.kind === 'income' && card) { block = true; skip = 'renda não entra em cartão'; }
    if ((tx.kind === 'income' || tx.kind === 'transfer') && r.date > today) { block = true; skip = 'data futura'; }
    if (!own) skip = `não achei a conta "${r.acc}"`;
    if (tx.kind === 'expense' || tx.kind === 'refund') tx.cat = cat || guessCat(state, r.desc);
    return { tx, skip, warn: skip ? null : warn, block, on: !skip };
  });
}

const NUM = '(?:\\d{1,3}(?:\\.\\d{3})+|\\d+)(?:[.,]\\d{1,2})?';
// "tênis 600 em 6x nubank" → rascunho de lançamento para a pessoa conferir.
export function parseText(state, text, today) {
  let s = ' ' + plain(text) + ' ', date = today, n = 1, m;
  const perParcel = /\d ?x de /.test(s);        // "10x de 250" dá o valor da parcela
  const accs = Object.entries(state.accounts).filter(([, a]) => a && !a.archived);
  if ((m = s.match(/\b(?:em |de )?(\d{1,2}) ?x\b/)) && +m[1] >= 1 && +m[1] <= 48) { n = +m[1]; s = s.replace(m[0], ' '); }
  const back = (d) => { const x = new Date(today + 'T12:00'); x.setDate(x.getDate() - d); return `${x.getFullYear()}-${String(x.getMonth() + 1).padStart(2, '0')}-${String(x.getDate()).padStart(2, '0')}`; };
  if (/\banteontem\b/.test(s)) { date = back(2); s = s.replace(/\banteontem\b/, ' '); }
  else if (/\bontem\b/.test(s)) { date = back(1); s = s.replace(/\bontem\b/, ' '); }
  else if ((m = s.match(/\bdia (\d{1,2})\b/)) && +m[1] >= 1 && +m[1] <= 31) {
    const d = String(m[1]).padStart(2, '0'), here = `${monthOf(today)}-${d}`;
    date = here <= today ? here : `${addM(monthOf(today), -1)}-${d}`;
    if (!toDate(date) || new Date(date + 'T12:00').getDate() !== +d) date = today; else s = s.replace(m[0], ' ');
  }
  s = s.replace(/\bhoje\b/, ' ');
  let acc = null, best = 0;
  for (const [id, a] of accs) for (const w of [plain(a.name), ...plain(a.name).split(' ')]) {
    if (w.length > 1 && w.length > best && !/^(conta|cartao|de|do|da)$/.test(w) && s.includes(` ${w} `)) { acc = id; best = w.length; }
  }
  const wantsCard = n > 1 || /\b(credito|cartao)\b/.test(s), wantsCash = /\b(pix|debito|dinheiro)\b/.test(s);
  if (acc) {                                     // "nubank" pode ser a conta ou o cartão
    const first = plain(state.accounts[acc].name).split(' ')[0];
    const twins = accs.filter(([, a]) => plain(a.name).split(' ')[0] === first);
    const pick = twins.find(([, a]) => a.type === (wantsCash ? 'cash' : 'card'));
    if (pick && (wantsCard || wantsCash || twins.length > 1)) acc = pick[0];
    for (const w of plain(state.accounts[acc].name).split(' ')) s = s.replace(` ${w} `, ' ');
  } else acc = (accs.find(([, a]) => a.type === (wantsCash ? 'cash' : 'card')) || accs[0] || [null])[0];
  const nums = [...s.matchAll(new RegExp(`(?:r\\$ ?)?(${NUM})(?= |$)`, 'g'))];
  const pick = nums.find((x) => x[0].startsWith('r$')) || nums[nums.length - 1];
  let v = pick ? money(pick[1]) : null;
  const each = pick && n > 1 && perParcel;
  if (pick) s = s.slice(0, pick.index) + ' ' + s.slice(pick.index + pick[0].length);
  if (each) v *= n;
  const income = /\b(recebi|caiu|entrou|salario|bolsa)\b/.test(s);
  const desc = s.replace(/\b(reais|real|no|na|em|de|do|da|com|pix|debito|credito|cartao|gastei|paguei|comprei|recebi|caiu|entrou)\b/g, ' ').replace(/\s+/g, ' ').trim();
  if (income) { const c = accs.find(([, a]) => a.type === 'cash'); if (state.accounts[acc]?.type !== 'cash' && c) acc = c[0]; }
  if (state.accounts[acc]?.type !== 'card') n = 1;
  const typed = String(text).trim().split(/\s+/);  // devolve os acentos que a pessoa digitou
  const full = desc.split(' ').map((w) => typed.find((x) => plain(x) === w) || w).join(' ');
  const name = full && full[0].toUpperCase() + full.slice(1);
  return { kind: income ? 'income' : 'expense', v, n, acc, date, desc: name, cat: income ? null : guessCat(state, desc) };
}
