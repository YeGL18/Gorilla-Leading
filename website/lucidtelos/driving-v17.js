/* Deterministic, continuously sampled city-drive illustration, never real telemetry. */
(() => {
 const clamp=(v,a=0,b=1)=>Math.min(b,Math.max(a,v));
 // A seeded driver/controller: finite pedal changes, gear/coasting pauses,
 // traffic-speed targets and jerk-limited acceleration, rather than equal ramps.
 const createTrace=seed=>{
  let randomState=seed>>>0;const random=()=>{randomState+=0x6D2B79F5;let t=randomState;t=Math.imul(t^t>>>15,t|1);t^=t+Math.imul(t^t>>>7,t|61);return ((t^t>>>14)>>>0)/4294967296;};
  const plan=[[3,0],[3,12],[2.2,19],[1.3,16],[4,31],[1.3,26],[5.5,45],[2,38],[7,62],[9,56],[5,43],[5,28],[6,18],[3,8],[7,0],[5,0],[5,22],[2,17],[6,39],[3,31],[7,58],[8,61],[7,49],[8,64],[8,54],[7,38],[5,22],[7,0],[6,0],[7,30],[2,24],[8,50],[5,58],[7,41],[7,24],[8,0],[8,0]];
  let duration=0;const stages=plan.map(([seconds,target])=>{duration+=seconds*(target?(.83+random()*.34):1);return {end:duration,target:target?target+(random()-.5)*3:0,pedal:.82+random()*.36};});
  const rate=120,count=Math.ceil(duration*rate),samples=new Float32Array(count+1);let velocity=0,acceleration=0,index=0,shiftUntil=0,lastShift=0,previousGear=0;
  const wavePhase=random()*Math.PI*2;
  for(let i=0;i<=count;i++){
   const t=i/rate;while(index<stages.length-1&&t>stages[index].end)index++;
   const stage=stages[index],moving=stage.target>0;
   const target=moving?stage.target+2.3*Math.sin(t*.51+wavePhase)+.9*Math.sin(t*1.37+wavePhase*.7):0;
   const gear=Math.floor(velocity*3.6/17);
   if(gear>previousGear&&t-lastShift>1.2){shiftUntil=t+.5+random()*.35;lastShift=t;}
   previousGear=gear;
   const throttle=.76+.17*Math.sin(t*1.63+wavePhase)+.07*Math.sin(t*3.7+wavePhase*.3);
   let desired=clamp((target/3.6-velocity)/1.15,-2,1.7*stage.pedal*throttle);
   if(t<shiftUntil&&desired>0)desired=-.16;
   acceleration+=clamp(desired-acceleration,-2.7/rate,2.7/rate);
   velocity=Math.max(0,velocity+acceleration/rate);
   if(!moving&&velocity<.025){velocity=0;acceleration=0;}
   samples[i]=velocity*3.6;
  }
  // The final idle is longer than any stopping distance, so looping is seamless.
  return {samples,rate,duration:count/rate};
 };
 let referenceTrace;
 const speedAt=(seconds,trace=referenceTrace||(referenceTrace=createTrace(1731)))=>{
  const t=((seconds%trace.duration)+trace.duration)%trace.duration,x=t*trace.rate,i=Math.floor(x),p=x-i;
  return trace.samples[i]+(trace.samples[Math.min(i+1,trace.samples.length-1)]-trace.samples[i])*p;
 };
 // Same time-constant compensation at 60Hz and 120Hz, following NumberRoller.
 const compensate=(value,target,dt)=>value+(target-value)*(1-Math.exp(-Math.max(0,dt)/.14));
 const digitPosition=(speed,place)=>place===1?speed%10:Math.floor(speed/10)%10+clamp(speed%10-9);
 const clock=seconds=>{const s=Math.max(0,Math.floor(seconds));return `${Math.floor(s/3600)}:${String(Math.floor(s/60)%60).padStart(2,'0')}:${String(s%60).padStart(2,'0')}`;};
 window.GorillaDriveMath=Object.freeze({speedAt,createTrace,compensate,digitPosition,clock});
 const boot=()=>{
  const number=document.querySelector('.gauge-number'),timer=document.querySelector('[data-driving-timer]');if(!number||!timer)return;
  const reduce=matchMedia('(prefers-reduced-motion: reduce)');
  const digits=[...number.querySelectorAll('[data-place]')],dots=[...document.querySelectorAll('.dot-track i')];
  const trace=createTrace(Math.floor(Math.random()*4294967296)),phase=Math.random()*trace.duration,initial=8*60+Math.floor(Math.random()*(105*60-8*60));
  const started=performance.now();let elapsed=0,speed=speedAt(phase,trace),frame=0,last=null,timerTick=0,onscreen=true,lastLabel=-1;
  const render=()=>{
   const integer=Math.round(speed);
   for(const digit of digits){
    const place=Number(digit.dataset.place),value=Math.floor(integer/place)%10;
    const glyph=digit.querySelector('.digit-current');
    if(digit.dataset.value!==String(value)){
     const previous=Number(digit.dataset.value??value),direction=value===0&&previous===9?1:value===9&&previous===0?-1:Math.sign(value-previous);
     glyph.getAnimations().forEach(a=>a.cancel());glyph.textContent=String(value);
     if(!reduce.matches&&digit.dataset.value!==undefined)glyph.animate([{transform:`translateY(${direction*14}%)`,opacity:.35},{transform:'translateY(0)',opacity:1}],{duration:110,easing:'cubic-bezier(.2,.8,.2,1)'});
     digit.dataset.value=String(value);
    }
    if(place===10){const reveal=clamp((speed-8.5)/1.5);digit.style.width=`${reveal*.66}em`;digit.style.opacity=String(reveal);}
   }
   number.dataset.speed=speed.toFixed(3);
   dots.forEach((dot,i)=>{const activity=clamp(speed/70*dots.length-i+.8);dot.style.opacity=String(.16+.82*activity);dot.style.transform=`scaleY(${.7+.3*activity})`;});
   const label=Math.round(speed);if(label!==lastLabel){number.setAttribute('aria-label',`${label} km/h`);lastLabel=label;}
  };
  const updateTimer=()=>{timer.textContent=clock(initial+(performance.now()-started)/1000);};
  const tick=now=>{
   frame=0;if(document.hidden||reduce.matches||!onscreen){last=null;return;}
   const dt=last===null?0:Math.min(.1,(now-last)/1000);last=now;elapsed+=dt;
   speed=compensate(speed,speedAt(phase+elapsed,trace),dt);render();
   frame=requestAnimationFrame(tick);
  };
  const sync=()=>{
   cancelAnimationFrame(frame);clearInterval(timerTick);last=null;
   if(document.hidden)return;
   updateTimer();if(onscreen)timerTick=setInterval(updateTimer,1000);
   if(!reduce.matches&&onscreen)frame=requestAnimationFrame(tick);
  };
  render();updateTimer();sync();
  document.addEventListener('visibilitychange',sync);reduce.addEventListener('change',sync);
  if(typeof IntersectionObserver==='function')new IntersectionObserver(entries=>{onscreen=entries[0].isIntersecting;sync();},{rootMargin:'80px'}).observe(number);
 };
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',boot,{once:true});else boot();
})();
