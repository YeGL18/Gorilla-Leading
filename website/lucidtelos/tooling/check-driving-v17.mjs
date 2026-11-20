import {readFile} from 'node:fs/promises';
import vm from 'node:vm';
import assert from 'node:assert/strict';
const source=await readFile(new URL('../driving-v17.js',import.meta.url),'utf8');
const sandbox={window:{},document:{readyState:'loading',addEventListener(){}}};
vm.runInNewContext(source,sandbox);
const {speedAt,createTrace,compensate,clock}=sandbox.window.GorillaDriveMath;
const tracePeaks=[];
for(const seed of [0,1,1731,9999,4294967295]){
 const trace=createTrace(seed);let peak=0,stops=0,maxAcceleration=0,ramp=[];
 for(let t=0;t<trace.duration;t+=.01){
  const speed=speedAt(t,trace),next=speedAt(t+.01,trace),a=(next-speed)/.01/3.6;
  assert.ok(speed>=0&&speed<70);peak=Math.max(peak,speed);if(speed<.001)stops++;
  if(speed>.2)maxAcceleration=Math.max(maxAcceleration,Math.abs(a));
  if(t>4&&t<12)ramp.push(a);
 }
 assert.ok(peak>58,'reaches normal road speed');assert.ok(stops>1500,'stops at traffic lights');
 assert.ok(maxAcceleration<2.1,`plausible driving: ${maxAcceleration} m/s²`);
 assert.ok(Math.max(...ramp)-Math.min(...ramp)>.5,'throttle/gear changes interrupt an even ramp');
 assert.equal(speedAt(1,trace),0);assert.equal(speedAt(trace.duration-.05,trace),0);
 for(const t of [0,10,47,99,159.9])assert.ok(Math.abs(speedAt(t,trace)-speedAt(t+trace.duration,trace))<1e-8);
 tracePeaks.push(peak.toFixed(2));
}
assert.ok(new Set(tracePeaks).size>3,'reload seeds give different drives');
assert.equal(clock(3723),'1:02:03');
for(const hz of [30,60,120]){let v=0;for(let i=0;i<hz;i++)v=compensate(v,60,1/hz);assert.ok(Math.abs(v-60*(1-Math.exp(-1/.14)))<1e-8);}
console.log(`PASS city-drive: five seeded drives, traffic stops, changing throttle and gear pauses, plausible acceleration, seamless looping, 30/60/120Hz compensation and timer formatting. Peaks: ${tracePeaks.join(', ')} km/h.`);
