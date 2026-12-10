# Arcturus: o F1 de 2020 das Cartas (carta Mítica). Monta o carro_loov.blend a partir do
# modelo de base "Mercedec F1 2020" de Kevin Love (Sketchfab, licença CC-BY-4.0 — o crédito
# aparece na carta), com as texturas repintadas pelo f1_2020_adesivos.py (marcas inventadas,
# pintura lime, estrelinhas viram losangos) e pequenas mudanças de forma:
#  - asa traseira mais alta (placas laterais esticadas a partir da base);
#  - materiais renomeados com nomes neutros (nenhuma marca real fica dentro do arquivo);
#  - peças de "borrão" das rodas (só servem pra simular rotação em jogo) saem;
#  - texturas reduzidas pro site (no máximo 2048 no atlas de adesivos e 1024 nas outras).
# Uso: blender -b -P f1_arcturus.py -- <modelo_base.glb> <pasta texturas repintadas> <pasta de saída>
#   → <saída>/carro_loov.blend (+ <saída>/tex/ com as imagens usadas)
import sys, os, json, struct
AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(AQUI, '..', 'polo2019'))
import bpy
from PIL import Image
import estudio

args = sys.argv[sys.argv.index('--') + 1:]
GLB, TEX, SAIDA = [os.path.abspath(a) for a in args[:3]]
os.makedirs(os.path.join(SAIDA, 'tex'), exist_ok=True)

# nome original do material → nome neutro (prefixos que os scripts das Cartas entendem:
# 'adesivo' = decalque transparente, 'vidro', 'pneu', 'aro', 'disco', 'pinca', 'interno'...)
NOMES = {
    'Mirror': 'espelho', 'WeRaceLogo': 'adesivo_halo', 'MERCEDES_CARBON1': 'carbono_1',
    'EXT_Decals_Lights': 'mecanica_luz_chuva', 'Material_2': 'mecanica_placa', 'MERCEDES_PAINT': 'carenagem',
    'GENERIC': 'mecanica_a', 'car_chassis': 'carenagem_chassi', 'tvcam': 'camera_tv', 'MERCEDES_DETAIL': 'mecanica_detalhe',
    'EXT_Caliper_Logo': 'pinca_tampa', 'EXT_Caliper': 'pinca', 'GENERICS': 'mecanica_b', 'MERCEDES_CARBON2': 'carbono_2',
    'Tyre': 'pneu', 'RIM_BLUR': 'aro_borrao', 'mercedes_wheel_hub_BLUR': 'aro_cubo_borrao', 'mercedes_wheel_hub': 'aro_cubo',
    'discs': 'disco_a', 'EXT_Disc': 'disco_b', 'Halo_Stripes': 'halo_faixas', 'driver_number': 'numero',
    'mercedes_carbon3': 'carbono_3', 'decals': 'adesivo_patrocinios', 'GLASS': 'vidro_tela', 'Car_wing': 'asa',
    'merc1': 'asa_placas', '2020_light': 'lanterna_luz', 'REAR_LIGHT': 'lanterna_caixa', 'mercedes_steeringwheel': 'interno_volante',
    'mercedes_carbon4': 'carbono_4', 'CLEARLED': 'interno_led', 'CLEARLED_PRE': 'interno_led_2', 'W11_DISPLAY': 'interno_tela',
    'kers_brown': 'interno_kers_1', 'kers_green': 'interno_kers_2', 'kers_red': 'interno_kers_3', 'gp21_LCD': 'interno_lcd',
    'TAG_DRS_ON': 'interno_drs', 'SW_ALPHA': 'adesivo_volante', 'Steer_Logo': 'interno_logo', 'vehicle_revs_type2': 'interno_giros',
    'Material.001': 'interno_botao',
}
BORRAO = ('RIM_BLUR', 'mercedes_wheel_hub_BLUR')
ASA = ('Car_wing', 'merc1', '2020_light', 'REAR_LIGHT')

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=GLB)

# qual imagem (índice no GLB) cada material usa na cor base — as texturas repintadas
# têm o nome NN.png com esse índice
f = open(GLB, 'rb').read(); n = struct.unpack('<I', f[12:16])[0]; j = json.loads(f[20:20 + n])
COR = {m['name']: j['textures'][m['pbrMetallicRoughness']['baseColorTexture']['index']]['source']
       for m in j['materials'] if 'baseColorTexture' in m.get('pbrMetallicRoughness', {})}
NORMAL = {m['name']: j['textures'][m['normalTexture']['index']]['source'] for m in j['materials'] if 'normalTexture' in m}

FEITAS = {}
def reduz(origem, nome, maximo):
    """Copia a imagem pra <saída>/tex/<nome>.png com no máximo 'maximo' px de lado
    (a mesma imagem usada por vários materiais vira um arquivo só)."""
    if (origem, maximo) in FEITAS: return FEITAS[origem, maximo]
    im = Image.open(origem)
    if max(im.size) > maximo:
        esc = maximo / max(im.size); im = im.resize((max(1, round(im.size[0] * esc)), max(1, round(im.size[1] * esc))), Image.LANCZOS)
    dest = os.path.join(SAIDA, 'tex', nome + '.png'); im.save(dest, optimize=True)
    FEITAS[origem, maximo] = dest
    return dest

def textura_de(mat, entrada):
    no = entrada.links[0].from_node if entrada.links else None
    while no is not None and no.type != 'TEX_IMAGE':
        no = no.inputs[0].links[0].from_node if no.inputs and no.inputs[0].links else None
    return no

for o in list(bpy.context.scene.objects):
    if o.type != 'MESH': continue
    nomes = [m.name for m in o.data.materials if m]
    if any(nm in BORRAO for nm in nomes):
        bpy.data.objects.remove(o, do_unlink=True); continue
    # asa traseira 12% mais alta, esticando tudo acima de z = 0,66 m
    if any(nm in ASA for nm in nomes):
        mw = o.matrix_world; inv = mw.inverted()
        for v in o.data.vertices:
            w = mw @ v.co
            if w.z > 0.66: w.z = 0.66 + (w.z - 0.66) * 1.12
            v.co = inv @ w

for mat in list(bpy.data.materials):
    orig = mat.name
    if orig not in NOMES: continue
    if orig in BORRAO:
        bpy.data.materials.remove(mat); continue
    novo = NOMES[orig]
    if mat.node_tree:
        bsdf = mat.node_tree.nodes.get('Principled BSDF')
        if bsdf:
            no = textura_de(mat, bsdf.inputs['Base Color'])
            if no is not None and orig in COR:
                k = COR[orig]; rep = os.path.join(TEX, f'{k:02d}.png')
                base = rep if os.path.exists(rep) else no.image.filepath_raw
                if not os.path.exists(base):                        # imagem embutida no GLB: salva antes
                    base = os.path.join(SAIDA, 'tex', f'_orig_{k:02d}.png'); no.image.save(filepath=base)
                no.image = bpy.data.images.load(reduz(base, f'{novo}_cor', 2048 if novo == 'adesivo_patrocinios' else 1024), check_existing=True)
            nn = mat.node_tree.nodes.get('Normal Map')
            if nn is not None and orig in NORMAL:
                tn = textura_de(mat, nn.inputs['Color'])
                if tn is not None and tn.image is not None:
                    base = os.path.join(SAIDA, 'tex', f'_orig_n_{NORMAL[orig]:02d}.png')
                    if not os.path.exists(base): tn.image.save(filepath=base)
                    base = os.path.abspath(base)
                    tn.image = bpy.data.images.load(reduz(base, f'{novo}_normal', 1024), check_existing=True)
                    tn.image.colorspace_settings.name = 'Non-Color'
    mat.name = novo
# imagens antigas sem uso e cópias temporárias saem
for im in list(bpy.data.images):
    if im.users == 0: bpy.data.images.remove(im)
for a in os.listdir(os.path.join(SAIDA, 'tex')):
    if a.startswith('_orig_'): os.remove(os.path.join(SAIDA, 'tex', a))

# os scripts das Cartas trocam a cor do material "pintura": o Arcturus tem a pintura
# na textura, então existe um "pintura" sem uso só pra eles não falharem
if 'pintura' not in bpy.data.materials:
    p = bpy.data.materials.new('pintura'); p.use_nodes = True; p.use_fake_user = True   # sem dono, senão some ao salvar

# hierarquia do importador (Sketchfab_model → root → …) sai: cada peça fica solta, com a
# transformação aplicada, e a raiz vazia é apagada
for o in [o for o in bpy.context.scene.objects if o.type == 'MESH']:
    mw = o.matrix_world.copy(); o.parent = None; o.matrix_world = mw
for o in [o for o in bpy.context.scene.objects if o.type == 'EMPTY']:
    bpy.data.objects.remove(o, do_unlink=True)
for o in bpy.context.scene.objects:
    o.name = 'arcturus_' + (o.data.materials[0].name if o.data.materials else o.name)
    o.data.name = o.name

estudio.construir()
bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(SAIDA, 'carro_loov.blend'))
print('ok', len([o for o in bpy.data.objects if o.type == 'MESH']), 'peças')
