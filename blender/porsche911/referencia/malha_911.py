# Reconstrói o 911 do .skp com o material herdado dos grupos (0x7d1) e monta no Blender:
# frente em -Y, centro em x=0/y=0, chão em z=0, comprimento real 4,491 m.
import sys; sys.path.insert(0, '/tmp/claude-0/s/106387107296/scratchpad/ref911')
import numpy as np, bpy, collections
import skp
from skp import acha, filhos, raw, todos
from malha_ref_base import geometria, ident, mat4
NOME_MAT = {}
for m in todos(skp.raiz[0], 0x32c8):
    NOME_MAT[raw(acha(m, 0x5dc)[0])[6:].hex()] = raw(acha(m, 0x32cc)[0]).decode(errors='replace')
def inst_mat(i):
    a = acha(i, 0x7d0)[0]; m = acha(a, 0x7d1)
    return raw(m[0]).hex() if m else ''
DEFS = {}
for no in todos(skp.raiz[0], 0x157c):
    cont = acha(no, 0x1388)[0]
    insts = [(raw(acha(i, 0x1967)[0]).hex(), np.frombuffer(raw(acha(i, 0x1966)[0]), '<f8'), inst_mat(i)) for i in skp.instancias(cont)]
    DEFS[ident(no)] = (raw(acha(no, 0x157e)[0]).decode(errors='replace'), geometria(cont), insts)
raiz_cont = None
for f in filhos(skp.raiz[0]):
    for g in filhos(f):
        if g[0] == 0x1388: raiz_cont = g
objs = []
def anda(k, M, cam, herdado):
    nome, (V, F, MAT), inst = DEFS[k]
    if len(V) and F and nome != 'Object':
        p = np.c_[V, np.ones(len(V))] @ M.T
        objs.append((cam + [nome], p[:, :3] / p[:, 3:4], F, [m or herdado for m in MAT]))
    for g, m, mi in inst: anda(g, M @ mat4(m), cam + [nome], mi or herdado)
for i in skp.instancias(raiz_cont):
    anda(raw(acha(i, 0x1967)[0]).hex(), mat4(np.frombuffer(raw(acha(i, 0x1966)[0]), '<f8')), [], inst_mat(i))
objs = [o for o in objs if o[0][-1] not in ('Object', 'Group#7')]
T = np.concatenate([o[1] for o in objs])
esc = 4.491 / (T[:, 0].max() - T[:, 0].min())
cx = (T[:, 0].max() + T[:, 0].min()) / 2; cy = (T[:, 1].max() + T[:, 1].min()) / 2; z0 = T[:, 2].min()
bpy.ops.wm.read_factory_settings(use_empty=True)
mats = {}; cont = collections.Counter()
for cam, P, F, MAT in objs:
    # giro de +90° em z: comprimento (x do skp) vira y, frente (x pequeno) vai pra -y
    Q = np.stack([-(P[:, 1] - cy), P[:, 0] - cx, P[:, 2] - z0], 1) * esc
    me = bpy.data.meshes.new(cam[-1]); me.from_pydata(Q.tolist(), [], F); me.validate()
    ob = bpy.data.objects.new('/'.join(cam), me); bpy.context.scene.collection.objects.link(ob)
    nomes = [NOME_MAT.get(mk, 'sem') for mk in MAT]
    ordem = list(dict.fromkeys(nomes))
    for n in ordem:
        if n not in mats: mats[n] = bpy.data.materials.new(n)
        me.materials.append(mats[n])
    for n in nomes: cont[n] += 1
    if len(me.polygons) == len(nomes): me.polygons.foreach_set('material_index', [ordem.index(n) for n in nomes])
T2 = np.concatenate([np.array([v.co for v in o.data.vertices]) for o in bpy.data.objects])
print('objetos', len(objs), 'faces', sum(len(o[2]) for o in objs), 'caixa', T2.min(0).round(3), T2.max(0).round(3))
print(cont.most_common(30))
bpy.ops.wm.save_as_mainfile(filepath='/tmp/claude-0/s/106387107296/scratchpad/ref911/referencia.blend')
