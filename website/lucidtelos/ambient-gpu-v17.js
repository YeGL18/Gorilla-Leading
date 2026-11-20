/* GPU presentation renderer. App palettes/trajectories stay in themes-v17.js.
 * Continuous float colours and analytic glow profiles remove 10Hz profile steps.
 * A single opaque scene draw + 90 tiny star sprites; no DOM reads in the loop. */
(() => {
 const vertex=`#version 300 es
 void main(){vec2 p=vec2((gl_VertexID<<1)&2,gl_VertexID&2);gl_Position=vec4(p*2.0-1.0,0,1);}`;
 const fragment=`#version 300 es
 precision highp float;
 uniform vec2 size,backing;
 uniform vec3 bg[3];uniform float midpoint;uniform int count;
 uniform vec4 geometry[5],colour[5];uniform vec2 stretch[5];uniform float additive[5];
 uniform sampler2D previous;uniform float progress;uniform vec3 wash;
 out vec4 outColor;
 vec3 linearRGB(vec3 c){return mix(c/12.92,pow((c+.055)/1.055,vec3(2.4)),step(vec3(.04045),c));}
 vec3 encode(vec3 c){c=max(c,vec3(0));return mix(c*12.92,1.055*pow(c,vec3(1.0/2.4))-.055,step(vec3(.0031308),c));}
 float erf(float x){float s=sign(x),a=abs(x),t=1.0/(1.0+.3275911*a);return s*(1.0-(((((1.061405429*t-1.453152027)*t)+1.421413741)*t-.284496736)*t+.254829592)*t*exp(-a*a));}
 void main(){
  vec2 uv=gl_FragCoord.xy/backing,p=vec2(uv.x,1.0-uv.y)*size;
  float f=p.y/size.y,m=clamp(midpoint,.01,.99);
  vec3 a=linearRGB(bg[0]),b=linearRGB(bg[1]),c=linearRGB(bg[2]);
  vec3 rgb=f<m?mix(a,b,f/m):mix(b,c,(f-m)/(1.0-m));rgb+=wash;
  for(int i=0;i<5;i++){if(i>=count)break;
   float d=length((p-geometry[i].xy)/stretch[i]);
   float radius=geometry[i].z,blur=geometry[i].w;
   float alpha=clamp(.5*(1.0-erf((d-radius)/(max(1.0,blur)*1.41421356))),0.0,1.0)*colour[i].a;
   vec3 light=linearRGB(colour[i].rgb);
   rgb=rgb*(1.0-alpha*(1.0-additive[i]))+light*alpha;
  }
  if(progress<.9999)rgb=mix(linearRGB(texture(previous,uv).rgb),rgb,progress);
  // Static, sub-pixel dither prevents visible 8-bit gradient bands, not temporal noise.
  float noise=fract(sin(dot(floor(gl_FragCoord.xy),vec2(12.9898,78.233)))*43758.5453)-.5;
  outColor=vec4(clamp(encode(rgb)+noise/510.0,0.0,1.0),1.0);
 }`;
 const starVertex=`#version 300 es
 precision highp float;layout(location=0)in vec4 star;uniform vec2 size;uniform float dpr,time,intensity;
 out float alpha;
 void main(){gl_Position=vec4(star.x*2.0-1.0,1.0-star.y*2.0,0,1);gl_PointSize=star.z*dpr*2.0;
 alpha=(.45+.55*(.5-.5*cos((time*.7+star.w)*6.2831853)))*intensity*.5;}`;
 const starFragment=`#version 300 es
 precision highp float;in float alpha;out vec4 outColor;
 void main(){float d=length(gl_PointCoord-.5)*2.0;outColor=vec4(1,1,1,alpha*(1.0-smoothstep(.2,1.0,d)));}`;
 const rgb=hex=>[1,3,5].map(i=>parseInt(hex.slice(i,i+2),16)/255);
 const smooth=(a,b,v)=>{const x=Math.max(0,Math.min(1,(v-a)/(b-a)));return x*x*(3-2*x);};
 const compile=(gl,type,src)=>{const shader=gl.createShader(type);gl.shaderSource(shader,src);gl.compileShader(shader);if(!gl.getShaderParameter(shader,gl.COMPILE_STATUS))throw Error(gl.getShaderInfoLog(shader));return shader;};
 const program=(gl,vs,fs)=>{const p=gl.createProgram();gl.attachShader(p,compile(gl,gl.VERTEX_SHADER,vs));gl.attachShader(p,compile(gl,gl.FRAGMENT_SHADER,fs));gl.linkProgram(p);if(!gl.getProgramParameter(p,gl.LINK_STATUS))throw Error(gl.getProgramInfoLog(p));return p;};
 class Ambient {
  constructor(canvas){
   this.canvas=canvas;const gl=canvas.getContext('webgl2',{alpha:false,antialias:false,preserveDrawingBuffer:true,powerPreference:'low-power'});if(!gl)throw Error('No WebGL2');this.gl=gl;
   this.program=program(gl,vertex,fragment);this.stars=program(gl,starVertex,starFragment);this.uniforms={};
   for(const n of ['size','backing','bg[0]','midpoint','count','geometry[0]','colour[0]','stretch[0]','additive[0]','previous','progress','wash'])this.uniforms[n]=gl.getUniformLocation(this.program,n);
   this.texture=gl.createTexture();gl.bindTexture(gl.TEXTURE_2D,this.texture);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.LINEAR);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.LINEAR);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE);gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA,1,1,0,gl.RGBA,gl.UNSIGNED_BYTE,new Uint8Array([0,0,0,255]));
   this.starVAO=gl.createVertexArray();gl.bindVertexArray(this.starVAO);this.starBuffer=gl.createBuffer();gl.bindBuffer(gl.ARRAY_BUFFER,this.starBuffer);
   const fract=n=>n-Math.floor(n),points=[];
   for(let i=0;i<90;i++){const seed=i*.61803398875,y=fract(Math.sin(seed*311.7)*43758.5453123)*.6667,fade=y<=1/3?1:Math.max(0,2-y*3);points.push(fract(Math.sin(seed*127.1)*43758.5453123),y,(.6+fract(Math.sin(seed*74.7)*12345.6789)*1.8)*Math.sqrt(fade),seed);}
   gl.bufferData(gl.ARRAY_BUFFER,new Float32Array(points),gl.STATIC_DRAW);gl.enableVertexAttribArray(0);gl.vertexAttribPointer(0,4,gl.FLOAT,false,0,0);gl.bindVertexArray(null);
   this.starUniforms=Object.fromEntries(['size','dpr','time','intensity'].map(n=>[n,gl.getUniformLocation(this.stars,n)]));
   this.geometry=new Float32Array(20);this.colours=new Float32Array(20);this.stretch=new Float32Array(10);this.additive=new Float32Array(5);this.background=new Float32Array(9);this.frames=0;this.reportAt=performance.now();this.hasFrame=false;
   canvas.dataset.renderer='webgl2';
  }
  resize(w,h,dpr){this.width=w;this.height=h;this.dpr=Math.min(dpr,1.25,Math.sqrt(1500000/(w*h)));this.canvas.width=Math.max(1,Math.round(w*this.dpr));this.canvas.height=Math.max(1,Math.round(h*this.dpr));}
  capture(){if(!this.hasFrame)return false;const gl=this.gl;gl.bindTexture(gl.TEXTURE_2D,this.texture);gl.copyTexImage2D(gl.TEXTURE_2D,0,gl.RGBA,0,0,this.canvas.width,this.canvas.height,0);return true;}
  render({theme,state,palettes,centers,elapsed,progress=1}){
   const gl=this.gl,u=this.uniforms,w=this.width,h=this.height;
   const backgrounds=theme==='knight'?['#000000','#000000','#000000']:theme==='time'?state.background:palettes[theme].background;
   const bgFloat=theme==='time'?state.backgroundFloat:null;
   const stops=bgFloat||backgrounds.map(rgb);if(stops.length===2)stops.splice(1,0,stops[0].map((c,i)=>(c+stops[1][i])/2));
   this.background.set(stops.flat());this.geometry.fill(0);this.colours.fill(0);this.stretch.fill(1);this.additive.fill(0);let n=0;
   const field=(x,y,r,blur,color,opacity,add=false,sx=1,sy=1)=>{this.geometry.set([x,y,r,blur],n*4);this.colours.set([...(Array.isArray(color)?color:rgb(color)),opacity],n*4);this.stretch.set([sx,sy],n*2);this.additive[n]=add?1:0;n++;};
   const desktop=w>=900,orbScale=desktop?Math.max(1.7,Math.min(4,Math.max(w/740,h/740))):1;
   if(theme==='orb'||theme==='m3')centers.forEach((c,i)=>field(c.x,c.y,c.diameter/2*orbScale,100*orbScale,palettes[theme].colors[i],Math.min(1,palettes[theme].opacities[i]*1.6),true));
   else if(theme==='time'){
    const r=Math.min(w*1.2,h*.6)/2;
    field(w/2+Math.sin(elapsed*.3)*w*.2,h*.35+Math.cos(elapsed*.25)*h*.1,r,120,state.backgroundFloat[0],.6,false,w*.6/r,h*.3/r);
    field(w/2+Math.sin(elapsed*.35+2)*w*.2,h*.65+Math.cos(elapsed*.28+1)*h*.1,r,120,state.backgroundFloat[2],.6,false,w*.6/r,h*.3/r);
    const t=(state.hour-6)/12,noon=Math.max(0,1-4*(t-.5)**2),scale=.6+.4*noon,blur=60+20*(1-noon);
    const opacity=state.sunOpacity*smooth(5.3,6.2,state.hour)*(1-smooth(17.8,18.6,state.hour));
    if(opacity>.0001){const x=w/2+(.1+.8*t-.5)*w*1.2,y=h/2+(2.8*(t-.5)**2+.15-.5)*h*1.2;
     field(x,y,150*scale,blur*1.5,state.sunFloat,.4*opacity);
     field(x+Math.sin(elapsed*.8)*8,y+Math.cos(elapsed*.6)*6,90*scale,blur,state.sunFloat,.7*opacity);
     field(x+Math.sin(elapsed)*12,y+Math.cos(elapsed*.8)*10,30*scale,blur*.4,state.sunFloat,.81*opacity);
    }
   }
   gl.viewport(0,0,this.canvas.width,this.canvas.height);gl.disable(gl.BLEND);gl.useProgram(this.program);gl.bindVertexArray(null);
   gl.uniform2f(u.size,w,h);gl.uniform2f(u.backing,this.canvas.width,this.canvas.height);gl.uniform3fv(u['bg[0]'],this.background);gl.uniform1f(u.midpoint,theme==='time'?state.midPoint:.5);gl.uniform1i(u.count,n);
   gl.uniform4fv(u['geometry[0]'],this.geometry);gl.uniform4fv(u['colour[0]'],this.colours);gl.uniform2fv(u['stretch[0]'],this.stretch);gl.uniform1fv(u['additive[0]'],this.additive);
   gl.uniform3f(u.wash,...(desktop&&theme==='orb'?[.018,.033,.04]:[0,0,0]));
   gl.activeTexture(gl.TEXTURE0);gl.bindTexture(gl.TEXTURE_2D,this.texture);gl.uniform1i(u.previous,0);gl.uniform1f(u.progress,progress);gl.drawArrays(gl.TRIANGLES,0,3);
   if(theme==='time'&&state.starIntensity>.001){gl.enable(gl.BLEND);gl.blendFunc(gl.SRC_ALPHA,gl.ONE_MINUS_SRC_ALPHA);gl.useProgram(this.stars);gl.bindVertexArray(this.starVAO);gl.uniform2f(this.starUniforms.size,w,h);gl.uniform1f(this.starUniforms.dpr,this.dpr);gl.uniform1f(this.starUniforms.time,elapsed);gl.uniform1f(this.starUniforms.intensity,state.starIntensity*progress);gl.drawArrays(gl.POINTS,0,90);gl.bindVertexArray(null);}
   this.hasFrame=true;this.frames++;const now=performance.now();if(now-this.reportAt>=1000){this.canvas.dataset.renderFps=String(Math.round(this.frames*1000/(now-this.reportAt)));this.frames=0;this.reportAt=now;}
  }
  destroy(){const g=this.gl;g.deleteTexture(this.texture);g.deleteProgram(this.program);g.deleteProgram(this.stars);g.deleteBuffer(this.starBuffer);g.deleteVertexArray(this.starVAO);}
 }
 window.GorillaAmbientGPUV17={create(canvas){try{return new Ambient(canvas);}catch(error){canvas.dataset.rendererError=String(error?.message||error);return null;}}};
})();
