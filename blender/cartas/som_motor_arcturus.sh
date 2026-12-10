#!/bin/bash
# Ronco do motor da carta Mítica "Arcturus" (F1 de 2020): public/cartas/arcturus/motor.mp3
#
# Origem: gravação real de um carro de fórmula V6 na pista, licença CC0 (domínio
# público: pode copiar, modificar e usar comercialmente sem pedir permissão):
#   Freesound 185152 — "6-cyl-V-6-FormulaRaceCar-comeToStart-Burnout-Start-and Climb"
#   (Ears68)  https://freesound.org/s/185152/
# Trecho de 12,0 s a 24,5 s: marcha lenta com aceleradas, largada e subida de giro.
# Mudanças nossas (pra ficar com cara de V6 turbo híbrido e não ser a gravação crua):
#   - tom 8% mais agudo (giro mais alto, como os híbridos atuais);
#   - equalização: menos ronco grave embolado (90 Hz) e mais "rasgado" no médio (1,8 kHz);
#   - compressor (segura os vales em que o carro se afasta do microfone);
#   - zumbido elétrico do motor híbrido (MGU-K) sintetizado: sobe junto com o giro na
#     largada e desce no fim, com um leve vibrato;
#   - entrada e saída suaves e volume padronizado (-16 LUFS).
# Uso: bash blender/cartas/som_motor_arcturus.sh   (precisa de curl, ffmpeg e python3 com numpy)
set -e
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$RAIZ/public/cartas/arcturus"
curl -sL -o "$TMP/v6.mp3" https://cdn.freesound.org/previews/185/185152_2214631-hq.mp3

INICIO=12.0; D=12.5; TOM=1.08
# zumbido elétrico: frequência acompanha o giro (largada por volta de 4 s a 8,5 s do trecho)
python3 - "$TMP/mguk.wav" "$D" <<'EOF'
import sys, wave, numpy as np
arq, D = sys.argv[1], float(sys.argv[2]); sr = 44100
t = np.arange(int(D * sr)) / sr
sobe = np.clip((t - 4.0) / 4.5, 0, 1); desce = np.clip((t - 8.6) / 2.5, 0, 1)
f = 900 + 2900 * sobe ** 1.4 - 1800 * desce + 25 * np.sin(2 * np.pi * 5.5 * t)
fase = 2 * np.pi * np.cumsum(f) / sr
env = 0.25 + 0.75 * sobe - 0.6 * desce
y = (0.012 * env * (np.sin(fase) + 0.35 * np.sin(2 * fase))).clip(-1, 1)
w = wave.open(arq, 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr)
w.writeframes((y * 32767).astype(np.int16).tobytes()); w.close()
EOF
FIM=$(python3 -c "print($D-1.5)")
ffmpeg -v error -y -ss $INICIO -t $D -i "$TMP/v6.mp3" -i "$TMP/mguk.wav" \
  -filter_complex "
  [0:a]aresample=44100,asetrate=44100*$TOM,aresample=44100,atempo=1/$TOM,highpass=f=50,
       equalizer=f=90:t=q:w=1:g=-3,equalizer=f=1800:t=q:w=1.2:g=3,
       acompressor=threshold=-24dB:ratio=4:attack=8:release=250:makeup=2[motor];
  [1:a]aresample=44100,pan=stereo|c0=c0|c1=c0[zum];
  [motor][zum]amix=inputs=2:weights='1 1':normalize=0,
       afade=t=in:d=0.3,afade=t=out:st=$FIM:d=1.5,loudnorm=I=-16:TP=-1.5:LRA=11" \
  -ar 44100 -b:a 96k "$RAIZ/public/cartas/arcturus/motor.mp3"
echo "gravado public/cartas/arcturus/motor.mp3"
