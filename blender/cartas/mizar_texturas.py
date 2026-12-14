# Mizar (sedã clássico 1968, carta Rara): prepara as texturas do modelo de base
# ("Beetle/Fusca (Version 1)" de soujagah no Sketchfab, licença CC BY 4.0).
#  - A pintura do carro vem pintada na textura (azul-petróleo). No Blender as faces de
#    pintura passam pro material "pintura" das Cartas (a cor troca por carta); aqui sai a
#    máscara do azul (mascara_N.png, usada pelo mizar.py pra achar essas faces) e, nas
#    texturas, o azul vira o branco da saia (sobra só em lasquinhas de faces mistas, que
#    ficam com a textura: assim nenhuma cor de carta mostra o azul original);
#  - sem placas (o mizar.py tira as duas); o pedaço da textura delas trazia a marca do
#    autor e fica liso.
# Uso: python3 mizar_texturas.py <pasta com Image_N.png do GLB> <pasta de saída>
#   Image_0/3/6/9 = cor dos 4 materiais; Image_1/4/7/10 = metal/rugosidade (azul = metal).
import os, sys, shutil
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as nd

ENT, SAI = sys.argv[1:3]
os.makedirs(SAI, exist_ok=True)

def azul(a):
    """Máscara da pintura azul-petróleo (rgb em 0..1)."""
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    mx = a.max(-1); mn = a.min(-1); sat = (mx - mn) / (mx + 1e-6)
    return (sat > 0.35) & (g > r * 1.3) & (b > r * 1.3) & (np.abs(g - b) < 0.2) & (mx < 0.8)

# branco da saia (lateral de baixo, Image_0): a cor que entra no lugar do azul
BRANCO = np.array([0.84, 0.84, 0.82])

for k in (0, 3, 6, 9):
    im = Image.open(os.path.join(ENT, f'Image_{k}.png')).convert('RGBA')
    px = np.array(im).astype(float) / 255
    m = azul(px[..., :3])
    Image.fromarray((m * 255).astype(np.uint8)).save(os.path.join(SAI, f'mascara_{k}.png'))
    # o alfa (só os vidros usam) sai num arquivo à parte: a textura fica opaca (vira JPEG
    # no Showroom 3D) e o mizar.py acha os vidros por ele
    Image.fromarray(((px[..., 3] < 0.9) * 255).astype(np.uint8)).save(os.path.join(SAI, f'vidro_{k}.png'))
    # a borda do azul é antisserrilhada: alarga 1 px pra não sobrar contorno
    mm = nd.binary_dilation(m, iterations=1) & (px[..., :3].max(-1) < 0.9)
    px[..., :3][mm] = BRANCO
    out = Image.fromarray((px * 255).round().astype(np.uint8), 'RGBA')
    if k == 6:
        # placa: os carros das Cartas não têm placa (o mizar.py tira as duas); o pedaço da
        # textura dela trazia a marca do autor, então fica cinza-escuro liso
        ImageDraw.Draw(out).rectangle((258, 244, 484, 398), fill=(38, 38, 40, 255))
    out.convert('RGB').save(os.path.join(SAI, f'Image_{k}.png'))

for k in (1, 2, 4, 5, 7, 8, 10, 11):
    shutil.copy(os.path.join(ENT, f'Image_{k}.png'), os.path.join(SAI, f'Image_{k}.png'))
print('ok', SAI)
