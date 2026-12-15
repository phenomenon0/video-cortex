#version 300 es
// vec3 sdfAtlasWorldToVoxel(vec3 p, vec3 bMin, vec3 bMax, vec3 gridDims) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-098-sdfAtlasWorldToVoxel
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

// ---- shader-skills library: sdf3d ----
// Maps world position p inside [bMin, bMax] to voxel-center coordinates [0, gridDims - 1]. Clamps to the bounding box so slice-atlas lookups stay inside valid texel centers.
vec3 sdfAtlasWorldToVoxel(vec3 p, vec3 bMin, vec3 bMax, vec3 gridDims) {
    vec3 span = max(bMax - bMin, vec3(1e-6));
    vec3 uvw = clamp((p - bMin) / span, 0.0, 1.0);
    return uvw * max(gridDims - 1.0, vec3(0.0));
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
// Pyrite tide | a virtual lapidary section
// @render time=0.48
const float cycle=6.283185307;
const vec3 boxSize=vec3(1.5,1.5,0.5);
const vec3 grid=vec3(601,601,201);
const float pitch=0.155;
const float lipAngle=0.15;
const float radius=1.32;
const float span=0.3112;
float sat(float x){return clamp(x,0.0,1.0);}
float square(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float polar(vec2 p){return atan(p.y,p.x+1e-7)-lipAngle;}
float softMax(float a,float b,float k){
    return max(a,b)+0.25*k*square(max(1.0-abs(a-b)/k,0.0));
}
// Analytic outer casing. The last chamber ends in an oblique rolled lip.
float casing(vec3 p){
    float a=polar(p.xy);
    a-=cycle*floor((a+cycle-0.38)/cycle);
    float r=length(p.xy);
    float outer=radius*exp(a*pitch);
    float d=1.0;
    for(int i=0;i<3;i++){
        float w=outer*span;
        float u=(outer-r)/w-1.0;
        float ridge=sin(49.0*a+2.7*u+0.9*sin(13.0*a)+1.6*p.z/w);
        float shellD=length(vec2(u*0.976,p.z/w)) - 1.0-0.042*ridge*smoothstep(0.38,1.0,-u);
        if(i==0) shellD=softMax(shellD,2.05*a+0.31*u+0.28*u*u,0.105);
        d=min(d,shellD*w);
        a-=cycle;
        outer*=0.3776;
    }
    // Sediment remains in the umbilicus and between the inner coils.
    return min(d,length(vec3(p.xy,2.1*p.z))-0.427);
}
// Virtual volume. Evaluate only the eight texels touched by this sample.
vec3 mineralVoxel(vec3 id){
    vec3 p=(2.0*id/(grid-1.0)-1.0)*boxSize;
    float r=max(length(p.xy),0.0001);
    float a=polar(p.xy);
    a-=cycle*floor((a+cycle-0.38)/cycle);
    float outer=radius*exp(a*pitch);
    float turns=max(0.0,floor(log(outer/r)/(pitch*cycle)));
    a-=turns*cycle;
    outer=radius*exp(a*pitch);
    float w=outer*span;
    float u=(outer-r)/w-1.0;
    float z=p.z/w;
    float wall=1.0-length(vec2(u,z));
    float phase=a*3.42+0.48*u*u+0.16*u+0.39*z+0.12*sin(4.0*u+a*3.0+3.0*z)+0.09*sin(9.0*a);
    float septum=abs(fract(phase+0.18)-0.5)*0.55;
    float lip=-(2.05*a+0.31*u+0.28*u*u);
    float cavity=min(min(wall,lip),septum)-0.024;
    return vec3(cavity*w,phase,w);
}
vec3 scan(vec3 p){
    vec3 v=sdfAtlasWorldToVoxel(p,-boxSize,boxSize,grid);
    vec3 a=floor(v),b=min(a+1.0,grid-1.0),f=v-a;
    return mix(mix(mix(mineralVoxel(a),mineralVoxel(vec3(b.x,a.yz)),f.x),
                   mix(mineralVoxel(vec3(a.x,b.y,a.z)),mineralVoxel(vec3(b.xy,a.z)),f.x),f.y),
               mix(mix(mineralVoxel(vec3(a.xy,b.z)),mineralVoxel(vec3(b.x,a.y,b.z)),f.x),
                   mix(mineralVoxel(vec3(a.x,b.yz)),mineralVoxel(b),f.x),f.y),f.z);
}
float relief(vec3 p,float cut){
    return softMax(casing(p),p.z-cut,0.018);
}
float stone(vec2 p){
    return 0.48*valueNoise(p)+0.29*valueNoise(p*2.21)+0.15*valueNoise(p*5.18)+0.08*valueNoise(p*11.45);
}
vec3 slate(vec3 p,vec3 l,float cut){
    float sha=1.0;
    float h=0.009;
    for(int i=0;i<35;i++){
        float d=relief(p+l*h,cut);
        sha=min(sha,5.0*d/h);
        h+=clamp(d,0.008,0.09);
        if(h>1.1||sha<0.001)break;
    }
    vec2 q=mat2(0.91,-0.415,0.415,0.91)*p.xy;
    float grain=stone(q*vec2(3.8,9));
    float fissure=abs(sin(q.y*9.0+stone(q*3.4)*3.0+grain*0.42));
    float mica=valueNoise(q*vec2(87,214));
    float ao=sat(2.8*casing(p));
    vec3 rock=mix(vec3(0.009,0.014,0.017),vec3(0.042,0.059,0.063),grain*grain);
    rock*=0.76+0.38*mica;
    rock+=vec3(0.022,0.027,0.027)*bell(fissure*37.0)*grain;
    return rock*(0.065+0.22*ao+sat(sha)*0.88)*(0.5+0.5*ao);
}
// Fractured calcite. Each cell has an individual crystal axis and
// bevelled boundaries, with a second population of smaller crystallites.
vec3 druse(vec2 p,vec3 lamp){
    vec2 cell=floor(p);
    float d=8.0,second=8.0;
    vec2 local=vec2(0),key=cell;
    for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        vec2 id=cell+vec2(x,y);
        vec2 delta=id+0.15+0.7*hash22(id)-p;
        float h=dot(delta,delta);
        if(h<d){second=d;d=h;key=id;local=delta;}
        else second=min(h,second);
    }
    vec2 axis=hash22(key+83.0)-0.5;
    float a=atan(local.y,local.x+1e-6);
    float facet=floor((a+axis.x*3.0)*0.955)*1.0472-axis.x*3.0;
    vec2 plane=vec2(cos(facet),sin(facet));
    vec3 n=normalize(vec3(1.6*axis-0.51*plane,1.0));
    float bevel=smoothstep(0.0,0.17,second-d);
    float bright=pow(sat(dot(n,lamp)),48.0);
    return vec3(0.115,0.25,0.30)*(0.075+0.84*sat(dot(n,normalize(vec3(-1,1,0.3)))))*bevel
         +vec3(1.4,1.1,0.72)*(bright*2.7+0.17*(1.0-bevel)*sat(axis.y));
}
vec3 photo(vec2 uv,float t){
    vec3 rd=normalize(vec3(0,0.83,-1));
    float cut=-0.024+0.021*cos(t);
    vec3 p=vec3(uv.x+0.25,uv.y*1.3-0.18-0.83*cut,cut);
    vec3 l=normalize(vec3(-0.8+0.4*sin(t),0.85,0.77));
    float h=0.0;
    for(int i=0;i<85;i++){
        h=relief(p,cut);
        if(h<0.00032||p.z< -0.403)break;
        p+=rd*h*0.53;
    }
    if(p.z< -0.403||h>0.001){
        return slate(p+rd*((-0.403-p.z)/rd.z),l,cut);
    }
    vec2 e=vec2(0.002,0);
    vec3 n=normalize(vec3(relief(p+e.xyy,cut)-relief(p-e.xyy,cut),
        relief(p+e.yxy,cut)-relief(p-e.yxy,cut),relief(p+e.yyx,cut)-relief(p-e.yyx,cut)));
    float face=smoothstep(0.82,0.999,n.z);
    vec3 v=scan(p);
    float grain=stone(p.xy*12.0);
    float chip=valueNoise(p.xy*194.0);
    float frost=valueNoise(p.xy*77.0);
    float d=v.x+(grain-0.5)*0.017+(frost-0.5)*0.003;
    float inside=smoothstep(-0.001,0.003,d);
    float id=floor(v.y+0.68);
    float seed=hash12(vec2(id,4));
    float band=d*330.0+grain*6.0;
    float lines=0.5+0.32*sin(band)+0.18*sin(2.15*band+frost);
    vec3 amber=mix(vec3(0.032,0.005,0.002),vec3(0.85,0.26,0.033),
         sat(grain*1.65-0.46+0.28*lines+0.4*(seed-0.5)));
    vec3 quartz=mix(vec3(0.009,0.023,0.033),vec3(0.38,0.54,0.52),square(grain)*lines);
    vec3 core=mix(amber,quartz,smoothstep(0.54,0.68,seed));
    core*=0.32+0.68*smoothstep(0.002,0.017,d);
    core+=vec3(0.48,0.26,0.082)*bell((d-0.008)*425.0);
    vec3 pearl=mix(vec3(0.29,0.101,0.027),vec3(1.23,1.03,0.68),sat(1.6*grain-0.29+0.29*chip));
    vec3 body=mix(pearl,core,inside);
    body=mix(vec3(0.22,0.083,0.027)*(0.24+grain+chip*0.45),body,face);
    float ao=sat((p.z+0.403)*3.2);
    float diffuse=max(dot(l,n),0.0);
    vec3 col=body*(vec3(0.19,0.21,0.25)+vec3(1.58,1.32,1.15)*diffuse)*ao;
    // Variations in polish break up the reflected strip near the calcite veins.
    vec2 slope=vec2(valueNoise(p.xy*56.0),valueNoise(p.xy*72.0+33.0))-0.5;
    n=normalize(n+vec3(slope,0.0)*(0.055+0.14*(1.0-inside)+0.2*(1.0-face)));
    vec3 refl=reflect(rd,n);
    float spec=dot(refl,l);
    col+=vec3(1.0,0.81,0.52)*3.0*pow(sat(spec),54.0);
    float strip=p.x+0.43*p.y+0.65*sin(t)+0.68*refl.x;
    col+=vec3(0.89,0.94,1.0)*face*(0.17*bell(strip*7.5)+0.038*bell(strip*1.9)+0.075*bell((strip+0.2)*45.0));
    vec3 halfVec=normalize(l-rd);
    float pocket=smoothstep(0.57,0.63,seed)*face;
    float depth=d-0.021-0.013*grain;
    vec2 crystalPos=p.xy+vec2(0.0,0.012*smoothstep(-0.006,0.021,depth));
    vec3 crystals=druse(mat2(26,-14,14,26)*crystalPos,halfVec)*0.78+druse(crystalPos*84.0,halfVec)*0.28;
    float rim=smoothstep(0.0,0.026,depth);
    // Occlusion by the upstream edge of the chamber.
    float clear=scan(p+vec3(l.xy*0.022,0.0)).x;
    crystals*=(0.07+rim)*(0.15+0.9*smoothstep(0.015,0.055,clear));
    crystals*=mix(vec3(0.36,0.59,0.8),vec3(1.3,1.2,1.0),smoothstep(0.26,0.69,grain));
    col=mix(col,crystals,pocket*smoothstep(-0.005,0.004,depth));
    col+=vec3(1.0,0.87,0.52)*pocket*bell((depth+0.006)*290.0)*frost;
    col+=vec3(0.78,0.42,0.17)*pow(sat(dot(refl,normalize(vec3(0.5,-0.72,0.42)))),9.0);
    vec3 bounce=normalize(vec3(-0.84,-0.58,0.07));
    float ridges=0.4+0.6*stone(vec2(polar(p.xy)*65.0,p.z*7.0));
    col+=vec3(0.29,0.17,0.075)*(1.0-face)*ao*ridges*sat(dot(bounce,n));
    col+=vec3(0.31,0.47,0.59)*pow(sat(dot(refl,bounce)),19.0)*ao;
    col+=vec3(0.005,0.009,0.011)*(1.0-face)*ao;
    return col;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 jitter=vec2(i%2,i/2)-0.5;
        c+=0.25*photo((uv+jitter/iResolution.y)*0.91,cycle*fract(iTime/3.0));
    }
    fragColor=vec4(linearToSrgb(tonemapAgXPunchy(c*1.38*exp(-0.35*dot(uv,uv))))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
