// Versão AVIF das folhas de giro das Cartas (public/cartas/<modelo>/<cor>_giro.avif),
// ao lado do .webp. A página usa o AVIF quando o aparelho entende (iPhone com
// iOS 16+, Chrome, Android recente) e o WebP nos outros.
//
// Qualidade 65 com cor cheia (4:4:4): 30–40% menor que o WebP e, ampliado 3×,
// igual a ele (testado no Vega e nos adesivos do F1 Rigel: PSNR ≥ 44 dB e
// SSIM ≥ 0,993 contra o WebP).
//
// Uso (precisa do sharp: npm i sharp, fora do projeto):
//   node blender/cartas/giro_avif.js            só as folhas que ainda não têm .avif
//   node blender/cartas/giro_avif.js --todas    refaz todas (ex.: depois de regravar giros)
//   node blender/cartas/giro_avif.js vega       só um modelo
const sharp = require('sharp');
const fs = require('fs'), path = require('path');

const RAIZ = path.join(__dirname, '..', '..', 'public', 'cartas');
const args = process.argv.slice(2);
const todas = args.includes('--todas');
const modelos = args.filter(a => !a.startsWith('--'));

(async () => {
  let antes = 0, depois = 0, feitos = 0;
  for (const modelo of fs.readdirSync(RAIZ).sort()) {
    const pasta = path.join(RAIZ, modelo);
    if (!fs.statSync(pasta).isDirectory() || (modelos.length && !modelos.includes(modelo))) continue;
    for (const arq of fs.readdirSync(pasta).filter(f => f.endsWith('_giro.webp')).sort()) {
      const ent = path.join(pasta, arq), sai = ent.replace(/\.webp$/, '.avif');
      if (!todas && fs.existsSync(sai)) continue;
      await sharp(ent).avif({ quality: 65, effort: 6, chromaSubsampling: '4:4:4' }).toFile(sai);
      const a = fs.statSync(ent).size, d = fs.statSync(sai).size;
      antes += a; depois += d; feitos++;
      console.log(`${modelo}/${arq}  ${Math.round(a / 1024)} KB → ${Math.round(d / 1024)} KB (${Math.round(100 - d * 100 / a)}% menor)`);
    }
  }
  if (feitos) console.log(`\n${feitos} folhas: ${(antes / 1048576).toFixed(1)} MB → ${(depois / 1048576).toFixed(1)} MB`);
  else console.log('nada a fazer (use --todas pra refazer)');
})();
