#version 300 es
// float triangleSolidAngle(vec3 p, vec3 a, vec3 b, vec3 c) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-097-triangleSolidAngle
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
// Returning lights | floating washi
// @render time=0.35
#define DEBUG_MODE 0

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float PI  = 3.14159265358979;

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
// Signed solid angle subtended by oriented triangle (a, b, c) as seen from p (van Oosterom and Strackee formula). Summing over all outward-CCW triangles of a closed mesh and dividing by 4*PI gives 1 inside and 0 outside.
float triangleSolidAngle(vec3 p, vec3 a, vec3 b, vec3 c) {
    vec3 pa = a - p;
    vec3 pb = b - p;
    vec3 pc = c - p;
    float la = length(pa);
    float lb = length(pb);
    float lc = length(pc);
    if (la < 1e-8 || lb < 1e-8 || lc < 1e-8) return 0.0;
    float num = dot(pa, cross(pb, pc));
    float den = la * lb * lc + dot(pa, pb) * lc + dot(pb, pc) * la + dot(pc, pa) * lb;
    if (abs(num) < 1e-12 && abs(den) < 1e-12) return 0.0;
    return 2.0 * atan(num, den);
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
// Natural (cos^4) vignette for a pinhole camera: uv is the screen point, focal the camera focal length. Wider lenses vignette more. Multiply HDR color before tonemapping.
float vignette(vec2 uv, float focal) {
    float f2 = focal * focal;
    float k = f2 / (f2 + dot(uv, uv));
    return k * k;
}
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const vec3 fire = vec3(1.,.36,.072);
mat2 yaw(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
// Inward winding makes the exterior-facing contribution positive
// at the receiver. Each paper quad is two triangles.
float panel(vec3 p,vec3 a,vec3 b){
    vec3 h=vec3(0,1.2,0);
    return max(0.,triangleSolidAngle(p,a,b,b+h)+triangleSolidAngle(p,a,b+h,a+h));
}
float lightField(vec3 p){
    vec3 a=vec3(-.5,.1,.5),b=vec3(.5,.1,.5);
    vec3 c=vec3(.5,.1,-.5),d=vec3(-.5,.1,-.5);
    return panel(p,b,a)+panel(p,c,b)+panel(p,d,c)+panel(p,a,d);
}
#define SAMPLES 16
const float aperture=.022;

float ridge(float x){
    return .15*valueNoise(vec2(5.*x,1.))+.057*valueNoise(vec2(x*17.,2.))+
           .023*valueNoise(vec2(x*54.,0.))+.012*valueNoise(vec2(x*128.,1.));
}
// Woodblock panorama. Horizontal coordinate wraps around the paper.
vec3 printInk(vec2 u,float grain){
    vec3 ink=vec3(1.);
    float stroke=.006*(grain-.5);
    float sun=length(u-vec2(.12,.862))+stroke;
    ink=mix(vec3(.78,.049,.018),ink,smoothstep(.192,.197,sun));
    for(int j=0;j<3;j++){
        float f=float(j);
        float x=u.x+f*2.43;
        float height=.49-.142*f+.13*sin(5.*x+1.)+ridge(x);
        float d=u.y-height+stroke;
        float wash=.09+.65*smoothstep(-.01,.21,-d);
        vec3 dye=mix(vec3(.31,.25,.28),vec3(.009,.027,.048),f*.5);
        ink=mix(ink,mix(dye,ink,wash),1.-smoothstep(-.003,.003,d));
    }
    for(int j=0;j<7;j++){
        float f=float(j);
        vec2 q=u-vec2(-.33+.085*f,.94+.038*f+.06*sin(f*1.4));
        q=yaw(.28*sin(4.*f))*q;
        float x=abs(q.x)/(.044-.003*f);
        float d=abs(q.y-.025*x*(1.8-x));
        ink*=.045+.955*smoothstep(.002,.007,d+.006*x*x);
    }
    // Receding cedars on the side panel, broken dry-brush edges.
    if(u.x<-.37 && u.y<.9){
        for(int i=0;i<17;i++){
            float k=float(i);
            vec2 h=hash22(vec2(k,1.));
            float cx=-1.52+.071*k;
            float ht=.19+.46*h.x+.09*sin(k);
            float y=(u.y-.09)/ht;
            float x=(u.x-cx-.008*sin(y*3.+k))/ht;
            float branch=valueNoise(vec2(y*34.,k+sign(x)*.33));
            float w=.008+(.07+.135*branch)*(1.-y);
            float a=1.-smoothstep(w,w+.014,abs(x)+stroke);
            ink=mix(ink,vec3(.014,.021,.025),a*(.58+.38*h.y)*(1.-smoothstep(.97,1.,y)));
        }
    }
    // Carved vermilion seal
    vec2 mark=(u-vec2(.341,.367))*vec2(16.,10.);
    float box=max(abs(mark.x),abs(mark.y));
    if(box<.51){
        float cut=min(abs(mark.x+.093*sign(mark.y)),abs(abs(mark.y)-.21+.07*sign(mark.x)));
        cut=min(cut,length(mark-vec2(.18,-.03))*.54);
        ink=mix(ink,vec3(.55,.012,.003),(.65+.34*grain)*max(smoothstep(.38,.42,box),1.-smoothstep(.03,.07,cut)));
    }
    return ink;
}
vec3 shade(vec3 p,vec3 n,float t,int mat){
    vec2 st=vec2(p.x*n.z-p.z*n.x,p.y);
    float flicker=1.+.055*sin(5.*t)+.039*cos(9.*t);
    if(mat!=1){
        vec2 g=st;
        if(abs(n.y)>.5)g=p.xz;
        if(mat==2)g=g.yx;
        float edge=max(abs(p.x),abs(p.z));
        float growth=g.y+.009*valueNoise(g*vec2(6.,17.))+.006*sin(g.x*10.);
        float grain=valueNoise(vec2(g.x*8.,growth*241.));
        float rings=.5+.5*sin(growth*523.+2.*grain);
        float bevel=exp(-357.*abs(p.y-.1));
        float facing=.5+.5*n.z;
        float light=(.028+.024*facing)*smoothstep(-.03,.064,p.y);
        float seam=abs(fract((p.z+.63)/.315)-.5);
        if(n.y>.5){
            bevel=exp(-266.*abs(edge-.63));
            light=.47*exp(-13.*abs(edge-.535))+.027;
            light*=.15+.85*smoothstep(.5,.541,edge);
        }
        if(mat==0 && n.y>.1 && n.y<.9)light=.35+.56*facing;
        if(mat==2){
            bevel=exp(-490.*abs(min(abs(p.x),abs(p.z))-.489));
            light=.035+.047*facing;
        }else if(mat==3){
            light=.013+.025*max(n.y,0.);
            bevel=exp(-410.*abs(p.y-.037));
        }else if(abs(n.z)<.5){
            light*=1.-.95*smoothstep(.48,.50,seam);
            bevel+=.27*exp(-165.*abs(seam-.47));
        }
        return vec3(.65,.26,.069)*(.22+.94*grain+.36*rings)*light+fire*bevel*(.084+.19*grain);
    }
    float x=st.x;
    st.x+=n.x;
    if(n.z<-.5)st.x=2.-x;
    float grain=valueNoise(st*160.);
    float paper=.64+.32*grain+.25*valueNoise(st*42.)+.12*valueNoise(st*vec2(24,290));
    vec2 q=vec2(x,p.y)-vec2(.052*sin(t),.48+.025*cos(t*3.));
    float d=dot(q,q);
    float trans=1./(.085+2.55*d);
    float rim=min(.5-abs(x),min(st.y-.1,1.3-st.y));
    float trim=abs(st.y-.169);
    trim=min(trim,abs(st.y-1.246));
    float crease=abs(fract(8.*x+.015*valueNoise(st*9.))-.5);
    paper*=1.-.12*exp(-30.*crease);
    paper*=.91+.12*valueNoise(st*vec2(181.,17.));
    vec3 ink=printInk(st,grain);

    if(n.x<-.5)ink*=vec3(.72,.57,.48);
    if(trim<.009 || rim<.012)ink*=.05;
    vec3 c=mix(vec3(1.,.16,.023),vec3(1.,.62,.25),exp(-4.*d));
    return c*ink*paper*trans*flicker*(.19+.81*smoothstep(.0,.043,rim));
}
void boxHit(vec3 o,vec3 r,vec3 center,vec3 size,int id,inout float depth,inout vec3 normal,inout int mat){
    vec3 x=o-center;
    r=mix(r,vec3(1e-8),lessThan(abs(r),vec3(1e-8)));
    vec3 lo=(-sign(r)*size-x)/r,hi=(sign(r)*size-x)/r;
    float h=max(max(lo.x,lo.y),lo.z);
    float endT=min(min(hi.x,hi.y),hi.z);
    if(h>=endT)return;
    vec3 n=-sign(r)*step(vec3(h),lo);
    // Chamfer the upper perimeter of the cedar float.
    if(id==0){
        for(int j=0;j<4;j++){
            float side=j<2?1.:-1.;
            vec3 plane=j%2==0?vec3(side,1,0):vec3(0,1,side);
            float speed=dot(plane,r);
            float gap=size.x+size.y-.009-dot(plane,x);
            if(speed<-.000001 && gap/speed>h){
                h=gap/speed;
                n=normalize(plane);
            }else if(speed>.000001)endT=min(endT,gap/speed);
        }
        if(h>=endT)return;
    }
    if(id==1 && n.y>.5){
        h=endT;
        n=sign(r)*step(hi,vec3(h));
    }
    if(h>.0001 && h<depth){
        normal=n;
        depth=h;
        mat=id;
    }
}
void lamp(vec3 o,vec3 r,float t,inout float depth,inout vec3 col){
    vec3 n=vec3(0);
    int m=-1;
    boxHit(o,r,vec3(0,.069,0),vec3(.63,.031,.63),0,depth,n,m);
    boxHit(o,r,vec3(0,.011,0),vec3(.596,.027,.596),3,depth,n,m);
    boxHit(o,r,vec3(0,.7,0),vec3(.5,.6,.5),1,depth,n,m);
    for(int k=0;k<4;k++){
        vec2 v=vec2(k<2?1.:-1.,k%2==0?1.:-1.);
        boxHit(o,r,vec3(.505*v.x,.718,.505*v.y),vec3(.016,.618,.016),2,depth,n,m);
    }
    if(m>=0)col=shade(o+r*depth,n,t,m);
}
// Distant procession, defocused by the lens
vec3 bank(vec3 r,float t){
    vec2 uv=r.xy/max(.01,-r.z);
    vec3 c=vec3(.012,.04,.056)*(.7+valueNoise(uv*vec2(19.,40.)));
    for(int j=0;j<31;j++){
        float f=float(j);
        vec2 h=hash22(vec2(f,9.));
        vec2 p=uv-vec2(.82*(h.x-.5)+.002*sin(t+f),-.039+.057*h.y);
        float size=.002+.009*hash12(vec2(f,4.));
        vec2 b=max(abs(p)-size*vec2(.12,.25),0.);
        float d=length(b);
        c+=fire*(.12+1.72*h.y)*(.08*exp(-49.*d)+.62*(1.-smoothstep(.002+.61*size,.009+.62*size,d)));
    }
    return c;
}
// Loose petals caught in two small eddies
vec3 petals(vec2 w,float t,float flux,vec3 c){
    for(int i=0;i<15;i++){
        float k=float(i);
        vec2 h=hash22(vec2(k,7.));
        vec2 center=i<9?vec2(.58,.63):vec2(-1.74,1.06);
        vec2 p=w-center-(h-.5)*vec2(1.02,1.16)-.065*vec2(sin(t+2.*h.x),cos(t+2.*h.y));
        if(dot(p,p)>.01)continue;
        p=yaw(27.*h.x+.37*sin(t+k))*p/(.029+.021*h.y);
        float d=length(vec2(p.x,p.y*1.57))+.21*exp(-14.*abs(p.y))*smoothstep(.5,1.,p.x);
        c*=.44+.56*smoothstep(1.,1.42,d);
        vec3 petal=vec3(1.,.28,.19)*(.21+.55*flux)*(.74+.44*p.x+.26*p.y);
        petal+=vec3(.18,.13,.14)*smoothstep(.53,1.,d);
        c=mix(c,petal,1.-smoothstep(.91,1.04,d));
    }
    return c;
}
vec3 scene(vec2 uv,float t,vec2 lens){
    vec3 eye=vec3(lens.x,1.55+lens.y,6);
    vec3 ray=normalize(vec3(uv-5.*lens/6.,-5.));
    ray.yz=yaw(-.15)*ray.yz;
    float waterT=eye.y/max(.0001,-ray.y);
    float depth=waterT;
    vec3 w=eye+depth*ray;
    vec2 drift=vec2(cos(t),sin(t));
    vec2 s=w.xz*vec2(2.,5.);
    vec2 slope=.046*valueNoiseD(s+.5*drift).yz+.031*valueNoiseD(s*2.7-drift).yz;
    slope+=.014*valueNoiseD(s*6.+drift).yz;
    vec2 fromRaft=w.xz-vec2(-.65,0)-.098*vec2(sin(t),cos(t));
    float rad=length(fromRaft);
    slope+=.039*fromRaft/max(.1,rad)*sin(27.*rad-3.*t)*exp(-2.3*abs(rad-.87));
    vec3 normal=normalize(vec3(.62*slope.x,1.,slope.y));
    vec3 refl=reflect(ray,normal);
    vec3 water=vec3(.004,.021,.029)+vec3(.018,.074,.093)*smoothstep(.15,.5,refl.y);
    vec3 col=vec3(0),mirror=vec3(0);
    float blend=smoothstep(-.077,-.048,ray.y);
    if(blend>0.)water=mix(water,bank(ray,t),blend);
    if(blend<1.)mirror=bank(vec3(refl.x,-refl.y,refl.z),t)*.77;
    float farD=100.,flux=0.;
    vec3 glow=vec3(0);
    for(int i=0;i<3;i++){
        vec2 pos=i==0?vec2(-.65,0):i==1?vec2(2.36,-5.3):vec2(-7.31,-20.);
        float phase=t+float(i)*2.;
        pos+=.098*vec2(sin(phase),cos(phase));
        mat2 rot=yaw(.49+.09*sin(phase)-1.2*float(i));
        vec3 a=eye,b=ray,p=w,r=refl;
        a.xz=rot*(a.xz-pos); b.xz=rot*b.xz;
        p.xz=rot*(p.xz-pos);r.xz=rot*r.xz;
        vec3 toFlame=vec3(0,.57,0)-a;
        float halo=length(cross(toFlame,b));
        glow+=fire*.136*exp(-2.68*halo)*(1.+.055*sin(5.*phase)+.039*cos(9.*phase));
        lamp(a,b,phase,depth,col);
        if(blend<1.){
            lamp(p,r,phase,farD,mirror);
            float edge=max(abs(p.x),abs(p.z))-.63;
            flux+=lightField(p)*(.16+.84*smoothstep(.0,.32,edge))*(1.+.055*sin(5.*phase)+.039*cos(9.*phase));
            water*=.22+.78*smoothstep(0.,.16,edge);
        }
    }
    if(depth<waterT){
#if DEBUG_MODE == 5
        return vec3(0.);
#endif
        return col+glow;
    }
    float fres=.025+.975*pow(1.-clamp(-dot(ray,normal),0.,1.),5.);
    vec3 pool=fire*flux*.036;
#if DEBUG_MODE == 5
    return vec3(flux*.36);
#endif
    return glow+petals(w.xz,t,flux,water+(pool+mirror*fres)*(1.-blend));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 col=vec3(0);
    for(int i=0;i<SAMPLES;i++){
        float k=float(i);
        vec2 offset=vec2(fract(k*.618), (k+.5)/float(SAMPLES))-.5;
        vec2 uv=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        vec2 lens=aperture*sqrt((k+.5)/float(SAMPLES))*vec2(cos(2.4*k),sin(2.4*k));
        vec3 c=scene(uv,2.*PI*fract(iTime/3.),lens);
        float vignette=1.-.086*dot(uv,uv);
        col+=tonemapAgXPunchy(c*1.16*vignette);
    }
    fragColor=vec4(linearToSrgb(col/float(SAMPLES))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
