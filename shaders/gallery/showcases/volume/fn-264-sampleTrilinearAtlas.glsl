#version 300 es
// float sampleTrilinearAtlas(sampler2D atlas, vec3 p, vec3 boxMin, vec3 boxMax, ivec3 cellDims, int slicesPerRow) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-264-sampleTrilinearAtlas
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
// @render time=0.18
// A procedural texel adapter for the unbound channel. Remove the fetch macro
// for a real 36 x 18 red-channel texture in the same tile layout.
// November • canopy light volume, 4 tiles per row, 9x9 nodes per tile
#define KEY(q) (uint((q).x)*1597334677u+uint((q).y)*3812015801u+137u)
#define texelFetch(s,q,l) vec4(float((KEY(q)^(KEY(q)>>16))*2246822519u)*2.3283064e-10)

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

// ---- shader-skills library: volume ----
// Map a 3D lattice index idx in [0, dims - 1] to a 2D texture coordinate packed with slicesPerRow z-slices per row.
ivec2 atlasCoord3D(ivec3 idx, ivec3 dims, int slicesPerRow) {
    ivec3 c = clamp(idx, ivec3(0), dims - 1);
    int sx = c.z % slicesPerRow;
    int sy = c.z / slicesPerRow;
    return ivec2(sx * dims.x + c.x, sy * dims.y + c.y);
}
// Sample a trilinearly interpolated scalar density field from a 2D atlas storing (cellDims + 1) lattice nodes in .r. Clamping cell indices to [minCell, maxCell] keeps all 8 corners inside the brick's +1-padded sample block.
float sampleTrilinearAtlas(sampler2D atlas, vec3 p, vec3 boxMin, vec3 boxMax, ivec3 cellDims,
                           int slicesPerRow, ivec3 minCell, ivec3 maxCell) {
    vec3 u = clamp((p - boxMin) / max(boxMax - boxMin, vec3(1e-6)), vec3(0.0), vec3(1.0)) * vec3(cellDims);
    ivec3 c = clamp(ivec3(floor(u)), minCell, maxCell);
    vec3 f = clamp(u - vec3(c), vec3(0.0), vec3(1.0));
    ivec3 sampleDims = cellDims + 1;
    float c000 = texelFetch(atlas, atlasCoord3D(c + ivec3(0, 0, 0), sampleDims, slicesPerRow), 0).r;
    float c100 = texelFetch(atlas, atlasCoord3D(c + ivec3(1, 0, 0), sampleDims, slicesPerRow), 0).r;
    float c010 = texelFetch(atlas, atlasCoord3D(c + ivec3(0, 1, 0), sampleDims, slicesPerRow), 0).r;
    float c110 = texelFetch(atlas, atlasCoord3D(c + ivec3(1, 1, 0), sampleDims, slicesPerRow), 0).r;
    float c001 = texelFetch(atlas, atlasCoord3D(c + ivec3(0, 0, 1), sampleDims, slicesPerRow), 0).r;
    float c101 = texelFetch(atlas, atlasCoord3D(c + ivec3(1, 0, 1), sampleDims, slicesPerRow), 0).r;
    float c011 = texelFetch(atlas, atlasCoord3D(c + ivec3(0, 1, 1), sampleDims, slicesPerRow), 0).r;
    float c111 = texelFetch(atlas, atlasCoord3D(c + ivec3(1, 1, 1), sampleDims, slicesPerRow), 0).r;
    float x00 = mix(c000, c100, f.x);
    float x10 = mix(c010, c110, f.x);
    float x01 = mix(c001, c101, f.x);
    float x11 = mix(c011, c111, f.x);
    return mix(mix(x00, x10, f.y), mix(x01, x11, f.y), f.z);
}
float sampleTrilinearAtlas(sampler2D atlas, vec3 p, vec3 boxMin, vec3 boxMax, ivec3 cellDims, int slicesPerRow) {
    return sampleTrilinearAtlas(atlas, p, boxMin, boxMax, cellDims, slicesPerRow, ivec3(0), cellDims - 1);
}

// ---- shader ----
const float cycle=6.2831853;
#undef texelFetch
float lightField(vec2 p,float t){
    vec3 x=vec3(.37*p+.08*vec2(cos(t),sin(t)),.25*p.y+.43*sin(t+.5));
    float v=sampleTrilinearAtlas(iChannel0,x,vec3(-1),vec3(1),ivec3(8,8,7),4);
    return smoothstep(.23,.72,v);
}
float cell(vec2 p){
    vec2 a=vec2(9);
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 k=floor(p)+vec2(i,j),q=k+.1+.8*hash22(k)-p;
        float d=dot(q,q);
        a=vec2(min(d,a.x),min(a.y,max(d,a.x)));
    }
    return sqrt(a.y)-sqrt(a.x);
}
// Surface height, vascular tissue and distance from midrib in leaf coordinates.
vec3 tissue(vec2 p){
    float x=p.x;
    float y=p.y+.15-.23*x-.06*sin(2.5*x)+.004*(valueNoise(17.*p)-.5);
    float w=.033-.01*x;
    float m=y/w;
    float f=x-.94*abs(y)-.37*y*y+.028*valueNoise(p*5.)+.005*valueNoise(p*37.);
    float s=1.54*f+.095*sin(f*4.3)+.061*sin(6.*x+3.*y)+step(y,0.)*.46;
    float r=abs(fract(s)-.5);
    float a=r/(.021-.009*min(abs(y),1.));
    float net=cell(vec2((f+.18*y)*9.,y*9.)+.39*valueNoise(p*17.));
    float cap=cell(p*42.+.28*valueNoise(p*69.));
    float stem=exp(-m*m);
    float vein=exp(-a*a);
    float lattice=exp(-net*18.);
    float threads=exp(-cap*7.);
    float h=.039*stem+.013*vein+.0022*lattice+.0008*threads;
    h+=.013*sin(r*6.)+.003*valueNoise(29.*p)+.0012*valueNoise(p*122.);
    return vec3(h,max(stem,.81*vein)+.36*lattice+.17*threads,y);
}
vec3 leaf(vec2 p,float sun){
    vec3 g=tissue(p);
    float e=.003;
    vec3 n=normalize(vec3(g.x-tissue(p+vec2(e,0)).x,g.x-tissue(p+vec2(0,e)).x,e));
    vec3 L=normalize(vec3(-.62,.74,.47));
    float m=valueNoise(p*2.7)+.37*valueNoise(p*9.)+.15*valueNoise(p*43.);
    float speck=valueNoise(112.*p);
    vec3 pigment=mix(vec3(.116,.0016,.006),vec3(.71,.048,.003),smoothstep(.31,1.18,m+.3*g.z));
    pigment=mix(pigment,vec3(1.,.32,.022),clamp(g.y,0.,1.));
    pigment*=.74+.44*speck;
    float shadow=smoothstep(-.062,-.012,g.z)* (1.-smoothstep(-.012,.009,g.z));
    float diffuse=max(0.,dot(n,L));
    vec3 c=pigment*(.18+sun*1.75)*(.39+.96*diffuse)*(1.-.63*shadow);
    c+=vec3(.17,.236,.3)*(.07+.93*sun)*pow(max(0.,dot(n,normalize(L+vec3(0,0,1)))),18.)*(.23+.77*speck);
    return c;
}
float attenuation;
void bead(vec2 q,float r,inout vec3 b){
    vec2 u=q/r;
    u.y*=1.1;
    u.x+=.075*u.y*u.y+.035*sin(4.*u.y);
    u*=1.+.018*sin(4.*u.x+3.*u.y);
    float shadowD=length(u-vec2(.29,-.33));
    attenuation*= (1.-.75*exp(-abs(length(u)-1.)*12.))*
                  mix(.25,1.,smoothstep(.67,1.38,shadowD));
    if(length(u)<length(b.xy))b=vec3(u,r);
}
vec3 garden(vec2 p,float t){
    vec3 c=mix(vec3(.004,.015,.024),vec3(.14,.32,.29),valueNoise(2.5*p)*valueNoise(3.9*p+4.));
    for(int i=0;i<32;i++){
        vec2 id=vec2(i,17);
        vec2 v=hash22(id)*vec2(4.,1.3)-vec2(2.,.14);
        float r=.035+.18*hash12(id);
        float d=length(p-v-.023*sin(t+v*4.))/r;
        c+=mix(vec3(.12,.35,.34),vec3(1.,.61,.16),pow(hash12(id+45.),4.))*(1.-smoothstep(.76,1.27,d))*(.17+.19*d)*hash12(id+2.);
    }
    return c;
}
vec3 wet(vec3 b,vec2 p,float sun,float t){
    vec2 u=b.xy;
    float d=length(u);
    vec3 dry=leaf(p,sun)*attenuation;
    if(d>1.05)return dry;
    float z=sqrt(max(.0,1.-d*d));
    vec3 N=normalize(vec3(u,z+.08));
    vec3 R=reflect(vec3(0,0,-1),N);
    vec3 T=refract(vec3(0,0,-1),N,.751);
    vec2 hit=p+b.z*z*T.xy/(-T.z);
    vec3 c=leaf(hit,sun)*(.26+.52*smoothstep(-.2,.8,dot(u,vec2(.6,-.8))));
    // Warm transmitted arc opposite the sky opening.
    float focus=exp(-84.*pow(abs(d-.74),2.))*smoothstep(.34,.88,dot(u/max(.01,d),vec2(.6,-.8)));
    c+=vec3(2.5,.64,.05)*focus*(.22+sun);
    c*=smoothstep(.01,.47,z);
    R.xy+=.07*p+.024*vec2(sin(t),cos(t));
    float sky=R.y+.32*R.z+.28*valueNoise(R.xy*6.+.05*sin(t))+.13*valueNoise(R*19.);
    vec3 env=mix(vec3(.018,.025,.022),vec3(1.1,2.,2.55),smoothstep(.41,.49,sky));
    env*=.14+1.4*valueNoise(R*3.);
    env*=.26+.74*smoothstep(.25,.74,valueNoise(R*8.+1.));
    env+=vec3(2.,3.,3.5)*smoothstep(.84,1.,sky);
    env+=vec3(1.,.73,.45)*3.*smoothstep(.77,.96,valueNoise(14.*R))*smoothstep(.28,.66,sky);
    float glint=length(R-normalize(vec3(-.49+.06*sin(t),.65,.58)));
    c+=env*(.042+.84*pow(1.-N.z,4.))+.08*env*smoothstep(.6,1.,sky);
    c+=vec3(1.,.87,.62)*(.48+sun)*(11.*exp(-370.*glint*glint)+.65*exp(-28.*glint*glint));
    return mix(c,dry,smoothstep(.99-.003/b.z,1.+.003/b.z,d));
}
vec3 scene(vec2 uv,float t){
    vec2 p=uv+.018*vec2(cos(t),sin(t));
    float edge=.74+.26*p.x-.116*p.x*p.x+.024*sin(21.*p.x)+.009*valueNoise(69.*p);
    float mask=smoothstep(-.006,.006,edge-p.y);
    vec3 bg=garden(uv,t);
    if(mask==0.)return bg;
    float sun=lightField(p,t);
    attenuation=1.;
    vec3 b=vec3(10.,10.,1.);
    bead(p-vec2(-.25+.005*sin(t),.086),.383+.002*sin(2.*t),b);
    bead(p-vec2(.75,.014),.173,b);
    bead(p-vec2(.97,-.122),.051,b);
    bead(p-vec2(.585,-.19),.036,b);
    bead(p-vec2(-.91,-.264),.108,b);
    bead(p-vec2(-1.081,-.19),.045,b);
    bead(p-vec2(.376,.35),.072,b);
    bead(p-vec2(.27,.298),.026,b);
    vec3 c=wet(b,p,sun,t);
    c+=vec3(.95,.32,.08)*exp(-abs(edge-p.y)*60.);
    return mix(bg,c,mask);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    float t=cycle*fract(iTime/3.);
    vec3 col=vec3(0);
    // Focus band across the midrib. Deterministic aperture samples.
    float blur=.012*smoothstep(.38,1.17,abs(uv.y-.22*uv.x)+.19*abs(uv.x));
    for(int i=0;i<20;i++){
        float a=2.399963*float(i);
        vec2 o=sqrt((float(i)+.5)/20.)*vec2(cos(a),sin(a));
        col+=scene(uv+o*(1.19/iResolution.y+blur),t)/20.;
    }
    col*=1.26*exp(-.33*dot(uv,uv));
    col=col/(1.+col*.69);
    fragColor=vec4(linearToSrgb(col),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
