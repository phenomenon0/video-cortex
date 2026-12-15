#version 300 es
// float sdDeathStar(vec3 p, float ra, float rb, float d) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-093-sdDeathStar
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

// ---- shader-skills library: sdf3d ----
// Sphere ra at the origin with sphere rb at (d, 0, 0) carved out, exact including the crease rim. A plain opSubtract of two spheres is only a bound.
float sdDeathStar(vec3 p, float ra, float rb, float d) {
    float a = (ra * ra - rb * rb + d * d) / (2.0 * d);
    float b = sqrt(max(ra * ra - a * a, 0.0));
    vec2 q = vec2(p.x, length(p.yz));
    if (q.x * b - q.y * a > d * max(b - q.y, 0.0)) return length(q - vec2(a, b));
    return max(length(q) - ra, -(length(q - vec2(d, 0.0)) - rb));
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}
// Relative luminance of linear Rec.709 / sRGB color.
float luminance(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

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
// IN TRANSIT  |  a pulse seen through a narrow sheet of light
// @render time=1.65
const float SHOULDER=.205;
const float AXIAL=.54;
const float DIMPLE=.80;
const float PULSE=.19;
mat2 turn(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}

// Fold across the median plane before carving. The circular crease is the
// backbone of a rounded lip: a boolean bound here would inflate its corners.
float membrane(vec3 p,float flex){
    p.z+=.12*(p.x*p.x-p.y*p.y)*flex+.042*sin(5.*p.x+flex)*p.y;
    p.xy*=vec2(.97,1.035)+.023*sin(6.*p.yx+vec2(2.,.3));
    return .45*(sdDeathStar(vec3(abs(p.z)/AXIAL,p.xy),.65,.73,DIMPLE)-SHOULDER);
}
vec3 normalAt(vec3 p,float f){
    vec2 e=vec2(.001,0);
    return normalize(vec3(membrane(p+e.xyy,f)-membrane(p-e.xyy,f),
                          membrane(p+e.yxy,f)-membrane(p-e.yxy,f),
                          membrane(p+e.yyx,f)-membrane(p-e.yyx,f)));
}
// Bound to material coordinates. Larger puckers modulate the fine grain.
float relief(vec3 p){
    return valueNoise(8.*p)+.46*valueNoise(21.*p)+.215*valueNoise(53.*p)+.1*valueNoise(117.*p);
}
vec3 corpuscle(vec3 bg,vec2 uv,vec2 center,float size,float roll,float tilt,float phase,float fog){
    vec2 xy=turn(-roll)*(uv-center)/size;
    if(length(xy)>1.)return bg;
    vec3 o=vec3(xy,1.);
    vec3 v=vec3(0,0,-1);
    mat2 m=turn(tilt);
    o.yz=m*o.yz;
    v.yz=m*v.yz;
    float t=0.,f=sin(phase);
    for(int i=0;i<128;i++){
        float h=membrane(o+t*v,f);
        if(h<.00028)break;
        t+=h;
        if(t>2.)return bg;
    }
    vec3 p=o+t*v;
    if(membrane(p,f)>.001)return bg;
    vec3 n=normalAt(p,f);
    vec2 b=vec2(.004,0.);
    float g=relief(p);
    vec3 slope=vec3(relief(p+b.xyy),relief(p+b.yxy),relief(p+b.yyx))-g;
    n=normalize(n-.95*slope);
    n.yz=transpose(m)*n.yz;
    n.xy=turn(roll)*n.xy;
    vec3 key=normalize(vec3(-.64,.76,-.52));
    vec3 light=key;
    light.xy=turn(-roll)*light.xy;
    light.yz=m*light.yz;
    // Integrate absorption along the chord to the key, including self-shadow.
    float depth=0.;
    for(int j=0;j<26;j++){
        float r=(float(j)+.5)*.06;
        depth+=.06*(1.-smoothstep(-.016,.016,membrane(p+r*light,f)));
    }
    float thickness=depth*(.76+.3*g);
    float ndl=dot(key,n);
    float fres=pow(1.-clamp(n.z,0.,1.),4.);
    float luminance=exp(-.48*uv.x+.54*uv.y);
    vec3 blood=vec3(.12,.002,.007)*(.42+.68*max(0.,n.y))*(.45+.67*g);
    blood+=vec3(1.04,.022,.009)*exp(-thickness*vec3(4.6,9.,12.))*(.85+.2*g);
    blood+=vec3(1.,.115,.015)*max(0.,ndl)*exp(-13.*depth);
    blood*=luminance;
    vec3 refl=reflect(vec3(0,0,-1),n);
    float spot=max(0.,dot(refl,key));
    vec3 sheen=vec3(1.,.68,.38)*(4.*pow(spot,95.)+.62*pow(spot,13.));
    float strip=dot(refl,normalize(vec3(.77,-.46,-.43)));
    sheen+=vec3(.32,.42,.61)*(.44*pow(max(strip,0.),24.)+.04*max(0.,refl.x));
    sheen+=vec3(.7,.12,.025)*fres*(.45+.4*n.y);
    vec3 c=blood+sheen*(.45+fres*3.);
    return mix(c,vec3(.38,.028,.009)*luminance,fog);
}
// Defocused cells in receding planes. Projected lip and central pallor.
vec3 distant(vec3 bg,vec2 uv,vec2 center,float scale,float roll,float foreshorten,float blur){
    vec2 q=turn(-roll)*(uv-center)/scale;
    q.y/=foreshorten;
    q.y+=.08*sin(q.x*3.+roll);
    float r=length(q);
    float orient=dot(turn(roll)*q,vec2(-.67,.74));
    float w=blur/scale;
    float key=exp(-.74*uv.x+.87*uv.y);
    float edge=exp(-pow(abs(r-.91)/(.13+w),2.));
    vec3 col=vec3(.043,.001,.006)+vec3(.17,.006,.002)*exp(-7.*r*r);
    float scatter=smoothstep(-.85,.94,orient);
    col+=vec3(.39,.016,.002)*scatter*(.3+.7*smoothstep(.18,.7,r));
    col+=vec3(1.,.12,.025)*edge*scatter*scatter;
    col+=vec3(.33,.064,.018)*foreshorten*exp(-12.*dot(q+turn(-roll)*vec2(-.21,.24),q+turn(-roll)*vec2(-.21,.24)));
    col+=vec3(.10,.13,.18)*edge*pow(max(0.,-orient),3.)*.33;
    col=col*key+vec3(.35,.038,.006)*blur*key;
    return mix(bg,col,1.-smoothstep(1.-w,1.+w,r));
}
vec3 motes(vec2 uv,float a,float layer){
    vec2 s=uv*layer+vec2(.85*sin(a),.42*cos(a))+.32*sin(uv.yx*3.+a);
    vec3 h=hash32(floor(s));
    float r=length(fract(s)-.24-.52*h.xy);
    float rad=.018+.16*h.z*h.z;
    return vec3(1.,.57,.24)*(1.-smoothstep(.3*rad,rad,r))*(.018+.28*h.x*h.x)*exp(-.62*uv.x+.65*uv.y);
}
vec3 shot(vec2 uv,float a){
    vec2 drift=vec2(sin(a),.45*sin(a-.8));
    float glow=exp(-2.0*length(uv-vec2(-1.15,.92)));
    vec3 col=vec3(.025,.003,.012)+vec3(4.,.79,.14)*glow*(.55+valueNoise(uv*3.+.2*drift));
    col=distant(col,uv,vec2(-.97,.35)+.35*drift,.16,.17,.67,.068);
    col=distant(col,uv,vec2(.92,-.68)+.26*drift,.27,-.68,.46,.105);
    col=distant(col,uv,vec2(1.81,.02)+.29*drift,.28,-.79,.53,.085);
    col=distant(col,uv,vec2(.45,.83)+.31*drift,.24,-.4,.76,.071);
    col=distant(col,uv,vec2(-.55,.63)+.21*drift,.43,-.75,.46,.12);
    col=distant(col,uv,vec2(.49,.19)+.26*drift,.31,-.9,.59,.066);
    col=distant(col,uv,vec2(-1.23,-.22)+.15*drift,.33,.83,.54,.073);
    col=distant(col,uv,vec2(.08,-.89)+.24*drift,.61,.28,.45,.106);
    col+=motes(uv,a,6.)+.45*motes(uv,a+.3,11.);
    col=distant(col,uv,vec2(1.39,.76)+.24*drift,.71,.47,.65,.057);
    col=distant(col,uv,vec2(-1.59,.67)+.13*drift,.53,-.97,.44,.039);
    col=distant(col,uv,vec2(-1.69,-1.08)+.16*drift,.90,.82,.53,.093);
    col=corpuscle(col,uv,vec2(1.18,-.175)+.14*drift,.638,-.96+.13*cos(a),1.17+.18*sin(a-.7),a+.8,.074);
    col=corpuscle(col,uv,vec2(-.32,.01)+.123*drift,1.07,.47+.12*sin(a-.7),.81+PULSE*sin(a+.63),a,0.);
    return col*(1.-.23*dot(uv,uv)/4.);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 sum=vec3(0);
    for(int i=0;i<4;i++){
        vec2 sub=(vec2(i%2,i/2)-.5)*.5;
        vec2 uv=(2.*(fragCoord+sub)-iResolution.xy)/iResolution.y;
        sum+=tonemapAgX(shot(uv,6.2831853*fract(iTime/3.))*1.09);
    }
    fragColor=vec4(linearToSrgb(sum*.25)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
