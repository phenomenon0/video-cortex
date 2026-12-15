#version 300 es
// float smin(float a, float b, float k) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/operators/fn-126-smin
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

// ---- shader-skills library: sdf3d ----
// Ellipsoid with semi-axes r. A fast approximation: the zero set is exact and the field is a bound outside for aspect ratios up to about 2:1. Inside, and for more stretched ellipsoids, the gradient exceeds 1 (measured: 2.5 at 4:1). March with stepScale 0.7-0.8 there, or build long shapes from sdCapsule / sdRoundCone instead.
float sdEllipsoid(vec3 p, vec3 r) {
    float k0 = length(p / r);
    float k1 = length(p / (r * r));
    if (k1 < 1e-8) return -min(r.x, min(r.y, r.z));
    return k0 * (k0 - 1.0) / k1;
}

// ---- shader-skills library: operators ----
// Smooth union (polynomial, C1). Blends where |a - b| < k, with a max bulge of k/4.
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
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

// ---- shader ----
// Rain singer • strawberry poison frog
// @render time=1.2
const float JOIN=.19;
const vec3 EYE=vec3(.564,1.303,.697);
// The shoulder lifts after the initial intake. Keep toe anchors fixed.
float call, lift, phaseA;
float bone(vec3 p,vec3 a,vec3 b,float r,float s){
    vec3 v=b-a;
    float t=clamp(dot(p-a,v)/dot(v,v),0.,1.);
    return length(p-a-t*v)-mix(r,s,t);
}
vec3 head(vec3 p){
    p.x=abs(p.x);
    p.y-=lift;
    return p;
}
float limb(vec3 p){
    float side=sign(p.x);
    p.x=abs(p.x);
    p.z+=.10*side;
    vec3 wrist=vec3(.86,.105,.69);
    vec3 elbow=vec3(.964,.43,-.06);
    float d=bone(p,vec3(.53,.79+lift,.18),elbow,.201,.136);
    d=smin(d,bone(p,elbow,wrist,.17,.085),.073);
    d=smin(d,sdEllipsoid(p-wrist,vec3(.147,.10,.15)),.06);
    for(int i=0;i<4;i++){
        float j=float(i)-1.5;
        vec3 a=wrist+vec3(.062*j,-.04,.046);
        vec3 b=vec3(.91+.153*j,.047,.919-.043*j*j);
        vec3 c=vec3(.963+.275*j,.032,1.266-.119*j*j-.056*j);
        float finger=smin(bone(p,a,b,.047,.032),bone(p,b,c,.031,.024),.018);
        finger=smin(finger,sdEllipsoid(p-c,vec3(.061,.034,.069)),.028);
        d=smin(d,finger,.03);
    }
    vec3 q=p-vec3(.728,.535,-.829);
    q.y+=.29*q.z;
    float leg=sdEllipsoid(q,vec3(.394,.405,.791));
    leg=smin(leg,bone(p,vec3(.885,.297,-.316),vec3(.83,.152,-1.467),.189,.127),.08);
    leg=smin(leg,bone(p,vec3(.83,.152,-1.467),vec3(1.16,.064,-.55),.104,.061),.051);
    for(int i=0;i<3;i++){
        float j=float(i)-1.;
        vec3 a=vec3(1.16,.064,-.55);
        vec3 b=vec3(1.244+.084*j,.037,-.398-.034*j);
        vec3 c=vec3(1.29+.136*j,.031,-.174-.057*j*j-.08*j);
        float toe=smin(bone(p,a,b,.037,.026),bone(p,b,c,.026,.018),.014);
        leg=smin(leg,smin(toe,sdEllipsoid(p-c,vec3(.046,.032,.061)),.021),.026);
    }
    return min(d,leg);
}
float mouth(vec3 h){
    return h.y-.852-.114*(h.z-.76)+.076*sin(3.8*(h.z-.46));
}
float nose(vec3 h){
    return length((h-vec3(.286,1.082,1.264))*vec3(1.,1.,.68));
}
float lid(vec3 h){
    vec3 v=h-EYE;
    float depth=dot(v,normalize(vec3(.81,.16,.56)));
    return length(vec2(length(v)-.245,depth-.117+.25*v.y))-.026;
}
vec2 map(vec3 p){
    vec3 h=head(p);
    float face=sdEllipsoid(h-vec3(0,1.,.486),vec3(.79,.474,.775));
    face=smin(face,sdEllipsoid(h-vec3(0,.948,1.),vec3(.53,.277,.389)),.128);
    face=smin(face,length(h-EYE+vec3(.083,.036,.107))-.321,.128);
    vec3 q=p-vec3(0,.784+lift*.47,-.54);
    q.y-=.19*q.z;
    float torso=sdEllipsoid(q,vec3(.809,.64,1.19));
    float d=smin(face,torso,.32);
    // JOIN controls the width of the jaw-to-vocal-sac fillet.
    float sac=length(h-vec3(0,.658,.74+.104*call))-(.359+.234*call);
    d=smin(d,sac,JOIN);
    d=smin(d,lid(h),.026);
    float crease=abs(mouth(h));
    d+=smoothstep(.34,.69,h.z)*(.012*exp(-96.*crease)-.008*exp(-55.*abs(crease-.032)));
    d+=.013*(1.-smoothstep(.019,.048,nose(h)));
    float legs=limb(p);
    d=smin(d,legs,.131);
    float eye=length(h-EYE)-.242;
    return eye<d?vec2(eye,2):vec2(d,1.+.5*smoothstep(.002,.064,legs-d));
}
vec3 jungle(vec2 uv){
    float l=valueNoise(uv*2.8)*.75+.25*valueNoise(uv*7.);
    vec3 c=vec3(.015,.067,.063)*l*l;
    for(int i=0;i<38;i++){
        vec3 u=hash33(vec3(i,2,8));
        float r=.05+.26*u.z;
        float d=length(uv-(u.xy-.5)*vec2(4,2.6));
        c+=mix(vec3(.06,.26,.22),vec3(.68,.71,.29),1.-u.x)*u.y*u.z*.27*(1.-smoothstep(.67*r,1.27*r,d));
    }
    return c;
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.001,0);
    return normalize(vec3(map(p+e.xyy).x-map(p-e.xyy).x,map(p+e.yxy).x-map(p-e.yxy).x,map(p+e.yyx).x-map(p-e.yyx).x));
}
float shade(vec3 p,vec3 l){
    float a=1.,t=.012;
    for(int i=0;i<25;i++){
        float d=map(p+t*l).x;
        a=min(a,4.*d/t);
        t+=max(.007,d*.8);
        if(a<.01||t>3.)break;
    }
    return clamp(a,0.,1.);
}
float vein(vec2 uv){
    float x=uv.y+.55*abs(uv.x)+.054*sin(uv.x*3.);
    return exp(-abs(uv.x)*28.)+.48*exp(-abs(fract(2.4*x)-.5)*28.)+.094*valueNoise(vec2(x*68.,uv.x*5.));
}
// Find the nearest spherical cap above the leaf. Each bead is pinned to a
// different waxy patch. Only the cap above the contact plane is visible.
float dew(vec3 ro,vec3 rd,inout float limit,out vec3 norm,out float contact){
    float radius=0.;
    contact=1.;
    vec2 leaf=(ro+limit*rd).xz;
    for(int i=0;i<88;i++){
        vec3 seed=hash33(vec3(i,57,9));
        float r=.012+.076*seed.z*seed.z*seed.z;
        vec2 pos=seed.xy*vec2(4.7,4.9)-vec2(1.85,2.23);
        if((abs(pos.x)<1.54&&abs(pos.y)<1.52)||length(pos)>2.73)continue;
        vec2 delta=(leaf-pos)/r;
        float shadeD=length(delta-vec2(.44,-.45));
        contact*=.32+.68*smoothstep(.64,1.74,shadeD);
        vec3 oc=ro-vec3(pos.x,.29*r,pos.y);
        float b=dot(oc,rd);
        vec3 offset=oc-b*rd;
        float disc=r*r-dot(offset,offset);
        if(disc>0.){
            float t=-b-sqrt(disc);
            if(t<limit){
                limit=t;
                norm=normalize(offset-rd*sqrt(disc));
                radius=r;
            }
        }
    }
    return radius;
}
vec3 photo(vec2 uv){
    vec3 aim=vec3(0,.671,-.02);
    vec3 w=normalize(vec3(.92,.162,.49));
    vec3 u=normalize(cross(vec3(0,1,0),w)),v=cross(w,u);
    vec3 ro=aim+8.*w,rd=normalize(uv.x*u+uv.y*v-5.71*w);
    float ground=-ro.y/min(-.0001,rd.y);
    float t=4.8,id=0.;
    for(int i=0;i<136;i++){
        vec2 h=map(ro+t*rd);
        if(h.x<.00055){id=h.y;break;}
        t+=.63*h.x;
        if(t>10.3||(rd.y<0.&&t>ground))break;
    }
    if(id==0.)t=ground;
    vec3 dn=vec3(0);
    float bead=0.,contact=1.;
    if(id==0.)bead=dew(ro,rd,t,dn,contact);
    vec3 p=ro+t*rd;
    vec3 bg=jungle(uv);
    if(id==0.&&(t>11.||rd.y>=0.))return bg;
    vec3 n=vec3(0,1,0);
    if(id>0.)n=normalAt(p);
    vec3 l=normalize(vec3(-.59,.61,.56));
    float shadow=shade(p+.006*n,l);
    float ao=clamp(.3+.7*map(p+n*.216).x/.216,.15,1.);
    vec3 base;
    float gloss=.146;
    if(id==0.){
        vec2 q=p.xz;
        float f=vein(q);
        n=normalize(vec3(1.5*(f-vein(q+vec2(.006,0))),1.,1.5*(f-vein(q+vec2(0,.006)))));
        base=mix(vec3(.004,.024,.013),vec3(.07,.14,.024),f*.67+valueNoise(q*3.)*.19);
        base*=contact*(.73+.41*valueNoise(q*37.)+.16*valueNoise(q*108.));
        gloss=.022;
        if(bead>0.){
            n=dn;
            vec3 through=refract(rd,n,.75188);
            vec2 focus=q+through.xz*(p.y/max(.08,-through.y));
            base=vec3(.075,.21,.024)*(.15+vein(focus)+3.2*pow(max(0.,dot(n,normalize(vec3(.86,.04,-.4)))),8.));
            gloss=.88;
        }
    }else{
        vec3 h=head(p);
        // Map the expanding membrane back to its resting radius.
        vec3 center=vec3(0,.658,.74+.104*call);
        float throat=(1.-smoothstep(-.155,.003,mouth(h)))*smoothstep(.26,.54,h.z)*(1.-smoothstep(.52,.71,h.x));
        throat*=smoothstep(1.05,1.46,id);
        vec3 st=p;
        st.y-=lift*smoothstep(.1,.98,p.y);
        st=mix(st,(vec3(p.x,h.yz)-center)*(.359/(.359+.234*call))+vec3(0,.658,.74),throat);
        float spots=valueNoise(st*6.5)+.17*valueNoise(st*20.);
        float blue=(1.-smoothstep(1.05,1.46,id))*(1.-smoothstep(.61,.86,p.y+.1*spots));
        base=mix(vec3(.55,.024,.004),vec3(.015,.094,.27),blue);
        base*=1.-.968*smoothstep(.85-.17*blue,.889-.17*blue,spots);
        float fold=valueNoise(vec2(st.x*97.+3.*valueNoise(st*13.),st.y*18.+st.z*10.));
        base=mix(base,vec3(.56,.143,.032)*(.66+.34*fold+.22*valueNoise(st*32.)),throat);
        base*=.42+.58*smoothstep(.0,.063,lid(h));
        float lip=abs(mouth(h));
        float nostril=nose(h);
        base*=1.-.94*exp(-lip*142.)*smoothstep(.37,.69,h.z);
        base*=.04+.96*smoothstep(.026,.048,nostril);
        if(id==2.){
            vec3 en=normalize(h-EYE);
            vec3 axis=normalize(vec3(.86,.064,.49+.064*sin(phaseA-.46)));
            vec2 disc=vec2(dot(en,normalize(cross(axis,vec3(0,1,0)))),en.y-.064);
            float iris=length(disc);
            float a=atan(disc.y,disc.x+.000001);
            float threads=valueNoise(vec2(a*62.,iris*9.))+.48*valueNoise(vec2(a*20.,iris*4.));
            base=vec3(.001)+vec3(.23,.117,.036)*smoothstep(.57,.61,iris)*(1.-smoothstep(.735,.825,iris))*threads*threads;
            gloss=1.;
        }else{
            vec3 tex=st*53.;
            vec3 grad=vec3(valueNoise(tex+vec3(.24,0,0))-valueNoise(tex-vec3(.24,0,0)),
                valueNoise(tex+vec3(0,.24,0))-valueNoise(tex-vec3(0,.24,0)),
                valueNoise(tex+vec3(0,0,.24))-valueNoise(tex-vec3(0,0,.24)));
            n=normalize(n+.24*grad);
            base*=.7+.44*valueNoise(tex)+.16*valueNoise(st*133.);
        }
    }
    vec3 r=reflect(rd,n);
    vec3 fill=normalize(vec3(.8,.61,.47));
    vec3 rim=normalize(vec3(-.36,.58,-.89));
    float edge=max(0.,dot(n,rim));
    float wrap=max(0.,.18+.82*dot(n,l))*shadow;
    float front=max(0.,dot(n,fill));
    vec3 light=vec3(.14,.18,.24)*(.74+.41*n.y)*ao+vec3(3.2,2.85,2.4)*wrap;
    light+=ao*(vec3(.47,.49,.52)*front+vec3(2.1,3.1,3.6)*edge*edge);
    vec3 c=base*light;
    float fres=pow(1.-clamp(-dot(n,rd),0.,1.),4.);
    vec3 env=vec3(.095,.16,.22)*max(0.,r.y);
    env+=vec3(6.,7.,7.)*pow(max(dot(r,rim),0.),39.);
    env+=vec3(3.)*pow(max(dot(r,l),0.),61.)*shadow;
    env+=vec3(1.4)*pow(max(dot(r,fill),0.),116.);
    if(id==2.||bead>0.){
        float canopy=valueNoise(r*8.)+.5*valueNoise(r*22.);
        env*=.09;
        env+=vec3(.42,.63,.75)*smoothstep(.24,.84,r.y)*smoothstep(.48,1.,canopy);
        env+=vec3(8.)*(1.-smoothstep(.09,.146,length(r-l)));
    }
    if(bead>0.){
        env=vec3(.27,.46,.51)*smoothstep(.34,.95,r.y);
        env+=vec3(9.)*pow(max(0.,dot(r,normalize(vec3(-.23,.93,.26)))),37.);
        env+=vec3(1.,1.2,.86)*pow(max(0.,dot(r,fill)),25.);
        c+=vec3(.12,.23,.022)*exp(-abs(n.y+.046)*11.);
    }
    c+=gloss*ao*env*(.55+3.*fres);
    if(id==0.)c=mix(c,bg,smoothstep(8.55,10.1,t));
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phaseA=6.2831853*fract(iTime/3.);
    call=.5-.5*cos(phaseA+.28*sin(phaseA));
    lift=.073*call-.021*sin(phaseA);
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 jitter=vec2(.125,.375);
        if(i==1)jitter=vec2(-.375,.125);
        if(i==2)jitter=vec2(-.125,-.375);
        if(i==3)jitter=vec2(.375,-.125);
        c+=.25*tonemapAgXPunchy(photo(uv+2.*jitter/iResolution.y)*1.24);
    }
    fragColor=vec4(linearToSrgb(c),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
