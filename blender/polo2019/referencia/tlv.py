# Leitor experimental do model.dat (SketchUp 2021+): árvore TLV = tag varint + uint32 tamanho + conteúdo.
import struct, collections, sys
d = open('model.dat', 'rb').read()
def varint(b, i):
    v = 0; s = 0
    while True:
        c = b[i]; i += 1; v |= (c & 0x7f) << s; s += 7
        if not c & 0x80: return v, i
def parse(i, fim, prof=0):
    nos = []
    while i < fim:
        try:
            if i + 6 > fim: return None
            tag = struct.unpack_from('<H', d, i)[0]; j = i + 2
            n = struct.unpack_from('<I', d, j)[0]; j += 4
            if j + n > fim: return None
        except Exception: return None
        filhos = parse(j, j + n, prof + 1) if n >= 6 and prof < 40 else None
        nos.append((tag, j, n, filhos)); i = j + n
    return nos if i == fim else None
if __name__ == '__main__':
    raiz = parse(0, len(d))
    print('raiz ok' if raiz else 'falhou', len(raiz or []))
    cont = collections.Counter(); exemplo = {}
    def anda(nos, caminho):
        for tag, j, n, f in nos:
            c = caminho + (tag,); cont[(len(c), tag)] += 1; exemplo.setdefault(tag, (j, n))
            if f: anda(f, c)
    if raiz: anda(raiz, ())
    for (prof, tag), k in sorted(cont.items())[:200]: print(prof, hex(tag), k, exemplo[tag][1])
