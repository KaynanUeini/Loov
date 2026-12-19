// Espera do aceite no Last Minute, em vista lateral (site no computador e app).
// O carro é o mesmo .glb detalhado do Showroom 3D das Cartas (a carta escolhida pra
// rota; sem carta, o padrão de Carta.carro_espera), com os materiais ajustados do mesmo
// jeito, mas iluminado pelo lugar: na rua, um poste e o céu da noite; no box, os tubos
// de luz do teto e a faixa coral (nada de estúdio).
// As rodas são soltas da malha aqui mesmo (pneu, aro e disco viram 4 peças que giram).
// O box é de lavagem à mão: só equipamentos (lavadora, aspirador, carrinho, varal...).
// Esperando, o carro anda devagar com o tempo dos 3 minutos; no aceite ele arranca,
// entra no box e para, e as luzes acendem.
// Uso: CenaLavagem.carrega() → CenaLavagem.cria(canvas, { variante: 'desk' | 'app',
//      placa, pronto, fase }) → .abre(glb, cor, reserva) / .progresso(0..1) / .aceite()
//      / .destroi()
(function () {
  var CORES = {
    cinza: [0.10, 0.105, 0.11], amarelo: [0.80, 0.50, 0.0], prata: [0.50, 0.51, 0.53],
    vermelho: [0.38, 0.012, 0.018], azul: [0.010, 0.06, 0.30], branco: [0.80, 0.80, 0.78],
    preto: [0.012, 0.012, 0.014], laranja: [0.62, 0.11, 0.008], creme: [0.68, 0.58, 0.40]
  };
  var REDUZ = window.matchMedia && matchMedia('(prefers-reduced-motion: reduce)').matches;

  // geometria do lava-rápido (metros; a rua corre em z, a câmera olha do lado -x)
  var W = 7, L = 7;            // entrada e comprimento do túnel
  var Z_FIM = W + 3.6;         // onde o carro para, no meio do box
  var VARIANTES = {
    desk: { largura: 19, esperando: 5.6, lavando: 7.6, chao: 0.2 },
    app:  { largura: 10.6, esperando: 3.0, lavando: Z_FIM, chao: 0.24 }
  };

  var TRES = '/vendor/three-r128/', VERSAO = '?v=r128';
  var carregado = null;
  function js(src) {
    return new Promise(function (ok, erro) {
      var sc = document.createElement('script'); sc.src = src; sc.async = true;
      sc.onload = ok; sc.onerror = function () { erro(new Error('não carregou ' + src)); };
      document.head.appendChild(sc);
    });
  }
  function carrega() {
    if (!carregado) {
      carregado = (window.THREE ? Promise.resolve() : js(TRES + 'three.min.js' + VERSAO))
        .then(function () { return THREE.GLTFLoader ? null : js(TRES + 'GLTFLoader.js' + VERSAO); })
        .then(function () { return window.MeshoptDecoder ? null : js(TRES + 'meshopt_decoder.js' + VERSAO); })
        .then(function () { return MeshoptDecoder.ready; });
      carregado.catch(function () { carregado = null; });
    }
    return carregado;
  }
  function suporta() {
    try {
      var c = document.createElement('canvas');
      return !!(window.WebGLRenderingContext && window.WebAssembly && (c.getContext('webgl') || c.getContext('experimental-webgl')));
    } catch (e) { return false; }
  }

  function lin(hex) { return new THREE.Color(hex).convertSRGBToLinear(); }

  // ── reflexos: a rua (noite morna, céu escuro) e o box (tubos de luz no teto) ─────
  // nada de estúdio: o carro reflete o lugar onde ele está
  function ambiente(renderer, tipo) {
    var e = new THREE.Scene();
    // céu em degradê por cor de vértice (alto, horizonte, chão)
    var alto = new THREE.Color(tipo === 'box' ? 0x0e0c0a : 0x14161c), meio = new THREE.Color(tipo === 'box' ? 0x2a2420 : 0x3a3029), baixo = new THREE.Color(tipo === 'box' ? 0x1e1a16 : 0x17130f);
    var esf = new THREE.SphereGeometry(30, 32, 16), pos = esf.attributes.position, cores = new Float32Array(pos.count * 3), c = new THREE.Color();
    for (var i = 0; i < pos.count; i++) {
      var h = pos.getY(i) / 30;
      if (h > 0) c.copy(meio).lerp(alto, Math.pow(h, 0.5)); else c.copy(meio).lerp(baixo, Math.pow(-h, 0.4));
      cores[i * 3] = c.r; cores[i * 3 + 1] = c.g; cores[i * 3 + 2] = c.b;
    }
    esf.setAttribute('color', new THREE.BufferAttribute(cores, 3));
    e.add(new THREE.Mesh(esf, new THREE.MeshBasicMaterial({ vertexColors: true, side: THREE.BackSide })));
    function painel(w, h, x, y, z, cor, forca) {
      var m = new THREE.Mesh(new THREE.PlaneGeometry(w, h), new THREE.MeshBasicMaterial({ color: new THREE.Color(cor).multiplyScalar(forca), side: THREE.DoubleSide }));
      m.position.set(x, y, z); m.lookAt(0, 0.6, 0); return e.add(m), m;
    }
    if (tipo === 'box') {
      // três tubos fluorescentes atravessados no teto, a faixa coral na frente e a parede do fundo
      [-1.8, 0, 1.8].forEach(function (z) { var t = new THREE.Mesh(new THREE.BoxGeometry(3.4, 0.06, 0.12), new THREE.MeshBasicMaterial({ color: new THREE.Color(3.2, 3.2, 3.1) })); t.position.set(0, 2.9, z); e.add(t); });
      var faixa = new THREE.Mesh(new THREE.BoxGeometry(0.05, 0.05, 7), new THREE.MeshBasicMaterial({ color: new THREE.Color(1.6, 0.55, 0.3) })); faixa.position.set(-2.1, 2.5, 0); e.add(faixa);
      painel(7, 2.8, 2.5, 1.4, 0, 0x2a251f, 1);
    } else {
      // poste da rua (morno, pequeno) e o brilho da cidade lá longe
      painel(0.5, 0.25, -6, 5.5, 3, 0xffc890, 6);
      painel(24, 1.2, 0, 0.8, -14, 0x3a2c22, 1.3);
      painel(24, 1.2, 0, 0.8, 14, 0x3a2c22, 1.3);
    }
    var pm = new THREE.PMREMGenerator(renderer);
    var tex = pm.fromScene(e, 0.02).texture;
    pm.dispose();
    return tex;
  }

  // ── materiais: os mesmos ajustes do Showroom 3D ────────────────────────────────
  function ajustaMateriais(raiz) {
    var pintura = null;
    raiz.traverse(function (o) {
      if (!o.isMesh) return;
      var m = o.material, n = (m.name || '').replace(/\.\d+$/, ''), lado = m.side;
      if (n === 'pintura') {
        pintura = new THREE.MeshPhysicalMaterial({ name: 'pintura', color: m.color.clone(), map: m.map || null, metalness: 0.5, roughness: 0.3, clearcoat: 1, clearcoatRoughness: 0.03, envMapIntensity: 0.9, side: lado });
        o.material = pintura;
      } else if (n === 'lente') {
        o.material = new THREE.MeshPhysicalMaterial({ name: n, color: 0xffffff, metalness: 0, roughness: 0, clearcoat: 1, transparent: true, opacity: 0.16, depthWrite: false, side: lado });
      } else if (n === 'lente_vermelha') {
        o.material = new THREE.MeshPhysicalMaterial({ name: n, color: new THREE.Color(0.75, 0.03, 0.025), roughness: 0.05, clearcoat: 1, transparent: true, opacity: 0.82, emissive: new THREE.Color(0.12, 0.0, 0.0), side: lado });
      } else if (n === 'ambar') {
        o.material = new THREE.MeshPhysicalMaterial({ name: n, color: new THREE.Color(0.9, 0.35, 0.0), roughness: 0.1, clearcoat: 1, transparent: true, opacity: 0.8, side: lado });
      } else if (n === 'grade') {
        o.material = new THREE.MeshStandardMaterial({ name: n, color: new THREE.Color(0.02, 0.02, 0.022), metalness: 0.2, roughness: 0.45, side: lado });
      } else if (n === 'vidro_escuro') {
        o.material = new THREE.MeshPhysicalMaterial({ name: n, color: m.color.clone(), metalness: 0, roughness: 0.14, envMapIntensity: 0.75, side: lado });
        o.geometry.deleteAttribute('normal'); o.geometry.computeVertexNormals();
      } else if (n === 'led') {
        m.emissive = new THREE.Color(0.92, 0.96, 1.0); m.emissiveIntensity = 2.5;
      } else if (n === 'lanterna' || n === 'lanterna_interna') {
        m.emissive = new THREE.Color(0.9, 0.02, 0.02); m.emissiveIntensity = 0.5;
      } else if (m.transmission) {
        m.transmission = 0; m.transparent = true; m.opacity = 0.3; m.depthWrite = false;
      }
      if (o.material.isMeshStandardMaterial && o.material.envMapIntensity === 1) o.material.envMapIntensity = 1.1;
    });
    return pintura;
  }
  function pinta(mat, cor) {
    var c = CORES[cor];
    if (!mat || !c) return;
    if (!mat.map) mat.color.setRGB(c[0], c[1], c[2]);
    var lum = (c[0] + c[1] + c[2]) / 3;
    mat.metalness = lum > 0.4 ? 0.35 : 0.55;
    mat.needsUpdate = true;
  }

  // ── rodas: no .glb do Showroom o carro é uma peça só; pneu, aro e disco são
  // separados por posição (dianteira/traseira, esquerda/direita) em 4 rodas que giram ──
  var RODA = { pneu: 1, roda: 1, roda_escura: 1, roda_grafite: 1, disco: 1, aro: 1 };
  function valor(a, v) {
    if (!a.normalized) return v;
    var arr = a.isInterleavedBufferAttribute ? a.data.array : a.array;
    if (arr instanceof Int16Array) return Math.max(v / 32767, -1);
    if (arr instanceof Uint16Array) return v / 65535;
    if (arr instanceof Int8Array) return Math.max(v / 127, -1);
    if (arr instanceof Uint8Array) return v / 255;
    return v;
  }
  function soltaRodas(raiz, carro) {
    raiz.updateMatrixWorld(true);
    var c = new THREE.Box3().setFromObject(raiz).getCenter(new THREE.Vector3());
    var grupos = {}, tirar = [], v = new THREE.Vector3();
    raiz.traverse(function (o) {
      if (!o.isMesh) return;
      var n = (o.material.name || '').replace(/\.\d+$/, '');
      if (!RODA[n]) return;
      tirar.push(o);
      var g = o.geometry, P = g.attributes.position, N = g.attributes.normal, I = g.index;
      var M = o.matrixWorld, NM = new THREE.Matrix3().getNormalMatrix(M), nv = P.count;
      var wp = new Float32Array(nv * 3), wn = N ? new Float32Array(nv * 3) : null;
      for (var i = 0; i < nv; i++) {
        v.set(valor(P, P.getX(i)), valor(P, P.getY(i)), valor(P, P.getZ(i))).applyMatrix4(M);
        wp[i * 3] = v.x; wp[i * 3 + 1] = v.y; wp[i * 3 + 2] = v.z;
        if (N) {
          v.set(valor(N, N.getX(i)), valor(N, N.getY(i)), valor(N, N.getZ(i))).applyMatrix3(NM).normalize();
          wn[i * 3] = v.x; wn[i * 3 + 1] = v.y; wn[i * 3 + 2] = v.z;
        }
      }
      var porChave = {}, tri = I ? I.count : nv;
      for (var t = 0; t < tri; t += 3) {
        var a = I ? I.getX(t) : t;
        var chave = (wp[a * 3 + 2] > c.z ? 'f' : 't') + (wp[a * 3] > c.x ? 'd' : 'e');
        var k = porChave[chave] || (porChave[chave] = { mapa: new Int32Array(nv).fill(-1), pos: [], nor: [], idx: [] });
        for (var j = 0; j < 3; j++) {
          var vi = I ? I.getX(t + j) : t + j;
          if (k.mapa[vi] < 0) {
            k.mapa[vi] = k.pos.length / 3;
            k.pos.push(wp[vi * 3], wp[vi * 3 + 1], wp[vi * 3 + 2]);
            if (wn) k.nor.push(wn[vi * 3], wn[vi * 3 + 1], wn[vi * 3 + 2]);
          }
          k.idx.push(k.mapa[vi]);
        }
      }
      Object.keys(porChave).forEach(function (ch) {
        var k = porChave[ch], geo = new THREE.BufferGeometry();
        geo.setAttribute('position', new THREE.Float32BufferAttribute(k.pos, 3));
        if (wn) geo.setAttribute('normal', new THREE.Float32BufferAttribute(k.nor, 3)); else geo.computeVertexNormals();
        geo.setIndex(k.idx);
        geo.computeBoundingBox();
        var gr = grupos[ch] || (grupos[ch] = { pecas: [], caixa: new THREE.Box3(), todas: new THREE.Box3() });
        gr.pecas.push({ geo: geo, mat: o.material });
        gr.todas.union(geo.boundingBox);
        if (n === 'pneu') gr.caixa.union(geo.boundingBox);
      });
    });
    tirar.forEach(function (o) { o.parent.remove(o); o.geometry.dispose(); });
    var rodas = [], raio = 0.33;
    Object.keys(grupos).forEach(function (ch) {
      var gr = grupos[ch], cx = gr.caixa.isEmpty() ? gr.todas : gr.caixa;
      var centro = cx.getCenter(new THREE.Vector3());
      raio = (cx.max.y - cx.min.y) / 2;
      var pivo = new THREE.Group(); pivo.position.copy(centro);
      gr.pecas.forEach(function (p) { p.geo.translate(-centro.x, -centro.y, -centro.z); pivo.add(new THREE.Mesh(p.geo, p.mat)); });
      carro.add(pivo); rodas.push(pivo);
    });
    return { rodas: rodas, raio: raio };
  }

  // ── texturas desenhadas em canvas ──────────────────────────────────────────────
  function texCanvas(w, h, desenha) {
    var c = document.createElement('canvas'); c.width = w; c.height = h;
    desenha(c.getContext('2d'), w, h);
    var t = new THREE.CanvasTexture(c); t.encoding = THREE.sRGBEncoding; t.anisotropy = 4;
    return t;
  }
  function texPlaca(nome) {
    var texto = String(nome || 'Lava-r\u00e1pido').toUpperCase();
    if (texto.length > 26) texto = texto.slice(0, 25).trim() + '\u2026';
    function desenha(g, w, h) {
      g.fillStyle = '#1a1612'; g.fillRect(0, 0, w, h);
      g.fillStyle = '#fafaf6'; g.font = '700 74px "Space Grotesk", Inter, sans-serif'; g.textBaseline = 'middle'; g.textAlign = 'left';
      g.fillText(texto, 64, h / 2 + 4);
      g.fillStyle = '#dd7852'; g.beginPath(); g.arc(40, h / 2, 9, 0, Math.PI * 2); g.fill();
      g.fillStyle = '#ada699'; g.font = '500 40px "JetBrains Mono", monospace'; g.textAlign = 'right';
      g.fillText('LAVA-R\u00c1PIDO', w - 60, h / 2 + 2);   // escapado: a WebView do app pode ler o arquivo sem UTF-8
    }
    var t = texCanvas(2048, 140, desenha);
    if (document.fonts && document.fonts.load) {
      Promise.all([document.fonts.load('700 74px "Space Grotesk"'), document.fonts.load('500 40px "JetBrains Mono"')]).then(function () {
        desenha(t.image.getContext('2d'), 2048, 140); t.needsUpdate = true;
      }).catch(function () {});
    }
    return t;
  }
  function texSombra() {
    return texCanvas(256, 128, function (g, w, h) {
      var r = g.createRadialGradient(w / 2, h / 2, 4, w / 2, h / 2, w / 2);
      r.addColorStop(0, 'rgba(0,0,0,0.75)'); r.addColorStop(0.55, 'rgba(0,0,0,0.45)'); r.addColorStop(1, 'rgba(0,0,0,0)');
      g.setTransform(1, 0, 0, 0.5, 0, h / 4); g.fillStyle = r; g.fillRect(0, 0, w, h * 2);
    });
  }

  // ── cena ───────────────────────────────────────────────────────────────────────
  function cria(tela, op) {
    op = op || {};
    var V = VARIANTES[op.variante] || VARIANTES.desk;
    var renderer = new THREE.WebGLRenderer({ canvas: tela, antialias: true, preserveDrawingBuffer: !!op.captura, powerPreference: 'high-performance' });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    renderer.outputEncoding = THREE.sRGBEncoding;
    renderer.toneMapping = THREE.ACESFilmicToneMapping; renderer.toneMappingExposure = 1.0;
    renderer.setClearColor(0x1a1612, 1);

    var cena = new THREE.Scene();
    var envRua = ambiente(renderer, 'rua'), envBox = ambiente(renderer, 'box'), estaDentro = false;
    cena.environment = envRua;
    cena.add(new THREE.HemisphereLight(0xffe9d2, 0x1a1612, 0.22));
    var sol = new THREE.DirectionalLight(0xffd2a0, 0.5); sol.position.set(-5, 6, -3); cena.add(sol);   // o poste da rua

    // chão: asfalto que escurece até o fundo (cor do topo da espera), sem horizonte marcado
    var chao = new THREE.Mesh(new THREE.PlaneGeometry(80, 40), new THREE.ShaderMaterial({
      depthWrite: true, toneMapped: false,
      vertexShader: 'varying vec3 vW; void main(){ vec4 w = modelMatrix * vec4(position,1.0); vW = w.xyz; gl_Position = projectionMatrix * viewMatrix * w; }',
      fragmentShader: 'varying vec3 vW; void main(){ float d = clamp((vW.x + 2.6) / 9.0, 0.0, 1.0);' +
        ' vec3 perto = vec3(0.150,0.133,0.114); vec3 longe = vec3(0.102,0.086,0.071);' +
        ' gl_FragColor = vec4(mix(perto, longe, pow(d, 0.7)), 1.0); }'
    }));
    chao.rotation.x = -Math.PI / 2; chao.position.set(0, 0, 6); cena.add(chao);

    // faixa tracejada na beira da rua, do lado da câmera
    var tracoMat = new THREE.MeshBasicMaterial({ color: lin('#4a443c'), toneMapped: false });
    for (var zt = -14; zt < W - 0.6; zt += 1.6) {
      var tr = new THREE.Mesh(new THREE.BoxGeometry(0.12, 0.005, 0.9), tracoMat);
      tr.position.set(-2.3, 0.004, zt); cena.add(tr);
    }

    // ── o lava-rápido ──
    var lr = new THREE.Group(); cena.add(lr);
    var zc = W + L / 2;
    function caixa(w, h, d, x, y, z, mat) { var m = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), mat); m.position.set(x, y, z); lr.add(m); return m; }
    var escuro = new THREE.MeshStandardMaterial({ color: lin('#2a251f'), roughness: 0.85 });
    var grafite = new THREE.MeshStandardMaterial({ color: lin('#575148'), roughness: 0.6, metalness: 0.2 });
    var telha = new THREE.MeshStandardMaterial({ color: lin('#3a342d'), roughness: 0.8 });
    var piso = new THREE.MeshStandardMaterial({ color: lin('#2e2924'), roughness: 0.28, metalness: 0.0, envMapIntensity: 0.6 });
    caixa(4.5, 0.02, L, 0.25, 0.01, zc, piso);
    caixa(0.16, 3.0, L + 0.4, 2.5, 1.5, zc, escuro);   // parede do fundo
    caixa(4.9, 0.24, L + 0.7, 0.25, 3.12, zc, telha);
    // placa na frente do teto, virada pra câmera
    var placaMat = new THREE.MeshBasicMaterial({ map: texPlaca(op.placa), toneMapped: false });
    var placa = caixa(0.14, 0.5, L + 0.7, -2.12, 2.78, zc, [escuro, placaMat, escuro, escuro, escuro, escuro]);
    placa.material[1].map.wrapS = THREE.ClampToEdgeWrapping;
    // faixa de luz coral embaixo da placa (apagada até o aceite)
    var ledMat = new THREE.MeshBasicMaterial({ color: lin('#3a342d'), toneMapped: false });
    caixa(0.06, 0.05, L + 0.5, -2.06, 2.5, zc, ledMat);
    // pilares da frente e do fundo
    [W, W + L].forEach(function (z) {
      caixa(0.26, 2.5, 0.26, -1.98, 1.25, z, grafite);
      caixa(0.26, 2.5, 0.26, 2.36, 1.25, z, grafite);
    });
    // equipamento de lava-rápido (sem máquina de túnel: a lavagem é à mão)
    var coral = new THREE.MeshStandardMaterial({ color: lin('#dd7852'), roughness: 0.6 });
    var tinta = new THREE.MeshStandardMaterial({ color: lin('#28231c'), roughness: 0.7 });
    var cromo = new THREE.MeshStandardMaterial({ color: 0xcccccc, metalness: 1, roughness: 0.25 });
    var inox = new THREE.MeshStandardMaterial({ color: lin('#a8aaad'), metalness: 0.85, roughness: 0.35 });
    var amarelo = new THREE.MeshStandardMaterial({ color: lin('#d6b14a'), roughness: 0.6 });
    function cil(rt, rb, h, x, y, z, mat, seg) { var m = new THREE.Mesh(new THREE.CylinderGeometry(rt, rb, h, seg || 20), mat); m.position.set(x, y, z); lr.add(m); return m; }
    // lavadora de alta pressão com a lança deitada em cima e a mangueira até o enrolador
    var zl = Z_FIM + 2.75;
    caixa(0.55, 0.62, 0.42, 1.95, 0.4, zl, coral);
    caixa(0.5, 0.05, 0.38, 1.95, 0.73, zl, tinta);
    cil(0.06, 0.06, 0.04, 1.66, 0.55, zl + 0.1, tinta).rotation.z = Math.PI / 2;       // manômetro
    [-0.15, 0.15].forEach(function (dz) { cil(0.08, 0.08, 0.05, 1.66, 0.08, zl + dz, tinta).rotation.z = Math.PI / 2; });
    var lanca = cil(0.014, 0.014, 0.95, 1.9, 0.78, zl, cromo, 8); lanca.rotation.x = Math.PI / 2;
    // enrolador de mangueira na parede do fundo
    var enrolador = new THREE.Mesh(new THREE.TorusGeometry(0.26, 0.07, 10, 28), tinta); enrolador.rotation.y = Math.PI / 2; enrolador.position.set(2.32, 1.35, zl - 0.2); lr.add(enrolador);
    cil(0.08, 0.08, 0.12, 2.32, 1.35, zl - 0.2, coral).rotation.z = Math.PI / 2;
    lr.add(new THREE.Mesh(new THREE.TubeGeometry(new THREE.CatmullRomCurve3([
      new THREE.Vector3(2.3, 1.1, zl - 0.2), new THREE.Vector3(2.15, 0.3, zl - 0.35), new THREE.Vector3(1.9, 0.03, zl - 0.6),
      new THREE.Vector3(1.6, 0.03, zl - 0.2), new THREE.Vector3(1.68, 0.35, zl)
    ]), 40, 0.016, 6), tinta));
    // aspirador industrial (tambor inox, tampa escura e mangueira em laço)
    var za = W + 1.25;
    cil(0.27, 0.25, 0.58, 1.9, 0.36, za, inox);
    cil(0.28, 0.28, 0.1, 1.9, 0.7, za, tinta);
    lr.add(new THREE.Mesh(new THREE.TubeGeometry(new THREE.CatmullRomCurve3([
      new THREE.Vector3(1.9, 0.75, za), new THREE.Vector3(1.75, 1.0, za - 0.35), new THREE.Vector3(1.6, 0.6, za - 0.7),
      new THREE.Vector3(1.65, 0.05, za - 0.6), new THREE.Vector3(1.75, 0.04, za - 0.2)
    ]), 40, 0.025, 6), tinta));
    // carrinho de produtos (duas prateleiras com frascos)
    var zc2 = W + 5.85;
    [0.25, 0.7].forEach(function (y) { caixa(0.45, 0.03, 0.7, 1.9, y, zc2, inox); });
    [[-0.3, -0.2], [-0.3, 0.2], [0.3, -0.2], [0.3, 0.2]].forEach(function (p) { cil(0.012, 0.012, 0.75, 1.9 + p[1], 0.4, zc2 + p[0], inox, 6); });
    [['#dd7852', -0.22], ['#4b8ec0', -0.05], ['#fafaf6', 0.1], ['#d6b14a', 0.24]].forEach(function (b) {
      cil(0.045, 0.05, 0.2, 1.9, 0.82, zc2 + b[1], new THREE.MeshStandardMaterial({ color: lin(b[0]), roughness: 0.45 }), 12);
    });
    // prateleira na parede com frascos e o varal de panos de microfibra
    caixa(0.14, 0.04, 1.7, 2.36, 1.75, W + 1.4, grafite);
    [['#dd7852', 0], ['#4b8ec0', 0.3], ['#fafaf6', 0.55], ['#dd7852', 0.85], ['#d6b14a', 1.15]].forEach(function (b) {
      cil(0.05, 0.05, 0.24, 2.34, 1.89, W + 0.75 + b[1], new THREE.MeshStandardMaterial({ color: lin(b[0]), roughness: 0.5 }), 12);
    });
    var zv = W + 4.3;
    cil(0.015, 0.015, 1.3, 2.3, 1.95, zv, inox, 6).rotation.x = Math.PI / 2;
    [['#4b8ec0', -0.42], ['#fafaf6', -0.12], ['#dd7852', 0.18], ['#d6b14a', 0.45]].forEach(function (p) {
      caixa(0.02, 0.42, 0.24, 2.28, 1.74, zv + p[1], new THREE.MeshStandardMaterial({ color: lin(p[0]), roughness: 0.95 }));
    });
    // balde, ralo no piso e o cone de piso molhado na entrada
    cil(0.17, 0.14, 0.32, 1.95, 0.16, Z_FIM - 1.35, new THREE.MeshStandardMaterial({ color: lin('#4b8ec0'), roughness: 0.6 }));
    caixa(3.6, 0.012, 0.16, 0.2, 0.026, Z_FIM, tinta);
    var cone = cil(0.0, 0.17, 0.5, -1.55, 0.27, W + 0.45, amarelo, 16);
    caixa(0.36, 0.03, 0.36, -1.55, 0.015, W + 0.45, amarelo);
    // tubos de luz no teto (fracos até o aceite)
    var tuboMat = new THREE.MeshBasicMaterial({ color: lin('#575148'), toneMapped: false });
    [W + 1.8, W + 3.6, W + 5.4].forEach(function (z) { caixa(3.4, 0.05, 0.1, 0.25, 2.97, z, tuboMat); });

    // luzes do box: os tubos (branco frio) e a faixa coral da frente
    var tubosLuz = [W + 1.8, W + 3.6, W + 5.4].map(function (z) { var l = new THREE.PointLight(0xeef3ff, 0, 7, 2); l.position.set(0, 2.75, z); cena.add(l); return l; });
    var luzCoral = new THREE.PointLight(lin('#dd7852'), 0, 7, 2); luzCoral.position.set(-1.8, 2.3, W + 3.5); cena.add(luzCoral);

    // ── carro ──
    var carro = new THREE.Group(); cena.add(carro);
    var corpo = new THREE.Group(); carro.add(corpo);   // inclina no arranque e na freada
    var sombra = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), new THREE.MeshBasicMaterial({ map: texSombra(), transparent: true, depthWrite: false, toneMapped: false }));
    sombra.rotation.x = -Math.PI / 2; sombra.position.y = 0.012; sombra.renderOrder = 1; carro.add(sombra);
    var rodas = [], raio = 0.33, pintura = null;

    var carregados = {};
    function baixa(url) {
      if (!carregados[url]) {
        carregados[url] = new Promise(function (ok, erro) {
          var l = new THREE.GLTFLoader(); l.setMeshoptDecoder(MeshoptDecoder);
          l.load(url, function (g) { ok(g.scene); }, null, function (x) { delete carregados[url]; erro(x); });
        });
      }
      return carregados[url];
    }
    // glb: o da CDN (R2); reserva: o do próprio site, se a CDN falhar
    function abre(url, cor, reserva) {
      var p = baixa(url);
      if (reserva && reserva !== url) p = p.catch(function () { return baixa(reserva); });
      return p.then(function (modelo) {
        if (!vivo) return false;
        while (corpo.children.length) corpo.remove(corpo.children[0]);
        rodas.forEach(function (r) { carro.remove(r); });
        if (!modelo.userData.pronto) {
          modelo.userData.pintura = ajustaMateriais(modelo);
          var sol = soltaRodas(modelo, new THREE.Group());
          modelo.userData.rodas = sol.rodas; modelo.userData.raio = sol.raio;
          modelo.userData.pronto = true;
        }
        corpo.add(modelo);
        rodas = modelo.userData.rodas; raio = modelo.userData.raio;
        rodas.forEach(function (r) { carro.add(r); });
        pintura = modelo.userData.pintura; pinta(pintura, cor);
        var cx = new THREE.Box3().setFromObject(modelo), tam = cx.getSize(new THREE.Vector3());
        sombra.scale.set(tam.x * 1.35, tam.z * 1.12, 1);
        carro.position.set(0, 0, 0); carro.updateMatrixWorld(true);
        if (op.pronto) op.pronto();
        return true;
      });
    }

    // ── tempo ──
    var fase = 'esperando', prog = 0, t0 = 0, zCarro = 0, zIni = 0, giro = 0, vz = 0, luz = 0;
    var camZ = V.esperando, ultimo = 0, vivo = true, naTela = true;
    if (window.IntersectionObserver) new IntersectionObserver(function (es) { naTela = es[0].isIntersecting; }).observe(tela);
    var ledOff = lin('#3a342d'), ledOn = lin('#ff9a70'), tuboOff = lin('#3a342d'), tuboOn = new THREE.Color(1.4, 1.42, 1.45);
    var DUR = 3.4;
    function suave(x) { x = Math.max(0, Math.min(1, x)); return x * x * (3 - 2 * x); }
    function curvaCarro(x) {   // arranca, cruza e freia: aceleração e freada nas pontas
      x = Math.max(0, Math.min(1, x));
      return x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2;
    }

    function enquadra() {
      var w = tela.clientWidth, h = tela.clientHeight;
      if (!w || !h) return false;
      var pr = renderer.getPixelRatio();
      if (tela.width !== Math.round(w * pr) || tela.height !== Math.round(h * pr)) renderer.setSize(w, h, false);
      return true;
    }
    var camera = new THREE.PerspectiveCamera(20, 2, 0.5, 120);
    function posicionaCamera() {
      var w = tela.clientWidth, h = tela.clientHeight, asp = w / h, D = 26;
      var hf = 2 * Math.atan(V.largura / 2 / D);
      camera.aspect = asp;
      camera.fov = 2 * Math.atan(Math.tan(hf / 2) / asp) * 180 / Math.PI;
      camera.updateProjectionMatrix();
      var alt = V.largura / asp;                     // altura visível no plano do carro
      var olhaY = alt * (0.5 - V.chao);              // o chão fica a V.chao da borda de baixo
      camera.position.set(-D, olhaY + 1.6, camZ);
      camera.lookAt(0, olhaY - 0.05, camZ);
    }

    function quadro(t) {
      if (!vivo) return;
      requestAnimationFrame(quadro);
      if (document.hidden || !naTela) { ultimo = 0; return; }
      var dt = ultimo ? Math.min((t - ultimo) / 1000, 0.05) : 0; ultimo = t;
      var agora = t / 1000, antes = zCarro;

      if (fase === 'esperando') {
        zCarro = 1.3 * prog;                                  // anda devagar com o tempo, como a barra
        corpo.position.y = 0.0015 * Math.sin(agora * 55);       // motor ligado
      } else {
        var e = agora - t0;
        if (REDUZ) e = 99;
        zCarro = zIni + (Z_FIM - zIni) * curvaCarro(e / DUR);
        luz = suave(e / 0.8);
        corpo.position.y = 0;
        if (fase === 'aceito' && e >= DUR) { fase = 'lavando'; if (op.fase) op.fase('lavando'); }
      }
      var dz = zCarro - antes, nv = dt ? dz / dt : 0, acel = dt ? (nv - vz) / dt : 0; vz = nv;
      corpo.rotation.x += ((REDUZ ? 0 : Math.max(-0.022, Math.min(0.022, -acel * 0.006))) - corpo.rotation.x) * Math.min(1, dt * 8);
      carro.position.z = zCarro;
      giro += dz / raio;
      rodas.forEach(function (r) { r.rotation.x = giro; });

      ledMat.color.copy(ledOff).lerp(ledOn, luz);
      tuboMat.color.copy(tuboOff).lerp(tuboOn, 0.15 + 0.85 * luz);
      tubosLuz.forEach(function (l) { l.intensity = 0.25 + 1.9 * luz; });
      luzCoral.intensity = 1.6 * luz;
      // o reflexo troca com o lugar: rua até a frente passar a entrada, box depois
      var dentro = zCarro > W - 1.2;
      if (dentro !== estaDentro) { estaDentro = dentro; cena.environment = dentro ? envBox : envRua; }
      // a rua tem um poste; no box, a luz direta é só a dos tubos
      sol.intensity = 0.5 * (1 - suave((zCarro - W + 2) / 3));

      // câmera: espera enquadrando carro e entrada; no aceite acompanha até o box
      var alvoCam = fase === 'esperando' ? V.esperando + zCarro * 0.4
        : (V.esperando + zIni * 0.4) + (V.lavando - V.esperando - zIni * 0.4) * suave((zCarro - zIni) / (Z_FIM - zIni));
      camZ = fase === 'esperando' ? camZ + (alvoCam - camZ) * Math.min(1, dt * 3.5 || 1) : alvoCam;

      if (!enquadra()) return;
      posicionaCamera();
      renderer.render(cena, camera);
    }
    requestAnimationFrame(quadro);

    return {
      abre: abre,
      pinta: function (cor) { pinta(pintura, cor); },
      progresso: function (p) { prog = Math.max(0, Math.min(1, p)); },
      aceite: function () {
        if (fase !== 'esperando') return;
        fase = 'aceito'; t0 = performance.now() / 1000; zIni = zCarro;
        if (op.fase) op.fase('aceito');
      },
      reinicia: function () {
        fase = 'esperando'; prog = 0; zCarro = 0; luz = 0;
        camZ = V.esperando;
        if (op.fase) op.fase('esperando');
      },
      destroi: function () { vivo = false; try { renderer.dispose(); renderer.forceContextLoss(); } catch (e) {} },
      fase: function () { return fase; }
    };
  }

  window.CenaLavagem = { cria: cria, carrega: carrega, suporta: suporta, CORES: CORES };
})();
