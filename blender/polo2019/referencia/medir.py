import numpy as np
def carrega(n):
    d = np.load(f'rot_{n}.npz'); return d['L'], d['M'], d['P'], d['A'], d['B']
L, M, P, A, B = carrega('lateral')
def faixa_y(lab, zs):
    for z in zs:
        i = int(round(z / 0.005)); c = np.where(L[i] == lab)[0]
        print(f'  z={z:.2f}: y {A[c.min()]:.3f} .. {A[c.max()]:.3f}' if len(c) else f'  z={z:.2f}: -')
def faixa_z(lab, ys):
    for y in ys:
        j = int(round((y + 2.1) / 0.005)); c = np.where(L[:, j] == lab)[0]
        print(f'  y={y:.2f}: z {B[c.min()]:.3f} .. {B[c.max()]:.3f}' if len(c) else f'  y={y:.2f}: -')
for nome, lab in (('porta_d', 5), ('porta_t', 6)):
    print(nome); faixa_y(lab, np.arange(0.22, 1.36, 0.06)); faixa_z(lab, np.arange(-0.8, 1.4, 0.1))
print('capo lateral'); faixa_z(1, np.arange(-1.95, -0.9, 0.1))
print('pc dianteiro lateral'); faixa_z(3, np.arange(-2.05, -1.3, 0.05))
print('pc traseiro lateral'); faixa_z(4, np.arange(1.55, 2.05, 0.05))
print('tampa lateral'); faixa_z(2, np.arange(1.6, 2.05, 0.05))
print('vidro (cam) lateral'); faixa_z(9, np.arange(-1.0, 1.9, 0.1))
