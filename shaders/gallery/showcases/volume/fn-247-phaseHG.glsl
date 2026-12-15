#version 300 es
// float phaseHG(float mu, float g) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-247-phaseHG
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
const float PI  = 3.14159265358979;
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
// Screen-filtered 2D fBm with the same spectrum as fbm(p, octaves). Pass the pixel width in input lattice cells. Each octave fades between 4 and 2 pixels per cell. Unresolved bands contribute their mean (zero).
float fbmLod(vec2 p, int octaves, float footprint) {
    int count = clamp(octaves, 0, FBM_MAX_OCTAVES);
    if (count == 0) return 0.0;
    float width = max(footprint, 0.0);
    float sum = 0.0, amplitude = 1.0;
    const mat2 rotation = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= count || width >= 0.5) break;
        float keep = 1.0 - smoothstep(0.25, 0.5, width);
        sum += amplitude * keep * gradientNoise(p);
        p = 2.01 * (rotation * p) + vec2(17.13, -3.71);
        amplitude *= 0.5;
        width *= 2.01;
    }
    // Normalize by the requested spectrum so removing detail never boosts the remaining bands.
    return 1.4 * sum / (2.0 * (1.0 - exp2(-float(count))));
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

// ---- shader-skills library: volume ----
// Henyey-Greenstein phase function. g in (-1, 1): > 0 forward (silver linings), < 0 backward.
float phaseHG(float mu, float g) {
    float g2 = g * g;
    return (1.0 - g2) / (4.0 * PI * pow(max(1.0 + g2 - 2.0 * g * mu, 1e-6), 1.5));
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Cinderfall — backlit ash over the caldera
// @render time=1.2
const float G = .825;
const vec2 VENT = vec2(-.36,-.21);
const vec2 SUN = vec2(.42,.38);
const float FOCUS = 3.5;
const vec3 GOLD = vec3(1.,.43,.14);
const vec3 FIRE = vec3(1.,.084,.003);
float cycle;
float terrain(vec2 p){
    return fbmLod(p,7,.002);
}

// Two overlapping parcels advect along the bent column.
float billow(vec3 p,int bands){
    float n=0., a=.38;
    for(int i=0;i<7;i++){
        if(i>=bands)break;
        n+=a*(valueNoise(p)-.5);
        p=2.06*mat3(0.,.8,.6,-.8,.36,-.48,-.6,-.48,.64)*p+2.;
        a*=.56;
    }
    return n;
}
float ash(vec3 p,int bands){
    p.xy-=VENT;
    float h=p.y;
    float w=.065+.31*h;
    p.x-=.82*h*h;
    float d=w-length(p.xz);
    // Staggered lobes entraining air along either side.
    for(int j=0;j<10;j++){
        float k=float(j);
        float y=.18+k*.115+.026*sin(cycle-k);
        float side=mod(k,2.)*2.-1.;
        vec3 center=vec3(side*(.052+.24*y),y,.19*(hash12(vec2(k,1))-.5));
        float radius=(.092+.19*y)*(.68+.5*hash12(vec2(k,4)));
        d=max(d,radius-length(p-center));
    }
    if(d<-.32 || h<-.06)return 0.;
    float f=cycle/TAU;
    vec3 q=p*5.1+7.;
    q.x+=3.4*h*h;
    float a=billow(q-vec3(1.16*h*f,f,0),bands);
    float b=billow(q-vec3(1.16*h,1,0)*fract(f+.5),bands);
    float erosion=mix(b,a,.5-.5*cos(cycle));
    return smoothstep(-.058,.079,d+erosion*.88+.018)*smoothstep(-.06,.02,h);
}
vec3 sky(vec2 uv,float ph){
    float r=length(uv-SUN);
    float veil=terrain(uv*vec2(1.6,8.)+.3*terrain(uv*3.));
    vec3 c=mix(vec3(.55,.16,.065),vec3(.006,.023,.06),smoothstep(-.6,.53,uv.y+.25*veil));
    c+=GOLD*(.15*ph*(1.+veil)+18.*(1.-smoothstep(.075,.08,r))+.009/(.002+r*r));
    for(int i=0;i<4;i++){
        float k=float(i);
        float y=-.24-.17*k+.34*terrain(vec2(uv.x*1.6,k*8.))+.13*sin(2.*uv.x+k);
        float mist=terrain(uv*vec2(2.,17.)+.3*terrain(uv*7.)+k);
        float fog=1.-exp(-4.*max(.42*y-.58*(.22+.17*k)-uv.y+.12*mist,0.));
        float crag=terrain(uv*vec2(10.,5.)+k+.55*terrain(uv*5.))*.61;
        vec3 haze=vec3(.205,.106,.072)+GOLD*ph*.15;
        vec3 peak=mix(vec3(.136,.071,.053)*(.85+crag),vec3(.003,.006,.014),sqrt(k/3.));
        c=mix(c,mix(peak,haze,.94*fog),smoothstep(-.004,.004,y-uv.y));
    }
    return c;
}
float channel(vec2 q,float r){
    float u=q.x-.21*r-.058*sin(7.*r)-.057*terrain(q*6.)-.028*terrain(q*20.);
    float v=min(abs(u),abs(u+.22*r+.076*sin(10.*r))+.006);
    return v;
}
// Projected height including the downward view angle.
float cone(vec2 p){
    float r=length(p);
    vec2 q=p/(r+.045);
    float rocks=terrain(p*6.+2.);
    float flutes=abs(terrain(q*6.+r*1.6+rocks*.45));
    return .19*p.y-.55*max(r-.105,0.)-.045*(1.-smoothstep(.04,.105,r))
        +(.058+.17*r)*flutes+.084*rocks+.009*terrain(p*26.)-.013*exp(-channel(p,r)*58.);
}
vec3 volcano(vec2 p,vec3 c){
    if(p.y>.15-.34*abs(p.x))return c;
    float z=-2.65, dz=.0;
    for(int i=0;i<145;i++){
        dz=p.y-cone(vec2(p.x,z));
        if(dz<.001 || z>.7)break;
        z+=max(.003,.46*dz);
    }
    if(z>.7 || dz>.003)return c;
    vec2 q=vec2(p.x,z);
    vec2 e=vec2(.004,0);
    vec3 N=normalize(vec3(cone(q-e)-cone(q+e),.008,cone(q-e.yx)-cone(q+e.yx)+.00152));
    vec3 sun=normalize(vec3(SUN-VENT,1.35));
    float shadow=1.;
    float t=.014;
    for(int j=0;j<12;j++){
        shadow=min(shadow,clamp(8.*(p.y+sun.y*t-cone(q+t*sun.xz))/t,0.,1.));
        t*=1.52;
    }
    float light=max(dot(sun,N),0.)*shadow;
    float r=length(q);
    float grit=terrain(q*66.);
    vec3 rock=vec3(.019,.026,.044)*(.3+.7*N.y)+GOLD*.38*light;
    rock*=.84+grit*.8;
    float v=channel(q,r);
    float hot=1.-smoothstep(.003,.017,v+.008*grit);
    vec2 flow=vec2(q.x*68.,r*19.);
    float f=cycle/TAU;
    float crust=mix(terrain(flow-vec2(0,fract(f+.5)*1.5)),terrain(flow-vec2(0,f*1.5)),.5-.5*cos(cycle));
    rock+=FIRE*(.21*exp(-v*41.)+hot*exp(4.*crust)*3.);
    rock+=FIRE*1.6*exp(-17.*r);
    return rock;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    cycle=TAU*fract(iTime/3.);
    vec3 L=normalize(vec3(SUN,FOCUS));
    vec3 ray=vec3(uv/FOCUS,1.);
    // Both directions point away from the camera. Looking into sunlight gives mu = 1.
    float mu=clamp(dot(normalize(ray),L),-1.,1.);
    float ph=phaseHG(mu,G);
    vec3 c=sky(uv,ph);
    vec3 sum=vec3(0);
    float tr=1.;
    for(int i=0;i<96;i++){
        float z=(float(i)+.5)*.01875-.9;
        vec3 p=vec3(uv,0)+z*ray;
        float s=ash(p,7);
        if(s>0.){
            float tau=0.;
            float ds=.034;
            float t=0.;
            for(int j=0;j<6;j++){
                tau+=ds*ash(p+L*(t+.5*ds),4);
                t+=ds;
                ds*=1.65;
            }
            vec3 direct=GOLD*ph*1.45*exp(-21.*tau);
            vec3 bounce=vec3(.018,.021,.034)*(.6+p.y)*(.4+.6*exp(-4.*tau));
            vec3 glow=FIRE*5.*exp(-9.*length(p-vec3(VENT,0)))*(1.+.36*sin(cycle));
            float a=1.-exp(-s*.46);
            sum+=tr*a*(direct+bounce+glow);
            tr*=1.-a;
        }
        if(tr<.00005){tr=0.;break;}
    }
    c=sum+tr*c;
    vec2 p=uv-VENT;
    if(abs(p.x)<.42 && p.y<.43 && p.y>-.1){
        // Incandescent fragments cool along ballistic paths.
        for(int i=0;i<96;i++){
            vec2 seed=hash22(vec2(float(i),13.));
            float age=fract(cycle/TAU*2.+seed.x);
            float speed=.24+.98*pow(seed.y,3.);
            float vx=(hash12(seed*61.)-.5)*.74;
            vec2 pos=vec2(vx*age+.042*(seed.x-.5),age*(speed-1.4*age));
            vec2 delta=p-pos;
            vec2 vel=vec2(vx,speed-2.8*age);
            delta-=vel*clamp(dot(delta,vel)/max(.0001,dot(vel,vel)),-.004,.004);
            float d=length(delta);
            c+=FIRE*smoothstep(0.,.025,age)*smoothstep(-.09,-.01,pos.y)*exp(-3.*age)*(9.*exp(-d*d*170000.)+.15*exp(-d*110.));
        }
    }
    vec2 aa=vec2(.56,.24)/iResolution.y;
    c=.25*(volcano(p+aa,c)+volcano(p-aa,c)+volcano(p+vec2(-aa.y,aa.x),c)+volcano(p+vec2(aa.y,-aa.x),c));
    c*=max(.24,1.1-.15*dot(uv,uv));
    fragColor=vec4(linearToSrgb(tonemapAgX(c))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
