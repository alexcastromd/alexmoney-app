// Fluxo completo no navegador, com um banco simulado compartilhado entre dois aparelhos.
const { chromium, devices } = require('playwright');
const http = require('http'), fs = require('fs'), path = require('path'), assert = require('assert/strict');
const root = path.join(__dirname, '../app'), shots = process.env.SHOTS;
const type = { '.js': 'text/javascript', '.css': 'text/css', '.html': 'text/html', '.woff2': 'font/woff2' };
const srv = http.createServer((q, r) => { const f = path.join(root, q.url === '/' ? 'index.html' : q.url.split('?')[0]); if (!fs.existsSync(f)) { r.writeHead(404); return r.end(); } r.writeHead(200, { 'content-type': type[path.extname(f)] }); r.end(fs.readFileSync(f)); });
const mergeDeep = (a, b) => { const o = { ...a }; for (const k in b) o[k] = b[k] && typeof b[k] === 'object' && !Array.isArray(b[k]) ? mergeDeep(o[k] && typeof o[k] === 'object' ? o[k] : {}, b[k]) : b[k]; return o; };

(async () => {
  await new Promise((r) => srv.listen(0, r));
  const url = `http://localhost:${srv.address().port}/`, db = {}, pages = [], errors = [];
  const browser = await chromium.launch();
  async function device(opts) {
    const ctx = await browser.newContext({ locale: 'pt-BR', colorScheme: process.env.DARK ? 'dark' : 'light', ...opts });
    const p = await ctx.newPage(); pages.push(p);
    p.on('pageerror', (e) => errors.push(e.message)); p.on('console', (m) => m.type() === 'error' && !/Failed to load|ERR_/.test(m.text()) && errors.push(m.text()));
    await p.route(/fonts\.g/, (r) => r.abort());
    await p.exposeFunction('dbWrite', async (kind, id, data) => {
      if (kind === 'update' && !db[id]) return 'invalid_argument';
      db[id] = kind === 'set' ? data : mergeDeep(db[id], data);
      for (const q of pages) await q.evaluate((d) => window.push?.(d), db).catch(() => {});
      return null;
    });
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
  const { deviceScaleFactor, ...iphone } = devices['iPhone 13'];
  const a = await device({ ...iphone, defaultBrowserType: undefined, deviceScaleFactor: 1 });
  const shot = async (p, n) => { if (shots) { await p.waitForTimeout(450); await p.screenshot({ path: `${shots}/${n}.png` }); } };
  const wide = async (p, n) => assert.ok(await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth), 'rolagem lateral em ' + n);
  const tap = (p, t) => p.getByRole('button', { name: t }).first().click();
  const submit = (p) => p.locator('dialog .save').first().click();
  const go = (p, t) => p.locator('.pivot button', { hasText: t }).click();
  const pot = (p, t) => p.locator('.pot', { hasText: t }), free = (p) => p.locator('.free').innerText();
  const TABS = ['Mês', 'Movimentos', 'Contas', 'Análise'];

  // demonstração: todas as telas abrem e nada é salvo
  await shot(a, '0-inicio'); await tap(a, 'Ver com dados fictícios');
  for (const t of TABS) { await go(a, t); await wide(a, t); await shot(a, 'demo-' + t); }
  await go(a, 'Mês'); await pot(a, 'Mercado').locator('.who').click(); await shot(a, 'demo-pote');
  const jar = await a.locator('#vessel').boundingBox(), before = await a.inputValue('#assign');
  await a.mouse.move(jar.x + 40, jar.y + 150); await a.mouse.down(); await a.mouse.move(jar.x + 40, jar.y + 30); await a.mouse.up();
  assert.notEqual(await a.inputValue('#assign'), before); await tap(a, 'Fechar');
  await pot(a, 'Nubank').locator('.who').click(); await wide(a, 'fatura'); await shot(a, 'demo-fatura'); await tap(a, 'Voltar ao mês');
  // cobrir um pote no vermelho com outro; mudar um valor antes de distribuir; corrigir o que passou
  if (await pot(a, 'Coisas da casa').locator('.pill').innerText() !== '0,00') {
    await pot(a, 'Coisas da casa').locator('.who').click(); await shot(a, 'demo-cobrir'); await wide(a, 'cobrir'); await a.getByRole('button', { name: 'Cobrir', exact: true }).click(); await a.waitForTimeout(150);
    assert.match(await pot(a, 'Coisas da casa').locator('.pill').innerText(), /^0,00/);
  }
  await a.locator('.pour').click(); const one = a.locator('[data-plan]').first(); await one.fill('1,00'); assert.match(await a.innerText('#psumm'), /livres/); await shot(a, 'demo-distribuir'); await wide(a, 'distribuir');
  await one.fill('abc'); await submit(a); assert.match(await a.innerText('#err'), /não entendi/); await one.fill('1,00'); await submit(a); await a.waitForTimeout(150);
  const viagem = pot(a, 'Viagens').locator('input'); await viagem.fill('90000'); await viagem.press('Enter'); await a.waitForTimeout(150);
  assert.match(await a.locator('.pour').innerText(), /Corrigir/); await a.locator('.pour').click(); await shot(a, 'demo-corrigir'); assert.match(await a.innerText('#psumm'), /livres R\$\s0,00/); await submit(a); await a.waitForTimeout(150);
  assert.match(await a.locator('.free').innerText(), /Livre em[\s\S]*0,00/);
  await pot(a, 'Reserva').locator('.who').click(); await tap(a, 'Editar pote'); await a.locator('#capidea button').first().click(); assert.notEqual(await a.inputValue('#ccap'), ''); await shot(a, 'demo-reserva'); await wide(a, 'reserva'); await submit(a); await a.waitForTimeout(150);
  assert.match(await pot(a, 'Reserva').innerText(), /Falta|Juntou/);
  await a.setViewportSize({ width: 360, height: 640 });
  for (const t of TABS) { await go(a, t); await wide(a, t + ' 360'); await shot(a, '360-' + t); }
  await a.setViewportSize({ width: 390, height: 664 }); assert.deepEqual(db, {});
  await tap(a, 'Usar os meus'); await tap(a, 'Começar sem o guia');

  // contas
  await tap(a, 'Adicionar conta'); await a.fill('#aname', 'Nubank conta'); await a.fill('#abal', '3.000,00'); await submit(a);
  await go(a, 'Contas');
  await a.getByRole('button', { name: 'Cartão', exact: true }).click(); await a.fill('#aname', 'Nubank'); await a.fill('#aclose', '3'); await a.fill('#adue', '10'); await a.fill('#aopen', '500'); await submit(a);
  const b = await device({ viewport: { width: 1200, height: 800 } });
  await b.waitForSelector('.pot'); assert.match(await pot(b, 'Nubank').innerText(), /Falta 500,00/); assert.match(await free(b), /3\.000,00/);

  // distribuir direto na tabela, com conta; comprar por frase no outro aparelho
  const cell = pot(b, 'Roupas').locator('input');
  await cell.fill('60'); await cell.press('Enter'); await cell.fill('+40'); await cell.press('Enter'); await b.waitForTimeout(200);
  assert.equal(await cell.inputValue(), '100,00'); assert.match(await free(b), /2\.900,00/);
  await go(a, 'Mês'); await tap(a, 'O que aconteceu?'); await a.fill('#say', 'tênis 600 em 6x nubank');
  assert.match(await a.innerText('#got'), /6x de R\$\s100,00[\s\S]*Nubank[\s\S]*Roupas/); await shot(a, 'frase'); await submit(a);
  await a.waitForSelector('text=Lançado'); await a.waitForTimeout(200);
  assert.match(await pot(b, 'Roupas').locator('.pill').innerText(), /^0,00/);
  await b.locator('.hz [aria-pressed=true] + button').click();
  assert.match(await pot(b, 'Roupas').locator('.pill').innerText(), /−100,00/);
  await pot(a, 'Nubank').locator('.who').click(); assert.match(await free(a), /500,00/);

  // pagar parte, desfazer, parcelar
  await tap(a, 'Pagar'); await a.fill('#v', '200'); await submit(a); await a.waitForTimeout(150); assert.match(await free(a), /de R\$\s400,00/);
  await tap(a, 'Desfazer'); await a.waitForTimeout(150); assert.match(await free(a), /de R\$\s600,00/);
  await tap(a, 'Parcelei'); await a.fill('#rv', '500'); await a.fill('#rn', '5'); await a.fill('#rp', '120');
  assert.match(await a.locator('#rsum').innerText(), /100,00/); await submit(a); await a.waitForTimeout(150); assert.match(await free(a), /de R\$\s100,00/);

  // renda da PJ separa imposto
  await tap(a, 'Preencher lançamento'); await a.locator('#seg button', { hasText: 'Renda' }).click(); await a.fill('#v', '1000'); await a.check('#pj');
  assert.equal(await a.inputValue('#tax'), '150,00'); await shot(a, 'lancar'); await submit(a); await a.waitForTimeout(150);
  await tap(a, 'Voltar ao mês'); assert.match(await free(a), /3\.750,00/);   // 3.000 − 100 + 850

  // dividir em potes: não deixa salvar se a soma não fecha
  await tap(a, 'Preencher lançamento'); await a.fill('#v', '80'); await a.fill('#desc', 'Atacado'); await a.selectOption('#acc', { label: 'Nubank' }); await a.selectOption('#cat', '+');
  await a.selectOption('#sc0', 'mer'); await a.fill('#sv0', '50'); await a.selectOption('#sc1', 'cas'); await a.fill('#sv1', '20'); await submit(a);
  assert.match(await a.innerText('#err'), /somar/); await a.fill('#sv1', '30'); await shot(a, 'dividir'); assert.equal(await a.innerText('#err'), ''); await submit(a); await a.waitForTimeout(150);
  assert.match(await pot(a, 'Mercado').locator('.pill').innerText(), /−50,00/); assert.match(await pot(a, 'Coisas da casa').locator('.pill').innerText(), /−30,00/);
  await a.locator('.chips button', { hasText: 'No vermelho' }).click(); assert.equal(await a.locator('.pot', { hasText: 'Roupas' }).count(), 0); await tap(a, 'Todos');

  // agendar: o de hoje entra na hora, uma vez só, e desfazer tira tudo
  const txs = () => Object.values(db).flatMap((x) => Object.values(x.tx || {})).filter((t) => t?.desc === 'Academia').length;
  await tap(a, 'Preencher lançamento'); await a.fill('#v', '90'); await a.fill('#desc', 'Academia'); await a.selectOption('#cat', 'sau'); await a.selectOption('#freq', 'month'); await submit(a); await a.waitForTimeout(250);
  assert.equal(txs(), 1); await go(a, 'Movimentos'); assert.match(await a.locator('.page').innerText(), /Agendados\s+Academia/); await shot(a, 'agendado');
  await tap(a, 'Desfazer'); await a.waitForTimeout(200); assert.equal(txs(), 0); assert.doesNotMatch(await a.locator('.page').innerText(), /Academia/);

  // data futura: fica agendada uma vez, sem mexer no saldo; quando a data chega, entra e sai da lista
  const day = (n) => a.evaluate((k) => { const x = new Date(); x.setDate(x.getDate() + k); return `${x.getFullYear()}-${String(x.getMonth() + 1).padStart(2, '0')}-${String(x.getDate()).padStart(2, '0')}`; }, n);
  await tap(a, 'Preencher lançamento'); await a.fill('#v', '70'); await a.fill('#desc', 'Dentista'); await a.fill('#date', await day(3)); await submit(a); await a.waitForTimeout(200);
  assert.match(await a.locator('.page').innerText(), /Agendados\s+Dentista\s+.*uma vez/); assert.ok(!Object.values(db).some((x) => Object.values(x.tx || {}).some((t) => t?.desc === 'Dentista')));
  await a.locator('.item', { hasText: 'Dentista' }).click(); await shot(a, 'agendado-uma-vez'); await a.fill('#date', await day(0)); await submit(a); await a.waitForTimeout(200);
  assert.doesNotMatch(await a.locator('.page').innerText(), /Agendados/); await a.locator('.item', { hasText: 'Dentista' }).click(); await tap(a, 'Apagar lançamento'); await a.waitForTimeout(150);

  // observação no formulário; a busca acha
  await a.locator('.item', { hasText: 'Atacado' }).click(); await a.fill('#note', 'nota na gaveta'); await shot(a, 'observacao'); await submit(a); await a.waitForTimeout(200);
  await a.fill('#q', 'gaveta'); assert.match(await a.innerText('#rows'), /Atacado[\s\S]*nota na gaveta/); await a.fill('#q', ''); await a.waitForTimeout(150);

  // estornar a compra parcelada: o formulário vem pronto; desfazer volta
  await a.locator('.item', { hasText: 'Tênis' }).click(); await tap(a, 'Estornar esta compra'); await wide(a, 'estorno'); await shot(a, 'estorno');
  assert.deepEqual([await a.inputValue('#v'), await a.inputValue('#n'), await a.inputValue('#first')], ['600,00', '6', '1']);
  await submit(a); await a.waitForTimeout(200); assert.match(await a.locator('.page').innerText(), /Estorno Tênis/); await tap(a, 'Desfazer'); await a.waitForTimeout(150);

  // importar duas vezes: a segunda não traz nada
  await go(a, 'Contas');
  const d = await a.evaluate(() => { const x = new Date(); return `${String(x.getDate()).padStart(2, '0')}/${String(x.getMonth() + 1).padStart(2, '0')}/${x.getFullYear()}`; });
  const file = { name: 'e.csv', mimeType: 'text/csv', buffer: Buffer.from(`Data,Valor,Identificador,Descrição\n${d},-45.90,x1,Padaria <b>Sol</b>\n${d},-200.00,x2,Pagamento de fatura\n`) };
  for (const n of [2, 0]) {
    await tap(a, 'Importar extrato'); await a.setInputFiles('#ifile', file); await a.waitForSelector('.imp');
    await shot(a, 'importar' + n); assert.equal(await a.innerText('#igo'), 'Importar ' + n);
    if (n) await submit(a); else await tap(a, 'Fechar'); await a.waitForTimeout(150);
  }
  assert.match(await a.locator('.money').innerText(), /3\.754,10/);

  // JSON colado: o que é de antes do saldo inicial não entra; cada item vai para a sua conta
  const back = await a.evaluate(() => { const x = new Date(); x.setDate(x.getDate() - 1); return `${x.getFullYear()}-${String(x.getMonth() + 1).padStart(2, '0')}-${String(x.getDate()).padStart(2, '0')}`; });
  const iso = d.split('/').reverse().join('-');
  await tap(a, 'Importar extrato'); await a.locator('.paste summary').click(); await shot(a, 'json');
  await a.fill('#ipaste', '{"app":"alexmoney","docs":{}}'); await tap(a, 'Ler'); assert.match(await a.innerText('#err'), /Importar cópia/);
  await a.fill('#ipaste', JSON.stringify([{ data: back, valor: 10, descricao: 'Antigo' }, { data: iso, valor: 12, descricao: 'Livro <i>x</i>', pote: 'Cursos e livros' }, { data: iso, valor: 120, descricao: 'Curso', conta: 'Nubank', parcelas: 3 }, { valor: 3 }]));
  await tap(a, 'Ler'); assert.equal(await a.innerText('#igo'), 'Importar 2'); assert.match(await a.innerText('#irows'), /antes do saldo inicial/); assert.match(await a.innerText('#irows'), /Mais 1 sem data/);
  await wide(a, 'importar json'); await a.locator('#irows').scrollIntoViewIfNeeded(); await shot(a, 'json-linhas'); await submit(a); await a.waitForTimeout(150);
  assert.match(await a.locator('.money').innerText(), /3\.742,10/);
  assert.equal(Object.values(db).flatMap((x) => Object.values(x.tx || {})).find((t) => t?.desc === 'Curso').n, 3);
  await tap(a, 'Desfazer'); await a.waitForTimeout(200); assert.match(await a.locator('.money').innerText(), /3\.754,10/);

  // conta que começa no dia 1, com saldo zero, guarda a data
  await a.getByRole('button', { name: 'Conta', exact: true }).click(); await a.locator('dialog').getByRole('button', { name: 'Inter', exact: true }).click(); assert.equal(await a.inputValue('#aname'), 'Inter conta'); await wide(a, 'bancos'); await a.fill('#adate', back); await shot(a, 'conta'); await submit(a); await a.waitForTimeout(150);
  assert.ok(Object.values(db).flatMap((x) => Object.values(x.tx || {})).some((t) => t?.kind === 'start' && t.v === 0 && t.date === back)); await tap(a, 'Desfazer'); await a.waitForTimeout(150);

  // conferir a conta com o banco
  await a.locator('.item', { hasText: 'Nubank conta' }).click(); assert.equal(await a.locator('#rows time + ul b').count(), 0);
  assert.match(await a.innerText('.bal'), /Conferido\s*R\$\s2\.754,10/);
  await tap(a, 'Conferir'); await a.fill('#rbal', '3.754,10'); assert.match(await a.innerText('#rdiff'), /Bateu/); await shot(a, 'conferir'); await submit(a); await a.waitForTimeout(150);
  assert.match(await a.innerText('.bal'), /Conferido\s*R\$\s3\.754,10/);

  // empréstimo, cópia, distribuir e recarga
  await go(a, 'Contas'); await a.getByRole('button', { name: 'Empréstimo', exact: true }).click(); await a.fill('#lname', 'Faculdade'); await a.fill('#lparcel', '420'); await a.fill('#lleft', '90'); await submit(a); await a.waitForTimeout(150);
  assert.match(await a.locator('.item', { hasText: 'Faculdade' }).innerText(), /90 parcelas/);
  await tap(a, 'Exportar tudo'); assert.ok(JSON.parse((await a.evaluate(() => window.saved)).data).docs.base);
  await go(a, 'Mês'); await a.locator('.pour').click(); await shot(a, 'distribuir'); await submit(a); await a.waitForTimeout(250);
  const all = async (p) => [await free(p), ...(await p.locator('.pot .pill').allInnerTexts())], want = await all(a);
  await a.reload(); await a.waitForSelector('.pot'); assert.deepEqual(await all(a), want);
  await b.locator('.hz .now').click(); assert.deepEqual(await all(b), want); await wide(b, 'computador'); await shot(b, 'desk');
  await go(b, 'Análise'); await shot(b, 'desk-analise');
  assert.deepEqual(errors, []);
  console.log('Fluxo completo OK');
  await browser.close(); srv.close();
})().catch((e) => { console.error(e); process.exit(1); });
