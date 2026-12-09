# Reconstrói as malhas do .skp (vértices, arestas, faces com laço externo) e monta no Blender.
import sys; sys.path.insert(0, '/tmp/claude-0/s/106387107296/scratchpad/ref')
import numpy as np, bpy, collections
import skp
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
GEO = {}
for no in todos(skp.raiz[0], 0x157c):
    GEO[ident(no)] = (raw(acha(no, 0x157e)[0]).decode(errors='replace'), geometria(acha(no, 0x1388)[0]), skp.defs[ident(no)]['inst'])
def mat4(m):
    M = np.eye(4); M[:3, :3] = m[:9].reshape(3, 3); M[:3, 3] = m[9:12]; M[3, 3] = m[12]; return M
objs = []
def anda(k, M, cam):
    nome, (V, F, MAT), inst = GEO[k]
    if len(V) and F:
        p = np.c_[V, np.ones(len(V))] @ M.T; objs.append((cam + [nome], p[:, :3] / p[:, 3:4], F, MAT))
    for g, m in inst: anda(g, M @ mat4(m), cam + [nome])
for g, m in skp.raiz_inst: anda(g, mat4(m), [])
T = np.concatenate([o[1] for o in objs])
esc = 4.057 / (T[:, 1].max() - T[:, 1].min()); cy = (T[:, 1].max() + T[:, 1].min()) / 2; z0 = T[:, 2].min()
bpy.ops.wm.read_factory_settings(use_empty=True)
mats = {}
cont = collections.Counter()
for cam, P, F, MAT in objs:
    Q = np.stack([P[:, 0], P[:, 1] - cy, P[:, 2] - z0], 1) * esc
    me = bpy.data.meshes.new(cam[-1]); me.from_pydata(Q.tolist(), [], F); me.validate()
    ob = bpy.data.objects.new('/'.join(cam[1:]), me); bpy.context.scene.collection.objects.link(ob)
    for i, mk in enumerate(MAT):
        if mk not in mats:
            mats[mk] = bpy.data.materials.new('m_' + mk)
        cont[mk] += 1
    ordem = list(dict.fromkeys(MAT))
    for mk in ordem: me.materials.append(mats[mk])
    idx = [ordem.index(mk) for mk in MAT]
    if len(me.polygons) == len(idx): me.polygons.foreach_set('material_index', idx)
print('objetos', len(objs), 'faces', sum(len(o[2]) for o in objs))
print(cont.most_common(30))
bpy.ops.wm.save_as_mainfile(filepath='/tmp/claude-0/s/106387107296/scratchpad/ref/referencia.blend')
