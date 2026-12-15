#version 300 es
// Tide Observatory | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/examples/example-tide-observatory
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
// Coastal observatory with a weather front, animated tide, moon terminator and layered night sky.
// @render time=1.0
// @variant DEBUG_MODE=3
#define DEBUG_MODE 0 // 3 cloud coverage, moon illumination, land silhouette

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;
// Squared length.
float dot2(vec2 v) { return dot(v, v); }
float dot2(vec3 v) { return dot(v, v); }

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
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 hash33(vec3 p) { return uintToUnit(pcg3d(uvec3(ivec3(floor(p))))); }
// Random vec3 in [0,1)^3 for an integer-valued 2D input.
vec3 hash32(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x9E37u)));
}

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
// Khronos PBR Neutral: leaves [0, ~0.76] almost untouched and compresses only highlights, preserving hue.
vec3 tonemapNeutral(vec3 c) {
    const float startCompression = 0.76;
    const float desaturation = 0.15;
    c = max(c, 0.0);
    float x = min(c.r, min(c.g, c.b));
    float offset = x < 0.08 ? x - 6.25 * x * x : 0.04;
    c -= offset;
    float peak = max(c.r, max(c.g, c.b));
    if (peak < startCompression) return c;
    const float d = 1.0 - startCompression;
    float newPeak = 1.0 - d * d / (peak + d - startCompression);
    c *= newPeak / peak;
    float g = 1.0 - 1.0 / (desaturation * (peak - newPeak) + 1.0);
    return mix(c, vec3(newPeak), g);
}

// ---- shader-skills library: atmosphere ----
// Lambertian light on the visible hemisphere of a projected disk. xy are in disk radii; +z faces the viewer.
float lunarDiskLight(vec2 xy, vec3 lightDirection) {
    float r2 = dot(xy, xy);
    if (r2 > 1.0) return 0.0;
    vec3 normal = vec3(xy, sqrt(max(1.0-r2, 0.0)));
    return max(dot(normal, lightDirection), 0.0);
}

// ---- shader ----
const float HOUR=19.7;
const float OVERCAST=0.32;
const float MOON_PHASE=0.18;

const vec2 lamp=vec2(.72,.535);
const vec2 moonPos=vec2(-.89,.35);
const vec3 fire=vec3(1.,.419,.105);
const float horizonY=-.21;
float px,day,dusk,tide,spin,sunX;
float sq(float a){return a*a;}
float edge(float d){return 1.-smoothstep(-.61*px,.61*px,d);}
float boxMask(vec2 p,float x,float y,float w,float h){
    vec2 d=abs(p-vec2(x,y))-vec2(w,h);
    return edge(max(d.x,d.y));
}
vec3 horizonColor(float x){
    return mix(vec3(.113,.266,.335),vec3(.69,.85,1.),day)
      +dusk*vec3(2.96,.63,.095)*exp(-.76*sq(x-sunX));
}
vec3 atmosphere(vec2 p,out float cloud,out float lunar){
    float h=max(0.,p.y-horizonY);
    vec3 top=mix(vec3(.006,.026,.052),vec3(.095,.35,.72),day);
    vec3 c=mix(top,horizonColor(p.x),exp(-4.5*h));
    vec2 sun=vec2(sunX,horizonY+1.34*sin(TAU*(HOUR-6.)/24.));
    c+=vec3(3.,1.72,.64)*(.46*exp(-7.*length(p-sun))+edge(length(p-sun)-.052));
    float band=p.y-.37*p.x-.56+.13*fbm(p*4.,4);
    float dust=fbm(p*7.,7);
    float galaxy=exp(-8.*abs(band))*smoothstep(-.24,.58,dust+.2*fbm(p*43.,4));
    c+=(1.-day)*vec3(.067,.084,.107)*galaxy;
    for(int i=0;i<3;i++){
        vec2 s=p*(26.+float(i)*53.)+12.4;
        vec3 a=hash32(floor(s));
        float r=dot2(fract(s)-.14-.72*a.xy);
        c+=(1.-day)*smoothstep(.12,.72,h)*step(.969-.037*galaxy,a.z)*
           mix(vec3(.55,.79,1.),vec3(1.,.84,.62),a.x)*
           exp(-r/(.0017+.022*float(i)))*(.14+.95*a.y)/(1.+float(i)*2.);
    }
    vec2 m=(p-moonPos)/.109;
    float phase=TAU*MOON_PHASE;
    float disk=edge((length(m)-1.)*.109);
    float light=lunarDiskLight(m,vec3(sin(phase),-.24*sin(phase),-cos(phase)));
    lunar=disk*light;
    float maria=fbm(m*3.4,5);
    vec3 rock=vec3(2.16,2.02,1.68)*sqrt(light)*(.56+.52*smoothstep(-.17,.15,maria)+.16*gradientNoise(m*22.));
    c=mix(c,mix(top,mix(top,horizonColor(p.x),exp(-4.5*h)),.41)+rock,disk*(1.-.83*day));
    c+=vec3(.17,.19,.208)*(.5-.5*cos(phase))*exp(-2.1*abs(length(m)-.96));
    vec2 uv=vec2(p.x+.035*iTime,p.y*2.9);
    uv+=.39*vec2(fbm(uv*2.,6),fbm(uv*2.2+16.,6));
    float n=fbm(uv*1.32+6.5,7,2.03,.59)+.18*fbm(uv*8.,4);
    cloud=smoothstep(.39-.85*OVERCAST,.78-.85*OVERCAST,n+.16-.1*h);
    vec3 vapor=mix(vec3(.023,.042,.083),vec3(.74,.82,.91),day)
        +vec3(1.02,.213,.092)*dusk*exp(-2.*h-4.*max(n,0.));
    return mix(c,vapor,cloud*.91);
}

// Oblique projection. z increases toward camera, the water plane slopes down
// on screen. Trace a fractured basalt outcrop until the ray reaches water.
float basalt(vec3 p){
    vec2 v=p.xz-vec2(.79,.0);
    float hill=.39-.46*length(v*vec2(1.,1.32));
    hill=max(hill,.213-.39*length(v-vec2(.71,.23)));
    hill=max(hill,.069-.59*length(v-vec2(-.99,.17)));
    hill=max(hill,.047-.36*length(v-vec2(-.38,.99)));
    vec2 q=p.xz-vec2(.42,.14)*p.y;
    float f=gradientNoise(q*5.5);
    float j=abs(gradientNoise(q*11.+f*.5));
    float crack=abs(gradientNoise(q*24.+f));
    float bed=gradientNoise(vec2(q.x+q.y,p.y*3.)*4.);
    float relief=.129*f+.104*j+.044*crack+.044*bed;
    return p.y-hill-relief*smoothstep(.08,.35,length(v));
}
vec3 coast(vec2 p,vec3 c,out float land){
    land=0.;
    if(p.x<-.76 || p.y>.08 || p.y<-.84)return c;
    float surge=sin(3.1*iTime+8.*p.x+4.*gradientNoise(p*7.));
    float water=tide+.014*surge+.018*fbm(p*vec2(15.,61.)-vec2(.4,.74)*iTime,3);
    float z=min(1.63,(water-p.y)/.18);
    vec3 r=vec3(p.x,p.y+.45+.18*1.63,1.63);
    vec3 dr=vec3(0.,.18,1.);
    float dist=basalt(r);
    float shoal=basalt(vec3(p.x,water+.45,z));
    for(int i=0;i<92;i++){
        if(dist<0. || r.z<=max(z,-.89)) break;
        float dz=clamp(dist*.38,.008,.145);
        dz=min(dz,r.z-z);
        r-=dr*dz;
        dist=basalt(r);
        if(dist<0.){
            for(int k=0;k<5;k++){
                dz*=.5;
                r+=sign(-dist)*dr*dz;
                dist=basalt(r);
            }
            land=1.;
            break;
        }
    }
    if(land>.5){
        vec3 e=vec3(.004,0.,0.);
        vec3 n=normalize(vec3(basalt(r+e)-basalt(r-e),basalt(r+e.yxy)-basalt(r-e.yxy),basalt(r+e.yyx)-basalt(r-e.yyx)));
        vec3 l=normalize(vec3(-.86,.54,-.36));
        float occ=1.;
        for(int i=1;i<=5;i++){
            float t=.018*float(i*i);
            occ=min(occ,clamp(.28+basalt(r+t*l)/(t*1.3),.0,1.));
        }
        float pin=fbm(vec2(r.x-.38*r.y,r.y+r.z*.16)*vec2(59.,116.),3);
        float key=max(0.,dot(n,l))*occ;
        float wet=exp(-12.*max(0.,r.y));
        float rim=pow(max(0.,dot(n,normalize(l+vec3(0.,.18,1.)))),9.);
        c=vec3(.024,.031,.041)+vec3(.022,.041,.064)*max(0.,n.y)*(.6+.4*occ)
          +vec3(.123,.139,.15)*(key+rim*wet*occ);
        c*=max(.38,.93+.64*pin)*(1.+day*2.);
        float foundation=length((r.xz-vec2(.78,.0))*vec2(.76,1.));
        c*=.55+.45*smoothstep(.09,.24,foundation);
        c+=fire*.096*exp(-4.6*length(r-vec3(.72,.39,0.)))*max(n.y,0.);
    }
    if(z>-.88 && z<1.62 && p.y<horizonY){
        float foam=fbm(p*vec2(53.,184.)-vec2(.7,1.)*iTime,3);
        float splash=exp(-max(0.,shoal)*23.)*(.67+.33*surge);
        float wash=mix(splash,exp(-max(0.,r.y-water-.45)*85.),land);
        c=mix(c,vec3(.36,.56,.64),smoothstep(.13,.98,wash*(.84+foam)));
    }
    return c;
}
// Keeper's quarters sit behind the tower on the same shelf.
vec3 cottage(vec2 p,vec3 c){
    vec2 q=p-vec2(.947,-.058);
    vec3 trim=vec3(.014,.022,.032);
    float grain=gradientNoise(q*vec2(60.,206.));
    float wall=boxMask(q,0.,-.05,.139,.109);
    float gable=edge(max(abs(q.x+.09)-.05,q.y-.103+.98*abs(q.x+.09)))*edge(.05-q.y);
    vec3 lime=mix(vec3(.137,.145,.135),vec3(.043,.058,.072),smoothstep(-.044,-.039,q.x));
    lime*=.9+.22*grain-.36*exp(-85.*abs(q.y-.054));
    c=mix(c,lime,max(wall,gable));
    c=mix(c,trim,boxMask(q,.083,.105,.013,.038));
    c=mix(c,trim,boxMask(q,.083,.142,.017,.005));
    float roof=edge(max(abs(q.y-.08)-.028,abs(q.x-.002)-( .149-.98*(q.y-.052))));
    c=mix(c,vec3(.067,.032,.035)*(.82+.28*grain),roof);
    c=mix(c,trim,edge(abs(q.y-.106+abs(q.x+.09))-.006)*edge(.043-q.y));
    c=mix(c,trim,boxMask(q,.056,.055,.099,.006));
    for(int i=0;i<4;i++){
        vec2 w=q-vec2(i==0?-.09:.055*float(i)-.057,.005);
        c=mix(c,trim,boxMask(w,0.,0.,.016,.027));
        float panes=boxMask(w,0.,.0,.011,.021)*(1.-.72*edge(abs(w.x)-.0018))*(1.-.62*edge(abs(w.y-.005)-.002));
        c+=fire*(panes*(i==2?.07:1.4)+.22*exp(-49.*length(w)))*(1.-day);
    }
    return c;
}
vec3 station(vec2 p,vec3 c){
    c=cottage(p,c);
    vec2 q=p-lamp;
    float x=q.x,y=q.y;
    float radius=.058-.083*y;
    float u=x/max(.001,radius);
    float nx=clamp(u,-1.,1.);
    float diffuse=max(0.,-.84*nx+.51*sqrt(1.-nx*nx));
    float plaster=fbm(vec2(x*75.,y*142.),3);
    float runoff=fbm(vec2(nx*13.,y*8.),4);
    vec3 iron=vec3(.017,.026,.041);
    vec3 white=vec3(.07,.089,.117)+vec3(.26,.26,.244)*diffuse;
    float course=fract(37.*(y+.004*nx*nx));
    white*=.94+.32*plaster-.13*edge((course-.065)/37.);
    white+=vec3(.13,.128,.124)*pow(abs(nx),12.)*diffuse;
    white*=1.-.37*smoothstep(.06,.63,runoff)*exp(-6.*abs(y+.11));
    white*=.52+.48*smoothstep(-.60,-.44,y);
    white*=1.-.73*exp(-55.*abs(y+.09));
    white*=mix(vec3(1.),vec3(.53,.138,.121),edge(abs(y+.255)-.064));
    c=mix(c,white*(1.+1.4*day),boxMask(q,0.,-.39,radius,.33));
    c=mix(c,iron+.022*diffuse,boxMask(q,0.,-.563,.113,.011));
    c=mix(c,white*.86,boxMask(q,0.,-.553,.115,.003));
    c=mix(c,white*(.33+.28*smoothstep(-.65,-.58,y)),boxMask(q,0.,-.62,.11,.05));
    c=mix(c,iron,boxMask(q,0.,-.09,.073,.007));
    c=mix(c,iron,edge(max(abs(y+.081)-.013,abs(x)-.081-.63*(y+.081))));
    c+=fire*.31*exp(-65.*abs(y+.101))*edge(abs(x)-radius);
    for(int i=0;i<3;i++){
        vec2 w=q-vec2(-.024,-.16-.128*float(i));
        c=mix(c,iron,boxMask(w,0.,0.,.012,.023));
        c+=fire*boxMask(w,0.,0.,.006,.016)*(.46+.12*float(i))*(1.-day);
        c=mix(c,iron,boxMask(w,0.,-.023,.016,.003));
        c=mix(c,iron,boxMask(w,0.,.004,.01,.002));
    }
    c=mix(c,iron,boxMask(q,0.,-.066,.093,.012));
    c=mix(c,iron,boxMask(q,0.,-.043,.061,.016));
    c=mix(c,iron,boxMask(q,0.,.038,.075,.008));
    c=mix(c,iron,edge(max(.038-y,y-.084+.64*abs(x))));
    c=mix(c,iron,boxMask(q,0.,.092,.004,.028));
    c=mix(c,iron,boxMask(q,.054,.085,.0017,.073));
    c=mix(c,vec3(.34,.19,.091),boxMask(q,0.,.039,.074,.003));
    c=mix(c,vec3(.102,.084,.071),boxMask(q,0.,-.056,.091,.002));
    c=mix(c,vec3(.106,.063,.048),edge(abs(y-.084+.64*abs(x))-.0018)*edge(.039-y));
    float beam=cos(spin);
    float flash=pow(max(0.,sin(spin)),16.);
    c=mix(c,fire*(.84+5.*exp(-55.*abs(x-.036*beam))+flash*4.),boxMask(q,0.,0.,.057,.032));
    c+=fire*(1.-day)*(.19*exp(-14.*length(q))+.052*exp(-4.*length(q)));
    for(int i=-2;i<=2;i++){
        c=mix(c,iron,boxMask(q,float(i)*.027,0.,.0026,.035));
        c=mix(c,iron,boxMask(q,float(i)*.047,-.032,.0026,.029));
    }
    c=mix(c,iron,boxMask(q,0.,-.005,.097,.0023));
    c=mix(c,iron,boxMask(q,0.,-.029,.096,.0017));
    float shaft=exp(-sq((y-.046*x)/(.01+.048*abs(x))))*exp(-1.28*abs(x)/max(.045,abs(beam)))*(.84+.38*fbm(p*6.,4));
    c+=fire*(1.-day)*(.56*shaft*smoothstep(0.,.14,x*beam)*abs(beam)
          +(.082+flash*2.)*exp(-14.*length(q))+.041*exp(-4.*length(q)));
    return c;
}

// Wind waves cross the long swell. Fade each slope band independently
// as its projected wavelength falls below the sampling footprint.
vec3 sea(vec2 p){
    float d=horizonY-p.y;
    float z=1./(d+.095);
    vec2 uv=vec2(p.x,2.15)*z;
    vec2 slope=vec2(0.);
    float amp=.65;
    float f=1.21;
    for(int i=0;i<7;i++){
        vec2 k=vec2(f*2.23,f);
        float fade=1.-smoothstep(.16,.73,px*z*z*2.15*f);
        vec2 wind=vec2(.36*cos(float(i)*3.),-.44)*sqrt(f);
        vec3 wave=gradientNoiseD(uv*k+wind*iTime+float(i)*7.);
        slope+=amp*fade*wave.yz;
        amp*=.827;
        f*=1.93;
    }
    float x=p.x+.128*slope.x;
    float sky=smoothstep(-.78,1.01,slope.y+.13*gradientNoise(uv*vec2(1.2,.6)-iTime*.22));
    sky=mix(.45,sky,smoothstep(0.,.086,d));
    float shade=smoothstep(-.25,.43,x)*smoothstep(.12,.36,d);
    vec3 c=mix(vec3(.015,.039,.053),horizonColor(x),(.03+.29*sky*sky+.48*exp(-15.*d))*(1.-.57*shade));
    c+=vec3(.045,.073,.096)*shade*sky*sky;
    float path=exp(-14.*abs(x-lamp.x));
    float glint=smoothstep(.35,1.36,slope.y);
    c+=fire*path*glint*(2.25+2.*max(0.,sin(spin)))*(1.-day);
    c+=vec3(.93,1.08,1.16)*exp(-8.*abs(x-moonPos.x))*glint*(1.-cos(TAU*MOON_PHASE))*(1.-day);
    return c;
}
vec3 exposeScene(vec2 p){
    float cloud,lunar,land;
    vec3 c=atmosphere(p,cloud,lunar);
    for(int i=0;i<2;i++){
        float hill=horizonY+.064-.068*float(i)+.26*fbm(vec2(p.x*1.7,3.9*float(i)),7);
        c=mix(c,mix(horizonColor(p.x),vec3(.04,.092,.149),.35+.34*float(i)),edge(p.y-hill));
    }
    float spit=horizonY-.018+.058*exp(-sq((p.x+1.03)/.42))+.018*fbm(vec2(p.x*9.,7.),4);
    float village=edge(p.y-spit);
    c=mix(c,mix(vec3(.067,.087,.127),horizonColor(p.x),.19),village);
    vec2 town=vec2(p.x*77.,(p.y-horizonY)*165.);
    vec3 seed=hash32(floor(town));
    float lights=exp(-12.*dot2(fract(town)-.25-.5*seed.xy))*step(.69,seed.z);
    c+=village*fire*lights*exp(-sq((p.y-horizonY-.011)/.012)-sq((p.x+1.03)/.29))*(1.-day);
    if(p.y<horizonY)c=sea(p);
    c=station(p,c);
    c=coast(p,c,land);
#if DEBUG_MODE == 3
    c=vec3(cloud,lunar,land);
#else
    c*=1.11-.29*dot2(p*vec2(.54,.79));
#endif
    return tonemapNeutral(c);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float elevation=sin(TAU*(HOUR-6.)/24.);
    sunX=.85*cos(TAU*(HOUR-6.)/24.);
    day=smoothstep(-.24,.16,elevation);
    dusk=exp(-4.2*abs(elevation+.13));
    tide=-.45+.025*sin(.3*iTime);
    spin=1.66+.81*iTime;
    px=2./iResolution.y;
    vec2 p=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 color=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 shift=vec2(float(i%2),float(i/2))-.5;
        color+=.25*exposeScene(p+.5*px*shift);
    }
    fragColor=vec4(linearToSrgb(color),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
