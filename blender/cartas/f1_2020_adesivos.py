# Adesivos do F1 2020 das Cartas: repinta as texturas do modelo de base (GLB CC-BY-4.0,
# "Mercedec F1 2020" de Kevin Love no Sketchfab) trocando TODAS as marcas reais por marcas
# inventadas, nos mesmos lugares, cores e orientações (espelhado / girado como o original).
#  - atlas de adesivos (27): patrocinadores → KESTREL, AXION, NORDA, VANTIX, HORUM, QBIT…
#  - pintura e chassi (06/09): emblema da equipe no lugar da estrela de três pontas e o
#    padrão de estrelinhas da tampa do motor vira um padrão de losangos de quatro pontas;
#  - pneu (16): ORBITA / VELOCE no lugar do fabricante; cubo (20/21): some a marca da roda;
#  - número (26): LOOV 22; asa traseira (29): AXION + KESTREL;
#  - atlas do volante (05): escudo, plaqueta e @ da outra equipe viram peças genéricas;
#  - lacre da FIA (47) e faixa do halo (01): sem texto.
# Uso: python3 f1_2020_adesivos.py <pasta com as texturas originais NN.png> <pasta de saída>
import os, sys, math
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter

ENT, SAI = sys.argv[1], sys.argv[2]
os.makedirs(SAI, exist_ok=True)
F = '/usr/share/fonts/opentype/inter/'
NEG = F + 'InterDisplay-Bold.otf'
PRETO = F + 'InterDisplay-Black.otf'
ITA = F + 'Inter-BoldItalic.otf'
FINO = F + 'InterDisplay-Light.otf'
SERIF = '/usr/share/fonts/truetype/liberation/LiberationSerif-Regular.ttf'
MONO = '/usr/share/fonts/truetype/jetbrains-mono/JetBrainsMono-ExtraBoldItalic.ttf'
TEAL = (0, 161, 155, 255)
BRANCO = (244, 244, 244, 255)

def abre(n): return Image.open(os.path.join(ENT, f'{n:02d}.png')).convert('RGBA')
def salva(im, n, modo):
    im.convert(modo).save(os.path.join(SAI, f'{n:02d}.png'))

def cabe(d, texto, fonte, w, h, margem=0.04, tam=None):
    """Maior fonte em que o texto cabe em w×h."""
    tam = tam or int(h * 1.4)
    while tam > 6:
        f = ImageFont.truetype(fonte, tam); b = d.textbbox((0, 0), texto, font=f)
        if b[2] - b[0] <= w * (1 - 2 * margem) and b[3] - b[1] <= h * (1 - 2 * margem): return f, b
        tam -= 2
    return f, b

def letreiro(w, h, texto, fonte, cor, alinha='c', margem=0.04, extra=None):
    """Imagem RGBA w×h com o texto centralizado (ou à esquerda) ocupando a caixa."""
    im = Image.new('RGBA', (w, h), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    f, b = cabe(d, texto, fonte, w, h, margem)
    x = (w - (b[2] - b[0])) / 2 - b[0] if alinha == 'c' else w * margem - b[0]
    y = (h - (b[3] - b[1])) / 2 - b[1]
    d.text((x, y), texto, font=f, fill=cor)
    if extra: extra(d, (x + b[0], y + b[1], x + b[2], y + b[3]))
    return im

def orienta(desenha, caixa, giro=0, espelho=False):
    """desenha(w, h) → imagem horizontal; gira (90 = anti-horário: texto lido de baixo pra
    cima; -90 = horário: lido de cima pra baixo; 180 = de ponta-cabeça) e espelha pra ficar
    como o original."""
    w, h = caixa[2] - caixa[0], caixa[3] - caixa[1]
    im = desenha(h, w) if giro in (90, -90) else desenha(w, h)
    if espelho: im = im.transpose(Image.FLIP_LEFT_RIGHT)
    if giro: im = im.rotate(giro, expand=True)
    return im.resize((w, h))

def cor_media(im, caixa):
    a = np.array(im.crop(caixa)).reshape(-1, 4); a = a[a[:, 3] > 200]
    return tuple(int(v) for v in np.median(a[:, :3], axis=0)) + (255,) if len(a) else BRANCO

# ── emblema da equipe: anel + estrela de QUATRO pontas (rosa dos ventos), bem diferente
#    da estrela de três pontas original ──────────────────────────────────────────────
def emblema(tam, cor=(225, 228, 230, 255), fundo=None, linha=None):
    im = Image.new('RGBA', (tam, tam), fundo or (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    c, r = tam / 2, tam * 0.46; lw = linha or max(2, int(tam * 0.05))
    d.ellipse((c - r, c - r, c + r, c + r), outline=cor, width=lw)
    for k in range(4):
        a = math.radians(45 + 90 * k)
        p = (c + math.cos(a) * r * 0.86, c + math.sin(a) * r * 0.86)
        e = (c + math.cos(a + math.pi / 2) * r * 0.16, c + math.sin(a + math.pi / 2) * r * 0.16)
        e2 = (c + math.cos(a - math.pi / 2) * r * 0.16, c + math.sin(a - math.pi / 2) * r * 0.16)
        d.polygon([p, e, (c, c), e2], fill=cor)
    d.ellipse((c - r * 0.1, c - r * 0.1, c + r * 0.1, c + r * 0.1), fill=fundo or (10, 10, 10, 255))
    return im

def gota(tam, cor=TEAL):
    """KESTREL: hexágono teal com um K branco recortado (no lugar da gota da petrolífera)."""
    im = Image.new('RGBA', (tam, tam), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    c, r = tam / 2, tam * 0.48
    d.polygon([(c + r * math.cos(math.radians(30 + 60 * k)), c + r * math.sin(math.radians(30 + 60 * k))) for k in range(6)], fill=cor)
    f, b = cabe(d, 'K', PRETO, tam * 0.62, tam * 0.62, 0)
    d.text((c - (b[2] - b[0]) / 2 - b[0], c - (b[3] - b[1]) / 2 - b[1]), 'K', font=f, fill=BRANCO)
    return im

def faixas_sem_texto(reg, eixo):
    """Faixas coloridas da campanha: cada linha (eixo 1) ou coluna (eixo 0) recebe a cor
    mais comum dela, o que apaga as letras por cima e mantém as faixas."""
    reg = np.array(reg); lin = reg if eixo == 1 else reg.transpose(1, 0, 2)
    for k in range(lin.shape[0]):
        px = lin[k][lin[k][:, 3] > 128]
        if len(px) < 4: continue
        q = (px[:, :3] // 24).astype(int); chave = q[:, 0] * 10000 + q[:, 1] * 100 + q[:, 2]
        v, c = np.unique(chave, return_counts=True); moda = px[chave == v[c.argmax()]][:, :3].mean(0)
        lin[k][lin[k][:, 3] > 0, :3] = moda.astype(np.uint8)
    return Image.fromarray(lin if eixo == 1 else lin.transpose(1, 0, 2))

# ═══ 27: atlas de adesivos (4096², fundo transparente) ═══════════════════════════════
im = abre(27); orig = im.copy()
def troca(caixa, desenha, giro=0, espelho=False):
    im.paste((0, 0, 0, 0), caixa)
    novo = orienta(desenha, caixa, giro, espelho)
    im.alpha_composite(novo, (caixa[0], caixa[1]))
def txt(texto, fonte, cor, **k): return lambda w, h: letreiro(w, h, texto, fonte, cor, **k)
def duas(t1, f1, c1, t2, f2, c2, prop=0.55):
    def dd(w, h):
        a = letreiro(w, int(h * prop), t1, f1, c1); b = letreiro(w, h - int(h * prop), t2, f2, c2)
        o = Image.new('RGBA', (w, h)); o.alpha_composite(a, (0, 0)); o.alpha_composite(b, (0, int(h * prop))); return o
    return dd
C = lambda k: cor_media(orig, k)
# petrolífera → KESTREL (texto) e hexágono (logo)
for cx in [(1770, 21, 1978, 264), (2052, 2272, 2406, 2578), (3549, 2517, 3872, 2897)]:
    lado = min(cx[2] - cx[0], cx[3] - cx[1])
    troca(cx, lambda w, h, s=lado: (lambda g: (lambda o: (o.alpha_composite(g, ((w - s) // 2, (h - s) // 2)), o)[1])(Image.new('RGBA', (w, h))))(gota(s)))
troca((1734, 265, 2014, 330), txt('KESTREL', NEG, C((1734, 265, 2014, 330))))
troca((407, 97, 959, 291), duas('KESTREL', NEG, BRANCO, 'ULTRA', ITA, BRANCO, 0.42))
troca((1149, 1639, 3211, 1945), txt('KESTREL', PRETO, C((1149, 1639, 3211, 1945)), margem=0.01), giro=180)
troca((1498, 3568, 3383, 3860), txt('KESTREL', PRETO, C((1498, 3568, 3383, 3860)), margem=0.01), giro=180)
troca((1944, 2843, 2639, 3187), duas('KESTREL', NEG, BRANCO, 'VELOX', ITA, BRANCO, 0.34), giro=180)
troca((170, 909, 349, 1261), duas('KESTREL', NEG, BRANCO, 'VELOX', ITA, BRANCO, 0.4), giro=90)
# segurança viária / campeonato / fundação → textos genéricos
troca((3338, 136, 3653, 262), duas('DIRIJA COM', NEG, BRANCO, 'SEGURANÇA', FINO, BRANCO, 0.5))
troca((2784, 168, 3075, 237), txt('A·01', ITA, BRANCO))
troca((484, 404, 909, 533), duas('INSTITUTO LOOV', NEG, BRANCO, 'ESPORTE PARA TODOS', FINO, BRANCO, 0.68))
def hx(w, h):
    o = letreiro(w, h, '   HX  PERFORMANCE', ITA, BRANCO, margem=0.02); d = ImageDraw.Draw(o)
    d.polygon([(4, h * 0.2), (h * 0.9, h * 0.2), (h * 0.6, h * 0.8), (0, h * 0.8)], fill=(40, 120, 220, 255)); return o
troca((1536, 424, 2268, 514), hx)
# tecnologia / segurança digital / relógio / chips / preparadora
troca((917, 784, 1884, 1035), txt('NORDA', NEG, BRANCO, margem=0.0))
def vantix(w, h):
    o = letreiro(w, h, '    VANTIX', PRETO, BRANCO, margem=0.02); d = ImageDraw.Draw(o)
    for k in range(3): d.line([(w * 0.02 + k * h * 0.12, h * 0.85), (w * 0.02 + h * 0.4 + k * h * 0.12, h * 0.15)], fill=BRANCO, width=max(3, int(h * 0.06)))
    return o
troca((723, 1119, 2063, 1378), vantix)
troca((2618, 976, 2940, 1380), lambda w, h: (lambda o: (o.alpha_composite(emblema(w, BRANCO), (0, (h - w) // 2)), o)[1])(Image.new('RGBA', (w, h))))
troca((3387, 719, 3562, 1129), txt('HORUM', SERIF, BRANCO, margem=0.0), giro=90)
troca((3595, 581, 3666, 1267), txt('R E L O J O A R I A', FINO, BRANCO, margem=0.0), giro=90)
troca((3893, 415, 4030, 888), txt('QBIT', PRETO, BRANCO, margem=0.0), giro=90)
troca((3889, 3451, 3968, 4056), txt('/// LVR', ITA, BRANCO, margem=0.0), giro=90)
troca((1099, 2181, 1217, 2644), txt('ORBITA', NEG, BRANCO, margem=0.02), giro=-90)
# grife de roupa: bandeira em duas cores (verde-lima e grafite) + MAREA
def marea(w, h):
    o = Image.new('RGBA', (w, h), (26, 28, 34, 255)); d = ImageDraw.Draw(o)
    d.rectangle((w * 0.12, h * 0.1, w * 0.88, h * 0.5), fill=(175, 255, 45, 255)); d.rectangle((w * 0.12, h * 0.5, w * 0.88, h * 0.9), fill=(240, 240, 236, 255))
    o.alpha_composite(letreiro(int(w * 0.76), int(h * 0.3), 'MAREA', NEG, (26, 28, 34, 255)), (int(w * 0.12), int(h * 0.15)))
    return o
troca((1538, 2197, 1821, 2614), marea, giro=-90)
# química do lado (INEOS) → AXION, letras empilhadas como no original
troca((451, 1628, 750, 2988), txt('AXION', FINO, BRANCO, margem=0.0), giro=-90)
# campanha: faixas coloridas sem texto; estrela da equipe → emblema próprio
cx = (3077, 723, 3244, 1499); im.paste(faixas_sem_texto(im.crop(cx), 0), cx[:2])
cx = (3390, 1682, 3692, 2021); reg = im.crop(cx); dd = ImageDraw.Draw(reg)
dd.rectangle((0, int(0.38 * (cx[3] - cx[1])), cx[2] - cx[0], cx[3] - cx[1]), fill=(0, 0, 0, 0))
reg.alpha_composite(emblema(200, (20, 20, 20, 255), linha=12), (90, 125)); im.paste(reg, cx[:2])
troca((3867, 1330, 4010, 2264), txt('LOOV  RACING', NEG, BRANCO, margem=0.0), giro=90)
salva(im, 27, 'RGBA')

# ═══ 06 e 09: pintura e chassi ═══════════════════════════════════════════════════════
def estrelinhas(im):
    """Troca cada estrelinha (mancha cinza ou vermelha pequena no fundo preto) por um
    losango de quatro pontas do mesmo tamanho e cor."""
    a = np.array(im.convert('RGB')).astype(int)
    lum, sat = a.max(2), a.max(2) - a.min(2)
    cinza = (lum > 45) & (sat < 40)
    verm = (a[:, :, 0] > 120) & (a[:, :, 1] < 60) & (a[:, :, 2] < 60)
    try:
        from scipy import ndimage
    except ImportError:
        return im
    d = ImageDraw.Draw(im)
    for mask in (cinza, verm):
        lab, n = ndimage.label(mask)
        for k, s in enumerate(ndimage.find_objects(lab), 1):
            h, w = s[0].stop - s[0].start, s[1].stop - s[1].start
            if not (8 <= max(h, w) <= 60) or (lab[s] == k).sum() > 0.45 * h * w: continue
            ys, xs = np.where(lab[s] == k); cor = tuple(int(v) for v in np.median(a[s][ys, xs], axis=0))
            # apaga com o preto do fundo e desenha o losango
            fundo = tuple(int(v) for v in np.median(a[max(0, s[0].start - 3):s[0].stop + 3, max(0, s[1].start - 3):s[1].stop + 3][~mask[max(0, s[0].start - 3):s[0].stop + 3, max(0, s[1].start - 3):s[1].stop + 3]], axis=0))
            m = (lab[s] == k); m = np.pad(m, 2) if False else m
            for y, x in zip(ys + s[0].start, xs + s[1].start): im.putpixel((int(x), int(y)), fundo)
            cxm, cym, r = s[1].start + w / 2, s[0].start + h / 2, max(h, w) * 0.42
            q = r * 0.22
            d.polygon([(cxm, cym - r), (cxm + q, cym - q), (cxm + r, cym), (cxm + q, cym + q), (cxm, cym + r),
                       (cxm - q, cym + q), (cxm - r, cym), (cxm - q, cym - q)], fill=cor)
    return im

for n in (6, 9):
    im = abre(n).convert('RGB'); d = ImageDraw.Draw(im)
    d.rectangle((40, 20, 710, 660), fill=(0, 0, 0))
    # devolve o que não é a estrela (faixas teal à direita do quadro apagado)
    o = abre(n).convert('RGB'); a = np.array(o)[20:660, 40:710].astype(int)
    keep = (a.max(2) - a.min(2)) > 60
    reg = np.array(im)[20:660, 40:710]; reg[keep] = a[keep]; im.paste(Image.fromarray(reg.astype(np.uint8)), (40, 20))
    e = emblema(600, (214, 218, 222, 255)); im.paste(e, (75, 37), e)
    im = estrelinhas(im)
    salva(im, n, 'RGB')

# ═══ 16: pneu → ORBITA (em cima) e VELOCE (embaixo), em arco ═════════════════════════
im = abre(16).convert('RGB'); a = np.array(im).astype(int)
H, W = a.shape[:2]; yy, xx = np.mgrid[:H, :W]; ang = np.degrees(np.arctan2(yy - H / 2, xx - W / 2)); rr = np.hypot(yy - H / 2, xx - W / 2)
amarelo = (a[:, :, 0] > 55) & (a[:, :, 0] - a[:, :, 2] > 22)
texto_m = amarelo & (((ang > -125) & (ang < -55)) | ((ang > 35) & (ang < 150))) & (rr > 150)
from scipy import ndimage
texto_m = ndimage.binary_dilation(texto_m, iterations=3) & (((ang > -127) & (ang < -53)) | ((ang > 33) & (ang < 152))) & (rr > 150)
amarelo = ndimage.binary_dilation(amarelo, iterations=3)
borr = np.array(im.filter(ImageFilter.GaussianBlur(14))).astype(int)
liso = ~amarelo
# borracha sem o amarelo: média local só dos pixels escuros
peso = np.array(Image.fromarray((liso * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(14))).astype(float) / 255 + 1e-3
fund = np.stack([np.array(Image.fromarray((a[:, :, c] * liso).astype(np.uint8)).filter(ImageFilter.GaussianBlur(14))) for c in range(3)], 2) / peso[..., None]
a[texto_m] = np.clip(fund[texto_m], 0, 255).astype(int); im = Image.fromarray(a.astype(np.uint8))
def arco(im, texto, raio, centro_ang, tam, cor, de_fora=True):
    d = ImageDraw.Draw(im); f = ImageFont.truetype(NEG, tam)
    larg = [d.textlength(ch, font=f) * 1.12 for ch in texto]; total = sum(larg)
    passo = 1 if de_fora else -1
    a0 = centro_ang - passo * math.degrees(total / raio) / 2
    for ch, lw in zip(texto, larg):
        am = a0 + passo * math.degrees(lw / 2 / raio)
        t = Image.new('RGBA', (tam * 2, tam * 2)); ImageDraw.Draw(t).text((tam, tam), ch, font=f, fill=cor, anchor='mm')
        rot = -(am + 90) if de_fora else -(am - 90)
        t = t.rotate(rot, resample=Image.BICUBIC)
        x, y = W / 2 + raio * math.cos(math.radians(am)), H / 2 + raio * math.sin(math.radians(am))
        im.paste(t, (int(x - tam), int(y - tam)), t)
        a0 += passo * math.degrees(lw / raio)
amr = (205, 180, 20, 255)
arco(im, 'ORBITA', 215, -90, 46, amr, True)
arco(im, 'VELOCE', 215, 90, 46, amr, False)
salva(im, 16, 'RGB')

# ═══ 20 e 21: cubo/aro — some a marca da roda (letras claras abaixo da faixa) ═══════
for n in (20, 21):
    a = np.array(abre(n).convert('RGB')).astype(int)
    z = a[800:]; clara = z.max(2) > 50; z[clara] = 0; a[800:] = z
    salva(Image.fromarray(a.astype(np.uint8)), n, 'RGB')

# ═══ 26: nome e número (LOOV / 22, esticados no mesmo formato alto do original) ════════
im = abre(26).convert('RGB'); d = ImageDraw.Draw(im)
def esticado(texto, fonte, caixa, cor):
    w, h = caixa[2] - caixa[0], caixa[3] - caixa[1]
    t = Image.new('L', (w * 2, h * 2)); dt = ImageDraw.Draw(t); f = ImageFont.truetype(fonte, h * 2)
    b = dt.textbbox((0, 0), texto, font=f); dt.text((-b[0], -b[1]), texto, font=f, fill=255)
    t = t.crop((0, 0, b[2] - b[0], b[3] - b[1])).resize((w, h), Image.LANCZOS)
    im.paste(Image.new('RGB', (w, h), cor), caixa[:2], t)
d.rectangle((78, 6, 430, 64), fill=(0, 0, 0))
esticado('LOOV', SERIF, (88, 14, 250, 56), (244, 244, 244))
for cx in ((70, 180, 466, 480), (580, 180, 980, 480)):
    d.rectangle(cx, fill=(0, 0, 0))
    esticado('22', NEG, (cx[0] + 6, cx[1] + 6, cx[2] - 6, cx[3] - 6), (244, 244, 244))
salva(im, 26, 'RGB')

# ═══ 29: asa traseira (AXION em cima, KESTREL na tarja teal) ══════════════════════════
im = abre(29).convert('RGB'); a = np.array(im).astype(int); d = ImageDraw.Draw(im)
teal = tuple(int(v) for v in np.median(a[1300:1460, 560:600].reshape(-1, 3), axis=0))
d.rectangle((540, 450, 1605, 676), fill=(0, 0, 0))
f, b = cabe(d, 'AXION', FINO, 1050, 206, 0); d.text((1072 - (b[2] - b[0]) / 2 - b[0], 563 - (b[3] - b[1]) / 2 - b[1]), 'AXION', font=f, fill=(240, 240, 240))
d.rectangle((549, 1273, 1594, 1491), fill=teal)
f, b = cabe(d, 'KESTREL', PRETO, 980, 170, 0); d.text((1072 - (b[2] - b[0]) / 2 - b[0], 1382 - (b[3] - b[1]) / 2 - b[1]), 'KESTREL', font=f, fill=(250, 250, 250))
salva(im, 29, 'RGB')

# ═══ 05: atlas do volante — escudo, logo da federação, @ e plaqueta viram genéricos ═══
im = abre(5).convert('RGB'); d = ImageDraw.Draw(im)
d.rectangle((256, 214, 370, 392), fill=(250, 214, 0)); e = emblema(100, (20, 20, 20, 255)); im.paste(e, (263, 250), e)
d.rectangle((586, 212, 690, 370), fill=(200, 200, 200)); e = emblema(90, (30, 30, 30, 255)); im.paste(e, (593, 245), e)
d.rectangle((0, 398, 850, 512), fill=(0, 0, 0))
f, b = cabe(d, 'LOOV RACING', NEG, 800, 100, 0); d.text((20 - b[0], 455 - (b[3] - b[1]) / 2 - b[1]), 'LOOV RACING', font=f, fill=(240, 240, 240))
d.rectangle((40, 880, 470, 1000), fill=(28, 28, 28))
f, b = cabe(d, 'LOOV · CHASSI 22', NEG, 380, 50, 0); d.text((60 - b[0], 900 - b[1]), 'LOOV · CHASSI 22', font=f, fill=(170, 170, 170))
f, b = cabe(d, 'FEITO PARA AS CARTAS', FINO, 380, 30, 0); d.text((60 - b[0], 960 - b[1]), 'FEITO PARA AS CARTAS', font=f, fill=(150, 150, 150))
salva(im, 5, 'RGB')

# ═══ 47: lacre técnico sem o logo da federação; 01: faixa do halo sem texto ═══════════
im = abre(47).convert('RGB'); d = ImageDraw.Draw(im); a = np.array(im).astype(int)
faixa = a[:, 70:185].reshape(-1, 3); azul = tuple(int(v) for v in np.median(faixa[faixa[:, 2] > 150], axis=0))
d.rectangle((88, 158, 152, 252), fill=azul)
salva(im, 47, 'RGB')
salva(faixas_sem_texto(abre(1), 1), 1, 'RGBA')

# ═══ pintura própria (evita copiar a identidade visual da equipe original) ═══════════
# O verde-água característico vira o lime da Loov (#afff2d) em TODAS as texturas de cor
# (mapas de normal ficam de fora), e o vermelho da carenagem (06/09) vira grafite.
import glob
def recolore(a, vermelho_grafite=False):
    rgb = a[:, :, :3].astype(float) / 255
    mx, mn = rgb.max(2), rgb.min(2); sat = (mx - mn) / (mx + 1e-6)
    r, g, b = rgb[:, :, 0], rgb[:, :, 1], rgb[:, :, 2]
    # matiz (0-1) vetorizado
    h = np.zeros_like(mx); d = mx - mn + 1e-6
    h = np.where(mx == r, ((g - b) / d) % 6, np.where(mx == g, (b - r) / d + 2, (r - g) / d + 4)) / 6
    teal = (h > 0.44) & (h < 0.56) & (sat > 0.35) & (mx > 0.15)
    v = np.clip(mx * 1.55, 0, 1); s = np.clip(sat * 1.15, 0, 1)
    lr, lg, lb = 0.686, 1.0, 0.176                       # #afff2d normalizado
    novo = np.stack([v * (1 - s * (1 - lr)), v * (1 - s * (1 - lg)), v * (1 - s * (1 - lb))], 2)
    rgb[teal] = novo[teal]
    if vermelho_grafite:
        verm = ((h < 0.04) | (h > 0.95)) & (sat > 0.45) & (mx > 0.12)
        cinza = (mx * 0.55)[..., None].repeat(3, 2) * np.array([0.92, 0.95, 1.0])
        rgb[verm] = cinza[verm]
    a = a.copy(); a[:, :, :3] = (rgb * 255).clip(0, 255).astype(np.uint8); return a
for arq in sorted(glob.glob(os.path.join(ENT, '*.png'))):
    n = int(os.path.basename(arq)[:2]); feito = os.path.join(SAI, f'{n:02d}.png')
    im = Image.open(feito if os.path.exists(feito) else arq); modo = im.mode
    a = np.array(im.convert('RGBA'))
    media = a[:, :, :3].reshape(-1, 3).mean(0)
    if media[2] > 200 and abs(media[0] - 128) < 30 and abs(media[1] - 128) < 30: continue   # mapa de normal
    b = recolore(a, vermelho_grafite=n in (6, 9))
    if not np.array_equal(a, b) or os.path.exists(feito):
        Image.fromarray(b).convert('RGBA' if 'A' in modo else 'RGB').save(feito)
print('ok')
