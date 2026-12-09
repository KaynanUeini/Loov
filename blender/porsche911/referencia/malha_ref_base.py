import numpy as np
from skp import acha, filhos, raw, todos
def ident(no): return raw(todos(no, 0x5de)[0]).hex()
def geometria(cont):
    vid = {}; V = []
    for c in acha(cont, 0x1389):
        for v in acha(c, 0x9c4):
            vid[ident(v)] = len(V); V.append(np.frombuffer(raw(acha(v, 0x9c5)[0]), '<f8'))
    E = {}
    for c in acha(cont, 0x138a):
        for e in acha(c, 0xbb8):
            E[ident(e)] = (raw(acha(e, 0xbb9)[0]).hex(), raw(acha(e, 0xbba)[0]).hex())
    F = []; MAT = []
    for c in acha(cont, 0x138b):
        for f in acha(c, 0xdac):
            laços = acha(acha(f, 0xdae)[0], 0x1194)
            usos = acha(laços[0], 0x1195)[0]
            poli = []
            for u in acha(usos, 0xfa0):
                a, b = E[raw(acha(u, 0xfa1)[0]).hex()]
                if raw(acha(u, 0xfa2)[0]) != b'\x00': a, b = b, a
                poli.append(vid[a])
            m = acha(f, 0xdaf); MAT.append(raw(m[0]).hex() if m else '')
            F.append(poli)
    return np.array(V).reshape(-1, 3), F, MAT
def mat4(m):
    M = np.eye(4); M[:3, :3] = m[:9].reshape(3, 3); M[:3, 3] = m[9:12]; M[3, 3] = m[12]; return M
