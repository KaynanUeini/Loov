# Delf: ajustes do .gltf do Showroom 3D (texturas ≤1024 px, PNG opaco vira JPEG)
# Export: SEM_JUNTAR=1 blender/cartas/exporta_showroom.py; depois gltfpack -cc -tr -vtf -si 0.6
import json, os, sys
from PIL import Image
os.chdir(sys.argv[1]); g = json.load(open('carro.gltf'))
for im in g.get('images', []):
    u = im['uri']; I = Image.open(u)
    if max(I.size) > 1024: I = I.resize((1024, max(1, 1024 * I.size[1] // I.size[0])), Image.LANCZOS)
    opaco = I.mode in ('RGB', 'L') or (I.mode == 'RGBA' and I.getchannel('A').getextrema()[0] == 255)
    if u.endswith('.png') and opaco:
        n = u[:-4] + '.jpg'; I.convert('RGB').save(n, quality=85); os.remove(u); im['uri'] = n; im['mimeType'] = 'image/jpeg'
    elif u.endswith('.png'): I.save(u, optimize=True)
    else: I.convert('RGB').save(u, quality=85)
json.dump(g, open('carro.gltf', 'w')); print('tex', [i['uri'] for i in g.get('images', [])], [m['name'] for m in g['materials']])
