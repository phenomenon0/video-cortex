#version 300 es
// vec3 leafBeerTransmittance(vec3 baseTrans, vec3 absorbRate, float thicknessMask) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/transfer/fn-202-leafBeerTransmittance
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

// ---- shader-skills library: transfer ----
// Beer-Lambert thin-leaf chlorophyll transmittance attenuated by a normalized vein/thickness mask in [0,1].
vec3 leafBeerTransmittance(vec3 baseTrans, vec3 absorbRate, float thicknessMask) {
    float m = max(thicknessMask, 0.0);
    return max(baseTrans, vec3(0.0)) * exp(-m * max(absorbRate, vec3(0.0)));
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
// Last gold | a ginkgo after rain
// @render time=0.28
const float cycleG=6.2831853;
const float breezeG=0.043;
const float exposureG=1.25;
const vec3 absorptionG=vec3(2.45,3.5,4.2);
float sqG(float x){return x*x;}
float glowG(float x){return exp(-x*x);}
float mottling(vec2 p){
    return 0.52*valueNoise(p)+0.28*valueNoise(2.21*p+16.7)+0.14*valueNoise(4.8*p)+0.06*valueNoise(9.1*p);
}
// Sun breaking through a second, defocused canopy.
vec3 grove(vec2 p,float t){
    vec2 b=p+vec2(0.035*sin(t),0.025*cos(t));
    float depth=mottling(b*vec2(1.4,2.7)+8.0);
    float trunk=0.18+0.82*smoothstep(0.03,0.36,abs(b.x-1.12+0.18*b.y));
    float sky=smoothstep(-0.54,1.18,b.y+depth-0.5);
    vec3 c=mix(vec3(0.002,0.007,0.009),vec3(0.05,0.21,0.204),depth*depth*sky)*trunk;
    c+=vec3(0.14,0.47,0.49)*pow(depth,4.0)*sky*trunk;
    for(int i=0;i<84;i++){
        vec2 seed=hash22(vec2(float(i),14.0));
        vec2 center=(seed-0.5)*vec2(4.0,2.55);
        vec2 q=b-center-0.024*sin(t+seed*9.0);
        vec2 h=hash22(seed*215.0);
        float r=length(q)/(0.04+0.21*h.x);
        float disc=1.0-smoothstep(0.87-h.y*0.24,1.12+h.y*0.24,r);
        float a=sqG(h.y)*sky*trunk*(0.15+1.6*sqG(depth));
        c+=mix(vec3(0.026,0.13,0.116),vec3(0.74,0.83,0.69),sqG(seed.y))*a*disc;
    }
    c+=vec3(0.035,0.065,0.032)*sqG(mottling(b*2.4+4.0))*glowG((p.y+0.78)*3.6);
    return c+vec3(0.11,0.24,0.21)*glowG(length(b-vec2(-1.1,0.84))*1.7);
}
// Recursive dichotomy. The two daughters leave a parent at the
// same point. Their fork radii vary independently between bundles.
vec2 veinsG(float u,float r,float px){
    float s=u*6.7+4.1;
    float w=1.0/6.7;
    float amp=0.7+0.55*hash12(vec2(floor(s),13.0));
    for(int i=0;i<3;i++){
        float k=float(i);
        vec2 h=hash22(vec2(floor(s),k+9.0));
        float start=0.23+0.35*k+0.14*h.x;
        float split=smoothstep(start,start+0.21,r);
        float side=step(0.5,fract(s));
        float axis=0.5+(side-0.5)*0.5*split;
        float dist=(fract(s)-axis)*w*r;
        float rad=(0.0056-0.00089*(k+split))*(1.0-0.24*r);
        float blur=sqrt(rad*rad+0.42*px*px);
        float line=glowG(dist/blur)*rad/blur;
        float lip=glowG((dist-rad*1.5)/blur)*rad/blur;
        if(split<1.0 || i==2){
            float fade=smoothstep(1.4*px,4.8*px,w*r*(1.0-0.5*split));
            return vec2(line,lip)*fade*amp;
        }
        w*=0.5;
        s*=2.0;
    }
    return vec2(0.0);
}
float notchG(float u,float width,float len){
    return len*exp(-abs(u)/width);
}
// Positions live in the unfolded blade, so contact lines follow its flex.
void beadG(inout vec3 hit,vec2 m,vec2 center,float radius){
    vec2 v=(m-center)/radius;
    // Counter the radial stretch of the fan near the petiole.
    vec2 radial=normalize(center);
    v+=radial*dot(v,radial)*0.27;
    v.x*=1.01+0.055*v.y;
    v.y+=0.06*v.x*v.x;
    if(dot(v,v)<dot(hit.xy,hit.xy))hit=vec3(v,radius);
}
vec3 study(vec2 p,float t,float px){
    vec3 bg=grove(p,t);
    float angle=0.19+breezeG*sin(t)*smoothstep(-0.58,0.06,p.y+0.64);
    vec2 q=mat2(cos(angle),sin(angle),-sin(angle),cos(angle))*(p+vec2(0.18,0.64));
    q.y/=0.89;
    float r=length(q);
    float a=atan(q.x,q.y+0.000001);
    float u=a*(1.0+0.32*(1.45-r))+0.034*sin(4.0*a+2.0*r)+0.018*sin(7.0*a+3.0*r+t);
    float fluting=13.0*u+1.8*r+1.4*sin(4.5*u+1.7*r)+0.37*sin(t+3.0*u);
    float z=0.094*sin(fluting)+0.023*sin(2.43*fluting+u)+0.125*sin(5.1*u+r);
    z*=r*r*0.47;
    r+=0.48*z;
    u+=0.095*z+0.012*sin(9.0*r+4.0*u)+0.006*(valueNoise(q*9.0)-0.5);
    float rim=1.48+0.038*sin(21.0*u+sin(u*6.0))+0.058*sin(6.4*u)
             +0.047*(mottling(vec2(u*43.0,7.0))-0.5)-0.21*pow(min(abs(u)*0.73,1.0),5.0)
             -notchG(u+0.065,0.056,0.48)-notchG(u-0.52,0.023,0.19)
             -notchG(u+0.71,0.017,0.13)-notchG(u-0.91,0.012,0.08);
    float sideDist=(1.41-abs(u))*r;
    float edge=min(rim-r,sideDist)-0.04*sqG(max(0.0,1.0-abs(rim-r-sideDist)/0.16));
    float sx=q.x-0.61*q.y+0.4*q.y*q.y;
    float stem=0.029+0.018*smoothstep(-0.18,0.06,q.y)-abs(sx);
    float d=max(edge,min(stem,0.09-q.y));
    vec2 slope=vec2(dFdx(z),dFdy(z))/px;
    if(d < -px)return bg;
    vec3 n=normalize(vec3(-slope,1.0));
    vec2 m=r*vec2(sin(u),cos(u));
    vec3 hit=vec3(5.0,5.0,0.01);
    beadG(hit,m,vec2(-0.595,0.865),0.087);
    beadG(hit,m,vec2(-0.47,0.806),0.032);
    beadG(hit,m,vec2(-0.535,0.97),0.014);
    beadG(hit,m,vec2(-0.62,0.717),0.019);
    beadG(hit,m,vec2(0.653,0.551),0.044);
    beadG(hit,m,vec2(0.725,0.503),0.017);
    beadG(hit,m,vec2(0.312,1.18),0.024);
    beadG(hit,m,vec2(-0.98,0.61),0.021);
    float radius=length(hit.xy);
    float h=sqrt(max(0.0,1.0-radius*radius));
    float wet=1.0-smoothstep(1.0-0.48*px/hit.z,1.0+0.48*px/hit.z,radius);
    // Approximate lateral shift through the water cap.
    vec2 shift=-0.46*hit.xy*h*hit.z;
    m+=shift;
    r=length(m);
    u=atan(m.x,m.y+0.000001);
    vec2 vein=veinsG(u,r,px);
    float tissue=mottling(m*14.0);
    float cells=valueNoise(m*145.0);
    float grain=valueNoise(vec2(138.0*u,23.0*r));
    float fleck=smoothstep(0.76,0.92,mottling(m*53.0)+0.56*(tissue-0.5)+0.1*(cells-0.5));
    float dry=1.0-smoothstep(0.0,0.043,d+0.09*(tissue-0.56)+0.012*(cells-0.5));
    float thickness=0.19+0.49*vein.x-0.12*vein.y+0.13*(cells-0.5)+0.24*(grain-0.5)
                   +0.33*(tissue-0.5)+0.55*dry+0.45*fleck+0.4*glowG(r*2.4);
    vec3 pigment=mix(vec3(0.095,0.26,0.022),vec3(0.94,0.48,0.019),
                     smoothstep(0.32,1.28,r+0.68*(tissue-0.45)+0.1*sin(fluting)));
    pigment.g*=1.0-0.58*smoothstep(1.24,1.63,r+0.23*(grain-0.5));
    vec3 tau=leafBeerTransmittance(pigment,absorptionG,clamp(thickness,0.0,1.0));
    float beam=p.x+0.62*p.y+0.47*sin(t-0.5)+0.45*(mottling(p*2.0)-0.5);
    float sun=0.12+5.2*glowG(beam*1.83)+0.79*glowG((beam+1.3)*2.7);
    float ndl=max(dot(n,normalize(vec3(0.65,-0.55,0.84))),0.0);
    vec3 c=tau*sun*(0.14+1.24*ndl);
    c+=vec3(0.038,0.055,0.05)*(0.3+cells)*pow(max(dot(n,normalize(vec3(-0.55,0.61,1.0))),0.0),8.0);
    c+=vec3(1.0,0.63,0.16)*glowG(d*330.0)*sun*0.44;
    // Dark contact ring, sky reflection and transmitted light concentrated
    // opposite the canopy highlight.
    vec2 lightDir=normalize(vec2(-0.44+0.19*sin(t),0.84));
    float ring=glowG((radius-1.02)*6.0);
    c*=1.0-0.61*ring;
    if(wet>0.0){
        vec2 v=hit.xy;
        float F=0.02+0.98*pow(1.0-h,5.0);
        float glint=length(v-0.52*lightDir-0.1*n.xy);
        float focus=length(v+0.65*lightDir);
        vec3 water=c*(0.19+0.52*h+3.7*glowG(3.9*focus))*(1.0-F);
        water+=vec3(0.53,0.81,0.97)*(0.18+0.82*smoothstep(0.18,0.58,v.y))*(F+0.24*glowG((v.y-0.56)*6.0));
        water+=vec3(1.0,0.98,0.8)*(18.0*glowG(7.9*glint)+1.9*glowG(12.0*length(v-vec2(0.17,0.67))));
        c=mix(c,water,wet);
    }
    vec3 petiole=vec3(0.39,0.23,0.032)*(0.086+0.16*glowG((sx+0.022)*210.0)+glowG((sx+0.014)*68.0)+0.13*valueNoise(vec2(260.0*sx,13.0*q.y)));
    c=mix(petiole,c,smoothstep(-0.02,0.12,q.y));
    return mix(bg,c,smoothstep(-px,px,d));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 sum=vec3(0.0);
    for(int j=0;j<4;j++){
        vec2 offset=vec2(0.25,-0.25);
        if(j==1 || j==3)offset.x=-offset.x;
        if(j>=2)offset.y=-offset.y;
        vec2 p=(2.0*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        vec3 c=study(p,cycleG*fract(iTime/3.0),2.0/iResolution.y);
        sum+=tonemapAgXPunchy(c*exposureG*exp(-0.22*dot(p,p)));
    }
    fragColor=vec4(linearToSrgb(sum*0.25)+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
