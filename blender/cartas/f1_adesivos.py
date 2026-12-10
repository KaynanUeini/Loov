# Adesivos do F1 das Cartas (Rigel): patrocinadores INVENTADOS (nenhuma marca real)
# e o número 12. Saem PNGs com fundo transparente em blender/cartas/f1_adesivos/,
# que o f1_rigel.py cola na carroceria. Uso: python3 f1_adesivos.py
import os
from PIL import Image, ImageDraw, ImageFont

AQUI = os.path.dirname(os.path.abspath(__file__))
SAIDA = os.path.join(AQUI, 'f1_adesivos')
os.makedirs(SAIDA, exist_ok=True)
F = '/usr/share/fonts/opentype/inter/'
ITALICO = F + 'Inter-BoldItalic.otf'
NEGRITO = F + 'InterDisplay-Bold.otf'
MONO = '/usr/share/fonts/truetype/jetbrains-mono/JetBrainsMono-ExtraBoldItalic.ttf'
VERMELHO = (196, 16, 34, 255)
BRANCO = (250, 250, 246, 255)
GRAFITE = (34, 32, 30, 255)

def texto(nome, palavra, fonte, cor, w=1024, h=256, margem=0.08, extra=None):
    im = Image.new('RGBA', (w, h), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    tam = h
    while tam > 10:
        f = ImageFont.truetype(fonte, tam); x0, y0, x1, y1 = d.textbbox((0, 0), palavra, font=f)
        if x1 - x0 <= w * (1 - 2 * margem) and y1 - y0 <= h * (1 - 2 * margem): break
        tam -= 4
    x = (w - (x1 - x0)) / 2 - x0; y = (h - (y1 - y0)) / 2 - y0
    if extra: extra(d, w, h, (x + x0, y + y0, x + x1, y + y1))
    d.text((x, y), palavra, font=f, fill=cor)
    im.save(os.path.join(SAIDA, nome + '.png')); return im

# VOLTRA (bebida energética inventada): letras em itálico com um corte em raio embaixo
def raio(d, w, h, caixa):
    x0, y0, x1, y1 = caixa
    d.polygon([(x0 - 30, y1 + 14), (x1 + 10, y1 + 6), (x1 + 40, y1 + 22), (x0 - 10, y1 + 30)], fill=VERMELHO)
texto('voltra', 'VOLTRA', ITALICO, VERMELHO, extra=raio, margem=0.12)
# NORDA (tecnologia inventada)
texto('norda', 'NORDA', NEGRITO, GRAFITE, margem=0.1)
# KESTREL (lubrificante inventado), pequeno, na asa dianteira
texto('kestrel', 'KESTREL', MONO, BRANCO, margem=0.08)
# LOOV na asa traseira (a própria plataforma)
texto('loov', 'LOOV', NEGRITO, BRANCO, w=1024, h=320, margem=0.1)

# número 12: círculo branco com borda grafite e o número preto (bico)
im = Image.new('RGBA', (512, 512), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
d.ellipse((16, 16, 496, 496), fill=BRANCO, outline=GRAFITE, width=18)
f = ImageFont.truetype(NEGRITO, 300); x0, y0, x1, y1 = d.textbbox((0, 0), '12', font=f)
d.text(((512 - (x1 - x0)) / 2 - x0, (512 - (y1 - y0)) / 2 - y0), '12', font=f, fill=GRAFITE)
im.save(os.path.join(SAIDA, 'numero12.png'))
# KESTREL (petrolífera inventada) no lugar onde o blueprint tinha o adesivo de petróleo:
# disco amarelo com borda vermelha e uma gota estilizada, + o nome em vermelho
AMARELO = (255, 205, 0, 255)
im = Image.new('RGBA', (1024, 320), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
cx, cy, r = 160, 160, 140
d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=AMARELO, outline=VERMELHO, width=20)
# gota: círculo embaixo + triângulo em cima (ponta pra cima), com um risco branco de brilho
d.ellipse((cx - 62, cy - 10, cx + 62, cy + 114), fill=VERMELHO)
d.polygon([(cx, cy - 112), (cx - 58, cy + 30), (cx + 58, cy + 30)], fill=VERMELHO)
d.arc((cx - 34, cy + 12, cx + 34, cy + 80), 200, 280, fill=AMARELO, width=12)
f = ImageFont.truetype(NEGRITO, 150); x0, y0, x1, y1 = d.textbbox((0, 0), 'KESTREL', font=f)
esc = min(1.0, 640 / (x1 - x0)); f = ImageFont.truetype(NEGRITO, int(150 * esc)); x0, y0, x1, y1 = d.textbbox((0, 0), 'KESTREL', font=f)
d.text((330 - x0, cy - (y1 - y0) / 2 - y0), 'KESTREL', font=f, fill=VERMELHO)
im.save(os.path.join(SAIDA, 'kestrel_emblema.png'))

# pneu: marca inventada ORBITA, duas vezes por flanco (faixa que dá a volta na roda)
im = Image.new('RGBA', (4096, 224), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
f = ImageFont.truetype(NEGRITO, 150)
for u in (0.25, 0.75):
    x0, y0, x1, y1 = d.textbbox((0, 0), 'O R B I T A', font=f)
    d.text((4096 * u - (x1 - x0) / 2 - x0, (224 - (y1 - y0)) / 2 - y0), 'O R B I T A', font=f, fill=BRANCO)
im.save(os.path.join(SAIDA, 'pneu_orbita.png'))

print('adesivos em', SAIDA, sorted(os.listdir(SAIDA)))
