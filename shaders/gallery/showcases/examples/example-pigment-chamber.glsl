#version 300 es
// Pigment Chamber | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/examples/example-pigment-chamber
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
// A warm ceiling panel lights a plaster sphere in a blue and terracotta room.
// @render time=2.0
// @variant DEBUG_MODE=6
#define DEBUG_MODE 0 // 6 direct, left and right bounce contributions

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float PI  = 3.14159265358979;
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

// ---- shader-skills library: intersect ----
// Ray vs sphere centered at c with radius r. Returns vec2(tNear, tFar), or vec2(-1) on a miss. Uses the precision-friendly form that measures from the closest point on the ray.
vec2 iSphere(vec3 ro, vec3 rd, vec3 c, float r) {
    vec3 oc = ro - c;
    float b = dot(oc, rd);
    vec3 qc = oc - b * rd;
    float h = r * r - dot(qc, qc);
    if (h < 0.0) return vec2(-1.0);
    h = sqrt(h);
    return vec2(-b - h, -b + h);
}

// ---- shader-skills library: camera ----
// Camera-to-world matrix looking from ro toward ta, with roll in radians. Columns are (right, up, forward).
mat3 cameraMatrix(vec3 ro, vec3 ta, float roll) {
    vec3 w = normalize(ta - ro);
    vec3 up = vec3(sin(roll), cos(roll), 0.0);
    vec3 u = normalize(cross(w, up));
    vec3 v = cross(u, w);
    return mat3(u, v, w);
}
// Primary ray direction for screen point uv. focal is about 1.5-2.5 for natural framing (see fovToFocal).
vec3 cameraRay(mat3 cam, vec2 uv, float focal) {
    return normalize(cam * vec3(uv, focal));
}

// ---- shader-skills library: shading ----
// Approximate diffuse form factor from a small, oriented patch to a surface point. Both normals point out of their surfaces. Area is in squared world units. The finite area softens near-field error.
float diffusePatchWeight(vec3 point, vec3 normal, vec3 center, vec3 patchNormal, float area) {
    vec3 delta = center - point;
    float distance2 = dot(delta, delta);
    vec3 direction = delta * inversesqrt(max(distance2, 1e-10));
    float coupling = max(dot(normal, direction), 0.0) * max(dot(patchNormal, -direction), 0.0);
    return coupling * max(area, 0.0) / max(PI * distance2 + max(area, 0.0), 1e-10);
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
const float BOUNCE=1.0;
const float PANEL_X=0.15;
const vec3 ORB=vec3(-0.23,-0.39,-0.29);
const float RADIUS=0.60;

// A shallow cylindrical cradle. The angle traversed on its lining gives
// both the centre displacement and the no-slip rotation of the cast.
const float TRACK=3.2;
const float TRACK_Y=ORB.y-RADIUS-.01+TRACK;
const float ROLL=RADIUS-.014;
const vec3 LAMP=vec3(19.0,16.8,14.9);
float clearance(vec3 p){return TRACK-length(p.xy-vec2(ORB.x,TRACK_Y));}
float swing(){return .158*sin(1.64*iTime-2.45);}
vec3 bob(){
    float a=swing();
    return vec3(ORB.x,TRACK_Y,ORB.z)+(TRACK-ROLL)*vec3(sin(a),-cos(a),0);
}
mat2 turn(float a){
    return mat2(cos(a),sin(a),-sin(a),cos(a));
}
vec3 localPoint(vec3 q){
    q.xy=turn(swing()*(TRACK-ROLL)/ROLL)*q.xy;
    q.yz=turn(-.84)*q.yz;
    q.xz=turn(-.38)*q.xz;
    return q;
}
bool clearSegment(vec3 a,vec3 b){
    vec3 delta=b-a;
    float t=clamp(dot(bob()-a,delta)/max(dot(delta,delta),1e-7),0.0,1.0);
    return length(a+t*delta-bob())>ROLL-0.002;
}
// Extend the binary segment test to a finite source. Project its two
// half-edges onto the limb normal at the point of closest approach.
float visibility(vec3 p,vec3 b,vec3 u,vec3 v){
    vec3 d=b-p;
    float t=clamp(dot(bob()-p,d)/max(dot(d,d),1e-7),0.0,1.0);
    vec3 q=p+t*d-bob();
    float r=length(q);
    vec2 width=vec2(dot(q,u),dot(q,v))/max(r,0.001);
    float w=0.002+t*length(width);
    if(abs(r-ROLL)>w+.002) return clearSegment(p,b)?1.0:0.0;
    return smoothstep(-w,w,r-ROLL);
}
vec3 panelLight(vec3 p,vec3 n){
    vec3 sum=vec3(0);
    bool self=distance(p,bob())<RADIUS+0.002 && clearance(p)>.0001;
    for(int i=0;i<4;i++){
        vec3 source=vec3(PANEL_X+0.25*(float(i%2)-0.5),1.29,0.04+0.5*(float(i/2)-0.5));
        float vis=self?1.0:visibility(p,source,vec3(.15,0,0),vec3(0,0,.30));
        sum+=vis*diffusePatchWeight(p,n,source,vec3(0,-1,0),0.125);
    }
    return LAMP*sum;
}
vec3 wallPigment(float side){
    return side<0.0 ? vec3(0.82,0.115,0.034) : vec3(0.028,0.37,0.68);
}
vec3 wallBounce(vec3 p,vec3 n,float side){
    vec3 sum=vec3(0);
    vec3 inward=vec3(-side,0,0);
    bool self=distance(p,bob())<RADIUS+0.002 && clearance(p)>.0001;
    for(int j=0;j<4;j++) for(int i=0;i<4;i++){
        vec3 s=vec3(side*1.4,-1.0+(float(i)+0.5)*2.3/4.0,-1.6+(float(j)+0.5)*3.1/4.0);
        // Reduce the visible area of the bottom strip where the tray rises.
        float visibleArea=clamp(.5+clearance(s)/.575,0.0,1.0);
        float weight=diffusePatchWeight(p,n,s,inward,visibleArea*2.3*3.1/16.0);
        float vis=self?1.0:visibility(p,s,vec3(0,.32,0),vec3(0,0,.43));
        sum+=panelLight(s,inward)*weight*vis;
    }
    return wallPigment(side)*sum;
}

// Profile returns inward displacement, cavity occlusion and mineral tint.
// Five petal fields alternate with paired files of spine bases. All
// distances in a plate are measured along the shell in world units.
vec3 profile(vec3 q){
    vec3 u=localPoint(q);
    float az=atan(u.x,u.z+1e-7);
    az+=.013*sin(3.0*az+u.y*11.0)+.008*sin(9.0*az-5.0*u.y);
    float h=max(length(u.xz),1e-7);
    float lat=atan(h,u.y);
    float arc=RADIUS*lat;
    float bell=sin(lat);
    float a=abs(fract(az*(5.0/TAU)+.5)-.5)*TAU*.2;
    float x=a*RADIUS*bell;
    float y=arc+(.009*sin(az*5.0+lat*12.0)+.006*cos(az*4.0-lat*7.0))*bell;
    float width=(.14+.18*exp(-pow(abs(lat-.72)*2.5,2.0)))*RADIUS*bell;
    float path=x-width;
    float lane=smoothstep(-.007,.007,path);
    float ridge=.5+.5*cos(az*10.0);
    float lift=.009*ridge*bell;
    float fade=smoothstep(.075,.20,arc)*smoothstep(.06,.20,PI*RADIUS-arc);
    // Main tubercles with a toroidal socket and a polished crown.
    float row=y/.078+.11*sin(az*5.0)+.24*cos(y*5.0);
    float growth=.86+.14*sin(27.0*y+az*3.0)*sin(11.0*az+9.0*y);
    float v=(fract(row+.5)-.5)*.078;
    float span=.626*RADIUS*bell-width;
    float radius=min(.033,.37*span)*growth;
    float d=length(vec2(path-.56*span,v))/max(.003,radius);
    float knob=1.0-smoothstep(.0,.79,d);
    float rim=1.0-smoothstep(.01,.21,abs(d-.88));
    float socket=1.0-smoothstep(.52,.80,d);
    float depth=radius*(.51*knob+.089*rim-.076*socket);
    float ao=.48*exp(-abs(d-.65)*8.0);
    // The twin pores follow a narrowing leaf, close to the pole.
    float py=fract(y*35.0+.5+.125*sin(az*10.0))-.5;
    float pore=length(vec2(abs(path)-.010*bell,py/35.0));
    float pit=1.0-smoothstep(.002,.008,pore);
    depth+=.0025*exp(-abs(pore-.009)*450.0)-.006*pit;
    float seam=exp(-abs(path)*150.0);
    float polar=1.0-smoothstep(.028,.056,arc);
    // The smaller secondary bosses sit between the principal rows.
    float minor=length(vec2(path-.19*span,abs(v)-.039));
    float bud=1.0-smoothstep(.001,.012,minor);
    // Finer granules grow in staggered files between the spine bases.
    vec2 grid=vec2(path*38.0,y*40.0);
    grid.x+=.5*mod(floor(grid.y),2.0);
    vec2 tile=fract(grid)-.5;
    vec2 jitter=hash22(floor(grid))-.5;
    float radial=length(tile+.25*jitter);
    float seedling=(1.0-smoothstep(.05,.42,radial))*smoothstep(1.04,1.45,d)
                *smoothstep(.021,.042,abs(path))*smoothstep(.012,.03,min(x,span-path));
    depth+=seedling*(.0038+.003*jitter.x);
    ao+=.12*seedling;
    float suture=exp(-abs(abs(v)-.039)*350.0)*lane;
    depth+=.005*bud-.0014*suture;
    float crown=exp(-abs(arc-.064)*94.0);
    float cut=.030-lift-fade*depth+.026*polar-.008*crown;
    // A narrow dressed running surface maintains tangency throughout the roll.
    float land=smoothstep(.095,.19,abs(q.z))+smoothstep(-.11,.04,u.y-.745*q.z);
    cut=mix(RADIUS-ROLL,cut,min(1.0,land));
    ao+=.2*suture;
    return vec3(cut,fade*(ao+.85*pit+.19*seam)+.98*polar,
                .06+.16*lane+.31*seam+.16*ridge+.2*suture);
}
float field(vec3 q){return length(q)-RADIUS+profile(q).x;}
vec3 normalAt(vec3 q){
    vec2 e=vec2(.0011,0);
    return normalize(vec3(field(q+e.xyy)-field(q-e.xyy),
                          field(q+e.yxy)-field(q-e.yxy),
                          field(q+e.yyx)-field(q-e.yyx)));
}
float shellHit(vec3 ro,vec3 rd,float limit){
    vec2 roots=iSphere(ro,rd,bob(),RADIUS);
    if(roots.x<0.0 || roots.x>limit) return limit;
    float t=roots.x;
    for(int i=0;i<144;i++){
        vec3 q=ro+rd*t-bob();
        float d=field(q);
        if(d<.00036) return t;
        t+=.32*d;
        if(t>min(roots.y,limit)) break;
    }
    return limit;
}
// Plaster microstructure follows each plate. Fast-changing detail is
// confined to the shading normal and never enters the intersection loop.
vec3 chalkSurface(vec3 u,inout vec3 n){
    vec3 v=localPoint(vec3(1,0,0)), w=localPoint(vec3(0,1,0));
    vec3 j=localPoint(vec3(0,0,1));
    float m=gradientNoise(u*12.0)+.5*gradientNoise(u*31.0);
    vec3 grit=vec3(gradientNoise(u*92.0),gradientNoise(u*92.0+6.0),gradientNoise(u*92.0+14.0));
    float pit=smoothstep(.32,.51,grit.z+.12*m);
    n=normalize(n+vec3(dot(v,grit),dot(w,grit),dot(j,grit))*(.107+.28*pit));
    return vec3(1.0,.977,.94)+vec3(.12,.22,.34)*m+.11*grit.x-.46*pit;
}
// A handful of broken plaster crumbs beside the running surface.
// Intersect each flattened shard in its own oriented ellipsoid frame.
// Its footprint on the tray also defines the local contact shadow.
void crumbs(vec3 ro,vec3 rd,float floorT,inout float t,out vec3 normal,out float shade){
    shade=1.0;
    normal=vec3(0,1,0);
    vec3 fp=ro+rd*floorT;
    for(int j=0;j<36;j++){
        vec3 seed=hash33(vec3(j,12,23));
        vec3 r=hash33(vec3(7,j,51));
        vec2 pos=j<15?vec2(-.82,.025):vec2(.48,-.17);
        pos+=(seed.xy-.5)*vec2(.63,.34);
        // Keep fragments clear of the entire swept contact patch.
        vec2 gap=vec2(max(0.0,abs(pos.x-ORB.x)-.42),pos.y-ORB.z);
        if(length(gap)<.23) continue;
        float y=TRACK_Y-sqrt(TRACK*TRACK-(pos.x-ORB.x)*(pos.x-ORB.x));
        float scale=.003+.021*pow(seed.z,3.0);
        vec3 size=scale*vec3(1.0,.29+.57*r.z,.54+.39*r.x);
        vec3 c=vec3(pos.x,y+size.y*.39,pos.y);
        mat2 m=turn(6.28*r.y);
        vec3 a=ro-c,b=rd;
        a.xz=m*a.xz;b.xz=m*b.xz;
        vec3 o=a/size, v=b/size;
        float mid=-dot(o,v)/dot(v,v);
        vec3 nearest=o+v*mid;
        float det=1.0-dot(nearest,nearest);
        if(det>0.0){
            float hit=mid-sqrt(det/dot(v,v));
            if(hit>0.0 && hit<t){
                t=hit;
                vec3 u=o+t*v;
                normal=normalize((u+.21*sign(u)*smoothstep(.46,.5,abs(u)))/size);
                normal.xz=transpose(m)*normal.xz;
            }
        }
        vec2 delta=m*(fp.xz-pos-.26*scale*(pos-vec2(PANEL_X,.04)))/size.xz;
        shade*=.18+.82*smoothstep(.59,1.95,length(delta));
    }
}
float tray(vec3 ro,vec3 rd){
    vec2 o=ro.xy-vec2(ORB.x,TRACK_Y);
    float b=dot(o,rd.xy),a=max(1e-8,dot(rd.xy,rd.xy));
    return (sqrt(max(0.0,b*b-a*(dot(o,o)-TRACK*TRACK)))-b)/a;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 sum=vec3(0);
    const int SAMPLES=12;
    vec2 seed=hash22(fragCoord);
    for(int i=0;i<SAMPLES;i++){
        vec2 off=fract(vec2(5.0,1.0)/float(SAMPLES)*float(i)+seed)-.5;
        vec2 uv=(2.0*(fragCoord+off)-iResolution.xy)/iResolution.y;
        vec3 ro=vec3(-.33,.08,2.52);
        // A short, slightly delayed camera follow keeps both reversals framed.
        float follow=.06*sin(1.64*iTime-2.71);
        mat3 cam=cameraMatrix(ro,vec3(-.17+follow,-.40,-.29),0.0);
        vec3 rd=cameraRay(cam,uv,3.65);
        float phi=2.39996*float(i)+TAU*seed.x;
        vec3 lens=cam*vec3(cos(phi),sin(phi),0)*.028*sqrt((float(i)+.5)/float(SAMPLES));
        rd=normalize(rd*(2.36/dot(rd,cam[2]))-lens);
        ro+=lens;
        float t=(-1.6-ro.z)/rd.z;
        vec3 n=vec3(0,0,1), base=vec3(.093,.116,.128);
        if(abs(rd.x)>1e-6){
            float side=sign(rd.x),wall=(side*1.4-ro.x)/rd.x;
            if(wall<t){t=wall;n=vec3(-side,0,0);base=wallPigment(side);}
        }
        if(rd.y>.0001 && (1.3-ro.y)/rd.y<t){
            t=(1.3-ro.y)/rd.y;n=vec3(0,-1,0);
        }
        float floorT=tray(ro,rd);
        t=min(t,floorT);
        float roomT=t;
        t=shellHit(ro,rd,t);
        float shellT=t;
        vec3 shardN;
        float shade=1.0;
        if(roomT==floorT) crumbs(ro,rd,floorT,t,shardN,shade);
        vec3 p=ro+rd*t;
        float ao=1.0;
        bool onCast=t<roomT && t==shellT;
        vec3 q=p-bob();
        vec3 lightDir=normalize(vec3(PANEL_X,1.29,.04)-p);
        if(onCast){
            vec3 data=profile(q);
            n=normalAt(q);
            vec3 u=localPoint(q);
            vec3 chalk=chalkSurface(u,n);
            base=mix(vec3(.92,.89,.82),vec3(.59,.385,.215),data.z)*chalk;
            ao=max(.035,1.0-data.y);
            // Short-range crevice occlusion samples the actual adjacent plates.
            float recess=0.0;
            for(int k=1;k<=3;k++){
                float dist=.007*float(k);
                recess+=max(0.0,dist-field(q+n*dist))/dist;
            }
            ao*=exp(-.53*recess);
            float gap=clearance(p);
            ao*=smoothstep(-.015,.115,gap);
        }else if(t<shellT){
            n=shardN;
            base=vec3(.79,.74,.66);
            ao=.51+.49*n.y;
        }else if(t==floorT){
            n=normalize(vec3(ORB.x-p.x,TRACK_Y-p.y,0));
            vec2 uvStone=p.xz+vec2(.21*p.z,0);
            vec2 stone=uvStone*vec2(2.5,5.0);
            float warp=gradientNoise(stone)+.21*gradientNoise(stone*4.0);
            float layer=gradientNoise(uvStone*vec2(3,16)+warp);
            vec3 chip=gradientNoiseD(uvStone*vec2(17,54)+warp+layer);
            float flake=gradientNoise(uvStone*135.0);
            float vein=exp(-90.0*abs(warp+.05*chip.x-.19));
            float drift=exp(-6.0*length((p.xz-vec2(-.82,.025))*vec2(.8,1.2)))+
                        exp(-5.0*length(p.xz-vec2(.48,-.17)));
            float powder=smoothstep(.37,.57,flake+.27*chip.x+.33*drift);
            n=normalize(n+vec3(chip.y,0,chip.z)*.043);
            base=vec3(.071,.102,.116)*max(.16,.95+.62*layer+.54*chip.x+.4*flake+.56*vein)+(.047+.34*drift)*powder;
            ao=shade*(1.0-.96*exp(-max(0.0,length(q)-ROLL)*14.0));
            ao*=.16+.84*smoothstep(.0,.23,min(1.4-abs(p.x),p.z+1.6));
        }else{
            float edge=min(1.4-abs(p.x)+abs(n.x),p.z+1.6+n.z);
            ao=.26+.74*smoothstep(0.0,.38,min(edge,clearance(p)));
            float bloom=gradientNoise(p*3.0)+.51*gradientNoise(p*8.0);
            float stain=gradientNoise(p*vec3(22,2,22)+bloom);
            base*=max(.08,.45+.3*bloom+.09*stain+.07*gradientNoise(p*24.0));
        }
        vec3 direct=panelLight(p,n);
#ifdef ROOM_RADIOSITY
        vec3 indirect=gatherRoom(p,n);
#else
        vec3 left=wallBounce(p,n,-1.0),right=wallBounce(p,n,1.0);
        vec3 indirect=left+right;
#endif
        vec3 fill=vec3(.009,.011,.014);
        if(onCast){
            // Screen the lower face of each boss against the shell horizon.
            float horizon=dot(normalize(q),lightDir);
            direct*=smoothstep(-.22,.12,horizon);
            if(horizon>-.22 && horizon<.65){
                float penumbra=1.0;
                for(int k=0;k<8;k++){
                    float d=.004*pow(1.57,float(k));
                    penumbra=min(penumbra,smoothstep(-.19,.19,field(q+.00065*n+d*lightDir)/d));
                }
                direct*=mix(.12+.88*penumbra,1.0,smoothstep(.47,.65,horizon));
            }
            vec3 H=normalize(lightDir-rd);
            direct*=1.0+.3*pow(max(dot(n,H),0.0),28.0);
            fill+=BOUNCE*(1.0-n.y)*vec3(.006,.007,.008);
        }else if(t==floorT){
            fill+=BOUNCE*vec3(.082,.071,.061)*exp(-length(q.xz)*1.4);
        }
        vec3 col=base*(fill+direct+BOUNCE*indirect)*ao;
        col*=1.0-.57*smoothstep(.48,2.2,length(uv));
        if(n.y<-.99 && p.y>1.29 && abs(p.x-PANEL_X)<.25 && abs(p.z-.04)<.5)
            col=LAMP;
#if DEBUG_MODE == 6
#ifdef ROOM_RADIOSITY
        col=4.0*indirect;
#else
        col=vec3(length(direct)*.35,length(left)*2.0,length(right)*2.0);
#endif
#endif
        sum+=tonemapAgX(col*1.7);
    }
    fragColor=vec4(linearToSrgb(sum/float(SAMPLES)),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
