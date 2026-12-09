import numpy as np
def carrega(n):
    d = np.load(f'rot_{n}.npz'); return d['L'], d['M'], d['P'], d['A'], d['B']
def faixa(L, A, B, lab, bs, eixo_lin=True, nome=''):
    print(nome)
    for b in bs:
        i = int(round((b - B[0]) / 0.005)); c = np.where(L[i] == lab)[0]
        if len(c):
            # segmentos contíguos
            seg = np.split(c, np.where(np.diff(c) > 1)[0] + 1)
            print(f'  {b:.2f}: ' + ', '.join(f'{A[s[0]]:.3f}..{A[s[-1]]:.3f}' for s in seg))
L, M, P, A, B = carrega('topo')
faixa(L, A, B, 1, np.arange(0.0, 0.8, 0.1), nome='capô (topo) y por x')   # linhas = x
Lt = L.T; faixa(Lt, B, A, 1, np.arange(-1.95, -0.9, 0.1), nome='capô (topo) x por y')
faixa(Lt, B, A, 9, np.arange(-1.0, 0.2, 0.1), nome='para-brisa (topo) x por y')
faixa(Lt, B, A, 2, np.arange(1.3, 2.0, 0.05), nome='tampa (topo) x por y')
L, M, P, A, B = carrega('frente')
for lab, n in ((3, 'pc diant'), (1, 'capô'), (9, 'vidro/farol cam'), (7, 'far'), (0, 'body')):
    faixa(L, A, B, lab, np.arange(0.15, 1.4, 0.05), nome=f'frente {n}: x por z')
L, M, P, A, B = carrega('tras')
for lab, n in ((4, 'pc tras'), (2, 'tampa'), (9, 'cam'), (7, 'far')):
    faixa(L, A, B, lab, np.arange(0.15, 1.4, 0.05), nome=f'tras {n}: x por z')
