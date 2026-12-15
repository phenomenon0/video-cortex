#version 300 es
// vec3 mixOklab(vec3 a, vec3 b, float t) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/color/fn-235-mixOklab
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

// ---- shader-skills library: color ----
// Exact sRGB decode (EOTF): encoded [0,1] -> linear.
vec3 srgbToLinear(vec3 c) {
    c = max(c, 0.0);
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}
// Linear sRGB -> Oklab (L in [0,1], a/b around [-0.4, 0.4]). Matrices from Bjorn Ottosson (public domain / MIT).
vec3 linearSrgbToOklab(vec3 c) {
    vec3 lms = c * mat3(0.4122214708, 0.5363325363, 0.0514459929,
                        0.2119034982, 0.6806995451, 0.1073969566,
                        0.0883024619, 0.2817188376, 0.6299787005);
    lms = sign(lms) * pow(abs(lms), vec3(1.0 / 3.0));
    return lms * mat3(0.2104542553, 0.7936177850, -0.0040720468,
                      1.9779984951, -2.4285922050, 0.4505937099,
                      0.0259040371, 0.7827717662, -0.8086757660);
}
// Oklab -> linear sRGB. The result can fall outside [0,1] for saturated colors, so clamp after tonemapping.
vec3 oklabToLinearSrgb(vec3 lab) {
    vec3 lms = lab * mat3(1.0, 0.3963377774, 0.2158037573,
                          1.0, -0.1055613458, -0.0638541728,
                          1.0, -0.0894841775, -1.2914855480);
    lms = lms * lms * lms;
    return lms * mat3(4.0767416621, -3.3077115913, 0.2309699292,
                      -1.2684380046, 2.6097574011, -0.3413193965,
                      -0.0041960863, -0.7034186147, 1.7076147010);
}
// Mix two linear colors in Oklab. Avoids the muddy mid-tones of RGB lerps and the hue detours of HSV.
vec3 mixOklab(vec3 a, vec3 b, float t) {
    return oklabToLinearSrgb(mix(linearSrgbToOklab(a), linearSrgbToOklab(b), t));
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Magnetic Sound | projected light sheets above a glacial inlet
// @render time=1.2
const vec3 LOW = vec3(0.08,0.99,0.63);
const vec3 HIGH = vec3(0.68,0.22,0.99);
const float WATER = -0.31;

float rough(vec2 p) {
    float v=0.0, w=0.5;
    for(int i=0;i<6;i++){
        v+=w*(valueNoise(p)-0.5);
        p=mat2(1.6,1.2,-1.2,1.6)*p+3.1;
        w*=0.53;
    }
    return v;
}

vec3 lights(vec2 p,float phase){
    vec3 sum=vec3(0);
    // Integrate through neighbouring sections of each folded curtain.
    for(int j=0;j<2;j++){
        float layer=float(j);
        for(int i=0;i<96;i++){
            float u=(float(i)+0.5)/96.0-0.5;
            float x=(p.x+0.22*p.y)/(1.0-0.18*p.y)+u*0.56;
            float k=2.15*x+layer*4.2+0.7+0.34*sin(phase+x*2.0);
            float f=k+0.73*sin(k)+0.22*sin(3.0*k+phase);
            float bend=0.19*sin(f)+0.071*cos(2.73*f)+0.018*sin(5.8*k+phase);
            float d=u*0.56+bend;
            float h=p.y-0.60-0.32*layer+0.12*x-0.21*cos(f)-0.077*sin(2.73*f)-0.024*cos(5.8*k+phase);
            float ray=0.22+valueNoise(vec2(x*44.0+1.8*sin(phase+k),layer))*0.68+
                      0.28*valueNoise(vec2(x*125.0+3.0*cos(phase+k),layer));
            float density=exp(-d*d*5400.0)*smoothstep(-0.016,0.028,h)*exp(-max(h,0.0)*4.0);
            sum+=mixOklab(srgbToLinear(LOW),srgbToLinear(HIGH),smoothstep(0.01,0.47,h))
                *(density*ray+0.045*exp(-d*d*170.0-abs(h)*6.0))*(0.36+0.27*sin(1.43*f-phase))*(1.0-0.6*layer);
        }
    }
    return sum;
}
// Orthographic cross-section. A winding valley separates two steep walls.
float relief(vec2 a){
    vec2 p=a*vec2(2.7,3.8);
    float h=0.0, amp=0.154;
    for(int i=0;i<7;i++){
        float n=valueNoise(p);
        h+=amp*(0.44-abs(2.0*n-1.0));
        p=mat2(1.71,1.07,-1.07,1.71)*p+5.27;
        amp*=0.51;
    }
    float wall=smoothstep(0.0,1.7,abs(a.x-0.38+0.28*sin(4.0*a.y)));
    return h+0.38*wall+0.19*a.y-0.28-0.55*(1.0-smoothstep(0.0,0.50,a.y))
        +0.28*max(0.0,1.0-length((a-vec2(-0.96,1.26))*vec2(1.6,2.4)));
}
vec3 mountains(vec2 p,vec3 sky){
    if(p.y>0.89)return sky;
    float z=0.0, last=0.0;
    for(int i=0;i<144;i++){
        float d=p.y-relief(vec2(p.x,z));
        if(d<0.0){
            // Refine within the actual last step, including long strides.
            for(int j=0;j<5;j++){
                float mid=0.5*(z+last);
                if(relief(vec2(p.x,mid))>p.y) z=mid;
                else last=mid;
            }
            vec2 q=vec2(p.x,z);
            vec2 e=vec2(0.004,0);
            vec3 n=normalize(vec3(relief(q-e.xy)-relief(q+e.xy),2.0*e.x,relief(q-e.yx)-relief(q+e.yx)));
            vec3 l=normalize(vec3(0.86,0.53,-0.35));
            float visibility=1.0;
            for(int j=1;j<=9;j++){
                float r=0.008*float(j*j);
                visibility=min(visibility,smoothstep(-0.16,0.13,l.y+(p.y-relief(q+r*l.xz))/r));
            }
            float snow=smoothstep(0.12,0.38,n.y+0.87*p.y-0.37+0.24*rough(q*78.0));
            snow*=smoothstep(0.07,0.31,p.y);
            vec3 stone=mix(vec3(0.041,0.054,0.079),vec3(0.67,0.84,0.96),snow);
            vec3 light=vec3(0.026,0.061,0.11)*(0.35+0.65*n.y)+
                vec3(0.28,0.56,0.54)*visibility*max(0.0,dot(n,l));
            float mist=exp(-9.0*p.y)*(0.78+rough(p*vec2(4,33)));
            return mix(stone*light,vec3(0.065,0.112,0.18),smoothstep(0.45,2.27,z)*(0.58+0.36*mist));
        }
        last=z;
        z+=clamp(d*0.22,0.008,0.065);
        if(z>1.85)break;
    }
    return sky;
}

vec3 landscape(vec2 p,float phase,float px){
    vec3 c=mixOklab(vec3(0.38,0.22,0.25),vec3(0.004,0.005,0.026),smoothstep(0.06,0.71,p.y));
    vec2 q=p*32.0;
    vec3 star=hash32(floor(q));
    float dist=length(fract(q)-0.1-0.8*star.xy)/32.0;
    c+=0.69*pow(star.z,14.0)*exp(-dist*dist/(px*px*0.32))*min(1.0,0.0037/px);
    c+=lights(p,phase);
    c=mountains(p,c);
    // Low conifers behind the fishing huts. Centre each crown in its own strip.
    float island=1.0-smoothstep(0.25,0.73,abs(p.x+0.64));
    float bank=(0.049+0.083*rough(vec2(4.0*p.x,3.3)))*island;
    float tree=p.x*62.0;
    float crown=(1.0-abs(2.0*fract(tree)-1.0))*(0.01+0.036*hash11(tree));
    c=mix(c,vec3(0.001,0.003,0.006),smoothstep(0.0,px,bank+crown*island-p.y));
    if(p.y<0.21 && island>0.0){
        for(int i=-1;i<=1;i++){
            float cell=floor(p.x*12.0)+float(i);
            vec3 r=hash32(vec2(cell,17));
            if(cell==-9.0 || cell==-5.0 || r.z<0.19 || abs(cell+8.0)>5.5)continue;
            vec2 hut=p-vec2((cell+0.38+0.22*r.x)/12.0,0.006+0.007*r.y);
            float w=0.014+0.013*r.y;
            float eave=0.014+0.017*r.x;
            float pitch=cell==-7.0 || cell==-12.0 ? 0.13 : 0.55+0.48*r.y;
            float roof=eave+pitch*(w-abs(hut.x));
            if(r.y>0.35){
                float stack=min(0.003-abs(hut.x+0.58*w),min(hut.y-eave,eave+0.022-hut.y));
                c=mix(c,vec3(0.012,0.008,0.008),smoothstep(-px,px,stack));
            }
            float mask=min(w-abs(hut.x),min(roof-hut.y,hut.y));
            vec3 facade=mix(vec3(0.086,0.025,0.009),vec3(0.008,0.006,0.007),smoothstep(0.0,eave,hut.y));
            c=mix(c,facade,smoothstep(-px,px,mask));
            c=mix(c,vec3(0.13,0.21,0.28),smoothstep(-px,px,min(w+0.005-abs(hut.x),0.0024-abs(hut.y-roof))));
            vec2 win=vec2((r.x<0.32?hut.x:abs(hut.x))-0.45*w,hut.y-eave*0.45);
            float core=max(abs(win.x)-0.0035,abs(win.y)-0.005);
            c+=vec3(1,0.37,0.083)*r.z*(3.6*(1.0-smoothstep(-px,px,core))+0.20*exp(-length(win)*69.0));
        }
    }
    return c;
}
vec3 exposureSample(vec2 fragCoord){
    vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    float phase=6.2831853*fract(iTime/3.0);
    vec2 p=uv-vec2(0,WATER);
    float z=max(0.0,-p.y);
    vec2 wind=vec2(cos(phase),sin(phase));
    p.y=abs(p.y);
    vec2 w=vec2(p.x*7.0,z*83.0);
    if(z>0.0){
        float wave=rough(w+wind)+0.4*rough(2.3*w-wind);
        p.x+=min(z*1.4,0.02+0.04*z)*wave;
        p.y+=min(z*4.5,0.065+z*0.31)*0.49*wave;
    }
    vec3 col=landscape(p,phase,2.0/iResolution.y);
    if(z>0.0) col*=vec3(0.47,0.57,0.68)*exp(-0.8*z);
    return col/(1.0+col);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 col=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(-0.375,0.125);
        if(i==1)offset=vec2(0.125,0.375);
        if(i==2)offset=vec2(0.375,-0.125);
        if(i==3)offset=vec2(-0.125,-0.375);
        col+=0.25*exposureSample(fragCoord+offset);
    }
    fragColor=vec4(linearToSrgb(col)+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
