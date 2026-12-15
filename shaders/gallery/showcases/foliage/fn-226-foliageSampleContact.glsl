#version 300 es
// vec3 foliageSampleContact(sampler2D field, vec2 worldXZ, ivec2 originCell, float cellSize, ivec2 dim) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/foliage/fn-226-foliageSampleContact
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
// Little traveller
// @render time=1.69
#define SAMPLES 2 // samples per axis
#define GENERATED_FIELD 1
#define PHASE (6.2831853*fract(iTime/3.))
#define BUG vec2(.59*cos(PHASE),.35*sin(PHASE))
// Map ring addresses back to signed cell centres. A delayed footprint
// lets the leaves spring back behind the animal.
#define OLD_POS vec2(.59*cos(PHASE-.63),.35*sin(PHASE-.63))
#define OFFSET(P) ((mod(vec2(P)+32.,64.)-31.5)*.065-BUG)
#define WAKE(P) (OFFSET(P)+BUG-OLD_POS)
#define LOAD(Q) (vec3(Q,1.)*(1.-smoothstep(.20,.64,length(Q))))
#if GENERATED_FIELD
#define texelFetch(F,P,L) vec4(.72*LOAD(OFFSET(P))+.28*LOAD(WAKE(P)),0.)
#endif

#undef texelFetch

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
// Wrap an arbitrary signed world cell index into toroidal texture coordinates [0, dim - 1]. Avoids undefined negative integer modulo in GLSL ES 3.00.
ivec2 foliageToroidalTexel(ivec2 cell, ivec2 dim) {
    ivec2 safeDim = max(dim, ivec2(1));
    ivec2 q = ivec2(floor(vec2(cell) / vec2(safeDim)));
    ivec2 r = cell - q * safeDim;
    if (r.x < 0) r.x += safeDim.x;
    if (r.x >= safeDim.x) r.x -= safeDim.x;
    if (r.y < 0) r.y += safeDim.y;
    if (r.y >= safeDim.y) r.y -= safeDim.y;
    return r;
}
// Test whether worldCell lies inside the active grid window [originCell, originCell + dim). Returns false for newly exposed rows/cols after scroll or all cells after a teleport.
bool foliageCellInWindow(ivec2 worldCell, ivec2 originCell, ivec2 dim) {
    return all(greaterThanEqual(worldCell, originCell))
        && all(lessThan(worldCell, originCell + dim));
}
// Bilinearly sample the world-anchored toroidal contact field at worldXZ via texelFetch. Returns vec3(disp.x, disp.z, contactWeight), faded at window borders and zero outside the active grid.
vec3 foliageSampleContact(sampler2D field, vec2 worldXZ, ivec2 originCell, float cellSize, ivec2 dim) {
    vec2 gridCoord = worldXZ / max(cellSize, 1e-5) - 0.5;
    vec2 local = gridCoord - vec2(originCell);
    vec2 fdim = vec2(dim);
    vec2 edge = smoothstep(vec2(0.0), vec2(1.5), local)
              * (1.0 - smoothstep(fdim - 2.5, fdim - 1.0, local));
    float windowMask = edge.x * edge.y;
    if (windowMask <= 0.0) return vec3(0.0);
    vec2 baseF = floor(gridCoord);
    vec2 f = gridCoord - baseF;
    ivec2 c00 = ivec2(baseF);
    vec3 s00 = foliageCellInWindow(c00, originCell, dim)
             ? texelFetch(field, foliageToroidalTexel(c00, dim), 0).rgb : vec3(0.0);
    vec3 s10 = foliageCellInWindow(c00 + ivec2(1, 0), originCell, dim)
             ? texelFetch(field, foliageToroidalTexel(c00 + ivec2(1, 0), dim), 0).rgb : vec3(0.0);
    vec3 s01 = foliageCellInWindow(c00 + ivec2(0, 1), originCell, dim)
             ? texelFetch(field, foliageToroidalTexel(c00 + ivec2(0, 1), dim), 0).rgb : vec3(0.0);
    vec3 s11 = foliageCellInWindow(c00 + ivec2(1, 1), originCell, dim)
             ? texelFetch(field, foliageToroidalTexel(c00 + ivec2(1, 1), dim), 0).rgb : vec3(0.0);
    return mix(mix(s00, s10, f.x), mix(s01, s11, f.x), f.y) * windowMask;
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
vec3 pressure(vec2 p){
    return foliageSampleContact(iChannel0,p,ivec2(-32),.065,ivec2(64));
}

float rod(vec2 p,vec2 a,vec2 b){
    vec2 v=b-a;
    return length(p-a-v*clamp(dot(p-a,v)/max(.0000001,dot(v,v)),0.,1.));
}

// Low sun through a gap in the canopy
float pool(vec2 p){
    return (.16+1.55*exp(-2.6*pow(abs(.78*p.y-.45*p.x+.09),2.)))*(.22+1.34*valueNoise(p*2.3+3.));
}
// A bead catches the overhead gap and concentrates light opposite it.
vec3 bead(vec2 q, vec3 base, float aa){
    float r=length(q);
    vec2 sun=vec2(-.8,.6);
    float rim=smoothstep(.66,1.,r);
    float focus=length(q+.68*sun);
    vec3 glass=base*(.36+1.5*exp(-6.*focus*focus));
    glass+=vec3(.44,.72,.41)*exp(-12.*focus*focus);
    glass+=vec3(.53,.74,.85)*(.27*rim+4.*exp(-37.*dot(q-.46*sun,q-.46*sun)));
    return mix(base,glass,(1.-smoothstep(1.-aa,1.+aa,r))/(1.+aa));
}

vec3 bed(vec2 p,float px){
    vec3 c=pressure(p);
    float blur=smoothstep(.36,1.34,abs(p.y-BUG.y-.13*(p.x-BUG.x))+.16*abs(p.x));
    vec3 col=vec3(.009,.021,.009)*(1.-.85*c.z);
    float light=pool(p)*(.64+.52*valueNoise(p*5.));
    for(int k=0;k<4;k++){
        float s=.115+.024*float(k);
        vec2 u=p/s+float(k)*17.63;
        vec2 id=floor(u);
        for(int j=-1;j<=1;j++)
        for(int i=-1;i<=1;i++){
            vec2 h=id+vec2(i,j);
            vec3 r=hash33(vec3(h,float(k)+2.));
            vec2 root=h+.1+.8*r.xy;
            vec2 q=u-root;
            if(dot(q,q)>1.68)continue;
            vec2 b=(root-float(k)*17.63)*s;
            vec3 press=pressure(b);
            float size=(.45+.55*r.z)*(1.-.52*press.z);
            vec2 drift=press.xy*1.67+vec2(.042*sin(PHASE+5.*b.x),.055);
            q-=drift;
            float radius=length(q)/size;
            if(radius>1.13)continue;
            q.x+=.19*q.y*(r.z-.5);
            float theta=atan(q.y,q.x+.0000001)+6.28*r.x;
            float aa=(px+.018*blur+.002*float(3-k))/(size*s);
            col*=.35+.65*smoothstep(.0,1.,radius);
            for(int m=0;m<2;m++){
                float count=7.+floor(r.x*5.)-3.*float(m);
                float ang=(theta+.58*float(m)+.62*radius*(r.y-.5))*count/6.2831853;
                vec2 seed=hash22(h*19.+mod(floor(ang+.5),count)+float(m)*23.);
                float t=radius/((1.-.4*float(m))*(.63+.36*seed.y));
                float v=(fract(ang+.5)-.5)*6.2831853/count*radius;
                float w=(.038+.09*seed.x)*(.3+3.4*t*(1.-t))*(1.-.4*t);
                w=min(w,radius*3.04/count);
                float d=max(abs(v)-w,(t-1.)*.42);
                float alpha=(1.-smoothstep(-aa,aa,d))*min(1.,.15/aa)*(1.-smoothstep(.94,1.12,radius));
                // Dissolve the last fraction of a petal before changing sectors.
                alpha*=1.-smoothstep(.35,.5,abs(fract(ang+.5)-.5));
                float rib=v/max(.01,w);
                float face=.49+.46*sin(theta-1.8+clamp(rib,-1.,1.)*1.8);
                float vein=exp(-abs(v)*115.);
                float edge=smoothstep(.59,1.,abs(rib));
                vec3 green=mix(vec3(.012,.079,.034),vec3(.29,.44,.018),r.y*r.y+.32*seed.x);
                vec3 leaf=green*(.14+face)*(.07+t*t*1.1+.25*vein)+vec3(.26,.32,.065)*edge*t*.39;
                leaf+=vec3(.84,.61,.16)*smoothstep(.67,1.,t)*seed.x*seed.x;
                leaf*= (.19+.32*float(k))*(1.-.77*press.z)*(.6+.65*float(m));
                col=mix(col,leaf,alpha);
            }
            if(k==3 && r.y>.821){
                float drop=.058+.105*r.z;
                col=bead((q/size-vec2(.05,.07))/drop,col,aa/drop);
            }
        }
    }
    return col*light+vec3(.007,.018,.024)*(.24+blur);
}

// Compound shell, articulated limbs and directional reflections
vec3 beetle(vec2 p,vec2 sun,vec3 col,float px){
    vec2 q=vec2(p.x,abs(p.y));
    float side=sign(p.y);
    col*=.14+.86*smoothstep(.25,.54,length((p+sun*.096)*vec2(.81,1.)));
    for(int i=-1;i<=1;i++){
        float f=float(i);
        float gait=sin(8.*PHASE+f*3.14159)*side;
        float lift=max(0.,cos(8.*PHASE+f*3.14159)*side);
        vec2 a=vec2(.083+.16*f,.14), b=vec2(a.x+.09*f+.042*gait,.328-.046*f*f);
        vec2 c=b+vec2(.108*f-.043+.04*gait,.089-.02*lift);
        vec2 toe=c+vec2(.037+.015*f,.021);
        float foot=min(rod(q,c,toe)-.009,length(q-toe)-.012);
        foot=min(foot,rod(q,toe,toe+vec2(.016,-.01))-.004);
        float d=min(min(rod(q,a,b)-.021,rod(q,b,c)-.012),foot);
        d=min(d,length(q-b)-.023);
        col*=.29+.71*smoothstep(-.02,.041+.03*lift,d);
        float glint=rod(q,b+vec2(-.005,.005),c+vec2(-.005,.005));
        vec3 limb=vec3(.011,.005,.002)+vec3(.095,.117,.14)*exp(-240.*glint)+.13*exp(-225.*length(q-b-.009));
        col=mix(col,limb,1.-smoothstep(-px,px,d));
    }
    vec2 feeler=vec2(.53,.165+.026*sin(PHASE*4.+side));
    vec2 joint=mix(vec2(.4,.08),feeler,.54)+vec2(.008,-.02);
    float feel=min(rod(q,vec2(.4,.08),joint)-.006,rod(q,joint,feeler)-.004);
    feel=min(feel,rod(q,feeler,feeler+vec2(.01,.009))-.011);
    col=mix(col,vec3(.009,.006,.004),1.-smoothstep(-px,px,feel));
    for(int i=0;i<3;i++){
        vec2 scale=i==0?vec2(.113,.142):i==1?vec2(.176,.227):vec2(.347,.313);
        vec2 uv=(p-vec2(i==0?.349:i==1?.232:-.058,0))/scale;
        uv.y*=1.-.074*uv.x;
        float rr=dot(uv,uv);
        if(rr>1.25)continue;
        vec2 z=vec2(uv.x,abs(uv.y));
        vec3 n=normalize(vec3(uv,sqrt(max(0.,1.-rr))));
        vec3 ink=vec3(.004,.003,.002);
        vec3 paint=ink;
        float mottling=valueNoise(p*83.);
        float seam=1.;
        vec2 pit=fract(p*64.)-.5;
        pit+=.45*(hash22(floor(p*64.))-.5);
        float indent=exp(-38.*dot(pit,pit));
        n.xy+=pit*indent*.19;
        if(i==0){
            vec2 eye=(z-vec2(.35,.75))*vec2(1.,1.48);
            float visible=1.-smoothstep(.27,.36,length(eye));
            n=mix(n,normalize(vec3(eye.x,side*eye.y,.21)),visible);
            paint+=vec3(.032,.024,.016)*visible;
        }
        if(i==1){
            float bib=length((abs(uv)-vec2(.37,.72))*vec2(1.,1.3))+.084*mottling;
            paint=mix(vec3(.85,.71,.46),ink,smoothstep(.36,.4,bib));
        }
        if(i==2){
            float spot=min(length(z-vec2(-.51,.41))-.182,length(z-vec2(.16,.65))-.198);
            spot=min(spot,min(length(z-vec2(.48,.30))-.15,length(z-vec2(.75,0))-.21));
            seam=smoothstep(.0,.017,z.y);
            vec3 enamel=mix(vec3(.21,.002,.001),vec3(.96,.041,.002),.28+.55*n.z+.17*mottling);
            paint=mix(ink,enamel,smoothstep(-.018,.016,spot+.031*(mottling-.5))*seam);
            n.y-=clamp(uv.y*190.,-1.,1.)*.44*exp(-44.*z.y);
        }
        n=normalize(n);
        float nd=max(0.,dot(n,normalize(vec3(sun,.77))));
        vec3 refl=reflect(vec3(0,0,-1),n);
        vec2 sky=vec2(dot(refl.xy,sun),dot(refl.xy,vec2(-sun.y,sun.x)));
        float key=exp(-13.*pow(abs(sky.x-.73),2.)-3.*sky.y*sky.y)*smoothstep(.12,.53,refl.z);
        float trees=valueNoise(sky*7.)*.71+.29*valueNoise(sky*19.);
        float fres=.044+.9*pow(1.-n.z,4.);
        vec3 env=vec3(.09,.15,.21)*(.25+trees)+vec3(.61,.87,1.)*smoothstep(.53,.65,trees)*max(0.,refl.z);
        env+=vec3(1.,.93,.78)*key*(1.2+42.*smoothstep(.32,.67,trees));
        env+=vec3(.66,.85,1.)*6.*exp(-180.*pow(abs(sky.y+.58),2.))*smoothstep(.24,.88,refl.z);
        env+=vec3(2.4,1.6,.44)*exp(-45.*pow(abs(sky.x-.83),2.))*smoothstep(.1,.49,-refl.z);
        vec3 lit=paint*(vec3(.17,.19,.22)+vec3(1.5,1.21,.96)*nd+.19*(1.-n.z))+env*fres;
        lit*= (.68+.32*smoothstep(.0,.19,n.z))*(1.-.29*indent)*(.29+.71*seam);
        col*=.4+.6*smoothstep(.97,1.24,rr);
        col=mix(col,lit,1.-smoothstep(1.-px/scale.x,1.+px/scale.x,rr));
    }
    return col;
}

vec3 expose(vec2 fragCoord){
    vec2 film=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec2 p=film*.88+.19*BUG;
    vec2 dir=normalize(vec2(-.59*sin(PHASE),.35*cos(PHASE)));
    mat2 basis=mat2(dir,vec2(-dir.y,dir.x));
    float px=1.76/(iResolution.y*float(SAMPLES));
    vec3 col=bed(p,px)*exp(-.43*dot(film,film));
    col=beetle((p-BUG)*basis,vec2(-.8,.6)*basis,col,px);
    vec3 mapped=tonemapAgX(col*1.57);
    mapped=mix(vec3(dot(mapped,vec3(.2126,.7152,.0722))),mapped,1.23);
    return max(mapped,vec3(0.));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 sum=vec3(0.);
    for(int j=0;j<SAMPLES;j++)
    for(int i=0;i<SAMPLES;i++)
        sum+=expose(fragCoord+(vec2(i,j)+.5)/float(SAMPLES)-.5);
    fragColor=vec4(linearToSrgb(sum/float(SAMPLES*SAMPLES)),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
