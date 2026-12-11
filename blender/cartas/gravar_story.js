// Grava o vídeo do story de cada carta (public/cartas/<modelo>/story/<cor>.mp4).
//
// É a própria carta da página Cartas (o mesmo HTML/CSS): ela inclina pros
// lados, o carro gira junto (folha do giro) e o brilho passa, num quadro de
// story 1080×1920 com o logo da Loov. 180 quadros (6 s a 30 fps), em laço
// perfeito (o movimento é periódico).
//
// Precisa do site rodando e de um cliente que tenha TODAS as cartas (a
// página só desenha a frente das cartas que a pessoa tem), do Playwright e
// do ffmpeg:
//   BASE=http://127.0.0.1:3010 EMAIL=... SENHA=... node blender/cartas/gravar_story.js [chave ...]
// Sem chaves, grava todas. A carta com som (Mítica) sai com o ronco do motor.
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path'), os = require('os');
const { execFileSync } = require('child_process');

const BASE = process.env.BASE || 'http://127.0.0.1:3010';
const N = 180, FPS = 30;
const RAIZ = path.resolve(__dirname, '../..');

(async () => {
  const b = await chromium.launch();
  const c = await b.newContext({ viewport: { width: 1080, height: 1920 }, deviceScaleFactor: 1 });
  const p = await c.newPage();
  p.on('pageerror', e => console.log('ERRO', e.message));
  await p.goto(BASE + '/users/sign_in');
  await p.fill('input[name="user[email]"]', process.env.EMAIL);
  await p.fill('input[name="user[password]"]', process.env.SENHA);
  await Promise.all([p.waitForNavigation(), p.press('input[name="user[password]"]', 'Enter')]);
  await p.goto(BASE + '/client/cartas.json');
  const dados = JSON.parse(await p.innerText('body'));
  await p.goto(BASE + '/client/cartas'); await p.waitForTimeout(800);

  const pedidas = process.argv.slice(2);
  const cartas = dados.cartas.filter(k => !pedidas.length || pedidas.includes(k.chave));
  for (const carta of cartas) {
    const sel = `.ct-grid .cc[aria-label="Ver ${carta.nome} ${carta.cor}"]`;
    if (!(await p.$(sel))) { console.log('pulei (não tem a carta):', carta.chave); continue; }
    // a folha do giro só baixa quando a carta aparece na tela
    await p.evaluate(s => { document.getElementById('story')?.remove(); document.querySelector(s).scrollIntoView(); }, sel);
    await p.waitForFunction(s => { const g = document.querySelector(s + ' .cc-giro'); return g && g.style.backgroundImage; }, sel, { timeout: 15000 });
    await p.evaluate(([s, c]) => {
      const src = document.querySelector(s), tema = src.dataset.tema;
      const LUZ = { creme: 'rgba(221,120,82,.55)', oceano: 'rgba(124,192,234,.6)', obsidiana: 'rgba(214,177,74,.55)' };
      const st = document.createElement('div'); st.id = 'story';
      st.innerHTML = `<style>
        #story{position:fixed;inset:0;z-index:99999;background:#1a1612;overflow:hidden;font-family:Inter,sans-serif;color:#fafaf6}
        #story:before{content:'';position:absolute;inset:0;background:url(/cartas/curvas-tela.svg) center/cover;opacity:.9}
        #story .luz{position:absolute;left:50%;top:55%;width:1100px;height:1100px;margin:-550px 0 0 -550px;border-radius:50%;background:radial-gradient(circle,${LUZ[tema]},transparent 62%);filter:blur(60px)}
        #story .topo{position:absolute;left:72px;right:72px;top:96px;display:flex;justify-content:space-between;align-items:center}
        #story .topo .loov-brand{zoom:2.6;box-shadow:inset 0 0 0 1px rgba(250,250,246,.22);transition:none}
        #story .num{font:500 28px 'JetBrains Mono',monospace;letter-spacing:2px;color:rgba(250,250,246,.6)}
        #story h1{position:absolute;left:72px;right:72px;top:236px;margin:0;font:700 104px/0.95 'Space Grotesk',sans-serif;letter-spacing:-.05em;color:#fafaf6}
        #story h1 em{font-family:Fraunces,Georgia,serif;font-style:italic;font-weight:600;color:#dd7852;letter-spacing:-.02em}
        #story .mesa{position:absolute;left:0;right:0;top:560px;display:flex;justify-content:center}
        #story .mesa .cc{--w:620px}
        #story .pe{position:absolute;left:72px;right:72px;bottom:90px;display:flex;justify-content:space-between;align-items:baseline;border-top:2px solid rgba(250,250,246,.18);padding-top:34px}
        #story .pe b{font:600 36px Inter,sans-serif}
        #story .pe span{font:500 30px 'JetBrains Mono',monospace;color:rgba(250,250,246,.6)}
      </style><div class="luz"></div>
      <div class="topo"><span class="loov-brand"><span class="glyph"><span class="ring-cream"></span><span class="ring-coral"></span><span class="ring-coral-dot"></span></span><span class="word">loov</span></span>
        <span class="num">CARTAS · SÉRIE ${c.serie}</span></div>
      <h1>Nova carta<br><em>na garagem.</em></h1>
      <div class="mesa"></div>
      <div class="pe"><b>Cartas Loov · ${c.total} cartas pra colecionar</b><span>loov.app.br</span></div>`;
      document.body.appendChild(st);
      const cc = src.cloneNode(true); cc.querySelectorAll('.cc-selo,.cc-qtd').forEach(e => e.remove());
      st.querySelector('.mesa').appendChild(cc);
    }, [sel, { serie: carta.serie, total: dados.total }]);
    await p.evaluate(() => document.fonts.ready);

    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'story-'));
    for (let f = 0; f < N; f++) {
      await p.evaluate(([f, N]) => {
        const t = f / N * 2 * Math.PI;
        const el = document.querySelector('#story .cc'), tl = el.querySelector('.cc-tilt');
        // o mesmo desenho da página (desenha): inclinação, sombra, curvas, brilho e o quadro do giro
        const ry = 18 * Math.sin(t), rx = 6 * Math.sin(2 * t + .6), at = .5 + .5 * Math.sin(t);
        tl.style.transform = `rotateX(${rx.toFixed(2)}deg) rotateY(${ry.toFixed(2)}deg) scale(${(1 + .03 * at).toFixed(3)})`;
        tl.style.setProperty('--cc-sx', (-ry * .14).toFixed(2) + 'em'); tl.style.setProperty('--cc-sy', (3 + rx * .15).toFixed(2) + 'em');
        tl.style.setProperty('--cc-px', (ry * .05).toFixed(2) + 'em'); tl.style.setProperty('--cc-py', (-rx * .05).toFixed(2) + 'em');
        tl.style.setProperty('--cc-mx', (50 + ry * 2.2).toFixed(1) + '%'); tl.style.setProperty('--cc-my', (50 - rx * 3).toFixed(1) + '%');
        tl.style.setProperty('--cc-ba', (.18 + .12 * at).toFixed(3));
        const gi = el.querySelector('.cc-giro');
        const n = +gi.dataset.n, cols = +gi.dataset.cols, lin = Math.ceil(n / cols);
        const g = Math.max(-24, Math.min(24, -ry * 24 / 22)), q = Math.max(0, Math.min(n - 1, Math.round(g - (+gi.dataset.min))));
        gi.style.backgroundPosition = (q % cols / (cols - 1) * 100) + '% ' + (Math.floor(q / cols) / (lin - 1) * 100) + '%';
        // folha holográfica (lendária) no tempo do vídeo, sem depender do relógio
        el.querySelectorAll('.cc-holo').forEach(h => { h.style.animation = 'none'; h.style.backgroundPosition = (f / N * 200) + '% 50%'; });
      }, [f, N]);
      await p.screenshot({ path: path.join(dir, `f${String(f).padStart(4, '0')}.png`) });
    }
    const saida = path.join(RAIZ, 'public/cartas', carta.modelo, 'story', carta.cor + '.mp4');
    fs.mkdirSync(path.dirname(saida), { recursive: true });
    // H.264 + yuv420p + faststart: o formato que o Instagram aceita em qualquer celular
    // carta com som (a Mítica): o story leva o ronco do motor — a saída da curva
    // acelerando (do 3,5 s ao 9,5 s do motor.mp3), com entrada e saída suaves
    const som = carta.som ? path.join(RAIZ, 'public', carta.som) : null;
    const audio = som && fs.existsSync(som)
      ? ['-ss', '3.5', '-t', String(N / FPS), '-i', som, '-af', `afade=t=in:d=0.3,afade=t=out:st=${N / FPS - 0.8}:d=0.8`,
         '-c:a', 'aac', '-b:a', '128k', '-shortest']
      : [];
    execFileSync('ffmpeg', ['-loglevel', 'error', '-y', '-framerate', String(FPS), '-i', path.join(dir, 'f%04d.png'), ...audio,
      '-c:v', 'libx264', '-profile:v', 'high', '-pix_fmt', 'yuv420p', '-crf', '24', '-preset', 'slow', '-movflags', '+faststart', saida]);
    fs.rmSync(dir, { recursive: true, force: true });
    console.log('ok', carta.chave, (fs.statSync(saida).size / 1e6).toFixed(2) + ' MB');
  }
  await b.close();
})();
