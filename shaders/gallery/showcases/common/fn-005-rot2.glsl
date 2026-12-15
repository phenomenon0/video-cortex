#version 300 es
// mat2 rot2(float a) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/common/fn-005-rot2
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
// Meridian • jewelled surveyor's compass
// @render time=0.46
#define DEBUG_MODE 0 // 5 blade and shadow masks

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;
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

// ---- shader-skills library: sdf2d ----
// Unsigned distance to segment a-b. Subtract a width to get a stroke.
float sdSegment(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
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
const float tilt=0.645; // sine of elevation
const float zoom=1.01;
const float bearing=0.36;
const float excursion=0.46;
const vec3 gold=vec3(1.0,0.50,0.123);
const vec3 nickel=vec3(0.72,0.82,0.94);
const vec3 shell=gold;
float aa;
float mask(float d){return 1.0-smoothstep(-aa,aa,d);}
float line(float x,float w){return mask(abs(x)-w);}
float bell(float x,float w){x/=w;return exp(-x*x);}
float az(vec2 p){if(dot(p,p)<1e-14)return 0.0;return atan(p.y,p.x);}
float cut(float u,float v){return valueNoise(vec2(u,v))-0.5;}
float strip(float x,float w,float blur){return 1.0-smoothstep(w-blur,w+blur,abs(x));}
vec2 plane(vec2 p,float z){return p-vec2(0,z*sqrt(1.0-tilt*tilt)/tilt);}

// Reflected softboxes and black flags. Fine lathe tracks perturb the
// normal along the radial direction, independent of the view.
vec3 cards(vec3 n){
    vec3 v=vec3(0,-sqrt(1.0-tilt*tilt),tilt);
    vec3 r=reflect(-v,n);
    float u=dot(r,vec3(0.86,0.42,0.28));
    float w=dot(r,vec3(-0.41,0.67,0.62));
    vec3 cool=vec3(0.69,0.84,1.0), warm=vec3(1.0,0.81,0.57);
    vec3 env=vec3(0.024)+0.08*max(r.z,0.0);
    env+=cool*(3.3*strip(u+0.38,0.24,0.12)+7.0*strip(u+0.69,0.025,0.037))*smoothstep(-0.65,0.5,r.z);
    env+=warm*(1.9*strip(w-0.32,0.15,0.08)+4.0*bell(w-0.12,0.037));
    env+=cool*4.1*strip(r.x-0.89,0.042,0.064);
    env+=vec3(0.48,0.25,0.14)*max(0.0,-r.z);
    return env;
}
vec3 turned(vec2 p,float slope,vec3 metal,float scale){
    float r=length(p);
    vec2 radial=p/max(r,0.00001);
    float wear=cut(p.x*27.0,p.y*27.0);
    float tool=cut(r*290.0,scale)+0.46*cut(r*135.0,scale);
    float pits=valueNoise(p*217.0);
    float patina=smoothstep(0.21,0.54,wear+0.4*(pits-0.5));
    slope+=0.092*tool+0.038*(pits-0.5);
    vec3 n=vec3(radial*sin(slope),cos(slope));
    vec3 sheen=cards(n)*(0.89+0.38*tool+0.18*pits);
    // Broken hairline abrasions following the tool path.
    float arc=cut(r*191.0,scale+radial.x*3.0+radial.y*2.0);
    sheen*=1.0-0.58*smoothstep(0.28,0.47,arc);
    sheen+=vec3(0.34)*smoothstep(0.38,0.49,-arc);
    return mix(metal*sheen,metal*vec3(0.17,0.13,0.12),patina*0.73);
}

// Engraved capitals and numerals in a local y-up grid.
float glyph(vec2 p,int k){
    vec2 a=vec2(-0.6,1),b=vec2(0.6,1);
    vec2 q=vec2(p.x,abs(p.y));
    float left=sdSegment(p,a,-b), right=sdSegment(p,b,-a);
    float bars=sdSegment(q,a,b);
    float mid=sdSegment(p,vec2(-0.6,0),vec2(0.6,0));
    float serif=sdSegment(vec2(abs(p.x),abs(p.y)),vec2(0.31,1),vec2(0.89,1));
    if(k==10)return min(min(left,right),min(sdSegment(p,a,-a)-0.072,serif));
    if(k==11)return min(min(left-0.06,bars),min(mid+0.02,sdSegment(q,b,vec2(0.6,0.68))));
    if(k==12){
        // Two opposing rounded bowls, distinct from the square numeral 5.
        vec2 t=p.y<0.0?-p:p;
        vec2 u=t-vec2(clamp(t.x,-0.18,0.18),0.5);
        float arc=abs(length(u)-0.5);
        if(t.x>0.18 && t.y<0.67)
            arc=min(length(t-vec2(0.18,0)),length(t-vec2(0.65,0.67)));
        return arc-0.022;
    }
    if(k==5){
        vec2 t=p.y<0.0?-p:p;
        return min(mid,min(bars,sdSegment(t,a,vec2(-0.6,0))));
    }
    if(k==13){
        p.x=abs(p.x);
        return min(sdSegment(p,vec2(0,0.53),vec2(0.45,-1)),sdSegment(p,vec2(0.45,-1),vec2(0.97,1))-0.05);
    }
    if(k==0)return abs(length(p-vec2(0,clamp(p.y,-0.42,0.42)))-0.58);
    if(k==1)return min(sdSegment(p,vec2(0,-1),vec2(0,1)),min(sdSegment(p,vec2(-0.45,0.61),vec2(0,1)),sdSegment(p,-a,-b)));
    if(k==2)return min(bars,min(mid,sdSegment(p.y<0.0?-p:p,b,vec2(0.6,0))));
    if(k==3)return min(right,min(bars,mid));
    if(k==7)return min(sdSegment(p,a,b),sdSegment(p,b,vec2(-0.31,-1)));
    if(k==9)return min(right,min(bars,min(mid,sdSegment(p,a,vec2(-0.6,0)))));
    if(k==4)return min(right,min(mid,sdSegment(p,a,vec2(-0.6,0))));
    return min(left,min(bars,min(mid,sdSegment(p,-a,vec2(0.6,0)))));
}
float bearingLabel(vec2 p,int n){
    float d=9.0;
    float center=n>=100?1.0:(n>=10?0.5:0.0);
    for(int i=0;i<3;i++){
        float x=center-float(i);
        d=min(d,glyph(p-vec2(1.86*x,0),n%10));
        if(n<10)break;
        n/=10;
    }
    return d;
}

vec3 face(vec2 p){
    float a=az(p),r=length(p);
    float sun=bell(cos(a-0.82),0.46);
    float grain=cut(r*239.0,9.0);
    float light=0.41+sun*(0.91+0.36*grain)+0.21*p.y;
    vec3 c=vec3(0.004,0.025,0.036)*light;
    vec3 ink=vec3(0.92,0.72,0.41)*(0.83+0.4*light+0.22*grain);
    float tick=(0.25-a/TAU)*180.0;
    float major=1.0-step(0.5,mod(floor(tick+0.5),5.0));
    float third=1.0-step(0.5,mod(floor(tick+0.5),15.0));
    float graduations=mask(abs(tick-floor(tick+0.5))*0.032-0.0022-major*0.0025-third*0.002)
        *mask(max(r-0.965,0.926-0.034*major-0.031*third-r));
    float circles=line(r-0.973,0.004)+line(r-0.852,0.002)+line(r-0.725,0.002)+line(r-0.712,0.003);
    c=mix(c,ink,clamp(graduations+circles,0.0,1.0));
    float sector=floor(tick/15.0+0.5);
    vec2 q=rot2(sector*TAU/12.0)*p;
    int k=int(mod(sector,12.0));
    if(r>0.725&&r<0.852&&abs(q.x)<0.13){
        vec2 local=q-vec2(0,0.789);
        float d=bearingLabel(local/0.031,k*30);
        c=mix(c,ink,mask((d-0.139)*0.031));
    }
    // Four cardinal bearings. Keep letters upright on the face.
    vec2 cardinal=rot2(-float(k)*TAU/12.0)*vec2(0,0.592);
    if(k%3==0&&length(p-cardinal)<0.113){
        float d=glyph((p-cardinal)/0.064,10+k/3);
        c=mix(c,k==0?vec3(1.6,0.18,0.045):ink*1.32,mask((d-0.081)*0.064));
    }
    float dotArc=(fract(tick/5.0+0.5)-0.5)*0.116;
    c=mix(c,ink,mask(length(vec2(dotArc,r-0.676))-0.006));
    c=mix(c,ink*0.64,line(r-0.47,0.002));
    for(int i=0;i<3;i++){
        vec2 t=p;

        if(i==1)t=rot2(TAU/8.0)*p;
        if(abs(t.x)>abs(t.y))t=vec2(-t.y,t.x);
        if(t.y<0.0)t=-t;

        if(i==0)t=rot2(TAU/16.0)*vec2(min(abs(p.x),abs(p.y)),max(abs(p.x),abs(p.y)));
        float edge=abs(t.x)+0.205*(t.y-(i==0?0.36:(i==1?0.53:0.49)));
        c=mix(c,mix(ink*0.66,c*0.28,mask(t.x)),mask(edge));
        c=mix(c,ink,mask(abs(edge)-0.0027));
    }
    return c;
}

// Needle ground to a ridge with a pierced counterweight.
float needle(vec2 p){
    float outer=abs(p.x)-0.109*(0.885-abs(p.y));
    float slot=sdSegment(p,vec2(0,-0.195),vec2(0,-0.51))-0.023;
    return max(outer,-slot);
}
vec3 works(vec2 p,float angle){
    vec3 c=face(rot2(-bearing)*p/0.927);
    float r=length(p);
    vec2 sun=vec2(-0.86,0.57);
    c*=0.22+0.78*(1.0-smoothstep(0.92,1.055,length(p+sun*0.134)));
    c*=0.18+0.82*(1.0-smoothstep(0.928,1.015,r));
    mat2 inv=rot2(-angle);
    vec2 q=inv*plane(p,0.066);
    vec2 s=inv*(p+sun*0.066);
    float d=needle(q),shadow=min(needle(s),length(s)-0.126);
#if DEBUG_MODE == 5
    return vec3(mask(d),mask(shadow),0);
#endif
    c*=0.21+0.79*smoothstep(-0.023,0.028,shadow);
    c*=0.16+0.84*smoothstep(0.072,0.17,r);
    vec2 foot=plane(p,0.025);
    c=mix(c,turned(foot,0.46,gold,7.0)*0.32,mask(length(foot)-0.103));
    c=mix(c,vec3(0.054,0.029,0.014),mask(needle(inv*plane(p,0.052))));
    if(d<aa){
        float grind=cut(q.x*226.0,13.0*q.y);
        float facet=2.0*smoothstep(-aa,aa,q.x)-1.0;
        float nx=0.27*facet+0.042*grind;
        vec3 n=normalize(vec3(transpose(inv)*vec2(nx,0.032*sign(q.y)),1));
        vec3 light=cards(n);
        vec3 blade=nickel*(0.18+0.11*facet+0.55*light);
        if(q.y>0.0)blade=vec3(0.91,0.011,0.002)*(0.59-0.44*facet+0.34*light)+0.023*light;
        blade*=0.96+0.38*grind;
        blade=mix(blade,gold*(0.62+light),mask(-d-0.006));
        blade+=(0.17+1.6*bell(angle-0.77,0.22))*line(q.x,0.0017);
        c=mix(c,blade,mask(d));
    }
    // Layered collet, retaining lip and domed ruby cup.
    vec2 hub=plane(p,0.102);
    float h=length(hub);
    c*=0.18+0.82*smoothstep(0.108,0.15,length(q+inv*sun*0.043));
    c=mix(c,gold*0.116,mask(length(plane(p,0.08))-0.127));
    vec3 cup=turned(hub,0.25+0.97*smoothstep(0.11,0.128,h),gold,5.0);
    cup*=1.0-0.94*line(h-0.097,0.005);
    cup+=gold*line(h-0.103,0.002);
    cup=mix(cup,turned(hub,-0.91,nickel,3.0),mask(h-0.081));
    cup*=1.0-0.86*line(h-0.066,0.004);
    vec2 ruby=hub/0.056;
    vec3 gem=vec3(0.019,0.0004,0.006)+vec3(0.94,0.008,0.036)*bell(length(ruby-vec2(0.31,-0.44)),0.38);
    gem+=vec3(2.9)*bell(length(ruby-vec2(-0.32,0.39)),0.17);
    gem+=vec3(0.73,0.11,0.08)*bell(length(ruby)-0.83,0.072);
    cup=mix(cup,gem,mask(h-0.056));
    return mix(c,cup,mask(h-0.126));
}

// Saddle leather, recessed stitch channel, individually tensioned thread.
vec3 leather(vec2 p){
    vec2 q=rot2(0.57)*p;
    float pebble=valueNoise(q*98.0+valueNoise(q*38.0)*1.7);
    float pores=valueNoise(q*253.0);
    float stain=valueNoise(q*3.0)+0.38*valueNoise(q*15.0);
    vec3 color=vec3(0.009,0.021,0.026)*(0.33+stain)*(0.65+pebble*0.47+pores*0.19);
    color+=vec3(0.002,0.004,0.005)*smoothstep(0.52,0.94,pebble)*pores;
    float x=q.x+1.465;
    float id=floor(q.y*6.0);
    vec2 t=vec2(x,(fract(q.y*6.0)-0.5)/6.0);
    t.x+=0.006*cut(id,9.0)+t.y*0.107;
    color*=1.0-0.75*bell(x,0.041)-0.19*bell(abs(x)-0.071,0.007);
    color*=1.0-0.91*bell(length(vec2(x,abs(t.y)-0.078)),0.028);
    float stitch=sdSegment(t,vec2(0,-0.059),vec2(0,0.059));
    color=mix(color,vec3(0.11,0.071,0.037)*(0.27+0.55*bell(t.x+0.005,0.009)+0.1*sin(271.0*(t.y+t.x))),mask(stitch-0.012));
    return color*(0.21+0.65*bell(dot(p,vec2(0.53,-0.74))+0.63,1.09));
}

vec3 pendant(vec3 c,vec2 p){
    vec2 b=rot2(-bearing)*p;
    vec2 u=b-vec2(1.485,0);
    float tube=length(u)-0.205;
    float t=clamp(tube/0.034,-1.0,1.0);
    vec3 hoop=turned(u,asin(t),gold,16.0);
    c=mix(c,hoop,mask(abs(tube)-0.034));
    float x=b.x-1.224;
    float grip=0.071+0.043*bell(x-0.024,0.042)+0.038*bell(x+0.049,0.018);
    float a=asin(clamp(b.y/grip,-1.0,1.0));
    float flute=sin(24.0*a);
    vec3 n=normalize(vec3(rot2(bearing)*vec2(0.37*sin(58.0*x),sin(a)),cos(a)));
    vec3 cap=gold*(0.075+cards(n))*(0.68+0.32*flute);
    cap*=1.0-0.91*bell(x+0.018,0.008);
    cap+=gold*1.5*bell(x-0.066,0.005);
    return mix(c,cap,mask(max(abs(x)-0.08,abs(b.y)-grip)));
}

// Projected cylindrical layers. Each has its own occluding top and side.
vec3 barrel(vec3 c,vec2 p,float radius,float bottom,float top,vec3 metal,float grooves){
    vec2 lo=plane(p,bottom),hi=plane(p,top);
    float y=-sqrt(max(0.0,radius*radius-p.x*p.x));
    float h=clamp((lo.y-y)/max(0.001,lo.y-hi.y),0.0,1.0);
    float dist=length(vec2(p.x,mix(lo.y,hi.y,h)))-radius;
    vec2 xy=vec2(p.x,y);
    float phase=az(xy)*238.0;
    float ridge=sin(phase)*grooves*(1.0-smoothstep(0.81,0.98,abs(p.x)/radius));
    vec3 wall=turned(rot2(0.14*ridge)*xy,1.57+0.25*(0.5-h),metal,1.0);
    float u=xy.x/radius+0.013*ridge;
    float reflection=0.035+2.97*strip(u+0.62,0.132,0.089)+2.4*bell(u-0.71,0.118)
        +0.57*bell(u+0.26,0.12)+2.8*bell(u-0.54,0.022);
    wall=metal*(wall*0.015+reflection)*(0.94+0.29*cut(h*43.0,u*3.0));
    wall*=0.08+0.48*bell(h-0.53,0.36)+0.68*bell(h-0.88,0.041);
    wall*=1.0-0.42*ridge+0.29*cut(h*17.0,6.0);
    c=mix(c,wall,mask(dist));
    float edge=length(hi)-radius;
    vec3 lid=turned(hi,0.22+1.07*smoothstep(-0.022,0.0,edge),metal,9.0);
    return mix(c,lid,mask(edge));
}
vec3 scene(vec2 p,float angle){
    vec2 top=plane(p,0.115);
    float r=length(top);
    vec3 c=vec3(0);
    if(r>1.133){
        vec2 ground=plane(p,-0.154);
        c=leather(ground);
        float shadow=length(ground-vec2(0.236,-0.155));
        c*=0.17+0.83*smoothstep(1.0,1.339,shadow);
        c*=0.085+0.915*smoothstep(1.09,1.248,length(ground));
        vec2 bs=rot2(-bearing)*(ground-vec2(0.127,-0.095));
        c*=0.34+0.66*smoothstep(0.0,0.111,abs(length(bs-vec2(1.485,0))-0.205));
        c=pendant(c,p);
        c=barrel(c,p,1.158,-0.154,-0.103,gold,0.0);
        c=barrel(c,p,1.142,-0.103,0.054,shell,1.0);
        c=barrel(c,p,1.169,0.054,0.115,shell,0.0);
    }
    if(r>1.009 && r<1.154){
        float slope=0.49+0.51*smoothstep(1.123,1.16,r)-1.17*(1.0-smoothstep(1.024,1.064,r));
        vec3 rim=turned(top,slope,shell,12.0);
        vec2 tangent=top/max(r,0.0001);
        float flash=dot(tangent,vec2(0.76,-0.65));
        rim*=0.18+3.4*bell(flash+0.85,0.18)+2.1*bell(flash-0.79,0.127);
        rim+=gold*(1.35*bell(flash-0.5,0.08)+0.9*bell(flash+0.22,0.092));
        rim*=1.0-0.94*line(r-1.124,0.004);
        rim+=shell*line(r-1.132,0.0017);
        rim=mix(rim,turned(top,slope,gold,6.0),mask(r-1.079));
        rim*=1.0-0.94*line(r-1.069,0.003);
        // Four flush, differently clocked, slotted steel screws.
        float idx=floor((az(top)-bearing)*4.0/TAU);
        vec2 seat=rot2(-bearing-(idx+0.5)*TAU/4.0)*top-vec2(1.101,0);
        float z=length(seat);
        if(z<0.029){
            rim*=0.04+0.96*smoothstep(0.019,0.026,z);
            float slot=(rot2(0.35+1.13*idx)*seat).y;
            vec3 screw=turned(seat,0.18+0.88*smoothstep(0.011,0.018,z),nickel,3.0);
            screw+=vec3(0.78)*line(slot-0.004,0.001);
            screw*=1.0-0.97*line(slot,0.003);
            rim=mix(rim,screw,mask(z-0.018));
        }
        c=mix(c,rim,mask(r-1.146));
    }
    if(r<1.036){
        // Vertical inner rehaut and the recessed dial below it.
        vec3 dial=works(p,angle);
        vec2 wall=vec2(p.x,sqrt(max(0.0,1.0404-p.x*p.x)));
        vec3 inner=turned(wall,-1.47,gold,4.0)*(0.086+0.42*smoothstep(1.02,1.16,length(p)));
        inner*=1.0-0.91*line(r-1.007,0.005);
        dial=mix(dial,inner,mask(1.02-length(p)));
        float g=dot(top,vec2(0.74,0.67))+0.13*r*r;
        vec3 glass=vec3(0.56,0.82,1.0)*(0.002+0.042*strip(g-0.87,0.17,0.085)+0.063*bell(g-0.636,0.021));
        glass+=vec3(0.37,0.48,0.57)*bell(r-1.009,0.005)*smoothstep(-0.25,0.94,-top.y);
        c=mix(c,dial+glass,mask(r-1.02));
    }
    return c;
}
// Field switches every half-cycle. The step response solves a damped
// oscillator with zero velocity at the switch (three damped half-waves).
// The denominator enforces x(1.5) = -x(0), even with residual motion.
float deflection(float time){
    float halfTurns=2.0*fract(time/3.0);
    float t=1.5*fract(halfTurns);
    float decay=3.21;
    float tail=exp(-1.5*decay);
    float response=exp(-decay*t)*(cos(TAU*t)+(decay/TAU)*sin(TAU*t));
    return (1.0-2.0*step(1.0,halfTurns))*(1.0-2.0*response/(1.0-tail));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float angle=bearing+excursion*deflection(iTime);
    float fit=max(zoom,1.67*iResolution.y/iResolution.x);
    aa=1.17*fit/iResolution.y;
    vec3 sum=vec3(0);
    for(int j=0;j<4;j++){
        vec2 offset=(vec2(j%2,j/2)-0.5)*0.5;
        vec2 uv=(2.0*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        vec2 p=fit*uv+vec2(0.206,-0.015);
        p.y/=tilt;
        sum+=tonemapAgX(scene(p,angle)*1.27);
    }
    fragColor=vec4(linearToSrgb(sum*0.25)+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
