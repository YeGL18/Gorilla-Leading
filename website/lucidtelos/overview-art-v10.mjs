import {icons} from './icons-v8.mjs';

// Small, flat feature diagrams. These explain capabilities, not App screen layouts.
const c={ink:'#ecf5ef',muted:'#94aa9e',dim:'#34473e',surface:'#24352d',deep:'#101a15',mint:'#12d2c2',orange:'#ff9d45',blue:'#64b6ff'};
export const overviewPalettes={
  park:{ink:'#ffe4b9',muted:'#accbd2',dim:'#4c7274',surface:'#355b54',deep:'#11332c',mint:'#6de5c6',orange:'#ffc58d',blue:'#9cbfff'},
  cameras:{ink:'#bad6ff',muted:'#b3cccd',dim:'#5c737b',surface:'#344c55',deep:'#172e37',mint:'#ffb196',orange:'#ffba73',blue:'#a9c4ff'},
  prediction:{ink:'#f0e1ff',muted:'#bed0eb',dim:'#596e85',surface:'#4c476d',deep:'#27243f',mint:'#c7adff',orange:'#ffc58e',blue:'#8dd8ed'},
  meters:{ink:'#e6f3bc',muted:'#b7d4b1',dim:'#5c7b62',surface:'#3c5949',deep:'#1e392b',mint:'#a4e6a7',orange:'#ffd185',blue:'#a6d8e5'},
  drive:{ink:'#ffe6b4',muted:'#d4cbb0',dim:'#7b7156',surface:'#4f4b3c',deep:'#322c22',mint:'#b7dfb8',orange:'#ffb17d',blue:'#aad4e9'},
  replay:{ink:'#ddecff',muted:'#abc9e1',dim:'#526d89',surface:'#314f6b',deep:'#193644',mint:'#dbb9ef',orange:'#ffc2aa',blue:'#8bc7ff'},
  airport:{ink:'#b6e0ff',muted:'#ffd392',dim:'#597b85',surface:'#69523b',deep:'#203b43',mint:'#95e2d0',orange:'#ffbe8c',blue:'#9bcaff'},
  community:{ink:'#ffe1d8',muted:'#ddb5ad',dim:'#865d6b',surface:'#6b414d',deep:'#3a2833',mint:'#ffb5a5',orange:'#ffd18e',blue:'#c7c0f7'},
  live:{ink:'#f2ecd4',muted:'#d7d4b2',dim:'#5a8272',surface:'#365e51',deep:'#173e32',mint:'#91efd0',orange:'#f8cd8f',blue:'#afd7ef'},
  telemetry:{ink:'#e3d2ff',muted:'#b8c9df',dim:'#6f6788',surface:'#4c4269',deep:'#28243c',mint:'#a5dfd8',orange:'#ffbea0',blue:'#a8c9f5'},
  appearance:{ink:'#d1ddf7',muted:'#8fa7cf',dim:'#2e4569',surface:'#101d35',deep:'#0b1526',mint:'#9ae3cf',orange:'#ffc773',blue:'#a6caff'},
  data:{ink:'#dcf2fc',muted:'#afd9ec',dim:'#557c94',surface:'#34596d',deep:'#1b3943',mint:'#a9e9d3',orange:'#ffd1a4',blue:'#9ed1ff'}
};
const glyph=(name,x,y,size,color=c.ink)=>`<g transform="translate(${x} ${y}) scale(${size/256})" color="${color}" fill="${color}">${icons[name].replace(/<svg\b[^>]*>/,'').replace('</svg>','')}</g>`;
const line=(d,color=c.muted,width=4,extra='')=>`<path d="${d}" fill="none" stroke="${color}" stroke-width="${width}" stroke-linecap="round" stroke-linejoin="round" ${extra}/>`;
const rect=(x,y,w,h,r,fill)=>`<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${r}" fill="${fill}"/>`;
const text=(s,x,y,size=20,color=c.ink,weight=700)=>`<text x="${x}" y="${y}" fill="${color}" font-family="Manrope, ui-rounded, system-ui, sans-serif" font-size="${size}" font-weight="${weight}" text-anchor="middle">${s}</text>`;
const circle=(x,y,r,fill)=>`<circle cx="${x}" cy="${y}" r="${r}" fill="${fill}"/>`;
const house=(x,y,color=c.ink)=>`<g transform="translate(${x} ${y})">${line('M0 16 18 0 36 16',color,4)}<path d="M6 14V34H30V14M14 34V23H22V34" fill="none" stroke="${color}" stroke-width="4" stroke-linejoin="round"/></g>`;
const plane=`<path d="m159 19 8 1 4 48 67 39v10l-67-19-2 31 20 15v8l-30-9-30 9v-8l20-15-2-31-67 19v-10l67-39 4-45z" fill="${c.ink}"/>`;
const replayRoute='M45 86H112Q129 86 129 69V55Q129 43 146 43H224Q241 43 241 59V75';

const diagrams={
  park:()=>`${rect(18,18,284,248,24,c.deep)}${rect(34,34,252,184,18,c.surface)}
    ${line('M67 88V193H250V88',c.muted,5)}${line('M80 204H237',c.muted,5)}
    <g transform="translate(160 -14) scale(.78 1) translate(-160 0)"><g class="art-focus">
      ${rect(110,109,12,25,4,c.deep)}${rect(198,109,12,25,4,c.deep)}${rect(110,166,12,25,4,c.deep)}${rect(198,166,12,25,4,c.deep)}
      <path d="M140 88H180C193 88 201 101 201 116V176C201 191 192 202 180 202H140C128 202 119 191 119 176V116C119 101 127 88 140 88Z" fill="${c.ink}"/>
      <path d="M130 113 139 104H181L190 113 185 132H135Z" fill="${c.blue}"/>
      <path d="M135 174H185L189 188H131Z" fill="${c.deep}"/>
      <path d="M124 131 131 140V163L124 174ZM196 131 189 140V163L196 174Z" fill="${c.deep}"/>
      ${rect(109,134,11,10,4,c.ink)}${rect(200,134,11,10,4,c.ink)}${line('M142 97H178',c.muted,3)}
    </g></g>
    ${rect(40,45,61,40,12,c.mint)}${text('B2',70,73,24,c.deep,800)}${rect(199,45,71,40,12,'#354b40')}${text('A18',234,73,22)}
    ${circle(257,225,27,c.mint)}${glyph('map-pin',238,206,38,c.deep)}${glyph('camera',42,232,24,c.muted)}${glyph('clock',77,232,24,c.muted)}${line('M114 245H184',c.dim,5)}`,
  cameras:()=>`${rect(34,117,252,24,12,c.surface)}${line('M54 129H104M129 129H180M205 129H256',c.muted,3)}
    ${line('M93 112V50',c.muted,7)}<g class="art-focus">${rect(53,31,92,55,16,c.ink)}${circle(107,58,17,c.deep)}${circle(107,58,9,c.orange)}${rect(63,44,17,7,3,c.dim)}</g>
    ${line('M163 45Q178 58 163 72',c.orange,5)}${line('M183 31Q211 58 183 86',c.orange,5)}${glyph('car',218,77,52,c.ink)}${circle(261,38,8,c.orange)}`,
  prediction:motion=>`${line('M43 125H104Q127 125 127 101V83Q127 59 151 59H214',c.dim,8)}${line('M127 94Q127 31 181 31H229',c.dim,6)}${line('M43 125H106Q131 125 131 102V89Q131 65 155 65H227',c.mint,6,motion?'class="motion-route" pathLength="1"':'')}
    ${circle(44,125,13,c.mint)}${circle(44,125,5,c.deep)}${rect(222,12,52,38,12,c.surface)}${rect(239,20,19,6,2,c.muted)}${rect(236,28,25,13,3,c.muted)}
    <g${motion?'':' class="art-focus"'}>${circle(252,92,35,c.mint)}${house(234,73,c.deep)}</g>${line('M192 135H252',c.dim,5)}${circle(279,51,5,c.dim)}`,
  meters:()=>`${rect(44,25,67,83,17,c.ink)}${text('P',77,72,36,c.deep,800)}${rect(68,107,18,31,6,c.muted)}
    ${rect(142,34,60,94,12,c.surface)}${rect(212,34,60,94,12,c.surface)}${line('M151 46H193V114H151ZM221 46H263V114H221Z',c.muted,3)}
    <g class="art-focus">${circle(172,80,11,c.mint)}${glyph('check',161,69,22,c.deep)}</g>${glyph('car',224,62,36,c.muted)}${circle(292,49,6,c.mint)}${circle(292,70,6,c.dim)}${circle(292,91,6,c.dim)}`,
  drive:()=>`${line('M58 117A104 104 0 0 1 262 117',c.surface,14)}${line('M58 117A104 104 0 0 1 131 20',c.orange,14)}
    ${line('M73 107 86 100M90 57 100 68M159 28V42M227 57 217 68M246 108 233 102',c.muted,4)}
    <g class="art-focus">${text('0',160,108,74,c.ink,800)}</g>${text('km/h',160,140,15,c.muted,600)}`,
  replay:motion=>`${rect(21,18,278,89,18,c.deep)}${line('M38 68H89Q105 68 105 48T132 29M191 104V70Q191 52 220 52H283',c.surface,10)}
    ${line(replayRoute,c.blue,6)}${circle(45,86,9,c.blue)}${circle(241,75,9,c.ink)}
    ${motion?`<g class="motion-replay" style="offset-path:path('${replayRoute}')">${circle(45,86,12,c.ink)}${circle(45,86,5,c.blue)}</g>`:`<g class="art-focus">${circle(166,43,12,c.ink)}${circle(166,43,5,c.blue)}</g>`}
    ${circle(44,135,17,c.blue)}<path d="m40 127 12 8-12 8z" fill="${c.deep}"/>
    ${line('M79 135H280',c.dim,5)}${line('M79 135H173',c.blue,5)}${circle(173,135,8,c.ink)}`,
  airport:()=>`<g class="art-focus">${plane}</g>${rect(33,107,41,39,10,c.surface)}${rect(39,117,10,19,3,c.muted)}${rect(57,117,10,19,3,c.muted)}
    ${rect(246,101,43,45,10,c.surface)}${rect(253,111,10,23,3,c.muted)}${rect(270,111,10,23,3,c.muted)}${line('M104 157H215',c.dim,4)}`,
  community:()=>`<g transform="translate(0 -4)"><g class="art-focus"><path d="M35 30H184Q204 30 204 50V101Q204 121 184 121H99L70 141V121H55Q35 121 35 101z" fill="${c.surface}"/>${glyph('car',80,39,75,c.ink)}</g>
    <path d="M199 64H264Q282 64 282 82V113Q282 131 264 131H249V145L228 131H212Q194 131 194 113V82Q194 64 199 64" fill="${c.mint}"/>${glyph('check',213,71,49,c.deep)}${circle(270,28,7,c.mint)}</g>`,
  live:()=>`${rect(40,18,240,124,26,c.surface)}${rect(99,35,122,28,14,'#080c0a')}${glyph('car',116,42,15,c.mint)}${circle(205,49,3,c.mint)}
    <g class="art-focus">${rect(62,82,196,43,14,c.deep)}${glyph('car',75,92,24,c.mint)}${line('M112 104H148',c.muted,4)}${line('M171 109V102M182 113V96M193 109V99M204 112V94M215 108V101M226 112V98',c.mint,4)}</g>`,
  telemetry:()=>`<g class="art-focus">${circle(90,80,57,c.surface)}${circle(90,80,43,c.deep)}${line('M47 71H71L90 91 109 71H133M90 95V124',c.ink,10)}${circle(90,82,17,c.ink)}${circle(90,82,7,c.deep)}</g>
    ${line('M160 80H185M176 71 185 80 176 89',c.muted,4)}${rect(205,36,83,89,17,c.surface)}${line('M217 99V80M231 99V60M245 99V72M259 99V51M273 99V67',c.orange,5)}${rect(223,110,47,4,2,c.dim)}`,
  appearance:()=>`${rect(44,22,110,116,22,'#d5ded5')}${rect(166,22,110,116,22,c.surface)}
    ${circle(99,72,20,'#516753')}${line('M99 38V31M99 113V106M65 72H58M140 72H133M75 48 70 43M128 101 123 96M75 96 70 101M123 48 128 43','#516753',4)}
    <g class="art-focus"><path d="M226 49A28 28 0 1 0 244 94A27 27 0 0 1 226 49" fill="${c.ink}"/></g>${circle(83,123,5,c.mint)}${circle(99,123,5,c.orange)}${circle(115,123,5,c.blue)}${circle(243,48,4,c.muted)}`,
  data:motion=>`${rect(61,23,145,108,19,c.surface)}${rect(76,40,105,9,4,c.muted)}${rect(76,59,74,9,4,c.dim)}${rect(76,78,91,9,4,c.dim)}
    <g class="art-focus">${circle(224,98,42,c.deep)}${motion
      ?line('M247 98A23 23 0 1 1 224 75M215 67 224 75 215 83',c.mint,5)
      :line('M202 101A23 23 0 1 0 209 80',c.mint,5)+line('M207 67V83H222',c.mint,5)}</g>${glyph('shield-check',77,96,27,c.muted)}${rect(111,106,40,6,3,c.dim)}`
};

export const overviewArt = (id, {motion=false}={}) => {
  if(!diagrams[id])throw new Error(`Missing overview diagram: ${id}`);
  const palette=overviewPalettes[id];
  const replacements=Object.fromEntries(Object.entries(c).map(([key,value])=>[value,palette[key]]));
  replacements['#354b40']=palette.surface;
  replacements['#d5ded5']='#ffdb97';
  replacements['#516753']='#99612e';
  const art=diagrams[id](motion).replace(/#[a-f0-9]{6}/gi,color=>replacements[color.toLowerCase()]||color);
  return `<svg class="overview-art overview-art--${id}" viewBox="0 0 320 ${id==='park'?288:160}" aria-hidden="true" focusable="false">${art}</svg>`;
};

export const overviewCopy={
  park:['泊車記憶','位置、樓層、車位，一次記住。'],
  cameras:['快相提醒','測速、衝紅燈相機提示。'],
  prediction:['目的地預測','按到訪習慣，提示下一站。'],
  meters:['香港咪錶','附近空置泊位，一眼睇清。'],
  drive:['行車資訊','時速、G 值與駕駛動作。'],
  replay:['行程回看','路線同時間線，逐段重播。'],
  airport:['機場落客','航司對應嘅落客指引。'],
  community:['泊車互助','掃車牌，提醒其他車主。'],
  live:['即時動態','鎖定畫面與靈動島。'],
  telemetry:['遊戲遙測','連接 Windows 賽車。'],
  appearance:['日夜外觀','配色、音效與觸感。'],
  data:['資料管理','紀錄、備份同裝置診斷。']
};
