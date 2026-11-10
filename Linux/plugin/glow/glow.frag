#version 440
// Softly recording glow. One full-screen pass draws the glow inside up to six
// window rectangles; every look in Looks.js is a set of the uniforms below.
// Coordinates are logical pixels with y up, so the edge maths reads like the
// Glow Lab prototype. Compile with build-shader.sh (Qt's qsb) after editing.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 uRes;
    float uTime;
    float uLevel;
    float uStrength;
    float uReach;
    float uTurb;
    float uScale;
    float uDrift;
    float uMilk;
    float uTexAmt;
    float uTexSize;
    float uCell;
    float uRadius;
    float uGlyphs;
    float uMotion;
    float uCover;
    float uEdges;
    float uTex;
    float uPal;
    float uShape;
    vec4 uR0;
    vec4 uR1;
    vec4 uR2;
    vec4 uR3;
    vec4 uR4;
    vec4 uR5;
    vec3 uActA;
    vec3 uActB;
    vec4 uColA;
    vec4 uColB;
};

// Per-pixel copies of the uniforms (assigned first thing in main). Branching
// on a plain uniform lets radeonsi build a specialised shader for each value
// it sees; uLevel and uTime change every frame, which kept the driver
// recompiling in the background (CPU load, stutter as the glow came on).
// Adding a per-pixel zero the compiler can't prove makes them non-uniform.
vec2 g_uRes;
float g_uTime;
float g_uLevel;
float g_uStrength;
float g_uReach;
float g_uTurb;
float g_uScale;
float g_uDrift;
float g_uMilk;
float g_uTexAmt;
float g_uTexSize;
float g_uCell;
float g_uRadius;
float g_uGlyphs;
float g_uMotion;
float g_uCover;
float g_uEdges;
float g_uTex;
float g_uPal;
float g_uShape;
vec4 g_uR0;
vec4 g_uR1;
vec4 g_uR2;
vec4 g_uR3;
vec4 g_uR4;
vec4 g_uR5;
vec3 g_uActA;
vec3 g_uActB;
vec4 g_uColA;
vec4 g_uColB;

layout(binding = 1) uniform sampler2D atlas;

int EDGES_MODE;
int TEX_MODE;
float gDpx;
float gShade;
vec3 gTint;

float hash(vec2 p){ p = fract(p*vec2(123.34, 456.21)); p += dot(p, p+45.32); return fract(p.x*p.y); }
vec2 hash22(vec2 p){ vec3 a = fract(p.xyx*vec3(123.34, 234.34, 345.65)); a += dot(a, a+34.45); return fract(vec2(a.x*a.y, a.y*a.z)); }
float noise(vec2 p){ vec2 i=floor(p), f=fract(p); vec2 u=f*f*(3.0-2.0*f);
  return mix(mix(hash(i),hash(i+vec2(1.0,0.0)),u.x), mix(hash(i+vec2(0.0,1.0)),hash(i+vec2(1.0,1.0)),u.x), u.y); }
float fbm(vec2 p){ float v=0.0, a=0.5; for(int i=0;i<5;i++){ v+=a*noise(p); p=p*2.03+vec2(17.1,9.2); a*=0.5; } return v; }
float sdRound(vec2 p, vec2 b, float r){ vec2 q=abs(p)-b+r; return length(max(q,0.0))+min(max(q.x,q.y),0.0)-r; }
float bayer2(vec2 a){ a=floor(a); return fract(dot(a, vec2(0.5, a.y*0.75))); }
float bayer4(vec2 a){ return bayer2(0.5*a)*0.25 + bayer2(a); }
float bayer8(vec2 a){ return bayer4(0.5*a)*0.25 + bayer2(a); }
vec3 hsv(float h, float s, float v){ vec3 k = clamp(abs(mod(h*6.0+vec3(0.0,4.0,2.0),6.0)-3.0)-1.0, 0.0, 1.0); return v*mix(vec3(1.0), k, s); }

float sdStar5(vec2 p, float r, float rf){
  vec2 k1 = vec2(0.809016994375, -0.587785252292); vec2 k2 = vec2(-k1.x, k1.y);
  p.x = abs(p.x); p -= 2.0*max(dot(k1,p),0.0)*k1; p -= 2.0*max(dot(k2,p),0.0)*k2; p.x = abs(p.x); p.y -= r;
  vec2 ba = rf*vec2(-k1.y,k1.x) - vec2(0.0,1.0); float h = clamp(dot(p,ba)/dot(ba,ba), 0.0, r);
  return length(p-ba*h) * sign(p.y*ba.x - p.x*ba.y);
}
float sdHeart(vec2 p){
  p.x = abs(p.x);
  if (p.y + p.x > 1.0) return length(p - vec2(0.25, 0.75)) - 0.35355;
  vec2 a = p - vec2(0.0, 1.0); vec2 b = p - 0.5*max(p.x + p.y, 0.0);
  return sqrt(min(dot(a,a), dot(b,b))) * sign(p.x - p.y);
}
float sdTri(vec2 p, float r){
  float k = 1.7320508; p.x = abs(p.x) - r; p.y = p.y + r/k;
  if (p.x + k*p.y > 0.0) p = vec2(p.x - k*p.y, -k*p.x - p.y)/2.0;
  p.x -= clamp(p.x, -2.0*r, 0.0); return -length(p)*sign(p.y);
}
float sdBox(vec2 p, vec2 b){ vec2 d = abs(p)-b; return length(max(d,0.0)) + min(max(d.x,d.y),0.0); }

float inside(vec2 p, vec4 r){ return r.z < 1.0 ? 0.0 : step(sdRound(p - (r.xy + r.zw*0.5), r.zw*0.5, g_uRadius), 0.0); }
float mask(vec2 p){
  return inside(p,g_uR0)*g_uActA.x + inside(p,g_uR1)*g_uActA.y + inside(p,g_uR2)*g_uActA.z
       + inside(p,g_uR3)*g_uActB.x + inside(p,g_uR4)*g_uActB.y + inside(p,g_uR5)*g_uActB.z;
}

float pane(vec2 p, vec4 r, out float core){
  core = 0.0;
  if (r.z < 1.0 || sdRound(p - (r.xy + r.zw*0.5), r.zw*0.5, g_uRadius) > 0.0) return 0.0;
  float dB = p.y - r.y, dT = r.y + r.w - p.y, dL = p.x - r.x, dR = r.x + r.z - p.x;
  float d = dB;
  if (EDGES_MODE == 1) d = min(dB, min(dL, dR));
  if (EDGES_MODE == 2) d = min(min(dB, dT), min(dL, dR));
  gDpx = d;
  float span = (EDGES_MODE == 0) ? r.w : min(r.z, r.w) * 0.5;
  float reach = span * mix(0.05, 1.05, g_uReach) * (0.45 + 0.55*g_uLevel);
  if (d > reach * (1.0 + g_uTurb) + 2.0) return 0.0;
  vec2 q = p / g_uScale;
  q.y -= g_uTime * g_uDrift;
  vec2 w = vec2(fbm(q + vec2(0.0, g_uTime*0.07)), fbm(q + vec2(5.2, 1.3) - g_uTime*0.05));
  float n = fbm(q + 1.7*w);
  float dd = d / max(reach, 1.0) - (n - 0.5) * g_uTurb * 1.6;
  float g = clamp(1.0 - dd, 0.0, 1.0);
  g = g*g*(3.0-2.0*g);
  float hot = exp(-max(dd, 0.0) * 5.0);
  core = hot;
  return g * (0.55 + 0.45*n) + hot*0.35;
}
float field(vec2 p, out float core){
  float c0, c1, c2, c3, c4, c5;
  float f = pane(p,g_uR0,c0)*g_uActA.x + pane(p,g_uR1,c1)*g_uActA.y + pane(p,g_uR2,c2)*g_uActA.z
          + pane(p,g_uR3,c3)*g_uActB.x + pane(p,g_uR4,c4)*g_uActB.y + pane(p,g_uR5,c5)*g_uActB.z;
  core = c0*g_uActA.x + c1*g_uActA.y + c2*g_uActA.z + c3*g_uActB.x + c4*g_uActB.y + c5*g_uActB.z;
  return f;
}
float F(vec2 p, out float core){ return clamp(field(p, core) * g_uStrength * (0.12 + 0.88*g_uLevel), 0.0, 1.0); }

float glyph(float idx, vec2 f){ return texture(atlas, vec2((idx + clamp(f.x,0.02,0.98)) / g_uGlyphs, 1.0 - f.y)).r; }

float eqbars(vec2 p, vec4 r){
  if (r.z < 1.0 || sdRound(p - (r.xy + r.zw*0.5), r.zw*0.5, g_uRadius) > 0.0) return 0.0;
  float bw = g_uCell*1.4;
  float x = p.x - r.x, y = p.y - r.y;
  float col = floor(x/bw), fx = fract(x/bw);
  float n = noise(vec2(col*0.45, g_uTime*(0.3 + g_uMotion*4.0)))*0.75 + noise(vec2(col*0.13 + 9.0, g_uTime*(0.2 + g_uMotion*1.5)))*0.55;
  float hmax = r.w * mix(0.08, 1.0, g_uReach);
  float h = hmax * clamp(n, 0.0, 1.0) * (0.1 + 0.9*g_uLevel) * g_uStrength;
  float segH = max(g_uCell*0.55, 3.0);
  float lit = step(y, h) * step(0.14, fx) * step(fx, 0.86) * step(0.28, fract(y/segH));
  float cap = step(h + segH*0.6, y) * step(y, h + segH*1.2) * step(0.14, fx) * step(fx, 0.86) * 0.7;
  gShade = clamp(y / max(hmax, 1.0), 0.0, 1.0);
  return max(lit, cap);
}

// ---- ASCII FX helpers (modes 25-34) ----
// Portions adapted from ascii-diorama, https://github.com/JDhruv14/ascii-diorama
// Copyright (c) 2026 JDhruv14, MIT License (see THIRD_PARTY_NOTICES.md).
// Glow intensity without the core out-param.
float fxF(vec2 q){ float c; return F(q, c); }
// Same, but a tap outside any active window returns the fallback (no false edges at window walls).
float fxFm(vec2 q, float fb){ return mask(q) > 0.5 ? fxF(q) : fb; }
// Crisp ink from the linear atlas (the repo uses smoothstep(.12,.78) on its atlas sample).
float fxInk(float idx, vec2 f){ return smoothstep(0.10, 0.65, glyph(idx, f)); }
// 5-tap blurred glyph, for phosphor halo / bloom / tilt-shift melt.
float fxSoft(float idx, vec2 f, float r){
  vec2 o = vec2(r, r*0.62);
  return 0.2*(glyph(idx, f) + glyph(idx, f + vec2(o.x, 0.0)) + glyph(idx, f - vec2(o.x, 0.0))
            + glyph(idx, f + vec2(0.0, o.y)) + glyph(idx, f - vec2(0.0, o.y)));
}
// Cell-footprint average (the repo samples its render at the cell's mip level; we box-filter 4 taps).
float fxBox(vec2 cc, vec2 cs, out float core){
  float c0, c1, c2, c3;
  float v = F(cc + vec2(-0.25, -0.25)*cs, c0) + F(cc + vec2(0.25, -0.25)*cs, c1)
          + F(cc + vec2(-0.25, 0.25)*cs, c2) + F(cc + vec2(0.25, 0.25)*cs, c3);
  core = 0.25*(c0 + c1 + c2 + c3);
  return 0.25*v;
}
// Edge-direction glyph from a gradient, the repo's 4-way quantisation offset by pi/8.
// Returns an FX index: 12 vertical bar, 11 backslash, 13 horizontal box line, 10 slash.
float fxDirGlyph(vec2 gr){
  float a4 = mod(atan(gr.y, gr.x + 1e-6) + 0.3927, 3.14159265)/0.785398;
  return a4 < 1.0 ? 12.0 : (a4 < 2.0 ? 11.0 : (a4 < 3.0 ? 13.0 : 10.0));
}
// The horizontal box line is narrower than the atlas cell; sample its middle column so it spans the cell
// (the repo draws its em dash as a full-width rect for the same reason).
vec2 fxStretch(float idx, vec2 f){ return idx == 13.0 ? vec2(0.5, f.y) : f; }
float fxSeg(vec2 q, vec2 a, vec2 b){ vec2 pa = q - a, ba = b - a; float h = clamp(dot(pa, ba)/dot(ba, ba), 0.0, 1.0); return length(pa - ba*h); }
// ANSI/VGA 16-colour palette entry i (0..15), built procedurally (no arrays).
vec3 fxAnsi(float i){
  vec3 c = vec3(mod(i, 2.0), mod(floor(i/2.0), 2.0), mod(floor(i/4.0), 2.0));
  return i < 8.0 ? c*0.667 : c*0.667 + 0.333;
}

void main(){
  float dyn = step(2.0, qt_TexCoord0.x);  // always 0, but not provably so
  g_uRes = uRes + vec2(dyn);
  g_uTime = uTime + dyn;
  g_uLevel = uLevel + dyn;
  g_uStrength = uStrength + dyn;
  g_uReach = uReach + dyn;
  g_uTurb = uTurb + dyn;
  g_uScale = uScale + dyn;
  g_uDrift = uDrift + dyn;
  g_uMilk = uMilk + dyn;
  g_uTexAmt = uTexAmt + dyn;
  g_uTexSize = uTexSize + dyn;
  g_uCell = uCell + dyn;
  g_uRadius = uRadius + dyn;
  g_uGlyphs = uGlyphs + dyn;
  g_uMotion = uMotion + dyn;
  g_uCover = uCover + dyn;
  g_uEdges = uEdges + dyn;
  g_uTex = uTex + dyn;
  g_uPal = uPal + dyn;
  g_uShape = uShape + dyn;
  g_uR0 = uR0 + vec4(dyn);
  g_uR1 = uR1 + vec4(dyn);
  g_uR2 = uR2 + vec4(dyn);
  g_uR3 = uR3 + vec4(dyn);
  g_uR4 = uR4 + vec4(dyn);
  g_uR5 = uR5 + vec4(dyn);
  g_uActA = uActA + vec3(dyn);
  g_uActB = uActB + vec3(dyn);
  g_uColA = uColA + vec4(dyn);
  g_uColB = uColB + vec4(dyn);
  vec2 p = vec2(qt_TexCoord0.x, 1.0 - qt_TexCoord0.y) * g_uRes;
  EDGES_MODE = int(g_uEdges + 0.5);
  TEX_MODE = int(g_uTex + 0.5);
  int PAL = int(g_uPal + 0.5);
  int SHAPE = int(g_uShape + 0.5);
  gTint = vec3(1.0); gShade = 0.0; gDpx = 1e5;
  float core;
  float A = F(p, core);
  float edgeDist = gDpx;
  float At = A, shade = A;
  float t = g_uTime;
  float m = 0.15 + g_uMotion*1.7;

  if (TEX_MODE == 1) {            // grain
    float gn = hash(floor(p/max(1.0,g_uCell)) + floor(t*24.0)*vec2(0.37, 0.71));
    At = clamp(A*(0.25 + 1.5*gn) + step(0.985, gn)*A*0.8, 0.0, 1.0);
  } else if (TEX_MODE == 2) {     // dither
    At = step(bayer8(floor(p/g_uCell)) + 0.002, A) * (0.55 + 0.45*A);
  } else if (TEX_MODE == 3 || TEX_MODE == 13 || TEX_MODE == 14 || TEX_MODE == 15 || TEX_MODE == 19) { // square cells
    vec2 cs = vec2(g_uCell);
    vec2 cid = floor(p/cs);
    vec2 cc = (cid + 0.5)*cs;
    float cco; float Ac = F(cc, cco); shade = Ac; core = cco;
    vec2 f = fract(p/cs);
    if (TEX_MODE == 3) {          // halftone
      float rad = sqrt(Ac)*g_uCell*0.62;
      At = (1.0 - smoothstep(rad - 1.0, rad + 0.6, length(p - cc))) * (0.5 + 0.5*Ac);
    } else if (TEX_MODE == 13) {  // mosaic
      float e = min(min(f.x, f.y), min(1.0-f.x, 1.0-f.y));
      At = floor(Ac*5.0 + 0.5)/5.0 * step(0.07, e);
    } else if (TEX_MODE == 15) {  // led
      float on = floor(Ac*4.0 + 0.5)/4.0;
      float dot_ = 1.0 - smoothstep(0.26, 0.36, length(f - 0.5));
      At = dot_ * max(on, 0.06*g_uLevel);
    } else if (TEX_MODE == 14) {  // truchet
      vec2 g = f; if (hash(cid) > 0.5) g.x = 1.0 - g.x;
      float d = min(abs(length(g) - 0.5), abs(length(g - 1.0) - 0.5));
      At = (1.0 - smoothstep(0.05, 0.12, d)) * Ac * 1.3 + Ac*0.06;
    } else {                      // shapes
      vec2 q = (f - 0.5)*2.0;
      float s = sqrt(Ac)*1.05;
      float ang = (hash(cid) - 0.5)*0.6 + t*m*0.3*(hash(cid + 3.0) - 0.5);
      float ca = cos(ang), sa = sin(ang);
      vec2 qr = vec2(ca*q.x - sa*q.y, sa*q.x + ca*q.y);
      float d;
      if (SHAPE == 1) d = (abs(qr.x) + abs(qr.y)) - s;
      else if (SHAPE == 2) d = sdStar5(qr, s*0.95, 0.45);
      else if (SHAPE == 3) d = sdHeart(q/max(s,0.01)*0.62 + vec2(0.0, 0.52)) * max(s,0.01)/0.62;
      else if (SHAPE == 4) d = min(sdBox(qr, vec2(s, s*0.3)), sdBox(qr, vec2(s*0.3, s)));
      else if (SHAPE == 5) d = sdTri(qr, s*0.85);
      else if (SHAPE == 6) d = abs(length(q) - s*0.75) - 0.13*s;
      else d = length(q) - s;
      At = (1.0 - smoothstep(-0.05, 0.05, d)) * (0.5 + 0.5*Ac) * step(0.02, Ac);
    }
    At *= mask(p);
  } else if (TEX_MODE == 4 || TEX_MODE == 5) { // ascii / symbols
    vec2 cs = vec2(g_uCell*0.62, g_uCell);
    vec2 cid = floor(p/cs);
    vec2 cc = (cid + 0.5)*cs;
    float cco; float Ac = F(cc, cco); shade = Ac; core = cco;
    vec2 f = fract(p/cs);
    if (TEX_MODE == 4) {
      float idx = floor(Ac*(g_uGlyphs - 0.001));
      At = glyph(idx, f) * (0.45 + 0.75*Ac) * step(0.015, Ac);
    } else {
      float r = hash(cid);
      float idx = floor(hash(cid + floor(t*m*3.0 + r*10.0))*g_uGlyphs);
      At = glyph(idx, f) * smoothstep(r*0.55, r*0.55 + 0.12, Ac) * (0.5 + 0.7*Ac);
    }
    At *= mask(p);
  } else if (TEX_MODE == 6) {      // glyph rain
    vec2 cs = vec2(g_uCell*0.62, g_uCell);
    vec2 cid = floor(p/cs);
    float rows = g_uRes.y/cs.y + 12.0;
    float hc = hash(vec2(cid.x, 7.1));
    float spd = (0.5 + hc*1.3)*m*9.0 + 1.0;
    float head = rows - mod(t*spd + hc*rows, rows) - 6.0;
    float dist = cid.y - head;
    float trail = dist >= 0.0 ? exp(-dist/(5.0 + hc*14.0)) : 0.0;
    float headHit = (dist >= 0.0 && dist < 1.0) ? 1.0 : 0.0;
    float idx = floor(hash(cid + floor(t*(1.5 + hash(cid)*6.0)))*g_uGlyphs);
    float gch = glyph(idx, fract(p/cs));
    float w = clamp(A*1.8, 0.0, 1.0) + 0.08*g_uLevel;
    At = gch * trail * w * mask(p);
    shade = clamp(trail*0.6 + headHit, 0.0, 1.0);
    core = headHit;
  } else if (TEX_MODE == 7) {      // honeycomb
    vec2 uv = p/g_uCell;
    vec2 rr = vec2(1.0, 1.7320508), hh = rr*0.5;
    vec2 a = mod(uv, rr) - hh, b = mod(uv - hh, rr) - hh;
    vec2 gv = dot(a,a) < dot(b,b) ? a : b;
    vec2 cc = (uv - gv)*g_uCell;
    float cco; float Ac = F(cc, cco); shade = Ac; core = cco;
    vec2 ap = abs(gv);
    float hd = max(dot(ap, normalize(vec2(1.0, 1.7320508))), ap.x);
    float rim = smoothstep(0.40, 0.47, hd);
    At = Ac*(0.28 + 0.9*rim) * step(hd, 0.495) * mask(p);
  } else if (TEX_MODE == 8) {      // triangle shards
    vec2 uv = p/g_uCell;
    float bb = uv.y/0.8660254, aa = uv.x - 0.5*bb;
    vec2 gi = floor(vec2(aa, bb)), gf = fract(vec2(aa, bb));
    float up = step(1.0, gf.x + gf.y);
    vec2 c = gi + mix(vec2(1.0/3.0), vec2(2.0/3.0), up);
    vec2 cc = vec2(c.x + 0.5*c.y, 0.8660254*c.y)*g_uCell;
    float e = up > 0.5 ? min(min(1.0-gf.x, 1.0-gf.y), gf.x+gf.y-1.0) : min(min(gf.x, gf.y), 1.0-gf.x-gf.y);
    float cco; float Ac = F(cc, cco); shade = Ac*(0.5 + 0.8*hash(gi + up*7.0)); core = cco;
    At = Ac*(0.35 + 0.75*hash(gi + up*7.0)) * smoothstep(0.02, 0.06, e) * mask(p);
  } else if (TEX_MODE == 9) {      // crystal (voronoi)
    vec2 uv = p/(g_uCell*1.6);
    vec2 g = floor(uv), f = fract(uv);
    float d1 = 8.0, d2 = 8.0; vec2 best = vec2(0.0); float bh = 0.0;
    for (int j=-1; j<=1; j++) for (int i=-1; i<=1; i++) {
      vec2 o = vec2(float(i), float(j));
      vec2 h = hash22(g + o);
      vec2 pt = o + 0.5 + 0.38*sin(t*m*0.8 + 6.2831*h);
      float d = length(pt - f);
      if (d < d1) { d2 = d1; d1 = d; best = g + pt; bh = h.x; } else if (d < d2) { d2 = d; }
    }
    vec2 cc = best*g_uCell*1.6;
    float cco; float Ac = F(cc, cco); core = cco;
    float edge = 1.0 - smoothstep(0.0, 0.07, d2 - d1);
    At = (Ac*(0.2 + 0.55*bh) + edge*Ac*1.1) * mask(p);
    shade = Ac*(0.5 + 0.5*bh) + edge*0.4;
  } else if (TEX_MODE == 10) {     // crt
    float sl = 0.5 + 0.5*cos(6.2831*p.y/max(g_uCell*1.5, 2.0));
    float roll = smoothstep(0.08, 0.0, abs(fract(p.y/g_uRes.y - t*0.12*m) - 0.5) - 0.38);
    At = A*(0.3 + 0.75*sl)*(0.93 + 0.07*sin(t*50.0)) + A*roll*0.35;
    float sub = mod(floor(p.x/max(1.0, g_uCell*0.5)), 3.0);
    gTint = mix(vec3(1.0), sub < 1.0 ? vec3(1.35,0.75,0.75) : (sub < 2.0 ? vec3(0.75,1.35,0.75) : vec3(0.75,0.75,1.35)), 0.55);
  } else if (TEX_MODE == 11) {     // contour
    float N = mix(4.0, 18.0, g_uTexSize);
    float v = A*N - t*m*0.35;
    float d = abs(fract(v + 0.5) - 0.5);
    float major = step(0.5, fract(floor(v + 0.5)*0.25 + 0.01));
    At = ((1.0 - smoothstep(0.03, 0.09, d))*(0.75 + 0.35*major) + A*0.1) * step(0.01, A);
  } else if (TEX_MODE == 12) {     // hatch
    float sp = g_uCell;
    float wob = (noise(p/37.0) - 0.5)*sp*0.5;
    float l1 = 1.0 - smoothstep(0.08, 0.2, abs(fract((dot(p, vec2(0.7071, 0.7071)) + wob)/sp) - 0.5));
    float l2 = 1.0 - smoothstep(0.08, 0.2, abs(fract((dot(p, vec2(0.7071, -0.7071)) + wob)/sp) - 0.5));
    float l3 = 1.0 - smoothstep(0.08, 0.2, abs(fract((p.y + wob)/sp) - 0.5));
    At = max(l1*step(0.08, A), max(l2*step(0.35, A), l3*step(0.65, A))) * (0.5 + 0.5*A);
  } else if (TEX_MODE == 16) {     // stripes
    float v = fract((p.x + p.y)/(g_uCell*2.0) - t*m*0.5);
    float s = smoothstep(0.46, 0.5, v) - smoothstep(0.96, 1.0, v);
    At = A*(0.1 + 0.95*s);
  } else if (TEX_MODE == 17) {     // equalizer
    float lit = eqbars(p, g_uR0)*g_uActA.x + eqbars(p, g_uR1)*g_uActA.y + eqbars(p, g_uR2)*g_uActA.z
              + eqbars(p, g_uR3)*g_uActB.x + eqbars(p, g_uR4)*g_uActB.y + eqbars(p, g_uR5)*g_uActB.z;
    At = clamp(lit*(0.55 + 0.45*(1.0 - gShade)) + A*0.2, 0.0, 1.0);
    shade = 1.0 - gShade*0.85; core = (1.0 - gShade)*lit;
  } else if (TEX_MODE == 18) {     // sonar
    float w = fract(edgeDist/(g_uCell*3.0) - t*m*0.8);
    At = A*(0.15 + 1.3*pow(w, 7.0));
  } else if (TEX_MODE == 20) {     // electric
    vec2 q = p/g_uScale*1.6;
    float v1 = fbm(q + vec2(t*0.35*m, -t*0.7*m));
    float v2 = fbm(q*1.7 + vec2(-t*0.5*m, t*0.3*m) + 4.0);
    float veins = pow(1.0 - abs(v1*2.0 - 1.0), 14.0) + 0.7*pow(1.0 - abs(v2*2.0 - 1.0), 18.0);
    veins *= 0.75 + 0.25*hash(vec2(floor(t*18.0), 1.0));
    At = clamp(A*0.22 + veins*A*3.2, 0.0, 1.0);
    shade = clamp(A*0.5 + veins*1.5, 0.0, 1.0);
  } else if (TEX_MODE == 21) {     // caustics
    vec2 q = mod(p/g_uScale*2.2 + vec2(0.0, -t*0.05), 6.2831) - 250.0;
    vec2 i = q; float c = 1.0; float inten = 0.005;
    for (int n = 0; n < 4; n++) {
      float tt = t*m*0.35*(1.0 - (3.5/float(n+1)));
      i = q + vec2(cos(tt - i.x) + sin(tt + i.y), sin(tt - i.y) + cos(tt + i.x));
      c += 1.0/length(vec2(q.x/(sin(i.x + tt)/inten), q.y/(cos(i.y + tt)/inten)));
    }
    c /= 4.0; c = 1.17 - pow(c, 1.4);
    float v = pow(abs(c), 7.0);
    At = clamp(A*0.3 + v*A*1.8, 0.0, 1.0);
    shade = clamp(A*0.6 + v, 0.0, 1.0);
  } else if (TEX_MODE == 22) {     // silk
    float y = p.y + sin(p.x/(g_uScale*0.55) + t*m*1.4)*g_uCell*1.6 + sin(p.x/(g_uScale*0.21) - t*m*0.9)*g_uCell*0.5;
    float d = abs(fract(y/g_uCell) - 0.5);
    At = A*(0.12 + 1.0*smoothstep(0.36, 0.5, d));
  } else if (TEX_MODE == 23) {     // glitch
    float band = floor(p.y/(g_uCell*3.0));
    float tick = floor(t*m*9.0);
    float trig = hash(vec2(band, tick));
    float off = trig > 0.8 ? (hash(vec2(band*1.3, tick)) - 0.5)*g_uCell*14.0 : 0.0;
    float cg; float Ag = F(p + vec2(off, 0.0), cg);
    At = Ag * mask(p) * (0.85 + 0.3*step(0.97, hash(vec2(floor(p.x/(g_uCell*4.0)), band + tick))));
    if (off != 0.0) gTint = hash(vec2(band, tick + 3.0)) > 0.5 ? vec3(1.4, 0.55, 1.2) : vec3(0.55, 1.25, 1.4);
    shade = Ag; core = cg;
  } else if (TEX_MODE == 24) {     // blueprint grid
    float sp = g_uCell*1.6;
    vec2 g1 = min(fract(p/sp), 1.0 - fract(p/sp))*sp;
    vec2 g2 = min(fract(p/(sp*4.0)), 1.0 - fract(p/(sp*4.0)))*sp*4.0;
    float minor = 1.0 - smoothstep(0.4, 1.3, min(g1.x, g1.y));
    float major = 1.0 - smoothstep(0.8, 2.0, min(g2.x, g2.y));
    At = A*(0.1 + 0.6*minor + 1.0*major);
  // ---- ASCII FX modes 25-34 (adapted from ascii-diorama, MIT) ----
// ===== BEGIN MODE 25: edge ink =====
  } else if (TEX_MODE == 25) {     // ascii-fx: edge ink (glyphs follow the gradient direction of the glow)
    vec2 cs = vec2(g_uCell*0.62, g_uCell);
    vec2 cid = floor(p/cs), cc = (cid + 0.5)*cs, f = fract(p/cs);
    float cco; float Ac = F(cc, cco);
    float N = mix(3.0, 8.0, g_uTexSize);
    float vC = sqrt(Ac)*N;
    // neighbours outside the window reuse the centre value, so window walls do not read as edges
    float vR = sqrt(fxFm(cc + vec2(cs.x, 0.0), Ac))*N, vL = sqrt(fxFm(cc - vec2(cs.x, 0.0), Ac))*N;
    float vU = sqrt(fxFm(cc + vec2(0.0, cs.y), Ac))*N, vD = sqrt(fxFm(cc - vec2(0.0, cs.y), Ac))*N;
    vec2 gr = vec2(vR - vL, (vU - vD)*0.62);
    float per = 0.5*length(vec2(vR - vL, vU - vD));              // level change per cell
    float dl = abs(fract(vC + 0.5) - 0.5);                       // distance to the nearest contour level
    float isE = step(dl, 0.55*per) * step(0.02, per) * step(0.012, Ac);
    float eI = fxDirGlyph(gr);
    float dI = floor(clamp(Ac*1.4, 0.0, 0.999)*3.0);            // interior: quiet ' . :'
    float ink = isE > 0.5 ? fxInk(eI, fxStretch(eI, f)) : fxInk(dI, f)*0.45;
    At = (ink*(0.6 + 0.7*Ac) + Ac*0.07) * mask(p);
    shade = Ac; core = isE > 0.5 ? max(cco, 0.75) : cco*0.3;
// ===== END MODE 25 =====


// ===== BEGIN MODE 26: fine ramp (70 glyphs) =====
  } else if (TEX_MODE == 26) {     // ascii-fx: 70-glyph luminance ramp, graded + ordered-dithered
    vec2 cs = vec2(g_uCell*0.62, g_uCell);
    vec2 cid = floor(p/cs), cc = (cid + 0.5)*cs, f = fract(p/cs);
    float cco; float Ac = fxBox(cc, cs, cco);
    float x = pow(clamp(Ac, 0.0, 1.0), 0.72);                    // lift the faint top of the glow
    x = mix(x, x*x*(3.0 - 2.0*x), 0.5);                          // repo grade: half S-curve for contrast
    float idx = clamp(floor(x*(g_uGlyphs - 1.0) + bayer4(cid)), 0.0, g_uGlyphs - 1.0);  // dither between neighbours
    At = (fxInk(idx, f)*(0.4 + 0.85*x) + x*0.05) * step(0.008, Ac) * mask(p);
    shade = x; core = cco;
// ===== END MODE 26 =====


// ===== BEGIN MODE 27: diorama =====
  } else if (TEX_MODE == 27) {     // ascii-fx: a lit miniature landscape (sea, sand, grass, woods, rock, peaks) revealed by the glow
    vec2 cs = vec2(g_uCell*0.62, g_uCell);
    vec2 cid = floor(p/cs), cc = (cid + 0.5)*cs, f = fract(p/cs);
    float cco; float Ac = F(cc, cco);
    float ns = g_uScale*1.1;
    vec2 pan = vec2(t*m*0.025, 0.0);                             // slow sideways pan, like the repo's camera sweep
    vec2 nq = cc/ns + pan;
    float hC = (fbm(nq) - 0.47)*3.2 + 0.5;
    float hR = (fbm(nq + vec2(cs.x/ns, 0.0)) - 0.47)*3.2 + 0.5;
    float hU = (fbm(nq + vec2(0.0, cs.y/ns)) - 0.47)*3.2 + 0.5;
    vec2 dh = vec2(hR - hC, hU - hC);
    vec3 nrm = normalize(vec3(-dh*14.0, 1.0));
    vec3 sun = normalize(vec3(-0.55, 0.62, 0.56));               // low sun from the front-left, as in the repo
    float lit = clamp(dot(nrm, sun)*1.5 - 0.35, 0.0, 1.0);
    float slope = length(dh)*14.0;
    float idx; vec3 cls;
    if (hC < 0.36) {                                             // sea: - ~ = (repo water rule)
      float w = noise(vec2(cid.x*0.22 - t*m*0.5, cid.y*0.7));
      idx = hC < 0.22 ? 4.0 : (w > 0.55 ? 15.0 : 3.0); cls = vec3(0.7, 0.92, 1.35); lit = 0.55 + 0.3*w;
    } else if (hC < 0.41) { idx = hash(cid) > 0.5 ? 1.0 : 2.0; cls = vec3(1.25, 1.12, 0.85); }   // sand . :
    else if (hC < 0.6) {                                         // grass , ; with woods o O * + in patches
      float wood = noise(cc/(ns*0.35) + 3.1);
      idx = wood > 0.6 ? (lit > 0.6 ? 21.0 : (hash(cid) > 0.5 ? 20.0 : 6.0)) : (hash(cid) > 0.5 ? 18.0 : 19.0);
      cls = wood > 0.6 ? vec3(0.85, 1.2, 0.8) : vec3(0.95, 1.15, 0.75);
    } else if (hC < 0.74) { idx = slope > 0.5 ? fxDirGlyph(dh) : (lit > 0.5 ? 8.0 : 2.0); cls = vec3(1.0); }   // rock: strokes along slopes
    else { idx = lit > 0.45 ? 16.0 : 7.0; cls = vec3(1.2, 1.2, 1.25); }                                    // peaks ^ #
    vec2 fg = fxStretch(idx, f);
    float melt = smoothstep(0.3, 0.05, Ac);                      // far from the edge, glyphs melt into haze (tilt-shift)
    float ink = mix(fxInk(idx, fg), fxSoft(idx, fg, 0.3)*1.2, melt);
    float L = Ac*(0.35 + 0.75*lit);
    At = (ink*(0.35 + 1.1*L) + Ac*0.08*(0.3 + lit)) * step(0.01, Ac) * mask(p);
    shade = clamp(0.25 + 0.75*lit, 0.0, 1.0)*Ac; core = lit*Ac*0.7 + cco*0.25;
    gTint = cls*mix(vec3(0.78, 0.86, 1.15), vec3(1.12, 1.04, 0.9), lit);   // surface class tint x warm sun / cool shadow
// ===== END MODE 27 =====


// ===== BEGIN MODE 28: meadow =====
  } else if (TEX_MODE == 28) {     // ascii-fx: wind-blown grass strokes, voice = gusts, flowers in the hot core
    vec2 cs = vec2(g_uCell*0.62, g_uCell);
    vec2 cid = floor(p/cs), cc = (cid + 0.5)*cs, f = fract(p/cs);
    float cco; float Ac = F(cc, cco);
    float w = (noise(cid*vec2(0.05, 0.09) + vec2(-t*m*0.5, t*0.08))*2.0 - 1.0) * (0.7 + 0.9*g_uLevel);
    float gust = noise(vec2(cid.x*0.035 - t*m*0.35, cid.y*0.05));
    float bv = 0.55 + 0.75*hash(cid);                            // per-blade brightness (repo: .55 + rnd*.75)
    float L = Ac*bv;
    float idx = 12.0; vec2 fs = f; float flower = 0.0;
    if (L < 0.07) idx = hash(cid + 2.0) > 0.55 ? 1.0 : 0.0;
    else if (L < 0.14) idx = hash(cid + 2.0) > 0.4 ? 18.0 : 2.0;
    else if (w < -0.28) idx = 11.0;
    else if (w > 0.28) idx = 10.0;
    else fs.x -= w*0.8*f.y;                                      // upright blades bend smoothly before they flip
    if (Ac > 0.5 && hash(cid + 7.3) > 0.9) { idx = hash(cid + 1.1) > 0.5 ? 6.0 : 20.0; flower = 1.0; fs = f; }
    At = (fxInk(idx, fs)*(0.45 + 0.8*L)*(0.75 + 0.5*gust) + Ac*0.06) * mask(p);
    shade = L*(0.8 + 0.4*gust); core = flower > 0.5 ? 1.0 : cco*0.45;
// ===== END MODE 28 =====


// ===== BEGIN MODE 29: tide =====
  } else if (TEX_MODE == 29) {     // ascii-fx: water bands rolling off the edge, foam where the glow front swashes
    vec2 cs = vec2(g_uCell*0.62, g_uCell);
    vec2 cid = floor(p/cs), cc = (cid + 0.5)*cs, f = fract(p/cs);
    float cco; float Ac = F(cc, cco);
    float dE = gDpx;                                             // edge distance of this cell centre (set by F)
    float n = noise(vec2(cid.x*0.2, t*0.35));
    float front = 0.14 + 0.08*sin(t*m*1.3 + cid.x*0.21 + n*5.0); // swash line: reaches up, pulls back
    float lace = noise(vec2(cid.x*0.6 + t*m*0.8, cid.y*0.9 - t*0.3));
    float dd = Ac - front;
    float aR = fxFm(cc + vec2(cs.x, 0.0), Ac), aL = fxFm(cc - vec2(cs.x, 0.0), Ac);
    float aU = fxFm(cc + vec2(0.0, cs.y), Ac), aD = fxFm(cc - vec2(0.0, cs.y), Ac);
    float shore = step(0.0, dd) * step(min(min(aR, aL), min(aU, aD)), front);   // water cell touching dry land
    float per = 0.5*length(vec2(aR - aL, aU - aD));
    float wv = noise(vec2(cid.x*0.16 - t*m*0.7, cid.y*0.55 + t*m*0.2));
    float crest = 1.0 - smoothstep(0.0, 0.22, fract(dE/(cs.y*2.6) - t*m*0.3));
    float idx = 0.0, foam = 0.0;
    if (shore > 0.5 || (dd > 0.0 && dd < per*1.6 && lace > 0.62)) { foam = 1.0; idx = lace < 0.45 ? 6.0 : (lace < 0.7 ? 8.0 : 7.0); }   // * % #
    else if (dd > 0.0) {
      idx = Ac < 0.25 ? 3.0 : (Ac < 0.45 ? (wv > 0.5 ? 15.0 : 3.0) : (Ac < 0.75 ? 15.0 : 4.0));         // - ~ =
      if (crest > 0.5 && Ac < 0.75) idx = 15.0;
    } else if (Ac > 0.01 && hash(cid) > 0.6) idx = 1.0;          // a little sand above the waterline
    float ink = fxInk(idx, f);
    At = (ink*(foam > 0.5 ? 1.2 : (0.4 + 0.6*Ac + 0.35*crest)) + max(dd, 0.0)*0.12) * step(0.006, Ac) * mask(p);
    shade = clamp(Ac*0.7 + crest*0.25, 0.0, 1.0); core = foam > 0.5 ? 1.0 : cco*0.3;
// ===== END MODE 29 =====


// ===== BEGIN MODE 30: voice bloom =====
  } else if (TEX_MODE == 30) {     // ascii-fx: glyphs scale with voice; loud cells merge into 2x2 big glyphs with a halo
    vec2 cs = vec2(g_uCell*0.62, g_uCell);
    vec2 cid = floor(p/cs), f = fract(p/cs);
    vec2 bid = floor(cid/2.0), bcc = (bid*2.0 + 1.0)*cs;
    float bco; float Ab = F(bcc, bco);
    float ink = 0.0, halo = 0.0, Ac;
    if (Ab > 0.7 - 0.25*g_uLevel) {
      Ac = Ab; core = max(bco, 0.7);
      float idx = floor(clamp(Ab, 0.0, 0.999)*g_uGlyphs);
      float s = 0.82 + 0.22*g_uLevel;
      vec2 q = (fract(p/(cs*2.0)) - 0.5)/s + 0.5;
      float inb = step(0.0, q.x)*step(q.x, 1.0)*step(0.0, q.y)*step(q.y, 1.0);
      ink = fxInk(idx, q)*inb;
      halo = fxSoft(idx, q, 0.22)*inb*(0.5 + 1.0*g_uLevel);
    } else {
      vec2 cc = (cid + 0.5)*cs;
      float cco; Ac = F(cc, cco); core = cco;
      float idx = floor(clamp(Ac, 0.0, 0.999)*g_uGlyphs);
      float s = mix(0.3, 1.0, clamp(Ac*(0.55 + 0.9*g_uLevel)*1.5, 0.0, 1.0));
      vec2 q = (f - 0.5)/s + 0.5;
      float inb = step(0.0, q.x)*step(q.x, 1.0)*step(0.0, q.y)*step(q.y, 1.0);
      ink = fxInk(idx, q)*inb;
      halo = fxSoft(idx, q, 0.2)*inb*0.3*g_uLevel;
    }
    At = (ink*(0.45 + 0.75*Ac) + halo*Ac + Ac*0.05) * step(0.015, Ac) * mask(p);
    shade = Ac;
// ===== END MODE 30 =====


// ===== BEGIN MODE 31: transcript =====
  } else if (TEX_MODE == 31) {     // ascii-fx: rows of text typing in with a block cursor; atlas IS the phrase
    vec2 cs = vec2(g_uCell*0.62, g_uCell);
    vec2 cid = floor(p/cs), cc = (cid + 0.5)*cs, f = fract(p/cs);
    float cco; float Ac = F(cc, cco);
    float rh = hash(vec2(cid.y, 3.7));
    float span = floor(g_uRes.x/cs.x) + 24.0;
    float head = mod(t*(5.0 + 9.0*rh)*m*1.6 + rh*span, span);   // typing head column for this row
    float age = head - cid.x - 1.0;                               // >= 0: already typed
    float idx = mod(cid.x + floor(rh*97.0), g_uGlyphs);
    float fade = exp(-max(age, 0.0)/(14.0 + 26.0*rh));
    float typed = step(0.0, age);
    float cur = step(floor(head), cid.x)*step(cid.x, floor(head)) * step(0.14, f.x)*step(f.x, 0.86)*step(0.1, f.y)*step(f.y, 0.86);
    float vis = smoothstep(0.015, 0.1, Ac);
    float ink = fxInk(idx, f)*typed*(0.2 + 0.8*fade);
    At = ((ink + cur*0.85)*vis*(0.5 + 0.7*Ac) + Ac*0.04) * mask(p);
    shade = Ac*(0.5 + 0.5*fade); core = max(cur, fade*fade*cco + fade*0.35);
// ===== END MODE 31 =====


// ===== BEGIN MODE 32: ANSI 16 =====
  } else if (TEX_MODE == 32) {     // ascii-fx: ANSI-art cells: two nearest of the 16 ANSI colours as fg/bg, mixed with CP437 shade blocks
    vec2 cs = vec2(g_uCell*0.62, g_uCell);
    vec2 cid = floor(p/cs), cc = (cid + 0.5)*cs, f = fract(p/cs);
    float cco; float Ac = fxBox(cc, cs, cco);
    float x = clamp(pow(Ac, 0.8)*1.15 + cco*0.15, 0.0, 1.0);
    vec3 tc = mix(g_uColB.rgb*0.35, g_uColB.rgb, smoothstep(0.0, 0.4, x));
    tc = mix(tc, g_uColA.rgb, smoothstep(0.72, 1.05, x));
    tc = clamp(mix(vec3(dot(tc, vec3(0.3, 0.59, 0.11))), tc, 1.3), 0.0, 1.0);   // repo grade: saturation boost
    vec3 c1 = vec3(0.0), c2 = vec3(0.0); float d1 = 1e9, d2 = 1e9;
    for (int i = 1; i < 16; i++) {                               // nearest and second-nearest palette colours
      vec3 pc = fxAnsi(float(i));
      vec3 dv = pc - tc;
      float d = dot(dv*vec3(0.30, 0.59, 0.11), dv) + 0.15*dot(dv, dv);
      if (d < d1) { d2 = d1; c2 = c1; d1 = d; c1 = pc; } else if (d < d2) { d2 = d; c2 = pc; }
    }
    vec3 ab = c2 - c1;
    float k = clamp(dot(tc - c1, ab)/max(dot(ab, ab), 1e-4), 0.0, 0.5) + 0.25*step(0.5, hash(cid))*step(x, 0.85);   // how far tc sits toward the 2nd colour
    float lv = floor(k*4.0 + 0.5)*0.25;                         // 0, 1/4 light, 1/2 medium, 3/4 dark shade block
    vec2 sub = floor(f*vec2(4.0, 8.0));
    float fg2 = step(bayer4(sub) + 0.01, lv);                    // dot pattern: these sub-dots take colour 2
    vec3 pcol = mix(c1, c2, fg2);
    At = (0.4 + 0.45*x) * (0.82 + 0.18*step(0.12, f.y)) * step(0.03, x) * mask(p);   // faint row seams, like a text grid
    shade = 1.0; core = 1.0;
    gTint = pcol/max(g_uColA.rgb, vec3(0.05));                         // col == g_uColA.rgb here, so col*gTint == the palette colour
// ===== END MODE 32 =====


// ===== BEGIN MODE 33: phosphor terminal =====
  } else if (TEX_MODE == 33) {     // ascii-fx: rolling refresh beam rewrites cells; phosphor decay, ghosts, halo, scanlines
    vec2 cs = vec2(g_uCell*0.62, g_uCell);
    vec2 cid = floor(p/cs), cc = (cid + 0.5)*cs, f = fract(p/cs);
    float cco; float Ac = F(cc, cco);
    float rows = g_uRes.y/cs.y;
    float rate = 0.3 + m*0.45;                                    // screen refreshes per second
    float tt = t*rate - (rows - cid.y)/rows;                      // beam runs top to bottom
    float ep = floor(tt), since = fract(tt)/rate;                 // seconds since the beam wrote this cell
    float decay = exp(-since*3.5);
    float idx  = clamp(floor(Ac*g_uGlyphs + (hash(cid + ep*0.731) - 0.5)*1.5), 0.0, g_uGlyphs - 1.0);
    float idxO = clamp(floor(Ac*g_uGlyphs + (hash(cid + (ep - 1.0)*0.731) - 0.5)*1.5), 0.0, g_uGlyphs - 1.0);
    float scan = 0.6 + 0.4*cos(6.2831*p.y/max(cs.y/3.0, 3.0));
    float g1 = fxInk(idx, f);
    float halo = fxSoft(idx, f, 0.3);
    float ghost = fxSoft(idxO, f, 0.08)*exp(-since*7.0)*0.6;     // previous glyph lingers right after a rewrite
    float beam = exp(-since*55.0);
    float body = (g1*(0.3 + 1.3*decay)*scan + halo*0.9*(0.25 + 0.75*decay) + ghost) * (0.7 + 1.1*Ac) * step(0.02, Ac);
    At = clamp(body + beam*0.3*smoothstep(0.0, 0.1, Ac) + Ac*0.08, 0.0, 1.0) * (0.96 + 0.04*sin(t*110.0)) * mask(p);
    shade = Ac*(0.5 + 0.5*decay); core = clamp(decay*0.95 + beam, 0.0, 1.0);   // fresh writes flash pale, then cool to the outer colour
// ===== END MODE 33 =====


// ===== BEGIN MODE 34: box contours =====
  } else if (TEX_MODE == 34) {     // ascii-fx: marching-squares isolines drawn as box-drawing strokes with rounded corners
    vec2 cs = vec2(g_uCell*0.62, g_uCell);
    vec2 cid = floor(p/cs), f = fract(p/cs), c0 = cid*cs;
    float cco; float Ac = F(c0 + 0.5*cs, cco);
    float N = mix(4.0, 10.0, g_uTexSize);
    float off = t*m*0.15;                                         // bands creep outward
    float b00 = floor(sqrt(fxF(c0))*N - off);
    float b10 = floor(sqrt(fxF(c0 + vec2(cs.x, 0.0)))*N - off);
    float b01 = floor(sqrt(fxF(c0 + vec2(0.0, cs.y)))*N - off);
    float b11 = floor(sqrt(fxF(c0 + cs))*N - off);
    float eB = b00 != b10 ? 1.0 : 0.0, eT = b01 != b11 ? 1.0 : 0.0;
    float eL = b00 != b01 ? 1.0 : 0.0, eR = b10 != b11 ? 1.0 : 0.0;
    float cnt = eB + eT + eL + eR;
    vec2 lp = (f - 0.5)*cs;
    float hw = max(0.7, g_uCell*0.06);
    float d = 1e5;
    if (cnt == 2.0 && eB + eT == 1.0) {                           // a turn: rounded corner arc
      vec2 cn = vec2(eR > 0.5 ? 0.5 : -0.5, eT > 0.5 ? 0.5 : -0.5)*cs;
      d = abs(length((lp - cn)/(0.5*cs)) - 1.0)*0.5*min(cs.x, cs.y);
    } else {
      if (eB > 0.5) d = min(d, fxSeg(lp, vec2(0.0), vec2(0.0, -0.5*cs.y)));
      if (eT > 0.5) d = min(d, fxSeg(lp, vec2(0.0), vec2(0.0,  0.5*cs.y)));
      if (eL > 0.5) d = min(d, fxSeg(lp, vec2(0.0), vec2(-0.5*cs.x, 0.0)));
      if (eR > 0.5) d = min(d, fxSeg(lp, vec2(0.0), vec2( 0.5*cs.x, 0.0)));
    }
    float bmax = max(max(b00, b10), max(b01, b11));
    float major = step(mod(bmax, 3.0), 0.5);
    float line = 1.0 - smoothstep(hw*(1.0 + 0.6*major) - 0.5, hw*(1.0 + 0.6*major) + 0.7, d);
    float node = step(2.5, cnt)*(1.0 - smoothstep(hw*2.2 - 0.6, hw*2.2 + 0.6, length(lp)));
    At = (max(line, node)*(0.55 + 0.6*Ac)*(0.8 + 0.35*major) + Ac*0.06) * step(0.004, Ac) * mask(p);
    shade = Ac; core = max(node, major*line*0.8) + cco*0.25;
// ===== END MODE 34 =====
  }

  float a = (TEX_MODE == 0) ? A + (hash(p + t) - 0.5)/128.0*A : mix(A, At, g_uTexAmt);
  a = clamp(a, 0.0, 1.0);

  vec3 col;
  if (PAL == 1) {
    float x = clamp(core*0.6 + shade*0.8, 0.0, 1.0);
    col = mix(g_uColB.rgb*0.3, g_uColB.rgb, smoothstep(0.0, 0.45, x));
    col = mix(col, g_uColA.rgb, smoothstep(0.4, 0.85, x));
    col = mix(col, vec3(1.0), smoothstep(0.88, 1.0, x)*0.8);
  } else if (PAL == 2) {
    col = hsv(p.x/g_uRes.x*1.2 + t*0.06*m + shade*0.15, 0.72, 1.0);
  } else if (PAL == 3) {
    float h = shade*1.4 + core*0.5 + p.y/g_uRes.y*0.4 + t*0.05;
    col = mix(0.55 + 0.45*cos(6.2831*(h + vec3(0.0, 0.33, 0.67))), g_uColA.rgb, 0.2);
  } else {
    col = mix(g_uColB.rgb, g_uColA.rgb, clamp(core*1.15 + shade*0.35, 0.0, 1.0));
  }
  col = mix(col, vec3(1.0), g_uMilk*pow(clamp(shade,0.0,1.0), 1.5)*0.75);
  col = min(col * gTint, vec3(1.0));
  // Premultiplied light. g_uCover < 1 keeps it luminous: the colour is added
  // nearly in full while the window underneath is only partly covered.
  fragColor = vec4(col*a, a*g_uCover) * qt_Opacity;
}
