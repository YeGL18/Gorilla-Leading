/* V17 interaction. Screenshots stay honest; appearance changes the surrounding website. */
(() => {
 const boot=()=>{
  const reduce=matchMedia('(prefers-reduced-motion: reduce)');
  const tabs=[...document.querySelectorAll('[data-showcase]')];
  const panels=tabs.map(t=>document.getElementById(t.getAttribute('aria-controls')));
  let generation=0;
  const activate=(index,animate=true)=>{
   if(!tabs[index]||!panels[index])return;
   const token=++generation;
   tabs.forEach((tab,i)=>{tab.setAttribute('aria-selected',String(index===i));tab.tabIndex=index===i?0:-1;});
   panels.forEach((panel,i)=>{panel.getAnimations().forEach(a=>a.cancel());panel.hidden=i!==index;});
   document.querySelector('.showcase-layout').dataset.active=tabs[index].dataset.showcase;
   if(animate&&!reduce.matches)panels[index].animate([{opacity:0,transform:'translateY(7px)'},{opacity:1,transform:'none'}],{duration:150,easing:'cubic-bezier(.2,.8,.2,1)'}).finished.catch(()=>{}).then(()=>{if(token!==generation)return;});
  };
  tabs.forEach((tab,index)=>{
   tab.addEventListener('click',()=>activate(index));
   tab.addEventListener('keydown',event=>{
    let next;if(event.key==='ArrowRight')next=(index+1)%tabs.length;else if(event.key==='ArrowLeft')next=(index-1+tabs.length)%tabs.length;else if(event.key==='Home')next=0;else if(event.key==='End')next=tabs.length-1;else return;
    event.preventDefault();activate(next,false);tabs[next].focus({preventScroll:true});
   });
  });
  if(tabs.length)activate(0,false);
  const phaseWords={deepNight:'深夜',preDawn:'黎明前',sunrise:'日出',morning:'日出後',afternoon:'下午',postSunset:'黃昏後',sunset:'日落'};
  let lastPhase='';
  const syncThemeCopy=()=>{
   const phase=document.querySelector('[data-phase-label]');
   const key=phaseWords[lastPhase||phase?.dataset.phase];
   if(phase&&key)phase.textContent=window.gorillaI18n?.t(key)||key;
   const color=getComputedStyle(document.documentElement).getPropertyValue('--bg').trim();
   document.querySelector('meta[name=theme-color]')?.setAttribute('content',color||'#000000');
  };
  document.addEventListener('gorilla:themechange',e=>{lastPhase=e.detail?.phase||lastPhase;syncThemeCopy();});
  document.addEventListener('gorilla:languagechange',()=>queueMicrotask(syncThemeCopy));
  syncThemeCopy();
  if(!reduce.matches){
   document.querySelector('.hero-copy')?.animate([{opacity:0,transform:'translateY(14px)'},{opacity:1,transform:'none'}],{duration:650,easing:'cubic-bezier(.2,.8,.2,1)'}).finished.then(()=>document.dispatchEvent(new Event('gorilla:layoutchange'))).catch(()=>{});
   document.querySelector('.hero-scene')?.animate([{opacity:0,transform:'translateY(20px)'},{opacity:1,transform:'none'}],{duration:850,easing:'cubic-bezier(.2,.8,.2,1)'}).finished.then(()=>document.dispatchEvent(new Event('gorilla:layoutchange'))).catch(()=>{});
  }
  // Each letter follows its own closed, low-amplitude path. Transforms do not
  // reflow the word, and the first/last frames match to avoid a loop seam.
  const word=document.querySelector('.closing-word');
  const letters=[...document.querySelectorAll('[data-floating-letter]')];
  const floats=letters.map((letter,index)=>{
   // Independent, stable close spacing; motion adds another small variation.
   if(index)letter.style.marginLeft=`${(-.025-Math.random()*.035).toFixed(4)}em`;
   const pose=()=>`translate(${((Math.random()-.5)*.045).toFixed(4)}em,${((Math.random()-.5)*.07).toFixed(4)}em) rotate(${((Math.random()-.5)*4).toFixed(2)}deg)`;
   const first=pose();
   const frames=[first,pose(),pose(),pose(),first].map(transform=>({transform}));
   const duration=7500+Math.random()*4500;
   const animation=letter.animate(frames,{duration,iterations:Infinity,easing:'ease-in-out',delay:-Math.random()*duration});
   animation.pause();return animation;
  });
  let wordVisible=false;
  const syncFloats=()=>floats.forEach(a=>{if(!document.hidden&&!reduce.matches&&wordVisible)a.play();else a.pause();});
  if(word&&typeof IntersectionObserver==='function'){
   const observer=new IntersectionObserver(entries=>{wordVisible=entries[0].isIntersecting;syncFloats();},{rootMargin:'60px'});
   observer.observe(word);
  }else{wordVisible=true;syncFloats();}
  reduce.addEventListener('change',syncFloats);
  document.addEventListener('visibilitychange',syncFloats);
  // Pause decorative CSS animations as soon as the page is hidden.
  document.addEventListener('visibilitychange',()=>document.querySelectorAll('.dot-track i,.route-dot').forEach(el=>el.style.animationPlayState=document.hidden?'paused':'running'));
 };
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',boot,{once:true});else boot();
})();
