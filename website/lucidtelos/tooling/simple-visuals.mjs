import {writeFile,mkdir} from 'node:fs/promises';
import {fileURLToPath} from 'node:url';
const root=fileURLToPath(new URL('../',import.meta.url));
const assets=`${root}assets`;
const defs=`<defs><linearGradient id="route" x1="0" y1="1" x2="1" y2="0"><stop stop-color="#698f76"/><stop offset=".55" stop-color="#c0dbb1"/><stop offset="1" stop-color="#dab488"/></linearGradient><linearGradient id="fade" x2="1"><stop stop-color="#889f8d" stop-opacity="0"/><stop offset=".5" stop-color="#889f8d" stop-opacity=".2"/><stop offset="1" stop-color="#889f8d" stop-opacity="0"/></linearGradient></defs>`;
const label=(x,y,s,size=24,color='#9daaa0',anchor='start',weight=550)=>`<text x="${x}" y="${y}" font-size="${size}" fill="${color}" text-anchor="${anchor}" font-weight="${weight}">${s}</text>`;
const dot=(x,y,r=6,color='#12D2C2')=>`<circle cx="${x}" cy="${y}" r="${r}" fill="${color}"/>`;
const ring=(x,y,r,color='#12D2C2')=>`<circle cx="${x}" cy="${y}" r="${r}" stroke="${color}" stroke-opacity=".9" stroke-width="4.5" fill="none"/>`;
const line=(d,color='#8b9f8f',width=1,extra='')=>`<path d="${d}" fill="none" stroke="${color}" stroke-width="${width}" stroke-linecap="round" stroke-linejoin="round" ${extra}/>`;
const icons={
 pin:line('M0 21C-29-7-20-31 0-31C20-31 29-7 0 21Z','#12D2C2',4.5)+ring(0,-11,6,'#12D2C2'),
 clock:ring(0,0,22)+line('M0-12V0L10 6','#12D2C2',4.5),
 camera:line('M-25-12H-12L-6-21H8L14-12H26V22H-25Z','#12D2C2',4.5)+ring(1,4,10,'#12D2C2')
};
const home=`
${line('M50 154C210 36 291 125 432 75S686 89 770 38','#a3b2a1',1,'opacity=".09"')}
${line('M30 535C202 456 310 578 489 494S697 503 787 451','#a3b2a1',1,'opacity=".09"')}
${line('M173 438H268C308 438 310 412 310 360V321C310 270 344 256 390 256H458C525 256 576 229 576 193','#0A84FF',6)}
${ring(173,438,17,'#12D2C2')}${dot(173,438,5)}
${ring(576,150,43,'#12D2C2')}${label(576,164,'P',39,'#12D2C2','middle',800)}
${label(173,494,'出發',23,'#AEB3BD','middle')}
${label(511,142,'圓方停車場',29,'#F5F5F7','end',700)}
${label(511,175,'示範地點',17,'#AEB3BD','end')}
${dot(437,384,3,'#12D2C2')}${label(453,391,'泊低，記住位置。',21,'#AEB3BD')}
`;
const parking=`
${line('M159 186V262M159 325V402','#708578',1,'stroke-dasharray="2 10" opacity=".42"')}
<g transform="translate(159 154)">${icons.pin}</g>
<g transform="translate(159 294)">${icons.clock}</g>
<g transform="translate(159 434)">${icons.camera}</g>
${label(223,139,'位置',18,'#AEB3BD')}${label(223,184,'圓方停車場',35,'#F5F5F7','start',700)}
${label(223,278,'時間',18,'#AEB3BD')}${label(223,323,'記低入場時刻',31,'#F5F5F7')}
${label(223,418,'相片',18,'#AEB3BD')}${label(223,463,'留低車位細節',31,'#F5F5F7')}
`;
const drive=`
${label(266,163,'即時時速',19,'#AEB3BD','middle')}
<text x="266" y="346" font-size="176" fill="#F5F5F7" text-anchor="middle" font-weight="850" style="font-family:ui-rounded,'SF Pro Rounded','Arial Rounded MT Bold',-apple-system,BlinkMacSystemFont,sans-serif;font-variant-numeric:tabular-nums">0</text>
${label(266,397,'km/h',25,'#AEB3BD','middle')}
${line('M430 163V416','#abc0a6',1,'opacity=".16"')}
${ring(580,262,69,'#F5F5F7')}${ring(580,262,35,'#F5F5F7')}
${line('M497 262H663M580 179V345','#F5F5F7',2,'opacity=".45"')}
${dot(580,262,5,'#FF8C00')}
${label(580,397,'G 值',24,'#F5F5F7','middle')}
${label(400,490,'時速 · G 值 · 駕駛動作',20,'#AEB3BD','middle')}
`;
const replay=`
${line('M128 297C205 297 192 192 278 192H415C493 192 502 120 647 120','#FFFFFF',9,'opacity=".38"')}
${line('M128 297C205 297 192 192 278 192H415C493 192 502 120 647 120','#0A84FF',6)}
${ring(128,297,13,'#12D2C2')}${dot(128,297,4)}
${ring(647,120,13,'#0A84FF')}${dot(647,120,4,'#0A84FF')}
${label(128,344,'起點',18,'#AEB3BD','middle')}${label(647,81,'終點',18,'#AEB3BD','middle')}
${line('M143 433H669','#9bad9e',1,'opacity=".35"')}
${Array.from({length:22},(_,i)=>line(`M${151+i*24} ${i%5===0?423:428}V${i%5===0?443:438}`,'#93a693',1,'opacity=".45"')).join('')}
${line('M97 420L117 433L97 446Z','#F5F5F7',4.5)}
${line('M391 409V456','#FF8C00',2)}${dot(391,433,4,'#FF8C00')}
${label(391,501,'沿時間線，慢慢睇返。',24,'#F5F5F7','middle')}
`;
const all={home,parking,drive,replay};
await mkdir(assets,{recursive:true});
for(const [name,body] of Object.entries(all)){
 const h=name==='home'?620:580;
 const svg=`<svg xmlns="http://www.w3.org/2000/svg" width="800" height="${h}" viewBox="0 0 800 ${h}" style="font-family:PingFang TC,Helvetica Neue,sans-serif">${defs}${body}</svg>`;
 await writeFile(`${assets}/feature-${name}-v7.svg`,svg);
}
console.log('Created four minimal function illustrations; no screenshot or app-UI reconstruction.');
