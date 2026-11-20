/* Gorilla v8. Local GSAP; spotlight interaction informed by React Bits SpotlightCard.
 * React Bits copyright (c) 2026 David Haz. License: assets/licenses/react-bits.txt.
 */
(() => {
  const boot=()=>{
    const reduced=matchMedia('(prefers-reduced-motion: reduce)');
    const g=window.gsap;
    const modes=[...document.querySelectorAll('[data-mode]')];
    const panels=[...document.querySelectorAll('.scene')];
    const experience=document.querySelector('.experience');
    const sceneMotion=window.createGorillaSceneMotion?.(g,reduced);
    window.startGorillaWordSheen?.(g,reduced);
    const range=document.querySelector('#replay-range');
    const play=document.querySelector('#replay-play');
    const time=document.querySelector('#replay-time');
    let replayFrame=0,playing=false,replayStart=0;
    const displayTime=()=>{const n=Number(range.value);time.value=`${Math.floor(n/60).toString().padStart(2,'0')}:${(n%60).toString().padStart(2,'0')}`;range.setAttribute('aria-valuetext',`${Math.floor(n/60)} 分 ${n%60} 秒`);};
    const stopReplay=()=>{playing=false;cancelAnimationFrame(replayFrame);if(play){play.setAttribute('aria-pressed','false');play.setAttribute('aria-label','播放示範行程，八倍速度');play.querySelector('[data-play-icon]').hidden=false;play.querySelector('[data-pause-icon]').hidden=true;}};
    const tick=now=>{if(!playing)return;range.value=Math.min(404,Math.floor((now-replayStart)/1000*8));displayTime();if(Number(range.value)>=404){stopReplay();return;}replayFrame=requestAnimationFrame(tick);};
    if(play&&range){
      play.addEventListener('click',()=>{if(playing){stopReplay();return;}if(Number(range.value)>=404)range.value=0;playing=true;replayStart=performance.now()-Number(range.value)/8*1000;play.setAttribute('aria-pressed','true');play.setAttribute('aria-label','暫停示範行程');play.querySelector('[data-play-icon]').hidden=true;play.querySelector('[data-pause-icon]').hidden=false;replayFrame=requestAnimationFrame(tick);});
      range.addEventListener('input',()=>{displayTime();if(playing)replayStart=performance.now()-Number(range.value)/8*1000;});
      displayTime();
      document.addEventListener('visibilitychange',()=>{if(document.hidden)stopReplay();});
      const replayVisible=new IntersectionObserver(entries=>{if(!entries[0].isIntersecting)stopReplay();});replayVisible.observe(document.querySelector('.replay-exhibit'));
    }
    const activate=(index,animate=false)=>{
      if(!modes[index])return;
      const mode=modes[index].dataset.mode;
      if(mode!=='replay')stopReplay();
      modes.forEach((a,i)=>{a.setAttribute('aria-selected',String(i===index));a.tabIndex=i===index?0:-1;a.removeAttribute('aria-current');});
      panels.forEach(p=>{p.hidden=p.id!==`scene-${mode}`;});
      experience.dataset.active=mode;
      sceneMotion?.activate(panels[index],animate);
      if(g){g.killTweensOf('.scene-copy,.scene-visual');g.set('.scene-copy,.scene-visual',{clearProps:'opacity,visibility,transform'});if(animate&&!reduced.matches)g.fromTo(panels[index].querySelectorAll('.scene-copy,.scene-visual'),{autoAlpha:0,y:8},{autoAlpha:1,y:0,duration:.24,stagger:.03,ease:'power3.out',clearProps:'opacity,visibility,transform'});}
    };
    if(modes.length){
      document.documentElement.classList.add('enhanced');
      document.querySelector('.scene-tabs').setAttribute('role','tablist');
      modes.forEach((a,index)=>{a.setAttribute('role','tab');a.setAttribute('aria-controls',panels[index].id);panels[index].setAttribute('role','tabpanel');a.addEventListener('click',e=>{e.preventDefault();activate(index,e.detail!==0);});a.addEventListener('keydown',e=>{let i;if(e.key==='ArrowRight')i=(index+1)%modes.length;else if(e.key==='ArrowLeft')i=(index-1+modes.length)%modes.length;else if(e.key==='Home')i=0;else if(e.key==='End')i=modes.length-1;else return;e.preventDefault();activate(i);modes[i].focus();});});
      const initial=modes.findIndex(a=>location.hash===a.getAttribute('href'));activate(initial<0?0:initial);
      document.querySelectorAll('[data-feature-target]').forEach(a=>a.addEventListener('click',e=>{const target=document.querySelector(a.getAttribute('href'));if(!target)return;e.preventDefault();if(a.dataset.featureMode){const i=modes.findIndex(m=>m.dataset.mode===a.dataset.featureMode);activate(i,false);}if(target.tagName==='DETAILS')target.open=true;target.scrollIntoView({behavior:reduced.matches||e.detail===0?'instant':'smooth',block:'start'});}));
      const deepTarget=document.getElementById(location.hash.slice(1));if(deepTarget?.tagName==='DETAILS')deepTarget.open=true;
    }
    if(!g||!window.ScrollTrigger)return;
    g.registerPlugin(ScrollTrigger);
    const mm=g.matchMedia();
    mm.add('(prefers-reduced-motion: no-preference)',()=>{
      if(document.querySelector('.hero')){
        g.from('.hero-intro>*',{y:16,opacity:0,duration:.7,stagger:.06,ease:'power3.out',clearProps:'opacity,transform'});
      }
      const tiles=g.utils.toArray('.feature-tile');
      if(tiles.length){tiles.forEach(el=>el.dataset.reveal='');g.from(tiles,{y:16,opacity:0,duration:.45,stagger:.035,ease:'power3.out',clearProps:'opacity,transform',scrollTrigger:{trigger:'.feature-overview',start:'top 94%',once:true}});}
      g.utils.toArray('.section-heading,.scene-tabs,.scene-stage,.detail-grid article,.camera-feature,.getting-started>h2,.start-steps li,.questions>h2,.faq-list details,.closing-inner,.footer-top').forEach(el=>{el.dataset.reveal='';g.from(el,{y:24,opacity:0,duration:.7,ease:'power3.out',clearProps:'opacity,transform',scrollTrigger:{trigger:el,start:'top 94%',once:true}});});
      g.utils.toArray('.statement p>span').forEach((el,index)=>{g.fromTo(el,{opacity:.3},{opacity:1,ease:'none',scrollTrigger:{trigger:el,start:`top ${80-index*5}%`,end:`top ${52-index*5}%`,scrub:.4}});});
    });
    document.addEventListener('focusin',e=>{const reveal=e.target.closest('[data-reveal]');if(reveal){g.killTweensOf(reveal);g.set(reveal,{clearProps:'opacity,transform'});}});
    mm.add('(hover: hover) and (pointer: fine) and (prefers-reduced-motion: no-preference)',()=>{
      const cleanups=[];
      document.querySelectorAll('.feature-tile').forEach(tile=>{
        const light=tile.querySelector('.tile-light');if(!light)return;
        g.set(light,{xPercent:-50,yPercent:-50,x:0,y:0});
        const xTo=g.quickTo(light,'x',{duration:.25,ease:'power3.out'}),yTo=g.quickTo(light,'y',{duration:.25,ease:'power3.out'});
        const move=e=>{const r=tile.getBoundingClientRect();xTo(e.clientX-r.left);yTo(e.clientY-r.top);};
        const enter=e=>{move(e);g.to(light,{opacity:1,duration:.2,overwrite:'auto'});};
        const leave=()=>g.to(light,{opacity:0,duration:.2,overwrite:'auto'});
        tile.addEventListener('pointermove',move);tile.addEventListener('pointerenter',enter);tile.addEventListener('pointerleave',leave);
        cleanups.push(()=>{tile.removeEventListener('pointermove',move);tile.removeEventListener('pointerenter',enter);tile.removeEventListener('pointerleave',leave);g.killTweensOf(light);});
      });
      return()=>cleanups.forEach(cleanup=>cleanup());
    });
    const surface=document.querySelector('.spotlight-surface');
    if(surface){mm.add('(hover: hover) and (pointer: fine) and (prefers-reduced-motion: no-preference)',()=>{
      const light=surface.querySelector('.surface-light');
      const xTo=g.quickTo(light,'x',{duration:.4,ease:'power3.out'}),yTo=g.quickTo(light,'y',{duration:.4,ease:'power3.out'});
      const move=e=>{const r=surface.getBoundingClientRect();xTo(e.clientX-r.left);yTo(e.clientY-r.top);};
      const enter=e=>{move(e);g.to(light,{opacity:1,duration:.2,overwrite:'auto'});};
      const leave=()=>g.to(light,{opacity:0,duration:.2,overwrite:'auto'});
      surface.addEventListener('pointermove',move);surface.addEventListener('pointerenter',enter);surface.addEventListener('pointerleave',leave);
      return()=>{surface.removeEventListener('pointermove',move);surface.removeEventListener('pointerenter',enter);surface.removeEventListener('pointerleave',leave);};
    });}
    document.fonts.ready.then(()=>ScrollTrigger.refresh());
    addEventListener('load',()=>ScrollTrigger.refresh(),{once:true});
    addEventListener('pagehide',e=>{stopReplay();if(!e.persisted)mm.revert();});
  };
  if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',boot,{once:true});else boot();
})();
