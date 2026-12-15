#version 300 es
// vec3 domBend(vec3 p, float k) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/domain/fn-154-domBend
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
// Blackwater | @render time=0.35
#define DEBUG_MODE 0

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
// 2D rotation matrix. `rot2(a) * v` rotates v counter-clockwise by a radians. (cos, sin) is renormalized because GLSL ES leaves trig precision undefined: on SwiftShader and some mobile GPUs a raw cos/sin pair is far enough from unit length that rotations stop preserving distances.
mat2 rot2(float a) {
    vec2 cs = normalize(vec2(cos(a), sin(a)));
    return mat2(cs.x, cs.y, -cs.y, cs.x);
}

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

// ---- shader-skills library: domain ----
// Bend in XY: rotate XY by k * x. Divide the resulting distance by about 1 + k * R (R = max |p.xy| of the shape).
vec3 domBend(vec3 p, float k) {
    vec2 xy = rot2(k * p.x) * p.xy;
    return vec3(xy, p.z);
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
const float tau=6.2831853;
const float stroke=.169;
float t,px;
float ink(float d){return 1.-smoothstep(-px,px,d);}
float sq(float a){return a*a;}
float bell(float a){return exp(-a*a);}
float sat(float a){return clamp(a,0.,1.);}
float N(vec2 p){return valueNoise(p);}
float grain(vec2 p){return .55*N(p)+.3*N(p*2.72)+.15*N(p*6.1);}
vec3 water(vec2 p){
    vec2 s=p+vec2(.04*sin(t),0);
    float l=exp(-1.62*length(s-vec2(-.85,1.12)));
    float shafts=grain(vec2(s.x*3.-s.y*1.4,s.y*.34));
    vec3 c=vec3(.0006,.002,.006)+vec3(.138,.47,.49)*l*l*(.4+2.*shafts);
    for(int i=0;i<5;i++){
        float f=float(i);
        vec2 q=p*(1.45+2.4*f)+f*4.+.085*vec2(sin(t+f),cos(t+f));
        vec2 id=floor(q);
        float h=hash12(id);
        float d=length(fract(q)-.26-.48*hash22(id));
        float r=.19-.044*f;
        c+=vec3(.51,.88,.94)*pow(h,7.)*(1.-smoothstep(.28*r,1.27*r,d))*(.011+l*l)*(.2+f*.36);
    }
    c+=vec3(.082,.043,.023)*bell(length((p-vec2(1.17,.94))*vec2(1.2,2.3)))*shafts;
    return c;
}
// A fan has primary corrugations, forking supports and a free, trailing edge.
vec3 fan(vec3 bg,vec2 p,float angle,float span,vec2 size,float seed,float nearFin){
    p/=size;
    float r=length(p);
    if(r>1.26 || r<.001)return bg;
    float a=atan(p.y,p.x)-angle;
    float drift=sin(2.*t-4.*r+seed+3.*a);
    float sweep=(seed==1.?-.05:.19)*r*r;
    sweep+=.095*sin(5.*r+.45*sin(t+seed))*r;
    float x=(a+.066*r*drift+sweep+.12*r*r*sin(t+seed-2.*r))/span;
    if(abs(x)>1.08)return bg;
    float u=x*(seed==1.?18.:10.)+seed;
    float phase=u*2.16+.63*sin(1.56*u)+.72*sin(3.*r-2.*t+u*.35);
    float fold=sin(phase);
    float cloud=grain(vec2(u*.64,r*4.));
    float edge=1.01-.31*pow(abs(x),4.)+.037*fold+.176*(cloud-.5)+.008*cos(tau*u)+.036*sin(1.11*u+seed)+.009*N(vec2(6.*u,seed));
    float side=(abs(x)-1.)*r*span;
    float d=max(r-edge,side);
    // Fold ridges catch light along one face, occlude the next.
    float crest=pow(.5+.5*sin(phase+.87),5.);
    float stain=grain(vec2(4.*u,r*17.));
    if(d>.025)return bg;
    float slit=abs(fract(u+.5)-.5);
    float fork=.225*smoothstep(.31,.84,r+.12*cloud);
    float fil=abs(slit-fork);
    float ray=bell(fil/(.032+.026/max(.2,r)));
    float veins=N(vec2(u*21.,r*5.));
    float flecks=N(vec2(89.*u,173.*r));
    float rim=smoothstep(.54,1.,r);
    float trans=.032+.92*pow(.5+.5*fold,2.)+.31*cloud;
    vec3 silk=mix(vec3(.16,.001,.011),vec3(1.23,.045,.009),rim*.84+cloud*.2);
    silk*=trans*(.44+veins+.46*flecks);
    silk+=vec3(.68,.093,.027)*ray*(.36+cloud)*(.23+rim);
    silk+=vec3(.81,.29,.137)*pow(.5+.5*cos(phase+.78),16.)*sq(cloud)*(.34+veins);
    float blue=smoothstep(.42,.62,1.-r+.31*(cloud-.5)+.23*(veins-.5)+.13*ray);
    silk=mix(silk,vec3(.009,.24,.33)*(.04+sq(veins)+ray)*trans,blue);
    silk+=vec3(1.5,.74,.32)*exp(-abs(d)*112.)*sq(cloud)*(.3+veins);
    silk*=.45+.94*stain;
    silk+=vec3(.84,.32,.16)*crest*sq(stain)*(.25+rim);
    float lace=smoothstep(.54,.74,stain+.19*cloud+.16*flecks);
    silk+=vec3(.86,.72,.54)*lace*smoothstep(.12,1.,1.+(r-edge)*6.)*(.45+crest);
    silk*=mix(.18,1.,smoothstep(.1,.82,r)+nearFin*.22);
    silk*=.48+.51*smoothstep(-.88,.14,p.y*(seed==4.?-1.:1.));
    silk+=vec3(.018,.22,.31)*blue*sq(stain)*(.25+ray);
    if(seed==1.)silk*=.22+.78*smoothstep(.035,.22,length((p-vec2(.11,0))*vec2(.71,1.)));
    float membrane=1.-smoothstep(-.085,-.001,side);
    return mix(bg,silk,ink(d*.49)*(.36+.64*membrane)*(.83+.15*cloud-.31*nearFin));
}
// Streamers tucked behind the gill plate
vec3 ribbon(vec3 c,vec2 p,float seed){
    float u=(p.x+.91)/(.72+seed*.19);
    if(u<0. || u>1.)return c;
    float mid=-.14-.51*sqrt(u)+.15*u*u+seed*.09+.07*u*sin(2.*t-5.*u+seed);
    float v=p.y-mid;
    float w=(.009+.066*sin(3.14159*pow(u,.65)))*(1.-u);
    float f=v/(w+.0001);
    vec3 col=vec3(.54,.009,.008)*(.37+.21*sin(f*11.)+.32*cos(f*4.+u*8.));
    col+=vec3(.55,.77,.83)*smoothstep(.64,.89,-f)*(.29+u);
    return mix(c,col,ink(abs(v)-w)*(1.-smoothstep(.88,1.,u)));
}
vec3 eyeBall(vec3 c,vec2 e){
    e/=.088;
    float r=length(e);
    if(r>1.42)return c;
    float a=r<.01?0.:atan(e.y,e.x);
    float fibers=grain(vec2(5.*r,a*44.));
    vec3 iris=mix(vec3(.18,.052,.009),vec3(.63,.47,.21),fibers);
    iris*= (.08+.79*sq(sat(.35-e.y)))*smoothstep(.55,.66,r+.081*(fibers-.5))* (1.-smoothstep(.79,.91,r));
    vec3 col=vec3(.001,.0015,.003)+iris;
    col+=vec3(.045,.09,.12)*bell((r-1.08)*11.)*sat(.44+e.y);
    col+=vec3(.029,.052,.073)*bell((e.y-.38+.3*e.x*e.x)*4.)*bell(e.x*1.6);
    col+=vec3(3.,4.,5.)*bell(length((e-vec2(-.28,.41))*vec2(10.,19.)));
    col+=vec3(.68,.9,1.)*bell(length(e-vec2(.06,.47))*18.);
    return mix(c*.57,col,1.-smoothstep(1.13,1.39,r));
}
vec3 fish(vec2 uv){
    vec3 c=water(uv);
    vec3 p=vec3(rot2(.066)*(uv-vec2(.032*sin(t)-.074,.026*cos(t)+.036)),0);
    float k=stroke*sin(t-.56*p.x)*smoothstep(-1.32,.44,p.x);
    vec2 q=domBend(p,k).xy;
#if DEBUG_MODE == 1
    // Rest-coordinate grid over the deformed plane.
    return vec3(.04)+.62*smoothstep(.94,1.,cos(40.*q.y))*vec3(.1,.8,1.)
                    +.47*smoothstep(.94,1.,cos(40.*q.x));
#endif
    c=fan(c,q-vec2(-.33,.15),.8,.69,vec2(1.12,.62),2.,0.);
    c=fan(c,(q-vec2(-.71,-.13))*vec2(1,-1),.80,.69,vec2(1.43,.58),4.,0.);
    c=fan(c,q-vec2(.32,.0),0.,1.46,vec2(1.12,.77),1.,0.);
    c=ribbon(ribbon(c,q,1.),q,0.);
    q.y-=.028*bell((q.x+1.32)*17.)*bell((q.y-.12)*9.);
    float u=(q.x+1.37)/1.96;
    float mid=.118*exp(-u*10.)+.045*sin(4.*u);
    float h=.363*sqrt(sat(1.-sq((u-.31)/.31)))* (1.-smoothstep(.25,.31,u));
    h+=.363*smoothstep(.25,.31,u);
    h*=1.-.704*smoothstep(.3,.89,u);
    h*=sqrt(sat(1.-sq(max(0.,u-.89)/.11)));
    float d=max(abs(q.y-mid)-h,max(-u,u-1.));
    if(d<.005){
        float y=clamp((q.y-mid)/max(.001,h),-1.,1.);
        float z=sqrt(max(0.,1.-y*y));
        float nx=-.8*exp(-u*8.)+.25*sin(3.*u);
        vec3 n=normalize(vec3(nx,y,z));
        float pores=grain(q*154.);
        float cloud=grain(q*8.+pores*.12);
        float light=sat(dot(n,normalize(vec3(-.42,.85,.34))));
        // Arc-shaped overlapping scale rows follow the lateral line
        vec2 st=vec2(17.*q.x+.84*y*y,6.7*y*sqrt(h/.36));
        st.y+=.1*sin(st.x*.72)+.003*pores;
        st.x+=.5*mod(floor(st.y),2.);
        float v=fract(st.y)-.5;
        st.x+=1.38*v*v;
        vec2 id=floor(st);
        float f=fract(st.x),rnd=hash12(id);
        float plate=smoothstep(.04,.52,f)*(1.-smoothstep(.34,.54,abs(v)));
        float spec=bell((f-.74+.41*v+.4*(rnd-.5))*4.)*bell((v+.09)*3.);
        float shine=sq(sat(.7*y+.46+.22*sin(st.x*.19)+.44*(rnd-.5)));
        vec3 metal=mix(vec3(.004,.08,.16),vec3(.19,.92,.76),sat(.2+cloud+.32*y-.5*rnd));
        vec3 scales=metal*(plate*.32+spec*1.42)*(.15+shine*2.)*(.26+pores)*(.26+rnd);
        scales+=vec3(.93,.55,.21)*spec*shine*smoothstep(.76,.95,rnd);
        float gill=q.x+.857+.27*sq(y-.08)+.015*sin(5.*y+t)+.008*(pores-.5);
        float line=gill+.048+.016*cos(9.*y);
        vec3 skin=vec3(.009,.011,.023)+vec3(.095,.009,.007)*sq(cloud);
        skin*=.32+light;
        skin+=scales*smoothstep(.004,.1,gill+.048*(pores-.5));
        skin+=vec3(.011,.19,.28)*smoothstep(.48,.81,pores+.42*(cloud-.53))*light;
        skin*=1.-.83*bell((gill-.009)*66.);
        skin+=vec3(.075,.19,.21)*bell(line*98.)*(.1+pores)*sat(.68-y)*smoothstep(-1.,-.54,y);
        skin+=vec3(.42,.71,.93)*pow(light,12.)*(.07+.68*sq(pores));
        skin+=vec3(.54,.84,1.)*pow(1.-z,3.)*sat(y)*(.4+pores);
        // Upturned jaw and nostril
        float mouth=q.y-.108+.44*(q.x+1.37)-1.8*sq(q.x+1.37);
        float jaw=1.-smoothstep(-1.26,-1.18,q.x);
        skin*=1.-jaw*.98*bell(mouth*101.);
        skin+=vec3(.42,.19,.13)*jaw*bell((mouth+.022)*71.)*(.1+pores);
        skin*=1.-.95*bell(length(q-vec2(-1.267,.174))*69.);
        skin+=vec3(.38,.19,.12)*bell((mouth-.015)*106.)*jaw*pores;
        skin+=vec3(.141,.124,.082)*bell((gill+.011)*136.)*pores;
        skin+=vec3(.19,.08,.024)*bell((y+.77)*9.)*smoothstep(.08,.23,-gill)*pores;
        skin*=1.-.74*sat(u*6.-4.85);
        skin*=1.-.56*bell(length((q-vec2(-.68,-.13))*vec2(4.4,11.)));
        skin=eyeBall(skin,q-vec2(-1.105,.112));
        c=mix(c,skin,ink(d));
    }
    c=fan(c,(q-vec2(-.79,-.055))*vec2(1,-1),.4+.19*sin(2.*t),.58,vec2(.48,.32),5.,1.);
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    t=tau*fract(iTime/3.);
    px=1./iResolution.y;
    vec3 c=vec3(0);
    for(int i=0;i<2;i++)for(int j=0;j<2;j++){
        vec2 uv=(2.*fragCoord-iResolution.xy+vec2(i,j)-.5)*px;
        c+=tonemapAgXPunchy(fish(uv)*1.68)*.25;
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
