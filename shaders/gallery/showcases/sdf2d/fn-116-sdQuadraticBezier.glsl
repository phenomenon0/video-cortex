#version 300 es
// float sdQuadraticBezier(vec2 pos, vec2 A, vec2 B, vec2 C) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf2d/fn-116-sdQuadraticBezier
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
// The garden upside down
// @render time=0.35
#define DEBUG_MODE 0

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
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
// Unsigned distance to a 3D quadratic Bezier curve A-B-C; subtract a radius for a tube. Solves the closest-point cubic analytically. Falls back to a segment when the curve is straight.
float sdQuadraticBezier(vec3 pos, vec3 A, vec3 B, vec3 C) {
    vec3 a = B - A;
    vec3 b = A - 2.0 * B + C;
    vec3 c = a * 2.0;
    vec3 d = A - pos;
    float bb = dot(b, b);
    if (bb < 1e-10) {
        vec3 pa = pos - A, ca = C - A;
        return length(pa - ca * clamp(dot(pa, ca) / dot(ca, ca), 0.0, 1.0));
    }
    float kk = 1.0 / bb;
    float kx = kk * dot(a, b);
    float ky = kk * (2.0 * dot(a, a) + dot(d, b)) / 3.0;
    float kz = kk * dot(d, a);
    float pp = ky - kx * kx;
    float q = kx * (2.0 * kx * kx - 3.0 * ky) + kz;
    float h = q * q + 4.0 * pp * pp * pp;
    float res;
    if (h >= 0.0) {
        h = sqrt(h);
        vec2 x = (vec2(h, -h) - q) / 2.0;
        vec2 uv = sign(x) * pow(abs(x), vec2(1.0 / 3.0));
        float t = clamp(uv.x + uv.y - kx, 0.0, 1.0);
        res = dot2(d + (c + b * t) * t);
    } else {
        float z = sqrt(-pp);
        float v = acos(clamp(q / (pp * z * 2.0), -1.0, 1.0)) / 3.0;
        float m = cos(v);
        float n = sin(v) * 1.7320508;
        vec2 t = clamp(vec2(m + m, -n - m) * z - kx, 0.0, 1.0);
        res = min(dot2(d + (c + b * t.x) * t.x), dot2(d + (c + b * t.y) * t.y));
    }
    return sqrt(res);
}

// ---- shader-skills library: sdf2d ----
// Unsigned distance to segment a-b. Subtract a width to get a stroke.
float sdSegment(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}
// Unsigned distance to a quadratic Bezier curve A-B-C. Solves the closest-point cubic analytically. Falls back to a segment when the curve degenerates to a line. Float error in the cubic solve is about 1e-4.
float sdQuadraticBezier(vec2 pos, vec2 A, vec2 B, vec2 C) {
    vec2 a = B - A;
    vec2 b = A - 2.0 * B + C;
    vec2 c = a * 2.0;
    vec2 d = A - pos;
    float bb = dot(b, b);
    if (bb < 1e-10) return sdSegment(pos, A, C);
    float kk = 1.0 / bb;
    float kx = kk * dot(a, b);
    float ky = kk * (2.0 * dot(a, a) + dot(d, b)) / 3.0;
    float kz = kk * dot(d, a);
    float pp = ky - kx * kx;
    float q = kx * (2.0 * kx * kx - 3.0 * ky) + kz;
    float h = q * q + 4.0 * pp * pp * pp;
    float res;
    if (h >= 0.0) {
        h = sqrt(h);
        vec2 x = (vec2(h, -h) - q) / 2.0;
        vec2 uv = sign(x) * pow(abs(x), vec2(1.0 / 3.0));
        float t = clamp(uv.x + uv.y - kx, 0.0, 1.0);
        res = dot2(d + (c + b * t) * t);
    } else {
        float z = sqrt(-pp);
        float v = acos(clamp(q / (pp * z * 2.0), -1.0, 1.0)) / 3.0;
        float m = cos(v);
        float n = sin(v) * 1.7320508;
        vec2 t = clamp(vec2(m + m, -n - m) * z - kx, 0.0, 1.0);
        res = min(dot2(d + (c + b * t.x) * t.x), dot2(d + (c + b * t.y) * t.y));
    }
    return sqrt(res);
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
const float bend=0.13;
const float breath=0.052;
const vec3 amber=vec3(1.0,0.64,0.27);
float px, phase;
vec2 A,B,C;
float sq(float v){return v*v;}
float bell(vec2 v){return exp(-dot(v,v));}
vec2 pointAt(float x){
    float u=0.25*x+0.5;
    return mix(mix(A,B,u),mix(B,C,u),u);
}
vec3 grove(vec2 p){
    float l=bell((p-vec2(-1.12,0.91))*vec2(1.2,1.7));
    float m=valueNoise(p*2.4)+0.27*valueNoise(p*5.0);
    vec3 c=vec3(0.002,0.018,0.014)*exp(3.1*m)+vec3(0.002,0.008,0.016);
    c+=amber*l*(1.0+m);
    c+=vec3(0.002,0.098,0.13)*bell((p-vec2(1.5,-0.27))*1.8);
    return c;
}
vec3 garden(vec2 p){
    vec3 c=grove(p);
    for(int i=0;i<50;i++){
        vec2 s=hash22(vec2(float(i),4.0));
        vec2 a=s*vec2(4.4,2.6)-vec2(2.2,1.3);
        a.x+=0.034*sin(phase+5.0*a.y);
        float u=hash12(s*13.0);
        float r=length(p-a)/(0.046+0.21*u);
        float w=0.08+0.22*u;
        c+=(1.0-smoothstep(1.0-w,1.0+w,r))*(0.6+0.6*r*r)
          *(amber*2.4*bell((a-vec2(-1.04,0.82))*1.8)+vec3(0.064,0.17,0.16)*sq(u));
    }
    vec2 f=p-vec2(-0.94+0.08*sin(phase-0.6),-0.56);
    for(int i=0;i<11;i++){
        float t=float(i)*0.571;
        vec2 v=vec2(cos(t),sin(t));
        vec2 q=vec2(dot(f,v),dot(f,vec2(-v.y,v.x)));
        c=mix(c,vec3(0.87,0.021,0.084)*(0.73+0.58*v.y),0.54*bell((q-vec2(0.43,0.0))*vec2(2.46,4.0)));
    }
    // Soft out-of-focus capture threads, each with a different depth of field.
    for(int i=0;i<3;i++){
        float k=float(i);
        vec2 a=vec2(-2.0,1.47-0.45*k);
        vec2 b=vec2(-0.13,0.34-0.93*k+0.09*sin(phase+k));
        vec2 e=vec2(2.0,0.91-0.62*k);
        float dist=sdQuadraticBezier(p,a,b,e);
        float width=0.013+0.007*k;
        float light=0.36+0.34*sin(8.0*p.x+k);
        c+=vec3(0.7,0.86,0.83)*exp(-sq(dist/width))*0.068*light;
        float u=p.x*3.5+k+0.23*sin(5.0*p.x+k);
        float flare=hash12(vec2(floor(u),k));
        c+=amber*0.36*flare*flare*(1.0-smoothstep(0.43,1.13,length(vec2((fract(u)-0.5)*0.31,dist))/(width*(1.3+1.15*flare))));
    }
    return mix(c,vec3(0.84,0.25,0.018),0.84*bell(f*4.0));
}
// Two staggered whorls with fluted petals and a raised disk of florets
vec3 cosmos(vec2 p,float w){
    vec3 c=grove(p);
    p-=vec2(-0.16+0.15*sin(phase-0.6),-0.07);
    p.y+=0.13*p.x;
    float r=length(p);
    float a=atan(p.y,p.x+1e-7);
    c=mix(c,vec3(0.09,0.19,0.022),smoothstep(0.0,0.06,-p.y)*(1.0-smoothstep(0.019,0.024+w,abs(p.x+0.15*p.y+0.11*p.y*p.y))));
    for(int j=0;j<2;j++){
        float t=a*1.4323945+0.43*float(j)+0.06*sin(a*3.0);
        float id=floor(t+0.5);
        float h=0.5+0.5*sin(id*4.18879+float(j));
        float u=fract(t+0.5)-0.5;
        float v=r/(0.77+0.25*h-0.12*float(j));
        float edge=length(vec2((v-0.49)*1.98,u*(1.49+0.75*v)))-1.0+0.038*cos(u*31.0+h*7.0)+0.01*cos(69.0*u);
        float folds=0.5+0.5*cos(20.0*u+v*2.0+h);
        vec3 petal=mix(vec3(0.31,0.001,0.043),vec3(2.9,0.15,0.47),smoothstep(0.14,0.89,v+0.086*folds));
        petal+=vec3(1.9,0.83,0.61)*pow(v,5.0)*0.52;
        petal*=(0.37+0.64*float(j))*(0.47+0.38*folds+0.28*h+0.13*cos(61.0*u+v*4.0)+0.14*sin(a*3.0+v));
        petal+=vec3(1.6,0.46,0.22)*exp(-abs(edge)*26.0)*max(0.0,-sin(a))*v;
        petal*=0.5+0.5*smoothstep(0.21,0.34,v);
        c=mix(c,petal,1.0-smoothstep(-w*2.0,w*2.0,edge));
    }
    vec2 cell=p*51.0;
    cell.x+=0.5*mod(floor(cell.y),2.0);
    float pollen=hash12(floor(cell));
    float cap=bell((fract(cell)-vec2(0.4,0.6))*3.6);
    vec3 disk=mix(vec3(0.24,0.039,0.003),vec3(4.7,1.63,0.035),(0.07+0.93*smoothstep(0.025,0.13,r))*(0.14+0.54*pollen+0.49*cap));
    disk+=vec3(2.9,1.32,0.24)*cap*cap*(0.2+0.8*pollen);
    return mix(c,disk,1.0-smoothstep(0.215-w,0.215+w,r+0.026*pollen));
}
vec3 bead(vec3 bg,vec2 p,float x,float R){
    vec2 s=pointAt(x);
    float weight=smoothstep(0.0,0.4,R);
    float lean=0.115*sin(phase-1.05)*weight;
    vec2 q=(p-s)/R;
    if(R<0.015){
        q.y+=0.23;
        float soft=px/R;
        vec3 glint=vec3(0.007,0.025,0.018)+amber*7.0*bell((q-vec2(-0.34,0.46))/(0.29+0.22*soft));
        return mix(bg,glint,1.0-smoothstep(1.0-0.62*soft,1.0+0.62*soft,length(q)));
    }
    if(abs(q.x)>1.5||abs(q.y)>2.35)return bg;
    q.y+=0.29+0.53*weight;
    q.x-=lean*(0.82-q.y);
    q.y/=1.0+0.075*weight;
    q.x*=1.0+weight*(0.29*q.y+0.14*q.y*q.y);
    float r=length(q),w=px/R;
    if(r>1.0+w)return bg;
    float z=sqrt(max(0.0,1.0-r*r));
    vec3 n=normalize(vec3(q.x*(1.0+weight*0.29*q.y),q.y+weight*0.2*q.x*q.x,z));
    vec2 ray=-q*(1.51/(z+0.32))+vec2(0.78*(x-0.43)-lean,0.12*s.y-0.14);
    vec3 water=grove(ray);
    if(R>0.053) water=cosmos(ray,w);
    vec2 refl=2.0*n.xy*n.z;
    float fres=0.022+0.97*pow(1.0-z,4.0);
    water*=1.0-0.94*smoothstep(0.59,0.91,r);
    water=mix(water,grove(refl*1.8)*2.1,fres);
    water+=amber*(19.0*bell((refl-vec2(-0.68,0.68))*18.0)+0.85*bell((refl-vec2(-0.67,0.7))*5.0));
    water+=vec3(0.64,0.94,1.0)*exp(-sq((r-0.96)/0.017))*smoothstep(0.33,0.96,-q.y+q.x*0.46)*2.9;
    water+=amber*exp(-sq((r-0.986)/0.011))*smoothstep(-0.28,0.87,q.y-q.x)*3.0;
    // The wet strand is seen through the near face, bowed by refraction.
    float thread=(pointAt(p.x).y-p.y)/R-0.198*weight*z*z;
    float contact=exp(-sq(thread/(0.006+w*0.62)));
    water=mix(water,vec3(0.002,0.007,0.012),0.83*contact);
    water+=vec3(1.0,0.82,0.55)*exp(-sq((thread+0.012)/(0.004+w*0.5)))*(0.14+2.3*sq(q.x)+2.0*pow(r,12.0));
    water+=amber*bell((q-vec2(-0.40,0.48))*42.0)*18.0;
    water+=vec3(0.54,0.81,1.0)*bell((q-vec2(0.70,-0.47))*vec2(33.0,17.0))*1.9;
    return mix(bg,water,1.0-smoothstep(1.0-0.65*w,1.0+0.65*w,r));
}
vec3 scene(vec2 p){
    vec3 c=garden(p);
    // The same unsigned field determines silk coverage, dark underside and sunlit filament.
    float d=sdQuadraticBezier(p,A,B,C);
    if(DEBUG_MODE==1)return vec3(exp(-18.0*d));
    float side=sign(p.y-pointAt(p.x).y);
    c*=1.0-0.85*exp(-sq((side*d+0.002)/0.003));
    c+=amber*0.14*exp(-sq(d/0.018))*sq(sin(5.3*p.x+0.4*sin(phase)));
    c+=vec3(1.0,0.88,0.65)*(0.46+3.7*sq(sin(p.x*4.1+0.35*sin(phase))))*exp(-sq((side*d-0.001)/max(px*0.61,0.0013)));
    for(int i=0;i<83;i++){
        float k=float(i);
        float x=-1.75+0.042*k+0.01*hash12(vec2(k,2.0));
        float R=0.002+0.011*pow(hash12(vec2(k,7.0)),3.0);
        if(abs(x+1.12)<0.05||abs(x+0.80)<0.061||abs(x+0.243)<0.046||abs(x-0.925)<0.067||abs(x-1.55)<0.05)continue;
        if(abs(x-0.43)<0.39||abs(x+0.52)<0.19||abs(x+1.31)<0.10||abs(x-1.26)<0.135)continue;
        c=bead(c,p,x,R);
    }
    c=bead(c,p,-1.12,0.030);
    c=bead(c,p,-0.80,0.042);
    c=bead(c,p,-0.243,0.024);
    c=bead(c,p,0.925,0.046);
    c=bead(c,p,1.55,0.026);
    c=bead(c,p,-1.31,0.074);
    c=bead(c,p,-0.52,0.152);
    c=bead(c,p,1.26,0.104);
    c=bead(c,p,0.43,0.385);
    return c*exp(-0.36*dot(p,p));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    px=2.0/iResolution.y;
    phase=6.2831853*fract(iTime/3.0);
    A=vec2(-2.0,1.08); C=vec2(2.0,0.44);
    B=vec2(0.0,0.76-8.0*bend+2.0*breath*sin(phase));
    vec3 c=vec3(0.0);
    for(int i=0;i<4;i++){
        vec2 jitter=vec2(0.25)*vec2(i%2,i/2)*2.0-0.25;
        vec2 p=(2.0*(fragCoord+jitter)-iResolution.xy)/iResolution.y;
        c+=0.25*tonemapAgXPunchy(scene(p));
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
