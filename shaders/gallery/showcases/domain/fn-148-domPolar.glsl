#version 300 es
// vec2 domPolar(vec2 p, float n) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/domain/fn-148-domPolar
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
// Papaver — first light after rain
// @render time=1.2
#define DEBUG_MODE 0

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;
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

// ---- shader-skills library: domain ----
// Polar repetition into n sectors around the origin. Returns the point rotated into the sector centered on +X. Single evaluation: exact for shapes symmetric about their sector's center line. For asymmetric or per-sector-varying shapes, evaluate this sector and its neighbor and take the min (see references/sdf-library-guide.md).
vec2 domPolar(vec2 p, float n) {
    if (dot(p, p) < 1e-20) return p;
    float sector = TAU / n;
    float id = floor(atan(p.y, p.x) / sector + 0.5);
    return rot2(-id * sector) * p;
}
// Neighbor-checked polar repetition: ids (in [0, n)) of the sector holding p and of the adjacent sector p leans toward. Evaluate the shape in both with domPolarSector and take the min. Use it when sectors vary (per-id length, tilt, color) or are asymmetric. It covers shapes of similar size that stay inside their own sector; a shape that reaches across its neighbor needs a wider search.
vec2 domPolarPair(vec2 p, float n) {
    if (dot(p, p) < 1e-20) return vec2(0.0, 1.0);
    float sector = TAU / n;
    float a = atan(p.y, p.x) / sector;
    float id = floor(a + 0.5);
    return mod(vec2(id, id + ((a >= id) ? 1.0 : -1.0)), n);
}
// Rotate p into the frame of polar sector id (its center line on +X). domPolarSector(p, domPolarId(p, n), n) equals domPolar(p, n).
vec2 domPolarSector(vec2 p, float id, float n) { return rot2(-id * TAU / n) * p; }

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
const float RAYS=13.;
const float WIND=.054;
const vec2 SUN=vec2(-.8,.6);
float bell(float d){return exp(-d*d);}
float cover(float x,float px){return 1.-smoothstep(-px,px,x);}
vec3 meadow(vec2 p){
    vec2 uv=rot2(-.42)*p+.24*vec2(valueNoise(p*2.),valueNoise(p*1.3));
    float m=.6*valueNoise(uv*vec2(4.,.95))+.4*valueNoise(uv*vec2(6.,3.5));
    float sun=bell(length(p-vec2(-1.43,.97))*.77);
    vec3 col=mix(vec3(.001,.005,.008),vec3(.051,.124,.067),m*m);
    col+=sun*vec3(.44,.45,.15)*m;
    for(int i=0;i<55;i++){
        vec3 h=hash32(vec2(float(i),12.));
        vec2 v=p-(h.xy-.5)*vec2(4.,2.6);
        float d=length(v);
        col+=vec3(.67,.59,.26)*cover(d-.157*h.z,.025+.04*h.x)*h.z*h.z*(sun+.036)*.57;
    }
    // A defocused second bloom, beyond the plane of focus.
    vec2 farP=rot2(-.32)*(p-vec2(1.355,.28));
    float stalk=p.x-1.355+.26*(p.y-.28);
    col+=vec3(.042,.065,.009)*bell(stalk/.083)*cover(p.y-.22,.12);
    float silhouette=length(farP*vec2(1.,1.78))+.14*(valueNoise(farP*6.)-.5);
    col=mix(col,vec3(.29,.019,.008)*(.81+farP.y),.8*cover(silhouette-.272,.137));
    return col;
}
// Dome in tangent coordinates. Warm focus opposite the sky reflection.
vec3 dew(vec3 c,vec2 p,float px,float angle){
    vec3 seed=hash32(floor(p));
    float size=.046+.21*pow(seed.z,5.);
    vec2 v=(fract(p)-.5+(seed.xy-.5)*.41)/size;
    v=rot2(-angle)*v;
    float d=length(v);
    float aa=px/size;
    vec3 dry=c;
    c*=1.-.52*bell(length(v+.43*SUN)/.82);
    float z=sqrt(max(0.,1.-d*d));
    vec3 l=c*(.43+.53*z+3.4*bell(length(v+.55*SUN)/.37));
    l+=vec3(.55,.68,.89)*(.46*pow(1.-z,2.)+.24*bell(length(v-.59*SUN)/.49));
    l+=7.*bell(length(v-.54*SUN)/(.13+aa*.36))/(1.+aa*5.);
    return mix(dry,mix(c,l,cover(d-1.,aa)),smoothstep(.37,.74,seed.x)*cover(d-1.27,.28));
}
vec3 flower(vec2 p,float t,float px,vec3 bg){
    // Composite six crinkled membranes from back to front. The noise's
    // two partial derivatives tilt the surface along and across each vein.
    float r=length(p);
    vec3 col=vec3(0.);
    float alpha=0.;
    for(int i=0;i<6;i++){
        float k=float(i);
        float angle=k*2.39996+.36+WIND*sin(t+k)*r;
        vec2 q=rot2(angle)*p;
        float a=atan(q.y,max(.00001,q.x));
        if(q.x<0. || abs(a)>1.49)continue;
        float u=a+.036*sin(8.*r+3.*a+k)+.065*(valueNoise(q*4.)-.5);
        vec2 st=vec2(u+4.*k,r);
        vec3 big=valueNoiseD(st*vec2(6.,2.6));
        vec3 mid=valueNoiseD(st*vec2(23.,4.7));
        vec3 fine=valueNoiseD(st*vec2(66.,11.));
        float folds=big.x+.34*mid.x+.13*fine.x-.73;
        float size=1.04-.038*k+.036*sin(t+k);
        float edge=size*(1.03-.485*a*a+.148*folds+.048*sin(5.*a+k))+.018*(valueNoise(q*62.)-.5);
        float d=r-edge;
        col*=1.-.86*cover(d-.055,.078);
        if(d>px)continue;
        vec2 axis=p/max(r,.001);
        float crossSlope=.68*big.y+.38*mid.y+.18*fine.y;
        float pitch=.59*sin(r*6.+k)+.5*big.z+.8*bell(d/.052)+.17*sin(t+k);
        vec3 N=normalize(vec3(-axis*pitch-vec2(-axis.y,axis.x)*crossSlope,1.));
        float sun=dot(N,vec3(SUN,.0));
        float through=smoothstep(-.92,.78,dot(p,SUN)+.35*folds);
        float grain=valueNoise(st*vec2(166.,29.));
        float cells=valueNoise(q*183.);
        float vein=bell((grain-.23)*7.);
        float pigment=(.69+.29*cells+.22*grain-.19*vein);
        float base=smoothstep(.21,.45,r+.095*folds+.023*grain);
        vec3 red=mix(vec3(.012,.003,.009),vec3(1.,.012,.009),base);
        float light=(.19+max(.0,sun+.16)*.85+through*(.42+.77*big.x))*(.64+.69*big.x);
        vec3 c=red*light*pigment;
        c+=vec3(1.,.115,.007)*through*through*max(.0,light-.35)*.76*pigment;
        c+=vec3(.19,.13,.15)*pow(max(.0,dot(N,normalize(vec3(SUN,.72)))),12.)*cells;
        c+=vec3(.78,.24,.09)*bell(d/.005)*(.19+.62*through);
        c=mix(c,dew(c,q*5.+k,px*5.,angle),cover(d+.063,.058));
        float opacity=cover(d,px);
        col=mix(col,c,opacity);
        alpha+=opacity*(1.-alpha);
    }
    col=mix(bg,col,alpha);
    col*=.09+.91*smoothstep(.19,.49,length(p+.055*SUN));
    // Two candidates per row so a wind-bent filament may cross the seam.
    for(int j=0;j<4;j++){
        float k=float(j);
        float count=39.-4.*k;
        vec2 pos=rot2(.21*k)*p;
        vec2 ids=domPolarPair(pos,count);
        vec2 folded=domPolar(pos,count);
        for(int h=0;h<2;h++){
            float id=ids[h];
            vec3 seed=hash32(vec2(id,k+8.));
            vec2 q=h==0?folded:domPolarSector(pos,id,count);
            float tip=.393-.049*k+.062*(seed.x-.5)+.012*sin(2.*t+k+seed.z);
            float bend=.022*(seed.y-.5)+.008*sin(t+k+seed.x);
            q.y-=bend*smoothstep(.13,tip,q.x);
            float stem=length(q-vec2(clamp(q.x,.12,tip),0.));
            vec2 v=rot2((seed.z-.5)*1.24)*(q-vec2(tip,0.));
            vec2 b=v/vec2(.023+.009*seed.y,.009+.005*seed.x);
            float anther=length(b);
            col*=1.-.72*cover(anther-1.25,.8);
            col=mix(col,vec3(.095,.043,.067)*(.39+bell((q.y-.002)/.002)),cover(stem-.004,px));
            float gran=valueNoise(v*143.+id);
            float glint=bell((abs(b.y)-.48)*3.);
            vec3 pollen=vec3(.018,.009,.026)+vec3(.19,.14,.24)*glint*gran*(.28+seed.y);
            pollen+=vec3(.33,.21,.095)*smoothstep(.72,.94,gran);
            col=mix(col,pollen,cover(anther-1.,px*79.));
        }
    }
    col*=1.-.89*cover(length(p+.032*SUN)-.185,.039);
    vec2 crown=p+vec2(.013,-.018);
    crown*=1.+.05*(valueNoise(crown*22.)-.5);
    r=length(crown);
    // One symmetric channel and its two pollen rails form the entire disk.
    vec2 q=domPolar(crown,RAYS);
    float rib=length(q-vec2(clamp(q.x,.009,.158),0.));
    float rad=.169+.015*cos(q.y*71.);
    float shade=.58+dot(crown,SUN)*2.89-.23*smoothstep(.127,.19,r);
    float flute=bell((abs(q.y)-.018)/.012);
    shade=.139+max(0.,shade)*(1.-.48*flute);
    float pollen=valueNoise(crown*178.);
    vec3 cap=vec3(.26,.32,.068)*shade*(.59+.42*pollen)*(.34+.66*bell(q.y/.026));
    col=mix(col,cap,cover(r-rad,px));
    vec3 ridge=vec3(.95,.69,.22)*(.52+.78*pollen)*(.41+.84*shade);
    ridge*=.29+.61*bell((abs(q.y)-.006)/.004);
    col=mix(col,ridge,cover(rib-.011-.005*pollen,px));
    col*=1.-.63*bell(r/.021);
    if(DEBUG_MODE==5)return vec3(cover(rib-.014,px));
    return col;
}
vec3 exposure(vec2 uv,float t,float px){
    vec2 sway=vec2(.19+.062*sin(t),.014*cos(t));
    vec2 p=rot2(.23+.032*sin(t))*(uv+sway);
    p*=vec2(.865,1.25+.031*cos(t));
    vec3 field=meadow(uv+.009*sin(t));
    // The stem pivots less at its base than at the calyx.
    float stem=uv.x+.19+.062*sin(t)*(1.+.55*uv.y)+.52*uv.y-.19*uv.y*uv.y;
    float hair=valueNoise(vec2(uv.y*94.,stem*28.));
    vec3 green=vec3(.091,.124,.013)*(.19+bell((stem+.026)/.022))*(.64+.4*hair);
    green+=vec3(.21,.19,.05)*bell((stem+.048)/.011)*hair;
    field=mix(field,green*smoothstep(.36,.96,-uv.y),cover(abs(stem)-.043-.015*hair,.012)*cover(uv.y,.05));
    vec3 c=flower(p,t,px,field);
    return tonemapAgXPunchy(c*(1.04-.095*dot(uv,uv)));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    float t=TAU*fract(iTime/3.);
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=rot2(float(i)*1.57079633)*vec2(.75,.25);
        c+=.25*exposure(uv+offset/iResolution.y,t,1.28/iResolution.y);
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
