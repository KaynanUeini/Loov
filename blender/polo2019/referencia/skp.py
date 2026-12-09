# Extrai do model.dat: definições (GUID -> vértices) e instâncias (GUID + matriz), recursivamente.
import sys, struct
sys.path.insert(0, '/tmp/claude-0/s/106387107296/scratchpad/ref')
import numpy as np, tlv
d = tlv.d
raiz = tlv.parse(0, len(d))
def filhos(no): return no[3] or []
def acha(no, tag): return [f for f in filhos(no) if f[0] == tag]
def todos(no, tag, out=None):
    out = [] if out is None else out
    for f in filhos(no):
        if f[0] == tag: out.append(f)
        todos(f, tag, out)
    return out
def raw(no): return d[no[1]:no[1] + no[2]]
def instancias(cont):
    """Instâncias (0x1964) diretas em 0x138c e de grupos 0x138d->0x1d4c->0x1964."""
    res = []
    for c in acha(cont, 0x138c):
        for i in acha(c, 0x1964): res.append(i)
    for c in acha(cont, 0x138d):
        for g in acha(c, 0x1d4c):
            for i in acha(g, 0x1964): res.append(i)
    return res
def inst_info(i):
    m = np.frombuffer(raw(acha(i, 0x1966)[0]), '<f8')
    return raw(acha(i, 0x1967)[0]).hex(), m
def vertices(cont):
    vs = []
    for c in acha(cont, 0x1389):
        for v in acha(c, 0x9c4):
            vs.append(np.frombuffer(raw(acha(v, 0x9c5)[0]), '<f8'))
    return np.array(vs).reshape(-1, 3)
defs = {}
for k, no in enumerate(todos(raiz[0], 0x157c)):
    guid = raw(acha(no, 0x157d)[0]); nome = raw(acha(no, 0x157e)[0])
    cont = acha(no, 0x1388)[0]
    defs[raw(todos(no, 0x5de)[0]).hex()] = dict(nome=nome, v=vertices(cont), inst=[inst_info(i) for i in instancias(cont)])
modelo = [n for n in filhos(raiz[0]) if n[0] == 0x1f9][0]
cont_raiz = todos(modelo, 0x1388)[0] if False else None
# o 0x1388 de nível 3 (fora de 0x157c) é a geometria do modelo
for f in filhos(raiz[0]):
    for g in filhos(f):
        if g[0] == 0x1388: cont_raiz = g
raiz_v = vertices(cont_raiz); raiz_inst = [inst_info(i) for i in instancias(cont_raiz)]
if __name__ == '__main__':
    print('raiz vértices', len(raiz_v), 'instâncias', len(raiz_inst))
    for g, m in raiz_inst[:5]: print(g, m.round(3))
    for g, df in defs.items():
        v = df['v']; print(g, df['nome'], len(v), (v.min(0).round(1) if len(v) else ''), (v.max(0).round(1) if len(v) else ''), 'inst', len(df['inst']))
