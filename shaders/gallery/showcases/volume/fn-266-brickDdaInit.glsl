#version 300 es
// void brickDdaInit(vec3 ro, vec3 rd, float tEnter, vec3 boxMin, vec3 boxMax, ivec3 brickDims, out ivec3 brick, out ivec3 stepDir, out vec3 tNext, out vec3 tDelta) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-266-brickDdaInit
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
// Night mail — the aerodrome light above a fogbound financial district
// @render time=2.46
#define AA 3
#define DEBUG_MODE 0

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

// ---- shader-skills library: intersect ----
// Ray vs axis-aligned box centered at the origin with half-extents b (slab method). Returns vec2(tNear, tFar), or vec2(-1) on a miss. Works when the ray starts inside (tNear < 0 < tFar).
vec2 iBox(vec3 ro, vec3 rd, vec3 b) {
    // Parallel rays on a face are inside that slab. Avoid 0 * infinity at its boundary.
    bvec3 parallel = equal(rd, vec3(0.0));
    if (any(greaterThan(mix(vec3(0.0), abs(ro), parallel), b))) return vec2(-1.0);
    vec3 inv = 1.0 / mix(rd, vec3(1.0), parallel);
    vec3 lo = (-b - ro) * inv, hi = (b - ro) * inv;
    vec3 t1 = mix(min(lo, hi), vec3(-1e30), parallel);
    vec3 t2 = mix(max(lo, hi), vec3(1e30), parallel);
    float tN = max(max(t1.x, t1.y), t1.z);
    float tF = min(min(t2.x, t2.y), t2.z);
    if (tN > tF || tF < 0.0) return vec2(-1.0);
    return vec2(tN, tF);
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

// ---- shader-skills library: volume ----
// Clip a ray (ro, rd) to the axis-aligned box [boxMin, boxMax] and [0, tMax]. Returns vec2(tEnter, tExit), or vec2(-1.0) when the clipped interval is empty.
vec2 volumeBoxBounds(vec3 ro, vec3 rd, vec3 boxMin, vec3 boxMax, float tMax) {
    vec3 center = 0.5 * (boxMin + boxMax);
    vec3 halfExtents = max(0.5 * (boxMax - boxMin), vec3(1e-6));
    vec2 hit = iBox(ro - center, rd, halfExtents);
    if (hit.y < 0.0) return vec2(-1.0);
    float tEnter = max(hit.x, 0.0);
    float tExit = min(hit.y, tMax);
    if (tExit <= tEnter) return vec2(-1.0);
    return vec2(tEnter, tExit);
}
// Initialize Amanatides-Woo 3D DDA brick traversal at ray parameter tEnter inside [boxMin, boxMax]. Sets the starting brick index, integer step sign, distance to next brick boundary tNext, and per-axis step tDelta.
void brickDdaInit(vec3 ro, vec3 rd, float tEnter, vec3 boxMin, vec3 boxMax, ivec3 brickDims,
                  out ivec3 brick, out ivec3 stepDir, out vec3 tNext, out vec3 tDelta) {
    vec3 extent = max(boxMax - boxMin, vec3(1e-6));
    vec3 brickSize = extent / vec3(brickDims);
    vec3 pStart = ro + rd * (tEnter + 1e-5);
    vec3 g = clamp((pStart - boxMin) / brickSize, vec3(0.0), vec3(brickDims) - 1e-4);
    brick = clamp(ivec3(floor(g)), ivec3(0), brickDims - 1);
    for (int a = 0; a < 3; a++) {
        float d = rd[a];
        if (abs(d) < 1e-8) {
            stepDir[a] = 1;
            tDelta[a] = 1e20;
            tNext[a] = 1e20;
        } else if (d > 0.0) {
            stepDir[a] = 1;
            float nextPlane = boxMin[a] + float(brick[a] + 1) * brickSize[a];
            tDelta[a] = brickSize[a] / d;
            tNext[a] = max(tEnter, (nextPlane - ro[a]) / d);
        } else {
            stepDir[a] = -1;
            float nextPlane = boxMin[a] + float(brick[a]) * brickSize[a];
            tDelta[a] = -brickSize[a] / d;
            tNext[a] = max(tEnter, (nextPlane - ro[a]) / d);
        }
    }
}
// Ray parameter t where the DDA exits the current brick.
float brickDdaNextT(vec3 tNext) {
    return min(tNext.x, min(tNext.y, tNext.z));
}
// Advance the 3D DDA state by one brick across the nearest exit plane.
void brickDdaStep(inout ivec3 brick, ivec3 stepDir, inout vec3 tNext, vec3 tDelta) {
    if (tNext.x <= tNext.y && tNext.x <= tNext.z) {
        brick.x += stepDir.x;
        tNext.x += tDelta.x;
    } else if (tNext.y <= tNext.z) {
        brick.y += stepDir.y;
        tNext.y += tDelta.y;
    } else {
        brick.z += stepDir.z;
        tNext.z += tDelta.z;
    }
}
// Return true if brick lies inside [0, brickDims - 1].
bool brickInBounds(ivec3 brick, ivec3 brickDims) {
    return all(greaterThanEqual(brick, ivec3(0))) && all(lessThan(brick, brickDims));
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const float lens=3.85;
const vec3 amber=vec3(1.,.393,.093), blue=vec3(.075,.223,.41);
const vec3 lamp=vec3(0,5.24,0);
float phase,hitT,roofShade;
vec3 paint;
float sqrN(float x){return x*x;}

// Analytic intersections with architecture contained in one parcel.
// kind 0 offices, 1 limestone fins, 2 gilded lantern, 3 flashing, 4 light
void block(vec3 eye,vec3 ray,vec3 c,vec3 size,float id,int kind){
    vec3 a=(c-eye)/ray, h=size/abs(ray), nearT=a-h;
    float t=max(nearT.x,max(nearT.y,nearT.z));
    float exitT=min(a.x+h.x,min(a.y+h.y,a.z+h.z));
    if(t>=hitT||t>exitT)return;
    // Intersect a second pair of slabs rotated 45 degrees about vertical.
    float flatT=t;
    if(kind==0 || kind==1 || kind==2){
        float cut=min(size.x,size.z)*(kind==1?.29:.085);
        vec2 o=eye.xz-c.xz;
        vec2 v=vec2(ray.x+ray.z,ray.x-ray.z);
        v=mix(vec2(1e-7),v,greaterThan(abs(v),vec2(1e-7)));
        vec2 mid=-vec2(o.x+o.y,o.x-o.y)/v;
        vec2 rad=(size.x+size.z-cut)/abs(v);
        t=max(t,max(mid.x-rad.x,mid.y-rad.y));
        if(t>=hitT||t>min(exitT,min(mid.x+rad.x,mid.y+rad.y)))return;
    }
    hitT=t;
    vec3 q=eye+ray*t-c;
    bool side=nearT.x==t;
    vec2 face=side?q.zy:q.xy;
    float wide=side?size.z:size.x;
    float y=q.y+c.y;
    float u=face.x+wide;
    float px=t*2./(lens*iResolution.y);
    float edge=min(wide-abs(face.x),size.y-abs(q.y));
    float rim=1.-smoothstep(0.,.003+px,edge);
    float lit=side?.055:1.;
    float refl=exp(-abs(ray.x+.38)*7.);
    float sunEdge=exp(-max(0.,u)*34.);
    float topLight=smoothstep(.1,3.8,y);
    vec3 sky=blue*(.13+.54*lit)+vec3(.72,.27,.12)*lit*refl;
    vec3 rock=mix(blue,vec3(.55,.47,.43),lit*.68);
    paint=sky*(.024+.17*id)*(.17+topLight);
    if(kind==0){
        vec2 grid=vec2(u*floor(15.+id*18.),y*floor(17.+id*9.));
        vec2 cell=floor(grid), st=fract(grid);
        vec3 m=hash32(cell+floor(id*512.));
        float suite=hash12(floor(cell/vec2(4,1))+floor(id*213.));
        float glass=step(abs(st.x-.5),.42)*step(abs(st.y-.54),.32);
        float shade=step(m.x*.68,st.y);
        float light=step(.79,suite*.74+.26*m.y);
        float lampRow=smoothstep(.62,.84,st.y);
        vec3 interior=mix(amber,vec3(.57,.88,1.),smoothstep(.42,.79,hash12(vec2(cell.y,id*600.))));
        vec3 rooms=interior*light*(.3+2.*m.z)*(.15+shade)*(.34+lampRow*2.);
        float blur=smoothstep(.23,1.15,px*24.);
        paint+=mix(glass*rooms,interior*.078,blur);
        paint*=.62+.38*glass;
        paint+=rim*sky*.08;
        // Warm reflections stretch down bays of curtain wall.
        float panel=hash12(vec2(cell.x,id*731.));
        paint+=vec3(1.,.43,.17)*lit*glass*panel*panel*(.04+.24*sunEdge)*topLight;
        paint*=.58+.42*smoothstep(.0,.053,size.y-q.y);
    }
    if(kind==1){
        float uplight=exp(-8.*(q.y+size.y));
        paint=rock*(.11+.35*lit)+amber*(.17+.9*lit)*uplight*3.;
        paint*=.78+.18*valueNoise(vec2(face.x*520.,y*44.));
        paint+=rim*sky*.45;
        float groove=1.-smoothstep(.001,.004+px,abs(face.x));
        paint*=1.-groove*.48;
        paint+=amber*lit*.36*sunEdge;
        paint*=.53+.47*smoothstep(.0,.04,size.y-q.y);
    }
    if(kind==2){
        float flutes=fract(u*36.);
        paint=amber*(.25+lit*.65)*(1.+4.*smoothstep(.23,.28,abs(flutes-.5)))*exp(-3.*(q.y+size.y));
        paint+=rim*amber*1.8;
    }
    if(kind==3)paint=sky*.055+rim*amber*.56;
    if(nearT.y==t){
        vec2 border=size.xz-abs(q.xz);
        float d=min(border.x,border.y);
        float seam=step(.9,fract(q.x*14.));
        paint=sky*(.16+.16*valueNoise(q.xz*27.+c.xz)-.04*seam);
        paint*=.4+.6*smoothstep(.015,.075,d);
        paint+=sky*.35*(1.-smoothstep(.005,.012+px,d));
        if(kind>0)paint+=amber*.26;
        if(kind==0)paint*=roofShade;
    }
    if(t>flatT){
        // Corner piers catch a thin strip of light from the west.
        paint=kind==0?sky*(.18+.12*id)*topLight:mix(rock,amber,.64)*.65;
        if(kind==2)paint+=amber*1.14;
    }
    if(kind==5)paint=vec3(7.,.045,.009)*(.1+.9*pow(.5+.5*cos(phase*2.+id*28.),8.));
    if(kind==4)paint=vec3(18.,9.,2.);
}

void summit(vec3 eye,vec3 ray){
    block(eye,ray,vec3(0,1.94,0),vec3(.386,1.94,.386),.81,0);
    for(int j=0;j<5;j++){
        float i=float(j), w=.345-.055*i, y=3.88+.184*i;
        block(eye,ray,vec3(0,y+.092,0),vec3(w,.092,w),.84,j<2?0:2);
        block(eye,ray,vec3(0,y+.174,0),vec3(w+.011,.011,w+.011),.5,3);
        for(int k=-2;k<=2;k++){
            float x=float(k)*(w-.02)*.5;
            block(eye,ray,vec3(x,y+.09,-w),vec3(.014,.09,.018),.8,1);
            block(eye,ray,vec3(w,y+.09,x),vec3(.018,.09,.014),.8,1);
        }
    }
    for(int j=0;j<3;j++){
        float y=3.808+.027*float(j);
        block(eye,ray,vec3(0,y,0),vec3(.403,.008,.403),.8,3);
    }
    for(int j=-4;j<=4;j++){
        float x=float(j)*.09;
        float h=3.88-.009*abs(float(j));
        block(eye,ray,vec3(x,h*.5,-.388),vec3(.014,h*.5,.019),.8,1);
        block(eye,ray,vec3(.388,h*.5,x),vec3(.019,h*.5,.014),.8,1);
    }
    block(eye,ray,vec3(0,4.88,0),vec3(.06,.08,.06),.8,2);
    for(int j=0;j<4;j++){
        float y=4.974+.063*float(j);
        block(eye,ray,vec3(0,y,0),vec3(.035,.006,.035),.5,3);
    }
    block(eye,ray,vec3(0,5.08,0),vec3(.023,.12,.023),.8,3);
    block(eye,ray,vec3(0,5.19,0),vec3(.069,.013,.069),.8,3);
    block(eye,ray,lamp,vec3(.038),.8,4);
    block(eye,ray,vec3(0,5.284,0),vec3(.051,.008,.051),.8,3);
}

// Gaussian approximation to single scattering along the rotating beam.
vec3 beacon(vec3 eye,vec3 ray){
    vec3 v=lamp-eye;
    vec3 axis=normalize(vec3(cos(phase-.95),.08,sin(phase-.95)));
    float t=dot(v,ray), c=dot(ray,axis);
    float u=clamp((t*c-dot(v,axis))/max(.001,1.-c*c),0.,11.);
    float z=clamp(t+c*u,0.,hitT);
    float w=.034+u*.063;
    vec3 d=(ray*z-v-axis*u)/w;
    float beam=exp(-dot(d,d)*1.5)*exp(-u*.32)*smoothstep(0.,.12,u);
    float dist=length(ray*t-v);
    float glow=.004/(.001+sqrN(dist))*exp(-dist*2.)*smoothstep(t-.14,t,hitT);
    float vapor=.65+.65*valueNoise((eye+ray*z)*2.2+vec3(sin(phase),0,cos(phase))*.21);
    return vec3(1,.72,.42)*(vapor*beam*(1.1-.57*c)+glow*(1.+5.*pow(max(0.,-c),28.)));
}

vec3 traceCity(vec3 eye,vec3 ray){
    vec3 lo=vec3(-60.5,0,-12.5), hi=vec3(60.5,7,100.5);
    ivec3 dims=ivec3(121,7,113), b,s;
    vec3 nt,dt;
    vec2 span=volumeBoxBounds(eye,ray,lo,hi,130.);
    float t=span.x;
    brickDdaInit(eye,ray,t,lo,hi,dims,b,s,nt,dt);
    hitT=130.;
    paint=blue;
    float cost=0.;
    for(int k=0;k<190;k++){
        if(t>=span.y||!brickInBounds(b,dims))break;
        cost+=1.;
        vec2 lot=vec2(b.xz)-vec2(60,12);
        vec3 r=hash32(lot+32.);
        bool hero=length(lot)<.1;
        float height=hero?5.3:.65+3.45*pow(r.x,3.)*smoothstep(0.,5.,length(lot));
        vec3 base=vec3(lot.x,0,lot.y);
        // Conservative vertical bound includes the penthouse and radio masts.
        if(float(b.y)<(hero?height:height+1.18)){
            roofShade=1.;
            if(hero)summit(eye,ray);
            else{
                vec3 size=vec3(.21+.18*r.y,height*.5,.19+.21*r.z);
                vec3 spec=hash32(lot-83.);
                vec3 shift=vec3(spec.x-.5,0,spec.z-.5)*.12;
                float rise=.04+height*.127*spec.y;
                vec3 mech=vec3(.42+.39*r.y,1.,.38+.43*r.x)*vec3(size.x,rise*.5,size.z);
                vec2 local=(eye+ray*((height-eye.y)/ray.y)-base-shift).xz;
                vec2 delta=abs(local-vec2(.35,.13)*rise)-mech.xz-vec2(.35,.13)*rise;
                roofShade=.26+.74*smoothstep(-.01,.025+.08*rise,max(delta.x,delta.y));
                block(eye,ray,base+vec3(0,size.y,0),size,r.z,0);
                roofShade=1.;
                block(eye,ray,base+shift+vec3(0,height+mech.y,0),mech,r.y,spec.y>.45?0:3);
                base+=shift+vec3(0,height+rise,0);
                if(spec.x>.65){
                    float mast=.15+.36*r.z;
                    block(eye,ray,base+vec3(0,mast*.5,0),vec3(.009,mast*.5,.009),r.y,3);
                    block(eye,ray,base+vec3(0,mast,0),vec3(.014,.016,.014),spec.z,5);
                }else if(spec.z>.46){
                    for(int j=-1;j<=1;j++){
                        block(eye,ray,base+vec3(min(.067,mech.x-.023)*float(j),.028,0),vec3(.021,.028,.052),r.z,3);
                    }
                }
            }
            if(hitT<=brickDdaNextT(nt))break;
        }
        t=brickDdaNextT(nt);
        brickDdaStep(b,s,nt,dt);
    }
    #if DEBUG_MODE == 4
    return vec3(cost*.025,.09,.3);
    #endif
    vec3 p=eye+hitT*ray;
    float sun=exp(-abs(ray.x+.77)*5.);
    vec3 haze=mix(blue*.31,vec3(1.65,.55,.21),sun*sun);
    vec2 wind=.13*vec2(sin(phase),cos(phase));
    vec2 f=(eye+ray*min(hitT,3.45/max(.01,-ray.y))).xz;
    float cloud=valueNoise(f*.53+wind)+.44*valueNoise(f*1.7+wind)+.21*valueNoise(f*4.+wind)+.09*valueNoise(f*11.+wind);
    float bank=1.-smoothstep(.3,2.1,p.y-(cloud-.8)*2.5);
    float air=max(0.,hitT-6.)*.069+bank*2.15;
    vec3 col=mix(paint,haze*(.23+.85*cloud),1.-exp(-air));
    // Forward scattering softens the lamps and the illuminated lantern.
    vec3 off=vec3(0,4.57,0)-eye;
    float halo=length(off-ray*dot(off,ray));
    col+=amber*.18*exp(-halo*4.5);
    return col+beacon(eye,ray);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    vec3 eye=vec3(3.3,5.95,-5.7);
    vec3 f=normalize(vec3(-.84,3.93,-.46)-eye),r=normalize(cross(vec3(0,1,0),f));
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 sum=vec3(0);
    for(int x=0;x<AA;x++)for(int y=0;y<AA;y++){
        vec2 p=uv+((vec2(x,y)+.5)*2./float(AA)-1.)/iResolution.y;
        vec3 col=traceCity(eye,normalize(f*lens+r*p.x+cross(f,r)*p.y));
        sum+=tonemapAgXPunchy(col*1.4/(1.+.15*dot(p,p)));
    }
    fragColor=vec4(linearToSrgb(sum/float(AA*AA))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
