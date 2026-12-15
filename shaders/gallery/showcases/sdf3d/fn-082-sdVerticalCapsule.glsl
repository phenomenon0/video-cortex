#version 300 es
// float sdVerticalCapsule(vec3 p, float h, float r) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-082-sdVerticalCapsule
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
// Velvet Radio | seven neon level indicators
// @render time=0.5
#define DEBUG_MODE 0 // 1 isolates the moving capsule section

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

// ---- shader-skills library: sdf3d ----
// Vertical capsule from y = 0 to y = h, radius r.
float sdVerticalCapsule(vec3 p, float h, float r) {
    p.y -= clamp(p.y, 0.0, h);
    return length(p) - r;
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
const float pitch = 1.16;
const float bulb = 0.397;
const float crown = 3.09;
const vec3 neon = vec3(1.0,0.073,0.006);
const vec3 sky = vec3(0.44,0.77,1.0);
float phase;
float signalAt(float i,float angle){
    float t=angle-0.91*i;
    return 1.24+0.64*sin(t)+0.32*sin(2.0*t+0.3)+0.21*cos(3.0*angle+1.7*i);
}
float pulse(float i){return signalAt(i,phase);}
float bell(float x){return exp(-x*x);}
float envelope(vec3 p){
    return sdVerticalCapsule(p-vec3(0,.44,0),crown-.44,bulb);
}
// Turned profiles in a radial section. Separate lands catch the strip lights.
float land(vec2 q,float radius,float y,float w,float b){
    vec2 v=abs(q-vec2(0,y))-vec2(radius-b,w-b);
    return length(max(v,0.))+min(max(v.x,v.y),0.)-b;
}
float slot(vec3 p){
    vec2 q=vec2(length(p.xz),p.y);
    float a=land(q,.469,.141,.141,.023);
    a=min(a,land(q,.494,.045,.043,.014));
    a=min(a,land(q,.488,.298,.044,.015));
    return min(a,land(q,.436,.36,.036,.015));
}
vec2 map(vec3 p){
    float d=envelope(p);
    float s=slot(p);
    return d<s?vec2(d,1):vec2(s,2);
}
float stripe(float d,float w,float aa){
    return 1.-smoothstep(w-aa,w+aa,abs(d));
}
vec3 studio(vec3 v, float i, float blur){
    float a=atan(v.x,v.z+1e-7)+.057*i;
    float y=v.y;
    float left=stripe(a+1.24,.19,.038+blur)*stripe(y-.31,.51,.08+blur);
    float rail=stripe(a+1.54,.034,.029+blur)*stripe(y-.2,.74,.09);
    float top=stripe(y-.83,.051,.034+blur)*stripe(a+.45,1.4,.09);
    float rim=bell((a-2.2)/(.065+blur))*bell((y-.37)*1.9);
    float card=bell((a-.86)*4.)*bell((y+.05)*2.7);
    return sky*(.042+left*3.7+rail*6.5+top*6.+.36*card)
      +vec3(1,.67,.36)*(rim*7.+1.2*bell((a-1.79)*6.)*bell(y*2.)+.22*bell((y+.55)*12.));
}
vec3 room(vec2 uv){
    vec3 c=vec3(.014,.041,.055)*(.4+1.5*bell((uv.y-.41)*2.));
    c*=.52+.6*valueNoise(uv*vec2(8.,1.8));
    for(int k=0;k<25;k++){
        vec2 rnd=hash22(vec2(float(k),76.));
        vec2 b=uv-(rnd*vec2(4.,1.53)-vec2(2.,.51));
        float r=.035+.114*hash12(vec2(float(k),17.));
        float d=length(b);
        c+=mix(sky,vec3(1.,.44,.13),step(.47,rnd.y))*
          (.07+.36*rnd.x)*(.74+.45*bell((d-r)*53.))*(1.-smoothstep(r-.036,r+.036,d));
    }
    return c;
}
vec3 deck(vec3 f, vec3 rd){
    vec2 a=f.xz*vec2(3.,53.);
    float grain=valueNoise(a)+.5*valueNoise(a*2.2);
    vec3 c=sky*(.02+.04*grain)*(.55+.6*valueNoise(f.xz*4.));
    float shadow=1.;
    for(int k=-3;k<=3;k++){
        vec2 v=f.xz-vec2(float(k)*pitch,0.);
        shadow*=.12+.88*smoothstep(.46,.72,length(v*vec2(.97,1.)));
        float drive=pulse(float(k));
        float u=v.x-v.y*rd.x/rd.z;
        c+=neon*(.17+.23*drive)*bell(u*4.9)*bell((v.y-.5)*.76)*(.32+.7*grain);
        c+=vec3(.22,.13,.06)*bell((u+.31)*19.)*bell(v.y*1.6);
    }
    return c*shadow;
}
vec3 brass(vec3 p,vec3 rd,float i){
    vec2 e=vec2(.0006,0);
    vec3 n=normalize(vec3(slot(p+e.xyy),slot(p+e.yxy),slot(p+e.yyx))-slot(p));
    float a=atan(p.x,p.z+.00001);
    vec2 u=vec2(a+3.7*i,p.y);
    float scuff=valueNoise(u*vec2(5.,190.));
    float oxide=valueNoise(u*vec2(8.,29.))*.6+.4*valueNoise(u*vec2(40.,120.));
    float edge=stripe(p.y-.118,.005,.005)+stripe(p.y-.224,.005,.005);
    float dark=stripe(p.y-.171,.062,.005);
    float flute=sin(81.*a);
    float collar=smoothstep(.34,.344,p.y);
    n=normalize(n+vec3(.009,.052,.008)*(scuff-.5));
    vec3 metal=mix(vec3(.71,.356,.102),vec3(.16,.085,.044),smoothstep(.52,.87,oxide));
    metal=mix(metal,vec3(.021,.025,.024)*(.93+.38*flute),max(collar,dark));
    n=normalize(n+dark*.081*vec3(n.z,0,-n.x)*flute);
    vec3 c=metal*(.064+studio(reflect(rd,n),i,.097)*(.28+.47*scuff));
    c+=neon*.23*max(n.y,0.);
    c*=.39+.61*smoothstep(.0,.8,-dot(n,rd));
    c+=vec3(.51,.29,.084)*stripe(p.y-.17,.005,.004)*dark*(.31+.36*scuff);
    return c*(1.-.75*edge)*smoothstep(-.035,.095,p.y);
}
// Analytic section through the electrode assembly, viewed down the horizontal ray.
vec3 element(vec2 q,float slope,float i,float h,float aa){
    float x=q.x,y=q.y;
    vec3 c=vec3(.005,.009,.011);
    float frame=stripe(y-1.72,1.24,aa);
    float shade=sqrt(max(0.,.084-x*x));
    float back=y-slope*shade;
    float arc=.309*asin(clamp(x/.309,-.99,.99));
    vec2 mesh=vec2(arc+back*.59,arc-back*.59)*17.;
    vec2 m=abs(fract(mesh+.5)-.5);
    float wire=stripe(min(m.x,m.y),.078,aa*15.);
    float track=frame*stripe(x,.279,aa);
    c+=track*(.03+.97*wire)*(.13+.79*bell((x+.135)*14.)+.39*bell((x-.18)*20.))*(sky*.125+neon*.52*bell(x*6.)*stripe(back-.62-h*.5,h*.5+.08,.24));
    // Paired nickel supports and the oxidized cathode.
    float bar=abs(x)-.207;
    c=mix(c,sky*(.032+.59*bell((bar+.009)*210.))+neon*.19*bell((bar-.01)*184.),
         stripe(bar,.017,aa)*frame);
    c=mix(c,vec3(.043,.023,.015)+sky*.29*bell((x+.05)*112.),
         stripe(x,.067,aa)*frame);
    // Mica spacers, crimped ends, anode pins.
    for(int j=0;j<2;j++){
        float s=j==0?1.:-1.;
        float v=s*(y-(j==0?.495:2.986));
        float rim=sqrt(max(0.,.091-x*x));
        float bevel=v-s*slope*rim;
        float mask=stripe(x,.301,aa)*stripe(v,.052+slope*rim,aa);
        vec3 b=vec3(.44,.29,.15)*(.057+1.7*bell((x+.136)*27.)+.52*bell((x-.216)*45.));
        b*=.53+.21*valueNoise(vec2(x*38.+i,v*210.))+.25*sin(x*153.);
        b+=sky*.59*stripe(bevel-.03,.004,aa);
        b+=sky*.46*stripe(bevel+.027,.005,aa);
        c=mix(c,b+neon*.19*max(0.,s)+neon*.34*exp(-4.*(2.24-h))*max(-s,0.),mask);
        c+=sky*(.051+.36*bell((x+.014)*170.))*stripe(x,.027,aa)*stripe(v+.105,.06,aa);
        c+=vec3(.47,.31,.155)*stripe(abs(x)-.142,.012,aa)*stripe(v+.087,.041,aa);
    }
    float d=sdVerticalCapsule(vec3(x,y-.59,0),h,.058);
    float hot=1.-smoothstep(-aa,aa,d);
    c+=neon*(hot*(1.95+2.7*bell(x*25.))+.98*exp(-max(d,0.)*26.));
    c+=vec3(3.1,1.11,.21)*hot*bell(x*31.);
    return c;
}
vec3 radio(vec2 uv){
    vec3 ro=vec3(4.25,3.97,12.), fw=normalize(vec3(.27,1.67,0)-ro);
    vec3 rt=normalize(cross(fw,vec3(0,1,0)));
    vec3 rd=normalize(fw*4.93+rt*uv.x+cross(rt,fw)*uv.y);
    float mid=-ro.z/rd.z;
    float i=clamp(floor((ro+rd*mid).x/pitch+.5),-3.,3.);
    float floorT=rd.y<-.001?-ro.y/rd.y:100.;
    vec3 f=ro+rd*floorT;
    vec3 color=room(uv)*.42;
    if(f.z>-5.)color=mix(color,deck(f,rd),smoothstep(-5.,-1.,f.z));
    ro.x-=pitch*i;
    vec2 eye=normalize(-rd.xz);
    float x=dot(ro.xz,vec2(eye.y,-eye.x));
    float center=dot(ro.xz,eye)/length(rd.xz);
    float t=center-.56;
    vec3 p;
    vec2 hit;
    for(int j=0;j<90;j++){
        p=ro+rd*t;
        hit=map(p);
        if(hit.x<.00017||t>center+.56)break;
        t+=hit.x;
    }
    float aa=.0067*max(1.,540./iResolution.y);
    float slope=-rd.y/length(rd.xz);
    float y=ro.y+center*rd.y;
    float h=pulse(i);
#if DEBUG_MODE == 1
    float d=sdVerticalCapsule(vec3(x,y-.59,0.),h,.058);
    return neon*2.*(1.-smoothstep(-aa,aa,d));
#endif
    if(hit.x<.00017&&t<floorT){
        if(hit.y==1.){
            vec3 n=normalize(p-vec3(0,clamp(p.y,.44,crown),0));
            float facing=max(0.,-dot(n,rd));
            float F=.047+.93*pow(1.-min(1.,facing),5.);
            float lens=1.-.158*pow(abs(x)/bulb,4.);
            vec3 inner=element(vec2(x*lens,y),slope,i,h,aa);
            float edge=bell((facing-.31)*16.);
            float halo=stripe(y-.59-h*.5,h*.5,.21);
            inner+=sky*.24*edge+neon*(.026+.69*edge)*halo;
            inner+=color*(.057+.27*smoothstep(.23,.37,abs(x))+.32*smoothstep(3.,3.23,y));
            // Curved inner wall catches two displaced images of the discharge.
            inner+=neon*halo*(.41*bell((abs(x)-.296)*106.)+.16*bell((x+.255)*57.));
            float a=atan(n.x,n.z+.00001);
            vec2 st=vec2(a*.43+i*7.,p.y);
            float film=valueNoise(st*13.)*.6+valueNoise(st*58.)*.4;
            float dust=smoothstep(.84,.98,valueNoise(st*107.));
            inner+=vec3(.14,.12,.091)*dust*(.35+halo);
            n=normalize(n+vec3(.008,.006,.002)*(film-.5));
            color=mix(inner,studio(reflect(rd,n),i,.012),min(.99,F*(.76+.79*film)));
            color+=neon*.36*bell((abs(x)-.329)*70.)*stripe(y-.59-h*.5,h*.5,.13);
            // Fired enamel graduations on the front wall.
            float tick=floor((p.y-.59)*10.+.5);
            float major=1.-step(.1,mod(tick,5.));
            float ink=stripe(p.y-.59-tick*.1,.005+.003*major,aa)
                    *stripe(p.x+.077,.021+.028*major,aa)*step(0.,tick)*step(tick,22.)*step(0.,p.z);
            color=mix(color,vec3(.87,.73,.50),ink*.89);
            // Small lagging phosphor peak on the adjacent rail.
            float hold=signalAt(i,phase-.43);
            float led=length(vec2(max(abs(x-.211)-.026,0.),y-.59-hold));
            color+=vec3(2.9,.68,.09)*(stripe(led,.012,aa)+.27*exp(-30.*led));
        }else color=brass(p,rd,i);
    }
    // Sum adjacent optical halos across cell boundaries.
    for(int k=-3;k<=3;k++){
        float delta=(float(k)-i)*pitch;
        float dx=x-delta*eye.y;
        float dy=y+delta*eye.x*slope;
        float gap=max(0.,sdVerticalCapsule(vec3(dx,dy-.59,0.),pulse(float(k)),.058));
        color+=neon*(.238*exp(-gap*6.)+.036*exp(-gap*2.5));
    }
    return color;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*mod(iTime,3.)/3.;
    vec3 col=vec3(0);
    for(int k=0;k<4;k++){
        vec2 offset=vec2(k%2,k/2)*.5-.25;
        vec2 uv=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        col+=.25*tonemapAgX(radio(uv)*1.29/(1.+.18*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(col)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
