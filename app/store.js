// Guarda e sincroniza os dados. Um documento "base" (contas, categorias, ajustes) e um por mês.
// Cada gravação envia só os campos alterados, então dois aparelhos não apagam o trabalho um do outro.
const isObj = (x) => x && typeof x === 'object' && !Array.isArray(x);
export function merge(a, b) {
  const out = { ...(isObj(a) ? a : {}) };
  for (const [k, v] of Object.entries(b)) out[k] = isObj(v) ? merge(out[k], v) : v;
  return out;
}
// Valor anterior dos campos que um patch vai mudar (null = não existia). Serve para desfazer.
export function inverse(cur, patch) {
  const out = {};
  for (const [k, v] of Object.entries(patch)) out[k] = isObj(v) && isObj(cur?.[k]) ? inverse(cur[k], v) : cur?.[k] ?? null;
  return out;
}

export function toState(docs) {
  const base = docs.base || {}, s = { settings: {}, accounts: {}, cats: {}, loans: {}, recs: {}, ...base, assigned: {}, tx: {} };
  for (const [id, d] of Object.entries(docs)) if (id.startsWith('m-')) {
    s.assigned[id.slice(2)] = d.assigned || {};
    for (const [k, t] of Object.entries(d.tx || {})) if (t) s.tx[k] = t;
  }
  for (const k of ['accounts', 'cats', 'loans', 'recs']) s[k] = Object.fromEntries(Object.entries(s[k] || {}).filter(([, v]) => v));
  return s;
}

export function createStore(onChange) {
  let docs = {}, col = null, live = false, mode = 'loading', error = null, waiting = true;
  let pending = {}, flying = {}, busy = false;
  const known = new Set();
  const view = () => { let d = { ...docs }; for (const p of [flying, pending]) for (const [id, v] of Object.entries(p)) d[id] = merge(d[id], v); return d; };
  const emit = () => onChange({ state: toState(view()), mode, live, error, saving: busy || Object.keys(pending).length > 0 });

  async function flush() {
    if (busy || mode !== 'cloud' || !live) return;
    busy = true;
    while (Object.keys(pending).length) {
      const id = Object.keys(pending)[0], patch = pending[id];
      delete pending[id]; flying = { [id]: patch };
      try {
        for (let tries = 0; ; tries++) {
          try {
            if (known.has(id)) await col.doc(id).update(patch); else await col.doc(id).set(merge({}, patch));
            break;
          } catch (e) {
            if (tries || e?.code === 'quota_exceeded' || e?.code === 'revoked') throw e;
            if (e?.code === 'invalid_argument') known.has(id) ? known.delete(id) : known.add(id);
            else await new Promise((r) => setTimeout(r, 600 + Math.random() * 900));
          }
        }
        known.add(id); docs = { ...docs, [id]: merge(docs[id], patch) }; error = null;
      } catch (e) {
        pending[id] = pending[id] ? merge(patch, pending[id]) : patch;
        error = e?.code === 'quota_exceeded' ? 'O espaço do banco de dados acabou.' : 'Não consegui salvar. Suas últimas mudanças ainda estão só nesta tela.';
        break;
      } finally { flying = {}; }
    }
    busy = false; emit();
  }

  return {
    // patch: { idDoDocumento: { campos } }. Devolve o patch que desfaz a mudança.
    commit(patch) {
      const cur = view(), undo = {};
      for (const [id, p] of Object.entries(patch)) { undo[id] = inverse(cur[id], p); pending[id] = merge(pending[id], p); }
      if (mode !== 'cloud') { docs = view(); pending = {}; }
      emit(); flush();
      return undo;
    },
    retry() { error = null; emit(); flush(); },
    docs: view,
    demo(seed) { mode = 'demo'; docs = seed; pending = {}; error = null; emit(); },
    exitDemo() { docs = {}; mode = col ? 'cloud' : 'loading'; emit(); this.open(); },
    async open() {
      mode = 'loading'; error = null; emit();
      const slow = setTimeout(() => { if (waiting && mode !== 'demo') { error = 'Seus dados estão demorando para chegar. Confira a internet.'; emit(); } }, 10000);
      const [db, user] = window.claude?.use ? await Promise.all([window.claude.use('db'), window.claude.use('user')]) : [null, null];
      const uid = await user?.id?.();
      if (!db || !uid) { clearTimeout(slow); if (mode !== 'demo') { mode = 'offline'; error = null; emit(); } return; }
      this.stop?.();
      col = db.collection('data/users/' + uid);
      this.stop = col.onSnapshot((snap) => {
        if (mode === 'demo') return;
        const next = {};
        for (const d of snap.docs) { next[d.id] = d.data(); if (!snap.metadata.fromCache) known.add(d.id); }
        if (snap.metadata.fromCache && !snap.docs.length) return;   // vazio sem confirmação não quer dizer vazio
        docs = next; mode = 'cloud';
        if (!snap.metadata.fromCache) { live = true; waiting = false; clearTimeout(slow); if (error?.startsWith('Seus dados')) error = null; }
        emit(); flush();
      }, () => { clearTimeout(slow); live = false; error = 'A conexão com seus dados caiu. Feche e abra o app.'; emit(); });
    },
  };
}

// Patch que traz de volta uma cópia exportada. `replace`: apaga o que existe aqui e não está nela.
export function restorePatch(cur, copy, replace) {
  const out = structuredClone(copy), home = {};
  for (const [doc, d] of Object.entries(copy)) for (const [id, t] of Object.entries(d?.tx || {})) if (t) home[id] = doc;
  const drop = (doc, field, id) => { const d = (out[doc] ||= {}); (d[field] ||= {})[id] = null; };
  for (const [doc, d] of Object.entries(cur)) {
    for (const field of doc === 'base' ? ['accounts', 'cats', 'loans', 'recs'] : ['tx', 'assigned']) for (const [id, x] of Object.entries(d?.[field] || {})) {
      if (x === null || copy[doc]?.[field]?.[id] !== undefined) continue;
      if (replace || (field === 'tx' && home[id])) drop(doc, field, id);   // lançamento que mudou de mês não fica em dobro
    }
  }
  out.base.guide = null;
  return out;
}
