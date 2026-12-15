#version 300 es
// vec3 foliageRestPoint(vec3 point, vec3 anchor, mat3 frame, float span, vec2 pose, float flatten) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/foliage/fn-218-foliageRestPoint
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
// Lockets | Lamprocapnos
// @render time=0.35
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

// ---- shader-skills library: foliage ----
// Orthonormal bending frame whose Z column points along axis and Y column aligns with the transverse part of bendDir. Falls back cleanly when bendDir is zero or parallel to axis.
mat3 foliageWindFrame(vec3 axis, vec3 bendDir) {
    float axisLen = length(axis);
    vec3 z = axisLen > 1e-6 ? axis / axisLen : vec3(0.0, 0.0, 1.0);
    vec3 y = bendDir - z * dot(bendDir, z);
    float bendLen2 = dot(bendDir, bendDir);
    if (dot(y, y) <= 1e-10 * max(bendLen2, 1e-10)) {
        vec3 ref = abs(z.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
        y = ref - z * dot(ref, z);
    }
    y = normalize(y);
    return mat3(cross(y, z), y, z);
}
// Deform a rest-pose point along frame[2] over [0, span] with tip bend pose.x, twist pose.y, and vertical flatten [0,1]. Coordinates behind the anchor (local z <= 0) stay fixed. Exact inverse is foliageRestPoint.
vec3 foliageDeformPoint(vec3 point, vec3 anchor, mat3 frame, float span, vec2 pose, float flatten) {
    float scaleZ = 1.0 - 0.42 * clamp(flatten, 0.0, 1.0);
    if (span <= 0.0 || (all(equal(pose, vec2(0.0))) && scaleZ == 1.0)) return point;
    vec3 p = transpose(frame) * (point - anchor);
    if (p.z <= 0.0) return point;
    float s = smoothstep(0.0, span, p.z);
    if (pose.y != 0.0) p.xy = rot2(pose.y * s) * p.xy;
    p.xy += vec2(0.0, pose.x * s);
    p.z *= scaleZ;
    return anchor + frame * p;
}
// Apply the inverse-transpose Jacobian of foliageDeformPoint to a unit rest-pose normal. Pass the undeformed point and its unit normal in the same coordinate space as anchor and frame.
vec3 foliageDeformNormal(vec3 point, vec3 normal, vec3 anchor, mat3 frame, float span, vec2 pose, float flatten) {
    float scaleZ = 1.0 - 0.42 * clamp(flatten, 0.0, 1.0);
    if (span <= 0.0 || (all(equal(pose, vec2(0.0))) && scaleZ == 1.0)) return normal;
    vec3 p = transpose(frame) * (point - anchor);
    if (p.z <= 0.0) return normal;
    float u = clamp(p.z / span, 0.0, 1.0);
    float slope = 6.0 * u * (1.0 - u) / span;
    float angle = pose.y * smoothstep(0.0, span, p.z);
    vec2 radial = pose.y != 0.0 ? rot2(angle) * p.xy : p.xy;
    vec2 shear = slope * (pose.y * vec2(-radial.y, radial.x) + vec2(0.0, pose.x));
    vec3 n = transpose(frame) * normal;
    if (pose.y != 0.0) n.xy = rot2(angle) * n.xy;
    n.z = (n.z - dot(n.xy, shear)) / scaleZ;
    return normalize(frame * n);
}
// Recover the rest-pose point corresponding to a deformed point from foliageDeformPoint.
vec3 foliageRestPoint(vec3 point, vec3 anchor, mat3 frame, float span, vec2 pose, float flatten) {
    float scaleZ = 1.0 - 0.42 * clamp(flatten, 0.0, 1.0);
    if (span <= 0.0 || (all(equal(pose, vec2(0.0))) && scaleZ == 1.0)) return point;
    vec3 p = transpose(frame) * (point - anchor);
    if (p.z <= 0.0) return point;
    p.z /= scaleZ;
    float s = smoothstep(0.0, span, p.z);
    p.xy = rot2(-pose.y * s) * (p.xy - vec2(0.0, pose.x * s));
    return anchor + frame * p;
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
const float SWAY=.135;
float phase;
// Bud closure and individual growth variation for the current flower.
float age,seed;
float branch(float x){
    return .805-.157*(x+.22)*(x+.22)+.031*sin(phase-.8*x)+.012*sin(6.*x);
}
vec3 garden(vec2 p){
    p.x+=.022*sin(phase+p.y);
    float a=valueNoise(p*2.45+8.)+.51*valueNoise(p*4.8)+.14*valueNoise(p*10.);
    float sun=exp(-1.3*dot(p+vec2(1.4,-.8),p+vec2(1.4,-.8)));
    vec3 c=vec3(.002,.009,.014)+vec3(.013,.061,.052)*a*a*a+sun*vec3(.45,.38,.13)*a;
    for(int i=0;i<72;i++){
        vec2 h=hash22(vec2(i,27));
        vec2 v=p-(h-.5)*vec2(4,2.5);
        float r=.018+.155*hash12(h*42.);
        float b=length(v)/r;
        c+=mix(vec3(.041,.15,.17),vec3(2.8,1.92,.72),sun)*h.y*h.y*(1.-smoothstep(.67,1.35,b))*(.66+.48*b);
    }
    // Out-of-focus blades in the near field.
    for(int i=0;i<9;i++){
        vec2 h=hash22(vec2(33,i));
        vec2 v=rot2(h.y*2.4-1.2)*(p-vec2(4.*h.x-2.,-1.29+.27*h.y));
        float a=length(vec2(v.x+.14*v.y*v.y,v.y*.25));
        c=mix(c,vec3(.014,.049,.024)*(.3+h.x),1.-smoothstep(.045,.218,a));
    }
    return c;
}
// Two enclosing petals, recurved lips, inner white keels and stalk.
vec2 bloom(vec3 p){
    float y=p.y;
    float x=abs(p.x);
    float a=smoothstep(.58,1.12,y);
    float lobe=.202-.062*age;
    vec3 b=vec3(x-lobe+.116*a,y-.59+.043*p.x*sin(seed+1.),p.z+.05*p.x);
    b.x*=1.+.27*a;
    float rib=sin(46.*b.x+3.*sin(y*5.)+seed);
    float d=length(b*vec3(1.,.66,1.13))-.295+.0017*rib+.0016*sin(35.*y+p.x*11.);
    float reach=.355-.26*age+.036*sin(seed+p.x*3.);
    float u=clamp((x-.108)/reach,0.,1.);
    float lip=1.033+.092*sin(3.14*u)-(.124+.06*sin(seed+2.*p.x))*u*u*u;
    float curl=length(vec3(x-.108-reach*u,y-lip,(p.z+.066*u)*.61))-.12*(1.-u)-.007;
    d=smin(d,curl+.13*age,.091);
    float k=y+.26*age;
    float white=length(vec3(x-.043-.012*sin(13.*k),(k-1.172)*.39,p.z*.81))-.095+.004*sin(k*28.);
    float stem=length(vec2(p.x-.056*sin(8.*y),p.z))-.015-.029*smoothstep(.16,.36,y);
    stem=max(stem,abs(y-.18)-.211);
    return stem<min(d,white)?vec2(stem,1):white<d?vec2(white,2):vec2(d,3);
}
vec3 shade(vec3 p,vec3 n,float id,vec3 sunDir,vec3 restN){
    vec3 l=normalize(vec3(-.84,-.63,-.46));
    float visibility=1.;
    float h=.009;
    for(int i=0;i<15;i++){
        float d=bloom(p+h*sunDir).x;
        visibility=min(visibility,clamp(5.*d/h,0.,1.));
        h+=clamp(d,.009,.065);
    }
    float rim=1.-clamp(n.z,0.,1.);
    float x=abs(p.x),y=p.y;
    float flow=(x-.16)*(.93+1.8*(y-.64)*(y-.64))+.03*sin(5.7*y+2.*x)+.013*valueNoise(p*10.);
    if(id==2.) flow=p.x+.009*sin(15.*y);
    vec2 st=vec2(flow+seed,y+.16*p.z);
    vec3 fiber=valueNoiseD(st*vec2(86,16));
    vec3 cells=valueNoiseD(st*147.);
    float vein=valueNoise(st*vec2(33.,4.7));
    n=normalize(n+vec3(.052*sign(p.x)*fiber.y,.012*fiber.z,0)+.044*vec3(cells.yz,0));
    float ndl=dot(n,l);
    float edge=smoothstep(.33,.54,x)+smoothstep(.84,1.22,y);
    vec3 base=mix(vec3(.87,.002,.053),vec3(1.,.225,.335),clamp(edge*.72+.31*vein,0.,1.));
    base*=.71+.19*fiber.x+.26*cells.x;
    if(id==1.) base=vec3(.155,.221,.034);
    if(id==2.) base=mix(vec3(.49,.06,.12),vec3(1.,.93,.78),smoothstep(1.01,1.173,y+.26*age))*(1.29+.39*fiber.x);
    if(id==3.) {
        float ridge=abs(sin(91.*flow+2.*valueNoise(st*23.)));
        base+=vec3(.14,.045,.036)*(1.-smoothstep(.05,.36,ridge))*vein;
    }
    float occlusion=clamp(.44+9.*bloom(p+restN*.063).x,.22,1.);
    float gloss=max(0.,dot(n,normalize(l+vec3(0,0,1))));
    vec3 illumination=vec3(.184,.16,.247)*(1.+.52*n.x)+vec3(2.7,2.08,1.22)*visibility*max(0.,ndl);
    vec3 c=base*illumination*occlusion;
    c+=base*vec3(2.4,1.22,.77)*pow(max(0.,.5+.5*ndl),2.)*(.54+2.15*rim)*(.45+.55*visibility);
    c+=vec3(1,.89,.69)*visibility*(.13*pow(gloss,14.)+.58*pow(gloss,85.));
    c+=vec3(.15,.25,.32)*pow(max(0.,dot(n,normalize(vec3(.78,-.3,.55)))),14.)*.18;
    return c;
}
// Pin spherical caps to the actual corrugated petal, then intersect in world space.
vec3 dew(vec3 c,vec2 pixel,vec3 p,mat3 frame,vec2 pose,float flatten){
    for(int i=0;i<12;i++){
        vec2 h=hash22(vec2(float(i)+3.,seed+5.));
        vec2 xy=vec2((h.x-.5)*.64,.34+.459*h.y);
        float r=.007+.016*h.x*h.y;
        if(i==0){xy=vec2(-.183,.627); r=.052;}
        if(i==1){xy=vec2(.263,.507); r=.031;}
        if(i==2){xy=vec2(-.159,.735); r=.019;}
        if(seed>0.) {xy.x*=-.92; xy.y-=.075; r*=.62;}
        if(seed>5.) {xy.y+=.123; r*=.78;}
        if(i>=3 && length(xy-vec2(-.183,.627))<.089) continue;
        if(abs(xy.y-p.y)>r*1.36 || bloom(vec3(xy,0)).x>-.04) continue;
        float lo=0.,hi=.34;
        for(int k=0;k<10;k++){
            float z=.5*(lo+hi);
            if(bloom(vec3(xy,z)).x>0.) hi=z; else lo=z;
        }
        vec3 center=foliageDeformPoint(vec3(xy,lo),vec3(0),frame,1.42,pose,flatten);
        vec2 offset=(pixel-center.xy)/r;
        float d=length(offset);
        if(d>1.28) continue;
        float depth=foliageDeformPoint(p,vec3(0),frame,1.42,pose,flatten).z-center.z;
        if(depth>r) continue;
        c*=.43+.57*smoothstep(.95,1.28,d);
        if(d>=1.) continue;
        float z=sqrt(1.-d*d);
        if(r*z<depth) continue;
        vec3 n=vec3(offset,z);
        vec3 ref=reflect(vec3(0,0,-1),n);
        float fres=.022+.978*pow(1.-clamp(n.z,0.,1.),5.);
        vec3 sky=mix(vec3(.03,.09,.08),vec3(3.,4.,5.),smoothstep(.03,.68,-ref.y));
        float glint=max(0.,dot(ref,normalize(vec3(-.68,-.65,.35))));
        vec3 focus=vec3(1.9,.43,.17)*pow(max(0.,dot(n,normalize(vec3(.58,.59,.46)))),14.);
        c=mix(c*(.81+1.6*d*d)+focus,sky,fres)+vec3(8.,7.,5.)*pow(glint,34.);
    }
    return c;
}
vec3 photo(vec2 uv){
    vec3 c=garden(uv);
    float dy=branch(uv.x)-uv.y;
    float w=(.025-.008*uv.x)*(1.+.045*sin(18.*uv.x));
    if(abs(dy)<w){
        float u=dy/w;
        float thread=valueNoise(vec2(uv.x*24.,u*7.));
        vec3 bark=mix(vec3(.065,.007,.012),vec3(.211,.224,.027),smoothstep(-.42,.53,u));
        c=bark*(.29+1.39*pow(.5-.5*u,2.))*(.59+.93*thread)
          +vec3(.81,.71,.14)*pow(.5-.5*u,6.)+.054*exp(-33.*(u+.46)*(u+.46));
    }
    for(int i=0;i<4;i++){
        float j=float(i); seed=j*4.2; age=j*j*j/27.;
        float x=i==0?-.939:i==1?.194:i==2?.996:1.495;
        float scale=i==0?1.:i==1?.858:i==2?.57:.414;
        vec2 v=vec2(uv.x-x,branch(x)-uv.y)/scale;
        // A tapered bract covers the pedicel joint.
        vec2 leaf=rot2(.47+.21*sin(j*3.+phase))*v;
        float u=clamp((leaf.x+.024)/(.21+.041*cos(seed)),0.,1.);
        float h=leaf.y+.028*sin(4.*u);
        float wLeaf=.039*pow(max(0.,sin(3.1415926*u)),.76)*(1.39-u);
        if(abs(h)<wLeaf){
            float z=h/max(wLeaf,.0001);
            float veins=valueNoise(vec2(u*18.+abs(z)*4.,z*3.));
            c=mix(vec3(.043,.013,.008),vec3(.45,.66,.083),u)*
                (.71-.36*z+.28*veins+.38*exp(-66.*z*z));
        }
        if(abs(v.x)>.79||v.y<.006||v.y>1.5) continue;
        float t=phase-.39*j;
        vec2 pose=vec2(SWAY*(sin(t)+.26*sin(2.*t)),.27*sin(t-.78)+.54*cos(3.*j));
        mat3 frame=foliageWindFrame(vec3(0,1,0),vec3(1,0,0));
        float flatten=.022*(1.-cos(2.*t));
        vec3 p=foliageRestPoint(vec3(v,0),vec3(0),frame,1.42,pose,flatten);
        vec3 ray=foliageRestPoint(vec3(v,1),vec3(0),frame,1.42,pose,flatten)-p;
        // Along this orthographic ray the axial coordinate is constant.
        // The inverse is affine here, so these two samples suffice for every step.
        p+=.68*ray;

        for(int k=0;k<92;k++){
            vec2 hit=bloom(p);
            if(hit.x<.00065){
                vec2 e=vec2(.001,0);
                vec3 n=normalize(vec3(bloom(p+e.xyy).x-bloom(p-e.xyy).x,bloom(p+e.yxy).x-bloom(p-e.yxy).x,bloom(p+e.yyx).x-bloom(p-e.yyx).x));
                vec3 restN=n;
                n=foliageDeformNormal(p,n,vec3(0),frame,1.42,pose,flatten);
                vec3 light=normalize(vec3(-.84,-.63,-.46));
                // Linearize the shadow ray at the surface, including roll shear.
                vec3 world=foliageDeformPoint(p,vec3(0),frame,1.42,pose,flatten);
                vec3 ld=foliageRestPoint(world+light*.01,vec3(0),frame,1.42,pose,flatten)-p;
                c=shade(p,n,hit.y,normalize(ld),restN);
                if(hit.y==3. && i<3) c=dew(c,v,p,frame,pose,flatten);
                if(DEBUG_MODE==2) c=.5+.5*n;
                if(DEBUG_MODE==3) c=hit.y==1.?vec3(.1,.6,.1):hit.y==2.?vec3(1):vec3(.7,.04,.07);
                break;
            }
            p-=ray*.65*hit.x;
            if(dot(p,ray)<-.67) break;
        }
    }
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=TAU*fract(iTime/3.);
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 col=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=rot2(1.5707963*float(i))*vec2(.25,.75);
        vec3 sampleColor=photo(uv+offset/iResolution.y);
        col+=.25*pow(max(tonemapAgX(sampleColor*1.43),vec3(0)),vec3(1.25));
    }
    fragColor=vec4(linearToSrgb(col),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
