# Uso: python3 capella_gltf.py <pasta do carro.gltf exportado por exporta_showroom.py>
# Ajustes do .gltf do Showroom 3D do Capella: texturas ≤1024 (PNG opaco vira JPEG) e o aço
# da carroceria sem a textura de metal (no three ele saía quase preto), cor clareada.
import json, os, sys
from PIL import Image
import numpy as np
os.chdir(sys.argv[1])
g = json.load(open('carro.gltf'))
for im in g['images']:
    u = im['uri']; I = Image.open(u)
    if max(I.size) > 1024: I = I.resize((1024, 1024 * I.size[1] // I.size[0]), Image.LANCZOS)
    opaco = I.mode in ('RGB', 'L') or (I.mode == 'RGBA' and I.getchannel('A').getextrema()[0] == 255)
    if u.endswith('.png') and opaco:
        n = u[:-4] + '.jpg'; I.convert('RGB').save(n, quality=85); os.remove(u); im['uri'] = n; im['mimeType'] = 'image/jpeg'
    elif u.endswith('.png'): I.save(u, optimize=True)
    else: I.convert('RGB').save(u, quality=85)
m = [m for m in g['materials'] if m['name'] == 'carroceria'][0]
pb = m['pbrMetallicRoughness']; pb.pop('metallicRoughnessTexture', None)
pb['metallicFactor'] = 0.6; pb['roughnessFactor'] = 0.36
cor = g['images'][g['textures'][pb['baseColorTexture']['index']]['source']]['uri']
a = np.asarray(Image.open(cor).convert('RGB')).astype(float) / 255
c = np.array([0.75, 0.76, 0.78]) ** (1 / 2.2)
a = a * 0.82 + (1 - (1 - a) * (1 - c)) * 0.18
Image.fromarray((a * 255).clip(0, 255).astype('uint8')).save(cor, quality=88)
# vidros fumê (para-brisa e janelas): no three o vidro com transmissão virava quase
# transparente e dava pra ver os bancos por cima; "vidro_escuro" é o fumê do showroom3d.js
for m in g['materials']:
    if m['name'] == 'vidro':
        m['name'] = 'vidro_escuro'; m.pop('extensions', None)
        m['pbrMetallicRoughness'].update(baseColorFactor=[0.02, 0.021, 0.024, 1], metallicFactor=0, roughnessFactor=0.1)
json.dump(g, open('carro.gltf', 'w'))
usadas = {im['uri'] for im in g['images']}
for f in os.listdir('.'):
    if f.endswith(('.jpg', '.png')) and f not in usadas: os.remove(f)
print('gltf ok', sorted(usadas))
