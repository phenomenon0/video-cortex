#version 300 es
// float almostIdentity(float x, float m, float n) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/common/fn-012-almostIdentity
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
// Returns x when x > m; smoothly bottoms out at n when x -> 0. Needs 2n < m.
float almostIdentity(float x, float m, float n) {
    if (x > m) return x;
    float a = 2.0 * n - m;
    float b = 2.0 * m - 3.0 * n;
    float t = x / m;
    return (a * t + b) * t * t + n;
}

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
// Wildflower | @render time=0.58
const float knee=.133, minimumRadius=.049;
const float poolY=-.665;
float phase,lift;
vec3 center;
mat2 spin2(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
vec3 localWood(vec3 p){
    p-=center;
    p.xz=spin2(.53)*p.xz;
    p.xy=spin2(-.316)*p.xy;
    return p;
}
float joinWet(float a,float b,float k){
    float h=max(k-abs(a-b),0.);
    return min(a,b)-.25*h*h/k;
}
float lip(float x,float r,float i){
    vec2 d=abs(vec2(x-i*.222,r))-vec2(.029,.335-.024*i*i);
    return length(max(d,0.))+min(max(d.x,d.y),0.)-.049;
}
float timber(vec3 q){
    float r=length(q.yz);
    float i=clamp(floor(q.x/.222),-2.,1.);
    float rim=min(lip(q.x,r,i),lip(q.x,r,i+1.));
    float spindle=max(-.464-q.x,r-(.101+.088*(1.-smoothstep(.43,.675,q.x))+.02*smoothstep(.9,1.9,q.x)));
    return joinWet(rim,spindle,.029);
}
vec2 threadCenter(float t){
    return center.xz+vec2(-.235+.035*sin(phase-2.+2.*t),.142);
}
float radiusAt(float t){
    float raw=.114*(1.-lift)+1.14*(min(.634,t)-.31)*(min(.634,t)-.31);
    return almostIdentity(raw,knee,minimumRadius);
}
vec2 field(vec3 p){
    vec3 q=localWood(p);
    float wood=timber(q);
    float h=p.y-poolY;
    float t=clamp(h/(center.y-poolY),0.,1.);
    float r=length(p.xz-threadCenter(t));
    float neck=radiusAt(t);
    // Round the buried upper cap as the dipper settles.
    float thread=length(vec2(r,max(0.,p.y-center.y+.281)))-neck;
    // A film wicks around each lip and pools between the lower ribs.
    float depth=smoothstep(.13,.52,center.y-p.y+.242+.06*cos(q.x*6.)+.023*sin(18.*q.z+4.*q.x));
    float coat=wood+.017-.061*depth+.085*smoothstep(.49,.65,q.x);
    vec3 b=q;
    b.x-=clamp(q.x,-.355,.337);
    b.y+=.197;
    float reservoir=length(b*vec3(1.,1.,.72))-.208+.15*q.x*q.x;
    float honey=joinWet(joinWet(coat,reservoir,.066),thread,.147);
    vec3 drop=q-vec3(.218,-.387-.024*sin(phase-.75),.07);
    honey=joinWet(honey,length(drop*vec3(1.,.76,1.))-.099,.117);
    return vec2(wood,joinWet(honey,h,.18));
}
float scene(vec3 p){vec2 d=field(p);return min(d.x,d.y);}
vec3 orchard(vec2 p){
    vec3 c=mix(vec3(.006,.012,.013),vec3(.065,.145,.154),smoothstep(.17,.89,valueNoise(p*1.65)));
    c*=.2+valueNoise(p*3.7);
    for(int i=0;i<31;i++){
        vec2 id=vec2(float(i),19.);
        vec2 v=hash22(id)*vec2(4.,2.3)-vec2(2.,1.);
        float rad=.039+.17*hash12(id+3.);
        float u=length(p-v)/rad;
        c+=vec3(1.,.61,.24)*(.08+.48*hash12(id+7.))*(1.-smoothstep(.57,1.32,u));
    }
    return c*(.33+1.75*smoothstep(-.55,1.55,-p.x))+vec3(1.,.46,.105)*exp(-3.9*length(p+vec2(1.45,-.47)));
}
float band(float x,float w,float blur){return 1.-smoothstep(w,w+blur,abs(x));}
vec3 studio(vec3 r,float blur){
    float left=band(r.x+.785+.07*r.y,.034,blur)*band(r.y-.26,.32,blur);
    left*=.32+.68*smoothstep(-.15,.52,r.y);
    float slit=band(r.x+.575,.018,blur)*band(r.y-.26,.39,blur);
    float right=band(r.x-.78+.11*r.y,.023,blur)*band(r.y-.04,.48,blur);
    float sky=smoothstep(.76,.88,r.y);
    return vec3(.82,.93,1.)*(29.*left+13.*slit+18.*right+2.*sky)
       +vec3(1.,.82,.46)*(44.*smoothstep(.925,.991,-r.x)+11.*band(r.y-.54,.015,blur)*smoothstep(.25,.75,-r.z));
}
float grain(vec3 q){
    vec2 uv=q.yz+vec2(.44,.08)+.024*valueNoise(q.xy*4.);
    float ring=length(uv)*39.+.7*valueNoise(uv*23.);
    float fibre=valueNoise(vec2(q.x*12.,ring*4.8));
    return .36*valueNoise(vec2(ring*.8,q.x*2.))+.42*fibre+.22*smoothstep(.0,.31,abs(fract(ring)-.5));
}
vec3 maple(vec3 q,vec3 n,vec3 r){
    float g=grain(q);
    // Fine longitudinal pores and interrupted tool tracks on the turned edge.
    float crossGrain=q.y+.46*q.z+.019*valueNoise(q.xy*5.);
    float pore=valueNoise(vec2(q.x*51.,crossGrain*220.));
    float vessels=smoothstep(.64,.91,valueNoise(vec2(q.x*23.,crossGrain*156.)));
    float lathe=sin(916.*q.x+g*2.)*smoothstep(.21,.32,length(q.yz));
    vec3 a=mix(vec3(.166,.042,.008),vec3(.95,.51,.175),g*g+.21*pore);
    a*=1.-.41*vessels+.082*lathe;
    // Crevice occlusion from the actual neighbouring lips.
    float occlusion=0.;
    for(int i=1;i<=4;i++){
        float stepD=.034*float(i);
        occlusion+=max(0.,stepD-timber(q+localWood(center+n)*stepD))/stepD;
    }
    float ao=.19+.81*smoothstep(.18,.39,length(q.yz)+.194*smoothstep(.49,.73,q.x));
    float key=max(dot(n,normalize(vec3(-.84,.62,.18))),0.);
    return ao*exp(-.49*occlusion)*(a*(.135+1.62*key+.13*n.y)+studio(r,.26)*.003*(.4+g));
}
// Tiny air inclusions in two layers. Integral travel in texture space per loop.
vec3 inclusions(vec2 uv, float density,float period){
    vec2 cell=floor(uv);
    cell.y=mod(cell.y,period);
    vec2 seed=hash22(cell);
    vec2 v=fract(uv)-.5-.57*(seed-.5);
    float size=.043+.12*pow(seed.y,5.);
    float radius=length(v);
    float edge=1.-smoothstep(size-.044,size+.047,radius);
    float dotLight=1.-smoothstep(.0,.062,length(v-vec2(-.35,.43)*size));
    return step(seed.x,density)*vec3(edge,dotLight,edge*smoothstep(.0,size,-v.y));
}
vec3 surface(vec3 p,vec3 rd){
    vec2 e=vec2(.0013,0);
    vec3 n=normalize(vec3(scene(p+e.xyy)-scene(p-e.xyy),scene(p+e.yxy)-scene(p-e.yxy),scene(p+e.yyx)-scene(p-e.yyx)));
    vec2 d=field(p);
    vec3 q=localWood(p);
    vec3 r=reflect(rd,n);
    if(d.x<d.y)return maple(q,n,r);
    float h=p.y-poolY;
    vec2 delta=p.xz-threadCenter(0.);
    float rho=length(delta);
    float t=h/(center.y-poolY);
    float f=.036+.964*pow(1.-clamp(dot(-rd,n),0.,1.),5.);
    vec3 incoming=refract(rd,n,.68);
    float path=min(2.*radiusAt(t)*max(.35,n.z),.55);
    vec3 trans=exp(-vec3(.98,6.7,24.)*path);
    vec3 back=vec3(4.1,1.93,.36)*(.061+3.9*smoothstep(.07,.58,incoming.x)+.8*band(incoming.x+.32,.035,.08)+.53*band(incoming.x-.21,.015,.04));
    vec3 c=back*trans;
    float woodBehind=timber(localWood(p+incoming*.077));
    vec3 under=vec3(.62,.184,.012)*(.68+.28*grain(q))*(.18+.72*max(n.y,0.)+.77*smoothstep(.33,.5,length(q.yz)));
    c=mix(under,c,smoothstep(-.045,.09,woodBehind));
    float flow=p.x-center.x;
    float strand=(p.x-threadCenter(t).x)*.083/radiusAt(t);
    vec2 uv=vec2(mix(strand,flow,smoothstep(.43,.69,t)),h);
    vec3 air=inclusions(uv*13.+vec2(0.,phase*.95492966),.35,6.)
            +inclusions(uv*21.+vec2(2.,phase*1.43239449),.23,9.)*.55;
    air*=smoothstep(.023,.088,h)*smoothstep(.012,.048,d.x)*smoothstep(.1,.6,n.z);
    c=c*(1.-.68*air.x)+vec3(1.,.69,.25)*(1.98*air.y+.53*air.z);
    if(h<.075){
        vec2 dir=delta/max(.001,rho);
        float ripple=sin(43.*rho-2.*phase)*exp(-2.2*rho);
        n=normalize(n+vec3(dir.x,0,dir.y)*.21*ripple*(1.-smoothstep(.0,.065,h)));
        r=reflect(rd,n);
        f=.036+.964*pow(1.-clamp(dot(-rd,n),0.,1.),5.);
        float shadow=exp(-2.*dot(p.xz-center.xz,p.xz-center.xz));
        float caustic=exp(-7.*abs(p.x+.97+.15*sin(4.*p.z)));
        vec3 pool=vec3(.235,.048,.002)*(.56+.25*ripple+.6*valueNoise(p.xz*2.)+1.65*caustic)*(1.-.86*shadow);
        vec3 reflection=orchard(vec2(p.x,.5+.4*p.z));
        float blocked=1.;
        for(int i=1;i<=22;i++){
            vec3 v=p+r*(float(i)*.071);
            float u=clamp((v.y-poolY)/(center.y-poolY),0.,1.);
            blocked=min(blocked,min(timber(localWood(v)),length(v.xz-threadCenter(u))-radiusAt(u)));
        }
        reflection=mix(vec3(.12,.022,.002),reflection,smoothstep(-.04,.06,blocked));
        c=mix(pool+reflection*1.1,c,smoothstep(.003,.065,h));
    }
    return c*(1.-f)+studio(r,.026)*f;
}
vec3 shot(vec2 uv){
    vec3 rd=normalize(vec3(0,-.28,-1));
    vec3 ro=vec3(uv.x,-rd.z*uv.y,rd.y*uv.y)-rd*1.35;
    float s=0.;
    for(int j=0;j<126;j++){
        float d=scene(ro+rd*s);
        if(d<.00032||s>2.55)break;
        s+=.81*d;
    }
    vec3 p=ro+s*rd;
    vec3 bg=orchard(uv);
    if(s>2.55||scene(p)>.001)return bg;
    return mix(surface(p,rd),bg,smoothstep(1.95,2.55,s));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    lift=.5+.5*sin(phase);
    center=vec3(-.124+.112*lift,.22+.207*lift,0);
    vec3 result=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=spin2(float(i)*1.5707963)*vec2(.125,.375);
        vec2 uv=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        result+=.25*tonemapAgXPunchy(shot(uv*.964+vec2(.025,.014))*(1.15-.14*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(result)+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
