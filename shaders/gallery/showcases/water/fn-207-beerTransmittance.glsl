#version 300 es
// vec3 beerTransmittance(vec3 extinction, float pathLength) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/water/fn-207-beerTransmittance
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
// Acacia | against the apiary window
// @render time=0.40
#define DEBUG_MODE 0 // 6 shows first-segment transmittance

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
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

// ---- shader-skills library: water ----
// Exact unpolarized dielectric Fresnel for a positive incident cosine and positive refractive indices. Returns 1 for total internal reflection. Caller chooses etaIncident/etaTransmitted for the ray's side.
float fresnelDielectric(float cosIncident, float etaIncident, float etaTransmitted) {
    float ci = clamp(abs(cosIncident),0.0,1.0);
    float ei = max(etaIncident,0.000001), et = max(etaTransmitted,0.000001);
    if (abs(ei-et)<0.0000001) return 0.0;
    float sinT2 = (ei*ei)/(et*et)*max(0.0,1.0-ci*ci);
    if (sinT2>=1.0) return 1.0;
    float ct = sqrt(max(0.0,1.0-sinT2));
    float rs = (ei*ci-et*ct)/max(ei*ci+et*ct,0.000001);
    float rp = (et*ci-ei*ct)/max(et*ci+ei*ct,0.000001);
    return clamp(0.5*(rs*rs+rp*rp),0.0,1.0);
}
// Beer-Lambert RGB transmittance exp(-extinction*pathLength). Negative extinction/path is clamped to zero. Use the refracted optical path, not vertical water depth. Attenuation alone does not add scattered light.
vec3 beerTransmittance(vec3 extinction, float pathLength) {
    return exp(-max(extinction,vec3(0.0))*max(pathLength,0.0));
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

// ---- shader ----
const vec3 dye=vec3(1.25,5.25,23.);
const float eta=1.49;
float phase, lift;
mat3 basis;
vec3 center, spout;
vec3 localPos(vec3 p){return (p-center)*basis;}
float melt(float a,float b,float k){
    float h=max(0.,1.-abs(a-b)/k);
    return min(a,b)-.25*k*h*h;
}
float corner(vec2 d,float r){
    d+=r;
    return length(max(d,0.))+min(max(d.x,d.y),0.)-r;
}
float wood(vec3 q){
    float r=length(q.yz);
    float nearId=floor(q.x/.38+2.5);
    float disc=10.;
    for(int j=0;j<2;j++){
        float id=clamp(nearId+float(j),0.,5.);
        float x=(id-2.5)*.38;
        disc=min(disc,corner(vec2(abs(q.x-x)-.112,r-.596+.135*x*x),.046));
    }
    float core=corner(vec2(abs(q.x)-1.,r-.33),.09);
    float stem=r-.166-.016*cos(4.*q.x)-.028*exp(-110.*(q.x-1.38)*(q.x-1.38))-.072*smoothstep(1.8,3.4,q.x);
    return melt(min(core,disc),max(stem,-q.x),.06);
}
float sq(float x){return x*x;}
float syrup(vec3 p){
    vec3 q=localPos(p);
    float a=sign(q.x)*melt(abs(q.x),.95,.10);
    float sag=.5+.5*sin(phase+3.*a);
    float low=smoothstep(.15,.74,-q.y);
    float r=.732-.128*a*a+(.032-.018*low)*cos(a*16.535+3.14159+.65*sin(phase+q.y*5.+a*4.));
    r+=.016*sin(q.y*5.+a*7.+phase)+low*(.065+.072*sag)+.011*sin(q.z*9.+a*6.-phase);
    float d=corner(vec2(abs(q.x)-1.224,length(q.yz)-r),.182);
    // Meniscus climbs the spindle at the wet/dry transition.
    d=melt(d,corner(vec2(abs(q.x-1.16)-.185,length(q.yz)-.201),.058),.119);
    vec3 s=p-spout;
    s.x+=.025*sin(phase+s.y*3.);
    float w=.092+.012*cos(s.y*8.+phase*2.)+.177*exp(min(0.,s.y*4.));
    float strand=max(length(s.xz)-w,s.y);
    vec3 drop=q-vec3(.36,-.82-.065*sag,.135);
    drop.x-=.27*drop.y;
    d=melt(d,length(drop)-.147,.17);
    return melt(d,strand,.31);
}
vec3 normAt(vec3 p,bool dry){
    vec2 e=vec2(.001,0.);
    vec3 g;
    for(int i=0;i<3;i++){
        vec3 b=vec3(0);b[i]=e.x;
        g[i]=dry?wood(localPos(p+b))-wood(localPos(p-b)):syrup(p+b)-syrup(p-b);
    }
    return g/max(.000001,length(g));
}

float windowPane(vec2 uv,vec2 size,float blur){
    vec2 d=abs(uv)-size;
    return 1.-smoothstep(-blur,blur,max(d.x,d.y));
}
vec3 studio(vec3 r){
    vec3 c=vec3(.009,.014,.018);
    vec2 uv=r.xz/max(.001,r.y);
    float pane=windowPane(uv+vec2(.65,-.42),vec2(.34,.44),.045);
    pane*=smoothstep(.009,.04,abs(uv.x+.56));
    c+=pane*vec3(21.,24.,26.);
    c+=vec3(5.,3.,1.)*windowPane(uv-vec2(1.6,.3),vec2(.1,.96),.085);
    c+=vec3(.37,.21,.09)*exp(-42.*sq(r.y+.86));
    c+=vec3(.24,.15,.08)*smoothstep(.15,.96,-r.z)+vec3(3.5,3.,2.)*smoothstep(.925,.997,-r.z);
    c+=vec3(34.,21.,7.)*smoothstep(.96,.995,dot(r,normalize(vec3(-.78,.26,-.84))));
    c+=vec3(10.,6.,2.)*smoothstep(.964,.99,dot(r,normalize(vec3(1.,-.23,-.78))));
    c+=vec3(4.,5.,6.)*smoothstep(.99,.999,dot(r,normalize(vec3(-1.,.24,.2))));
    c+=vec3(1.,.65,.36)*windowPane(r.xy-vec2(.38,.21),vec2(.046,.52),.035)*smoothstep(.4,.7,r.z);
    return c;
}
vec3 timber(vec3 p){
    vec3 q=localPos(p),n=normAt(p,true);
    float rings=length(q.yz+vec2(.24,.32))+.036*valueNoise(q*5.);
    q.yz+=.011*sin(q.x*3.+q.zy*6.)+.003*valueNoise(q*12.);
    float grain=valueNoise(vec3(8.,122.,122.)*q);
    float fiber=valueNoise(vec3(2.,36.,36.)*q);
    float bands=sin(136.*rings+fiber*3.);
    vec3 albedo=mix(vec3(.23,.069,.018),vec3(.98,.54,.19),clamp(.48*grain+.58*fiber+.18*bands,0.,1.));
    float pores=smoothstep(.68,.92,valueNoise(q*vec3(21.,113.,113.)));
    albedo*=1.-.45*pores;
    vec3 l=normalize(vec3(-.7,.89,.19));
    float key=max(0.,dot(n,l));
    float ao=clamp(wood(localPos(p+n*.12))/.12,.0,1.);
    float shadow=1.;
    for(int j=1;j<=7;j++){
        float t=.056*float(j);
        shadow=min(shadow,clamp(3.*wood(localPos(p+l*t))/t,0.,1.));
    }
    float wet=1.-smoothstep(1.33,1.41,q.x);
    return mix(.49,1.,smoothstep(1.24,1.61,q.x)+wet*(1.-smoothstep(1.17,1.34,q.x)))*albedo*(vec3(.115,.093,.065)*ao+shadow*key*vec3(1.85,1.6,1.23)+
        vec3(1.34,.73,.24)*max(0.,dot(n,normalize(vec3(.6,-.5,-.6)))))*mix(1.,.84,wet);
}
vec3 orchard(vec2 uv){
    vec2 a=uv*.94;
    float light=valueNoise(a*1.12+vec2(13.,0.))+.24*valueNoise(a*2.3);
    vec3 c=mix(vec3(.002,.005,.008),vec3(.029,.081,.075),smoothstep(.29,1.08,light));
    c+=vec3(.63,.21,.028)*exp(-1.6*length(uv+vec2(1.3,.68)));
    for(int i=0;i<42;i++){
        vec3 rnd=hash33(vec3(i,2,81));
        vec2 v=uv-(rnd.xy-.5)*vec2(6.,3.7);
        float d=length(v)-.036-.124*rnd.z;
        c+=vec3(1.,.62,.28)*(.018+.14*pow(rnd.z,6.))*(1.-smoothstep(-.105,.105,d));
    }
    return c*exp(-.15*dot(uv,uv));
}
vec3 photo(vec2 uv){
    vec3 p=vec3(uv,2.);
    vec3 v=vec3(0,0,-1);
    float h=1.,b=1.;
    for(int i=0;i<90;i++){
        h=syrup(p); b=wood(localPos(p));
        if(min(h,b)<.0006||p.z< -2.)break;
        p+=v*min(h,b)*.78;
    }
    if(min(h,b)>.001)return orchard(uv);
    if(b<h)return timber(p);
    vec3 n=normAt(p,false);
    vec3 ray=refract(v,n,1./eta);
    // Follow normalized interior rays until they meet timber or the sugar-air boundary.
    vec3 light=vec3(0),T=vec3(1),weight=vec3(1);
    float firstPath=0.;
    vec3 start=p;
    for(int bounce=0;bounce<3;bounce++){
        float path=.002;
        vec3 q=start;
        for(int i=0;i<96;i++){
            q=start+ray*path;
            b=wood(localPos(q)); h=-syrup(q);
            if(min(h,b)<.00035)break;
            path+=min(h,b)*.72;
        }
        vec3 segment=beerTransmittance(dye,path);
        if(bounce==0){ T=segment; firstPath=path; }
        weight*=segment;
        if(b<h){
            light+=weight*timber(q);
            break;
        }
        vec3 m=normAt(q,false);
        float fr=fresnelDielectric(clamp(dot(ray,m),0.,1.),eta,1.);
        if(fr<1.)light+=weight*(1.-fr)*studio(refract(ray,-m,eta));
        weight*=fr;
        if(weight.x<.018)break;
        ray=reflect(ray,m);
        start=q-.001*m;
    }
    float f=fresnelDielectric(max(0.,n.z),1.,eta);
#if DEBUG_MODE == 6
    return T;
#endif
    // Shallow air inclusions. Search the eight neighboring cells around
    // the refracted segment midpoint, fading near both material boundaries.
    vec3 u=localPos(p);
    vec3 dir=refract(v,n,1./eta)*basis;
    u+=vec3(.018*sin(phase+4.*u.y),.034*cos(phase+u.x),.012*sin(phase));
    for(int k=0;k<2;k++){
        float density=k==0?6.7:12.8;
        float reach=min(firstPath,.85/density);
        float fall=spout.y-p.y;
        bool flowing=fall>.405;
        vec3 samplePos=u;
        vec3 sampleDir=dir;
        if(flowing){
            samplePos=p-spout;
            samplePos.y+=phase*12./(6.2831853*density);
            sampleDir=refract(v,n,1./eta);
        }
        vec3 anchor=floor((samplePos+.5*reach*sampleDir)*density-.5);
        for(int j=0;j<8;j++){
            vec3 cell=anchor+vec3(j%2,(j/2)%2,j/4);
            vec3 key=cell;
            if(flowing)key.y=mod(key.y,12.);
            if(hash13(key+31.)<.54)continue;
            vec3 rnd=hash33(key+float(k)*43.);
            vec3 rel=(cell+.16+.68*rnd)/density-samplePos;
            float t=dot(rel,sampleDir);
            float radius=(.059+.108*pow(hash13(key),4.))/density;
            vec3 off=sampleDir*t-rel;
            float dist=length(off);
            if(dist<radius+.003 && t>0. && t<reach){
                vec3 nb=(off-sampleDir*sqrt(max(0.,radius*radius-dist*dist)))/radius;
                float rim=smoothstep(.53,.99,dist/radius);
                float spark=smoothstep(.55,.97,dot(nb,normalize(vec3(-.36,.72,.56))));
                vec3 foam=light*(.36+.63*rim)+vec3(2.8,1.8,.71)*(spark+.18*rim)*beerTransmittance(dye,t);
                float visible=smoothstep(.4*radius,1.5*radius,min(t,reach-t));
                visible*=smoothstep(.0,.10,abs(fall-.405));
                light=mix(light,foam,visible*(1.-smoothstep(radius-.003,radius+.003,dist)));
            }
        }
    }
    return mix(light,studio(reflect(v,n)),f);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    lift=sin(phase);
    vec3 x=normalize(vec3(1.,.32+.038*lift,-.54+.055*cos(phase)));
    vec3 z=normalize(cross(x,vec3(0,1,0)));
    basis=mat3(x,cross(z,x),z);
    center=vec3(-.19,.226+.108*lift,0);
    spout=center+basis*vec3(-.77,-.61,0.);
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(i%2,i/2)-.5;
        c+=.25*tonemapAgX(1.18*photo((uv+offset/iResolution.y)*1.52));
    }
    fragColor=vec4(linearToSrgb(c),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
