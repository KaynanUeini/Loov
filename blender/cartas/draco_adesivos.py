# Adesivos do Draco (stock car, Lendária): repinta a textura da carroceria do modelo de base
# (GLB CC BY 4.0, "NASCAR Chevrolet Monte Carlo SS" de drcrazzie no Sketchfab), que vem com
# a pintura de uma equipe real. Tudo o que é marca ou número sai e vira desenho nosso:
#  - acha os adesivos como "buracos" na cor vermelha (fecha a máscara do vermelho e preenche);
#  - apaga todos, menos peças que não são adesivo (janelas, grade, partes mecânicas: MANTER);
#  - faróis e lanternas são adesivos pintados: fica o desenho do farol, sai o número de dentro;
#  - preenche os buracos com o vermelho em volta (convolução normalizada em várias escalas);
#  - desenha nº 77 e patrocinadores inventados (TORVEX no capô e na traseira) no lugar, orientados em 3D: para cada
#    adesivo usamos o jacobiano UV→3D das faces debaixo dele, então "direita" e "cima" do
#    desenho são direções reais do carro (lado, capô, teto, traseira), seja qual for o UV;
#  - o brilho especular (canal alfa da textura de especular) também tinha o contorno dos
#    adesivos antigos: é refeito nas mesmas áreas, senão eles aparecem no reflexo;
#  - na textura de baixo (pneus) apaga o nome do fabricante do pneu (cor e especular).
# Saída em 2048 px (o fundo é ampliado; os adesivos novos são desenhados já nessa escala).
# Uso: python3 draco_adesivos.py <pasta com as imagens do GLB, Image_N.png> <tri.npy> <pasta de saída>
#   Image_0 = cor da carroceria, Image_3 = especular dela; Image_4 / Image_7 = idem da parte de baixo.
#   tri.npy: triângulos da carroceria (9 coordenadas 3D com o giro de 0,611 rad + 6 de UV),
#   gerado no Blender a partir do GLB (ver o cabeçalho de draco.py).
import os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
from scipy import ndimage as nd

ENT, TRI, SAI = sys.argv[1:4]
img = lambda k: os.path.join(ENT, f'Image_{k}.png')
CORPO, BAIXO = img(0), img(4)
os.makedirs(SAI, exist_ok=True)
N = 1024; ESC = 2; NS = N * ESC
F = '/usr/share/fonts/opentype/inter/'
NUM = F + 'InterDisplay-BlackItalic.otf'
PRETO = F + 'InterDisplay-Black.otf'
NEG = F + 'InterDisplay-Bold.otf'
ITA = F + 'Inter-BoldItalic.otf'
LIMA = (175, 255, 45, 255)
BRANCO = (240, 240, 236, 255)
TINTA = (12, 12, 12, 255)

# ---------------------------------------------------------------- máscara dos adesivos
orig = Image.open(CORPO).convert('RGBA')
a = np.array(orig.convert('RGB')).astype(float) / 255
alfa = np.array(orig)[..., 3]
r, g, b = a[..., 0], a[..., 1], a[..., 2]
mx = a.max(-1); mn = a.min(-1); sat = (mx - mn) / (mx + 1e-6)
verm = (r > 0.45) & (r > g * 2.2) & (r > b * 2.2) & (sat > 0.6)
cheio = nd.binary_fill_holes(nd.binary_closing(verm, structure=np.ones((3, 3)), iterations=6))
lab, n = nd.label(cheio & ~verm)
caixas = nd.find_objects(lab)
# componentes que NÃO são adesivo: recortes de janela, grade, peças mecânicas, frisos
MANTER = {2, 16, 19, 20, 21, 26, 32, 44, 45, 58, 60, 70, 71, 89, 93, 137, 156, 280, 289,
          298, 346, 347}
FAROIS = {69, 233}
LANTERNAS = {365, 366}
apagar = np.isin(lab, [i for i in range(1, n + 1) if i not in MANTER | FAROIS | LANTERNAS])
# a gravata da tampa traseira é vermelho sobre vermelho (não aparece como buraco): a caixa
# dela inteira é refeita com o vermelho em volta
apagar[212:466, 866:958] |= (alfa[212:466, 866:958] > 0) & (r[212:466, 866:958] > 0.3)

def preenche(img, buraco, fonte, escalas=(1.5, 3, 6, 12, 24, 48)):
    """Preenche 'buraco' com a média ponderada dos pixels de 'fonte' (convolução
    normalizada), da escala menor pra maior: cada pixel pega a menor que o alcança."""
    out = img.copy(); feito = ~buraco
    w = fonte.astype(float)
    for s in escalas:
        den = nd.gaussian_filter(w, s)
        ok = buraco & ~feito & (den > 0.05)
        if ok.any():
            for c in range(img.shape[-1]):
                num = nd.gaussian_filter(img[..., c] * w, s)
                out[..., c][ok] = num[ok] / den[ok]
            feito |= ok
    return out

# faróis: fica a lente escura; o resto do componente (patrocínios grudados) é apagado.
# A ponta de cada lente (lado da grade) ficava debaixo de adesivos e sumia junto com eles:
# o contorno é completado (polígono à mão em pixels da textura de 1024, seguindo as duas
# bordas da lente até fechar numa ponta arredondada logo abaixo da fileira de adesivos;
# a lente completa é o fecho convexo disso com a lente visível). Tudo dentro dela que não
# é lente limpa (a ponta nova, o número, restos de adesivo) vira a própria lente
# "esticada" ao longo do eixo do farol: cada pixel copia o da lente limpa mais perto
# andando pra trás no eixo. A borda é suavizada contra o vermelho e a ponta nova ganha o
# contorno escuro que a lente tem.
PONTAS = {69: ([(100, 186), (108, 175), (118, 174), (130, 177), (141, 182), (149, 188),
                (144, 197), (120, 205)], (0.55, -0.83)),
          233: ([(104, 448), (112, 466), (122, 467), (133, 463), (142, 457), (137, 447),
                 (130, 438), (118, 440)], (0.6, 0.8))}
from scipy.spatial import ConvexHull
lente_tot = np.zeros_like(verm); falta_tot = np.zeros_like(verm); contorno = np.zeros_like(verm)
lente_rgb = a.copy()
for cid in FAROIS:
    comp = lab == cid
    esc = comp & (mx < 0.45) & (sat < 0.55)
    esc = nd.binary_fill_holes(nd.binary_closing(esc, np.ones((3, 3)), iterations=3))
    l2, k = nd.label(esc); tam = nd.sum(esc, l2, range(1, k + 1))
    lente = (l2 == 1 + int(np.argmax(tam))) & comp
    claro = lente & (mx > 0.55) & (sat < 0.3)
    l3, k3 = nd.label(claro); t3 = nd.sum(claro, l3, range(1, k3 + 1))
    oito = nd.binary_dilation(l3 == 1 + int(np.argmax(t3)), iterations=2) & lente
    pol, eixo = PONTAS[cid]
    ys, xs = np.nonzero(lente)
    pts = np.concatenate([np.stack([xs, ys], 1), np.array(pol)]).astype(float)
    casca = pts[ConvexHull(pts).vertices]
    m = Image.new('L', (N, N)); ImageDraw.Draw(m).polygon([tuple(p) for p in casca], fill=1)
    cheia = np.array(m) > 0
    # restos de adesivo que a máscara da lente pegou (azul forte, branco) perto de onde
    # eles encostavam
    perto = nd.binary_dilation(comp & ~lente, iterations=4)
    resto = cheia & ~oito & ((sat > 0.5) | (perto & ((mx > 0.75) | (sat > 0.4))))
    limpa = lente & ~nd.binary_dilation(resto | oito, iterations=1)
    limpa &= nd.binary_erosion(limpa, iterations=1)
    falta = cheia & ~limpa
    eixo = np.array(eixo) / np.hypot(*eixo)
    # quem não acha lente limpa no eixo (rente à borda) copia a mais perto
    _, (iy, ix) = nd.distance_transform_edt(~limpa, return_indices=True)
    lente_rgb[falta] = a[iy[falta], ix[falta]]
    for y, x in zip(*np.nonzero(falta)):
        for k in np.arange(1, 160, 0.5):
            sx, sy = int(round(x - eixo[0] * k)), int(round(y - eixo[1] * k))
            if limpa[sy, sx]:
                lente_rgb[y, x] = a[sy, sx]; break
    contorno |= (cheia & ~nd.binary_erosion(cheia, iterations=2)) & ~nd.binary_dilation(lente, iterations=1)
    falta_tot |= falta; lente_tot |= cheia
    # em volta da lente completa tudo vira vermelho (sombra e borda de adesivo saem; a
    # borda da lente é refeita na mistura suave do fim)
    # (as letras vermelhas dos adesivos passam no teste do vermelho: o que está a poucos
    # pixels do componente também sai)
    apagar |= ((nd.binary_dilation(cheia, iterations=6) | nd.binary_dilation(comp, iterations=4))
               & ~cheia & ~np.isin(lab, list(MANTER))) | (comp & ~cheia)
# lanternas: o componente é só o contorno escuro do número; a lente em volta não é buraco
# no vermelho. Na faixa do número (caixa do componente, parte de cima) o que é branco ou
# preto sai e é refeito com o vermelho escuro da própria lente
num_lant = np.zeros_like(verm); lant = np.zeros_like(verm)
for cid in LANTERNAS:
    sl = caixas[cid - 1]; y0, y1, x0, x1 = sl[0].start, sl[0].stop, sl[1].start, sl[1].stop
    cx = np.zeros_like(verm); cx[y0:y1, x0 - 2:x1 + 2] = True; lant |= cx
    faixa = np.zeros_like(verm); faixa[y0 + 3:y0 + 32, x0 - 2:x1 + 2] = True
    num_lant |= nd.binary_dilation(faixa & ((sat < 0.5) | (mx < 0.16)), iterations=1) & faixa

# a borda dos adesivos é antisserrilhada (meio vermelha, meio branca) e passa no teste do
# vermelho: alarga a área apagada uns pixels, sem invadir o que fica
fica = nd.binary_dilation(np.isin(lab, list(MANTER)), iterations=1) | lente_tot | lant
apagar = nd.binary_dilation(apagar, iterations=3) & ~fica & (alfa > 0)

rgb = a.copy()
rgb = preenche(rgb, num_lant, lant & ~num_lant & (sat > 0.6), escalas=(2, 4, 8, 16))
rgb = preenche(rgb, apagar, verm & ~apagar & ~nd.binary_dilation(lente_tot, iterations=2))
# faróis: o miolo refeito é suavizado de leve (a cópia ao longo do eixo deixa degraus);
# a lente é estendida um pouco pra fora e o vermelho um pouco pra dentro, e as duas se
# misturam na borda pela máscara desfocada (antisserrilhado)
w = falta_tot.astype(float); den = nd.gaussian_filter(w, 0.7) + 1e-6
suave = np.stack([nd.gaussian_filter(lente_rgb[..., c] * w, 0.7) / den for c in range(3)], -1)
lente_rgb[falta_tot] = suave[falta_tot]
lente_rgb[contorno] *= 0.4
fora = nd.binary_dilation(lente_tot, iterations=3) & ~lente_tot
lente_rgb = preenche(lente_rgb, fora, lente_tot, escalas=(1, 2, 3))
dentro = lente_tot & ~nd.binary_erosion(lente_tot, iterations=3)
verm_rgb = preenche(rgb, dentro, (verm | apagar) & ~nd.binary_dilation(lente_tot, iterations=2), escalas=(1.5, 3, 6))
al = np.clip(nd.gaussian_filter(lente_tot.astype(float), 0.8), 0, 1)[..., None]
faixa = (fora | lente_tot)[..., None]
mist = al * lente_rgb + (1 - al) * verm_rgb
rgb = np.where(faixa, mist, rgb)
rgb = np.clip(rgb, 0, 1)

# especular: o alfa guarda a força do reflexo; refaz nas mesmas áreas (fonte: o vermelho)
espec = Image.open(img(3)).convert('RGBA'); ea = np.array(espec).astype(float) / 255
tirar = apagar | falta_tot | num_lant
ea[..., 3:] = preenche(ea[..., 3:], tirar, verm & ~nd.binary_dilation(tirar, iterations=2))
Image.fromarray((np.clip(ea, 0, 1) * 255).round().astype(np.uint8), 'RGBA').resize((NS, NS), Image.LANCZOS).save(os.path.join(SAI, 'especular.png'))
base = Image.fromarray((rgb * 255).round().astype(np.uint8)).resize((NS, NS), Image.LANCZOS)

# ---------------------------------------------------------------- UV → 3D
T = np.load(TRI)
P = T[:, :9].reshape(-1, 3, 3) - np.array([1.95, 1.248, 0])
UV = T[:, 9:].reshape(-1, 3, 2)
PX = np.stack([UV[..., 0] * N, (1 - UV[..., 1]) * N], -1)
CEN = PX.mean(1)
JS = []
for tp, tx in zip(P, PX):
    dP = np.stack([tp[1] - tp[0], tp[2] - tp[0]], 1); dX = np.stack([tx[1] - tx[0], tx[2] - tx[0]], 1)
    JS.append(dP @ np.linalg.inv(dX) if abs(np.linalg.det(dX)) > 1e-6 else np.full((3, 2), np.nan))
JS = np.array(JS)

def jacobiano(cx, cy, raio=14):
    m = np.hypot(CEN[:, 0] - cx, CEN[:, 1] - cy) < raio
    m &= ~np.isnan(JS[:, 0, 0])
    if m.sum() < 2: return jacobiano(cx, cy, raio * 1.6)
    return np.median(JS[m], 0)

# ---------------------------------------------------------------- desenhos
PPM = 900  # pixels por metro do desenho antes de ir pra textura

def tela(w, h): return Image.new('RGBA', (int(w * PPM), int(h * PPM)), (0, 0, 0, 0))

def cabe(texto, fonte, w, h, margem=0.06):
    tam = int(h * 1.5); d = ImageDraw.Draw(Image.new('L', (1, 1)))
    while tam > 6:
        f = ImageFont.truetype(fonte, tam); bb = d.textbbox((0, 0), texto, font=f)
        if bb[2] - bb[0] <= w * (1 - 2 * margem) and bb[3] - bb[1] <= h * (1 - 2 * margem): return f, bb
        tam -= 2
    return f, bb

def texto_em(im, texto, fonte, cor, contorno=0, cor_cont=TINTA, sombra=0, margem=0.06):
    W, H = im.size; d = ImageDraw.Draw(im)
    f, bb = cabe(texto, fonte, W - 2 * contorno - sombra, H - 2 * contorno - sombra, margem)
    x = (W - sombra - (bb[2] - bb[0])) / 2 - bb[0]; y = (H - sombra - (bb[3] - bb[1])) / 2 - bb[1]
    if sombra: d.text((x + sombra, y + sombra), texto, font=f, fill=cor_cont, stroke_width=contorno, stroke_fill=cor_cont)
    d.text((x, y), texto, font=f, fill=cor, stroke_width=contorno, stroke_fill=cor_cont)
    return im

def numero(w, h):
    """77 branco com contorno e sombra preta (estilo stock car, desenho próprio)."""
    im = tela(w, h); c = int(0.022 * PPM)
    return texto_em(im, '77', NUM, BRANCO, contorno=c, sombra=int(0.03 * PPM), margem=0.02)

def marca(texto, cor, fundo=None, fonte=PRETO, contorno=0, raio=0.25):
    def f(w, h):
        im = tela(w, h)
        if fundo:
            ImageDraw.Draw(im).rounded_rectangle((0, 0, im.width - 1, im.height - 1), radius=int(im.height * raio),
                                                 fill=fundo, outline=TINTA, width=max(2, int(im.height * 0.06)))
            texto_em(im, texto, fonte, cor, margem=0.16)
        else:
            texto_em(im, texto, fonte, cor, contorno=int(contorno * PPM), margem=0.04)
        return im
    return f

def selo(texto, cor, fundo):
    """Selo redondo (no lugar dos selos redondos do original)."""
    def f(w, h):
        im = tela(w, h); d = ImageDraw.Draw(im)
        d.ellipse((0, 0, im.width - 1, im.height - 1), fill=fundo, outline=TINTA, width=max(2, int(im.height * 0.05)))
        sub = Image.new('RGBA', (int(im.width * 0.8), int(im.height * 0.4)), (0, 0, 0, 0))
        texto_em(sub, texto, PRETO, cor, margem=0.02)
        im.alpha_composite(sub, ((im.width - sub.width) // 2, (im.height - sub.height) // 2))
        return im
    return f

def pilha(itens):
    """Várias plaquinhas empilhadas (lista de (desenho, altura relativa))."""
    def f(w, h):
        im = tela(w, h); tot = sum(p for _, p in itens); y = 0
        for des, p in itens:
            hh = h * p / tot; sub = des(w, hh * 0.86)
            im.alpha_composite(sub, (0, int(y * PPM + hh * 0.07 * PPM))); y += hh
        return im
    return f

OURO = (255, 196, 20, 255)

def capo(w, h):
    """Patrocinador principal (marca inventada) em amarelo com contorno e sombra pretos."""
    im = tela(w, h)
    return texto_em(im, 'TORVEX', PRETO, OURO, contorno=int(0.016 * PPM), sombra=int(0.02 * PPM), margem=0.02)

# direções de leitura em 3D (frente do carro em -y, z pra cima)
LADO_D = ((0, 1, 0), (0, 0, 1))     # lado x+: quem olha de fora lê da frente pra trás = +y
LADO_E = ((0, -1, 0), (0, 0, 1))    # lado x−
CAPO = ((1, 0, 0), (0, 1, 0))       # quem está na frente do carro lê o capô
TETO = ((0, -1, 0), (1, 0, 0))      # lido do lado x+
TRAS = ((-1, 0, 0), (0, 0, 1))      # quem está atrás do carro
TAMPA = ((-1, 0, 0), (0, -1, 0))    # tampa do porta-malas, lida de trás
FRENTE = ((1, 0, 0), (0, 0, 1))     # bico, lido de frente

KESTREL = marca('KESTREL', BRANCO, fonte=PRETO, contorno=0.012)
AXION = marca('AXION', TINTA, (175, 255, 45, 255))
NORDA = marca('NORDA', BRANCO, (28, 70, 170, 255))
VANTIX = marca('VANTIX', (255, 205, 0, 255), (16, 16, 16, 255))
HORUM = marca('HORUM', BRANCO, (20, 120, 70, 255))
QBIT = marca('QBIT', TINTA, (245, 245, 240, 255))
VELOCE = marca('VELOCE', BRANCO, (230, 110, 20, 255), fonte=ITA)
ORBITA = selo('ORBITA', (25, 55, 140, 255), (255, 200, 20, 255))
CORRIDA = marca('TORVEX RACING', BRANCO, fonte=NEG, contorno=0.004)

# (centro em px da textura 1024, largura e altura em metros, direções, desenho)
ADESIVOS = [
    ((511, 68), 0.66, 0.56, LADO_D, numero),           # porta x+
    ((504, 599), 0.66, 0.56, LADO_E, numero),          # porta x−
    ((599, 333), 0.92, 0.78, TETO, numero),            # teto
    ((225, 320), 1.05, 0.36, CAPO, capo),         # capô
    ((500, 744), 0.95, 0.20, TRAS, marca('TORVEX', OURO, fonte=PRETO, contorno=0.008)),  # para-choque
    ((915, 338), 0.80, 0.30, TAMPA, AXION),            # tampa traseira
    ((831, 135), 1.05, 0.22, LADO_D, KESTREL),         # paralama traseiro x+
    ((823, 528), 1.05, 0.22, LADO_E, KESTREL),         # paralama traseiro x−
    ((622, 70), 0.30, 0.30, LADO_D, ORBITA),           # selo redondo x+
    ((621, 583), 0.30, 0.30, LADO_E, ORBITA),          # selo redondo x−
    ((383, 94), 0.34, 0.50, LADO_D, pilha([(NORDA, 1), (VANTIX, 1), (QBIT, 1), (HORUM, 1)])),
    ((374, 567), 0.34, 0.50, LADO_E, pilha([(NORDA, 1), (VANTIX, 1), (QBIT, 1), (HORUM, 1)])),
    ((606, 165), 0.14, 0.30, LADO_D, pilha([(QBIT, 1), (VELOCE, 1), (HORUM, 1)])),       # coluna
    ((600, 505), 0.14, 0.30, LADO_E, pilha([(QBIT, 1), (VELOCE, 1), (HORUM, 1)])),
    ((760, 167), 0.40, 0.06, LADO_D, CORRIDA),         # site da equipe
    ((761, 502), 0.40, 0.06, LADO_E, CORRIDA),
    ((740, 191), 0.22, 0.16, LADO_D, HORUM),           # selo da pesca
    ((742, 478), 0.22, 0.16, LADO_E, HORUM),
    ((900, 105), 0.50, 0.09, LADO_D, VANTIX),          # faixa de patrocínios do paralama
    ((886, 572), 0.50, 0.09, LADO_E, VANTIX),
    ((975, 90), 0.20, 0.17, LADO_D, pilha([(VELOCE, 1), (NORDA, 1)])),
    ((970, 585), 0.20, 0.17, LADO_E, pilha([(VELOCE, 1), (NORDA, 1)])),
    ((60, 185), 0.20, 0.30, FRENTE, pilha([(AXION, 1), (NORDA, 1), (VELOCE, 1)])),      # bico
    ((60, 465), 0.20, 0.30, FRENTE, pilha([(AXION, 1), (NORDA, 1), (VELOCE, 1)])),
    ((135, 150), 0.30, 0.10, FRENTE, QBIT),
    ((125, 485), 0.30, 0.10, FRENTE, QBIT),
    ((640, 661), 0.36, 0.06, LADO_E, VANTIX),          # soleira
    ((630, 13), 0.36, 0.06, LADO_D, VANTIX),
]

def cola(fundo, centro, w, h, dirs, desenho):
    cx, cy = centro
    J = jacobiano(cx, cy)                      # 3×2: px (1024) → metros
    Ji = np.linalg.pinv(J)                     # 2×3: metros → px
    R = np.array(dirs[0], float); U = np.array(dirs[1], float)
    rv = Ji @ R; uv = Ji @ U                   # px por metro ao longo das direções
    M = np.stack([rv, uv], 1) * ESC            # colunas em px da textura final
    Mi = np.linalg.inv(M)
    im = desenho(w, h); Wd, Hd = im.size
    # pixel da textura p → (s,t) metros = Mi (p − c) → pixel do desenho
    c = np.array([cx, cy], float) * ESC
    A = np.array([[PPM, 0], [0, -PPM]]) @ Mi
    off = np.array([Wd / 2, Hd / 2]) - A @ c
    camada = im.transform((NS, NS), Image.AFFINE, (A[0, 0], A[0, 1], off[0], A[1, 0], A[1, 1], off[1]),
                          resample=Image.BICUBIC)
    fundo.alpha_composite(camada)

saida = base.convert('RGBA')
for centro, w, h, dirs, des in ADESIVOS:
    cola(saida, centro, w, h, dirs, des)
a2 = Image.fromarray(alfa).resize((NS, NS), Image.LANCZOS)
saida.putalpha(a2)
saida.save(os.path.join(SAI, 'carroceria.png'))

# ---------------------------------------------------------------- pneus: sai o nome do fabricante
bx = np.array(Image.open(BAIXO).convert('RGB')).astype(float) / 255
mx2 = bx.max(-1); mn2 = bx.min(-1); s2 = (mx2 - mn2) / (mx2 + 1e-6)
letra = np.zeros(mx2.shape, bool)
Y0, Y1, X1 = 628, 686, 714   # faixa preta do flanco do pneu
letra[Y0:Y1, :X1] = ((s2 > 0.2) & (mx2 > 0.18))[Y0:Y1, :X1]
letra = nd.binary_dilation(letra, iterations=2)
faixa = np.zeros_like(letra); faixa[Y0:Y1, :X1] = True
letra &= faixa
bx = preenche(bx, letra, faixa & ~letra & (mx2 < 0.2))
Image.fromarray((np.clip(bx, 0, 1) * 255).round().astype(np.uint8)).save(os.path.join(SAI, 'baixo.png'))
eb = np.array(Image.open(img(7)).convert('RGBA')).astype(float) / 255
eb = preenche(eb, letra, faixa & ~letra)
Image.fromarray((np.clip(eb, 0, 1) * 255).round().astype(np.uint8), 'RGBA').save(os.path.join(SAI, 'baixo_especular.png'))
print('ok', SAI)
