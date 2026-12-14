// Showroom 3D das Cartas (site: computador e celular).
// O carro é o mesmo modelo detalhado dos renders (exportado do Blender como .glb
// com compressão meshopt) num estúdio desenhado em tempo real com three.js:
//  - arrastar na horizontal gira o carro na mesa (com embalo ao soltar);
//  - arrastar na vertical sobe a câmera até a vista de cima (nunca por baixo do chão);
//  - roda do mouse / pinça aproxima e afasta;
//  - parado, o carro gira sozinho, liso (é desenhado a cada quadro da tela).
// Reflexos: um estúdio (softbox em cima, recortes atrás, rebatedor e ring light)
// vira mapa de ambiente (PMREM). Sombra de contato: PNG assado no Cycles
// (blender/cartas/sombra_showroom.py), num plano que gira junto com o carro.
// Uso: Showroom3D.suporta() → Showroom3D.cria(canvas, { progresso, reduzido }) →
//      .abre(glb, sombra, cor) / .liga() / .desliga()
(function () {
  var TRES = '/vendor/three-r128/';
  var VERSAO = '?v=r128';   // os arquivos desta pasta nunca mudam (cache de 1 ano)

  // mesmas pinturas das cartas e dos renders (render_showroom.py), em cor linear
  var CORES = {
    cinza: [0.10, 0.105, 0.11], amarelo: [0.80, 0.50, 0.0], prata: [0.50, 0.51, 0.53],
    vermelho: [0.38, 0.012, 0.018], azul: [0.010, 0.06, 0.30], branco: [0.80, 0.80, 0.78],
    preto: [0.012, 0.012, 0.014], laranja: [0.62, 0.11, 0.008], creme: [0.68, 0.58, 0.40], safira: [0.006, 0.025, 0.15],
    celeste: [0.042, 0.262, 0.341], verde: [0.028, 0.110, 0.042]
  };
  var HFOV = 2 * Math.atan(18 / 70);        // lente de 70 mm (a mesma dos renders), na horizontal
  var AZ = Math.atan2(-7.2, 9);             // câmera no 3/4 dianteiro esquerdo, como nos renders
  var EL_MIN = 0.0, EL_MAX = 89 * Math.PI / 180;

  var pronto = null;
  function js(src) {
    return new Promise(function (ok, erro) {
      var s = document.createElement('script'); s.src = src; s.async = true;
      s.onload = ok; s.onerror = function () { erro(new Error('não carregou ' + src)); };
      document.head.appendChild(s);
    });
  }
  function carrega() {
    if (!pronto) {
      pronto = (window.THREE ? Promise.resolve() : js(TRES + 'three.min.js' + VERSAO))
        .then(function () { return THREE.GLTFLoader ? null : js(TRES + 'GLTFLoader.js' + VERSAO); })
        .then(function () { return window.MeshoptDecoder ? null : js(TRES + 'meshopt_decoder.js' + VERSAO); })
        .then(function () { return MeshoptDecoder.ready; });
      pronto.catch(function () { pronto = null; });
    }
    return pronto;
  }
  function suporta() {
    try {
      var c = document.createElement('canvas');
      return !!(window.WebGLRenderingContext && window.WebAssembly && (c.getContext('webgl') || c.getContext('experimental-webgl')));
    } catch (e) { return false; }
  }

  // ── estúdio: fundo, chão com a "piscina" de luz, e o mapa de reflexos ─────────────────
  function sombreadorFundo() {
    // esfera em volta de tudo: quase preto em cima, um cinza fechado no horizonte
    return new THREE.ShaderMaterial({
      side: THREE.BackSide, depthWrite: false, toneMapped: false,
      vertexShader: 'varying vec3 vP; void main(){ vP = normalize(position); gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.0); }',
      fragmentShader: 'varying vec3 vP; void main(){ float h = clamp(vP.y, 0.0, 1.0);' +
        ' vec3 c = mix(vec3(0.085,0.085,0.09), vec3(0.018,0.018,0.02), pow(h, 0.45)); gl_FragColor = vec4(c, 1.0); }'
    });
  }
  function sombreadorChao(raio) {
    // chão cinza claro embaixo do carro, que escurece até a cor do horizonte (sem emenda)
    return new THREE.ShaderMaterial({
      depthWrite: true, toneMapped: false,
      uniforms: { raio: { value: raio } },
      vertexShader: 'varying vec2 vXZ; void main(){ vec4 w = modelMatrix * vec4(position,1.0); vXZ = w.xz; gl_Position = projectionMatrix * viewMatrix * w; }',
      fragmentShader: 'uniform float raio; varying vec2 vXZ; void main(){' +
        ' float d = length(vXZ * vec2(1.0, 0.85)) / raio;' +
        ' float l = exp(-d * d * 2.2);' +
        ' vec2 f = (vXZ - vec2(1.0, 2.3)) / (raio * vec2(0.5, 0.4));' +
        ' l = min(1.5, l + 0.8 * exp(-dot(f, f) * 2.0));' +
        ' vec3 c = mix(vec3(0.085,0.085,0.09), vec3(0.40,0.40,0.41), l);' +
        ' gl_FragColor = vec4(c, 1.0); }'
    });
  }
  function mapaAmbiente(renderer) {
    // o estúdio dos renders em miniatura, só com painéis que brilham (vira reflexo, não aparece)
    var e = new THREE.Scene();
    e.add(new THREE.Mesh(new THREE.SphereGeometry(30, 32, 16), new THREE.MeshBasicMaterial({ color: 0x040405, side: THREE.BackSide })));
    var chao = new THREE.Mesh(new THREE.CircleGeometry(9, 48), new THREE.MeshBasicMaterial({ color: new THREE.Color(0.07, 0.07, 0.072) }));
    chao.rotation.x = -Math.PI / 2; e.add(chao);
    function painel(w, h, x, y, z, forca, alvoY) {
      var m = new THREE.Mesh(new THREE.PlaneGeometry(w, h), new THREE.MeshBasicMaterial({ color: new THREE.Color(forca, forca, forca * 0.98), side: THREE.DoubleSide }));
      m.position.set(x, y, z); m.lookAt(0, alvoY, 0); e.add(m);
    }
    // (posições do estúdio do Blender, convertidas: x, z, -y)
    var topo = new THREE.Mesh(new THREE.PlaneGeometry(2.6, 5.0), new THREE.MeshBasicMaterial({ color: new THREE.Color(2.6, 2.6, 2.6), side: THREE.DoubleSide }));
    topo.position.set(0, 4.2, 0); topo.rotation.x = Math.PI / 2; e.add(topo);   // softbox em cima
    painel(1.2, 3.2, -4.2, 1.3, -3.2, 9, 0.6);    // recorte esquerdo (atrás)
    painel(1.2, 3.2, 4.2, 1.3, -3.2, 9, 0.6);     // recorte direito (atrás)
    painel(2.4, 1.6, 4.5, 2.2, 5.5, 5.0, 0.5);    // rebatedor na frente/direita
    painel(2.0, 1.2, -5.5, 2.0, 6.5, 1.4, 0.5);   // rebatedor fraco do lado da câmera
    var anel = new THREE.Mesh(new THREE.TorusGeometry(5.2, 0.06, 8, 96), new THREE.MeshBasicMaterial({ color: new THREE.Color(1.1, 1.1, 1.1) }));
    anel.rotation.x = Math.PI / 2; anel.position.y = 2.6; e.add(anel);          // ring light
    var pm = new THREE.PMREMGenerator(renderer);
    var tex = pm.fromScene(e, 0.015).texture;
    pm.dispose();
    e.traverse(function (o) { if (o.geometry) o.geometry.dispose(); if (o.material) o.material.dispose(); });
    return tex;
  }

  // materiais do Blender → materiais do three ajustados (pintura com verniz, lentes transparentes…)
  function ajustaMateriais(raiz, cor) {
    var pintura = null;
    raiz.traverse(function (o) {
      if (!o.isMesh) return;
      var m = o.material, n = (m.name || '').replace(/\.\d+$/, '');
      // os materiais trocados aqui herdam o "dois lados" do original: nos modelos vindos
      // do SketchUp há faces viradas pra dentro, e só com os dois lados elas aparecem
      var lado = m.side;
      if (n === 'pintura') {
        pintura = new THREE.MeshPhysicalMaterial({ name: 'pintura', color: m.color.clone(), map: m.map || null, metalness: 0.5, roughness: 0.3, clearcoat: 1, clearcoatRoughness: 0.03, envMapIntensity: 1.25, side: lado });
        o.material = pintura;
      } else if (n === 'lente') {
        o.material = new THREE.MeshPhysicalMaterial({ color: 0xffffff, metalness: 0, roughness: 0, clearcoat: 1, transparent: true, opacity: 0.16, depthWrite: false, side: lado });
      } else if (n === 'lente_vermelha') {
        o.material = new THREE.MeshPhysicalMaterial({ color: new THREE.Color(0.75, 0.03, 0.025), roughness: 0.05, clearcoat: 1, transparent: true, opacity: 0.82, emissive: new THREE.Color(0.12, 0.0, 0.0), side: lado });
      } else if (n === 'ambar') {
        o.material = new THREE.MeshPhysicalMaterial({ color: new THREE.Color(0.9, 0.35, 0.0), roughness: 0.1, clearcoat: 1, transparent: true, opacity: 0.8, side: lado });
      } else if (n === 'grade') {
        // no Blender a grade é uma textura procedural (tijolinho) que não vem no .glb
        o.material = new THREE.MeshStandardMaterial({ name: 'grade', color: new THREE.Color(0.02, 0.02, 0.022), metalness: 0.2, roughness: 0.45, side: lado });
      } else if (n === 'vidro_escuro' || n === 'vidro_escuro_liso') {
        // vidro fumê: reflexo um pouco desfocado e sem a segunda camada (clearcoat).
        // As normais do vidro são refeitas da própria malha: nos modelos vindos do
        // SketchUp elas vinham tortas e o reflexo da luz do estúdio virava zigue-zague
        // e manchas (o normal do .glb é quantizado, então sai antes de recalcular).
        // "vidro_escuro_liso": o modelo já traz normais boas (vidro curvo), ficam as dele
        o.material = new THREE.MeshPhysicalMaterial({ name: 'vidro_escuro', color: m.color.clone(), metalness: 0, roughness: 0.14, envMapIntensity: 0.75, side: lado });
        if (n === 'vidro_escuro') { o.geometry.deleteAttribute('normal'); o.geometry.computeVertexNormals(); }
      } else if (n === 'led') {
        m.emissive = new THREE.Color(0.92, 0.96, 1.0); m.emissiveIntensity = 2.5;
      } else if (n === 'lanterna' || n === 'lanterna_interna') {
        m.emissive = new THREE.Color(0.9, 0.02, 0.02); m.emissiveIntensity = 0.5;
      } else if (n.indexOf('adesivo') === 0) {
        // adesivos (F1): ficam por cima da pintura sem piscar e sem riscar o fundo
        m.transparent = true; m.depthWrite = false;
        m.polygonOffset = true; m.polygonOffsetFactor = -2; m.polygonOffsetUnits = -2;
        o.renderOrder = 2;
      } else if (m.transmission) {
        m.transmission = 0; m.transparent = true; m.opacity = 0.3; m.depthWrite = false;
      }
      if (o.material.isMeshStandardMaterial && o.material.envMapIntensity === 1) o.material.envMapIntensity = 1.1;
    });
    if (pintura && cor) pinta(pintura, cor);
    return pintura;
  }
  function pinta(mat, cor) {
    var c = CORES[cor];
    if (c && !mat.map) mat.color.setRGB(c[0], c[1], c[2]);
    // escuras pedem menos metal (senão viram espelho); claras, mais brilho de flocos
    var lum = c ? (c[0] + c[1] + c[2]) / 3 : 0.4;
    mat.metalness = lum > 0.4 ? 0.35 : 0.55;
    mat.needsUpdate = true;
  }

  function cria(tela, op) {
    op = op || {};
    var renderer = new THREE.WebGLRenderer({ canvas: tela, antialias: true, powerPreference: 'high-performance' });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    renderer.outputEncoding = THREE.sRGBEncoding;
    renderer.toneMapping = THREE.ACESFilmicToneMapping; renderer.toneMappingExposure = 0.95;

    var cena = new THREE.Scene();
    cena.environment = mapaAmbiente(renderer);
    var fundo = new THREE.Mesh(new THREE.SphereGeometry(60, 48, 24), sombreadorFundo()); cena.add(fundo);
    var chao = new THREE.Mesh(new THREE.CircleGeometry(58, 96), sombreadorChao(5.5));
    chao.rotation.x = -Math.PI / 2; cena.add(chao);
    var luz = new THREE.DirectionalLight(0xffffff, 0.3); luz.position.set(-2, 6, 3); cena.add(luz);   // toque de luz direta (dá volume)

    var mesa = new THREE.Group(); cena.add(mesa);     // gira o carro e a sombra juntos
    var camera = new THREE.PerspectiveCamera(20, 16 / 9, 0.05, 200);

    var carro = null, sombra = null, pintura = null, cache = {}, pedido = 0;
    var alvo = new THREE.Vector3(0, 0.5, 0), base = 10;
    var yaw = 0, vYaw = 0, el = 3.5 * Math.PI / 180, elAlvo = el, zoom = 1, zoomAlvo = 1;
    var ligado = false, ultimoT = 0, parado = 0, giroAuto = 0, visivel = true;

    function enquadra() {
      var w = tela.clientWidth, h = tela.clientHeight;
      if (!w || !h) return false;
      var pr = renderer.getPixelRatio();
      if (tela.width !== Math.round(w * pr) || tela.height !== Math.round(h * pr)) renderer.setSize(w, h, false);
      camera.aspect = w / h;
      // mantém a lente de 70 mm na horizontal (o carro cabe na largura em qualquer tela)
      camera.fov = 2 * Math.atan(Math.tan(HFOV / 2) / camera.aspect) * 180 / Math.PI;
      camera.updateProjectionMatrix();
      return true;
    }
    function posicionaCamera() {
      // subindo, a câmera se afasta: de cima o comprimento do carro fica na altura do quadro
      var d = base * zoom * (1 + 0.7 * Math.pow(Math.sin(el), 1.5));
      // de cima, o alvo desce até o meio do carro (fica centrado no quadro)
      var ay = alvo.y * (1 - 0.6 * el / EL_MAX);
      camera.position.set(Math.sin(AZ) * Math.cos(el) * d, ay + Math.sin(el) * d, Math.cos(AZ) * Math.cos(el) * d);
      camera.lookAt(0, ay, 0);
    }
    function quadro(t) {
      if (!ligado) return;
      requestAnimationFrame(quadro);
      if (!visivel || document.hidden) { ultimoT = 0; return; }
      var dt = ultimoT ? Math.min((t - ultimoT) / 1000, 0.05) : 0; ultimoT = t;
      if (!arrastando) {
        yaw += vYaw * dt; vYaw *= Math.exp(-dt * 3.2);
        // parado há 1,5 s: o giro sozinho entra devagar (sem tranco) e segue constante
        var quer = (!op.reduzido && Math.abs(vYaw) < 0.05 && Date.now() - parado > 1500) ? 0.26 : 0;
        giroAuto += (quer - giroAuto) * Math.min(1, dt * 1.8);
        yaw += giroAuto * dt;
      } else giroAuto = 0;
      el += (elAlvo - el) * Math.min(1, dt * 10);
      zoom += (zoomAlvo - zoom) * Math.min(1, dt * 10);
      mesa.rotation.y = yaw;
      if (!enquadra()) return;
      posicionaCamera();
      renderer.render(cena, camera);
    }

    // ── controles (no elemento de fora, se vier: assim o teclado funciona com ele em foco) ──
    var ev = op.eventos || tela;
    var ponteiros = {}, arrastando = false, px = 0, py = 0, pinca0 = 0, zoom0 = 1, ultMov = 0;
    function nPont() { return Object.keys(ponteiros).length; }
    function distPinca() { var p = Object.keys(ponteiros).map(function (k) { return ponteiros[k]; }); return Math.hypot(p[0].x - p[1].x, p[0].y - p[1].y); }
    ev.addEventListener('pointerdown', function (e) {
      if (!ligado) return;
      ponteiros[e.pointerId] = { x: e.clientX, y: e.clientY };
      try { ev.setPointerCapture(e.pointerId); } catch (x) {}
      arrastando = true; vYaw = 0; px = e.clientX; py = e.clientY; ultMov = performance.now();
      if (nPont() === 2) { pinca0 = distPinca(); zoom0 = zoomAlvo; }
      if (op.mexeu) op.mexeu();
    });
    ev.addEventListener('pointermove', function (e) {
      if (!ponteiros[e.pointerId]) return;
      ponteiros[e.pointerId] = { x: e.clientX, y: e.clientY };
      if (nPont() >= 2) { if (pinca0) zoomAlvo = limitaZoom(zoom0 * pinca0 / distPinca()); return; }
      var agora = performance.now(), dx = e.clientX - px, dy = e.clientY - py, dtm = Math.max(agora - ultMov, 8) / 1000;
      px = e.clientX; py = e.clientY; ultMov = agora;
      // agarra o carro: arrastar pra direita leva o lado de perto pra direita
      var k = 2 * Math.PI / Math.max(tela.clientWidth, 320) * 1.15;
      yaw += dx * k; vYaw = vYaw * 0.4 + (dx * k / dtm) * 0.6;
      // arrastar pra baixo sobe a câmera (vê o teto); nunca passa do chão
      elAlvo = Math.min(EL_MAX, Math.max(EL_MIN, elAlvo + dy * 0.006));
    });
    function solta(e) {
      delete ponteiros[e.pointerId];
      if (nPont() < 2) pinca0 = 0;
      if (nPont() === 0) {
        arrastando = false; parado = Date.now();
        if (performance.now() - ultMov > 80) vYaw = 0;   // segurou parado antes de soltar: sem embalo
        vYaw = Math.max(-6, Math.min(6, vYaw));
      } else { var p = ponteiros[Object.keys(ponteiros)[0]]; px = p.x; py = p.y; }
    }
    ev.addEventListener('pointerup', solta);
    ev.addEventListener('pointercancel', solta);
    function limitaZoom(z) { return Math.min(1.3, Math.max(0.5, z)); }
    ev.addEventListener('wheel', function (e) {
      if (!ligado) return;
      e.preventDefault();
      zoomAlvo = limitaZoom(zoomAlvo * Math.exp(e.deltaY * 0.0012)); parado = Date.now();
    }, { passive: false });
    ev.addEventListener('keydown', function (e) {
      if (!ligado) return;
      var ok = true;
      if (e.key === 'ArrowLeft') yaw -= Math.PI / 12;
      else if (e.key === 'ArrowRight') yaw += Math.PI / 12;
      else if (e.key === 'ArrowUp') elAlvo = Math.min(EL_MAX, elAlvo + Math.PI / 18);
      else if (e.key === 'ArrowDown') elAlvo = Math.max(EL_MIN, elAlvo - Math.PI / 18);
      else ok = false;
      if (ok) { e.preventDefault(); parado = Date.now(); }
    });
    if (window.IntersectionObserver) new IntersectionObserver(function (es) { visivel = es[0].isIntersecting; }).observe(tela);

    // ── carro ──────────────────────────────────────────────────────────────────────
    function baixa(url) {
      if (!cache[url]) {
        cache[url] = new Promise(function (ok, erro) {
          var l = new THREE.GLTFLoader(); l.setMeshoptDecoder(MeshoptDecoder);
          l.load(url, function (g) { ok(g.scene); }, function (ev) {
            if (op.progresso && ev.lengthComputable && cache[url] === atualUrl) op.progresso(ev.loaded / ev.total);
          }, function (x) { delete cache[url]; erro(x); });
        });
        cache[url].catch(function () {});
      }
      return cache[url];
    }
    var atualUrl = null;
    var texturas = {};
    function texturaSombra(url) {
      if (!texturas[url]) { texturas[url] = new THREE.TextureLoader().load(url); texturas[url].encoding = THREE.sRGBEncoding; }
      return texturas[url];
    }
    function abre(url, urlSombra, cor) {
      var meu = ++pedido;
      var p = baixa(url); atualUrl = p;
      if (op.progresso) op.progresso(0);
      return p.then(function (modelo) {
        if (meu !== pedido) return false;
        if (op.progresso) op.progresso(1);
        if (carro !== modelo) {
          if (carro) mesa.remove(carro);
          if (sombra) { mesa.remove(sombra); sombra.geometry.dispose(); sombra.material.dispose(); sombra = null; }
          carro = modelo;
          if (!carro.userData.ajustado) { carro.userData.pintura = ajustaMateriais(carro, cor); carro.userData.ajustado = true; }
          pintura = carro.userData.pintura;
          mesa.add(carro);
          // enquadramento pelas medidas do carro (como nos renders: distância = 2,45 × comprimento)
          var caixa = new THREE.Box3().setFromObject(carro), tam = caixa.getSize(new THREE.Vector3());
          var comp = Math.max(tam.x, tam.z);
          base = comp * 2.45; alvo.set(0, Math.min(0.5, tam.y * 0.42), 0);
          if (urlSombra) {
            var lado = comp * 1.5;
            sombra = new THREE.Mesh(new THREE.PlaneGeometry(lado, lado),
              new THREE.MeshBasicMaterial({ map: texturaSombra(urlSombra), transparent: true, opacity: 1, depthWrite: false, toneMapped: false }));
            sombra.rotation.x = -Math.PI / 2; sombra.position.y = 0.003; sombra.renderOrder = 1;
            mesa.add(sombra);
          }
        }
        if (pintura) pinta(pintura, cor);
        return true;
      });
    }

    return {
      abre: abre,
      // baixa e monta o carro antes de ele ser escolhido (fica no cache): a troca vira instantânea
      prepara: function (url) { return baixa(url).then(function () { return true; }, function () { return false; }); },
      liga: function () { if (ligado) return; ligado = true; ultimoT = 0; parado = Date.now() - 1000; requestAnimationFrame(quadro); },
      desliga: function () { ligado = false; },
      pinta: function (cor) { if (pintura) pinta(pintura, cor); },
      // põe o carro num ângulo exato (graus): usado pelos testes e capturas
      vista: function (gYaw, gEl) { yaw = gYaw * Math.PI / 180; vYaw = 0; el = elAlvo = gEl * Math.PI / 180; },
      renderer: renderer
    };
  }

  window.Showroom3D = { suporta: suporta, carrega: carrega, cria: cria, CORES: CORES };
})();
