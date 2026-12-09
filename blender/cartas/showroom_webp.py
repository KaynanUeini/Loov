# Converte os renders do Showroom (PNG, render_showroom.py) para WebP no public/.
# Uso: python showroom_webp.py <pasta do render>/showroom ../../public/cartas/<modelo>/showroom
# Só converte o que ainda não existe (pode rodar de novo enquanto o render anda).
import os, sys
from PIL import Image

origem, destino = sys.argv[1], sys.argv[2]
os.makedirs(destino, exist_ok=True)
n = 0
for arq in sorted(os.listdir(origem)):
    if not arq.endswith('.png'):
        continue
    saida = os.path.join(destino, arq[:-4] + '.webp')
    if os.path.exists(saida):
        continue
    # q78: ~17 KB por quadro em 960x540 (≈1,2 MB por cor, 72 quadros)
    Image.open(os.path.join(origem, arq)).convert('RGB').save(saida, quality=78, method=6)
    n += 1
print(f'{n} quadros convertidos em {destino}')
