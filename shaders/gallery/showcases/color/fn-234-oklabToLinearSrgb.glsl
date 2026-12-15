#version 300 es
// vec3 oklabToLinearSrgb(vec3 lab) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/color/fn-234-oklabToLinearSrgb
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

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// AFTER RAIN • structural colour in a peacock train
// @render time=0.25
const float SWING = 0.55;
const float CHROMA = 1.0;
const int AA = 6;
float bell(float x){return exp(-x*x);}
float fall(float a,float b,float x){return 1.0-smoothstep(a,b,x);}

// Out of focus train behind the focal plane.
vec3 bed(vec2 p,float t){
    vec3 c=vec3(0.003,0.009,0.012);
    for(int i=0;i<3;i++){
        float k=float(i);
        vec2 q=p+vec2(1.25-1.3*k,0.06*sin(t+1.6*k)-0.55+0.52*k);
        q=mat2(0.8,0.6,-0.6,0.8)*q;
        float s=q.y-0.84*length(q)-abs(q.x)*0.58;
        float v=valueNoise(vec2(11.0*s,4.0*q.y));
        float r=length(q*vec2(1.0,0.83));
        vec3 tint=mix(vec3(0.018,0.12,0.115),vec3(0.13,0.079,0.023),bell((r-0.61)*9.0));
        c=mix(c,tint*(0.23+0.38*v*v)*bell((q.x+0.24)*1.75),fall(0.6,1.25,r));
    }
    return c;
}
vec3 vane(vec2 p,float t,vec3 bg){
    float x=abs(p.x),y=p.y;
    float side=sign(p.x);
    float outer=smoothstep(0.58,1.05,length(vec2(x,y*0.79)));
    float v=y+0.35;
    // Signed square root of the parabolic streamline label, stable near the pole.
    float r=length(vec2(x,v));
    float k=v>0.0 ? x/sqrt(max(r+v,0.00001)) : sqrt(r-v);
    float u=side*(k+0.38*x+0.14*x*x);
    float s=39.0*u;
    s+=0.24*sin(19.0*u+7.2*y)+0.095*sin(35.0*u-15.0*y);
    s+=0.53*sin(s*0.33+0.9*y)+0.21*sin(s*0.69-2.6*y);
    s+=0.55*(valueNoise(7.0*p)-0.5)+outer*(0.46*sin(s*0.47+y*5.0+0.48*sin(t-3.0*y))+0.73*sin(8.0*y+u*7.0));
    float id=floor(s);
    vec2 seed=hash22(vec2(id,101.0));
    float f=fract(s)-0.5;
    float along=0.78*y+0.53*x;
    float broken=valueNoise(vec2(id,along*5.0));
    float taper=outer*(0.24+0.65*seed.x+0.37*broken);
    float width=max(0.105,0.55-taper*0.47);
    float rib=f/width;
    float ridge=bell(5.7*rib);
    float barb=along*117.0+seed.y*23.0-abs(f)*1.36;
    float tooth=valueNoise(vec2(id,barb));
    float twill=0.5+0.5*cos(barb*6.28318);
    float coverage=fall(width-0.05,width+0.03,abs(f)+0.031*(twill-0.5));
    float d=length(vec2(p.x*(1.0+0.13*y),y*0.88))+0.042*(seed.x-0.5)+0.018*(tooth-0.5)+0.022*sin(8.0*y+3.0*x);
    float heart=length(vec2(x*0.97,y+0.094))-0.278+0.166*bell(x*10.0)*smoothstep(0.0,0.213,-y)+0.035*(seed.x-0.5);
    vec3 lch=mix(vec3(0.145,0.062,4.94),vec3(0.51,0.169,4.54),smoothstep(-0.014,0.017,heart));
    lch=mix(lch,vec3(0.74,0.12,3.5),smoothstep(0.29,0.42,d));
    lch=mix(lch,vec3(0.44,0.079,2.7),smoothstep(0.412,0.475,d));
    lch=mix(lch,vec3(0.74,0.135,1.19),smoothstep(0.465,0.499,d));
    lch=mix(lch,vec3(0.48,0.105,0.74),smoothstep(0.51,0.604,d));
    lch=mix(lch,vec3(0.67,0.143,2.33),smoothstep(0.594,0.65,d));
    lch=mix(lch,vec3(0.43,0.079,3.1),smoothstep(0.65,0.79,d));
    lch=mix(lch,vec3(0.54,0.08,1.41),outer*seed.x);
    // Local roll rotates a,b without changing the band lightness.
    float roll=SWING*sin(t-0.72*y)+0.94*p.x+0.24*y+0.34*(seed.x-0.5)+0.16*(broken-0.5);
    float h=lch.z+0.84*roll+0.22*(tooth-0.5);
    vec3 pigment=oklabToLinearSrgb(vec3(lch.x,CHROMA*lch.y*vec2(cos(h),sin(h))));
    float glint=bell((roll+0.13*rib+0.19*(tooth-0.5))*4.1);
    float sheen=bell((roll-0.79)*6.0);
    float flux=(0.19+3.6*glint+0.95*sheen)*(0.35+seed.y)*(0.46+tooth)*(0.57+0.71*twill);
    float ao=0.28+0.72*fall(0.38,1.02,abs(rib+0.15));
    vec3 c=pigment*flux*ao;
    c=mix(c,pigment*(0.085+0.44*glint),ridge);
    c+=vec3(1.0,0.81,0.48)*bell((rib+0.12)*13.0)*(0.025+0.31*glint+0.26*sheen+outer*0.17)*(0.25+tooth)*mix(0.15,1.0,smoothstep(-0.055,0.04,heart));
    float end=1.02+0.32*(seed.y-0.5)+0.25*x;
    c=mix(bg,c,coverage*fall(end-0.17,end,y));
    // Quill and the occluded roots
    float w=max(0.0,(-y-0.323)*0.021);
    float z=p.x/(w+0.0003);
    float root=fall(-0.376,-0.339,y);
    c*=1.0-0.81*root*bell((z-0.91)*0.67);
    vec3 quill=vec3(0.54,0.24,0.062)*(0.17+0.64*bell(z*1.5)+0.8*bell((z+0.69)*8.0));
    quill+=vec3(0.98,0.76,0.48)*bell((z+0.36)*6.0);
    quill*=0.62+0.44*valueNoise(vec2(z*9.0,y*8.0));
    return mix(c,quill,root*fall(w-0.001,w+0.001,x));
}
// Spherical caps pinned to the vane. Local axes follow the feather.
// Each cap samples a compressed footprint, then adds the reflected sky.
vec3 rain(vec2 p,float t,vec3 bg,vec3 c,vec2 centre,float radius){
    vec2 q=(p-centre)/radius;
    q.x+=0.084*q.y*q.y;
    q.y*=1.08;
    float r2=dot(q,q);
    if(r2>3.4)return c;
    vec2 L=normalize(vec2(-0.96,-0.29+0.13*sin(t)));
    vec2 shadow=q+0.42*L;
    c*=1.0-0.82*fall(0.43,1.32,length(shadow));
    c*=1.0-0.67*bell((sqrt(r2)-1.0)*12.0);
    c+=vec3(0.8,0.86,0.69)*bell(length(q+L*1.05)*5.0);
    if(r2>=1.0)return c;
    float z=sqrt(1.0-r2);
    vec3 through=vane(centre+radius*(mix(0.59,0.92,r2*r2)*q-0.08*L*z),t,bg);
    float rim=pow(1.0-z,3.0);
    float window=dot(q,L);
    float stripe=dot(q,vec2(-L.y,L.x));
    float key=bell((window-0.52)*12.0)*bell(stripe*3.2);
    float pin=bell(length(q-0.46*L-vec2(0.0,0.17))*19.0);
    float internal=bell((window+0.68)*6.4)*bell(stripe*2.3);
    vec3 glass=through*(0.24+0.7*z+3.7*internal);
    glass+=vec3(0.84,0.92,1.0)*(0.09*internal+0.35*key+13.0*pin+0.83*rim*(0.6+0.4*window));
    glass+=vec3(1.0,0.92,0.74)*3.5*fall(0.045,0.08,abs(window-0.56))*fall(0.22,0.26,abs(stripe+0.015));
    return mix(c,glass,fall(0.978,1.0,r2));
}
vec3 exposureSample(vec2 uv,float t){
    float a=0.86+0.019*sin(t);
    vec2 p=mat2(cos(a),sin(a),-sin(a),cos(a))*(uv-vec2(0.21,0.027));
    p.x+=0.079*p.y*p.y+0.026*sin(t-1.7*p.y);
    vec3 bg=bed(uv,t);
    vec3 c=vane(p,t,bg);
    c=rain(p,t,bg,c,vec2(-0.41,-0.28),0.091);
    c=rain(p,t,bg,c,vec2(-0.49,-0.396),0.026);
    c=rain(p,t,bg,c,vec2(-0.38,-0.428),0.015);
    c=rain(p,t,bg,c,vec2(0.32,0.177),0.046);
    c=rain(p,t,bg,c,vec2(0.368,0.238),0.012);
    c=rain(p,t,bg,c,vec2(0.22,-0.57),0.024);
    return c*(1.15+1.28*bell((uv.x+0.76)*1.27))*exp(-0.27*dot(uv,uv));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 c=vec3(0.0);
    for(int i=0;i<AA;i++)for(int j=0;j<AA;j++){
        vec2 offset=(vec2(i,j)+(vec2(j,AA-1-i)+0.5)/float(AA))/float(AA)-0.5;
        vec2 p=(2.0*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        // A tilted focal plane. Spread the sample footprint in the loose fringe.
        float blur=smoothstep(0.67,1.56,length((p-vec2(0.21,0.03))*vec2(1.0,0.98)));
        float n=float(i*AA+j)+0.5;
        float theta=n*2.39996323;
        p+=vec2(cos(theta),sin(theta))*sqrt(n)/float(AA)*blur*0.017;
        vec3 rgb=exposureSample(p,6.2831853*fract(iTime/3.0));
        c+=clamp(rgb/(1.0+max(rgb,0.0)),0.0,1.0);
    }
    fragColor=vec4(linearToSrgb(c/float(AA*AA))+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
