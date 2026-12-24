// Motor de cálculo. Funções puras, sem tela e sem rede. Todo valor é inteiro, em centavos.
// As regras estão explicadas em docs/REGRAS.md; os testes, em tests/engine.test.js.

export const NONE = '_';                       // pseudocategoria "Sem categoria"
export const cardKey = (id) => 'card:' + id;   // envelope de pagamento de um cartão

// ---------- datas (texto local, nunca UTC) ----------
export const pad = (n) => String(n).padStart(2, '0');
export const iso = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
export const monthOf = (date) => date.slice(0, 7);
export const addM = (m, n) => {
  const t = +m.slice(0, 4) * 12 + +m.slice(5, 7) - 1 + n;
  return `${Math.floor(t / 12)}-${pad((t % 12) + 1)}`;
};
export const diffM = (a, b) => (+b.slice(0, 4) - +a.slice(0, 4)) * 12 + (+b.slice(5, 7) - +a.slice(5, 7));
export const daysIn = (m) => new Date(+m.slice(0, 4), +m.slice(5, 7), 0).getDate();
export const dayIn = (m, day) => `${m}-${pad(Math.min(day, daysIn(m)))}`;
const maxM = (a, b) => (a > b ? a : b);

// ---------- cartão ----------
// Mês de vencimento da fatura em que uma compra cai. Compra no dia do fechamento já vai para a próxima.
export function invoiceOf(card, date) {
  const m = monthOf(date);
  const closing = date < dayIn(m, card.close) ? m : addM(m, 1);
  return card.due > card.close ? closing : addM(closing, 1);
}
export const dueDate = (card, inv) => dayIn(inv, card.due);
export const closeDate = (card, inv) => dayIn(card.due > card.close ? inv : addM(inv, -1), card.close);

// Divide o total em n parcelas; os centavos que sobram ficam na primeira.
export function parcels(total, n) {
  const base = Math.floor(total / n);
  return Array.from({ length: n }, (_, i) => (i ? base : total - base * (n - 1)));
}

export const partsOf = (tx) => (tx.split?.length ? tx.split : [{ cat: tx.cat, v: tx.v }]);
// Gasto ou estorno com alguma parte ainda sem pote.
export const noPot = (tx) => (tx.kind === 'expense' || tx.kind === 'refund') && partsOf(tx).some((p) => !p.cat || p.cat === NONE);
// Rascunho do estorno total de uma compra, já com as parcelas que caíram até hoje.
export function refundOf(tx, accounts, today) {
  const ls = expand(tx, accounts), n = ls.length ? ls[0].n - ls[0].k + 1 : 1, sum = (l) => l.reduce((a, x) => a + x.out, 0);
  const size = partsOf(tx).map((p, i) => ({ cat: p.cat, v: sum(ls.slice(i * n, (i + 1) * n)) }));
  return { kind: 'refund', acc: tx.acc, cat: tx.cat, desc: tx.desc ? `Estorno ${tx.desc}` : 'Estorno', v: sum(ls), split: tx.split?.length ? size : null, date: today, n, first: Math.min(n, Math.max(1, diffM(monthOf(tx.date), monthOf(today)) + 1)) };
}

// Um gasto (ou estorno) vira uma linha por parcela, cada uma com seu mês de orçamento e sua fatura.
export function expand(tx, accounts) {
  const sign = tx.kind === 'refund' ? -1 : 1;
  const card = accounts[tx.acc]?.type === 'card' ? accounts[tx.acc] : null;
  const n = card ? tx.n || 1 : 1;
  const first = Math.min(tx.first || 1, n);      // parcela em que o lançamento começa (compra já em andamento)
  const m0 = monthOf(tx.date);
  const inv0 = card && (tx.inv || invoiceOf(card, tx.date));
  // Compra dividida: cada parte tem a sua categoria e as suas parcelas.
  const parts = partsOf(tx);
  // Estorno de compra parcelada: `first` = parcelas que já caíram. Elas voltam agora; as outras anulam, mês a mês,
  // as parcelas que ainda viriam. O crédito entra inteiro em uma fatura só.
  if (sign < 0 && n > 1) return parts.flatMap((part) => {
    const all = parcels(part.v, n), back = [all.slice(0, first).reduce((a, b) => a + b, 0), ...all.slice(first)];
    return back.map((v, i) => ({ id: tx.id, tx, cat: part.cat || NONE, acc: tx.acc, card: true, out: -v, m: addM(m0, i), date: i ? dayIn(addM(m0, i), +tx.date.slice(8)) : tx.date, inv: inv0, k: first + i, n }));
  });
  return parts.flatMap((part) => parcels(part.v, n).slice(first - 1).map((v, i) => ({
    id: tx.id, tx, cat: part.cat || NONE, acc: tx.acc, card: !!card, out: sign * v,
    m: addM(m0, i),
    date: i ? dayIn(addM(m0, i), +tx.date.slice(8)) : tx.date,
    inv: inv0 && addM(inv0, i), k: first + i, n,
  })));
}

const list = (o) => Object.entries(o || {}).filter(([, v]) => v).map(([id, v]) => ({ ...v, id }));
export const txList = (state) => list(state.tx).sort((a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : a.id < b.id ? -1 : 1));
export const accList = (state) => list(state.accounts).sort((a, b) => (a.ord || 0) - (b.ord || 0));
export const catList = (state) => list(state.cats).sort((a, b) => (a.ord || 0) - (b.ord || 0));

// ---------- orçamento ----------
// Calcula todos os meses, do primeiro lançamento até `until`.
export function compute(state, until) {
  const accounts = state.accounts || {};
  const txs = txList(state);
  const cards = accList(state).filter((a) => a.type === 'card').map((a) => a.id);
  const lines = txs.filter((t) => t.kind === 'expense' || t.kind === 'refund').flatMap((t) => expand(t, accounts));
  const assignedMonths = Object.keys(state.assigned || {}).filter((m) => Object.values(state.assigned[m] || {}).some(Boolean));
  const start = [...txs.map((t) => monthOf(t.date)), ...assignedMonths, until].sort()[0];

  const by = {};   // agrupa por mês
  const slot = (m) => (by[m] ||= { lines: [], txs: [] });
  for (const l of lines) slot(l.m).lines.push(l);
  for (const t of txs) slot(monthOf(t.date)).txs.push(t);

  const months = {};
  let carry = {}, rta = 0, lost = 0, cash = 0;
  for (let m = start; m <= until; m = addM(m, 1)) {
    const { lines: ls = [], txs: ts = [] } = by[m] || {};
    const assigned = state.assigned?.[m] || {};
    const cats = {};
    const cat = (id) => (cats[id] ||= { carry: carry[id] || 0, assigned: 0, inflow: 0, cashOut: 0, cardOut: {}, cardMiss: {}, avail: 0, overCash: 0, overCard: 0 });
    for (const id of Object.keys(carry)) cat(id);
    for (const c of cards) cat(cardKey(c));
    let income = 0, earned = 0, totalAssigned = 0;
    for (const [id, v] of Object.entries(assigned)) if (v) { cat(id).assigned = v; totalAssigned += v; }

    const pay = {};
    for (const t of ts) {
      const isCard = accounts[t.acc]?.type === 'card';
      if (t.kind === 'income') {
        // A fatia de imposto da PJ entra direto no envelope de impostos; só o resto fica livre.
        const tax = t.taxCat ? t.tax || 0 : 0;
        if (tax) cat(t.taxCat).inflow += tax;
        income += t.v - tax; earned += t.v - tax; cash += t.v;
      } else if ((t.kind === 'start' || t.kind === 'adjust') && !isCard) {
        income += t.v; cash += t.v;
      } else if (t.kind === 'transfer' && accounts[t.to]?.type === 'card') {
        pay[t.to] = (pay[t.to] || 0) + t.v; cash -= t.v;
      }
    }
    for (const l of ls) {
      const c = cat(l.cat);
      if (l.card) c.cardOut[l.acc] = (c.cardOut[l.acc] || 0) + l.out;
      else { c.cashOut += l.out; cash -= l.out; }
    }

    const funded = {};
    for (const [id, c] of Object.entries(cats)) {
      if (id.startsWith('card:')) continue;
      const net = Object.values(c.cardOut).reduce((a, b) => a + b, 0);
      c.spent = c.cashOut + net;
      c.avail = c.carry + c.assigned + c.inflow - c.spent;
      // Dinheiro cobre primeiro o que já saiu da conta; o que falta fica no crédito, até o total gasto no cartão.
      const purchases = Object.values(c.cardOut).reduce((a, b) => a + Math.max(0, b), 0);
      c.overCard = Math.min(Math.max(0, -c.avail), purchases);
      c.overCash = Math.max(0, -c.avail) - c.overCard;
      let gap = c.overCard;
      for (const acc of Object.keys(c.cardOut).reverse()) {   // o cartão usado por último fica descoberto primeiro
        const miss = Math.min(gap, Math.max(0, c.cardOut[acc]));
        gap -= miss; c.cardMiss[acc] = miss;
        funded[acc] = (funded[acc] || 0) + c.cardOut[acc] - miss;
      }
    }
    for (const id of cards) {
      const p = cat(cardKey(id));
      p.funded = funded[id] || 0; p.paid = pay[id] || 0; p.spent = p.paid;
      p.avail = p.carry + p.assigned + p.funded - p.paid;
      p.overCash = Math.max(0, -p.avail);
    }

    rta += income - totalAssigned - lost;
    const lostBefore = lost;
    lost = 0; carry = {};
    let overCard = 0;
    for (const [id, c] of Object.entries(cats)) {
      lost += c.overCash; overCard += c.overCard;
      if (c.avail > 0) carry[id] = c.avail;
    }
    months[m] = { m, cats, income, earned, assigned: totalAssigned, rta, lostBefore, overCash: lost, overCard, cash };
  }
  return { months, start, until };
}

// "Livre para distribuir" no mês: desconta o que já foi distribuído em meses futuros
// sem renda desses mesmos meses para bancar.
export function free(calc, m) {
  const here = calc.months[m];
  if (!here) return 0;
  let run = 0, worst = 0;
  for (let k = addM(m, 1); k <= calc.until; k = addM(k, 1)) {
    run += calc.months[k].assigned - calc.months[k].income;
    worst = Math.max(worst, run);
  }
  return here.rta - worst;
}

// Quanto faltará no mês seguinte por causa dos estouros de `m`, mesmo que hoje o livre pareça bastar.
export function shortfall(calc, m) {
  const here = calc.months[m];
  if (!here?.overCash) return 0;
  let run = here.overCash, worst = 0;
  for (let k = addM(m, 1); k <= calc.until; k = addM(k, 1)) {
    run += calc.months[k].assigned - calc.months[k].income;
    worst = Math.max(worst, run);
  }
  return Math.max(0, worst - here.rta) - Math.max(0, -free(calc, m));
}

// ---------- metas ----------
// Devolve { need, due, ask, used } para o mês. need = quanto ainda falta distribuir neste mês;
// ask = quanto a meta pede no mês, já tendo recebido ou não;
// used = quanto já saiu do pote no período de uma meta com data (pode ter sido para outra coisa).
// Em mês futuro (depois de `current`), a sobra de agora não conta: ela ainda pode ser gasta.
// `coming`: gastos agendados que ainda vão cair neste mês.
export function targetNeed(cat, calc, m, current = m, coming = 0) {
  const t = cat.snooze === m ? null : cat.target, row = calc.months[m]?.cats[cat.id];
  const assigned = row?.assigned || 0, carry = row?.carry || 0;
  const over = Math.max(0, coming - (row?.avail || 0));
  if (!t || m < (t.since || m)) return { need: over, ask: 0 };
  let need = 0, due = null, ask = t.v, used = 0;
  if (t.t === 'month') need = t.v - assigned;
  else if (t.t === 'refill') { ask = Math.max(0, t.v - (m > current ? 0 : carry)); need = ask - assigned; }
  else if (t.t === 'by') {
    due = t.by; ask = 0;
    if (t.rep) while (due < m) due = addM(due, t.rep);
    if (due >= m) {
      // Conta o que foi distribuído no período, não o saldo: pagar o IPVA em 3 vezes não reabre a meta.
      const begin = t.rep ? maxM(t.since || m, addM(due, 1 - t.rep)) : t.since || m;
      let got = begin > current ? 0 : calc.months[begin]?.cats[cat.id]?.carry || 0;
      for (let k = begin; k < m; k = addM(k, 1)) got += calc.months[k]?.cats[cat.id]?.assigned || 0;
      for (let k = begin; k <= m; k = addM(k, 1)) used += calc.months[k]?.cats[cat.id]?.spent || 0;
      // `bal`: a meta olha o saldo do pote, então o que saiu volta a ser pedido.
      if (t.bal) got = begin > current ? got : carry;
      ask = Math.ceil(Math.max(0, t.v - got) / (diffM(m, due) + 1));
      need = ask - assigned;
    }
  }
  return { need: Math.max(0, need, over), due, ask, used: t.bal ? 0 : Math.max(0, used) };
}

// Resumo do mês: total das metas, o que falta (igual ao que Distribuir daria com dinheiro de sobra),
// distribuído, gasto e o que já foi distribuído nos meses seguintes.
export function summary(state, calc, m, today) {
  const row = calc.months[m], cats = row?.cats || {}, soon = upcoming(state, m, today), shown = catList(state).filter((c) => !c.hidden);
  let goals = 0, missing = 0, spent = 0; const miss = {}, ahead = [];
  for (const c of shown) {
    const n = targetNeed(c, calc, m, monthOf(today), soon[c.id]);
    goals += n.ask; missing += n.need;
    for (const [acc, v] of Object.entries(cats[c.id]?.cardMiss || {})) miss[acc] = (miss[acc] || 0) + v;
  }
  // Cobrir o pote já separa o dinheiro da fatura: esse pedaço não conta duas vezes.
  if (m === monthOf(today)) for (const a of accList(state)) if (a.type === 'card' && !a.archived) missing += Math.max(0, cardStatus(state, calc, a.id, today).bare - (miss[a.id] || 0));
  for (const [id, c] of Object.entries(cats)) if (!id.startsWith('card:')) spent += c.spent || 0;
  for (let k = addM(m, 1); k <= calc.until; k = addM(k, 1)) if (calc.months[k].assigned) ahead.push({ m: k, v: calc.months[k].assigned });
  return { goals, missing, assigned: row?.assigned || 0, spent, ahead };
}

// ---------- faturas ----------
export function invoices(state, cardId, today) {
  const card = { ...state.accounts[cardId], id: cardId };
  const map = {};
  const at = (inv) => (map[inv] ||= { inv, total: 0, items: [], close: closeDate(card, inv), due: dueDate(card, inv) });
  let pool = 0;
  for (const t of txList(state)) {
    if ((t.kind === 'expense' || t.kind === 'refund') && t.acc === cardId) {
      if (t.kind === 'refund') for (const p of partsOf(t)) {   // uma linha por parte, com o crédito inteiro
        const i = at(t.inv || invoiceOf(card, t.date));
        i.total -= p.v; i.items.push({ id: t.id, tx: t, cat: p.cat || NONE, date: t.date, out: -p.v, k: 1, n: 1 });
      } else for (const l of expand(t, state.accounts)) { const i = at(l.inv); i.total += l.out; i.items.push(l); }
    } else if ((t.kind === 'start' || t.kind === 'adjust') && t.acc === cardId) {
      const i = at(t.inv || invoiceOf(card, t.date));
      i.total += t.v; i.items.push({ id: t.id, tx: t, date: t.date, out: t.v, k: 1, n: 1 });
    } else if (t.kind === 'transfer' && t.to === cardId) pool += t.v;
  }
  at(invoiceOf(card, today));                    // a fatura aberta sempre aparece
  const all = Object.values(map).sort((a, b) => (a.inv < b.inv ? -1 : 1));
  for (const i of all) if (i.total < 0) pool -= i.total;   // fatura negativa vira crédito
  let rolled = 0;
  for (const i of all) {                         // pagamentos quitam sempre a fatura mais antiga primeiro
    const owed = Math.max(0, i.total);
    i.paid = Math.min(pool, owed); pool -= i.paid; i.open = owed - i.paid;
    i.late = i.due < today && i.open > 0;
    if (i.late) rolled += i.open;
    i.status = i.due < today ? (i.open ? 'late' : 'past') : today < i.close ? (i.inv === invoiceOf(card, today) ? 'open' : 'future') : 'closed';
  }
  return { list: all, rolled, credit: pool, card };
}

// Situação de um cartão hoje: próxima fatura a pagar, quanto já está separado e quanto falta.
export function cardStatus(state, calc, cardId, today) {
  const inv = invoices(state, cardId, today);
  const set = calc.months[monthOf(today)]?.cats[cardKey(cardId)]?.avail || 0;
  const coming = inv.list.filter((i) => i.due >= today);
  const next = coming.find((i) => i.open > 0) || coming.find((i) => i.status === 'open') || coming[0];
  const toPay = (next?.open || 0) + inv.rolled;
  const limitInv = invoiceOf(inv.card, today);
  // Dívida lançada: tudo até a fatura aberta. Parcelas de faturas futuras ficam em `future`.
  const owed = inv.list.filter((i) => i.inv <= limitInv).reduce((a, i) => a + i.open, 0) - inv.credit;
  const future = inv.list.filter((i) => i.inv > limitInv).reduce((a, i) => a + i.open, 0);
  // Sobra: reserva maior que tudo o que já entrou no orçamento até este mês (ex.: depois de um estorno).
  const month = monthOf(today);
  const booked = txList(state).reduce((a, t) => {
    if (t.kind === 'transfer') return t.to === cardId ? a - t.v : a;
    if (t.acc !== cardId) return a;
    if (t.kind === 'expense' || t.kind === 'refund') return a + expand(t, state.accounts).reduce((b, l) => b + (l.m <= month ? l.out : 0), 0);
    return monthOf(t.date) <= month ? a + t.v : a;
  }, 0);
  // missing: falta para a próxima fatura. bare: falta para toda a dívida que já entrou no orçamento.
  const missing = Math.max(0, toPay - set);
  return { ...inv, next, toPay, set, missing, bare: Math.max(missing, booked - set), owed, future, spare: Math.max(0, set - Math.max(0, booked)) };
}

export function accountBalance(state, accId) {
  let v = 0;
  for (const t of txList(state)) {
    if (t.acc === accId) v += t.kind === 'expense' || t.kind === 'transfer' ? -t.v : t.v;
    if (t.to === accId) v += t.v;
  }
  return v;
}

// ---------- empréstimos ----------
// Saldo devedor estimado pelas parcelas que faltam (tabela Price); rate = juros ao mês, em %.
// Parcelas pagas: soma o que saiu do pote em cada mês e divide pelo valor da parcela, arredondando.
// Assim, um pagamento pequeno não vale uma parcela, e juros ou desconto de poucos reais não atrapalham.
export function loanPaid(state, loan) {
  const by = {};
  for (const t of txList(state)) if ((t.kind === 'expense' || t.kind === 'refund') && t.date >= loan.since) {
    for (const p of partsOf(t)) if (p.cat === loan.cat) by[monthOf(t.date)] = (by[monthOf(t.date)] || 0) + (t.kind === 'refund' ? -p.v : p.v);
  }
  return loan.parcel > 0 ? Object.values(by).reduce((a, v) => a + Math.floor(Math.max(0, v) / loan.parcel + 0.5), 0) : 0;
}
export function loanStatus(state, loan) {
  const left = Math.max(0, loan.left - loanPaid(state, loan));
  const r = (loan.rate || 0) / 100;
  const balance = Math.round(r ? (loan.parcel * (1 - (1 + r) ** -left)) / r : loan.parcel * left);
  return { left, balance, interest: loan.parcel * left - balance };
}

// ---------- sugestões ----------
// De onde tirar para cobrir um estouro: o maior saldo entre envelopes sem compromisso marcado.
export function coverSource(state, calc, m, catId) {
  const row = calc.months[m]?.cats || {};
  const locked = new Set([catId, state.settings?.taxCat, ...list(state.loans).map((l) => l.cat)]);
  const spare = (c) => (row[c.id]?.avail || 0);
  return catList(state)
    .filter((c) => !locked.has(c.id) && c.target?.t !== 'by' && spare(c) > 0)
    .sort((a, b) => spare(b) - spare(a))[0] || null;
}

// Distribui o dinheiro livre por prioridade. Devolve { chave: valor a somar }, sem mudar o estado.
export function autoAssign(state, m, today, until = addM(m, 12)) {
  const s = { ...state, assigned: { ...state.assigned, [m]: { ...(state.assigned?.[m] || {}) } } };
  const plan = {}, soon = upcoming(state, m, today);
  let calc = compute(s, until);
  const give = (key, want) => {
    const v = Math.min(want, free(calc, m));
    if (v <= 0) return;
    s.assigned[m][key] = (s.assigned[m][key] || 0) + v;
    plan[key] = (plan[key] || 0) + v;
    calc = compute(s, until);
  };
  const cats = [...catList(state).filter((c) => !c.hidden)];
  for (const id of [NONE, ...cats.map((c) => c.id)]) if (id !== NONE) give(id, -(calc.months[m].cats[id]?.avail || 0));   // 1. estouros
  if (m === monthOf(today)) {                                                    // 2. faturas, pelo vencimento
    const cs = accList(state).filter((a) => a.type === 'card' && !a.archived).map((a) => cardStatus(s, calc, a.id, today));
    cs.sort((a, b) => ((a.next?.due || '9') < (b.next?.due || '9') ? -1 : 1));
    for (const c of cs) give(cardKey(c.card.id), cardStatus(s, calc, c.card.id, today).missing);
  }
  const loans = new Set(list(state.loans).map((l) => l.cat));
  const rank = (c) => (loans.has(c.id) ? 0 : c.target?.t === 'by' ? 1 : 2);     // 3. empréstimos, metas com data, mensais
  const due = (c) => targetNeed(c, calc, m, monthOf(today)).due || '9';
  for (const c of cats.sort((a, b) => rank(a) - rank(b) || (due(a) < due(b) ? -1 : due(a) > due(b) ? 1 : 0))) give(c.id, targetNeed(c, calc, m, monthOf(today), soon[c.id]).need);
  if (m === monthOf(today)) for (const a of accList(state)) if (a.type === 'card' && !a.archived) give(cardKey(a.id), cardStatus(s, calc, a.id, today).bare);   // 4. resto da dívida
  return plan;
}

// Outras formas de distribuir. Devolve { chave: diferença a aplicar }; pode passar do livre, a tela avisa.
export function assignLike(state, calc, m, kind) {
  const plan = {}, prev = (n) => calc.months[addM(m, -n)]?.cats || {};
  const keys = [...catList(state).filter((c) => !c.hidden).map((c) => c.id), ...accList(state).filter((a) => a.type === 'card' && !a.archived).map((a) => cardKey(a.id))];
  for (const k of keys) {
    const isCard = k.startsWith('card:'), now = calc.months[m]?.cats[k]?.assigned || 0;
    if (isCard && kind !== 'last' && kind !== 'zero') continue;
    let want = 0;
    if (kind === 'last') want = prev(1)[k]?.assigned || 0;
    if (kind === 'spent') want = Math.max(0, prev(1)[k]?.spent || 0);
    if (kind === 'avg') {
      const had = [1, 2, 3].filter((n) => calc.months[addM(m, -n)]);
      want = had.length ? Math.max(0, Math.round(had.reduce((a, n) => a + (prev(n)[k]?.spent || 0), 0) / had.length)) : 0;
    }
    if (want !== now) plan[k] = want - now;
  }
  return plan;
}

// ---------- agendados ----------
// 'once' é um lançamento com data futura: entra uma vez e sai da lista (next = null).
export function nextDate(rec, date = rec.next) {
  if (rec.freq === 'once') return null;
  if (rec.freq === 'week') { const d = new Date(+date.slice(0, 4), +date.slice(5, 7) - 1, +date.slice(8) + 7); return iso(d); }
  return dayIn(addM(monthOf(date), rec.freq === 'year' ? 12 : 1), rec.day || +date.slice(8));
}
// Ocorrências que já venceram. O id é fixo por data: dois aparelhos abertos juntos não duplicam.
export function dueRecs(state, today) {
  return list(state.recs).filter((r) => r.next && r.next <= today).map((r) => {
    const dates = []; let d = r.next;
    while (d && d <= today && dates.length < 60) { dates.push(d); d = nextDate(r, d); }
    return { rec: r, next: d, dates: dates.map((date) => ({ id: `r-${r.id}-${date}`, date })) };
  });
}
export function upcoming(state, m, today) {
  const out = {};
  for (const r of list(state.recs)) if (r.kind === 'expense' && r.next) {
    for (let d = r.next, i = 0; d && monthOf(d) <= m && i < 400; d = nextDate(r, d), i++) {
      if (d > today) for (const l of expand({ ...r, date: d }, state.accounts || {})) if (l.m === m && l.cat !== NONE) out[l.cat] = (out[l.cat] || 0) + l.out;
    }
  }
  return out;
}

// ---------- conferência e relatórios ----------
export function clearedBalance(state, accId) {
  return accountBalance({ ...state, tx: Object.fromEntries(Object.entries(state.tx).filter(([, t]) => t && (t.clr || t.kind === 'start' || t.kind === 'adjust'))) }, accId);
}

// Idade do dinheiro: média de dias entre a entrada do dinheiro e as 10 últimas saídas em que ele foi usado.
export function moneyAge(state) {
  const card = (id) => state.accounts[id]?.type === 'card', day = (d) => Date.UTC(+d.slice(0, 4), +d.slice(5, 7) - 1, +d.slice(8)) / 864e5;
  const ins = [], ages = [];
  for (const t of txList(state)) {
    const flow = t.kind === 'transfer' ? (card(t.to) ? -t.v : 0) : card(t.acc) ? 0 : t.kind === 'expense' ? -t.v : t.v;
    if (flow > 0) ins.push({ d: day(t.date), v: flow });
    if (flow < 0) {
      let left = -flow, sum = 0;
      while (left > 0 && ins.length) { const use = Math.min(left, ins[0].v); sum += use * (day(t.date) - ins[0].d); ins[0].v -= use; left -= use; if (!ins[0].v) ins.shift(); }
      if (-flow - left > 0) ages.push(sum / (-flow - left));
    }
  }
  const last = ages.slice(-10);
  return last.length ? Math.round(last.reduce((a, b) => a + b, 0) / last.length) : null;
}

// Gasto por categoria e renda × gasto nos meses pedidos.
export function report(calc, months) {
  const cats = {}, flow = [];
  for (const m of months) {
    const row = calc.months[m]; let out = 0;
    for (const [id, c] of Object.entries(row?.cats || {})) if (!id.startsWith('card:') && c.spent) { cats[id] = (cats[id] || 0) + c.spent; out += c.spent; }
    const tax = Object.values(row?.cats || {}).reduce((a, c) => a + (c.inflow || 0), 0);
    flow.push({ m, in: (row?.earned || 0) + tax, out });
  }
  return { cats, flow, total: Object.values(cats).reduce((a, b) => a + b, 0) };
}

// "100+50", "+50" (soma ao atual) e "-20" (tira do atual). `read` converte um número escrito em centavos.
export function mathAmount(text, current, read) {
  const s = String(text).replace(/\s|R\$/g, '');
  if (!s) return 0;
  const parts = s.match(/[+\-*/]?[\d.,]+/g);
  if (!parts || parts.join('') !== s) return null;
  const rel = /^[+\-]/.test(s) && !(s[0] === '-' && current < 0);
  let v = rel ? current : 0, term = 0;             // × e ÷ vêm antes de + e −
  for (const p of parts) {
    const op = /[+\-*/]/.test(p[0]) ? p[0] : '+', n = read(p.replace(/^[+\-*/]/, ''));
    if (n === null || (op === '/' && !n)) return null;
    if (op === '*') term = (term * n) / 100;
    else if (op === '/') term = (term * 100) / n;
    else { v += term; term = op === '-' ? -n : n; }
  }
  return Math.round(v + term);
}
