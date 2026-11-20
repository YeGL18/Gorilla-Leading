const stroke=(d,color,width=4)=>`<path d="${d}" fill="none" stroke="${color}" stroke-width="${width}" stroke-linecap="round" stroke-linejoin="round"/>`;
const label=(s,x,y,size=18,color='#c7d5cb',weight=600,anchor='middle')=>`<text x="${x}" y="${y}" font-family="Manrope,ui-rounded,system-ui,sans-serif" text-anchor="${anchor}" font-size="${size}" font-weight="${weight}" fill="${color}">${s}</text>`;

export const detailArt = mode => {
  let art;
  if(mode==='drive')art=`
    <rect width="600" height="400" rx="28" fill="#17251e"/>
    ${stroke('M55 251A156 156 0 0 1 360 251','#425647',18)}
    <path data-speed-arc="" d="M55 251A156 156 0 0 1 360 251" pathLength="1" fill="none" stroke="#ffb47f" stroke-width="18" stroke-linecap="round" stroke-dasharray="1" stroke-dashoffset="1"/>
    ${stroke('M75 228 92 220M104 141 117 153M207 77V96M306 141 292 154M341 228 323 220','#acbcad',5)}
    ${label('時速',208,147,18,'#c7d5cb',500)}<text data-speed-value="" x="208" y="239" text-anchor="middle" font-size="104" font-weight="800" fill="#ffe5b5">0</text>${label('km/h',208,276,21,'#c7d5cb',600)}
    <circle cx="466" cy="169" r="72" fill="#263a2f"/>
    ${stroke('M466 113V225M410 169H522','#637f6b',3)}
    <circle cx="466" cy="169" r="34" fill="none" stroke="#637f6b" stroke-width="3"/>
    <circle data-g-dot="" cx="466" cy="169" r="10" fill="#ffbb8f"/>
    ${label('G 值',466,271,18,'#c7d5cb',500)}
    <g fill="#263a2f"><rect x="42" y="319" width="158" height="50" rx="16"/><rect x="221" y="319" width="158" height="50" rx="16"/><rect x="400" y="319" width="158" height="50" rx="16"/></g>
    ${stroke('M62 352 73 336 84 352','#ffbb8f',4)}${label('加速',128,352,17)}
    ${stroke('M244 338 254 352 264 338','#e8d39f',4)}${label('剎車',307,352,17)}
    ${stroke('M422 353V339H440M433 332 441 339 433 346','#a7d8c1',4)}${label('轉彎',486,352,17)}`;
  else if(mode==='replay')art=`
    <rect width="600" height="400" rx="28" fill="#142933"/>
    <g fill="#233f4c"><rect x="30" y="27" width="125" height="70" rx="16"/><rect x="183" y="27" width="156" height="70" rx="16"/><rect x="367" y="27" width="203" height="70" rx="16"/><rect x="30" y="127" width="125" height="124" rx="16"/><rect x="183" y="127" width="156" height="124" rx="16"/><rect x="367" y="127" width="203" height="124" rx="16"/></g>
    <path data-replay-route="" d="M60 220H135Q166 220 166 189V134Q166 110 197 110H421Q452 110 452 140V191" pathLength="1" fill="none" stroke="#8bc7ff" stroke-width="8" stroke-linecap="round"/>
    <circle cx="60" cy="220" r="14" fill="#a7e8d3"/><circle cx="452" cy="191" r="14" fill="#e0eeff"/>
    <g data-route-marker="" transform="translate(279 110)"><circle r="17" fill="#e0eeff"/><circle r="7" fill="#4b98d3"/></g>
    <circle cx="166" cy="167" r="8" fill="#ffc69a"/><circle cx="389" cy="110" r="8" fill="#ffc69a"/>
    <rect x="30" y="280" width="540" height="86" rx="22" fill="#0e1f28"/>
    <circle cx="71" cy="323" r="22" fill="#8bc7ff"/><path d="m65 312 17 11-17 11Z" fill="#142933"/>
    ${stroke('M121 323H531','#44677c',6)}<path data-replay-progress="" d="M121 323H531" pathLength="1" fill="none" stroke="#8bc7ff" stroke-width="6" stroke-linecap="round" stroke-dasharray="1" stroke-dashoffset=".53"/>
    ${stroke('M165 313V333M223 313V333M374 313V333M433 313V333M491 313V333','#69869a',3)}
    <circle data-replay-cursor="" cx="314" cy="323" r="10" fill="#e0eeff"/>`;
  else throw new Error(`Unknown detail illustration: ${mode}`);
  return `<svg class="detail-art" viewBox="0 0 600 400" width="600" height="400" aria-hidden="true" focusable="false">${art}</svg>`;
};
