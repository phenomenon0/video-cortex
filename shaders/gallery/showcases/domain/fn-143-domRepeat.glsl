#version 300 es
// vec2 domRepeat(vec2 p, vec2 s) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/domain/fn-143-domRepeat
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
// Contrast curve on [0,1] that keeps 0, 0.5 and 1 fixed. k > 1 adds contrast, k < 1 flattens.
float gain(float x, float k) {
    float a = 0.5 * pow(2.0 * ((x < 0.5) ? x : 1.0 - x), k);
    return (x < 0.5) ? a : 1.0 - a;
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

// ---- shader-skills library: domain ----
// Infinite repetition with period s. Returns the local coordinate centered in its cell. Exact only while each instance stays inside its own cell. For instances that vary per cell or overhang, evaluate the 2 or 3 neighboring cells too (see references/sdf-library-guide.md).
float domRepeat(float p, float s) { return p - s * floor(p / s + 0.5); }
vec2 domRepeat(vec2 p, vec2 s) { return p - s * floor(p / s + 0.5); }
vec3 domRepeat(vec3 p, vec3 s) { return p - s * floor(p / s + 0.5); }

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
// FIRST LIGHT | dew on a butterfly's wing
// @render time=0.25
const float ROW=.73;
const float MAG=4.15; // horizontal cells per half image height
const int SAMPLES=24;
float sq(float x){return x*x;}
float lobe(float x){return exp(-x*x);}

vec3 wing(vec2 pos,float t,float px){
    vec2 p=mat2(.84,-.543,.543,.84)*pos*MAG;
    float fold=.28*p.x+.17*p.y;
    p.y+=.034*p.x*p.x+.15*sin(p.x*.85);
    p.x+=.32*sin(.65*p.y+.25*p.x)+.12*sin(p.y*1.3);
    p+=.18*(valueNoise(p*.87)-.5);
    float tilt=.45*sin(t+fold)+.18*sin(2.*fold+.3*sin(t));
    float row=floor(p.y/ROW+.5);
    vec3 col=vec3(.002,.003,.005);
    // Back to front. The row offset is applied BEFORE the centered fold.
    for(int j=1;j>=-1;j--){
        float y=row+float(j);
        vec2 pitch=vec2(1.,ROW);
        vec2 grid=p-vec2(.5*mod(y,2.)+.22*sin(y*1.3),0.);
        vec2 local=domRepeat(grid,pitch)-vec2(0.,float(j)*ROW);
        for(int i=-1;i<=1;i++){
            vec2 q=local-vec2(float(i),0.);
            if(abs(q.x)>1.26)continue;
            vec2 id=floor(grid/pitch+.5)+vec2(i,j);
            vec3 h=hash33(vec3(id,12.));
            vec2 center=p-q;
            q+=.17*(h.xy-.5);
            q.x+=((h.z-.5)*.34-.055)*q.y+.035*q.y*q.y;
            float x=q.x/(.535+.09*h.y-.09*sq(q.y-.23));
            float u=x*(1.+.06*q.y)+.008*sin(7.*q.y+h.y*10.);
            float f=u*(54.+h.z*13.)+h.x*12.;
            float tip=q.y-.62+.23*sq(x)+.14*sq(sq(x))+.21*(h.x-.5)+.13*x*(h.y-.5);
            tip+=.046*cos(f*(.22+.085*h.y))+.013*cos(f*.71)+.009*sin(f*1.8);
            float side=(abs(x)-1.)*.5;
            float d=max(side,tip);
            float shadow=max(side-.042,tip-.075);
            col*=.13+.87*smoothstep(-.065,.136,shadow);
            if(d>px)continue;
            // Thin ridges flare on one face, with cross-ribs between.
            float rib=.5+.5*cos(f);
            float bridge=.5+.5*cos(111.*q.y+2.*sin(f*.5)+h.x*8.);
            float grit=valueNoise(vec2(u*43.,q.y*32.)+id*11.);
            float angle=.35*x+.23*q.y+tilt+.52*(h.z-.5)+.08*(grit-.5);
            vec3 blue=mix(vec3(.068,.028,.37),vec3(.006,.28,.74),smoothstep(-.65,.04,angle));
            blue=mix(blue,vec3(.014,.64,.48),smoothstep(.02,.65,angle));
            float r=length((center-vec2(1.,-1.))*vec2(.8,1.))+.6*h.x+.33*sin(center.y*.85);
            vec3 base=mix(blue,vec3(.008,.004,.009),smoothstep(2.6,3.15,r));
            float amber=smoothstep(3.68,4.25,r)*(1.-smoothstep(4.45,5.18,r));
            base=mix(base,mix(vec3(.66,.21,.027),vec3(1.,.65,.22),h.z),amber);
            base=mix(base,blue,smoothstep(5.65,6.55,r));
            float gain=(.16+1.65*lobe(angle*2.75))*(.45+.88*h.y);
            vec3 c=base*gain*(.31+.39*rib+.19*bridge+.54*grit);
            float rim=lobe((d+.016)*66.);
            c+=vec3(.65,.88,1.)*(.006+.33*lobe(7.*angle))*
                (rim*.66+sq(sq(rib))*(.14+1.6*grit*grit));
            // Narrow, broken specular trace on the steep flank of each ridge.
            float facet=angle+.21*sin(f)+.09*(grit-.5);
            c+=vec3(.68,.9,1.)*lobe(facet*15.)*sq(rib)*sq(grit)*1.6;
            c+=base*rim*(.17+.8*grit);
            col=mix(col,c,1.-smoothstep(-px,px,d));
        }
    }
    return col*(.39+1.7*lobe((pos.y-.3*pos.x+.22*sin(t))*1.65));
}

vec3 photo(vec2 uv,float t,float px){
    vec2 p=uv+vec2(.026*sin(t),.04*cos(t));
    // Accumulate every shadow, including where two penumbrae meet.
    vec2 sun=normalize(vec2(-.73+.17*sin(t),.75));
    float light=1.;
    vec3 cap=vec3(0.,0.,1.);
    bool inside=false;
    for(int i=0;i<5;i++){
        vec3 drop=vec3(.36,.086,.306);
        if(i==1)drop=vec3(-.29,-.22,.093);
        if(i==2)drop=vec3(-.126,-.26,.037);
        if(i==3)drop=vec3(.886,.12,.059);
        if(i==4)drop=vec3(-.79,.06,.035);
        vec2 delta=(p-drop.xy)/drop.z;
        float m=length(delta);
        if(m<1.){cap=drop;inside=true;}
        if(m<2.2){
            float occl=smoothstep(.98,1.19,m);
            float shade=smoothstep(.72,1.67,length(delta+.48*sun));
            float focus=lobe((m-1.17)*10.)*lobe(length(delta+1.17*sun)*2.8);
            light*=(.07+.93*occl)*(.15+.85*shade+4.8*focus);
        }
    }
    if(!inside)return wing(p,t,px)*light;
    vec2 q=(p-cap.xy)/cap.z;
    float r=length(q);
    // Trace through the water-air interface down to the wing plane.
    float z=sqrt(max(0.,1.-r*r));
    vec3 n=vec3(q,z);
    vec3 v=reflect(vec3(0.,0.,-1.),n);
    vec3 tr=refract(vec3(0.,0.,-1.),n,1./1.333);
    // The cap center sits a little above the contact plane.
    vec3 c=wing(p-cap.z*(z+.21)*tr.xy/tr.z,t,px);
    float fres=.021+.979*pow(1.-z,5.);
    float sky=smoothstep(.035,.165,v.y+.27*v.x+.04*sin(13.*v.x));
    vec3 env=mix(vec3(.052,.082,.139),vec3(1.3,2.5,4.2),sky);
    vec2 a=v.xy-.78*sun;
    a.y+=.29*a.x;
    float windowLight=(1.-smoothstep(.03,.075,abs(a.y)))*(1.-smoothstep(.17,.26,abs(a.x)));
    windowLight*=.32+.68*smoothstep(.008,.018,abs(a.x-.06));
    env+=vec3(185.,162.,136.)*(windowLight+2.*lobe(length(a)*23.)+.12*lobe(length(a)*4.))*smoothstep(.0,.26,v.z);
    env+=vec3(12.,23.,38.)*lobe((v.x-.87+.28*v.y)*34.)*lobe(v.y*2.4)*smoothstep(.04,.43,v.z)
        +vec3(36.,44.,58.)*lobe(length(v.xy-vec2(-.72,.22))*29.)*smoothstep(.1,.42,v.z);
    float bounce=lobe(length(q+.77*sun)*3.8);
    return mix(c*(.025+.62*z*z+4.3*bounce)*smoothstep(.01,.33,z),env,fres);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    float t=6.2831853*fract(iTime/3.);
    float blur=max(.0021,1.1/iResolution.y)+.014*min(1.,sq(uv.y-.29*uv.x));
    vec3 sum=vec3(0.);
    for(int k=0;k<SAMPLES;k++){
        float a=float(k)*2.39996;
        vec2 off=vec2(cos(a),sin(a))*sqrt((float(k)+.5)/float(SAMPLES));
        vec3 c=photo(uv+off*blur,t,MAG/iResolution.y);
        sum+=tonemapAgXPunchy(c*exp(-.34*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(sum/float(SAMPLES))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
