#version 300 es
// vec3 foliageDeformNormal(vec3 point, vec3 normal, vec3 anchor, mat3 frame, float span, vec2 pose, float flatten) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/foliage/fn-217-foliageDeformNormal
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
// A passenger in the rye
// @render time=1.2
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

// ---- shader-skills library: foliage ----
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
const float WIND = 0.24;
const float ROLL = -0.59;
const float SPAN = 4.8;
const vec3 ROOT = vec3(-2.35,-0.4,0);
const mat3 F = mat3(vec3(0,0,-1),vec3(0,1,0),vec3(1,0,0));
float bell(float x){return exp(-x*x);}
float cover(float d,float w){return 1.0-smoothstep(-w,w,d);}
vec3 meadow(vec2 p,float t){
    float sun=bell(length((p-vec2(-.84,.75))*vec2(.67,1.0)));
    vec3 c=mix(vec3(.001,.012,.018),vec3(.28,.29,.066),sun);
    for(int i=0;i<31;i++){
        vec3 r=hash33(vec3(float(i),13,7));
        float x=p.x+2.8-5.6*r.x+(r.y-.5)*2.7*p.y+.055*sin(t+5.0*r.x);
        c=mix(c,mix(vec3(.002,.018,.021),vec3(.086,.16,.035),r.z)*(.27+sun),.76*bell(x/(.04+.32*r.y)));
    }
    for(int i=0;i<88;i++){
        vec3 r=hash33(vec3(float(i),5,38));
        vec2 q=p-(r.xy-.5)*vec2(4.1,2.5)+vec2(.022*sin(t+r.z*5.0),0);
        float d=length(q)-.016-.137*r.z;
        float w=.019+.055*r.x;
        c+=mix(vec3(.22,.57,.53),vec3(1,.69,.28),sun)*(.04+.75*pow(r.z,5.0))*
            (cover(d,w)+.18*bell(d/w))*(.13+sun*sun);
    }
    c+=vec3(.37,.176,.042)*sun*sun*sun;
    return c;
}
vec3 blade(float x,float y,vec2 pose,float f){
    return foliageDeformPoint(ROOT+vec3(x,y,-.38*y*y),ROOT,F,SPAN,pose,f);
}
vec3 surfaceN(float x,float y,vec2 pose,float f,float rib){
    vec3 point=ROOT+vec3(x,y,-.38*y*y);
    vec3 normal=normalize(vec3(0,.76*y+rib,1));
    return foliageDeformNormal(point,normal,ROOT,F,SPAN,pose,f);
}
float lineDist(vec2 p,vec2 a,vec2 b){
    vec2 v=b-a;
    return length(p-a-v*clamp(dot(p-a,v)/max(1e-8,dot(v,v)),0.0,1.0));
}
float spot(vec3 n,vec3 dir,float size){
    return cover(distance(n,normalize(dir))-size,.016);
}
vec3 beetle(vec2 p,vec3 col,mat3 basis,float t,float px,vec2 pose,float f,vec3 pos,float seat){
    vec3 rd=transpose(basis)*vec3(0,0,-1);
    vec3 ro=transpose(basis)*vec3(p,0);
    vec3 l=transpose(basis)*normalize(vec3(-.72,.65,.23));
    // Tarsi stay on the exact bent surface. Tibiae reach out from the thorax.
    for(int i=0;i<8;i++){
        float side=i<4?1.0:-1.0;
        float j=mod(float(i),4.0)-1.0;
        float reach=.31*j+.018;
        float across=side*(.323-.048*j*j);
        vec2 a=(basis*vec3(.19*j,side*.12,.083)).xy;
        vec2 b=(basis*vec3(.259*j+.014,side*(.293-.036*j*j),.124+.027*j)).xy;
        vec2 c=blade(seat+reach,across,pose,f).xy-pos.xy;
        vec2 d=blade(seat+reach+.068*sign(j+.25),across*.985,pose,f).xy-pos.xy;
        float w=.018;
        if(j>1.5){
            a=(basis*vec3(.41,side*.057,.11)).xy;
            b=a+vec2(.065,side*.072+.024*sin(t*2.0+side));
            c=b+vec2(.065,side*.04-.022*cos(t*2.0));
            d=c+vec2(.017,.005);
            w=.004;
        }else{
            col*=1.0-.68*cover(min(lineDist(p,c,d),lineDist(p,c,b+vec2(.024,-.08)))-.01,.021);
        }
        vec2 knee=mix(b,c,.25)+vec2(.009,-.002);
        vec2 ankle=mix(c,d,.46)-vec2(.001,.004);
        float dist=min(lineDist(p,a,b)-w,lineDist(p,b,knee)-.73*w);
        dist=min(dist,lineDist(p,knee,c)-.53*w);
        dist=min(dist,min(lineDist(p,c,ankle)-.41*w,lineDist(p,ankle,d)-.32*w));
        dist=min(dist,min(length(p-b)-w*.98,length(p-c)-w*.65));
        if(j<1.5){
            vec2 claw=vec2(.016*sign(j+.25),.009);
            dist=min(dist,min(lineDist(p,d,d+claw),lineDist(p,d,d+claw*vec2(1,-1)))-.003);
            dist=min(dist,length(p-ankle)-w*.51);
        }else dist=min(dist,length(p-d)-.007);
        vec3 chitin=vec3(.013,.006,.003)+vec3(.18,.087,.033)*bell((dist+.004)/.0023)*smoothstep(-.11,.16,p.y-c.y);
        chitin+=vec3(.35,.34,.31)*bell(length(p-b+vec2(.006,-.006))/(.33*w));
        col=mix(col,chitin,cover(dist,px));
    }
    float best=2.0;
    for(int i=0;i<5;i++){
        vec3 center=vec3(-.055,0,.087), r=vec3(.34,.29,.279);
        if(i==1){center=vec3(.22,0,.09);r=vec3(.158,.218,.17);}
        if(i==2){center=vec3(.36,0,.086);r=vec3(.105,.121,.095);}
        if(i>=3){center=vec3(.375,i==3?-.102:.102,.106);r=vec3(.056,.038,.047);}
        vec3 o=(ro-center)/r,v=rd/r;
        float b=dot(o,v),a=dot(v,v),h=b*b-a*(dot(o,o)-1.0);
        if(h<0.0)continue;
        float hit=(-b-sqrt(h))/a;
        vec3 q=o+v*hit;
        if(hit>best || q.z<-.22)continue;
        best=hit;
        vec3 ns=vec3(q.x,abs(q.y),q.z);
        float black=max(spot(ns,vec3(.49,.39,.8),.209),spot(ns,vec3(-.35,.68,.64),.23));
        black=max(black,max(spot(ns,vec3(.08,.96,.23),.165),spot(ns,vec3(-.89,0,.45),.23)));
        vec3 base=mix(vec3(.91,.038,.003),vec3(.006,.003,.002),black);
        if(i>0)base=mix(vec3(.004,.003,.002),vec3(.94,.82,.53),
            spot(ns,i==1?vec3(.48,.71,.52):vec3(.5,.33,.83),i==1?.52:.19));
        if(i>=3)base=vec3(.002,.003,.002);
        vec2 shell=vec2(q.x,q.y+.36*q.z);
        float pores=valueNoise(shell*92.0);
        vec3 pit=valueNoiseD(shell*64.0+valueNoise(shell*33.0)*.57);
        vec3 n=normalize(normalize(q/r)+vec3(pit.yz,0)*.016);
        float rim=bell((q.z+.147)/.047);
        float seam=bell(q.y/.018);
        if(i==0){
            base*=1.0-.88*seam;
            base=mix(base,vec3(.29,.006,.001),.45*rim);
            n=normalize(n-vec3(0,.23*sign(q.y)*bell(q.y/.036),.13*rim));
        }
        vec3 ref=basis*reflect(rd,n);
        float diff=max(0.0,dot(n,l));
        float fres=.032+.81*pow(1.0-clamp(dot(n,-rd),0.0,1.0),4.0);
        // Broad reflected sky, breaks in the canopy, dark stalks and sun.
        float sky=smoothstep(-.14,.36,ref.y+.36*ref.x);
        float leaves=valueNoise(ref.xy*4.3+ref.z);
        vec3 env=vec3(.49,.76,1.0)*sky*(.22+2.85*leaves);
        float gap=ref.y+.23*ref.x+.09*valueNoise(ref.xy*7.0);
        env*=.36+.64*smoothstep(.21,.28,gap);
        env+=vec3(1,.9,.68)*115.0*bell(length(ref-basis*l)/.082);
        env+=vec3(.23,.4,.04)*max(0.0,-ref.y);
        env+=vec3(1,.87,.68)*27.0*bell(length((ref-basis*l)*vec3(1,2,1))/.207);
        env+=vec3(.76,.88,1)*5.0*bell((ref.y-.33*ref.x-.35)/.125)*smoothstep(.13,.74,ref.x);
        env+=vec3(1,.55,.18)*12.0*bell((ref.x+.72)/.23)*smoothstep(.06,.48,ref.y);
        float occlusion=smoothstep(-.3,.25,q.z);
        if(i==0)occlusion*=1.0-.89*smoothstep(.74,.98,q.x);
        if(i==1)occlusion*=smoothstep(-.73,.04,q.x);
        if(i==2)occlusion*=smoothstep(-.68,.03,q.x);
        base*=.78+.32*pores+.12*pit.x;
        col=base*(.09+1.36*diff+vec3(.18,.037,.012)*max(0.0,q.z)) +env*fres;
        col*=.12+.88*occlusion;
        if(i==0)col*=1.0-.68*seam;
    }
    return col;
}
vec3 scene(vec2 uv,float t,float px){
    vec3 col=meadow(uv,t);
    vec2 p=rot2(-.245)*(uv*.767+vec2(-.018,-.051));
    vec2 pose=vec2(.61+WIND*sin(t),2.0*ROLL+.29*cos(t));
    float f=.083+.038*sin(t);
    float x=(p.x-ROOT.x)/(1.0-.42*f);
    float angle=pose.y*smoothstep(0.0,SPAN,x);
    float dy=p.y-blade(x,0.0,pose,f).y;
    float y=2.0*dy/(max(.001,cos(angle))+sqrt(max(0.0,cos(angle)*cos(angle)+1.52*sin(angle)*dy)));
    float seat=2.29;
    vec3 pos=blade(seat,0.0,pose,f);
    vec3 z=surfaceN(seat,0.0,pose,f,0.0);
    vec3 axis=normalize(blade(seat+.001,0.0,pose,f)-blade(seat-.001,0.0,pose,f));
    mat3 basis=mat3(axis,cross(z,axis),z);
    float width=.46-.17*x/SPAN;
    float edge=abs(y)-width+.003*valueNoise(vec2(x*160.0,sign(y)));
    if(edge<.025){
        float v=y+.005*sin(x*6.0+y*4.0)+.013*valueNoise(vec2(x*2.0,y*7.0));
        float fiber=valueNoise(vec2(x*7.0,v*231.0));
        vec3 strand=valueNoiseD(vec2(x*1.4,v*66.0));
        float mainRib=bell(y/.023);
        float rib=.112*strand.z+.19*sign(y)*bell(y/.029)+.05*(fiber-.5);
        vec3 n=surfaceN(x,y,pose,f,rib);
        vec3 light=normalize(vec3(-.72,.65,.23));
        float pigment=valueNoise(vec2(x*3.0,v*14.0));
        float cells=valueNoise(vec2(x*86.0,v*184.0));
        vec3 leaf=mix(vec3(.007,.069,.019),vec3(.262,.371,.019),.55*pigment+.34*strand.x);
        leaf*=.57+.43*fiber+.24*cells;
        leaf+=vec3(.21,.24,.048)*(mainRib+bell(edge/.008));
        leaf*=.16+1.43*max(0.0,dot(n,light));
        leaf+=vec3(.63,.81,.99)*(.04+.14*fiber)*pow(max(0.0,dot(n,normalize(light+vec3(0,0,1)))),38.0);
        leaf+=vec3(1.45,1.05,.19)*bell(edge/.005)*(.55+.45*sign(y));
        vec2 rel=vec2(x-seat,y);
        float shade=cover(length((rel+vec2(-.09,.03))*vec2(.73,1))-.262,.055);
        float shadowMask=cover(length((rel+vec2(-.19,.17))*vec2(.86,1))-.288,.094);
        leaf*=1.0-.91*max(shade,.85*shadowMask);
        // Condensation beads adhere in rest space. Project each cap to a disk
        // with a dark refracting limb and a bright crescent on the lee side.
        vec2 grid=vec2(x,y)*vec2(6.0,7.0);
        vec3 seed=hash33(vec3(floor(grid),31));
        vec2 delta=(fract(grid)-.5-.25*(seed.xy-.5))/vec2(6,7);
        float radius=.001+.033*pow(seed.z,5.0);
        if(abs(y-delta.y)<.46-.17*(x-delta.x)/SPAN-.046 && length(rel-delta)>.5){
            vec2 q=vec2(delta.x,delta.y*max(.84,cos(angle))+.115*delta.x)/radius;
            float r=length(q);
            float w=px/radius;
            float dark=cover(length(q-vec2(.5,-.49))-.97,.42+w);
            leaf*=1.0-.65*dark;
            vec3 cap=vec3(q,sqrt(max(.0,1.0-r*r)));
            float glint=bell(length(q-vec2(-.56,.5))/(.118+w));
            float crescent=bell((r-.69)/.16)*smoothstep(.28,.95,q.x-q.y);
            vec3 water=leaf*(.21+.49*cap.z)+vec3(.71,1.24,.097)*crescent;
            water+=vec3(.27,.41,.46)*max(0.0,cap.y)+vec3(6,5,3)*glint;
            leaf=mix(leaf,water,cover(r-1.0,w)*smoothstep(.7,2.2,radius/px));
        }
        if(DEBUG_MODE==2)leaf=n*.5+.5;
        col=mix(col,leaf,cover(edge,px*1.4));
    }
    if(distance(p,pos.xy)<.71)col=beetle(p-pos.xy,col,basis,t,px,pose,f,pos,seat);
    return col;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    float px=2.0/iResolution.y;
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 d=vec2(i%2,i/2)*.5-.25;
        vec3 sampleCol=scene(uv+px*d,6.2831853*mod(iTime,3.0)/3.0,px*.41);
        c+=.25*tonemapAgXPunchy(sampleCol*1.62/(1.0+.24*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
