# Superfície da casca guia como função contínua S(u, v) e ferramentas para desenhar
# as linhas dos painéis em vistas (lateral, frontal, traseira, topo) e gerar grades Coons.
import bpy, math
import numpy as np
from scipy.interpolate import RegularGridInterpolator, LinearNDInterpolator
from casca import NP

class Superficie:
    def __init__(self, guia):
        dg = bpy.context.evaluated_depsgraph_get()
        ev = guia.evaluated_get(dg)
        me = ev.to_mesh()
        n = len(me.vertices)
        co = np.empty(n * 3); me.vertices.foreach_get('co', co); co = co.reshape(-1, 3)
        uvl = me.uv_layers.active.data
        luv = np.empty(len(uvl) * 2); uvl.foreach_get('uv', luv); luv = luv.reshape(-1, 2)
        lv = np.empty(len(me.loops), dtype=np.int64); me.loops.foreach_get('vertex_index', lv)
        uv = np.zeros((n, 2)); uv[lv] = luv
        ev.to_mesh_clear()
        # grade regular: a subdivisão nível 4 divide cada quad do cage em 16x16
        Nu = (len(guia.data.vertices) // NP - 1) * 16 + 1; Nv = (NP - 1) * 16 + 1
        us = np.linspace(0, 1, Nu); vs = np.linspace(0, 1, Nv)
        self.us, self.vs = us, vs
        G = np.full((Nu, Nv, 3), np.nan)
        iu = np.rint(uv[:, 0] * (Nu - 1)).astype(int); iv = np.rint(uv[:, 1] * (Nv - 1)).astype(int)
        lado = co[:, 0] >= -1e-6
        G[iu[lado], iv[lado]] = co[lado]
        G[..., 0] = np.maximum(G[..., 0], 0)
        assert not np.isnan(G).any(), 'grade (u,v) incompleta'
        self.G = G
        self.F = RegularGridInterpolator((us, vs), G, method='cubic' if False else 'linear')
        # normais por diferença finita
        Gu = np.gradient(G, us, axis=0); Gv = np.gradient(G, vs, axis=1)
        N = np.cross(Gu, Gv); L = np.linalg.norm(N, axis=2, keepdims=True); L[L == 0] = 1
        self.N = N / L
        self.Fn = RegularGridInterpolator((us, vs), self.N, method='linear')
        # mapas inversos por vista: pontos cuja normal encara a vista
        UU, VV = np.meshgrid(us, vs, indexing='ij')
        P = G.reshape(-1, 3); Nn = self.N.reshape(-1, 3); UV = np.stack([UU.ravel(), VV.ravel()], 1)
        self._pts = {}
        def inv(mask, cols):
            self._pts[tuple(cols) + (int(mask.sum()),)] = None
            it = LinearNDInterpolator(P[mask][:, cols], UV[mask]); it._P = P[mask][:, cols]; it._UV = UV[mask]
            return it
        self.inv = {
            's': (inv(Nn[:, 0] > 0.30, [1, 2]), [1, 2]),
            'f': (inv(Nn[:, 1] < -0.30, [0, 2]), [0, 2]),
            'r': (inv(Nn[:, 1] > 0.30, [0, 2]), [0, 2]),
            't': (inv(Nn[:, 2] > 0.30, [0, 1]), [0, 1]),
        }

    def P(self, u, v):
        u = np.clip(np.asarray(u, float), 0, 1); v = np.clip(np.asarray(v, float), 0, 1)
        r = self.F(np.stack([u, v], -1).reshape(-1, 2))
        return r.reshape(u.shape + (3,)) if u.shape else r[0]

    def Nrm(self, u, v):
        u = np.clip(np.asarray(u, float), 0, 1); v = np.clip(np.asarray(v, float), 0, 1)
        n = self.Fn(np.stack([u, v], -1).reshape(-1, 2)); n = n / np.linalg.norm(n, axis=-1, keepdims=True)
        return n.reshape(u.shape + (3,)) if u.shape else n[0]

    def u_de_y(self, y, v):
        """u tal que S(u, v).y == y (busca binária; y cresce com u)."""
        a, b = 0.0, 1.0
        for _ in range(50):
            m = (a + b) / 2
            if self.P(m, v)[1] < y: a = m
            else: b = m
        return (a + b) / 2

    def ancora(self, a):
        """Converte uma âncora em (u, v).
        ('s', y, z) lateral | ('f', x, z) frente | ('r', x, z) traseira | ('t', x, y) topo
        ('uv', u, v) direto | ('iso', y, j) na linha j do cage (0..11) na posição y"""
        k = a[0]
        if k == 'uv': return np.array([a[1], a[2]])
        if k == 'iso':
            v = a[2] / (NP - 1); return np.array([self.u_de_y(a[1], v), v])
        itp, cols = self.inv[k]
        alvo = np.array([a[1], a[2]])
        uv = itp(alvo.reshape(1, 2))[0]
        if np.isnan(uv).any():
            # fora do casco convexo: começa pelo ponto mais próximo da grade
            i = np.argmin(((itp._P - alvo) ** 2).sum(1)); uv = itp._UV[i].copy()
            print('aviso: âncora fora da vista', a, '-> mais próximo', itp._P[i].round(3))
        fix_u = 0.0 if (k == 'f' and a[1] == 0) else (1.0 if (k == 'r' and a[1] == 0) else None)
        fix_v = 1.0 if (k == 't' and a[1] == 0) else None
        # refinamento Gauss-Newton para cair exatamente no ponto pedido
        for _ in range(12):
            if fix_u is not None: uv[0] = fix_u
            if fix_v is not None: uv[1] = fix_v
            p = self.P(*uv)[cols]; r = p - alvo
            if np.linalg.norm(r) < 1e-5: break
            h = 1e-4
            J = np.stack([(self.P(uv[0] + h, uv[1])[cols] - p) / h, (self.P(uv[0], uv[1] + h)[cols] - p) / h], 1)
            if fix_u is not None: J[:, 0] = 0
            if fix_v is not None: J[:, 1] = 0
            d = np.linalg.lstsq(J, -r, rcond=None)[0]
            uv = np.clip(uv + d, 0, 1)
        if fix_u is not None: uv[0] = fix_u
        if fix_v is not None: uv[1] = fix_v
        return uv

    def curva(self, ancoras, cont):
        """Curva sobre a superfície passando pelas âncoras. cont = nº de segmentos entre âncoras
        (int único = total distribuído pelo comprimento). Retorna array (n, 2) em (u, v)."""
        uvs = [self.ancora(a) if not isinstance(a, np.ndarray) else a for a in ancoras]
        # densifica em (u, v) e mede comprimento 3D de cada trecho
        trechos = []
        for a, b in zip(uvs[:-1], uvs[1:]):
            t = np.linspace(0, 1, 60)[:, None]; d = a + (b - a) * t
            p = self.P(d[:, 0], d[:, 1]); L = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]
            trechos.append((d, L))
        if isinstance(cont, int):
            tot = sum(L[-1] for _, L in trechos)
            cont = [max(1, round(cont * L[-1] / tot)) for _, L in trechos]
            dif = sum(cont) - (sum(cont) if False else 0)
        out = []
        for (d, L), n in zip(trechos, cont):
            alvo = np.linspace(0, L[-1], n + 1)[:-1]
            out.append(np.stack([np.interp(alvo, L, d[:, 0]), np.interp(alvo, L, d[:, 1])], 1))
        out.append(uvs[-1][None]); return np.concatenate(out)

def reamostra(c, n):
    """Reamostra uma polilinha (k,2|3) para n pontos por comprimento."""
    L = np.r_[0, np.cumsum(np.linalg.norm(np.diff(c, axis=0), axis=1))]
    t = np.linspace(0, L[-1], n)
    return np.stack([np.interp(t, L, c[:, i]) for i in range(c.shape[1])], 1)

def coons(B, T, L, R):
    """Grade Coons (n x m) em (u, v). B/T: n pontos (de L para R); L/R: m pontos (de B para T)."""
    n, m = len(B), len(L)
    assert len(T) == n and len(R) == m
    s = np.linspace(0, 1, n)[:, None, None]; t = np.linspace(0, 1, m)[None, :, None]
    Bx = B[:, None]; Tx = T[:, None]; Lx = L[None]; Rx = R[None]
    c00, c10, c01, c11 = B[0], B[-1], T[0], T[-1]
    return ((1 - t) * Bx + t * Tx + (1 - s) * Lx + s * Rx
            - ((1 - s) * (1 - t) * c00 + s * (1 - t) * c10 + (1 - s) * t * c01 + s * t * c11))
