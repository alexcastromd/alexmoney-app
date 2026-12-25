// Guia do começo e cópia completa, no navegador, com um banco simulado.
const { chromium, devices } = require('playwright');
const http = require('http'), fs = require('fs'), path = require('path'), assert = require('assert/strict');
const root = path.join(__dirname, '../app'), shots = process.env.SHOTS;
const type = { '.js': 'text/javascript', '.css': 'text/css', '.html': 'text/html', '.woff2': 'font/woff2' };
const srv = http.createServer((q, r) => { const f = path.join(root, q.url === '/' ? 'index.html' : q.url.split('?')[0]); if (!fs.existsSync(f)) { r.writeHead(404); return r.end(); } r.writeHead(200, { 'content-type': type[path.extname(f)] }); r.end(fs.readFileSync(f)); });
const mergeDeep = (a, b) => { const o = { ...a }; for (const k in b) o[k] = b[k] && typeof b[k] === 'object' && !Array.isArray(b[k]) ? mergeDeep(o[k] && typeof o[k] === 'object' ? o[k] : {}, b[k]) : b[k]; return o; };

(async () => {
  await new Promise((r) => srv.listen(0, r));
  const url = `http://localhost:${srv.address().port}/`, errors = [], browser = await chromium.launch();
  async function device(db) {
    const { deviceScaleFactor, defaultBrowserType, ...iphone } = devices['iPhone 13'];
    const ctx = await browser.newContext({ ...iphone, deviceScaleFactor: 1, locale: 'pt-BR', timezoneId: 'America/Sao_Paulo', colorScheme: process.env.DARK ? 'dark' : 'light' }), p = await ctx.newPage();
    p.setDefaultTimeout(8000); p.on('pageerror', (e) => errors.push(e.message));
    await p.clock.setFixedTime(new Date('2026-12-16T15:00:00Z'));
    await p.exposeFunction('dbWrite', async (kind, id, data) => { if (kind === 'update' && !db[id]) return 'invalid_argument'; db[id] = kind === 'set' ? data : mergeDeep(db[id], data); await p.evaluate((d) => window.push(d), db); return null; });
    await p.exposeFunction('dbRead', () => db);
    await p.addInitScript(() => {
      const freeze = (o) => { if (o && typeof o === 'object') { Object.values(o).forEach(freeze); Object.freeze(o); } return o; };
      const w = async (k, id, d) => { const e = await window.dbWrite(k, id, JSON.parse(JSON.stringify(d))); if (e) throw { code: e }; };
      const col = { doc: (id) => ({ set: (d) => w('set', id, d), update: (d) => w('update', id, d) }),
        onSnapshot(cb) { window.push = (d) => cb({ docs: Object.entries(d).map(([id, x]) => ({ id, data: () => freeze(structuredClone(x)) })), metadata: { fromCache: false } }); window.dbRead().then(window.push); return () => {}; } };
      const caps = { db: { collection: () => col }, user: { id: async () => 'u1' }, downloads: { save: async (f) => { window.saved = f; } } };
      window.claude = { use: async (n) => caps[n] ?? null };
    });
    await p.goto(url); return p;
  }
  const db = {}, a = await device(db);
  const tap = (p, t) => p.getByRole('button', { name: t, exact: true }).first().click();
  const shot = async (n) => { assert.ok(await a.evaluate(() => document.documentElement.scrollWidth <= innerWidth), 'rolagem lateral em ' + n); if (shots) { await a.waitForTimeout(200); await a.screenshot({ path: `${shots}/${n}.png`, fullPage: true }); } };
  const fill = (label, v, i = 0) => a.getByLabel(label).nth(i).fill(v), next = () => tap(a, 'Continuar');
  const h1 = async (re) => { await a.locator('h1', { hasText: re }).waitFor(); };

  await shot('g0'); await tap(a, 'Montar meu orçamento'); await h1(/dezembro de 2026/); await shot('g1'); await next();
  await h1(/cada conta/); await next(); assert.match(await a.innerText('#err'), /pelo menos uma conta/);
  await tap(a, 'Nubank'); await tap(a, 'Itaú'); assert.equal(await a.getByLabel('Nome').count(), 2); await shot('g2-bancos'); await tap(a, 'Itaú');      // marcar cria a conta; desmarcar tira a que está vazia
  assert.equal(await a.getByLabel('Nome').count(), 1); assert.equal(await a.getByLabel('Nome').inputValue(), 'Nubank conta'); await fill('Saldo de hoje', '3.000,00'); await tap(a, 'Nubank'); assert.equal(await a.getByLabel('Nome').count(), 1);
  await tap(a, 'Mais uma conta'); await fill('Nome', 'Sobra', 1); await a.getByLabel('Está no cheque especial').nth(1).check();
  await tap(a, 'Mais uma conta'); await fill('Nome', 'Carteira', 2); await fill('Saldo de hoje', '100', 2);
  await tap(a, 'Tirar conta 2');                       // tirar a do meio não embaralha as outras
  assert.equal(await a.getByLabel('Nome').nth(1).inputValue(), 'Carteira'); assert.equal(await a.getByLabel('Está no cheque especial').nth(1).isChecked(), false);
  await shot('g2'); await next(); await h1(/cartões/);

  // fechar o app no meio: o rascunho continua
  await a.waitForTimeout(200); await a.reload(); await tap(a, 'Continuar de onde parei'); await h1(/cartões/);
  await tap(a, 'Nubank'); await fill('Dia do fechamento', '3'); await fill('Dia do vencimento', '10'); await fill('Fatura aberta até agora', '500'); await shot('g3');
  await tap(a, 'Etapa anterior'); assert.equal(await a.getByLabel('Saldo de hoje').first().inputValue(), '3.000,00'); await next(); await next();
  await h1(/entra/); await fill('De onde vem', 'Salário'); await fill('Valor', '4000'); await fill('Dia em que cai', '20'); await a.getByLabel('Cai em').selectOption({ label: 'Carteira' }); await shot('g4'); await next();
  await h1(/empréstimo/); await shot('g5'); await next();
  await h1(/por mês/); await fill('Aluguel e condomínio', '1800'); await a.locator('.gpot', { hasText: 'Aluguel' }).getByLabel('Já paguei').check(); await fill('Mercado', '900');
  await tap(a, 'Criar outro pote'); await fill('Nome', 'Cachorro'); await fill('Por mês', '200'); await shot('g6'); await next();
  await h1(/cada real/); assert.match(await a.innerText('#gleft'), /1\.500,00/); assert.match(await a.innerText('.page'), /Ainda entram R\$\s4\.000,00/); assert.equal(await a.getByLabel('Fatura Nubank').inputValue(), '500,00');
  await fill('Mercado', '9000'); assert.match(await a.innerText('#gleft'), /Passou/); await tap(a, 'Concluir'); assert.match(await a.innerText('#err'), /mais do que tem/);
  await fill('Mercado', '800'); assert.match(await a.innerText('#gleft'), /1\.600,00/); await shot('g7'); await tap(a, 'Concluir');
  await a.waitForSelector('.pot'); await a.waitForTimeout(250); await shot('g8'); assert.match(await a.innerText('.free'), /1\.600,00/);
  assert.match(await a.locator('.pot', { hasText: 'Nubank' }).innerText(), /Coberta/); assert.match(await a.locator('.pot', { hasText: 'Aluguel' }).innerText(), /Meta adiada/);
  assert.equal(db.base.guide, null); assert.equal(Object.values(db.base.recs)[0].next, '2026-12-20');

  // exportar, e trazer tudo de volta em um aparelho vazio
  const page = (p, t) => p.locator('.pivot button', { hasText: t }).click();
  await page(a, 'Contas'); await shot('g9'); await tap(a, 'Exportar tudo'); const saved = await a.waitForFunction(() => window.saved).then((h) => h.jsonValue());
  const file = { name: saved.filename, mimeType: 'application/json', buffer: Buffer.from(saved.data) }, db2 = {}, b = await device(db2);
  await tap(b, 'Importar uma cópia'); await b.setInputFiles('#rfile', { name: 'x.json', mimeType: 'application/json', buffer: Buffer.from('[]') }); await b.locator('#err', { hasText: 'não é uma cópia' }).waitFor();
  await b.setInputFiles('#rfile', file); await b.locator('#rinfo', { hasText: '3 contas' }).waitFor(); await b.locator('dialog .save').click(); await b.waitForSelector('.pot');
  assert.equal((await b.innerText('.page')), await (async () => { await page(a, 'Mês'); return a.innerText('.page'); })());

  // voltar ao dia da cópia apaga o que veio depois
  await page(b, 'Contas'); await b.getByRole('button', { name: 'Conta', exact: true }).click(); await b.fill('#aname', 'Inter'); await b.fill('#abal', '50'); await b.locator('dialog .save').click(); await b.locator('.item', { hasText: 'Inter' }).waitFor();
  await tap(b, 'Importar cópia'); await b.setInputFiles('#rfile', file); await b.locator('#rinfo', { hasText: '3 contas' }).waitFor(); await b.check('#rall'); if (shots) await b.screenshot({ path: `${shots}/g10.png` }); await b.locator('dialog .save').click();
  await b.waitForSelector('.pot'); await page(b, 'Contas'); assert.equal(await b.locator('.item', { hasText: 'Inter' }).count(), 0);
  assert.deepEqual(errors, []); console.log('Guia e cópia OK');
  await browser.close(); srv.close();
})().catch((e) => { console.error(e); process.exit(1); });
