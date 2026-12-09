import sys; sys.path.insert(0, '/tmp/claude-0/s/106387107296/scratchpad/ref')
import numpy as np
from skp import defs, raiz_inst
def mat(m):
    M = np.eye(4); M[:3, :3] = m[:9].reshape(3, 3).T if TRANSP else m[:9].reshape(3, 3); M[:3, 3] = m[9:12]; M /= 1.0
    if m[12] not in (0, 1): M[:3, :] /= 1  # 13o valor: escala homogênea (w)
    return M, m[12]
import os; TRANSP = os.environ.get('TRANSP', '0') == '1'
pecas = []
def anda(guid, M, nomes, prof=0):
    df = defs[guid]
    if len(df['v']):
        p = np.c_[df['v'], np.ones(len(df['v']))] @ M.T
        pecas.append(('/'.join(nomes + [df['nome'].decode(errors='replace')]), p[:, :3] / p[:, 3:4]))
    for g, m in df['inst']:
        Mi, w = mat(m); Mi[3, 3] = w
        anda(g, M @ Mi, nomes + [df['nome'].decode(errors='replace')], prof + 1)
for g, m in raiz_inst:
    Mi, w = mat(m); Mi[3, 3] = w
    anda(g, Mi, [])
if __name__ == '__main__':
    tudo = np.concatenate([p for _, p in pecas])
    print('total', tudo.shape, tudo.min(0).round(1), tudo.max(0).round(1))
    for n, p in pecas: print(n, len(p), p.min(0).round(1), p.max(0).round(1))
