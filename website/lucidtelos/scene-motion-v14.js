/* Short explanatory motions; no autoplay loop in the feature diagrams. */
window.createGorillaSceneMotion = (g, reduced) => {
  let context, timeline, restore=()=>{};
  const stop=()=>{timeline?.kill();context?.revert();restore();context=timeline=null;restore=()=>{};};
  const activate=(panel,animate)=>{
    stop();
    if(!g||!animate||reduced.matches||document.hidden)return;
    context=g.context(()=>{
      timeline=g.timeline();
      if(panel.id==='scene-drive'){
        const number=panel.querySelector('[data-speed-value]');
        const arc=panel.querySelector('[data-speed-arc]');
        const dot=panel.querySelector('[data-g-dot]');
        const speed={value:0};
        restore=()=>{number.textContent='0';};
        const update=()=>{number.textContent=String(Math.round(speed.value));};
        timeline.to(speed,{value:64,duration:1.7,ease:'power2.inOut',onUpdate:update},0)
          .to(arc,{attr:{'stroke-dashoffset':.28},duration:1.7,ease:'power2.inOut'},0)
          .to(dot,{attr:{cx:484,cy:157},duration:1.7,ease:'power2.inOut'},0)
          .to(speed,{value:0,duration:1.9,ease:'power2.inOut',onUpdate:update},1.7)
          .to(arc,{attr:{'stroke-dashoffset':1},duration:1.9,ease:'power2.inOut'},1.7)
          .to(dot,{attr:{cx:466,cy:169},duration:1.9,ease:'power2.inOut'},1.7);
      }else if(panel.id==='scene-replay'){
        const path=panel.querySelector('[data-replay-route]');
        const marker=panel.querySelector('[data-route-marker]');
        const progress=panel.querySelector('[data-replay-progress]');
        const cursor=panel.querySelector('[data-replay-cursor]');
        const initial=marker.getAttribute('transform');
        const length=path.getTotalLength(),travel={value:0};
        restore=()=>marker.setAttribute('transform',initial);
        g.set(path,{attr:{'stroke-dasharray':1,'stroke-dashoffset':1}});
        g.set(progress,{attr:{'stroke-dashoffset':1}});
        g.set(cursor,{attr:{cx:121}});
        const update=()=>{const p=path.getPointAtLength(length*travel.value);marker.setAttribute('transform',`translate(${p.x} ${p.y})`);};
        update();
        timeline.to(travel,{value:1,duration:3.6,ease:'power2.inOut',onUpdate:update},0)
          .to(path,{attr:{'stroke-dashoffset':0},duration:3.6,ease:'power2.inOut'},0)
          .to(progress,{attr:{'stroke-dashoffset':0},duration:3.6,ease:'power2.inOut'},0)
          .to(cursor,{attr:{cx:531},duration:3.6,ease:'power2.inOut'},0);
      }
    },panel);
  };
  reduced.addEventListener('change',stop);
  document.addEventListener('gorilla:languagechange',stop);
  document.addEventListener('visibilitychange',()=>{if(document.hidden)stop();});
  addEventListener('pagehide',stop);
  return {activate,stop};
};

window.startGorillaWordSheen = (g,reduced) => {
  const word=document.querySelector('.closing-name');
  if(!word||!g)return;
  const svg=word.querySelector('.closing-wordmark');
  const gradient=word.querySelector('[data-sheen-gradient]');
  const band=word.querySelector('[data-sheen-band]');
  if(!svg||!gradient||!band)return;
  const width=Number(svg.dataset.sheenWidth);
  const bandWidth=Number(svg.dataset.sheenBandwidth);
  const sequence=g.timeline({repeat:-1,paused:true});
  // Same five-second sweep and seven pause lengths as the iOS title.
  // Move one gradient across a single word mask, not duplicated HTML text.
  [2.2,4.6,1.4,3.4,2.8,5.2,1.8].forEach(pause=>{
    const start=sequence.duration();
    sequence.set(gradient,{attr:{gradientTransform:`translate(${-bandWidth} 0)`}},start)
      .set(band,{attr:{opacity:0}},start)
      .to(gradient,{attr:{gradientTransform:`translate(${width+bandWidth} 0)`},duration:5,ease:'none'},start)
      .to(band,{attr:{opacity:.38},duration:.65,ease:'sine.out'},start)
      .to(band,{attr:{opacity:0},duration:.65,ease:'sine.in'},start+4.35)
      .to({},{duration:pause},start+5);
  });
  let visible=false;
  const update=()=>{if(visible&&!document.hidden&&!reduced.matches)sequence.play();else sequence.pause();};
  const observer=new IntersectionObserver(([entry])=>{visible=entry.isIntersecting;update();});
  observer.observe(word);
  reduced.addEventListener('change',update);
  document.addEventListener('visibilitychange',update);
  addEventListener('pagehide',()=>{sequence.pause();});
  addEventListener('pageshow',update);
};
