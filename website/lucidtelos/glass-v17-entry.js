/* Shared offscreen refraction; each sampled rim is painted INSIDE its own card.
 * Scrolling moves the DOM and its rim as one compositor layer, never a detached
 * viewport border. Text is not captured or filtered. */
import {WebGLGlass} from './vendor/liquid-glass/liquid-glass-webgl.ts';
(() => {
 const boot=()=>{
  const source=document.querySelector('#ambient-canvas');if(!source)return;
  const target=document.createElement('canvas');
  let glass;try{glass=new WebGLGlass(target);}catch(_){document.documentElement.dataset.glassRenderer='css';return;}
  // A flip uses one stationary sample rectangle and carries the sampled rim on both rotating faces.
  const hosts=[...document.querySelectorAll('.glass:not(.capability-face),.language-popover,.capability-flip')];
  const records=hosts.map(host=>{
   const faces=host.matches('.capability-flip')?[...host.querySelectorAll('.capability-face')]:[host];
   const surfaces=faces.map(face=>{
    const canvas=document.createElement('canvas');canvas.className='glass-sample';canvas.setAttribute('aria-hidden','true');face.prepend(canvas);
    return {canvas,context:canvas.getContext('2d',{alpha:true,desynchronized:true})};
   }).filter(surface=>surface.context);
   return {host,surfaces};
  });
  let dirty=true,frame=0,lastSource=source,lastRender=-Infinity,disposed=false,active=[];
  const measure=()=>{
   active=[];const lenses=[];
   for(const r of records){
    const {host,surfaces}=r,rect=host.getBoundingClientRect();
    const disclosure=host.closest('details');
    if(!surfaces.length||rect.width<=0||rect.height<=0||rect.bottom<=0||rect.top>=innerHeight||rect.right<=0||rect.left>=innerWidth|| (disclosure&&disclosure!==host&&!disclosure.open))continue;
    const css=getComputedStyle(host),matrix=new DOMMatrixReadOnly(css.transform==='none'?undefined:css.transform);
    r.w=host.offsetWidth;r.h=host.offsetHeight;r.angle=Math.atan2(matrix.b,matrix.a);r.cx=rect.x+rect.width/2;r.cy=rect.y+rect.height/2;
    r.scale=Math.min(1,800/r.w,1200/r.h);const cw=Math.max(1,Math.round(r.w*r.scale)),ch=Math.max(1,Math.round(r.h*r.scale));
    for(const {canvas} of surfaces){
     if(canvas.width!==cw||canvas.height!==ch){canvas.width=cw;canvas.height=ch;}
    }
    lenses.push({x:r.cx-r.w/2,y:r.cy-r.h/2,w:r.w,h:r.h,radius:parseFloat(css.borderTopLeftRadius)||30,rotation:r.angle,depth:Math.min(10,Math.min(r.w,r.h)*.14),scale:11,chroma:.09,specular:0});active.push(r);
   }
   glass.setLenses(lenses);dirty=false;
  };
  const render=(input=lastSource,force=false)=>{
   if(disposed||document.hidden||!input?.width||!input?.height)return;
   const now=performance.now();if(!force&&now-lastRender<1000/30-1)return;
   try{
    if(dirty)measure();lastSource=input;
    glass.setSource(input);glass.render();
    for(const r of active){
     for(const {canvas,context:ctx} of r.surfaces){
      ctx.setTransform(1,0,0,1,0,0);ctx.clearRect(0,0,canvas.width,canvas.height);
      ctx.setTransform(r.scale,0,0,r.scale,0,0);ctx.translate(r.w/2,r.h/2);ctx.rotate(-r.angle);
      ctx.translate(-r.cx,-r.cy);ctx.drawImage(target,0,0,innerWidth,innerHeight);
     }
    }
    lastRender=now;
   }catch(_){records.forEach(r=>r.surfaces.forEach(({canvas})=>canvas.hidden=true));document.documentElement.dataset.glassRenderer='css';}
  };
  const invalidate=()=>{dirty=true;if(frame)return;frame=requestAnimationFrame(()=>{frame=0;render(lastSource,true);});};
  const resize=()=>{glass.resize(innerWidth,innerHeight,1);invalidate();};
  window.GorillaGlassV17={renderFrom:render,destroy(){disposed=true;cancelAnimationFrame(frame);glass.destroy();records.forEach(r=>r.surfaces.forEach(({canvas})=>canvas.remove()));}};
  document.documentElement.dataset.glassRenderer='webgl-local';document.documentElement.dataset.localGlassCount=String(records.length);
  addEventListener('resize',resize,{passive:true});addEventListener('scroll',invalidate,{passive:true});
  for(const event of ['gorilla:layoutchange','gorilla:themechange','visibilitychange','transitionend','animationend','pointerup'])document.addEventListener(event,invalidate);
  document.addEventListener('toggle',invalidate,true);new ResizeObserver(invalidate).observe(document.body);
  resize();render(source,true);
 };
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',boot,{once:true});else boot();
})();
