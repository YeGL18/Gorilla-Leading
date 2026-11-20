"""Draw UI at measured source coordinates, without perspective or AI-generated type.
Portrait reference canvas: 1206 x 2622. Driving reference: 2853 x 2007.
The public Elements map is a fresh MapKit rendering, not a user's app screenshot.
"""
from pathlib import Path
from html import escape
import base64,json,shutil
from datetime import datetime, timedelta
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'assets/illustrations-v5';OUT.mkdir(exist_ok=True)
map_path=Path('/private/tmp/gorilla-elements-map.png')
if not map_path.exists():raise SystemExit('Render MapReference.swift first')
shutil.copy2(map_path,OUT/'elements-map-reference.png')
MAP='data:image/png;base64,'+base64.b64encode(map_path.read_bytes()).decode()
parking_map=Path('/private/tmp/gorilla-elements-parking-map.png')
shutil.copy2(parking_map,OUT/'elements-parking-map-reference.png')
PARKING_MAP='data:image/png;base64,'+base64.b64encode(parking_map.read_bytes()).decode()
PARKING_POINT=json.loads(parking_map.with_suffix('.png.json').read_text())
SESSION=json.loads((ROOT/'tooling/demo-session.json').read_text())
ENTRY=SESSION['entryDate']+' '+SESSION['entryTime']
CLOCK=(datetime.fromisoformat(SESSION['entryISO'])+timedelta(minutes=24)).strftime('%H:%M')
WHITE='#fff';GRAY='#8b8d90';INK='#080a0a';BLUE='#19475f'
DEFS='''<defs>
<linearGradient id="statusFade" x2="0" y2="1"><stop stop-color="#454b43" stop-opacity=".65"/><stop offset="1" stop-color="#454b43" stop-opacity="0"/></linearGradient>
<linearGradient id="glass" x2=".9" y2="1"><stop stop-color="#a3a59e" stop-opacity=".93"/><stop offset="1" stop-color="#777d70" stop-opacity=".87"/></linearGradient>
<linearGradient id="photo" x2="1" y2="1"><stop stop-color="#b6b5b7"/><stop offset=".55" stop-color="#cdcdca"/><stop offset="1" stop-color="#a1a7ac"/></linearGradient>
<linearGradient id="cameraFill" x2="0" y2="1"><stop stop-color="#f5cc88"/><stop offset="1" stop-color="#ee927c"/></linearGradient>
<linearGradient id="spot" x2="1" y2=".5"><stop stop-color="#39779c"/><stop offset="1" stop-color="#99a735"/></linearGradient>
<linearGradient id="cyanFill" x2="0" y2="1"><stop stop-color="#00bfdf" stop-opacity=".40"/><stop offset="1" stop-color="#00bfdf" stop-opacity=".03"/></linearGradient>
<linearGradient id="instrument" x2="1" y2="1"><stop stop-color="#d5ecf4"/><stop offset=".4" stop-color="#89cddc"/><stop offset=".8" stop-color="#9fc9b4"/><stop offset="1" stop-color="#dedfba"/></linearGradient>
<linearGradient id="mint" x2="1" y2="1"><stop stop-color="#d7f9b9"/><stop offset="1" stop-color="#ccebb8"/></linearGradient>
<filter id="shadow" x="-25%" y="-25%" width="150%" height="160%"><feDropShadow dx="0" dy="12" stdDeviation="16" flood-color="#15241d" flood-opacity=".13"/></filter>
<symbol id="search" viewBox="0 0 100 100"><circle cx="41" cy="40" r="23" fill="none" stroke="currentColor" stroke-width="12"/><path d="M58 58L84 84" fill="none" stroke="currentColor" stroke-width="13" stroke-linecap="round"/></symbol>
<symbol id="nav" viewBox="0 0 100 100"><path d="M13 41L86 14L59 87L44 57Z" fill="currentColor" stroke="currentColor" stroke-width="5" stroke-linejoin="round"/></symbol>
<symbol id="map" viewBox="0 0 100 100"><path d="M13 23L37 12L63 25L87 13V77L63 89L37 76L13 88Z M37 13V76 M63 25V88" fill="none" stroke="currentColor" stroke-width="9" stroke-linejoin="round"/></symbol>
<symbol id="focus" viewBox="0 0 100 100"><path d="M17 35V19H34 M65 19H82V35 M82 65V82H65 M34 82H17V65" fill="none" stroke="currentColor" stroke-width="10" stroke-linecap="round" stroke-linejoin="round"/></symbol>
<symbol id="home" viewBox="0 0 100 100"><path d="M10 45L50 10L90 45 M22 38V87H78V38 M42 86V58H59V86" fill="none" stroke="currentColor" stroke-width="10" stroke-linejoin="round" stroke-linecap="round"/></symbol>
<symbol id="gear" viewBox="0 0 100 100"><path d="M40 5H60L64 20L77 17L87 32L77 44L96 46V63L80 67L83 80L68 91L56 79L47 96L31 89L32 73L17 76L8 61L20 50L5 40L13 24L29 27L28 12Z" fill="currentColor"/><circle cx="50" cy="50" r="16" fill="#93968a"/></symbol>
<symbol id="speed" viewBox="0 0 100 100"><circle cx="50" cy="50" r="36" fill="none" stroke="currentColor" stroke-width="7"/><path d="M50 18V25 M23 36L29 40 M75 36L69 40 M17 59L25 57 M83 59L75 57 M50 50L69 30" stroke="currentColor" stroke-width="7" stroke-linecap="round"/><circle cx="50" cy="50" r="7" fill="currentColor"/></symbol>
<symbol id="clock" viewBox="0 0 100 100"><path d="M18 25A36 36 0 1 1 15 66 M18 10V31H39 M50 27V52L66 64" fill="none" stroke="currentColor" stroke-width="8" stroke-linejoin="round" stroke-linecap="round"/></symbol>
<symbol id="car" viewBox="0 0 100 100"><path d="M17 48L27 23H74L84 48V78H16Z M18 49H83 M28 61H32 M68 61H72 M24 78V88 M76 78V88" fill="none" stroke="currentColor" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/></symbol>
<symbol id="camera" viewBox="0 0 100 100"><path d="M9 27H27L35 15H64L73 27H91V86H9Z" fill="currentColor"/><circle cx="50" cy="55" r="23" fill="#e3ad86"/><circle cx="50" cy="55" r="16" fill="currentColor"/><circle cx="79" cy="36" r="5" fill="#e3ad86"/></symbol>
<symbol id="share" viewBox="0 0 100 100"><path d="M50 57V9 M34 26L50 9L67 26 M31 42H20V88H80V42H68" fill="none" stroke="currentColor" stroke-width="8" stroke-linejoin="round" stroke-linecap="round"/></symbol>
<symbol id="back" viewBox="0 0 100 100"><path d="M65 15L30 50L65 85" fill="none" stroke="currentColor" stroke-width="12" stroke-linecap="round" stroke-linejoin="round"/></symbol>
<symbol id="next" viewBox="0 0 100 100"><path d="M35 15L70 50L35 85" fill="none" stroke="currentColor" stroke-width="12" stroke-linecap="round" stroke-linejoin="round"/></symbol>
<symbol id="play" viewBox="0 0 100 100"><path d="M30 15L84 50L30 85Z" fill="currentColor" stroke="currentColor" stroke-width="5" stroke-linejoin="round"/></symbol>
<symbol id="target" viewBox="0 0 100 100"><circle cx="50" cy="50" r="29" fill="none" stroke="currentColor" stroke-width="7"/><path d="M50 4V32 M50 68V96 M4 50H32 M68 50H96" stroke="currentColor" stroke-width="7" stroke-linecap="round"/></symbol>
<symbol id="expand" viewBox="0 0 100 100"><path d="M12 40V12H40 M60 88H88V60 M15 15L44 44 M86 86L57 57" fill="none" stroke="currentColor" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/></symbol>
<symbol id="mountain" viewBox="0 0 100 100"><path d="M4 80L37 26L59 59L73 39L96 80Z M27 43L39 51L48 45" fill="none" stroke="currentColor" stroke-width="6" stroke-linejoin="round"/></symbol>
<symbol id="route" viewBox="0 0 100 100"><circle cx="20" cy="20" r="10" fill="none" stroke="currentColor" stroke-width="7"/><circle cx="80" cy="80" r="10" fill="none" stroke="currentColor" stroke-width="7"/><path d="M30 20H70C96 20 96 49 70 49H30C4 49 4 80 30 80H70" fill="none" stroke="currentColor" stroke-width="7"/></symbol>
<symbol id="sparkle" viewBox="0 0 100 100"><path d="M42 9L51 34L77 43L51 53L42 79L32 53L8 43L32 34Z M79 8L84 20L96 25L84 30L79 42L74 30L62 25L74 20Z" fill="currentColor"/></symbol>
</defs>'''
def rect(x,y,w,h,rx,fill,stroke=None,sw=2):return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}" fill="{fill}"'+(f' stroke="{stroke}" stroke-width="{sw}"' if stroke else '')+'/>'
def text(x,y,value,size=48,fill=WHITE,weight=650,anchor='start'):
    return f'<text x="{x}" y="{y}" font-size="{size}" fill="{fill}" font-weight="{weight}" text-anchor="{anchor}">{escape(str(value))}</text>'
def icon(name,x,y,size=80,color=WHITE):return f'<use href="#{name}" x="{x}" y="{y}" width="{size}" height="{size}" color="{color}"/>'
def circle(x,y,r,fill,stroke=None,sw=2):return f'<circle cx="{x}" cy="{y}" r="{r}" fill="{fill}"'+(f' stroke="{stroke}" stroke-width="{sw}"' if stroke else '')+'/>'
def glass_circle(x,y,r,name,color=WHITE,size=None):
    z=size or r*.95
    return circle(x,y,r,'url(#glass)','#d9dfd18a')+icon(name,x-z/2,y-z/2,z,color)
def map_bg(parking=False):return f'<image href="{PARKING_MAP if parking else MAP}" x="0" y="0" width="1206" height="2622"/>'
def status(island=False):
    s=rect(0,0,1206,188,0,'url(#statusFade)')+text(115,116,CLOCK,54,WHITE,750)
    s+='<path d="M949 84 Q976 61 1004 84 M958 98Q977 82 996 98 M969 112Q978 104 985 112" fill="none" stroke="white" stroke-width="8" stroke-linecap="round"/>'
    s+=rect(1024,78,81,41,12,'#ffffffb0')+text(1064,109,'62',35,'#51574d',750,'middle')+rect(1109,91,6,17,2,'#ffffffb0')
    if island:s+=rect(415,42,376,111,58,'#000')+circle(666,98,10,'#31c95f')
    return s

def pin(x,y):
    return f'<path d="M{x} {y}C{x-68} {y-70} {x-68} {y-94} {x-68} {y-118}A68 68 0 1 1 {x+68} {y-118}C{x+68} {y-94} {x+68} {y-70} {x} {y}Z" fill="#ff8a21" stroke="white" stroke-width="6"/>'+text(x,y-99,'P',68,WHITE,750,'middle')

def tabs():
    s=rect(191,2374,824,184,92,'url(#glass)','#d4d6c170')+rect(465,2387,280,162,81,'#686d62a0')
    for name,x,label in [('speed',346,'時速'),('home',603,'首頁'),('gear',861,'設定')]:
        s+=icon(name,x-43,2408,86)+text(x,2515,label,35,WHITE,700,'middle')
    return s

def header(parking=False):
    s=status(parking)+text(55,343,'🦍',100,WHITE,600)+text(174,345,'Gorilla',104,'#ffffffb0',750)
    s+=glass_circle(745,310,67,'clock','#f0f1df',65)+rect(839,247,320,125,63,'#77896685','#6d7e5d88')
    s+=icon('map',883,280,50,'#e4efce')+text(959,325,'地圖詳情',42,'#e4efce',650)
    return s

def home():
    s=map_bg()+header()+pin(603,1311)+text(603,1390,'圓方停車場 · 示範',46,'#687278',750,'middle')
    s+=glass_circle(133,1030,85,'focus',size=72)+glass_circle(133,1243,85,'nav',size=84)+glass_circle(133,1448,85,'search',size=82)+glass_circle(133,1655,85,'map',size=83)
    s+=glass_circle(1093,699,67,'target','#f6f5e9',65)+text(1093,716,'北',41,WHITE,700,'middle')
    s+=rect(48,1768,1110,543,105,'url(#glass)','#c0c2af60')
    s+=text(108,1887,'離目的地距離：',43,'#ececde',700)+text(445,1887,'0.0 km',65,WHITE,750)
    s+=text(108,2011,'已泊車：',54,'#eeeede',650)+text(322,2011,'0:24:00',67,WHITE,750)
    s+=rect(720,1828,379,165,84,'#acb92a','#d8df5e88')+icon('car',752,1875,72,'#101501')+text(846,1932,'泊車記憶',62,'#111500',750)
    s+=rect(720,2014,379,165,84,'#ab8b7880','#dfc5b880')+icon('map',752,2059,69,'#e8d3c5')+text(846,2119,'最優路線',60,'#e8d3c5',700)
    s+=text(108,2266,'0 km/h',55,'#e5e7d8',650)+text(601,2266,'圓方停車場',48,WHITE,750,'middle')+text(1100,2266,'—',52,'#dee3d2',650,'end')+tabs()
    return s

def parking():
    s=map_bg(True)+header(True)+pin(PARKING_POINT['x'],PARKING_POINT['y'])+text(PARKING_POINT['x'],PARKING_POINT['y']+64,'圓方停車場 · 示範',44,'#687278',750,'middle')
    s+=glass_circle(148,94,102,'clock',size=95)+glass_circle(148,310,102,'nav',size=101)+glass_circle(148,510,102,'search',size=100)+glass_circle(148,711,102,'map',size=102)
    s+=glass_circle(1093,699,67,'target',size=60)
    s+=rect(48,831,1110,1480,104,'url(#glass)','#d4d6c25c')
    s+=circle(156,944,49,'#ededec')+icon('back',123,911,66,'#929591')+text(239,976,'泊車記憶',70,WHITE,750)+glass_circle(1042,947,67,'share',size=74)
    s+=text(96,1097,'入場時間',48,'#d0d2cb',650)+text(96,1171,ENTRY,58,WHITE,750)
    s+=rect(880,1071,97,98,29,'#9da18f9a','#ced4bc80')+text(929,1144,'−',88,WHITE,750,'middle')
    s+=rect(1010,1071,97,98,29,'#94a56588','#d0d8b280')+text(1059,1142,'+',90,WHITE,750,'middle')
    s+=rect(96,1228,1010,712,136,'url(#photo)','#d8dadd',11)+rect(880,1336,195,490,91,'#e5e5e9a0','#f1f1f3',6)+rect(893,1346,169,468,82,'url(#cameraFill)')+icon('camera',919,1546,120)
    s+=glass_circle(173,1857,45,'sparkle',size=64)
    s+=rect(96,1991,484,262,92,'#db1718','#f5b8ad',10)+text(338,2155,'離場',70,WHITE,750,'middle')
    s+=rect(621,1991,484,262,92,'url(#spot)','#d0dfdb',10)+text(1064,2056,'車位資訊',57,WHITE,750,'end')
    for y,v in [(2127,'車位 —'),(2174,'區域 —'),(2221,'樓層 —')]:s+=text(681,y,v,37,WHITE,650)
    s+=tabs()
    return s

def control_row():
    s='<g filter="url(#shadow)">'+circle(144,2470,70,'#fcfcfc','#c9cbcc')+icon('play',103,2427,82,INK)
    s+=rect(236,2388,572,164,82,'#f5f5f5','#c9cbcc',3)+text(385,2437,'00:00',44,INK,750)+text(721,2437,'8×',44,BLUE,750,'middle')
    for i in range(25):
        x=291+i*18;h=55 if i%5==0 else 22+i%3*6
        s+=f'<path d="M{x} {2480-h/2}v{h}" stroke="{INK if i==0 else "#d1d1d3"}" stroke-width="6" stroke-linecap="round"/>'
    s+=circle(900,2470,70,'#fcfcfc','#c9cbcc')+icon('back',863,2433,74,'#8b8b8b')+circle(1063,2470,70,'#fcfcfc','#c9cbcc')+icon('next',1026,2433,74,INK)+'</g>'
    return s

def replay():
    s=map_bg()+status()+rect(0,216,1206,2700,106,'#fff')+rect(513,234,180,12,6,'#c7c7c7')
    s+=text(60,351,'圓方停車場',56,INK,750)+text(60,416,'示範行程 → 圓方停車場',48,GRAY,650)+text(60,496,'2026年11月4日',65,INK,750)+text(60,568,'18:39 – 18:40',47,GRAY,650)
    for name,x in [('expand',924),('target',1080)]:s+=circle(x,366,68,'#fbfbfb','#e0e1e2')+icon(name,x-41,325,82,INK)
    s+=rect(60,644,1086,317,61,'#e9e9e9')+text(102,735,'選定時刻',53,INK,750)+text(1104,730,'下午 6:39:17',39,INK,650,'end')
    s+=icon('speed',103,788,42,GRAY)+text(169,817,'時速',39,GRAY,650)+icon('mountain',939,784,62,GRAY)+text(1102,817,'海拔',39,GRAY,650,'end')
    s+=text(102,905,'0 km/h',67,INK,750)+text(1104,905,'53 m',67,INK,750,'end')
    s+=rect(60,1028,1086,540,61,'#e9e9e9')
    for name,x,label,y in [('route',103,'距離',1104),('speed',616,'平均速度',1104),('clock',616,'行程時長',1293)]:s+=icon(name,x,y-35,42,GRAY)+text(x+66,y,label,40,GRAY,650)
    s+=text(102,1195,'0.52 km',67,INK,750)+text(616,1195,'9 km/h',67,INK,750)
    s+=text(102,1293,'↗ 最高速度',40,'#b16b00',650)+text(102,1380,'32 km/h',67,'#b16b00',750)+text(616,1380,'01:15',67,INK,750)
    s+=text(603,1496,'⌄ 展開全部數據',38,BLUE,750,'middle')
    s+=rect(60,1636,1086,810,61,'#e9e9e9')+text(102,1730,'海拔變化',53,INK,750)+text(1105,1724,'GPS · m',39,GRAY,650,'end')
    for y,label in [(1769,'100'),(1996,'50'),(2226,'0')]:
        s+=f'<path d="M103 {y}H1028" stroke="#dcdcdc" stroke-width="2"/>'+text(1104,y+12,label,37,GRAY,450,'end')
    d1='M103 1982C152 1976 182 1998 238 1988S345 1980 396 1987S490 2007 548 2014'
    d2='M608 2111L630 2116';d3='M683 2051C740 2044 772 2065 831 2061S939 2055 1015 2052'
    for d,start,end in [(d1,103,548),(d2,608,630),(d3,683,1015)]:
        s+=f'<path d="{d}L{end} 2226H{start}Z" fill="url(#cyanFill)"/><path d="{d}" fill="none" stroke="#08b8d7" stroke-width="10" stroke-linecap="round"/>'
    s+=text(528,2268,'00:29',38,'#b6b6b6',500,'middle')+text(898,2268,'00:59',38,'#b6b6b6',500,'middle')
    for y,v in [(2344,'海拔為經平滑的 GPS 估算值（米），並非停車樓層氣壓計高度；'),(2395,'準確度不足或缺失時不顯示。')]:s+=text(102,y,v,34,GRAY,650)
    s+=rect(60,2518,1086,350,61,'#e9e9e9')+text(102,2605,'時間線',53,INK,750)+control_row()
    return s

def drive():
    s=rect(0,0,2853,2007,0,'url(#instrument)')
    s+=rect(47,24,710,228,74,'#e5f6fa68','#f0ffffa0',3)
    labels=['距離','平均速度','最高速度','行程時長','開車時間','記錄時間','峰值 G','最高海拔','駕駛事件','最低海拔']
    vals=['0.00 km','0 km/h','0 km/h','00:00','00:00','00:00','0.00 G','0 m','0','0 m']
    for i,(l,v) in enumerate(zip(labels,vals)):
        x=145+i%5*139;y=80+i//5*101
        s+=text(x,y,l,29,'#40595d',650,'middle')+text(x,y+44,v,34,'#ffe432' if i in (2,6) else INK,750,'middle')
    s+=rect(47,273,710,408,78,'#d7f2f54f','#eafcfc90',3)+text(72,322,'即時速度',36,INK,750)+text(402,508,'等候開車',38,'#497279',650,'middle')
    s+=rect(787,24,1028,534,78,'#d7f2f54f','#eafcfc90',3)+text(816,84,'目前動作',44,INK,750)+text(936,277,'無目前動作',45,INK,750)+text(936,325,'持續時間 —',39,'#53878e',650)
    s+=text(820,513,'當前受力 — G',40,'#53878e',650)+text(1756,513,'峰值 — G',40,'#53878e',650,'end')
    s+=rect(1841,24,710,685,78,'#d7f2f54f','#eafcfc90',3)+text(1869,83,'G 值',44,INK,750)+text(2501,83,'— G',40,'#ffe432',650,'end')
    s+=circle(2196,400,215,'none','#6ea1ad65',3)+circle(2196,400,108,'none','#6ea1ad65',3)+f'<path d="M1970 400H2422M2196 184V616" stroke="#6ea1ad65" stroke-width="3"/>'
    for x,y in [(2196,162),(1952,415),(2447,415),(2196,681)]:s+=text(x,y,'—',45,INK,650,'middle')
    s+=rect(1841,730,710,560,78,'#d7f2f54f','#eafcfc90',3)+text(1870,783,'海拔變化',36,INK,750)+text(2196,982,'等候開車',38,'#497279',650,'middle')
    s+=text(1300,1010,'0',290,'#315b5a',750,'middle')+text(1300,1185,'km/h',67,'#315b5a',750,'middle')
    s+=glass_circle(150,1898,104,'map',INK,90)+glass_circle(383,1898,104,'focus','#26a849',90)
    s+=text(789,1888,'等候開車',36,INK,650)+text(1710,1888,'海拔 0 m',36,INK,650)
    s+=rect(2636,1310,143,640,72,'#d4e9d275','#edf6ea6e')
    for name,y in [('speed',1340),('home',1500),('gear',1675)]:s+=icon(name,2670,y,76,INK)
    return s

BOXES={
 'home':{'canvas':[1206,2622],'summary':[48,1768,1110,543],'tabs':[191,2374,824,184]},
 'parking':{'canvas':[1206,2622],'panel':[48,831,1110,1480],'photo':[96,1228,1010,712],'camera':[880,1336,195,490],'leave':[96,1991,484,262],'spot':[621,1991,484,262]},
 'replay':{'canvas':[1206,2622],'sheet':[0,216,1206,2700],'selected':[60,644,1086,317],'metrics':[60,1028,1086,540],'altitude':[60,1636,1086,810],'timeline':[236,2388,572,164]},
 'drive':{'canvas':[2853,2007],'summary':[47,24,710,228],'action':[787,24,1028,534],'gforce':[1841,24,710,685]}
}
for name,fn in [('home',home),('parking',parking),('replay',replay),('drive',drive)]:
    w,h=BOXES[name]['canvas']
    svg=f'<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="{w}" height="{h}" viewBox="0 0 {w} {h}" style="font-family:PingFang TC,Helvetica Neue,sans-serif">{DEFS}<clipPath id="screen"><rect width="{w}" height="{h}" rx="0"/></clipPath><g clip-path="url(#screen)">{fn()}</g></svg>'
    (OUT/f'product-{name}-v5.svg').write_text(svg)
(OUT/'geometry.json').write_text(json.dumps({'description':'Measured screenshot canvas and component frames, in source pixels; no perspective or reflow. Location and session values are new test demonstration data.','frames':BOXES},ensure_ascii=False,indent=2))
print('Saved four SVG redraws using reference pixel coordinates.')
