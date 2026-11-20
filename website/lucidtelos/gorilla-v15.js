/* V15: purposeful entrances and the React Bits SpotlightCard pointer-light idea.
 * Existing diagram geometry and explanatory motion are shared with V14.
 */
(() => {
  const boot=()=>{
    const reduced=matchMedia('(prefers-reduced-motion: reduce)');
    const compact=matchMedia('(max-width: 900px)');
    const g=window.gsap;
    const experience=document.querySelector('.experience');
    const modes=[...document.querySelectorAll('[data-mode]')];
    const panels=modes.map(mode=>document.querySelector(mode.getAttribute('href')));
    const motion=window.createGorillaSceneMotion?.(g,reduced);
    window.startGorillaWordSheen?.(g,reduced);
    const refresh=()=>window.ScrollTrigger?.refresh();
    const activate=(index,animate=false)=>{
      if(!modes[index]||!panels[index])return;
      modes.forEach((mode,i)=>{mode.setAttribute('aria-selected',String(index===i));mode.tabIndex=index===i?0:-1;mode.removeAttribute('aria-current');});
      panels.forEach((panel,i)=>panel.hidden=index!==i);
      experience.dataset.active=modes[index].dataset.mode;
      if(g){
        const content=panels.flatMap(panel=>[...panel.querySelectorAll('.scene-copy,.scene-visual')]);
        g.killTweensOf(content);
        g.set(content,{clearProps:'opacity,visibility,transform'});
        if(animate&&!reduced.matches)g.fromTo(panels[index].querySelectorAll('.scene-copy,.scene-visual'),{autoAlpha:0,y:8},{autoAlpha:1,y:0,duration:.24,stagger:.03,ease:'power3.out',clearProps:'opacity,visibility,transform'});
      }
      motion?.activate(panels[index],animate);
      refresh();
    };
    if(modes.length){
      document.documentElement.classList.add('enhanced');
      const tabs=document.querySelector('.scene-tabs');
      tabs.setAttribute('role','tablist');
      const orientation=()=>tabs.setAttribute('aria-orientation',compact.matches?'horizontal':'vertical');
      orientation();compact.addEventListener('change',orientation);
      modes.forEach((mode,index)=>{
        mode.setAttribute('role','tab');mode.setAttribute('aria-controls',panels[index].id);panels[index].setAttribute('role','tabpanel');
        mode.addEventListener('click',event=>{event.preventDefault();activate(index,event.detail!==0);});
        mode.addEventListener('keydown',event=>{
          const next=compact.matches?'ArrowRight':'ArrowDown',previous=compact.matches?'ArrowLeft':'ArrowUp';
          let target;
          if(event.key===next)target=(index+1)%modes.length;
          else if(event.key===previous)target=(index-1+modes.length)%modes.length;
          else if(event.key==='Home')target=0;
          else if(event.key==='End')target=modes.length-1;
          else return;
          event.preventDefault();activate(target,false);modes[target].focus();
        });
      });
      const initial=modes.findIndex(mode=>mode.getAttribute('href')===location.hash);
      activate(initial<0?0:initial);
      document.querySelectorAll('[data-feature-target]').forEach(link=>link.addEventListener('click',event=>{
        const target=document.querySelector(link.getAttribute('href'));if(!target)return;
        event.preventDefault();
        if(link.dataset.featureMode)activate(modes.findIndex(mode=>mode.dataset.mode===link.dataset.featureMode),event.detail!==0);
        if(target.tagName==='DETAILS')target.open=true;
        refresh();target.scrollIntoView({behavior:reduced.matches||event.detail===0?'instant':'smooth',block:'start'});
      }));
      const deep=document.getElementById(location.hash.slice(1));if(deep?.tagName==='DETAILS')deep.open=true;
    }
    if(!g||!window.ScrollTrigger)return;
    g.registerPlugin(ScrollTrigger);
    const media=g.matchMedia();
    media.add('(prefers-reduced-motion: no-preference)',()=>{
      if(document.querySelector('.hero')){
        g.from('.hero-intro>*',{y:16,opacity:0,duration:.6,stagger:.06,ease:'power3.out',clearProps:'opacity,transform'});
        g.from('.hero-diagram',{y:16,opacity:0,duration:.55,stagger:.08,ease:'power3.out',clearProps:'opacity,transform'});
      }
      const tiles=g.utils.toArray('.feature-tile');
      if(tiles.length)g.from(tiles,{y:16,opacity:0,duration:.45,stagger:.035,ease:'power3.out',clearProps:'opacity,transform',scrollTrigger:{trigger:'.feature-overview',start:'top 92%',once:true}});
      g.utils.toArray('.section-heading,.experience-layout,.statement,.feature-chapters .capability-list,.start-steps li,.faq-list,.closing-inner').forEach(element=>{
        element.dataset.reveal='';
        g.from(element,{y:20,opacity:0,duration:.6,ease:'power3.out',clearProps:'opacity,transform',scrollTrigger:{trigger:element,start:'top 94%',once:true}});
      });
    });
    media.add('(hover: hover) and (pointer: fine) and (prefers-reduced-motion: no-preference)',()=>{
      const cleanups=[];
      document.querySelectorAll('.feature-tile').forEach(tile=>{
        const light=tile.querySelector('.tile-light');
        g.set(light,{xPercent:-50,yPercent:-50,x:0,y:0});
        const xTo=g.quickTo(light,'x',{duration:.2,ease:'power3.out'}),yTo=g.quickTo(light,'y',{duration:.2,ease:'power3.out'});
        const move=event=>{const rect=tile.getBoundingClientRect();xTo(event.clientX-rect.left);yTo(event.clientY-rect.top);};
        const enter=event=>{move(event);g.to(light,{opacity:1,duration:.18,overwrite:'auto'});};
        const leave=()=>g.to(light,{opacity:0,duration:.18,overwrite:'auto'});
        tile.addEventListener('pointermove',move);tile.addEventListener('pointerenter',enter);tile.addEventListener('pointerleave',leave);
        cleanups.push(()=>{tile.removeEventListener('pointermove',move);tile.removeEventListener('pointerenter',enter);tile.removeEventListener('pointerleave',leave);g.killTweensOf(light);});
      });
      return()=>cleanups.forEach(cleanup=>cleanup());
    });
    document.addEventListener('focusin',event=>{
      const reveal=event.target.closest('[data-reveal],.feature-tile');
      if(reveal){g.killTweensOf(reveal);g.set(reveal,{clearProps:'opacity,visibility,transform'});}
    });
    document.addEventListener('gorilla:languagechange',()=>requestAnimationFrame(refresh));
    document.fonts?.ready.then(refresh);
    addEventListener('load',refresh,{once:true});
    addEventListener('pagehide',event=>{motion?.stop();if(!event.persisted)media.revert();});
    addEventListener('pageshow',refresh);
  };
  if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',boot,{once:true});else boot();
})();
