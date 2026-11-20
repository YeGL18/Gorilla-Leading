/* Top-layer popover: its own backdrop root, with animated entry AND dismissal. */
(() => {
 const boot=()=>{
  const details=document.querySelector('.language-menu'),panel=details?.querySelector('ul'),trigger=details?.querySelector('summary');if(!panel||!trigger)return;
  const reduce=matchMedia('(prefers-reduced-motion: reduce)');let generation=0,opened=false,animation;
  panel.classList.add('language-popover','glass');panel.id='language-popover';panel.hidden=true;panel.setAttribute('aria-label','Language');
  const native=typeof panel.showPopover==='function';if(native)panel.setAttribute('popover','manual');document.body.append(panel);
  trigger.setAttribute('aria-controls',panel.id);trigger.setAttribute('aria-expanded','false');
  const position=()=>{const rect=trigger.getBoundingClientRect(),width=Math.min(368,innerWidth-24);panel.style.width=`${width}px`;panel.style.left=`${Math.max(12,Math.min(innerWidth-width-12,rect.right-width))}px`;panel.style.top=`${Math.min(rect.bottom+14,innerHeight-150)}px`;panel.style.maxHeight=`${Math.max(120,Math.min(innerHeight*.7,innerHeight-rect.bottom-30))}px`;};
  const changed=()=>document.dispatchEvent(new Event('gorilla:layoutchange'));
  const open=()=>{generation++;animation?.cancel();opened=true;panel.inert=false;panel.style.pointerEvents='auto';panel.hidden=false;if(native&&!panel.matches(':popover-open'))panel.showPopover();details.open=true;trigger.setAttribute('aria-expanded','true');position();
   if(!reduce.matches)animation=panel.animate([{opacity:0,transform:'translateY(-7px) scale(.975)'},{opacity:1,transform:'translateY(0) scale(1)'}],{duration:210,easing:'cubic-bezier(.16,1,.3,1)'});
   changed();animation?.finished.then(changed).catch(()=>{});
  };
  const close=(restoreFocus=false)=>{
   if(!opened)return;const token=++generation;opened=false;panel.inert=true;panel.style.pointerEvents='none';details.open=false;trigger.setAttribute('aria-expanded','false');animation?.cancel();
   const finish=()=>{if(token!==generation)return;if(native&&panel.matches(':popover-open'))panel.hidePopover();panel.hidden=true;changed();if(restoreFocus)trigger.focus({preventScroll:true});};
   if(reduce.matches)finish();else{animation=panel.animate([{opacity:1,transform:'translateY(0) scale(1)'},{opacity:0,transform:'translateY(-5px) scale(.98)'}],{duration:155,easing:'ease-in'});animation.finished.then(finish).catch(()=>{});}
  };
  trigger.addEventListener('click',event=>{event.preventDefault();opened?close():open();});
  addEventListener('resize',()=>{if(opened)position();},{passive:true});
  window.GorillaLanguageMenuV17={open,close,panel};
 };
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',boot,{once:true});else boot();
})();
