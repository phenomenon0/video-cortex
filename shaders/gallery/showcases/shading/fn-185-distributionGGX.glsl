#version 300 es
// float distributionGGX(float NoH, float alpha) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/shading/fn-185-distributionGGX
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
const float PI  = 3.14159265358979;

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

// ---- shader-skills library: shading ----
// Schlick Fresnel. u is VoH for lights and NoV for environment reflections and rims. f0 = 0.04 for dielectrics (plastic, skin, stone, water ~0.02); for metals f0 = base color.
vec3 fresnelSchlick(float u, vec3 f0) {
    float m = clamp(1.0 - u, 0.0, 1.0);
    float m2 = m * m;
    return f0 + (1.0 - f0) * (m2 * m2 * m);
}
// GGX / Trowbridge-Reitz normal distribution. alpha = roughness^2.
float distributionGGX(float NoH, float alpha) {
    float a2 = alpha * alpha;
    float d = NoH * NoH * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d);
}
// Height-correlated Smith visibility. Already contains the 1 / (4 NoL NoV) term.
float visibilitySmithGGX(float NoV, float NoL, float alpha) {
    float a2 = alpha * alpha;
    float gv = NoL * sqrt(NoV * NoV * (1.0 - a2) + a2);
    float gl = NoV * sqrt(NoL * NoL * (1.0 - a2) + a2);
    return 0.5 / max(gv + gl, 1e-6);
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

// ---- shader ----
// Rain court | eye of a peacock train
// @render time=0.25
const float SWEEP=.91;
const float DENSITY=58.0;
const float SCALE=1.18;
vec3 glint(vec3 n,vec3 l,float rough,vec3 tint){
    vec3 h=normalize(l+vec3(0,0,1));
    float nl=max(dot(n,l),0.0),nv=max(n.z,0.001);
    float a=rough*rough;
    float D=distributionGGX(clamp(dot(n,h),0.0,1.0),a);
    return PI*D*nl*visibilitySmithGGX(nv,nl,a)*fresnelSchlick(h.z,tint);
}
// Distant, out of focus train. Broader light at the top of frame.
vec3 backdrop(vec2 p,float t){
    vec2 a=mat2(.92,.39,-.39,.92)*p;
    float k=a.y+.14*sin(3.0*a.x+.06*sin(t))-.12*a.x;
    float b=valueNoise(vec2(a.x*2.0,k*12.0));
    float v=.18+.82*valueNoise(vec2(a.x,k*5.0+sin(t)*.05));
    vec3 c=mix(vec3(.006,.035,.039),vec3(.056,.084,.045),smoothstep(.3,1.,v));
    c*=v*(.18+b*b)*(.55+.38*sin(p.y*2.0+.15*cos(t)));
    for(int i=0;i<24;i++){
        vec2 h=hash22(vec2(i,19));
        vec2 d=p-(h-.5)*vec2(3.9,2.3)-.023*sin(t+h*4.);
        float radius=.038+.11*hash12(h*88.);
        c+=vec3(.96,.73,.34)*(.02+.11*h.y)*(1.-smoothstep(.5,1.12,length(d)/radius));
    }
    return c;
}
// Sessile caps are anchored in feather coordinates.
vec3 bead(vec2 p){
    vec3 hit=vec3(7.);
    for(int i=0;i<8;i++){
        vec3 b=vec3(-.48,.34,.128);
        if(i==1)b=vec3(-.72,.29,.055);
        if(i==2)b=vec3(-.41,.14,.029);
        if(i==3)b=vec3(.72,-.39,.077);
        if(i==4)b=vec3(.86,-.42,.027);
        if(i==5)b=vec3(-.91,-.21,.072);
        if(i==6)b=vec3(-.74,.43,.017);
        if(i==7)b=vec3(.19,.28,.034);
        vec2 d=(p-b.xy)/b.z;
        if(dot(d,d)<dot(hit.xy,hit.xy))hit=vec3(d,b.z);
    }
    return hit;
}
vec3 plume(vec2 uv,float t){
    vec2 p=mat2(.96,-.28,.28,.96)*uv*SCALE+vec2(.13,.055);
    p.y-=.048*p.x*p.x+.016*sin(t-1.5*p.x)*(p.x+2.);
    vec3 drop=bead(p);
    float rho=length(drop.xy);
    float height=sqrt(max(.0,1.-rho*rho));
    vec3 water=vec3(drop.xy,height);
    if(rho<1.){
        vec3 ray=refract(vec3(0,0,-1),water,.75);
        p.xy+=ray.xy*drop.z*(height+.31)/max(.3,-ray.z);
    }
    float x=p.x;
    p.y-=.009*sin(5.*x)+.002*sin(10.*x+.2*sin(t-x));
    float y=abs(p.y),s=p.y<0.?-1.:1.;
    vec3 l=normalize(vec3(SWEEP*sin(t),.24+.46*cos(t),1));
    vec3 rim=normalize(vec3(-.75,-1.3,.65));
    // Streamlines leave the quill and turn along the axis at the tip.
    vec2 delta=vec2(x+.22,y);
    float len=length(delta)+.001;
    float root=(len-delta.x)*.63+y*.96;
    vec2 grad=vec2(.63*(delta.x/len-1.),s*(.96+.63*y/len));
    float run=x+.794*root+.22;
    float group=valueNoise(vec2(root*8.,s*7.));
    float curl=valueNoise(vec2(root*17.,run*2.8+s*4.));
    float w=smoothstep(.0,.55,run);
    float u=root*DENSITY+w*smoothstep(.0,.14,root)*(1.35*group+.76*curl+.45*sin(9.*run+root*21.+.25*sin(t-run)));
    float id=floor(u);
    vec2 seed=hash22(vec2(id,s));
    float f=fract(u)-.5;
    float strand=valueNoise(vec2(id*3.+s,run*9.));
    float split=smoothstep(.57,.96,group)*smoothstep(.78,1.63,root)*w;
    float tip=1.57-.25*root+.32*(seed.x-.5)+.54*(group-.5);
    float extent=min(tip-x,.99+.085*seed.y+.27*group-y);
    float taper=smoothstep(-.025,.23,extent);
    float width=(.42+.1*seed.x)*(.96-.64*split)*sqrt(taper);
    float mask=(1.-smoothstep(width-.12,width+.11,abs(f)))*smoothstep(-.03,.025,extent);
    vec2 q=(p-vec2(.405,.01))*vec2(1.24,1.62);
    q.x+=.13*q.y*q.y;
    float grain=(seed.x-.5)*.066+(strand-.5)*.054+.024*sin(12.*x+q.y*4.);
    float r=length(q)+grain;
    float pupil=length(q+vec2(.23*exp(-54.*y*y)-.04,0))+grain*.55;
    float hue=.5+.5*sin(4.*dot(l,vec3(.7,.28,.1))+4.*r+seed.y);
    vec3 tint=vec3(.007,.003,.027);
    tint=mix(tint,mix(vec3(.008,.045,.48),vec3(.018,.19,.83),hue),smoothstep(.36,.39,pupil));
    tint=mix(tint,mix(vec3(.012,.36,.68),vec3(.015,.71,.48),hue),smoothstep(.50,.61,r));
    tint=mix(tint,vec3(.021,.11,.08),smoothstep(.67,.71,r));
    tint=mix(tint,vec3(.51,.20,.032),smoothstep(.708,.75,r));
    tint=mix(tint,vec3(.85,.49,.105),smoothstep(.83,.94,r));
    tint=mix(tint,vec3(.12,.054,.014),smoothstep(.92,.99,r));
    tint=mix(tint,mix(vec3(.012,.19,.15),vec3(.22,.35,.047),hue),smoothstep(.995,1.12,r));
    // Oblique rows of barbules on either side of the central ridge
    float rib=.5+.5*sin(280.*run-6.*abs(f)+seed.y*31.+strand*9.);
    float ridge=1.-smoothstep(.04,.17,abs(f+.07));
    tint*=.32+.58*seed.y+.46*strand+.45*rib+.23*ridge;
    float rough=.33+.12*seed.y+.085*strand-.101*smoothstep(.37,.51,pupil);
    vec2 slope=vec2(.38*(x-.28),p.y*.74+.12*s*(1.-smoothstep(-.5,.28,x)));
    slope+=normalize(grad)*(.53*f+.22*(seed.x-.5)+.23*(strand-.5));
    slope+=.12*sin(13.*root+2.*y)+.062*sin(t-x)+.089*rib-.06*ridge;
    vec3 n=normalize(vec3(slope,1));
    vec3 c=tint*.155+glint(n,l,rough,tint)*.39+glint(n,rim,rough,tint)*1.24;
    float shaft=.021*max(.0,-x-.12);
    c*=mix(1.,.34+.66*smoothstep(shaft,shaft+.037,y),smoothstep(.0,.003,shaft));
    if(y<shaft){
        float b=p.y/shaft;
        n=vec3(0,b,sqrt(max(.0,1.-b*b)));
        c=vec3(.26,.118,.034)*(.23+max(dot(n,l),.0))*(.81+.18*sin(29.*b+x))+glint(n,l,.32,vec3(.08));
        mask=1.;
    }
    vec3 bg=backdrop(uv,t);
    float cover=smoothstep(-.2,.17,extent)*(1.-split);
    c=mix(mix(bg,tint*.061,cover),c,mask);
    vec2 shadow=drop.xy+.49*l.xy;
    c*=.41+.59*smoothstep(.65,1.42,length(shadow));
    c*=.56+.44*smoothstep(.97,1.105,rho);
    if(rho<1.){
        float F=.021+.979*pow(1.-height,5.);
        vec3 reflected=reflect(vec3(0,0,-1),water);
        float sky=smoothstep(.03,.74,reflected.y);
        float caustic=exp(-7.*dot(shadow,shadow));
        c=c*(1.-F)*(.85+6.8*caustic)+F*mix(vec3(.03,.055,.062),vec3(.75,1.27,1.72),sky);
        c+=glint(water,l,.238,vec3(.021))*3.2+glint(water,rim,.25,vec3(.021));
    }
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 col=vec3(0);
    for(int j=0;j<9;j++){
        vec2 off=(vec2(j%3,j/3)-1.)/3.;
        vec2 uv=(2.0*(fragCoord+off)-iResolution.xy)/iResolution.y;
        col+=tonemapAgX(plume(uv,2.0*PI*fract(iTime/3.0)))/9.;
    }
    fragColor=vec4(linearToSrgb(col),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
