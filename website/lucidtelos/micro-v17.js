/* Small, bounded motions that explain the twelve illustrations. No layout loop. */
(() => {
 const boot=()=>{
  const reduce=matchMedia('(prefers-reduced-motion: reduce)'),root=document.documentElement;
  const illustrations=[...document.querySelectorAll('.overview-art')];
  for(const svg of illustrations){svg.style.setProperty('--motion-phase',`${(-Math.random()*5).toFixed(2)}s`);
   if(svg.classList.contains('overview-art--cameras'))svg.querySelectorAll('path[stroke]').forEach(p=>{if(p.getAttribute('d').includes('Q'))p.classList.add('motion-signal');});
  }
  const visibility=new IntersectionObserver(entries=>entries.forEach(({target,isIntersecting})=>target.dataset.motionVisible=String(isIntersecting)),{rootMargin:'40px'});illustrations.forEach(svg=>visibility.observe(svg));
  const cards=[...document.querySelectorAll('.capability,.privacy-panel,.faq-list details')];
  const reveals=new IntersectionObserver(entries=>{for(const {target,isIntersecting} of entries){if(!isIntersecting)continue;reveals.unobserve(target);if(!reduce.matches)target.animate([{opacity:.35,transform:'translateY(12px)'},{opacity:1,transform:'translateY(0)'}],{duration:420,easing:'cubic-bezier(.16,1,.3,1)'});}}, {threshold:.08});cards.forEach(el=>reveals.observe(el));
  for(const card of document.querySelectorAll('.capability')){
   const toggle=card.querySelector('.capability-toggle');
   const front=card.querySelector('.capability-front');
   const back=card.querySelector('.capability-back');
   const description=back.querySelector('p').id;
   const flip=flipped=>{
    card.dataset.flipped=String(flipped);
    toggle.setAttribute('aria-expanded',String(flipped));
    front.setAttribute('aria-hidden',String(flipped));
    back.setAttribute('aria-hidden',String(!flipped));
    if(flipped)toggle.setAttribute('aria-describedby',description);
    else toggle.removeAttribute('aria-describedby');
   };
   toggle.addEventListener('click',()=>flip(card.dataset.flipped!=='true'));
   toggle.addEventListener('keydown',event=>{
    if(event.key==='Escape'&&card.dataset.flipped==='true'){
     event.stopPropagation();
     flip(false);
    }
   });
  }
  const sync=()=>root.dataset.pageHidden=String(document.hidden);document.addEventListener('visibilitychange',sync);sync();
 };
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',boot,{once:true});else boot();
})();
