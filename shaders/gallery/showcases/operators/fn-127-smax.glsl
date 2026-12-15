#version 300 es
// float smax(float a, float b, float k) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/operators/fn-127-smax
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

// ---- shader-skills library: operators ----
// Smooth union (polynomial, C1). Blends where |a - b| < k, with a max bulge of k/4.
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}
// Smooth intersection, the mirror of smin.
float smax(float a, float b, float k) { return -smin(-a, -b, k); }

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
// Saffron | a movement at the window
// @render time=0.5
const float corner=0.29;
const float magnification=1.146;
float bell(float x){return exp(-x*x);}
float grain(vec2 p){return valueNoise(p)-0.5;}

// Opposing parabolic lids. As the upper lid drops, keep both canthi anchored.
float opening(vec2 p,float blink,out float drag){
    float x=p.x;
    float arch=1.0-0.675*x*x;
    float y=p.y-0.12*x+0.043*sin(3.4*x+0.4);
    drag=blink*max(arch,0.);
    float upper=y-0.765*arch+1.00*drag;
    float lower=-y-0.61*arch+0.375*drag;
    return smax(upper,lower,corner*(1.-.93*blink));
}

// Staggered layers of tapered guard hairs over dark down.
vec3 coat(vec2 p,float d,float drag,float px){
    float seam=p.y-.12*p.x+.043*sin(3.4*p.x+.4)+.235*drag;
    float lift=smoothstep(-.062,.062,seam);
    vec2 f=p;
    f.y+=mix(-.078,.175,lift)*drag*bell(d*1.58);
    float line=f.y-.15*f.x;
    float stripe=smoothstep(.22,.72,valueNoise(vec2(f.x*2.2,5.*line)+2.1)+.27*grain(f*9.));
    vec3 dye=mix(vec3(.048,.024,.016),vec3(.63,.176,.042),stripe);
    dye=mix(dye,vec3(.93,.65,.35),.7*bell((d-.25)*6.)*(1.-lift));
    vec3 fur=dye*(.12+.12*grain(f*94.));
    // Each shaft has its own root, fall angle, bend and band of pale keratin.
    const float cell=.063;
    vec2 grid=floor(f/cell);
    float blur=px+.0035*smoothstep(1.12,2.,length(p));
    for(int j=-2;j<=2;j++)for(int i=-2;i<=2;i++){
        vec2 id=grid+vec2(i,j);
        vec2 root=(id+.5)*cell;
        float slope=.27+.83*tanh(3.*root.y-.45*root.x)+.62*grain(root*5.);
        vec2 axis=vec2(cos(slope),sin(slope));
        for(int h=0;h<21;h++){
            vec3 z=hash33(vec3(id,h));
            vec3 b=hash33(vec3(id,h+29));
            vec2 delta=f-(id+z.xy)*cell;
            float u=dot(delta,axis)/(.066+.052*b.x)+.5;
            if(u>0. && u<1.){
                float v=dot(delta,vec2(-axis.y,axis.x))+.038*(u-.5)*(z.z-.5)+.009*u*u*(b.y-.5);
                float width=(.00082+.00137*b.y)*(1.-u*u);
                float alpha=clamp((width+blur-abs(v))/(2.*blur),0.,min(width/blur,1.))*smoothstep(0.,.14,u);
                vec3 strand=mix(dye,vec3(.99,.77,.45),.58*pow(b.z,5.)+.13*u);
                fur=mix(fur,strand*(.18+1.6*b.z*b.z)*(.53+.74*u),alpha);
            }
        }
    }
    float key=bell((p.x+.83+.65*p.y)*2.1);
    vec3 fill=vec3(.087,.116,.18)+vec3(.16,.4,.78)*bell((p.x-1.32)*2.7);
    return fur*(fill+vec3(1.55,1.27,.91)*key+.18*lift)*smoothstep(.036,.23,d);
}

vec3 stroma(vec2 q,float width,float px){
    float r=length(q);
    float slit=length(vec2(q.x/width*(1.+1.25*q.y*q.y),q.y/.567)) - 1.;

    // The periodic polar domain keeps fibres continuous across the negative x axis.
    vec2 dir=q/max(r,0.00001);
    float rho=length(q*vec2(.97,1.04));
    float band=rho+.038*grain(q*12.)+.017*grain(q*51.);
    float twist=.098*grain(dir*6.+r*3.)+.023*grain(q*23.)+.012*grain(q*61.);
    vec2 ray=dir+twist*vec2(-dir.y,dir.x);
    float coarse=grain(ray*29.+r*4.);
    float mid=grain(ray*74.+r*8.);
    float fine=grain(ray*156.+r*14.);
    float pits=grain(q*94.)+.6*grain(q*184.);
    float fibre=coarse+.85*mid+.73*fine+.38*pits;
    float edge=slit*width+.003*grain(q*56.)+.002*grain(q*109.);
    float lace=bell((edge-.09-.057*coarse-.03*mid)*24.);
    vec3 amber=mix(vec3(.42,.114,.012),vec3(1.34,.79,.18),smoothstep(.23,.76,band+.19*coarse));
    amber=mix(amber,vec3(.31,.48,.18),smoothstep(.64,.98,band+.14*fibre));
    amber*=exp2(2.58*fibre-1.32*lace+1.1*bell((edge-.031)*55.));
    amber*=.12+.88*smoothstep(.0,.043,edge);
    amber*=1.-smoothstep(.80,1.035,band+.038*fibre);
    return mix(vec3(.001,.0012,.0016),amber,smoothstep(-px,px,edge));
}
vec3 glassEye(vec2 p,vec2 gaze,float d,float t,float px){
    vec2 q=p-gaze;
    float width=.147+.056*cos(t-.7);
    vec3 iris=stroma(q,width,px);
    float shadow=smoothstep(0.,.16+.21*smoothstep(-.24,.54,p.y),-d);
    // Oblique sun through the cornea, focused on the far side of the iris.
    float focus=bell((length(q+vec2(.19,.24))-.9)*8.);
    float key=smoothstep(-.26,.62,p.x-p.y*.86);
    iris*=shadow*(vec3(.16,.21,.25)+vec3(.91,.73,.39)*key*(.61+1.47*focus));
    iris*=1.-.47*bell((length(q)-.823)*24.);
    vec2 n=(p-.48*gaze)*.76;
    float nz=sqrt(max(.02,1.-dot(n,n)));
    vec3 reflected=vec3(2.*n*nz,2.*nz*nz-1.);
    vec2 w=reflected.xy/(1.14+reflected.z);
    w+=.0013*grain(p*56.);
    // Backlit leaves and the projecting eave above the window.
    float wind=.023*sin(t+.7);
    vec2 sky=w+vec2(.315,-.214);
    float tree=grain(sky*10.+wind)+.48*grain(sky*27.+wind*2.)+.21*grain(sky*55.);
    float canopy=smoothstep(-.16,.09,tree+.14+sky.y*2.);
    float pane=max(abs(sky.x+.16*sky.y)-.244,abs(sky.y-.13*sky.x)-.089);
    float win=1.-smoothstep(-.012,.012,pane);
    float bar=smoothstep(.007,.024,abs(sky.x+.16*sky.y+.10));
    vec3 light=vec3(.51,.73,1.);
    vec3 reflection=light*(.073*bell(length(sky)*3.)+win*bar*(.028+1.26*canopy));
    reflection+=vec3(11.4,10.8,7.3)*bell(length(sky-vec2(-.055,.05))*39.);
    reflection+=light*(.014+.32*pow(1.-nz,2.))*smoothstep(-.21,.38,p.y);
    reflection+=light*.13*bell((w.x-.59)*15.)*bell((w.y-.1)*3.);
    // The lash line breaks the reflected skylight at grazing incidence.
    reflection*=.48+.52*smoothstep(-.12,.06,-d-.12+.045*grain(p*vec2(53.,3.)));
    reflection+=light*.38*bell((w.y-.036-.16*w.x)*24.)*bell((w.x-.53)*6.);
    return iris+reflection*smoothstep(.0,.086,-d)+vec3(.003,.002,.002);
}

vec3 sampleEye(vec2 p,float t,float px){
    float blink=pow(max(0.,cos(t-3.14159265)),14.);
    vec2 gaze=vec2(.117*tanh(4.*sin(t+.11)),.034*cos(t));
    float drag;
    float d=opening(p,blink,drag);
    vec2 skinUV=vec2(p.x+.17*p.y,d*.65);
    float skin=grain(skinUV*32.)+.58*grain(skinUV*86.);
    float v=d+.006*skin;
    vec3 c=vec3(0);
    if(d<px) c=glassEye(p,gaze,d,t,px);
    if(d>-px){
        vec3 lid=vec3(.011,.006,.005)+vec3(.062,.033,.024)*bell((v-.044)*29.)*(.84+skin);
        float seam=p.y-.12*p.x+.043*sin(3.4*p.x+.4)+.235*drag;
        float wet=(1.-smoothstep(-.038,.003,seam))*(1.-.91*blink*blink);
        lid+=wet*vec3(.65,.72,.8)*bell((v-.014)*155.)*max(0.,.04-p.y)*max(.0,.49+skin);
        lid*=.42+.58*bell((p.x+.57)*1.7);
        float pool=bell((p.x+1.085)*12.)*bell((v-.032)*19.);
        lid+=pool*vec3(.21,.038,.018)*(.55+skin);
        lid+=wet*pool*vec3(1.2,1.4,1.6)*bell((v-.023)*232.)*bell((p.x+1.063)*46.);
        float fuzz=smoothstep(.055,.172,v+.052*grain(p*14.)+.037*grain(p*vec2(63,22)));
        vec3 hair=vec3(0);
        if(fuzz>0.) hair=coat(p,d,drag,px);
        c=mix(c,mix(lid,hair,fuzz),smoothstep(-px,px,d));
    }
    return c*max(.05,1.17-.14*dot(p,p));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float t=6.283185307*mod(iTime,3.)/3.;
    float px=2.*magnification/iResolution.y;
    vec3 sum=vec3(0);
    for(int j=0;j<4;j++){
        vec2 shift=vec2(.125,.375);
        if(j==1)shift=vec2(-.375,.125);
        if(j==2)shift=vec2(-.125,-.375);
        if(j==3)shift=vec2(.375,-.125);
        vec2 p=(fragCoord+shift-.5*iResolution.xy)*px;
        p+=vec2(.081,-.012);
        sum+=tonemapAgX(sampleEye(p,t,px*.57));
    }
    fragColor=vec4(linearToSrgb(sum*.25)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
