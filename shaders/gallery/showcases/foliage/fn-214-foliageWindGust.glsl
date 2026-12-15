#version 300 es
// vec3 foliageWindGust(float seconds, float period, float intensity, float flutterPhase) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/foliage/fn-214-foliageWindGust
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
// Random float in [0,1) for an integer-valued input.
float hash11(float p) { return uintToUnit(pcgHash(uint(int(floor(p))))); }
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
// Exact distance to Voronoi cell borders, found in two passes: nearest point, then nearest bisector. Returns vec3(borderDistance, vectorToNearestPoint). Unlike F2-F1, the border distance is a true distance, so lines have constant width.
vec3 voronoiBorder(vec2 p, float jitter) {
    vec2 ip = floor(p), fp = fract(p);
    vec2 mg = vec2(0.0), mr = vec2(0.0);
    float md = 8.0;
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        float d = dot(r, r);
        if (d < md) { md = d; mr = r; mg = g; }
    }
    md = 8.0;
    for (int j = -2; j <= 2; j++)
    for (int i = -2; i <= 2; i++) {
        vec2 g = mg + vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        if (dot2(mr - r) > 1e-5) {
            md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
        }
    }
    return vec3(md, mr);
}

// ---- shader-skills library: foliage ----
// Harmonic transfer response of a damped spring at frequency ratio n / 3.35.
float foliageSpringHarmonic(float phase, float n) {
    float ratio = n / 3.35;
    float realPart = 1.0 - ratio * ratio;
    float loss = 2.0 * 0.24 * ratio;
    return (realPart * cos(n * phase) + loss * sin(n * phase))
         / (realPart * realPart + loss * loss);
}
// Periodic wind gust response: vec3(dimensionless bend, axial roll radians, dimensionless edge flutter). intensity in [0,1], period in seconds. Returns zero when period <= 0 or intensity <= 0.
vec3 foliageWindGust(float seconds, float period, float intensity, float flutterPhase) {
    float strength = clamp(intensity, 0.0, 1.0);
    if (strength <= 0.0 || period <= 0.0) return vec3(0.0);
    float phase = TAU * (mod(seconds, period) / period);
    float gust = 0.5 - 0.5 * cos(phase);
    gust *= gust;
    gust *= gust;
    float bend = (35.0 - 56.0 * foliageSpringHarmonic(phase, 1.0)
                + 28.0 * foliageSpringHarmonic(phase, 2.0)
                - 8.0 * foliageSpringHarmonic(phase, 3.0)
                + foliageSpringHarmonic(phase, 4.0)) / 128.0;
    float load = strength * gust;
    float flutter = smoothstep(0.18, 0.76, load);
    return vec3(strength * bend,
                0.16 * load + 0.43 * flutter * sin(8.0 * phase + flutterPhase - 0.55),
                flutter * sin(8.0 * phase + flutterPhase - 1.18));
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader ----
// Last light | Acer palmatum
// @render time=1.65
const float WIND=0.94;
float sqrA(float x){return x*x;}
vec2 localAxis(vec2 p,float a){
    vec2 n=vec2(cos(a),-sin(a));
    return vec2(dot(n,p),dot(vec2(-n.y,n.x),p));
}
// Defocused skylight through several depths of canopy.
vec3 grove(vec2 p,float t){
    vec2 q=p+.035*sin(t+vec2(p.y,2.0*p.x));
    float f=valueNoise(q*2.1)+.46*valueNoise(q*4.7)+.14*valueNoise(q*9.1);
    float sun=exp(-1.65*dot(p-vec2(.93,-.56),p-vec2(.93,-.56)));
    float trunk=smoothstep(.0,.32,abs(q.x+.98+.22*q.y));
    vec3 c=vec3(.004,.012,.017)+vec3(.035,.175,.215)*sqrA(f*.86)*(.21+.79*trunk);
    c+=vec3(.14,.31,.36)*sun*f;
    for(int i=0;i<125;i++){
        vec3 r=hash32(vec2(i,77));
        vec2 a=r.xy*vec2(4.1,2.5)-vec2(2.05,1.25);
        float rad=.025+.16*r.z;
        float d=length(p-a-.023*sin(t+6.0*r.xy))-rad;
        float blur=.008+.062*r.z*r.z;
        float aperture=(1.0-smoothstep(-blur,blur,d))*(.75+.38*exp(-abs(d)/blur));
        c+=mix(vec3(.024,.086,.124),vec3(2.6,3.1,2.8),sun*sun)*aperture*sqrA(f)*trunk;
    }
    // Defocused russet foliage across the near edge
    vec2 canopy=localAxis(q,.67)+.19*vec2(f,valueNoise(q*2.7));
    float copper=valueNoise(canopy*2.6+11.0)+.36*valueNoise(canopy*5.3+4.0);
    float cover=smoothstep(.23,1.27,copper+.53*abs(q.x)+.48*q.y-1.01);
    return mix(c,vec3(.23,.024,.009)*sqrA(copper),cover);
}

// Sidelit bark, ring of tissue around the node and thin translucent petiole
vec3 branch(vec3 c,vec2 p,float a,float px){
    vec2 b=localAxis(p,a);
    float x=b.x+.044*sin(5.067*b.y);
    float radius=.009+.008*exp(-abs(b.y)*15.0)+.012*smoothstep(.565,.63,b.y);
    float d=max(abs(x)-radius,max(-b.y,b.y-.63));
    float u=clamp(x/radius,-1.0,1.0);
    float occ=.22+.78*smoothstep(.034,.11,b.y);
    vec3 stem=vec3(.28,.018,.006)*(.75+.52*u)+vec3(1.7,.53,.09)*exp(-8.0*abs(u-.65));
    c=mix(c,stem*occ,1.0-smoothstep(-px,px,d));
    float y=p.y+.28*p.x+.037*sin(6.0*p.x);
    vec2 wood=vec2(p.x,y);
    float bark=valueNoise(wood*vec2(42,180))+.38*valueNoise(wood*vec2(94,350));
    float knot=exp(-sqrA(p.x/.068));
    float width=.037-.014*p.x+.016*knot+.009*(bark-.72);
    float z=clamp(y/max(.001,width),-1.0,1.0);
    float key=max(0.0,.43*sqrt(max(0.0,1.0-z*z))-.86*z+.52*(bark-.65));
    vec3 twig=vec3(.019,.006,.004)+vec3(.21,.081,.039)*key*key*bark;
    twig+=vec3(.17,.23,.26)*smoothstep(.86,1.0,-z);
    twig*=1.0-.72*knot*smoothstep(.0,.56,z);
    return mix(c,twig,1.0-smoothstep(-px,px,abs(y)-width));
}

// Water caps in rest coordinates, with lower caustic and reflected sky.
vec3 dropCap(vec3 c,vec2 v,float size,float px,float roll){
    float dist=length(v);
    if(dist>2.6*size+px)return c;
    c*=1.0-.48*exp(-dot(v+size*vec2(.37,-.56),v+size*vec2(.37,-.56))/(size*size));
    vec2 n=v/size;
    float h=sqrt(max(0.0,1.0-dot(n,n)));
    vec3 cap=c*(.17+.63*h)+vec3(.095,.18,.24)*smoothstep(.21,.84,-n.y);
    cap+=vec3(2.9,.64,.075)*exp(-9.0*length(n-vec2(-.28,.61)));
    cap+=vec3(7.0,7.0,6.0)*exp(-38.0*sqrA(length(n-vec2(.44-.4*roll,-.54))));
    cap+=vec3(.21,.31,.34)*pow(1.0-h,3.0);
    return mix(c,cap,1.0-smoothstep(-px,px,dist-size));
}
vec3 dew(vec3 c,vec2 p,float px,float roll){
    vec2 g=p*9.0;
    vec3 r=hash32(floor(g));
    vec2 v=(fract(g)-.24-.52*r.xy)/9.0;
    float size=.001+.021*pow(r.z,6.0);
    return dropCap(c,v,size,px,roll);
}
vec3 picture(vec2 p,float px,vec3 back){
    float t=6.2831853*mod(iTime,3.0)/3.0;
    vec3 w=foliageWindGust(iTime,3.0,WIND,0.8);
    vec2 anchor=vec2(-.51,-.866);
    float a=.415+.32*w.x+.033*sin(t);
    vec2 base=anchor+.62*vec2(sin(a),cos(a));
    vec3 c=branch(back,p-anchor,a,px);
    vec2 q=localAxis(p-base,.245+.22*w.x+.052*sin(t-.5))/1.17;
    float roll=.29+.75*w.y;
    // Invert a shallow cup projected about the petiole axis
    q.x/=cos(roll);
    q.x+=.14*sin(roll)*q.x*q.x;
    q.y+=.043*q.x*q.x;
    float best=5.0;
    vec2 uv=vec2(0.0);
    float id=0.0;
    for(int i=-3;i<=3;i++){
        float k=float(i);
        float len=1.0-.056*k*k+.075*(hash11(k+9.0)-.5);
        vec2 b=localAxis(q,k*.663+.03*sin(8.0*k)+.022*w.z*cos(4.0*k))/len;
        float h=clamp(b.y,0.0,1.0);
        b.x+=h*h*(.078*sin(k*11.0+1.0)+.029*w.z*sin(7.0*h+k));
        float width=.165*pow(max(0.0,sin(3.141593*pow(h,.68))),1.45)+.036*(1.0-h);
        float tooth=fract(h*17.0+.15*sin(29.0*h+k)+.25*sign(b.x));
        width*=.93+.12*(tooth-smoothstep(.85,1.0,tooth))+.04*sin(41.0*h+k);
        float sd=max(abs(b.x)-width,max(-.012-b.y,b.y-1.0))*len;
        if(sd<best){best=sd;uv=b;id=k;}
    }
    if(best<px){
        float h=uv.y;
        float r=abs(uv.x);
        // Blend into a continuous material around the shared base.
        vec2 tissue=uv+id*2.0;
        vec2 stain=q+.025*vec2(valueNoise(q*18.0),valueNoise(q*19.0+9.0));
        float coarse=valueNoise(stain*4.3);
        float mid=valueNoise(stain*16.0);
        float fine=valueNoise(q*58.0);
        float grain=valueNoise(q*148.0);
        float v=h-(.74+.14*sin(h*11.0+id))*r-1.65*r*r+.012*sin(h*16.0+id)+.019*sign(uv.x)+.009*mid;
        float rib=abs(fract(v*10.7)-.5)*.093;
        float cell=voronoiBorder(vec2(uv.x,v)*55.0+mid,1.0).x;
        float net=exp(-cell*9.0);
        float pigment=.53*coarse+.28*mid+.13*fine+.06*grain;
        float fold=.45*sin(uv.x*19.0+h*3.0+id)+.15*sin(v*67.23)+.16*mid;
        float light=.32+.93*sqrA(cos(fold+roll+.42*id));
        float gold=smoothstep(.18,.99,pigment+.67*r+.19*q.x-.105*h);
        vec3 leaf=mix(vec3(.24,.001,.004),vec3(3.1,.039,.006),gold)*light;
        leaf+=vec3(2.0,.82,.028)*gold*gold*gold;
        leaf*=.95+.21*grain-.22*net;
        leaf*=1.0-.47*exp(-rib*184.0)-.39*exp(-r*57.0);
        // Fade side veins into the lamina where adjacent lobes meet.
        float taper=1.0-smoothstep(.075,.173,r);
        leaf+=vec3(1.12,.32,.038)*exp(-rib*480.0)*(1.0-h*.7)*(.31+.69*taper);
        float rad=.007-.005*h;
        leaf+=vec3(1.55,.54,.073)*(1.0-smoothstep(rad*.2,rad+px,r))*exp(-abs(uv.x-.002)/rad);
        leaf*=.47+.53*smoothstep(.0,.17,length(q));
        leaf+=vec3(1.6,.52,.045)*exp(min(0.0,best)*215.0);
        // Shadow below the petiole and cool reflection on the curled cuticle.
        leaf*=1.0-.49*exp(-abs(q.x+.05*q.y)*39.0-abs(q.y)*6.0);
        leaf+=vec3(.054,.073,.09)*exp(-sqrA((fold+roll-.64+.16*fine)*5.0))*(.45+.65*grain);
        float clearZone=id==0.0 ? smoothstep(.066,.079,length(uv-vec2(.061,.442))) : 1.0;
        leaf=mix(leaf,dew(leaf,tissue,px,roll),clearZone*smoothstep(.013,.046,-best));
        if(id==0.0){
            leaf=dropCap(leaf,uv-vec2(.061,.442),.034,px,roll);
            leaf=dropCap(leaf,uv-vec2(.092,.386),.013,px,roll);
        }
        c=mix(c,leaf,1.0-smoothstep(-px,px,best));
    }
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 p=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    p.y=-p.y;
    vec3 back=grove(p,6.2831853*mod(iTime,3.0)/3.0);
    vec3 c=vec3(0.0);
    for(int i=0;i<4;i++){
        vec2 shift=vec2(float(i%2),float(i/2))-.5;
        c+=.25*picture(p+shift/iResolution.y,1.04/iResolution.y,back);
    }
    c*=exp(-.31*dot(p,p));
    fragColor=vec4(linearToSrgb(c/(1.0+c)),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
