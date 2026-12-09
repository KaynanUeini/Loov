# Junta os renders numa folha de conferência.
import sys
from PIL import Image
pasta, saida = sys.argv[1], sys.argv[2]
L = Image.open(f'{pasta}/lateral.png'); T = Image.open(f'{pasta}/topo.png')
F = Image.open(f'{pasta}/frontal.png'); R = Image.open(f'{pasta}/traseira.png'); Q = Image.open(f'{pasta}/tres_quartos.png')
W = 1600
H = L.height + T.height + F.height + Q.height
img = Image.new('RGB', (W, H), (20, 20, 20)); y = 0
img.paste(L, (0, y)); y += L.height
img.paste(T, (0, y)); y += T.height
img.paste(F, (0, y)); img.paste(R, (W - R.width, y)); y += F.height
img.paste(Q, (0, y))
img.save(saida, quality=88)
