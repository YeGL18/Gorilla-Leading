/*! Includes MIT-licensed @tomagranate/liquid-glass. Copyright (c) 2026 Tom. Full notice: /assets/licenses/liquid-glass-MIT.txt */
(() => {
  // vendor/liquid-glass/liquid-glass-webgl.ts
  var VERT = `#version 300 es
layout(location=0) in vec2 aCorner;
layout(location=1) in vec4 aRect;
layout(location=2) in vec4 aParams;
layout(location=3) in vec2 aSpecAngle;
uniform vec2 uResolution;
out vec2 vLocal;
out vec2 vHalf;
out vec4 vParams;
out float vSpec;
out vec2 vRotation;
void main() {
  vHalf = aRect.zw;
  vParams = aParams;
  vSpec = aSpecAngle.x;
  vRotation = vec2(cos(aSpecAngle.y), sin(aSpecAngle.y));
  vec2 corner = aCorner * 2.0 - 1.0;
  float margin = 2.0;
  vLocal = corner * (vHalf + margin);
  mat2 rotation = mat2(vRotation.x, vRotation.y, -vRotation.y, vRotation.x);
  vec2 px = aRect.xy + rotation * vLocal;
  vec2 clip = (px / uResolution) * 2.0 - 1.0;
  clip.y = -clip.y;
  gl_Position = vec4(clip, 0.0, 1.0);
}`;
  var FRAG = `#version 300 es
precision highp float;
in vec2 vLocal;
in vec2 vHalf;
in vec4 vParams;
in float vSpec;
in vec2 vRotation;
uniform sampler2D uTex;
uniform vec2 uResolution;
out vec4 outColor;

float sdfRoundRect(vec2 p, vec2 hs, float r) {
  vec2 q = abs(p) - (hs - r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

void main() {
  float radius = vParams.x;
  float depth  = vParams.y;
  float scale  = vParams.z;
  float chroma = vParams.w;
  float r = min(radius, min(vHalf.x, vHalf.y));

  float sdf = sdfRoundRect(vLocal, vHalf, r);
  float alpha = 1.0 - smoothstep(-1.0, 1.0, sdf);
  if (alpha <= 0.001) discard;

  float e = 1.0;
  vec2 grad = vec2(
    sdfRoundRect(vLocal + vec2(e, 0.0), vHalf, r) - sdfRoundRect(vLocal - vec2(e, 0.0), vHalf, r),
    sdfRoundRect(vLocal + vec2(0.0, e), vHalf, r) - sdfRoundRect(vLocal - vec2(0.0, e), vHalf, r)
  );
  grad = (length(grad) > 1e-4) ? normalize(grad) : vec2(0.0);

  float rim = max(1.0, depth);
  float mag = 1.0 - smoothstep(0.0, 1.0, -sdf / rim);
  vec2 worldGrad = mat2(vRotation.x, vRotation.y, -vRotation.y, vRotation.x) * grad;
  vec2 dispPx = worldGrad * mag * scale;

  vec2 base = vec2(gl_FragCoord.x, uResolution.y - gl_FragCoord.y) / uResolution;
  vec2 d = dispPx / uResolution;
  d.y = -d.y;

  float cr = texture(uTex, base + d * (1.0 + 0.18 * chroma)).r;
  float cg = texture(uTex, base + d * (1.0 + 0.09 * chroma)).g;
  float cb = texture(uTex, base + d).b;
  vec3 col = vec3(cr, cg, cb);

  vec2 light = normalize(vec2(-0.7071, 0.7071));
  float facing = max(0.0, dot(worldGrad, light));
  col += vSpec * mag * facing * facing;

  outColor = vec4(col, alpha * mag * 0.6);
}`;
  var FLOATS_PER_LENS = 10;
  var WebGLGlass = class {
    gl;
    canvas;
    lensCount = 0;
    capacity = 0;
    dpr = 1;
    _data = new Float32Array(0);
    _source = null;
    program;
    quadBuf;
    instBuf;
    vao;
    tex;
    uResolution;
    uTex;
    constructor(canvas) {
      const gl = canvas.getContext("webgl2", {
        premultipliedAlpha: false,
        alpha: true,
        antialias: false
      });
      if (!gl) throw new Error("WebGL2 not available");
      this.gl = gl;
      this.canvas = canvas;
      this.program = this.makeProgram(VERT, FRAG);
      this.uResolution = gl.getUniformLocation(this.program, "uResolution");
      this.uTex = gl.getUniformLocation(this.program, "uTex");
      this.vao = gl.createVertexArray();
      gl.bindVertexArray(this.vao);
      const quad = new Float32Array([0, 0, 1, 0, 0, 1, 0, 1, 1, 0, 1, 1]);
      this.quadBuf = gl.createBuffer();
      gl.bindBuffer(gl.ARRAY_BUFFER, this.quadBuf);
      gl.bufferData(gl.ARRAY_BUFFER, quad, gl.STATIC_DRAW);
      gl.enableVertexAttribArray(0);
      gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
      this.instBuf = gl.createBuffer();
      gl.bindBuffer(gl.ARRAY_BUFFER, this.instBuf);
      const stride = FLOATS_PER_LENS * 4;
      gl.enableVertexAttribArray(1);
      gl.vertexAttribPointer(1, 4, gl.FLOAT, false, stride, 0);
      gl.vertexAttribDivisor(1, 1);
      gl.enableVertexAttribArray(2);
      gl.vertexAttribPointer(2, 4, gl.FLOAT, false, stride, 16);
      gl.vertexAttribDivisor(2, 1);
      gl.enableVertexAttribArray(3);
      gl.vertexAttribPointer(3, 2, gl.FLOAT, false, stride, 32);
      gl.vertexAttribDivisor(3, 1);
      gl.bindVertexArray(null);
      this.tex = gl.createTexture();
      gl.bindTexture(gl.TEXTURE_2D, this.tex);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
      gl.enable(gl.BLEND);
      gl.blendFuncSeparate(
        gl.SRC_ALPHA,
        gl.ONE_MINUS_SRC_ALPHA,
        gl.ONE,
        gl.ONE_MINUS_SRC_ALPHA
      );
    }
    makeProgram(vsrc, fsrc) {
      const gl = this.gl;
      const p = gl.createProgram();
      gl.attachShader(p, this.makeShader(gl.VERTEX_SHADER, vsrc));
      gl.attachShader(p, this.makeShader(gl.FRAGMENT_SHADER, fsrc));
      gl.linkProgram(p);
      if (!gl.getProgramParameter(p, gl.LINK_STATUS))
        throw new Error(`link: ${gl.getProgramInfoLog(p)}`);
      return p;
    }
    makeShader(type, src) {
      const gl = this.gl;
      const s = gl.createShader(type);
      gl.shaderSource(s, src);
      gl.compileShader(s);
      if (!gl.getShaderParameter(s, gl.COMPILE_STATUS))
        throw new Error(`compile: ${gl.getShaderInfoLog(s)}`);
      return s;
    }
    /** Upload the source surface (image / canvas / video / bitmap). */
    setSource(src) {
      const gl = this.gl;
      gl.bindTexture(gl.TEXTURE_2D, this.tex);
      gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, src);
      this._source = src;
    }
    /** Re-upload a changing source (e.g. a playing video) each frame. */
    updateSource() {
      if (this._source) this.setSource(this._source);
    }
    resize(width, height, dpr = window.devicePixelRatio || 1) {
      this.canvas.width = Math.round(width * dpr);
      this.canvas.height = Math.round(height * dpr);
      this.canvas.style.width = `${width}px`;
      this.canvas.style.height = `${height}px`;
      this.dpr = dpr;
    }
    /** Lens coordinates are CSS px relative to the canvas top-left. */
    setLenses(lenses) {
      const gl = this.gl;
      const dpr = this.dpr || 1;
      const n = lenses.length;
      if (n > this.capacity) {
        this.capacity = Math.max(n, this.capacity * 2 || 16);
        this._data = new Float32Array(this.capacity * FLOATS_PER_LENS);
      }
      const a = this._data;
      for (let i = 0; i < n; i++) {
        const L = lenses[i];
        const o = i * FLOATS_PER_LENS;
        a[o] = (L.x + L.w / 2) * dpr;
        a[o + 1] = (L.y + L.h / 2) * dpr;
        a[o + 2] = L.w / 2 * dpr;
        a[o + 3] = L.h / 2 * dpr;
        a[o + 4] = Math.min(L.radius ?? 9999, Math.min(L.w, L.h) / 2) * dpr;
        a[o + 5] = (L.depth ?? 12) * dpr;
        a[o + 6] = (L.scale ?? 90) * dpr;
        a[o + 7] = L.chroma ?? 0.4;
        a[o + 8] = L.specular ?? 0.4;
        a[o + 9] = L.rotation ?? 0;
      }
      this.lensCount = n;
      gl.bindBuffer(gl.ARRAY_BUFFER, this.instBuf);
      gl.bufferData(gl.ARRAY_BUFFER, a, gl.DYNAMIC_DRAW);
    }
    render() {
      const gl = this.gl;
      gl.viewport(0, 0, this.canvas.width, this.canvas.height);
      gl.clearColor(0, 0, 0, 0);
      gl.clear(gl.COLOR_BUFFER_BIT);
      if (!this.lensCount) return;
      gl.useProgram(this.program);
      gl.uniform2f(this.uResolution, this.canvas.width, this.canvas.height);
      gl.activeTexture(gl.TEXTURE0);
      gl.bindTexture(gl.TEXTURE_2D, this.tex);
      gl.uniform1i(this.uTex, 0);
      gl.bindVertexArray(this.vao);
      gl.drawArraysInstanced(gl.TRIANGLES, 0, 6, this.lensCount);
      gl.bindVertexArray(null);
    }
    destroy() {
      const gl = this.gl;
      gl.deleteBuffer(this.quadBuf);
      gl.deleteBuffer(this.instBuf);
      gl.deleteVertexArray(this.vao);
      gl.deleteTexture(this.tex);
      gl.deleteProgram(this.program);
    }
  };

  // glass-v17-entry.js
  (() => {
    const boot = () => {
      const source = document.querySelector("#ambient-canvas");
      if (!source) return;
      const target = document.createElement("canvas");
      let glass;
      try {
        glass = new WebGLGlass(target);
      } catch (_) {
        document.documentElement.dataset.glassRenderer = "css";
        return;
      }
      const hosts = [...document.querySelectorAll(".glass:not(.capability-face),.language-popover,.capability-flip")];
      const records = hosts.map((host) => {
        const faces = host.matches(".capability-flip") ? [...host.querySelectorAll(".capability-face")] : [host];
        const surfaces = faces.map((face) => {
          const canvas = document.createElement("canvas");
          canvas.className = "glass-sample";
          canvas.setAttribute("aria-hidden", "true");
          face.prepend(canvas);
          return { canvas, context: canvas.getContext("2d", { alpha: true, desynchronized: true }) };
        }).filter((surface) => surface.context);
        return { host, surfaces };
      });
      let dirty = true, frame = 0, lastSource = source, lastRender = -Infinity, disposed = false, active = [];
      const measure = () => {
        active = [];
        const lenses = [];
        for (const r of records) {
          const { host, surfaces } = r, rect = host.getBoundingClientRect();
          const disclosure = host.closest("details");
          if (!surfaces.length || rect.width <= 0 || rect.height <= 0 || rect.bottom <= 0 || rect.top >= innerHeight || rect.right <= 0 || rect.left >= innerWidth || disclosure && disclosure !== host && !disclosure.open) continue;
          const css = getComputedStyle(host), matrix = new DOMMatrixReadOnly(css.transform === "none" ? void 0 : css.transform);
          r.w = host.offsetWidth;
          r.h = host.offsetHeight;
          r.angle = Math.atan2(matrix.b, matrix.a);
          r.cx = rect.x + rect.width / 2;
          r.cy = rect.y + rect.height / 2;
          r.scale = Math.min(1, 800 / r.w, 1200 / r.h);
          const cw = Math.max(1, Math.round(r.w * r.scale)), ch = Math.max(1, Math.round(r.h * r.scale));
          for (const { canvas } of surfaces) {
            if (canvas.width !== cw || canvas.height !== ch) {
              canvas.width = cw;
              canvas.height = ch;
            }
          }
          lenses.push({ x: r.cx - r.w / 2, y: r.cy - r.h / 2, w: r.w, h: r.h, radius: parseFloat(css.borderTopLeftRadius) || 30, rotation: r.angle, depth: Math.min(10, Math.min(r.w, r.h) * 0.14), scale: 11, chroma: 0.09, specular: 0 });
          active.push(r);
        }
        glass.setLenses(lenses);
        dirty = false;
      };
      const render = (input = lastSource, force = false) => {
        if (disposed || document.hidden || !input?.width || !input?.height) return;
        const now = performance.now();
        if (!force && now - lastRender < 1e3 / 30 - 1) return;
        try {
          if (dirty) measure();
          lastSource = input;
          glass.setSource(input);
          glass.render();
          for (const r of active) {
            for (const { canvas, context: ctx } of r.surfaces) {
              ctx.setTransform(1, 0, 0, 1, 0, 0);
              ctx.clearRect(0, 0, canvas.width, canvas.height);
              ctx.setTransform(r.scale, 0, 0, r.scale, 0, 0);
              ctx.translate(r.w / 2, r.h / 2);
              ctx.rotate(-r.angle);
              ctx.translate(-r.cx, -r.cy);
              ctx.drawImage(target, 0, 0, innerWidth, innerHeight);
            }
          }
          lastRender = now;
        } catch (_) {
          records.forEach((r) => r.surfaces.forEach(({ canvas }) => canvas.hidden = true));
          document.documentElement.dataset.glassRenderer = "css";
        }
      };
      const invalidate = () => {
        dirty = true;
        if (frame) return;
        frame = requestAnimationFrame(() => {
          frame = 0;
          render(lastSource, true);
        });
      };
      const resize = () => {
        glass.resize(innerWidth, innerHeight, 1);
        invalidate();
      };
      window.GorillaGlassV17 = { renderFrom: render, destroy() {
        disposed = true;
        cancelAnimationFrame(frame);
        glass.destroy();
        records.forEach((r) => r.surfaces.forEach(({ canvas }) => canvas.remove()));
      } };
      document.documentElement.dataset.glassRenderer = "webgl-local";
      document.documentElement.dataset.localGlassCount = String(records.length);
      addEventListener("resize", resize, { passive: true });
      addEventListener("scroll", invalidate, { passive: true });
      for (const event of ["gorilla:layoutchange", "gorilla:themechange", "visibilitychange", "transitionend", "animationend", "pointerup"]) document.addEventListener(event, invalidate);
      document.addEventListener("toggle", invalidate, true);
      new ResizeObserver(invalidate).observe(document.body);
      resize();
      render(source, true);
    };
    if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", boot, { once: true });
    else boot();
  })();
})();
