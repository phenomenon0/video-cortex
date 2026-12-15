#version 300 es
// float brickMajorantFetch(sampler2D atlas, ivec3 brick, ivec3 brickDims, int slicesPerRow, int yOffset) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-265-brickMajorantFetch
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

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: volume ----
// Map a 3D lattice index idx in [0, dims - 1] to a 2D texture coordinate packed with slicesPerRow z-slices per row.
ivec2 atlasCoord3D(ivec3 idx, ivec3 dims, int slicesPerRow) {
    ivec3 c = clamp(idx, ivec3(0), dims - 1);
    int sx = c.z % slicesPerRow;
    int sy = c.z / slicesPerRow;
    return ivec2(sx * dims.x + c.x, sy * dims.y + c.y);
}
// Fetch a precomputed brick majorant stored in .r of a 2D atlas starting at row yOffset.
float brickMajorantFetch(sampler2D atlas, ivec3 brick, ivec3 brickDims, int slicesPerRow, int yOffset) {
    return texelFetch(atlas, ivec2(0, yOffset) + atlasCoord3D(brick, brickDims, slicesPerRow), 0).r;
}
// Initialize Amanatides-Woo 3D DDA brick traversal at ray parameter tEnter inside [boxMin, boxMax]. Sets the starting brick index, integer step sign, distance to next brick boundary tNext, and per-axis step tDelta.
void brickDdaInit(vec3 ro, vec3 rd, float tEnter, vec3 boxMin, vec3 boxMax, ivec3 brickDims,
                  out ivec3 brick, out ivec3 stepDir, out vec3 tNext, out vec3 tDelta) {
    vec3 extent = max(boxMax - boxMin, vec3(1e-6));
    vec3 brickSize = extent / vec3(brickDims);
    vec3 pStart = ro + rd * (tEnter + 1e-5);
    vec3 g = clamp((pStart - boxMin) / brickSize, vec3(0.0), vec3(brickDims) - 1e-4);
    brick = clamp(ivec3(floor(g)), ivec3(0), brickDims - 1);
    for (int a = 0; a < 3; a++) {
        float d = rd[a];
        if (abs(d) < 1e-8) {
            stepDir[a] = 1;
            tDelta[a] = 1e20;
            tNext[a] = 1e20;
        } else if (d > 0.0) {
            stepDir[a] = 1;
            float nextPlane = boxMin[a] + float(brick[a] + 1) * brickSize[a];
            tDelta[a] = brickSize[a] / d;
            tNext[a] = max(tEnter, (nextPlane - ro[a]) / d);
        } else {
            stepDir[a] = -1;
            float nextPlane = boxMin[a] + float(brick[a]) * brickSize[a];
            tDelta[a] = -brickSize[a] / d;
            tNext[a] = max(tEnter, (nextPlane - ro[a]) / d);
        }
    }
}
// Advance the 3D DDA state by one brick across the nearest exit plane.
void brickDdaStep(inout ivec3 brick, ivec3 stepDir, inout vec3 tNext, vec3 tDelta) {
    if (tNext.x <= tNext.y && tNext.x <= tNext.z) {
        brick.x += stepDir.x;
        tNext.x += tDelta.x;
    } else if (tNext.y <= tNext.z) {
        brick.y += stepDir.y;
        tNext.y += tDelta.y;
    } else {
        brick.z += stepDir.z;
        tNext.z += tDelta.z;
    }
}

// ---- shader ----
// R8 layout 16 x 13. Row 0 reserved. Each hex digit stores R/17, LSB first.
const uint rows[26] = uint[26](
 0u,0u,
 0u,0x000ff000u,
 0u,0x00eeee00u,
 0x00066000u,0x00dddd00u,
 0x00666600u,0x0abbbba0u,
 0x05555550u,0x08999980u,
 0x34444443u,0x67888876u,
 0x000ff000u,0u,
 0x00eeee00u,0u,
 0x00dddd00u,0x00066000u,
 0x0abbbba0u,0x00666600u,
 0x08999980u,0x05555550u,
 0x67888876u,0x34444443u);
const ivec3 dims = ivec3(8,6,4);
float boundAt(ivec3 b) {
    if(all(equal(textureSize(iChannel0,0),ivec2(16,13))))
        return brickMajorantFetch(iChannel0,b,dims,2,1);
    ivec2 q=atlasCoord3D(b,dims,2)+ivec2(0,1);
    return float((rows[q.y*2+q.x/8] >> uint(4*(q.x%8))) & 15u)/15.0;
}
// Vespers • @render time=1.2
const vec2 origin=vec2(-.31,-.36);
const float radius=.192;
const float wind=.47;
const float smokeLight=1.35;

vec3 sanctuary(vec2 p,float a){
    vec3 c=vec3(.0016,.0033,.006);
    vec2 q=p-vec2(.57,.75);
    c+=vec3(.032,.103,.132)*exp(-1.45*dot(q,q));
    c*=.64+.36*cos(6.*p.x-1.32*p.y+.3*sin(8.*p.x));
    for(int i=0;i<24;i++){
        vec2 r=hash22(vec2(i,7));
        float side=i<13?-1.:1.;
        vec2 d=p-vec2(side*(1.04+.87*r.x),-.58+1.55*r.y);
        float b=.06+.167*hash12(vec2(i,4));
        float l=length(d*vec2(1.16,1.)) / b;
        float flame=.84+.16*sin(a*2.+r.y*52.+sin(a));
        c+=vec3(1.,.37,.093)*flame*pow(r.y,3.)*(.11*exp(-l*l*.24)+
           (.23+.13*l*l)*(1.-smoothstep(.79,1.14,l)));
    }
    return c;
}

// The atlas lives in a frame following the plume. Horizontal bending
// translates an entire depth ray, leaving its z distances unchanged.
vec3 plume(vec2 uv,float a,vec3 bg){
    float h=uv.y-origin.y-.155;
    if(h<=0. || h>=1.5)return bg;
    float wave=7.6*h-a;
    float x=uv.x-origin.x+.052-wind*h*h-h*(.115*sin(wave)+.023*sin(15.*h-2.*a));
    float width=.045+.432*h;
    if(abs(x)>=width)return bg;
    vec3 ro=vec3(x,h,-.4),rd=vec3(0,0,1);
    ivec3 b,dir;
    vec3 next,delta;
    brickDdaInit(ro,rd,0.,vec3(-.8,0,-.4),vec3(.8,1.5,.4),dims,b,dir,next,delta);
    vec2 flow=vec2(x/width,wave);
    vec2 loop=vec2(cos(a),sin(a));
    float n=fbm(vec2(x,h)*vec2(6.,4.)+.39*loop,5);
    float f=fbm(vec2(x,h)*vec2(14.,7.)+.25*loop.yx,4);
    vec2 v=vec2(flow.x-.24*sin(wave),sin(wave-.83)*.61);
    float spin=3.82*smoothstep(.14,.68,h)*exp(-6.*dot(v,v));
    float u=flow.x+.17*n+.056*f+dot(v,vec2(cos(spin)-1.,sin(spin)));
    float depth=.045+.23*h;
    float veil=1.-smoothstep(.58,1.,abs(flow.x));
    float tau=0., t=0.;
    for(int j=0;j<4;j++){
        float m=boundAt(b);
        if(m>0.){
            int count=int(floor(36.*m+.5))+34;
            float dt=(next.z-t)/float(count);
            for(int k=0;k<70;k++){
                if(k>=count)break;
                float z=(t+(float(k)+.5)*dt-.4)/depth;
                float s=u+.32*sin(wave+z*2.+n)+.14*sin(z*4.2-wave+f);
                float edge=1.-smoothstep(.6,1.,abs(z));
                // Taper the outer depth slabs before their narrower x support ends.
                float limit=.20+.20*smoothstep(.75,1.,h);
                edge*=1.-smoothstep(.155,.20,abs(z)*depth)*smoothstep(limit-.08,limit,abs(x));
                float sheet=.09*exp(-10.*s*s)+.63*exp(-490.*s*s)
                          +.28*exp(-410.*(s-.18)*(s-.18));
                // Continuous density cap within each precomputed bound.
                float fall=exp(-.91*h)*(1.-.56*z*z);
                tau+=dt*min(m,edge*sheet*fall*veil);
            }
        }
        t=next.z;
        brickDdaStep(b,dir,next,delta);
    }
    vec3 light=vec3(.44,.76,1.)*smokeLight+vec3(5.,.66,.066)*exp(-11.*h);
    return mix(bg,light,1.-exp(-tau*1.95/depth));
}

// Distances to the two nearest fracture nuclei, with cell-specific height.
vec2 fault(vec2 p){
    vec2 id=floor(p);
    float d=8.,e=8.,seed=0.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 cell=id+vec2(i,j);
        vec2 r=hash22(cell);
        vec2 q=cell-p+.13+.74*r;
        float l=dot(q,q);
        if(l<d){e=d;d=l;seed=r.x;}else e=min(l,e);
    }
    return vec2(sqrt(e)-sqrt(d),seed);
}

vec3 bark(vec2 p,float a,vec3 c){
    float ash=smoothstep(.018,.135,p.x);
    float lump=fbm(p*19.,4);
    float rad=radius+.006*lump+ash*(.031*lump+.008*sin(25.*p.x)-.013);
    float y=clamp(p.y/rad,-1.,1.);
    float z=sqrt(max(0.,1.-y*y));
    float end=p.x-.48-.054*z-.037*lump+.007*y+.058*y*y;
    float dist=max(end,abs(p.y)-rad);
    float blur=.0016;
    vec2 q=vec2(p.x,asin(y)*radius);
    vec2 w=q+.014*vec2(fbm(q*27.,4),fbm(q*33.+7.,4));
    float grain=fbm(q*vec2(50,106),4);
    float powder=valueNoise(q*317.);
    vec2 plate=fault(w*vec2(16.,10.));
    vec2 chips=fault(w*vec2(42.,35.));
    float burned=smoothstep(-.175,-.024,p.x+.03*lump);
    float crack=1.-smoothstep(.008,.094,plate.x+.045*grain);
    float seam=1.-smoothstep(.0,.084,chips.x);
    float ridges=sin(178.*w.x+3.*grain);
    float front=w.x+.076*fbm(q*12.,4)+.025*grain+.033*(plate.y-.5);
    float charred=smoothstep(-.21,-.075,front);
    float crust=smoothstep(.015,.14,front+.046*(plate.y-.5));
    crack*=burned;
    seam*=burned;
    float h=.004*grain+.0018*powder+.006*plate.y*burned-.009*crack-.002*seam+.002*ridges*ash;
    vec2 slope=vec2(dFdx(h),dFdy(h))*iResolution.y*.5;
    vec3 normal=normalize(vec3(-.316*y,.949*y,z)-vec3(slope*.48,0));
    float key=max(0.,dot(normal,vec3(.26,.87,.42)));
    float rim=pow(1.-z,2.)*max(0.,y);
    float cavity=(1.-.84*crack)*(1.-.55*seam);
    float fleck=clamp(.53+.43*grain+.42*powder,0.,1.);
    vec3 wood=vec3(.16,.058,.019)*(.35+fleck)*(.50+valueNoise(q*vec2(23.,194.)));
    vec3 base=mix(wood,vec3(.017,.013,.012),charred);
    base=mix(base,vec3(.58,.55,.50)*(.31+.87*plate.y+.19*ridges),crust);
    vec3 surface=base*cavity*(vec3(.047,.062,.076)+vec3(.68,.87,1.04)*(key*smoothstep(-.95,.13,y)+rim*2.2))*fleck;
    float breath=.67+.33*sin(a-15.*q.y+2.*lump);
    float fire=exp(-abs(front)*16.)*(.09+crack*(1.25+2.6*powder)+seam+.43*powder+.62*max(0.,grain));
    float T=fire*(.53+breath);
    surface+=vec3(3.7*T,.54*T*T,.037*T*T*T);
    surface+=vec3(.46,.054,.004)*exp(-abs(front)*10.)*breath;
    surface*=1.-.65*smoothstep(-.025,.003,end);
    return mix(c,surface,1.-smoothstep(-blur,blur,dist));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    float a=6.2831853*fract(iTime/3.);
    vec2 r=uv-origin;
    vec2 p=mat2(.9486833,-.3162278,.3162278,.9486833)*r;
    vec3 c=plume(uv,a,sanctuary(uv,a));
    // Fixed aperture samples. Keep derivatives in uniform control flow.
    vec3 sum=vec3(0.);
    float coc=.032*smoothstep(.19,1.32,-p.x)+.003*smoothstep(.28,.62,p.x);
    for(int i=0;i<12;i++){
        float phi=2.399963*float(i);
        vec2 lens=vec2(cos(phi),sin(phi))*sqrt((float(i)+.5)/12.);
        sum+=bark(p+lens*(coc+1.35/iResolution.y),a,c);
    }
    c=sum/12.;
    c+=vec3(.29,.028,.002)*(.85+.15*sin(a))*exp(-6.*length(p*vec2(1.4,1.)));
    c*=1.22/(1.+.27*dot(uv,uv));
    fragColor=vec4(linearToSrgb(c/(1.+c)),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
