#version 300 es
// float filteredStripes(float x, float w) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/pattern/fn-067-filteredStripes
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
// Medusa | copper in the thermocline
// @render time=0.35
// @variant DEBUG_MODE=5
#define DEBUG_MODE 0 // 0 beauty | 5 filtered pigment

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

// ---- shader-skills library: pattern ----
// Box-filtered stripes along x with period 1 and duty cycle 0.5. Returns 0..1.
float filteredStripes(float x, float w) {
    w = max(w, 1e-4);
    float a = x + 0.5 * w, b = x - 0.5 * w;
    float ia = floor(a) * 0.5 + max(fract(a) - 0.5, 0.0);
    float ib = floor(b) * 0.5 + max(fract(b) - 0.5, 0.0);
    return (ia - ib) / w;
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
const float TURN = 6.283185307;
const float RAYS = 16.0; // keep integral at the azimuth seam
const float PULSE = .074;
const vec3 AMBER = vec3(1.,.32,.079);
const vec3 ICE = vec3(.45,.85,1.);

float squareM(float x){return x*x;}
float bloomM(float x){return exp(-x*x);}
vec3 sea(vec2 p,float t){
    vec2 v=p+vec2(.016*cos(t),.025*sin(t));
    float beam=.35+.5*valueNoise(v*vec2(2.,1.))+.15*valueNoise(vec2(9.*v.x-4.*v.y,v.y));
    vec3 c=vec3(.001,.016,.025)*exp(2.*p.y+.45*p.x)*beam;
    c+=vec3(.002,.048,.071)*exp(-1.9*length(v-vec2(.9,.68)));
    for(int i=0;i<5;i++){
        float j=float(i);
        vec2 q=p*(1.6+j*j*1.55)+j*9.0+.27*vec2(cos(t+j),sin(t));
        vec2 id=floor(q);
        float r=length(fract(q)-.19-.62*hash22(id));
        float dust=pow(hash12(id+8.),5.);
        c+=ICE*exp(-r*r*(65.+j*j*43.))*dust*(.012+.009*j*j);
    }
    return c;
}
// Thin strands: integrate projected diameter across a pixel normal to the curve.
float fibre(float d,float w){
    float fw=max(.0001,fwidth(d));
    return clamp((w+.5*fw-abs(d))/fw,0.,min(1.,2.*w/fw));
}
vec3 portrait(vec2 uv,float t){
    float stroke=sin(t);
    vec2 axis=vec2(.852525,.522687);
    vec2 u=uv-vec2(.565,.085)-axis*.066*cos(t);
    vec2 p=vec2(dot(u,vec2(axis.y,-axis.x)),dot(u,axis));
    float radius=.69+PULSE*stroke;
    float h=.578-.066*stroke, tilt=.225+.028*sin(t+.6);
    float px=2./iResolution.y;
    vec3 c=sea(uv,t);
    // Far skirt, seen through the cavity.
    float ring=length(p/vec2(radius,tilt));
    c+=AMBER*(.11*bloomM((ring-.94)*19.)+.49*bloomM((ring-.94)*62.))*smoothstep(.055,.17,p.y);
    for(int i=0;i<32;i++){
        float k=float(i);
        vec2 seed=hash22(vec2(k,18.));
        float a=k*TURN/32.+.052;
        float d=-p.y-tilt*sin(a)+.022;
        float s=max(d,0.);
        float drag=smoothstep(0.,1.45,s);
        float tail=1.1+.82*seed.x+.16*sin(a)-.14*abs(cos(a));
        float x=radius*cos(a)*(1.-.31*s)-.125*s*s;
        x+=s*(.063*sin((4.+seed.x*2.)*s-t+k)+.029*sin(9.*s-2.*t+k));
        x+=.12*drag*sin(3.*s-t)+.009*s*sin(19.*s-t+8.*seed.y);
        float bead=.7+.3*sin(128.*s+k+3.*sin(33.*s));
        float width=(.0012+.003*seed.y)*(1.-smoothstep(0.,tail,s)*.8)*(.76+.24*bead);
        float line=fibre(p.x-x,width);
        float shine=fibre(p.x-x+width*.64,width*.32);
        float fade=smoothstep(-.015,.014,d)*(1.-smoothstep(tail-.32,tail,s));
        vec3 tissue=mix(vec3(1.,.19,.041),vec3(1.,.74,.39),seed.y*seed.y);
        c+=fade*(tissue*(line*(.45+.5*bead)+.12*bloomM((p.x-x)*91.))+shine*.63)*(.59+.29*sin(a))*exp(-s*.42);
    }
    // Each arm is a stack of crimped, twisting membranes. Accumulate
    // optical thickness where a fold is nearly tangent to the viewing ray.
    for(int i=0;i<5;i++){
        float k=float(i);
        float s=max(0.,.295-p.y);
        float len=2.08-.118*k+.09*sin(4.*k);
        float taper=(1.-smoothstep(.55,len,s));
        float x=(k-2.)*.104-.126*s*s+.075*sin(s*6.+k*2.-t)+.056*sin(3.*s-t);
        float twist=s*(8.+k)+2.*k+.68*sin(13.*s-t+k)-.4*sin(t);
        float span=(.121+.025*sin(s*11.+k-t)+.045*sin(s*3.))*taper;
        float core=p.x-x;
        float life=smoothstep(0.,.27,taper)*smoothstep(0.,.21,s);
        float density=0.,scatter=0.,previous=0.;
        for(int j=0;j<=52;j++){
            float v=float(j)/26.-1.;
            float ripple=33.*s+6.*v+1.8*sin(s*16.-t+k)+k-t;
            float curl=twist+v*1.8+.63*sin(ripple)+.16*sin(2.3*ripple+v);
            float width=span*(1.+.22*sin(ripple)+.12*sin(ripple*3.+k));
            float dist=core-width*v*cos(curl);
            float thick=(.005+.014*taper*(.55+.45*cos(curl)))*(.46+.54*smoothstep(0.,.33,taper));
            // Match the variance of a finite projected membrane segment.
            float footprint=sqrt(thick*thick+squareM(dist-previous)/6.);
            float edge=j==0 ? 0. : .264*thick/footprint*bloomM(.5*(dist+previous)/footprint);
            previous=dist;
            density+=edge;
            scatter+=edge*(.27+.61*squareM(v)+.28*cos(curl))*(.65+.35*sin(ripple+v));
        }
        float lace=valueNoise(vec2(core*178.,s*138.+k));
        float lum=(.035*density+scatter)*(.43+.66*lace)*(.66+.34*cos(twist));
        vec3 arm=AMBER*lum+vec3(.86,.69,.39)*lum*lum*.55;
        c=c*exp(-density*.47*life)+life*(arm+.14*AMBER*density);
    }

    // Orthographic projection of an inclined pulsating half ellipsoid.
    float H=length(vec2(h,tilt));
    vec2 q=p/vec2(radius,H);
    float pleat=sin(49.*q.x+3.*q.y)*.006+.004*sin(q.y*42.+q.x*57.);
    q*=1.+pleat*(1.-smoothstep(.0,.76,q.y));
    float rr=length(q);
    float z=sqrt(max(0.,1.-dot(q,q)));
    float lat=(h*q.y+tilt*z)/H;
    vec2 disc=vec2(q.x,(h*z-tilt*q.y)/H);
    float angle=atan(disc.y,disc.x+.000001);
    float a=angle*RAYS/TURN;
    float lobe=cos(2.*TURN*a+.54*sin(7.*angle));
    float lip=lat+smoothstep(.42,.7,length(disc))*(.024*lobe+.021*sin(5.*angle)+.007*sin(47.*angle));
    float mask=(1.-smoothstep(1.-px,1.+px,rr))*smoothstep(-px*2.,px*2.,lip);
    vec2 st=vec2(disc.x,lat);
    float cloud=valueNoise(st*11.)+.56*valueNoise(st*27.);
    float speck=valueNoise(st*134.);
    float phase=a+.115*sin(6.*lat+2.*angle)+.084*cloud+.022*speck;
    // Unwrap screen differences to avoid a false wide footprint at +/- pi.
    vec2 slope=vec2(dFdx(phase),dFdy(phase));
    slope-=RAYS*floor(slope/RAYS+.5);
    float fw=max(.001,length(slope));
    float bands=filteredStripes(phase,fw);
    float needles=filteredStripes(phase*9.,fw*9.);
    float root=length(disc);
    float vein=abs(fract(phase)-.75);
    float ink=bands*smoothstep(.045,.26,root)*smoothstep(.025,.23,lip);
    ink*=.58+.42*smoothstep(.29,.71,cloud)+.15*(needles-.5);
    float rings=filteredStripes(lip*46.,fwidth(lip)*46.);
    float rim=exp(-abs(lip)*14.);
    float canal=exp(-vein*36.)*smoothstep(.08,.21,root)*(1.-smoothstep(.035,.21,fw));
    // Radial canals buckle the outer skin and break up the reflected skylight.
    vec2 gradient=valueNoiseD(st*32.).yz;
    float ridge=sin(TURN*phase)*smoothstep(.1,.5,root);
    vec3 N=normalize(vec3(q,z)+vec3(.012*gradient+.056*ridge*vec2(disc.y,-disc.x),0.));
    float key=max(0.,dot(N,vec3(-.82,.54,.21)));
    float fres=exp(-z*6.5);
    float glint=pow(max(0.,dot(N,normalize(vec3(-.74,.54,.38)))),65.);
    vec3 transmission=exp(-vec3(.19,1.68,2.54)*ink*1.8);
    vec3 inner=vec3(.008,.019,.027)+vec3(.24,.52,.59)*(.06+.15*cloud+.042*rings+.12*needles)*(.38+key);
    inner+=vec3(.74,.28,.09)*(.12+cloud)*exp(-squareM((root-.68)*7.));
    inner+=AMBER*rim*(.3+.88*rings+.24*lobe);
    vec3 gel=(c*.29+inner)*transmission;
    gel+=vec3(.73,.066,.007)*ink*(.18+key);
    gel+=vec3(1.,.65,.36)*(.25*canal+.026*speck+.014*needles)*(key+.4);
    gel+=vec3(1.,.83,.54)*(fres*(1.3+key*3.)+1.9*exp(-abs(lip)*126.));
    float sky=dot(N,normalize(vec3(-.48,.68,.55)));
    float strip=bloomM((sky-.924)*85.)*smoothstep(-.25,.56,q.y);
    float cells=smoothstep(.74,.95,speck);
    float flecks=cells*(.17+rim+canal)*(.3+key);
    gel+=ICE*glint*(.28+speck)+ICE*key*key*.14;
    gel+=vec3(.73,.93,1.)*(strip*.49+flecks*.55+fres*speck);
    gel+=AMBER*2.8*rim*rim*canal;
    c=mix(c,gel,mask);
#if DEBUG_MODE == 5
    c=vec3(bands*mask);
#endif
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 sum=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 off=vec2(float(i%2),float(i/2))-.5;
        vec3 col=portrait(uv+off/iResolution.y,TURN*fract(iTime/3.));
        sum+=.25*tonemapAgXPunchy(col);
    }
    fragColor=vec4(linearToSrgb(sum)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
