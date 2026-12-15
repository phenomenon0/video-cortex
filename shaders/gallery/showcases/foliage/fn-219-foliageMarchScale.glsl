#version 300 es
// float foliageMarchScale(float queryRadius, float span, vec2 pose, float flatten) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/foliage/fn-219-foliageMarchScale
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
// Copper rain | a hornbeam in the last light after a shower
// @render time=1.2
#define DEBUG_MODE 0
#define AA 2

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

// ---- shader-skills library: foliage ----
// Deform a rest-pose point along frame[2] over [0, span] with tip bend pose.x, twist pose.y, and vertical flatten [0,1]. Coordinates behind the anchor (local z <= 0) stay fixed. Exact inverse is foliageRestPoint.
vec3 foliageDeformPoint(vec3 point, vec3 anchor, mat3 frame, float span, vec2 pose, float flatten) {
    float scaleZ = 1.0 - 0.42 * clamp(flatten, 0.0, 1.0);
    if (span <= 0.0 || (all(equal(pose, vec2(0.0))) && scaleZ == 1.0)) return point;
    vec3 p = transpose(frame) * (point - anchor);
    if (p.z <= 0.0) return point;
    float s = smoothstep(0.0, span, p.z);
    if (pose.y != 0.0) p.xy = rot2(pose.y * s) * p.xy;
    p.xy += vec2(0.0, pose.x * s);
    p.z *= scaleZ;
    return anchor + frame * p;
}
// Recover the rest-pose point corresponding to a deformed point from foliageDeformPoint.
vec3 foliageRestPoint(vec3 point, vec3 anchor, mat3 frame, float span, vec2 pose, float flatten) {
    float scaleZ = 1.0 - 0.42 * clamp(flatten, 0.0, 1.0);
    if (span <= 0.0 || (all(equal(pose, vec2(0.0))) && scaleZ == 1.0)) return point;
    vec3 p = transpose(frame) * (point - anchor);
    if (p.z <= 0.0) return point;
    p.z /= scaleZ;
    float s = smoothstep(0.0, span, p.z);
    p.xy = rot2(-pose.y * s) * (p.xy - vec2(0.0, pose.x * s));
    return anchor + frame * p;
}
// Conservative sphere-tracing step scale for an SDF evaluated at foliageRestPoint. queryRadius bounds transverse distance from the anchor axis inside the marched volume.
float foliageMarchScale(float queryRadius, float span, vec2 pose, float flatten) {
    if (span <= 0.0) return 1.0;
    float scaleZ = 1.0 - 0.42 * clamp(flatten, 0.0, 1.0);
    float shear = (1.5 / span) * (abs(pose.x) + abs(pose.y) * (max(0.0, queryRadius) + abs(pose.x)));
    float lip = 0.5 * (shear + sqrt(4.0 / (scaleZ * scaleZ) + shear * shear));
    return min(1.0, 1.0 / max(lip, 1.0));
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
const float span=3.22;
const vec2 anchorUV=vec2(-1.46,.66);
vec2 pose;
float press,phase;
float sq(float a){return a*a;}
float bell(float a){return exp(-a*a);}
float fb(vec2 u){
    return .49*valueNoise(u)+.28*valueNoise(2.15*u)+.15*valueNoise(5.2*u)+.08*valueNoise(11.1*u);
}
vec3 orchard(vec2 p){
    vec2 h=p+vec2(.018*sin(phase+p.y),0.);
    float m=.72*valueNoise(rot2(.7)*h*2.2)+.28*valueNoise(rot2(-.53)*h*4.2);
    float gap=bell(length((p-vec2(1.29,.64))*vec2(.77,1.)));
    vec3 c=mix(vec3(.002,.006,.009),vec3(.068,.166,.123),smoothstep(.35,.83,m));
    c+=vec3(.62,.54,.19)*gap*sq(m);
    for(int i=0;i<96;i++){
        float f=float(i);
        vec2 center=(hash22(vec2(f,37))-.5)*vec2(4.2,2.6);
        float r=.02+.19*hash11(f+120.);
        float d=length(h-center)/r;
        float blur=.12+.64*hash11(f+33.);
        float iris=(1.-smoothstep(1.-blur,1.+blur,d))*(.68+.32*d);
        c+=mix(vec3(.08,.21,.25),vec3(1,.74,.38),hash11(f+28.))*
           iris*sq(hash11(f+54.))*(.12+gap*2.2);
    }
    return c*(.39+.26*(p.y+1.));
}
// A bark cylinder turning away from the focal plane at the leaf scar.
vec3 twig(vec2 uv,vec3 bg){
    vec2 q=uv-anchorUV;
    float x=q.x+ .54*abs(q.y)-.09*q.y-.048*sin(6.*q.y);
    float w=.083-.044*q.y+.033*bell(q.y/.08)+.012*(fb(q*23.)-.5);
    float a=x/w;
    if(abs(a)>1.04)return bg;
    float b=sqrt(max(0.,1.-a*a));
    vec2 u=vec2(atan(a,b)*.13,q.y);
    float bark=fb(u*vec2(98.,16.)+fb(u*9.)*2.);
    float fleck=smoothstep(.63,.79,fb(u*vec2(39.,234.)));
    vec3 c=mix(vec3(.016,.007,.005),vec3(.28,.13,.059),bark*bark)+.12*fleck;
    c*=.19+.59*max(a,0.)+2.4*pow(max(a,0.),8.);
    c*=1.-.88*bell(length(q)/.085);
    vec2 scar=rot2(.39)*q/vec2(.061,.049);
    float ring=length(scar);
    float scale=bell((ring-.82)/.19);
    c+=vec3(.41,.123,.029)*scale*(.6+bark)*clamp(.46+.57*scar.y+.43*scar.x,0.,1.);
    return mix(c,bg,smoothstep(.975,1.025,abs(a)));
}
float widthAt(vec2 u){
    float t=(u.y-.52)/2.7;
    float s=clamp(t,0.,1.);
    float tooth=sin(83.*u.y+1.9*sin(9.*u.y)+3.*u.x);
    return 2.4*t*(1.-t)*(1.38-.86*t)+
        (.009*tooth+.013*sin(17.*u.y+5.*u.x)+.045*u.x)*sin(s*3.14159265);
}
float fold(vec2 u){
    u.x=clamp(u.x,-.68,.68);
    float a=abs(u.x);
    return .24*a+.068*sin(3.*u.y)+.049*sin(8.*u.y+4.*u.x)*u.x+
           .10*a*a*sin(13.*u.y-7.*a)+.007*sin(29.*(u.y-.74*a));
}
vec3 rest(vec3 p){
    return foliageRestPoint(p,vec3(0),mat3(1),span,pose,press);
}
vec2 distances(vec3 q){
    float rib=length(vec2(q.x-fold(vec2(0.,q.z)),q.y))-(.031-.009*q.z);
    float blade=max(.47*(abs(q.x-fold(q.yz))-.006),.32*(abs(q.y)-widthAt(q.yz)));
    return max(vec2(rib*.79,blade),abs(q.z-span*.5)-span*.5);
}
float field(vec3 p){
    vec2 d=distances(rest(p));
    return min(d.x,d.y);
}
// Reticulate minor veins. Gap between the two nearest growth sites.
float lace(vec2 p){
    vec2 best=vec2(4.);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 g=vec2(i,j);
        vec2 d=g+.13+.74*hash22(floor(p)+g)-fract(p);
        float v=dot(d,d);
        best=vec2(min(v,best.x),min(best.y,max(v,best.x)));
    }
    return 1.-smoothstep(.0,.125,sqrt(best.y)-sqrt(best.x));
}
vec3 pigment(vec2 u,out float bump){
    float a=abs(u.x);
    float edge=widthAt(u)-a;
    float b=u.y-.65*a-.44*a*a+.038*sign(u.x);
    b+=.021*sin(9.*b+3.*u.x)+.008*valueNoise(u*19.);
    float x=fract(b*4.65);
    float v=min(x,1.-x);
    float thick=.012+.028*exp(-a*6.);
    float vein=bell(v/thick);
    float fork=abs(fract(a*19.+.63*abs(x-.5)+.29*valueNoise(u*18.))-.5);
    float net=lace(vec2(a,b)*vec2(48.,29.)+.45*valueNoise(u*19.));
    float m=fb(u*5.7)+.24*fb(u*41.)+.12*valueNoise(u*167.);
    float stain=fb(u*22.)+.08*valueNoise(u*127.)+.18*bell(edge/.054);
    float gold=smoothstep(.51,.86,m+.12*bell(edge/.082)+.096*bell(v/.19));
    vec3 c=mix(vec3(.24,.003,.001),vec3(1.07,.188,.002),gold);
    c*=.38+.86*m;
    c*=1.-.87*smoothstep(.71,.84,stain);
    c*=1.-.21*net-.24*bell(fork/.058);
    c*=1.-.67*vein;
    c+=vec3(.21,.064,.003)*(bell((v-thick*1.6)/.024)+1.5*bell(edge/.009));
    bump=.56*bell(v/.083)+vein+.14*net+.09*bell(fork/.09)+.43*m;
    return c;
}
// Spherical caps pin to material coordinates. Intersect them in camera
// space so the bending sheet cannot stretch the water into an ellipsoid.
vec3 rain(vec3 p,vec3 q,vec3 color,vec3 normal,float light){
    float closest=0.;
    vec3 water=color;
    for(int j=0;j<48;j++){
        float id=float(j);
        vec2 seed=hash22(vec2(id,103.));
        float z=.96+1.80*(floor((id-4.)/4.)+.5+.44*(seed.x-.5))/11.;
        float y=(mod(id,4.)-1.5+.48*(seed.y-.5))*widthAt(vec2(0,z))*.48;
        float r=.006+.019*sq(hash11(id+27.));
        if(j==0){y=-.245;z=1.76;r=.095;}
        if(j==1){y=.24;z=2.27;r=.056;}
        if(j==2){y=-.37;z=1.09;r=.043;}
        if(j==3){y=-.142;z=1.96;r=.033;}
        if(j>=4 && (abs(y)<.05 || length(vec2(y+.142,z-1.96))<.084 || length(vec2(y+.245,z-1.76))<.15 ||
           length(vec2(y-.24,z-2.27))<.12 || length(vec2(y+.37,z-1.09))<.1))continue;
        if(abs(q.z-z)>2.3*r)continue;
        vec2 yz=vec2(y,z);
        vec3 center=foliageDeformPoint(vec3(fold(yz)+.006,yz),vec3(0),mat3(1),span,pose,press);
        vec2 v=(p.yz-center.yz)/r;
        float rad=length(v);
        if(rad>2.1)continue;
        water*=1.-.69*bell(length(v+vec2(.29,.42))/.91);
        water+=color*vec3(1.,.62,.19)*.95*bell((length(v+vec2(.18,.29))-.94)/.135);
        if(rad>=1.)continue;
        vec3 n=vec3(sqrt(max(0.,1.-rad*rad)),v);
        float depth=center.x+n.x*r;
        if(depth<p.x||depth<closest)continue;
        closest=depth;
        vec3 refl=reflect(vec3(-1,0,0),n);
        vec3 ray=refract(vec3(-1,0,0),n,.752);
        float dummy;
        vec3 under=pigment(rest(center+r*(n+ray*max(.0,dot(n,normal)))).yz,dummy);
        float sky=smoothstep(-.18,.34,refl.y+.46*refl.z+.13*sin(9.*refl.z));
        float fres=.022+.978*pow(1.-n.x,5.);
        vec3 env=mix(vec3(.013,.035,.045),vec3(2.4,3.1,3.5),sky);
        float sun=max(0.,dot(n,normalize(vec3(.66,.62,.54))));
        float pool=bell(length(v+vec2(.41,.54))/.27);
        water=under*light*(.055+.27*n.x+pool*2.9)*(.22+.78*smoothstep(.0,.53,n.x))
             +env*fres+vec3(1.,.85,.58)*(65.*pow(sun,360.)+.53*pow(sun,19.));
    }
    return water;
}
vec3 study(vec2 uv,vec3 bg){
    vec2 u=rot2(.39)*(uv-anchorUV);
    vec3 p=vec3(.76,u.y,u.x);
    if(abs(p.y)>1.06||p.z<0.||p.z>span)return bg;
    // Extra compression guard for the unpatched library.
    float k=foliageMarchScale(1.31,span,pose,press)*(1.-.42*press);
    for(int i=0;i<150;i++){
        float d=field(p);
        if(d<.00018){
            vec2 e=vec2(.00013,0);
            vec3 n=normalize(vec3(field(p+e.xyy)-field(p-e.xyy),
                                  field(p+e.yxy)-field(p-e.yxy),
                                  field(p+e.yyx)-field(p-e.yyx)));
            vec3 q=rest(p);
            vec2 ds=distances(q);
            if(DEBUG_MODE==2)return .5+.5*n;
            if(DEBUG_MODE==4)return vec3(float(i)/150.);
            vec3 l=normalize(vec3(-.87,.88,1.));
            if(ds.x<ds.y){
                float grain=fb(q.yz*vec2(274.,26.));
                vec3 stalk=vec3(.39,.105,.014)*(.28+grain)*(.26+2.6*max(dot(n,l),0.))+
                       vec3(.55,.31,.069)*pow(max(dot(n,normalize(vec3(1.,.52,.16))),0.),16.);
                return mix(bg,stalk,smoothstep(.0,.038,q.z+.013*n.y));
            }
            float h,hx,hy;
            vec3 base=pigment(q.yz,h);
            pigment(q.yz+vec2(.002,0),hx);
            pigment(q.yz+vec2(0,.002),hy);
            n=normalize(n+vec3(0.,h-hx,h-hy)*.59);
            float shadow=1.-.86*bell((q.y+.019)/.046)*(1.-q.z/span);
            float through=.20+3.55*max(.0,-dot(l,n));
            vec3 c=base*through*shadow;
            float wax=pow(max(0.,dot(n,normalize(vec3(1.,-.51,.34)))),48.);
            c+=vec3(.14,.19,.22)*wax*(.3+.8*valueNoise(q.yz*126.));
            return rain(p,q,c,n,through*shadow);
        }
        p.x-=k*d;
        if(p.x<-.76)break;
    }
    return bg;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    pose=vec2(.245*sin(phase)-.052+.05*sin(2.*phase+.5),.54*sin(phase-.7));
    press=.08+.07*sin(phase-.6);
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 bg=twig(uv,orchard(uv));
    vec3 col=vec3(0);
    for(int y=0;y<AA;y++)for(int x=0;x<AA;x++){
        vec2 du=((vec2(x,y)+.5)/float(AA)-.5)*2./iResolution.y;
        col+=tonemapAgX(study(uv+du,bg));
    }
    fragColor=vec4(linearToSrgb(col/float(AA*AA)),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
