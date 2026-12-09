# Sobrepõe o contorno da referência (vermelho) sobre o render da casca guia.
import sys, numpy as np
from PIL import Image, ImageFilter
pg, pr, saida = sys.argv[1:4]
out = []
for n in ('lat', 'topo', 'fre', 'tra'):
    g = Image.open(f'{pg}/{n}.png').convert('RGB'); r = np.array(Image.open(f'{pr}/{n}.png').convert('RGB')).astype(int)
    m = (r[..., 0] - r[..., 1]) > 40     # pixels vermelhos = referência
    mi = Image.fromarray((m * 255).astype(np.uint8)); borda = np.array(mi.filter(ImageFilter.FIND_EDGES)) > 0
    borda = np.array(Image.fromarray(borda.astype(np.uint8) * 255).filter(ImageFilter.MaxFilter(3))) > 0
    a = np.array(g); a[borda] = (255, 40, 40); out.append(Image.fromarray(a))
W = Image.new('RGB', (2000, 1300), 'white')
W.paste(out[0], (0, 0)); W.paste(out[1], (1000, 0)); W.paste(out[2], (0, 500)); W.paste(out[3], (800, 500)); W.save(saida)
