#version 300 es
// float gradientNoise(vec2 p) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-036-gradientNoise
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
// Courtship | a peacock train in a passing draught
// @render time=0.35
#define DEBUG_MODE 0 // 5 wind field

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;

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
// Unit gradient for a 2D lattice point.
vec2 latticeGradient(vec2 cell) {
    float a = TAU * hash12(cell);
    return vec2(cos(a), sin(a));
}
// 2D gradient (Perlin-style) noise with analytic derivatives. Returns vec3(value, d/dx, d/dy). Gradient noise has less grid-aligned blockiness than value noise. Prefer it for fBm.
vec3 gradientNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec2 ga = latticeGradient(i);
    vec2 gb = latticeGradient(i + vec2(1.0, 0.0));
    vec2 gc = latticeGradient(i + vec2(0.0, 1.0));
    vec2 gd = latticeGradient(i + vec2(1.0, 1.0));
    float va = dot(ga, f);
    float vb = dot(gb, f - vec2(1.0, 0.0));
    float vc = dot(gc, f - vec2(0.0, 1.0));
    float vd = dot(gd, f - vec2(1.0, 1.0));
    float k = va - vb - vc + vd;
    float value = va + u.x * (vb - va) + u.y * (vc - va) + u.x * u.y * k;
    vec2 deriv = ga + u.x * (gb - ga) + u.y * (gc - ga) + u.x * u.y * (ga - gb - gc + gd)
               + du * (vec2(vb - va, vc - va) + u.yx * k);
    return vec3(value, deriv);
}
// 2D gradient noise.
float gradientNoise(vec2 p) { return gradientNoiseD(p).x; }
// Dot product of a hashed 3D gradient with the offset to its lattice corner.
float latticeGradDot(vec3 cell, vec3 corner, vec3 f) {
    vec3 g = hash33(cell + corner) * 2.0 - 1.0;
    return dot(g, f - corner);
}
// 3D gradient noise.
float gradientNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f);
    return mix(mix(mix(latticeGradDot(i, vec3(0, 0, 0), f), latticeGradDot(i, vec3(1, 0, 0), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 0), f), latticeGradDot(i, vec3(1, 1, 0), f), u.x), u.y),
               mix(mix(latticeGradDot(i, vec3(0, 0, 1), f), latticeGradDot(i, vec3(1, 0, 1), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 1), f), latticeGradDot(i, vec3(1, 1, 1), f), u.x), u.y), u.z);
}
// 3D gradient noise with analytic derivatives. Returns vec4(value, d/dx, d/dy, d/dz); value equals gradientNoise(p). The trilinear blend is expanded as a polynomial in the fade weights, so the gradient is the same blend of the corner gradients plus the chain-rule term of the fade.
vec4 gradientNoiseD(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec3 g000 = hash33(i) * 2.0 - 1.0;
    vec3 g100 = hash33(i + vec3(1, 0, 0)) * 2.0 - 1.0;
    vec3 g010 = hash33(i + vec3(0, 1, 0)) * 2.0 - 1.0;
    vec3 g110 = hash33(i + vec3(1, 1, 0)) * 2.0 - 1.0;
    vec3 g001 = hash33(i + vec3(0, 0, 1)) * 2.0 - 1.0;
    vec3 g101 = hash33(i + vec3(1, 0, 1)) * 2.0 - 1.0;
    vec3 g011 = hash33(i + vec3(0, 1, 1)) * 2.0 - 1.0;
    vec3 g111 = hash33(i + vec3(1, 1, 1)) * 2.0 - 1.0;
    float v000 = dot(g000, f);
    float v100 = dot(g100, f - vec3(1, 0, 0));
    float v010 = dot(g010, f - vec3(0, 1, 0));
    float v110 = dot(g110, f - vec3(1, 1, 0));
    float v001 = dot(g001, f - vec3(0, 0, 1));
    float v101 = dot(g101, f - vec3(1, 0, 1));
    float v011 = dot(g011, f - vec3(0, 1, 1));
    float v111 = dot(g111, f - vec3(1, 1, 1));
    // value = v000 + kx u.x + ky u.y + kz u.z + kxy u.x u.y + kyz u.y u.z + kzx u.z u.x + kxyz u.x u.y u.z
    float kx = v100 - v000, ky = v010 - v000, kz = v001 - v000;
    float kxy = v000 - v100 - v010 + v110;
    float kyz = v000 - v010 - v001 + v011;
    float kzx = v000 - v100 - v001 + v101;
    float kxyz = -v000 + v100 + v010 - v110 + v001 - v101 - v011 + v111;
    float value = v000 + kx * u.x + ky * u.y + kz * u.z
                + kxy * u.x * u.y + kyz * u.y * u.z + kzx * u.z * u.x + kxyz * u.x * u.y * u.z;
    vec3 grad = g000 + (g100 - g000) * u.x + (g010 - g000) * u.y + (g001 - g000) * u.z
              + (g000 - g100 - g010 + g110) * u.x * u.y
              + (g000 - g010 - g001 + g011) * u.y * u.z
              + (g000 - g100 - g001 + g101) * u.z * u.x
              + (-g000 + g100 + g010 - g110 + g001 - g101 - g011 + g111) * u.x * u.y * u.z
              + du * vec3(kx + kxy * u.y + kzx * u.z + kxyz * u.y * u.z,
                          ky + kxy * u.x + kyz * u.z + kxyz * u.x * u.z,
                          kz + kyz * u.y + kzx * u.x + kxyz * u.x * u.y);
    return vec4(value, grad);
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const float BREEZE=.072;
const float PITCH=.019;
const float EXPOSURE=1.25;
float bell(float x){return exp(-x*x);}
float field(vec2 p,float a){
    return gradientNoise(p*1.18+.61*vec2(cos(a),sin(a)))+
        .32*gradientNoise(3.3*p+.42*vec2(cos(2.*a),-sin(2.*a)));
}
// Far vanes, softened to suggest a soft circle of confusion.
vec3 coverts(vec2 p,float a){
    float fog=gradientNoise(p*1.8)+.35*gradientNoise(4.7*p);
    vec3 c=vec3(.001,.005,.006);
    for(int i=0;i<3;i++){
        float k=float(i);
        float t=p.y+.22*p.x*p.x-(.05+.43*k)*p.x+.018*sin(a+k)+fog*.065;
        float h=gradientNoise(vec2(t*(11.+3.*k),k*15.+p.x*.64));
        float v=bell((p.y+.52*p.x+.75-k*.81)*2.1);
        c+=mix(vec3(.012,.062,.055),vec3(.18,.102,.019),smoothstep(.12,.48,fog))*
            v*exp(2.4*h)*(.36+.54*fog);
    }
    // Sunlight caught by distant, out-of-focus barbs.
    for(int i=0;i<15;i++){
        vec2 rnd=hash22(vec2(float(i),47.));
        vec2 pos=vec2(-1.08,.58)+vec2(1.3,.75)*(rnd-.5);
        float d=length(p-pos-.023*vec2(cos(a+rnd.x),sin(a)));
        c+=vec3(1.,.72,.33)*(.006+.075*rnd.y*rnd.y)*
            (1.-smoothstep(.01+.072*rnd.x,.085+.072*rnd.x,d));
    }
    return c;
}
float edge(float r,float c){return smoothstep(c-.016,c+.016,r);}
vec3 vane(vec2 uv,float a){
    vec2 p=mat2(.69,.724,-.724,.69)*(uv-vec2(.172,-.045))*1.092;
    float w=field(p,a);
#if DEBUG_MODE == 5
    return vec3(.35+w*.5);
#endif
    p.x+=.058*p.y*p.y+BREEZE*(sin(a-.9*p.y)*(.85+.28*p.y)+w*smoothstep(.0,.68,abs(p.x)));
    p.y+=.024*cos(a)*p.x;
    float x=abs(p.x), side=sign(p.x);
    float crown=smoothstep(-.4,.95,p.y);
    float s=sqrt(x*x+.078*crown*crown);
    s-=.24*crown;
    float root=p.y-.43*s-.59*x*x;
    root+=.039*gradientNoise(vec2(p.x*2.,root*3.2))+.023*x*field(p+1.3,a-.72);
    root+=.012*gradientNoise(vec2(p.x*4.,root*12.))*x;
    float row=root/PITCH;
    float id=floor(row);
    if(id>=-10.) side=1.; // continuous across the crown
    vec2 seed=hash22(vec2(id,side));
    float z=fract(row)-.5;
    float jitter=gradientNoise(vec2(x*9.,id+side*.3));
    z+=.11*jitter;
    float shape=length(vec2(p.x*1.14,p.y-.09*x*x));
    float r=shape+.035*gradientNoise(p*4.)+.063*(seed.x-.5)+.034*jitter;
    float core=length(vec2( .87*p.x,1.24*(p.y+.06-.124*bell(9.*x))))+.023*(seed.y-.5)+.015*jitter;
    // Separation into free barbs beyond the interlocked eye.
    float freeEnd=smoothstep(.765,1.015,r+.21*(seed.y-.5));
    float breadth=mix(.51,.075+.115*seed.y,freeEnd);
    float alpha=(1.-smoothstep(breadth-.047,breadth+.047,abs(z)))*
        (1.-smoothstep(.891,1.048,shape+.123*(seed.x-.5)-max(0.,-p.y-.43)*1.63));
    float tilt=.57*p.x+.24*p.y+.18*w+.125*sin(a-.7*p.y)+.13*(seed.y-.5)+.09*jitter;
    float flash=bell((tilt+.08)*4.8);
    // Structural color transition at grazing incidence.
    vec3 ink=vec3(.003,.001,.011)+vec3(.009,.004,.05)*flash;
    vec3 cobalt=mix(vec3(.012,.012,.59),vec3(.004,.25,.94),smoothstep(-.33,.28,tilt+.21*jitter));
    vec3 c=mix(ink,cobalt,edge(core,.31));
    c=mix(c,vec3(.002,.69,.72),edge(r+.08*tilt,.417));
    c=mix(c,vec3(.012,.064,.057),edge(r,.511));
    c=mix(c,mix(vec3(.47,.105,.027),vec3(.86,.48,.09),smoothstep(.51,.74,r+.11*tilt)),edge(r,.54));
    c=mix(c,vec3(.035,.39,.092),edge(r,.717));
    c=mix(c,mix(vec3(.006,.17,.127),vec3(.29,.24,.049),seed.x*seed.x),edge(r,.83));
    // Paired rows of barbules slope distally on either side of each ramus.
    float along=(x+.34*x*x)*97.+seed.x*15.-abs(z)*1.36+.25*jitter;
    float ribs=.5+.5*cos(TAU*along)*smoothstep(170.,540.,iResolution.y);
    float ridge=bell((z+.06)*10.);
    float height=sqrt(max(0.,1.-z*z*3.95));
    float shimmer=gradientNoise(vec2(along*.55,id*4.+z*2.));
    float light=.20+3.35*flash+.89*bell((tilt-.42)*6.);
    c*=light*(.42+1.08*seed.y)*(.18+.94*height)*(.52+.55*ribs+1.05*shimmer);
    c*=1.-.83*ridge;
    c+=vec3(.73,.95,1.)*bell((z+.135)*27.)*(.01+.19*flash)*(.44+.56*seed.x);
    c+=vec3(.44,.8,.93)*bell(18.*(tilt+.18*z+.18*shimmer))*.29*ribs*smoothstep(.24,.36,core);
    vec3 bg=coverts(uv,a)*(.09+.6*smoothstep(.75,1.6,shape));
    c=mix(bg,c,alpha);
    // Quill contact shadow and longitudinal satin highlight.
    float radius=max(.0001,(-p.y-.16)*.024);
    float u=p.x/radius;
    float stem=1.-smoothstep(-.28,-.18,p.y);
    c*=1.-.82*stem*bell((u-.68)*.78);
    vec3 bone=mix(vec3(.065,.023,.008),vec3(.78,.49,.18),bell((u+.32)*1.5));
    bone+=vec3(.72,.59,.37)*bell((u+.46)*6.);
    bone*=.67+.38*gradientNoise(vec2(u*5.,p.y*9.));
    return mix(c,bone,stem*(1.-smoothstep(radius-.001,radius+.001,x)));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float a=TAU*fract(iTime/3.);
    vec3 c=vec3(0.);
    for(int i=0;i<16;i++){
        vec2 uv=(2.*(fragCoord+(vec2(i%4,i/4)-1.5)/4.)-iResolution.xy)/iResolution.y;
        vec3 l=max(vec3(0.),vane(uv,a))*EXPOSURE*exp(-.36*dot(uv,uv));
        c+=l/(1.+l)/16.;
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
