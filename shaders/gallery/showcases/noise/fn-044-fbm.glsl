#version 300 es
// float fbm(vec2 p, int octaves) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-044-fbm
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

// ---- shader-skills library: tonemap ----
// AgX: log encoding plus a sigmoid inside an inset/outset gamut. Mid-grey 0.18 maps to about 0.5 display. Minimal implementation after Troy Sobotka's AgX and Benjamin Wrensch's polynomial fit (both MIT).
vec3 tonemapAgX(vec3 c) {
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
// Low water • a basalt cove
// @render time=0.45
const float RUNUP=.107;
const float PERIOD=6.283185307;
float bell(float x){return exp(-x*x);}
float sat01(float x){return clamp(x,0.,1.);}
mat2 turn2(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}

// Eroded ridge and detached blocks, in metres scaled to frame height.
float block(vec2 p,vec2 center,vec2 span){
    vec2 q=abs(turn2(.58)*(p-center)/span);
    return (1.-max(max(q.x,q.y),.77*(q.x+q.y)))*span.y;
}
float reef(vec2 p){
    float h=max(block(p,vec2(-1.04,.045),vec2(.42,.235)),
                block(p,vec2(-.81,.24),vec2(.24,.153)));
    h=max(h,block(p,vec2(-1.43,-.21),vec2(.16,.111)));
    h=max(h,block(p,vec2(-.53,.29),vec2(.089,.075)));
    h=max(h,block(p,vec2(1.52,.64),vec2(.38,.158)));
    h=max(h,block(p,vec2(1.24,.62),vec2(.13,.081)));
    if(h<-.24)return h;
    vec2 s=turn2(.35)*p;
    float mass=fbm(s*vec2(6.,10.),6);
    float fault=abs(fbm(s*vec2(14.,5.)+3.,4));
    return h*.74+.164*mass-.085*fault-.036*bell(fault/.043)+.023*fbm(p*67.,2);
}
float naturalShadow(vec2 p,float h){
    float vis=1.;
    float r=.005;
    for(int i=0;i<13;i++){
        float slope=(reef(p+vec2(-.82,.57)*r)-h)/r;
        vis=min(vis,smoothstep(-.24,.21,.68-slope));
        r*=1.44;
    }
    return vis;
}
// Water in shoaling coordinates. Each crest fades as it spends itself.
float sea(vec2 q,float t){
    vec2 w=vec2(cos(t),sin(t));
    float a=q.y*8.6+t;
    return .025*sin(a)+.007*sin(2.*a+.7)+.010*fbm(q*vec2(7.,15.)+.42*w,4)
           +.003*fbm(q*vec2(28.,52.)+.32*w.yx,3);
}
// Local space along the keel. Negative x points to the bow.
float hull(vec2 q){
    float side=.101*(1.-.44*q.x*q.x-.51*pow(max(0.,-q.x),3.));
    return max(abs(q.y)-side,max(-q.x-1.,q.x-1.)*.28);
}
float strip(float x,float width,float aa){return 1.-smoothstep(width-aa,width+aa,abs(x));}
vec3 shoreBoat(vec3 sand,vec2 p,float aa){
    vec2 center=vec2(.835,-.51);
    vec2 v=turn2(.63)*(p-center);
    // Alternating heel and forefoot impressions on a curved path up the beach.
    float path=p.x-center.x-.274;
    float stepID=floor(path/.079+.5);
    float shift=hash12(vec2(stepID,9.));
    vec2 foot=vec2(path-stepID*.079,p.y+.666-.061*sin(path*5.)+.016*cos(stepID*3.14159));
    foot=turn2(-.35*cos(path*5.)+.29*(shift-.5))*foot;
    float toe=length((foot-vec2(.006,0.))*vec2(.73,1.));
    float heel=length(foot+vec2(.009,0.));
    float mark=min(toe-.008,heel-.006);
    if(stepID>=0.)sand*=1.-.38*(1.-smoothstep(-.003,.003,mark))+.19*bell((mark-.003)/.003);

    // Stern painter pulled up to a short wooden peg.
    vec2 line=v-vec2(.25,0.);
    float rope=line.y-.26*line.x+.024*sin(12.3*line.x);
    if(line.x>0. && line.x<.257){
        sand*=1.-.53*strip(rope+.004,.002,.0025);
        sand=mix(sand,vec3(.75,.55,.32),strip(rope,.0016,aa));
    }
    vec2 peg=line-vec2(.254,.066);
    sand*=1.-.66*strip(length(peg-vec2(.017,0.) )*.65,.009,.005);
    sand=mix(sand,vec3(.19,.082,.032),strip(length(peg),.009,aa));

    if(abs(v.y)>.19 || abs(v.x)>.43)return sand;
    vec2 q=v/vec2(.293,1.);
    float rim=hull(q);
    // Sun from upper left, nearly along the keel.
    float shade=hull((v-vec2(.069,.001))/vec2(.282,.94));
    sand*=mix(vec3(.21,.29,.42),vec3(1.),smoothstep(-.008,.012,shade));
    sand*=.31+.69*smoothstep(-.012,.024,rim);
    if(rim>aa)return sand;

    float wood=fbm(v*vec2(14.,142.),2);
    float plank=abs(fract(v.y*52.+.5)-.5);
    float rib=abs(fract(v.x*16.+.5)-.5);
    float seat=abs(v.x+.012)-.101;
    vec3 timber=vec3(.63,.277,.092)*(.93+.42*wood);
    vec3 inside=timber*(.7+.3*smoothstep(.02,.14,plank));
    inside*=.33+.67*smoothstep(.012,.065,-rim);
    inside*=.24+.76*(1.-smoothstep(-.03,-.006,hull(q-vec2(.20,.005))));
    inside*=.4+.6*smoothstep(.015,.027,abs(abs(v.x-.019)-.101));
    inside=mix(inside,inside*1.55,strip(rib,.038,aa*16.));
    // One blue canvas bundle, two ash thwarts and a triangular foredeck.
    float bag=length((v-vec2(.181,.007))*vec2(1.45,1.));
    inside*=.36+.64*smoothstep(.041,.054,bag);
    inside=mix(inside,vec3(.022,.104,.17)*(.57+.48*bell((bag-.024)/.018)+wood*.4),strip(bag,.04,aa));
    vec3 ash=vec3(1.,.66,.31)*(.89+.32*fbm(v*vec2(101.,11.),2));
    inside=mix(inside,ash*(.58+.42*smoothstep(.0,.01,-rim-.016)),strip(seat,.018,aa));
    float bolt=length(vec2(seat,abs(v.y)-.056));
    inside=mix(inside,vec3(.09,.052,.016),strip(bolt,.0037,aa));
    // Oars laid across both seats, tips nested in the bow.
    for(int i=0;i<2;i++){
        vec2 oar=turn2(.04+.055*float(i))*(v-vec2(0.,.029*float(i)-.009));
        float blade=1.-smoothstep(-.139,-.078,oar.x);
        float radius=.0043+.008*blade;
        float ends=abs(oar.x+.014)-.18;
        float mask=max(ends,abs(oar.y)-radius);
        float castDist=max(abs(oar.x-.002)-.18,abs(oar.y+.003)-radius);
        inside*=.35+.65*smoothstep(-.003,.006,castDist);
        vec3 shaft=mix(vec3(.97,.43,.096),vec3(.045,.125,.15),blade);
        shaft*=.66+.57*bell((oar.y-.002)/.003);
        if(abs(oar.x+.154)<.005)shaft=vec3(1.33,.88,.42);
        inside=mix(inside,shaft,1.-smoothstep(-aa,aa,mask));
    }
    float deck=max(-q.x-.66,q.x-.83);
    inside=mix(inside,timber*1.5,smoothstep(-.005,.005,deck));
    // Painted strake with rolled ivory gunwale and a narrow shaded inner lip.
    vec3 paint=vec3(1.34,.041,.009)*(.84+.19*wood+.33*sign(v.y));
    paint*=.77+.23*bell((rim+.009)/.003);
    paint+=vec3(.52,.19,.057)*bell((rim+.006)/.003);
    paint=mix(paint,vec3(1.74,1.41,.97),strip(rim+.003,.0026,aa));
    paint*=.44+.56*smoothstep(-.017,-.011,rim);
    inside=mix(inside,paint,smoothstep(-.018-aa,-.018+aa,rim));
    return mix(inside,sand,smoothstep(-aa,aa,rim));
}

vec3 cove(vec2 p,float t){
    vec2 w=vec2(cos(t),sin(t));
    float h=reef(p);
    float shadow=naturalShadow(p,max(h,0.));
    float grain=fbm(p*135.,2);
    float stone=fbm(p*21.,4);
    if(h>0.){
        float dx=reef(p+vec2(.003,0.))-h;
        float dy=reef(p+vec2(0.,.003))-h;
        vec3 normal=normalize(vec3(-dx,-dy,.004));
        float light=max(0.,dot(normal,vec3(-.68,.47,.56)));
        vec3 basalt=mix(vec3(.025,.022,.019),vec3(.24,.133,.066),smoothstep(-.24,.55,stone+.3*grain+.6*h));
        vec3 sun=vec3(2.6,1.96,1.36)*light*shadow;
        vec3 sky=vec3(.32,.53,.81)*(.28+.72*normal.z);
        float glint=pow(max(0.,dot(normal,vec3(-.385,.267,.883))),23.);
        return (basalt*(sun+sky)+.31*shadow*glint)*(.52+.48*smoothstep(0.,.038,h));
    }
    float beach=fbm(p*1.7,6);
    float d=p.y-.41*p.x+.31+.17*beach+.014*stone;
    float wet=.5+.5*smoothstep(.14,.37,-d+.04*stone);
    float swash=RUNUP*cos(t+p.x*1.3+.6*beach);
    vec2 whirl=vec2(fbm(4.*p+.19*w,5),fbm(4.*p-2.+.19*w,5));
    vec2 q=p+.085*whirl;
    float edge=d+swash+.043*fbm(q*13.+.16*w,4);
    float deposit=fbm(vec2(p.x*3.,d*32.),4);
    vec3 sand=mix(vec3(.31,.144,.06),vec3(.98,.64,.33),.66+.41*beach+.3*deposit+.24*grain);
    // Heavy mineral seams and scattered dark grains at the high tide line.
    float drift=bell((d+.27+.026*deposit)/.036);
    float grit=smoothstep(.35,.64,grain-.33*stone);
    sand*=wet*wet*(1.-.72*grit*(.23+.77*drift)-.13*drift);
    sand+=vec3(.07,.109,.143)*(1.-wet)*1.8;
    float contact=exp(32.*h);
    float cover=smoothstep(-.004,.004,edge);
    vec3 light=mix(vec3(.26,.35,.48),vec3(1.27,1.,.79),shadow);
    sand*=light*(1.-.7*contact)*(1.-.51*bell((edge+.007)/.009));
    if(cover<=0.)return shoreBoat(sand,p,1./iResolution.y);
    vec2 u=vec2(p.x,d-.06*beach+.038*whirl.x);
    float height=sea(u,t);
    vec2 slope=vec2(sea(u+vec2(.004,0.),t),sea(u+vec2(0.,.004),t))-height;
    slope=vec2(slope.x-.41*slope.y,slope.y)/.004;
    float depth=max(0.,d+.13+height*2.+.19*stone-.29*contact);
    vec3 water=mix(vec3(.001,.041,.073),vec3(.018,.49,.39),exp(-2.8*depth));
    water*=1.+.29*stone+.27*whirl.y+.27*slope.y;
    water=mix(sand*.55+vec3(0.,.087,.094),water,smoothstep(0.,.38,edge));
    water*=1.-.77*smoothstep(-.22,.01,h);
    float spec=bell(length(slope-vec2(.31,-.21))/.131);
    water+=vec3(1.27,1.03,.77)*spec*(.058+.81*bell((p.x+.42)/.58));
    water+=vec3(.018,.038,.055)*(.6+slope.y);
    float wave=8.6*u.y+t+.69*whirl.y;
    float breaker=bell((sin((wave-.62)*.5))/.45)*smoothstep(.14,.43,d)*(1.-smoothstep(.79,1.31,d));
    vec2 flow=q+vec2(.025*w.y,.72*swash);
    float strand=fbm(flow*8.,6);
    float lace=fbm(flow*29.+.08*w,4);
    float froth=fbm(flow*93.,2);
    float wash=.39*bell(edge/.155)+.21*bell(edge/.43)+.34*bell(edge/.019);
    float density=wash+breaker*.68+.68*exp(h*16.)+.61*strand+.36*lace+.24*froth;
    float foam=smoothstep(.39,.65,density);
    vec3 white=vec3(1.85,2.11,2.27)*(.84+.31*froth+.32*lace+.27*slope.y);
    water=mix(water,white*.48,smoothstep(.29,.58,density)*.54);
    water=mix(water,white,foam);
    return mix(sand,water*light*(1.-.58*contact),cover);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 p=(fragCoord*2.-iResolution.xy)/iResolution.y;
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=turn2(.46)*(vec2(i%2,i/2)-.5);
        c+=.25*cove(p+offset/iResolution.y,PERIOD*fract(iTime/3.));
    }
    c*=1.12-.112*dot(p,p);
    fragColor=vec4(linearToSrgb(tonemapAgX(max(c,vec3(0.))))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
