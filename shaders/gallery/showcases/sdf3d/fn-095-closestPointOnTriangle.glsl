#version 300 es
// vec3 closestPointOnTriangle(vec3 p, vec3 a, vec3 b, vec3 c) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-095-closestPointOnTriangle
precision highp float;
precision highp int;
precision mediump sampler3D;
uniform vec3 iResolution;
uniform float iTime;
uniform float iTimeDelta;
uniform float iFrameRate;
uniform int iFrame;
uniform vec4 iMouse;
uniform vec4 iDate;
uniform float iChannelTime[4];
uniform vec3 iChannelResolution[4];
uniform highp sampler2D iChannel0;
uniform highp sampler2D iChannel1;
uniform highp sampler2D iChannel2;
uniform highp sampler2D iChannel3;
out vec4 st_FragColor;
// Amber chord
// @render time=1.41
#define AA 3  // samples per axis

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;

// ---- shader-skills library: hash ----
// PCG-style 1D integer hash.
uint pcgHash(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}
// 3D integer hash, three decorrelated outputs.
uvec3 pcg3d(uvec3 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return v;
}
// Map a uint to [0,1) using the top 24 bits, so the result can never round up to 1.0.
float uintToUnit(uint h) { return float(h >> 8u) * (1.0 / 16777216.0); }
vec2 uintToUnit(uvec2 h) { return vec2(h >> 8u) * (1.0 / 16777216.0); }
vec3 uintToUnit(uvec3 h) { return vec3(h >> 8u) * (1.0 / 16777216.0); }
vec4 uintToUnit(uvec4 h) { return vec4(h >> 8u) * (1.0 / 16777216.0); }
// Random float in [0,1) for an integer-valued 2D input.
float hash12(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p)));
    return uintToUnit(pcgHash(q.x + pcgHash(q.y)));
}
// Random float in [0,1) for an integer-valued 3D input.
float hash13(vec3 p) {
    uvec3 q = uvec3(ivec3(floor(p)));
    return uintToUnit(pcgHash(q.x + pcgHash(q.y + pcgHash(q.z))));
}
// Random vec2 in [0,1)^2 for an integer-valued 2D input.
vec2 hash22(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x2545u))).xy;
}
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 hash33(vec3 p) { return uintToUnit(pcg3d(uvec3(ivec3(floor(p))))); }

// ---- shader-skills library: noise ----
// Quintic fade 6t^5 - 15t^4 + 10t^3: C2-continuous interpolation weights for lattice noise.
vec2 quinticFade(vec2 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
vec3 quinticFade(vec3 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
// Derivative of quinticFade: 30 t^2 (t - 1)^2.
vec2 quinticFadeDeriv(vec2 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
vec3 quinticFadeDeriv(vec3 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
// 2D value noise with analytic derivatives. Returns vec3(value, d/dx, d/dy).
vec3 valueNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = quinticFade(f), du = quinticFadeDeriv(f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    float k1 = b - a, k2 = c - a, k3 = a - b - c + d;
    return vec3(a + k1 * u.x + k2 * u.y + k3 * u.x * u.y,
                du * vec2(k1 + k3 * u.y, k2 + k3 * u.x));
}
// 2D value noise.
float valueNoise(vec2 p) { return valueNoiseD(p).x; }
// 3D value noise.
float valueNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f);
    return mix(mix(mix(hash13(i + vec3(0, 0, 0)), hash13(i + vec3(1, 0, 0)), u.x),
                   mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), u.x), u.y),
               mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), u.x),
                   mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), u.x), u.y), u.z);
}
// Unit gradient for a 2D lattice point.
vec2 latticeGradient(vec2 cell) {
    float a = TAU * hash12(cell);
    return vec2(cos(a), sin(a));
}
// 2D gradient (Perlin-style) noise with analytic derivatives. Returns vec3(value, d/dx, d/dy). Gradient noise has less grid-aligned blockiness than value noise. Prefer it for fBm.
vec3 gradientNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec2 ga = latticeGradient(i);
    vec2 gb = latticeGradient(i + vec2(1.0, 0.0));
    vec2 gc = latticeGradient(i + vec2(0.0, 1.0));
    vec2 gd = latticeGradient(i + vec2(1.0, 1.0));
    float va = dot(ga, f);
    float vb = dot(gb, f - vec2(1.0, 0.0));
    float vc = dot(gc, f - vec2(0.0, 1.0));
    float vd = dot(gd, f - vec2(1.0, 1.0));
    float k = va - vb - vc + vd;
    float value = va + u.x * (vb - va) + u.y * (vc - va) + u.x * u.y * k;
    vec2 deriv = ga + u.x * (gb - ga) + u.y * (gc - ga) + u.x * u.y * (ga - gb - gc + gd)
               + du * (vec2(vb - va, vc - va) + u.yx * k);
    return vec3(value, deriv);
}
// 2D gradient noise.
float gradientNoise(vec2 p) { return gradientNoiseD(p).x; }
// Dot product of a hashed 3D gradient with the offset to its lattice corner.
float latticeGradDot(vec3 cell, vec3 corner, vec3 f) {
    vec3 g = hash33(cell + corner) * 2.0 - 1.0;
    return dot(g, f - corner);
}
// 3D gradient noise.
float gradientNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f);
    return mix(mix(mix(latticeGradDot(i, vec3(0, 0, 0), f), latticeGradDot(i, vec3(1, 0, 0), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 0), f), latticeGradDot(i, vec3(1, 1, 0), f), u.x), u.y),
               mix(mix(latticeGradDot(i, vec3(0, 0, 1), f), latticeGradDot(i, vec3(1, 0, 1), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 1), f), latticeGradDot(i, vec3(1, 1, 1), f), u.x), u.y), u.z);
}
// 3D gradient noise with analytic derivatives. Returns vec4(value, d/dx, d/dy, d/dz); value equals gradientNoise(p). The trilinear blend is expanded as a polynomial in the fade weights, so the gradient is the same blend of the corner gradients plus the chain-rule term of the fade.
vec4 gradientNoiseD(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec3 g000 = hash33(i) * 2.0 - 1.0;
    vec3 g100 = hash33(i + vec3(1, 0, 0)) * 2.0 - 1.0;
    vec3 g010 = hash33(i + vec3(0, 1, 0)) * 2.0 - 1.0;
    vec3 g110 = hash33(i + vec3(1, 1, 0)) * 2.0 - 1.0;
    vec3 g001 = hash33(i + vec3(0, 0, 1)) * 2.0 - 1.0;
    vec3 g101 = hash33(i + vec3(1, 0, 1)) * 2.0 - 1.0;
    vec3 g011 = hash33(i + vec3(0, 1, 1)) * 2.0 - 1.0;
    vec3 g111 = hash33(i + vec3(1, 1, 1)) * 2.0 - 1.0;
    float v000 = dot(g000, f);
    float v100 = dot(g100, f - vec3(1, 0, 0));
    float v010 = dot(g010, f - vec3(0, 1, 0));
    float v110 = dot(g110, f - vec3(1, 1, 0));
    float v001 = dot(g001, f - vec3(0, 0, 1));
    float v101 = dot(g101, f - vec3(1, 0, 1));
    float v011 = dot(g011, f - vec3(0, 1, 1));
    float v111 = dot(g111, f - vec3(1, 1, 1));
    // value = v000 + kx u.x + ky u.y + kz u.z + kxy u.x u.y + kyz u.y u.z + kzx u.z u.x + kxyz u.x u.y u.z
    float kx = v100 - v000, ky = v010 - v000, kz = v001 - v000;
    float kxy = v000 - v100 - v010 + v110;
    float kyz = v000 - v010 - v001 + v011;
    float kzx = v000 - v100 - v001 + v101;
    float kxyz = -v000 + v100 + v010 - v110 + v001 - v101 - v011 + v111;
    float value = v000 + kx * u.x + ky * u.y + kz * u.z
                + kxy * u.x * u.y + kyz * u.y * u.z + kzx * u.z * u.x + kxyz * u.x * u.y * u.z;
    vec3 grad = g000 + (g100 - g000) * u.x + (g010 - g000) * u.y + (g001 - g000) * u.z
              + (g000 - g100 - g010 + g110) * u.x * u.y
              + (g000 - g010 - g001 + g011) * u.y * u.z
              + (g000 - g100 - g001 + g101) * u.z * u.x
              + (-g000 + g100 + g010 - g110 + g001 - g101 - g011 + g111) * u.x * u.y * u.z
              + du * vec3(kx + kxy * u.y + kzx * u.z + kxyz * u.y * u.z,
                          ky + kxy * u.x + kyz * u.z + kxyz * u.x * u.z,
                          kz + kyz * u.y + kzx * u.x + kxyz * u.x * u.y);
    return vec4(value, grad);
}
const int FBM_MAX_OCTAVES = 12;
// Fractional Brownian motion over 2D gradient noise. Each octave is rotated to hide lattice alignment. persistence 0.5 is the classic look (H = 1). Lower is smoother, higher is rougher.
float fbm(vec2 p, int octaves, float lacunarity, float persistence) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return 1.4 * sum / max(norm, 1e-8);
}
// 2D fBm with the usual defaults (lacunarity 2.01 so octave peaks never re-align, persistence 0.5).
float fbm(vec2 p, int octaves) { return fbm(p, octaves, 2.01, 0.5); }
// fBm over 3D gradient noise.
float fbm(vec3 p, int octaves, float lacunarity, float persistence) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / max(norm, 1e-8);
}

// ---- shader-skills library: sdf3d ----
// Closest point on 3D triangle (a, b, c) to query point p using Voronoi-region barycentric projection. Handles degenerate triangles safely without division by zero.
vec3 closestPointOnTriangle(vec3 p, vec3 a, vec3 b, vec3 c) {
    vec3 ab = b - a;
    vec3 ac = c - a;
    vec3 ap = p - a;
    float d1 = dot(ab, ap);
    float d2 = dot(ac, ap);
    if (d1 <= 0.0 && d2 <= 0.0) return a;

    vec3 bp = p - b;
    float d3 = dot(ab, bp);
    float d4 = dot(ac, bp);
    if (d3 >= 0.0 && d4 <= d3) return b;

    float vc = d1 * d4 - d3 * d2;
    if (vc <= 0.0 && d1 >= 0.0 && d3 <= 0.0) {
        float v = d1 / max(d1 - d3, 1e-12);
        return a + v * ab;
    }

    vec3 cp = p - c;
    float d5 = dot(ab, cp);
    float d6 = dot(ac, cp);
    if (d6 >= 0.0 && d5 <= d6) return c;

    float vb = d5 * d2 - d1 * d6;
    if (vb <= 0.0 && d2 >= 0.0 && d6 <= 0.0) {
        float w = d2 / max(d2 - d6, 1e-12);
        return a + w * ac;
    }

    float va = d3 * d6 - d5 * d4;
    if (va <= 0.0 && (d4 - d3) >= 0.0 && (d5 - d6) >= 0.0) {
        float w = (d4 - d3) / max((d4 - d3) + (d5 - d6), 1e-12);
        return b + w * (c - b);
    }

    float denom = 1.0 / max(va + vb + vc, 1e-12);
    float v = vb * denom;
    float w = vc * denom;
    return a + ab * v + ac * w;
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// AgX with the "punchy" look (more contrast and saturation) for stylized art.
vec3 tonemapAgXPunchy(vec3 c) {
    const mat3 inset = mat3(0.842479062253094, 0.0423282422610123, 0.0423756549057051,
                            0.0784335999999992, 0.878468636469772, 0.0784336,
                            0.0792237451477643, 0.0791661274605434, 0.879142973793104);
    const mat3 outset = mat3(1.19687900512017, -0.0528968517574562, -0.0529716355144438,
                             -0.0980208811401368, 1.15190312990417, -0.0980434501171241,
                             -0.0990297440797205, -0.0989611768448433, 1.15107367264116);
    const float minEv = -12.47393, maxEv = 4.026069;
    c = inset * max(c, 0.0);
    c = clamp((log2(max(c, 1e-10)) - minEv) / (maxEv - minEv), 0.0, 1.0);
    vec3 x2 = c * c, x4 = x2 * x2;
    c = 15.5 * x4 * x2 - 40.14 * x4 * c + 31.96 * x4 - 6.868 * x2 * c + 0.4298 * x2 + 0.1191 * c - 0.00232;
    c = pow(max(c, 0.0), vec3(1.35));
    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = luma + 1.4 * (c - luma);
    c = outset * c;
    return pow(max(c, 0.0), vec3(2.2));
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const vec3 A=vec3(0), B=vec3(.86,1.26,0), C=vec3(-.86,1.26,0);
const float rim=.135;
const vec3 V=vec3(0,-.72,.693974);
const mat3 basis=mat3(vec3(1,0,0),vec3(0,.48,.877268),vec3(0,-.877268,.48));
vec3 tip, bend;
vec3 local(vec3 p){return (p-tip)*basis;}
vec3 projectPick(vec3 p){return closestPointOnTriangle(p,A,B,C);}
float shell(vec3 p){
    vec3 q=projectPick(p);
    return length(vec2(max(0.,length(p.xy-q.xy)-rim),p.z))-.031;
}
// Project along the key to the plane of the pick.
float shade(vec3 p){
    vec3 l=vec3(-.91,-.37,1.)*basis;
    vec3 x=local(p);
    float t=-x.z/l.z;
    vec3 h=x+l*t;
    float w=.012+.17*abs(t);
    return mix(1.,.16+.84*smoothstep(rim-w,rim+w,length(h-projectPick(h))),smoothstep(-.08,.04,t));
}
float bell(float x){return exp(-x*x);}
vec3 soundboard(vec3 p){
    vec2 h=p.xy+vec2(1.12,-.41);
    float r=length(h);
    float y=p.y+.026*valueNoise(p.xy*1.2)+.005*p.x;
    float g=valueNoise(vec2(.83*p.x,y*53.));
    float fiber=valueNoise(vec2(7.*p.x,181.*y));
    float ring=y*92.+valueNoise(vec2(.36*p.x,22.*y))*3.;
    float late=pow(.5+.5*cos(ring),6.);
    vec3 wood=vec3(.54,.224,.087)*(.42+.56*g+.31*fiber-.29*late);
    if(r<1.67){
        // Intersect the exposed end grain below the soundboard.
        float wall=(sqrt(max(0.,1.67*1.67-h.x*h.x))-h.y)*V.z/(-V.y);
        if(wall>.086) return vec3(.007,.003,.002)*(1.+2.*bell((r-1.4)*7.));
        float cut=valueNoise(vec2(h.x*149.,wall*36.));
        return vec3(.32,.107,.035)*(.51+.72*cut)*exp(-25.*wall)*shade(p);
    }
    if(r<1.682) wood*=1.6;
    float k=abs(r-1.96);
    if(k<.167) wood=vec3(.029,.009,.004)*(.65+fiber);
    if(abs(k-.139)<.009||abs(k-.102)<.006||abs(k-.078)<.005) wood=vec3(.91,.62,.32)*(.57+.61*g);
    if(k<.069){
        float a=atan(h.y,h.x);
        float b=abs(fract(a*24.82817)-.5);
        float pearl=fbm(p.xy*39.,3);
        vec3 nacre=mix(vec3(.043,.24,.24),vec3(.92,.76,.48),smoothstep(-.27,.22,pearl+.16*sin(a*40.)));
        wood=mix(nacre,vec3(.028,.012,.009),smoothstep(.36,.435,b+k*6.));
    }
    float lit=shade(p);
    float restY=p.y-.46*.37;
    float dist=abs(mod(restY,.39)-.195);
    if(abs(restY+.195)<.195){
        float falloff=1.-.08*max(0.,abs(p.x-.46*.91-tip.x)-.16);
        dist=abs(restY+.195-(bend.y+.37*bend.z)*falloff);
    }
    if(abs(p.y-.46*.37)<1.16) lit*=1.-.63*bell(dist*17.);
    float window=bell((p.x+1.78+p.y*.43)*1.52);
    return (wood*(.048+lit*1.34)+vec3(.19,.25,.35)*window*(.6+.55*fiber))*exp(-.23*dot(p.xy,p.xy));
}
float stroke(float x,float w){return 1.-smoothstep(w,w+.003,abs(x));}
// Gilt rising sun over engraved peaks
float foil(vec2 p){
    vec2 v=p-vec2(0,.855);
    float d=length(v);
    float mask=stroke(d-.276,.003)+stroke(d-.296,.001);
    if(d<.273){
        float a=0.;
        if(d>.01) a=atan(v.y,v.x);
        float ridge=.036-.82*abs(v.x+.04)+.029*sin(38.*v.x);
        ridge=max(ridge,-.036-.6*abs(v.x-.133));
        float sky=smoothstep(ridge,ridge+.004,v.y);
        float sun=length(v-vec2(0,.056));
        float ray=stroke(sin(19.*a)*d/19.,.0013)*smoothstep(.138,.19,d);
        mask+=sky*(1.-smoothstep(.083,.087,sun)+ray+stroke(sun-.099,.002));
        mask+=stroke(v.y-ridge,.003)+(1.-sky)*stroke(sin((v.y-ridge*.42)*144.),.17)*smoothstep(.03,.09,ridge-v.y);
    }
    return clamp(mask,0.,1.);
}
vec3 resin(vec3 p,vec3 n){
    vec2 s=p.xy*vec2(3.8,4.9);
    vec2 flow=vec2(fbm(s*.84,5),fbm(s+8.,4));
    float m=fbm(s+.94*flow,5);
    float layer=fbm(s*.86+flow+1.2,4);
    float light=smoothstep(-.18,.25,m+.6*layer);
    vec3 w=mix(vec3(.012,.001,.0004),vec3(.34,.052,.009),light*light);
    w+=vec3(1.28,.46,.09)*smoothstep(.21,.55,m+.44*layer);
    float edge=length(p.xy-projectPick(p).xy);
    w*=.69+.5*p.y+.85*smoothstep(.06,.136,edge);
    vec3 R=reflect(-V,n);
    float stripe=p.x+.61+.42*(p.y-1.14)+.43*tip.y+.23*tip.x;
    float card=bell(stripe*6.)+.28*bell((stripe-.17)*26.);
    w*=.32+.68*smoothstep(.272,.31,length(p.xy-vec2(0,.855)));
    float grit=valueNoise(p.xy*174.);
    // Fine scuffs fan out from the playing edge.
    float wear=0.;
    for(int i=0;i<6;i++){
        float f=float(i);
        float x=p.x+(f*.145-.34)*p.y;
        float scratch=valueNoise(vec2(x*213.+f*42.,p.y*6.));
        wear+=smoothstep(.78,.99,scratch);
    }
    wear*=1.-smoothstep(-.05,.37,p.y);
    card+=wear*.41;
    float ink=clamp(foil(p.xy)+stroke(edge-.077,.002),0.,1.);
    vec3 gold=vec3(1.65,.81,.21)*(.33+2.3*bell((p.x+p.y*.64-.56)*9.)+grit*.52);
    w=mix(w,gold,ink);
    vec3 spec=vec3(.57,.76,1.)*(.006+card*.24*(.85+.3*grit))*(1.-ink);
    spec+=vec3(4.,3.3,2.6)*bell((R.z-.88)*21.);
    spec+=vec3(.55,.74,1.)*1.8*bell((R.x+.75)*13.);
    // Warm internal edge return, strongest opposite the key.
    float lip=smoothstep(.12,.164,edge);
    w+=vec3(.57,.135,.016)*lip*(.58+.46*n.x);
    return w+spec;
}
// At the centerline, project the resting wire onto the triangular core,
// expand in-plane by the corner radius, then clear bevel + wire radius.
vec3 contact(float t){
    vec3 rest=local(vec3(tip.x,-.195,0));
    vec3 delta=rest-projectPick(rest);
    delta.xy*=max(0.,1.-rim/max(.00001,length(delta.xy)));
    vec3 offset=basis*(delta*max(0.,(.031+.023)/max(.00001,length(delta))-1.));
    // Free vibration begins as the rounded edge clears the third string.
    float age=max(t-3.09946,0.);
    offset+=basis[2]*.0165*sin(17.*age)*exp(-2.1*age)*(1.-smoothstep(5.7,6.25,t));
    return offset;
}
vec3 shot(vec2 uv,float t){
    tip=vec3(-.08+.095*cos(t),-.195+.32*sin(t),.29+.153*cos(t));
    bend=contact(t);
    uv=1.29*mat2(.97437,-.22495,.22495,.97437)*uv;
    vec3 o=vec3(uv.x,uv.y*V.z,-uv.y*V.y)+vec3(0,0,.99);
    vec3 p=o+V*((-.46-o.z)/V.z);
    vec3 col=soundboard(p);
    float depth=-9.;
    for(int i=0;i<6;i++){
        float f=float(i), y=(f-2.5)*.39,r=.031-.004*f;
        vec3 offset=i==2?bend:vec3(0);
        vec3 center=vec3(o.x,y,0)+offset*(1.-.08*max(0.,abs(o.x-tip.x)-.16));
        float z=dot(center-o,V);
        vec3 b=o+V*z-center;
        if(length(b)<r){
            float h=sqrt(max(0.,r*r-dot(b,b)));
            vec3 n=(b+V*h)/r;
            float a=atan(n.z,n.y);
            if(a<0.) a+=6.2831853;
            float frequency=336.+f*25.;
            float phase=o.x*frequency+a;
            float visible=1.-smoothstep(2.3,4.6,frequency*2.58/iResolution.y);
            float wind=i<4?.71+.29*visible*cos(phase):1.;
            float coil=i<4?.117*visible*sin(phase):0.;
            float panel=bell((o.x+.98-.54*y)*2.2)+.6*bell((o.x-1.46-.28*y)*4.);

            float key=shade(center);
            float hot=bell((a-2.02+coil)*7.);
            float fill=bell((a-3.1)*6.);
            vec3 metal=i<4?vec3(1.,.52,.16):vec3(.73,.84,.95);
            col=metal*(.065+key*(.19+(.76+panel*7.)*hot)+.51*fill)*wind;
            col+=vec3(.78,.88,1.)*hot*key*wind*(.21+panel);
            depth=z+h;
        }
    }
    float u=2.;
    for(int i=0;i<26;i++){
        vec3 q=local(o+u*V);
        float d=shell(q);
        if(d<.0002){
            vec2 e=vec2(.0001,0);
            vec3 n=normalize(vec3(shell(q+e.xyy)-shell(q-e.xyy),shell(q+e.yxy)-shell(q-e.yxy),shell(q+e.yyx)-shell(q-e.yyx)));
            col=resin(q,basis*n);break;
        }
        u-=d;
        if(u<depth||u< -2.) break;
    }
    return tonemapAgXPunchy(col);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 sum=vec3(0);
    for(int i=0;i<AA;i++)for(int j=0;j<AA;j++){
        vec2 uv=(2.*(fragCoord+(vec2(i,j)+.5)/float(AA)-.5)-iResolution.xy)/iResolution.y;
        sum+=shot(uv,6.2831853*fract(iTime/3.));
    }
    fragColor=vec4(linearToSrgb(sum/float(AA*AA))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
