#version 300 es
// float sdEllipsoid(vec3 p, vec3 r) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-087-sdEllipsoid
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
// Amber sentinel — orthographic macro
// @render time=0.5
#define DEBUG_MODE 0 // 1 socket | 2 normals | 3 materials | 4 height | 5 occlusion | 6 direct light

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
// 2D rotation matrix. `rot2(a) * v` rotates v counter-clockwise by a radians. (cos, sin) is renormalized because GLSL ES leaves trig precision undefined: on SwiftShader and some mobile GPUs a raw cos/sin pair is far enough from unit length that rotations stop preserving distances.
mat2 rot2(float a) {
    vec2 cs = normalize(vec2(cos(a), sin(a)));
    return mat2(cs.x, cs.y, -cs.y, cs.x);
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

// ---- shader-skills library: sdf3d ----
// Ellipsoid with semi-axes r. A fast approximation: the zero set is exact and the field is a bound outside for aspect ratios up to about 2:1. Inside, and for more stretched ellipsoids, the gradient exceeds 1 (measured: 2.5 at 4:1). March with stepScale 0.7-0.8 there, or build long shapes from sdCapsule / sdRoundCone instead.
float sdEllipsoid(vec3 p, vec3 r) {
    float k0 = length(p / r);
    float k1 = length(p / (r * r));
    if (k1 < 1e-8) return -min(r.x, min(r.y, r.z));
    return k0 * (k0 - 1.0) / k1;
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
const vec3 globe=vec3(.94,.86,.69);
const vec3 key=normalize(vec3(-.64,.8,.54));
const float cycle=6.283185307;

float bell(float v){return exp(-v*v);}
float grain(vec2 p){return valueNoise(p)*.58+valueNoise(p*2.21)*.28+valueNoise(p*5.17)*.14;}

// Trace from the crown plane. A footprint rejection keeps the tangent rays cheap.
float crown(vec2 p,vec3 r){
    if(dot(p/r.xy,p/r.xy)>=1.)return 0.;
    float z=r.z;
    for(int j=0;j<42;j++){
        float d=sdEllipsoid(vec3(p,z),r);
        if(d<.00004)break;
        z-=.75*d;
    }
    return z;
}
#define AA 3
const float framing=.985;
const float exposure=1.17;
float opening,look,light,day;

// Rippling gaps in an overhead canopy, reflected by the corneal film.
vec3 forest(vec3 v,float t){
    vec2 q=v.xy+vec2(.034*sin(t),.01*cos(t));
    float leaves=grain(q*7.+grain(q*4.)*.86);
    float sky=smoothstep(.1,.81,q.y+.38*leaves);
    float beam=bell(length((q-vec2(-.42,.53))*vec2(3.,5.)));
    float branch=smoothstep(.006,.067,abs(q.x+.87*q.y-.37+.14*leaves));
    float holes=smoothstep(.33,.67,leaves)*branch;
    return vec3(.56,.8,1.)*sky*(.035+holes*.36)+vec3(1.,.93,.77)*beam*holes*3.4;
}
vec3 iris(vec2 p,vec3 n,float t,float edge){
    vec3 ray=refract(vec3(0.,0.,-1.),n,.748);
    vec2 u=p+ray.xy*.31-vec2(.212*look-.112,.039*cos(t));
    float r=max(length(u),.0001);
    vec2 unit=u/r;
    float width=.172-.081*light;
    float pupil=length(u/vec2(width,.368));
    // Stromal crypts follow bent bundles from pupil margin to limbus.
    float whorl=grain(u*9.+1.2*grain(u*6.));
    vec2 strand=rot2(.068*(whorl-.5)+.024*sin(13.*r))*unit;
    float bundle=grain(strand*23.+u*10.);
    float splits=valueNoise(strand*83.+u*23.+bundle*1.2);
    float fiber=valueNoise(strand*115.+u*32.+.8*splits);
    float ring=r+.062*(bundle-.5)+.084*(whorl-.5);
    float collar=bell((pupil-1.23+.24*whorl)/.106);
    float crypt=smoothstep(.38,.74,bundle+.29*(whorl-.5));
    float limb=1.-smoothstep(.475,.632,ring);
    vec3 c=mix(vec3(.26,.043,.004),vec3(1.,.49,.066),smoothstep(.14,.5,ring));
    c=mix(c,vec3(.19,.35,.26),smoothstep(.42,.57,ring));
    c*=.072+(.19+1.13*crypt)*(.12+1.53*splits)*(.2+1.48*fiber);
    c+=vec3(1.,.56,.18)*(collar*.21+bell((ring-.388)/.022)*bundle*.66);
    float lacuna=grain(38.*u+1.4*strand+3.*whorl);
    c*=mix(.38,1.48,smoothstep(.22,.68,lacuna));
    c*=1.-.81*smoothstep(.65,.84,lacuna+.1*whorl);
    c+=vec3(.57,.39,.11)*smoothstep(.69,.91,grain(u*72.)+.12*crypt);
    c*=.022+limb*.98;
    c*=.08+2.15*smoothstep(-.53,.43,-p.y-.43*p.x);
    float border=pupil+.062*(whorl-.5)+.027*(splits-.5);
    c=mix(vec3(.0015,.002,.0025),c,smoothstep(.99,1.034,border));
    vec3 v=reflect(vec3(0.,0.,-1.),n);
    float fres=.028+.972*pow(1.-max(n.z,0.),5.);
    c+=forest(v,t)*fres*5.;
    c+=vec3(1.,.84,.58)*(smoothstep(.992,.999,dot(v,key))*7.+.43*pow(max(dot(v,key),0.),52.));
    float meniscus=bell((edge+.009)/.004);
    c*=.086+.914*smoothstep(0.,.117+.19*max(p.y,0.),-edge);
    return c+meniscus*vec3(.49,.77,.82)*(.04+2.7*smoothstep(.29,.68,-p.y+.19*sin(15.*p.x)))*grain(p*17.);
}
float socketEdge(vec2 p){
    vec2 q=p/vec2(.843,opening);
    q.y+=.16*q.x*q.x+.068*sin(p.x*4.);
    return (length(q)-1.)*opening+.029*(grain(6.*p)-.5);
}
// X: surface relief, Y: individual plate pigment, Z: crown height, W: eyelid distance.
vec4 hide(vec2 p){
    float edge=socketEdge(p);
    float fixedEdge=length(p*vec2(.72,1.))-.59;
    vec2 q=p-.132*normalize(p)*smoothstep(-.04,.36,fixedEdge);
    q+=.05*vec2(sin(5.*p.y+1.2*p.x),sin(3.*p.x));
    q=q*vec2(7.1,9.8)+1.18*vec2(grain(p*2.7),grain(p*2.7+7.));
    float h=0.,seed=0.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 id=floor(q)+vec2(i,j);
        float s=hash12(id);
        vec2 local=q-id-vec2(.25+.5*mod(id.y,2.),.5)-.26*(hash22(id+13.)-.5);
        vec3 axes=vec3(.697,.703,.401)*(.946+.13*s);
        float b=crown(local,axes);
        if(b>h){h=b;seed=s;}
    }
    vec2 arc=normalize(p);
    float folds=grain(arc*14.+p*6.);
    float lip=bell((edge-.044)/.036);
    float lid=bell((edge-.139+.019*folds)/.073);
    float skin=smoothstep(.076,.235,edge);
    float height=.036*lip+.066*lid+.067*bell((edge-.09)/.19)
        +mix(.008*folds,.124*h,skin)+.04*grain(3.*p);
    return vec4(height,seed,h,edge);
}
vec3 scene(vec2 p,float t){
    float edge=socketEdge(p);
    if(DEBUG_MODE==1)return vec3(.5+.46*cos(60.*edge));
    if(DEBUG_MODE==3)return edge<0.?vec3(.2,.3,.9):vec3(smoothstep(.076,.218,edge),.1,.05);
    if(edge<0.){
        float z=crown(p,globe);
        vec3 n=normalize(vec3(p,z)/(globe*globe));
        if(DEBUG_MODE==2)return .5+.5*n;
        if(DEBUG_MODE==4)return vec3(z);
        if(DEBUG_MODE==5)return vec3(smoothstep(0.,.12,-edge));
        if(DEBUG_MODE==6)return vec3(max(dot(n,key),0.));
        return iris(p,n,t,edge);
    }
    vec4 b=hide(p);
    float eps=.0021;
    vec2 slope=(vec2(hide(p+vec2(eps,0)).x,hide(p+vec2(0,eps)).x)-b.x)/eps;
    vec2 pores=valueNoiseD(p*95.).yz+.45*valueNoiseD(p*196.).yz;
    vec3 n=normalize(vec3(-slope+.29*p+.14*pores,1.));
    float shadow=1.;
    for(int i=0;i<5;i++){
        float s=.017*exp2(float(i)*.87);
        float dh=hide(p+s*key.xy).x-b.x;
        shadow=min(shadow,smoothstep(-.26,.43,key.z-dh/s));
    }
    float skin=smoothstep(.076,.218,edge);
    float ao=mix(.36+.6*bell((edge-.042)/.034)+.54*bell((edge-.14)/.062),
                 .13+.87*smoothstep(.18,.4,b.z),skin);
    float pigment=grain(p*3.7+grain(p*5.))+.245*(b.y-.5);
    vec3 base=mix(vec3(.004,.016,.019),vec3(.044,.264,.213),smoothstep(.24,.67,pigment));
    base=mix(base,vec3(.54,.27,.054),smoothstep(.68,.76,pigment));
    base=mix(mix(vec3(.07,.022,.013),vec3(.28,.137,.049),grain(p*18.)),base,skin);
    float diff=max(0.,dot(key,n));
    float nh=max(dot(n,normalize(key+vec3(0,0,1))),0.);
    float spec=.062*pow(nh,16.)+(.22+1.23*grain(p*26.))*pow(nh,112.);
    float fill=max(0.,dot(n,normalize(vec3(.8,.4,.1))));
    vec3 c=base*(vec3(.1,.18,.22)+vec3(1.,.84,.56)*diff*shadow*3.8);
    c+=vec3(.54,.82,1.)*(.13*pow(fill,4.)+.028*n.y*n.y);
    c+=shadow*spec*vec3(1.,.93,.72);
    if(DEBUG_MODE==2)return .5+.5*n;
    if(DEBUG_MODE==4)return vec3(b.x*4.);
    if(DEBUG_MODE==5)return vec3(ao);
    if(DEBUG_MODE==6)return vec3(diff*shadow);
    return ao*(.48+grain(p*104.))*c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float t=cycle*mod(iTime,3.)/3.;
    opening=.591+.024*sin(t)-.094*pow(.5+.5*cos(t),8.);
    look=smoothstep(-.51,.07,sin(t+.08));
    day=.5+.5*sin(t+.08);
    light=.5+.5*sin(t-.51);
    vec3 sum=vec3(0.);
    for(int i=0;i<AA;i++)for(int j=0;j<AA;j++){
        vec2 uv=(2.*(fragCoord+(vec2(i,j)+.5)/float(AA)-.5)-iResolution.xy)/iResolution.y;
        vec2 p=rot2(-.135)*uv*framing+vec2(.192,.009*sin(t));
        // Fixed aperture quadrature. The focal plane grazes the scales around the orbit.
        float blur=.016*smoothstep(.91,1.87,length(p));
        float k=float(i*AA+j);
        p+=blur*sqrt((k+.5)/float(AA*AA))*vec2(cos(2.4*k),sin(2.4*k));
        float sun=.58+.66*day+.16*sin(5.*p.x+3.*p.y+sin(t));
        vec3 c=scene(p,t)*exp(-.46*dot(uv,uv))*sun;
        sum+=tonemapAgX(c*exposure);
    }
    fragColor=vec4(linearToSrgb(sum/float(AA*AA))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
