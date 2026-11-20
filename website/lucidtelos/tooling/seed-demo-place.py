"""Append one clearly labelled website demo place to the existing test simulator.
Run only after shutting down the simulator, so its preference daemon cannot overwrite
these files. Existing records are kept and both preference files are backed up to /tmp.
No app source, actual device, cloud account or user production data is touched.
"""
from pathlib import Path
from datetime import datetime, timedelta, timezone
import argparse, json, plistlib, shutil

parser=argparse.ArgumentParser()
parser.add_argument('app_container',type=Path)
parser.add_argument('group_container',type=Path)
args=parser.parse_args()
allowed='/CoreSimulator/Devices/8E46229D-0702-4B21-8DEE-9673DBE24928/data/Containers/'
for path in (args.app_container,args.group_container):
    if allowed not in str(path.resolve()):
        raise SystemExit('Refusing to write outside the designated existing Duo test simulator')
place=json.loads((Path(__file__).parent/'demo-place.json').read_text())
app_file=args.app_container/'Library/Preferences/com.gorilla.translation.plist'
group_file=args.group_container/'Library/Preferences/group.com.gorilla.translate.plist'
if not app_file.exists() or not group_file.exists():
    raise SystemExit('Expected existing installed test app preference stores')
backup=Path('/private/tmp')/('gorilla-demo-place-backup-'+datetime.now().strftime('%Y%m%d-%H%M%S'))
backup.mkdir()
for name,path in [('app.plist',app_file),('group.plist',group_file)]:
    shutil.copy2(path,backup/name)
app=plistlib.loads(app_file.read_bytes())
group=plistlib.loads(group_file.read_bytes())
now=datetime.now(timezone.utc).replace(tzinfo=None)
entry=now-timedelta(minutes=24)
reference=(entry-datetime(2001,1,1)).total_seconds()
lot_id=place['id'];point_id='D0040001-0000-4000-8000-000000000002'
coordinate={'latitude':place['latitude'],'longitude':place['longitude']}
rows=json.loads(group.get('parking_floor_store_v1',b'[]'))
if not any(row['id']==lot_id for row in rows):
    rows.append({'id':lot_id,'name':place['name'],'centerLatitude':place['latitude'],
        'centerLongitude':place['longitude'],'radiusMeters':70,'createdAt':reference,
        'updatedAt':reference,'locality':'九龍', 'points':[{'id':point_id,'address':place['name'],
        **coordinate,'createdAt':reference,'isAutomotive':True,'isManualEntry':True,'isDetachedFromGroup':False}]})
else:
    # Repeated runs keep one demo lot and do not duplicate the seeded record.
    existing=next(row for row in rows if row['id']==lot_id)
    reference=existing['points'][0]['createdAt']
    entry=datetime(2001,1,1)+timedelta(seconds=reference)
group['parking_floor_store_v1']=json.dumps(rows,ensure_ascii=False).encode()
for key in ('manualParkingStartedAt','parkingStartTime','parkingEntryTime','lastKnownArrivalDate'):
    group[key]=entry
group.update({'manualParkingPointRecorded':True,'parkingEntryLocation':place['name'],
    'hasDeparted':False,'manualDeparted':False,'timerRunning':True,'isNonAutomotiveArrival':False})
destinations=json.loads(app.get('saved_destinations',b'[]'))
if not any(row['id']==lot_id for row in destinations):
    destinations.append({'id':lot_id,'name':place['name'],**coordinate,'colorHex':'F59C43'})
app['saved_destinations']=json.dumps(destinations,ensure_ascii=False).encode()
app['selected_destination_id']=json.dumps(lot_id).encode()
app.update({'lastKnownLatitude':place['latitude'],'lastKnownLongitude':place['longitude'],
    'appearanceMode':1,'AppleLanguages':['zh-Hant'],'AppleLocale':'zh_HK'})
for path,data in [(app_file,app),(group_file,group)]:
    temp=path.with_suffix('.demo-tmp')
    temp.write_bytes(plistlib.dumps(data,fmt=plistlib.FMT_BINARY))
    temp.replace(path)
print('Demo place saved: 示範 · 圓方停車場; existing places and destinations retained.')
print('Backup directory:',backup)
