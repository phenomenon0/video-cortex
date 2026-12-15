#version 300 es
// float gradientNoise(vec3 p) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-041-gradientNoise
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
// The Blue Pocket | a polished agate under a travelling inspection lamp
// @render time=1.2
const float TURN=6.2831853;
const float LAMP_TRAVEL=.86;
const float POCKET_SIZE=.73;
const int AA=3;

float rock(vec3 p){
    float n=0.0, w=1.0;
    for(int i=0;i<6;i++){
        n+=w*gradientNoise(p);
        p=p.yzx*2.09+3.61;
        w*=.48;
    }
    return n;
}
float growth(vec2 p){
    vec2 q=mat2(.94,-.34,.34,.94)*p;
    return length(q*vec2(.74,1.39))+.34*rock(vec3(q*1.5,4.3))-POCKET_SIZE;
}
float sqrG(float x){return exp(-x*x);}
vec3 chalcedony(float d,float dust,float beam,float through){
    // The deposition rate changes over time. Suspend thin silica
    // laminae in broader, semi-transparent washes of iron oxide.
    float u=d+.039*sin(d*13.0)+.013*sin(d*29.0+1.7);
    float v=gradientNoise(vec3(u*10.0,5.3,.7));
    float f=u*108.0+1.25*sin(51.0*u)+v*2.0;
    float pale=smoothstep(-.16,.29,v+.14*dust);
    float line=pow(.5+.5*sin(f),9.0);
    float lace=pow(.5+.5*cos(f*2.23),5.0);
    float oxide=smoothstep(.33,.87,sin(d*11.0+.3)+.32*dust);
    vec3 body=mix(vec3(.003,.013,.025),vec3(.036,.225,.27),pale);
    body=mix(body,vec3(.33,.096,.027),oxide);
    body*=exp(1.7*dust+.42*sin(f));
    body+=vec3(.65,.82,.83)*(.12+.88*pale)*(line*.6+.16*lace);
    body+=vec3(1,.59,.21)*(.28+oxide)*sqrG((v-.14)*23.0);
    body=mix(body,vec3(.83,.66,.47)*exp(dust*2.0),.89*sqrG((d-.05)*16.0));
    return body*(.36+1.9*through+.38*beam);
}

struct Tip {float z; float width; vec3 n; float edge; float seed; vec2 uv;};
// Sheared hexagonal columns, each capped by six inclined planes.
// The front hit is the lowest upper bound on z. Keep the next plane
// for a narrow rounded arris, and the rear bound for optical thickness.
void cluster(inout Tip hit, vec2 p,float scale,float layer){
    vec2 q=p*scale;
    for(int i=-2;i<=2;i++)for(int j=-2;j<=2;j++){
        vec2 id=floor(q)+vec2(i,j);
        vec3 h=hash33(vec3(id,layer));
        vec2 base=(id+.12+.76*h.xy)/scale;
        vec2 v=(p-base)*scale;
        if(dot(v,v)>3.0)continue;
        vec3 b=hash33(vec3(id,layer+1.0));
        vec2 tilt=(b.xy-.5)*1.1-.49*base;
        tilt*=.70/max(.70,length(tilt));
        float radius=.24+.41*h.z;
        float rise=.62+1.0*b.z;
        float t=h.x*TURN;
        vec2 axis=vec2(cos(t),sin(t));
        float front=8.0, second=9.0, back=-1.25;
        vec3 face=vec3(0), other=vec3(0);
        for(int k=0;k<6;k++){
            float s=dot(axis,tilt);
            float c=dot(axis,v);
            // side and termination constraints
            for(int m=0;m<2;m++){
                float slope=(m==0?0.0:1.14)-s;
                float limit=(m==0?radius:rise)-c;
                float z=limit/(abs(slope)<.00001?(slope<0.0?-.00001:.00001):slope);
                if(slope<0.0)back=max(back,z);
                else if(z<second){
                    vec3 n=vec3(axis,slope);
                    if(z<front){
                        second=front; other=face;
                        front=z; face=n;
                    }else{ second=z; other=n; }
                }
            }
            axis=mat2(.5,.8660254,-.8660254,.5)*axis;
        }
        float z=front/scale+(layer==2.0?-.066:0.0);
        if(front>back && z>hit.z){
            float edge=1.0-smoothstep(.0,.036,(second-front)*other.z);
            hit=Tip(z,(front-back)/scale,normalize(mix(face,other,.48*edge)),
                    edge,h.z,v-front*tilt);
        }
    }
}
vec3 quartz(vec2 p,float d,float dust,vec3 lamp,float beam,float through){
    Tip hit=Tip(-.16,.2,vec3(0,0,1),0.0,.5,vec2(0));
    cluster(hit,p,22.0,2.0);
    cluster(hit,p,8.6,6.0);
    vec3 n=hit.n;
    float z=hit.z;
    vec3 r=reflect(vec3(0,0,-1),n);
    float high=smoothstep(-.04,.15,z);
    float wall=smoothstep(-.44,.105,d+z*.36+.08*dust);
    // Probe the same envelope towards the softbox.
    Tip occ=Tip(-.16,.2,vec3(0,0,1),0.0,.5,vec2(0));
    cluster(occ,p+lamp.xy*.075,8.6,6.0);
    float vis=smoothstep(-.036,.036,z+.075*lamp.z-occ.z);
    float lip=smoothstep(-.025,.12,-d+.042-.055*lamp.y);
    float shadow=(.21+.79*smoothstep(-.054,.11,z+.035*dust))*(.44+.56*vis)*(.31+.69*lip);
    vec3 inside=vec3(p,z)-refract(vec3(0,0,1),-n,.65)*hit.width*.35;
    float inclusion=rock(inside*24.0);
    float split=sqrG(28.0*(inclusion+.24));
    float veil=gradientNoise(inside*vec3(35.0,22.0,98.0));
    float rutile=sqrG(27.0*(dot(hit.uv,vec2(.48,1.0))+.19*veil-.1));
    float fleck=gradientNoise(inside*163.0);
    float shine=max(0.0,dot(n,lamp));
    vec3 pigment=mix(vec3(.027,.004,.063),vec3(.29,.11,.54),hit.seed);
    pigment=mix(pigment,vec3(.4,.44,.54),wall*wall*wall);
    vec3 color=pigment*(.22+1.7*shine*shine*vis+.84*through)*exp(inclusion*1.42+.55*dust);
    color+=vec3(.33,.28,.49)*(split*.62+.4)*max(.0,.3+fleck)*through;
    color+=vec3(1,.76,.58)*(.26*rutile+.092*split)*(.12+through)*high;
    color*=shadow*(.38+.62*wall);
    // Alternating fluid-rich and clear zones behind the termination.
    float zone=hit.width*133.0+3.0*veil;
    color*=.94+.14*sin(zone)+.24*pow(.5+.5*cos(2.1*zone),6.0);
    float fres=.043+.957*pow(max(0.0,1.0-n.z),5.0);
    float spec=pow(max(.0,dot(r,lamp)),46.0);
    // Cool fill reflected off the opposite wall of the light tent.
    float fill=sqrG((r.x-.61)*13.0)*smoothstep(.06,.64,-r.y);
    color+=vec3(.61,.82,1.0)*fill*shadow*fres*13.0;
    float strip=sqrG((r.x+.53)*8.0)*smoothstep(-.3,.84,r.y);
    color+=shadow*fres*(vec3(.5,.73,1.0)*strip*7.0+vec3(1.0,.87,.65)*spec*183.0*(.29+beam)*vis);
    color+=shadow*vec3(.42,.56,1.0)*.39*sqrG((r.y+.42)*12.0)*smoothstep(-.8,.34,r.x);
    color+=vec3(1,.84,.72)*hit.edge*(.004+beam*pow(shine,12.0)*.33)*high*shadow;
    return color;
}
vec3 study(vec2 p,float a){
    p=p*.93+vec2(.046,-.015);
    float d=growth(p);
    float dust=rock(vec3(p*9.0,1.7))+.43*rock(vec3(p*65.0,9.0));
    float x=LAMP_TRAVEL*cos(a);
    vec3 lamp=normalize(vec3(x-p.x,.74+.27*sin(a)-p.y,.71));
    float beam=sqrG((p.x-.45*p.y-x)*1.65);
    float through=sqrG((p.x-.45*p.y-x+.23)*1.84)*exp(.74*gradientNoise(vec3(p*4.0,2.0+sin(a))));
    vec3 c=chalcedony(d,dust,beam,through);
    if(d+.044*dust<.058){
        vec3 gem=quartz(p,d,dust,lamp,beam,through);
        c=mix(gem,c,smoothstep(-.024,.058,d+.044*dust));
    }
    // A broad reflection rides across the polished cut.
    float cut=smoothstep(-.008,.085,d+.038*dust);
    float pits=gradientNoise(vec3(p*182.0,7.4));
    float polish=p.x+.45*p.y-1.37*x-.91+.021*dust+.003*pits;
    float window=sqrG(polish*3.4)*smoothstep(-.43,.63,p.y+.21*p.x);
    float track=gradientNoise(vec3(4.0*p.x,241.0*(p.y-.32*p.x),1.6));
    c+=cut*vec3(.56,.78,.93)*(.018+.36*window)*(.86+.24*pits+.47*track);
    return c*1.58*exp(-.48*dot(p,p));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float a=TURN*fract(iTime/3.0);
    vec3 c=vec3(0);
    for(int i=0;i<AA;i++)for(int j=0;j<AA;j++){
        vec2 px=fragCoord+(vec2(i,j)+.5)/float(AA)-.5;
        c+=tonemapAgX(study((2.0*px-iResolution.xy)/iResolution.y,a));
    }
    fragColor=vec4(linearToSrgb(c/float(AA*AA))+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
