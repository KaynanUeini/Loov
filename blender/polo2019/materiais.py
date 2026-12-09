# Materiais PBR automotivos (Principled BSDF)
import bpy

def principled(nome, cor, rough, metal=0.0, coat=0.0, coat_rough=0.03, ior=1.5, trans=0.0, emis=None, forca=0.0, alpha=1.0):
    m = bpy.data.materials.new(nome); m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = (*cor, 1)
    b.inputs['Roughness'].default_value = rough
    b.inputs['Metallic'].default_value = metal
    b.inputs['IOR'].default_value = ior
    b.inputs['Transmission Weight'].default_value = trans
    b.inputs['Coat Weight'].default_value = coat
    b.inputs['Coat Roughness'].default_value = coat_rough
    if emis:
        b.inputs['Emission Color'].default_value = (*emis, 1); b.inputs['Emission Strength'].default_value = forca
    return m

def criar():
    M = {}
    # pintura metálica vermelha com verniz
    M['pintura'] = principled('pintura', (0.38, 0.012, 0.018), 0.2, metal=0.75, coat=1.0, coat_rough=0.04)
    M['plastico'] = principled('plastico', (0.022, 0.022, 0.024), 0.55)              # trim fosco (cinza muito escuro)
    M['plastico_brilho'] = principled('plastico_brilho', (0.012, 0.012, 0.013), 0.18, coat=0.6)  # black piano
    M['borracha'] = principled('borracha', (0.012, 0.012, 0.012), 0.8)
    M['vidro'] = principled('vidro', (0.006, 0.008, 0.010), 0.0, ior=1.52)            # fumê, sem interior
    M['cromo'] = principled('cromo', (0.92, 0.92, 0.93), 0.07, metal=1.0)
    M['refletor'] = principled('refletor', (0.85, 0.86, 0.88), 0.14, metal=1.0)
    M['pneu'] = principled('pneu', (0.02, 0.02, 0.021), 0.7)
    M['bloqueio'] = principled('bloqueio', (0.0, 0.0, 0.0), 1.0)                     # preto absoluto atrás de grades
    M['lente'] = principled('lente', (1, 1, 1), 0.01, ior=1.5, trans=1.0)
    M['lente_vermelha'] = principled('lente_vermelha', (0.95, 0.06, 0.05), 0.03, ior=1.5, trans=0.85)
    M['lanterna_interna'] = principled('lanterna_interna', (0.55, 0.03, 0.02), 0.3, metal=0.3, emis=(0.8, 0.02, 0.01), forca=0.6)
    M['led'] = principled('led', (1, 1, 1), 0.3, emis=(0.92, 0.96, 1.0), forca=14)
    M['led_vermelho'] = principled('led_vermelho', (0.6, 0, 0), 0.3, emis=(1.0, 0.02, 0.01), forca=9)
    M['ambar'] = principled('ambar', (0.9, 0.35, 0.0), 0.15, trans=0.6)
    M['roda'] = principled('roda', (0.72, 0.73, 0.75), 0.22, metal=1.0)
    M['roda_escura'] = principled('roda_escura', (0.08, 0.08, 0.09), 0.3, metal=1.0)
    M['disco'] = principled('disco', (0.55, 0.55, 0.56), 0.42, metal=1.0)
    M['pinca'] = principled('pinca', (0.06, 0.06, 0.065), 0.4)
    M['espelho'] = principled('espelho', (0.9, 0.9, 0.92), 0.02, metal=1.0)
    M['placa'] = principled('placa', (0.85, 0.85, 0.85), 0.35)
    M['placa_azul'] = principled('placa_azul', (0.0, 0.08, 0.45), 0.35)
    M['placa_texto'] = principled('placa_texto', (0.01, 0.01, 0.01), 0.4)
    M['pneu'].node_tree.nodes['Principled BSDF'].inputs['Specular IOR Level'].default_value = 0.25
    return M
