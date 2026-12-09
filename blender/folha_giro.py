# Monta as imagens da carta a partir dos renders de giro (render_pop.py, GIROS=-24..24):
#   <cor>_p00.webp  — quadro de frente (imagem parada)
#   <cor>_giro.webp — folha com os 49 quadros, COLUNAS por linha, na ordem -24 → +24
# Todos os quadros de um modelo usam a mesma caixa de recorte (o carro não pula entre quadros).
# Uso: python folha_giro.py <pasta_dos_pngs> <pasta_destino> [largura_quadro]
import sys, os, glob, re
from PIL import Image

ent, sai = sys.argv[1], sys.argv[2]
LARG = int(sys.argv[3]) if len(sys.argv) > 3 else 620
COLUNAS = 7
os.makedirs(sai, exist_ok=True)

quadros = {}   # cor -> {giro: arquivo}
for f in glob.glob(os.path.join(ent, '*.png')):
    m = re.match(r'(.+)_([+-]\d+)\.png$', os.path.basename(f))
    if m: quadros.setdefault(m.group(1), {})[int(m.group(2))] = f
GIROS = list(range(-24, 25))
for cor, q in quadros.items():
    falta = [g for g in GIROS if g not in q]
    assert not falta, f'{cor}: faltam {falta}'

caixa = None
for q in quadros.values():
    for g in GIROS:
        b = Image.open(q[g]).getchannel('A').point(lambda v: 255 if v > 8 else 0).getbbox()
        caixa = b if caixa is None else (min(caixa[0], b[0]), min(caixa[1], b[1]), max(caixa[2], b[2]), max(caixa[3], b[3]))
w, h = caixa[2] - caixa[0], caixa[3] - caixa[1]
alt = round(LARG * h / w)
print('caixa', caixa, 'quadro', LARG, 'x', alt, 'proporção', round(LARG / alt, 3))

linhas = -(-len(GIROS) // COLUNAS)
for cor, q in quadros.items():
    folha = Image.new('RGBA', (COLUNAS * LARG, linhas * alt), (0, 0, 0, 0))
    for i, g in enumerate(GIROS):
        im = Image.open(q[g]).convert('RGBA').crop(caixa).resize((LARG, alt), Image.LANCZOS)
        folha.paste(im, ((i % COLUNAS) * LARG, (i // COLUNAS) * alt))
        if g == 0: im.save(os.path.join(sai, f'{cor}_p00.webp'), 'WEBP', quality=84, method=6)
    folha.save(os.path.join(sai, f'{cor}_giro.webp'), 'WEBP', quality=80, method=6)
    print(cor, os.path.getsize(os.path.join(sai, f'{cor}_giro.webp')) // 1024, 'KB')
