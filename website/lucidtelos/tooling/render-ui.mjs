import {readFile,mkdir} from 'node:fs/promises';
import {fileURLToPath} from 'node:url';
const sharpModule=process.env.GORILLA_SHARP_MODULE || '/private/tmp/gorilla-cf-tools/node_modules/sharp/dist/index.mjs';
const {default:sharp}=await import(sharpModule);
const root=fileURLToPath(new URL('../',import.meta.url));
await mkdir(`${root}preview/redraws`,{recursive:true});
for(const name of ['home','parking','replay','drive']){
 const source=await readFile(`${root}assets/illustrations-v5/product-${name}-v5.svg`);
 for(const width of [600,1200]) await sharp(source).resize({width}).webp({quality:94}).toFile(`${root}assets/product-${name}-v5-${width}.webp`);
 await sharp(source).resize({width:name==='drive'?1000:603}).png().toFile(`${root}preview/redraws/${name}.png`);
}
console.log('Rendered vector UI artwork with the original canvas aspect ratios.');
