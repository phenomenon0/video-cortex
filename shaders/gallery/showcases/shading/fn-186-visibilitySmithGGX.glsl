#version 300 es
// float visibilitySmithGGX(float NoV, float NoL, float alpha) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/shading/fn-186-visibilitySmithGGX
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
// Canopy scout
// @render time=0.35
#define AA 3
#define DEBUG_MODE 0 // 6 shows the key light's Smith G2
#define KEY_POWER 1.0
#define SHELL_ALPHA 0.098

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
const int FBM_MAX_OCTAVES = 12;
// Fractional Brownian motion over 2D gradient noise. Each octave is rotated to hide lattice alignment. persistence 0.5 is the classic look (H = 1). Lower is smoother, higher is rougher.
float fbm(vec2 p, int octaves, float lacunarity, float persistence) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return 1.4 * sum / max(norm, 1e-8);
}
// 2D fBm with the usual defaults (lacunarity 2.01 so octave peaks never re-align, persistence 0.5).
float fbm(vec2 p, int octaves) { return fbm(p, octaves, 2.01, 0.5); }
// fBm over 3D gradient noise.
float fbm(vec3 p, int octaves, float lacunarity, float persistence) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / max(norm, 1e-8);
}

// ---- shader-skills library: shading ----
// Schlick Fresnel. u is VoH for lights and NoV for environment reflections and rims. f0 = 0.04 for dielectrics (plastic, skin, stone, water ~0.02); for metals f0 = base color.
vec3 fresnelSchlick(float u, vec3 f0) {
    float m = clamp(1.0 - u, 0.0, 1.0);
    float m2 = m * m;
    return f0 + (1.0 - f0) * (m2 * m2 * m);
}
// GGX / Trowbridge-Reitz normal distribution. alpha = roughness^2.
float distributionGGX(float NoH, float alpha) {
    float a2 = alpha * alpha;
    float d = NoH * NoH * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d);
}
// Height-correlated Smith visibility. Already contains the 1 / (4 NoL NoV) term.
float visibilitySmithGGX(float NoV, float NoL, float alpha) {
    float a2 = alpha * alpha;
    float gv = NoL * sqrt(NoV * NoV * (1.0 - a2) + a2);
    float gl = NoV * sqrt(NoL * NoL * (1.0 - a2) + a2);
    return 0.5 / max(gv + gl, 1e-6);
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

// ---- shader ----
// IDs: wing, pronotum, head, eye, dark joints, femur, branch.
vec3 eye,view,N,Q; // Q is the hit on the local unit sphere
float shade; vec3 key;
float nearest,part,phase;

void oval(vec3 center,vec3 r,vec3 axis,float id){
    vec3 u=normalize(axis),w=normalize(cross(u,vec3(0,0,1))),k=cross(u,w);
    mat3 basis=mat3(u,w,k);
    vec3 o=(eye-center)*basis/r,d=-view*basis/r;
    float a=dot(d,d),b=dot(o,d),disc=b*b-a*(dot(o,o)-1.0);
    if(disc<=0.0)return;
    float t=(-b-sqrt(disc))/a;
    if(id==1. && (eye-view*t).y*center.y<0.)return;
    if(t<nearest){
        nearest=t;part=id;Q=o+d*t;N=normalize(basis*(Q/r));
    }
}
void body(vec3 c,vec3 r,float id){oval(c,r,vec3(1,0,0),id);}
float segDist(vec3 p,vec3 a,vec3 b){
    vec3 v=b-a;
    return length(p-a-v*clamp(dot(p-a,v)/dot(v,v),0.,1.));
}
vec3 surface;
void link(vec3 a,vec3 b,float r,float id){
    {
        vec3 ray=surface+key*max(0.,dot(.5*(a+b)-surface,key));
        float rayGap=segDist(ray,a,b)-r;
        shade=min(shade,.56+.44*smoothstep(-.035,.085,rayGap));
        float gap=segDist(surface,a,b)-r;
        shade=min(shade,.09+.91*smoothstep(-.012,.13,gap));
    }
    oval((a+b)*.5,vec3(length(b-a)*.5+.94*r,r,r),b-a,id);
}
float barkZ(float y){return sqrt(max(0.0,1.21-y*y))-1.1;}
void scout(){
    for(int h=0;h<2;h++)
        body(vec3(-.32,.052*(2.*float(h)-1.),.39),vec3(.94,.436,.386),1.);
    body(vec3(-.28,0,.277),vec3(.87,.478,.211),5.);
    body(vec3(.50,0,.39),vec3(.388,.414,.344),2.);
    body(vec3(.858,0,.37),vec3(.317,.313,.278),3.);
    for(int j=0;j<2;j++){
        float s=float(j)*2.-1.;
        body(vec3(.983,.242*s,.433),vec3(.167,.111,.149),4.);
        link(vec3(1.06,.12*s,.33),vec3(1.25,.07*s,.28),.061,5.);
        vec3 a=vec3(1.077,.19*s,.492);
        for(int i=0;i<12;i++){
            float f=float(i)/11.;
            float ang=.52+f*.55+.24*sin(phase+s+f);
            vec3 b=a+vec3(cos(ang),s*sin(ang),.85-1.5*f+.23*cos(phase+f+s))*(s>0.?.056:.065);
            link(a,b,.016+.015*smoothstep(.55,.95,f),5.);
            a=b;
        }
        for(int i=0;i<3;i++){
            float f=float(i)-1.;
            vec3 root=vec3(.16+.48*f,.22*s,.245);
            vec3 knee=vec3(.13+.74*f,(.63-.07*f*f)*s,.31+.055*f);
            float y=(.748-.13*f*f)*s;
            vec3 toe=vec3(.08+1.01*f,y,barkZ(y)+.015);
            link(root,knee,.072,6.);
            link(knee,toe,.044,5.);
            body(knee,vec3(.046),5.);
            for(int k=0;k<5;k++){
                vec3 spur=mix(knee,toe,.25+.14*float(k));
                link(spur,spur+vec3(.047,.085*s,-.032),.009,5.);
            }
            for(int m=0;m<4;m++){
                vec3 b=toe+vec3(.058*(f==0.?-.55:f),s*.023,0);
                b.z=barkZ(b.y)+.018;
                link(toe,b,.027-.003*float(m),5.);
                toe=b;
            }
        }
    }
}
vec3 lightBRDF(vec3 n,vec3 l,vec3 f0,float alpha,vec3 base){
    vec3 h=normalize(view+l);
    float NoV=max(dot(view,n),.0001),NoL=max(dot(n,l),0.);
    float vis=visibilitySmithGGX(NoV,NoL,alpha);
    return NoL*(base+distributionGGX(clamp(dot(n,h),0.,1.),alpha)*vis*
        fresnelSchlick(clamp(dot(view,h),0.,1.),f0));
}
vec3 forest(vec2 p){
    vec3 c=mix(vec3(.003,.016,.023),vec3(.17,.33,.17),smoothstep(-.4,.64,fbm(p*1.8,3)));
    for(int i=0;i<54;i++){
        vec3 h=hash32(vec2(i,5));
        float d=length(p-(h.xy-.5)*vec2(5.,3.));
        float r=.09+.18*h.z;
        c+=mix(vec3(.015,.075,.061),vec3(.66,.48,.17),pow(h.z,6.))*
            (1.-smoothstep(r*.56,r*1.23,d));
    }
    return c*.36;
}
// Cell margins are broken bark fissures.
vec2 flakes(vec2 uv){
    vec2 a=vec2(5.);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 g=vec2(i,j),d=g+.13+.74*hash22(floor(uv)+g)-fract(uv);
        float f=dot(d,d);
        a=vec2(min(f,a.x),min(max(f,a.x),a.y));
    }
    return vec2(sqrt(a.y)-sqrt(a.x),a.x);
}
float wood(vec2 p){
    vec2 q=p*vec2(2.65,14.);
    q+=vec2(.5,1.)*fbm(q*.68,5)+.075*gradientNoise(q*5.);
    vec2 f=flakes(q);
    return .44*smoothstep(.0,.18,f.x)-.22*f.y+.64*fbm(q*vec2(1.6,3.),4)+.32*fbm(p*82.,3)
        +.48*fbm(p*vec2(3.,11.),4);
}
// Rounded hexagonal punctures on the curved cuticle.
vec3 dimples(vec2 uv){
    uv.y*=1.1547;
    uv.x+=.5*mod(floor(uv.y),2.);
    vec2 d=fract(uv)-.5+.24*(hash22(floor(uv))-.5);
    float f=exp(-19.*dot(d,d));
    return vec3(f*d,f);
}
vec3 renderScout(vec2 p){
    view=normalize(vec3(0,-.475,.88));
    eye=vec3(p.x,p.y*view.z,-p.y*view.y)+view*4.;
    nearest=20.;part=0.;
    body(vec3(0,0,-1.1),vec3(100.,1.1,1.1),7.);
    key=normalize(vec3(1.25*sin(phase),1.,.86+.64*cos(phase)));
    surface=eye-nearest*view;
    shade=1.;
    scout();
    if(part==0.){
        if(DEBUG_MODE==6)return vec3(0.);
        return forest(p);
    }
    vec3 x=eye-nearest*view;
    vec3 n=N,base=vec3(.007,.012,.009),metal=vec3(.044);
    float alpha=.19,ao=1.;

    float shadow=1.;
    if(part==7.){
        vec2 uv=vec2(x.x,atan(x.y,x.z+1.1));
        float g=wood(uv);
        vec2 slope=vec2(wood(uv+vec2(.004,0)),wood(uv+vec2(0,.004)))-g;
        n=normalize(n-2.6*(vec3(slope.x,0,0)+slope.y*vec3(0,n.z,-n.y)));
        float moss=smoothstep(.08,.38,fbm(uv*4.,5)+.22*gradientNoise(uv*59.));
        base=mix(vec3(.099,.049,.025),vec3(.105,.137,.064),moss)*(.19+1.42*max(0.,g));
        ao=shade*(.24+.76*smoothstep(.39,.88,length(x.xy*vec2(.56,1.))));
        vec3 q=x-vec3(-.07,0,.39);
        vec3 d=key*vec3(.4,1.,1.35);
        q*=vec3(.4,1.,1.35);
        shadow=.04+.96*smoothstep(.36,.72,length(q+d*max(0.,-dot(q,d)/dot(d,d))));
        alpha=.52;metal=vec3(.012);
    }else if(part<=3. || part==6.){
        vec3 grain=hash33(floor(x*290.))-.5;
        float angle=atan(-Q.y,-Q.z+.00001);
        float arc=angle+sign(x.y)*.12;
        vec2 uv=vec2(asin(clamp(Q.x,-1.,1.))*.92,arc*.413);
        uv.y+=.006*fbm(uv*13.,3);
        bool wing=part==1.;
        vec3 pit=dimples(wing?uv*vec2(41.,31.):x.xy*60.);
        vec3 tangent=normalize(vec3(.0001,n.z,-n.y));
        float groove=wing?sin(uv.y*195.):0.;
        float join=wing?abs(x.y):abs(x.x-.294);
        n=normalize(n+grain*.041+vec3(pit.x,0,0)*.49+
            tangent*(.56*pit.y+.051*groove-.25*sign(x.y)*exp(-join*105.)));
        float edge=1.-max(0.,dot(view,n));
        float stain=fbm(x*13.,4,2.01,.5);
        float band=abs(arc)+.39*Q.x*Q.x+.075*stain+.035*sin(15.*Q.x)+.23*exp(-32.*Q.x*Q.x);
        float gilt=smoothstep(.51,.8,abs(Q.x)+.12*stain);
        if(wing){
            // Broken copper border and satellite flecks.
            float marking=abs(band-.91)+.057*sin(21.*Q.x+stain*5.)+.035*stain;
            gilt=1.-smoothstep(.097,.135,marking);
            ao*=.4+.6*smoothstep(.0,.065,abs(marking-.143));
            float spots=length(vec2(fract(3.7*Q.x+.2)-.5,(band-1.35)*2.7));
            gilt=max(gilt,1.-smoothstep(.12,.19,spots+.1*stain));
        }
        float film=clamp(.34+.22*stain+.32*Q.x+.6*edge+.09*groove,0.,1.);
        metal=mix(vec3(.042,.41,.105),vec3(.006,.091,.265),film);
        metal=mix(metal,mix(vec3(.86,.48,.045),vec3(.51,.082,.017),film),gilt);
        if(part==2.){
            float lip=abs(Q.x+.48-.18*Q.y*Q.y);
            ao*=.38+.62*smoothstep(.0,.045,lip);
            metal=mix(metal,vec3(.81,.38,.032),1.-smoothstep(.014,.034,abs(lip-.056)));
        }
        metal*=.84+.26*stain;
        if(wing)ao*=.07+.93*smoothstep(.001,.016,join);
        ao*=1.-.56*pit.z;
        alpha=SHELL_ALPHA+.062*pit.z+.029*stain+.025*grain.x;
    }else if(part==4.){
        vec3 cells=dimples(vec2(atan(Q.x,Q.z+.0001),asin(clamp(Q.y,-1.,1.)))*8.);
        n=normalize(n+vec3(cells.x,0,cells.y)*.48);
        base=vec3(.008,.004,.002)*(.6+cells.z);
        alpha=.068; metal=vec3(.084,.077,.083);
    }else{
        metal=vec3(.089,.102,.097);
        alpha=.156;
    }
    if(part<7.){
        ao*=.28+.72*smoothstep(.0,.42,x.z-barkZ(x.y));
        if(part==1.)ao*=.15+.85*smoothstep(.0,.11,length((x-vec3(.50,0,.39))/vec3(.388,.414,.344))-1.);
    }
    vec3 c=.26*base+.049*metal;
    c+=lightBRDF(n,key,metal,alpha,base)*vec3(3.8,3.4,2.4)*shadow*KEY_POWER;
    if(part<7.)c+=lightBRDF(n,normalize(vec3(-.17,-1.,.26)),metal,alpha,base)*vec3(.26,.37,.48);
    c+=lightBRDF(n,normalize(vec3(-1.,-.66,.65)),metal,alpha,base)*vec3(.39,.64,1.);
    c+=lightBRDF(n,normalize(vec3(.96,-.55,.22)),metal,alpha,base)*vec3(.98,.54,.23);
    // Reflected gaps in the canopy
    vec3 r=reflect(-view,n);
    float sky=.73*smoothstep(-.12,.68,r.z+.21*fbm(r*5.,3,2.01,.5));
    vec3 F=fresnelSchlick(clamp(dot(n,view),0.,1.),metal);
    if(part<7.)c+=F*(sky*vec3(.36,.55,.72)+vec3(.18,.072,.025)*max(0.,-r.z))*
        (.37+smoothstep(.06,.28,abs(r.x+.42*r.y)));
    if(part<7.){
        if(part==4.)c+=F*6.*smoothstep(.974,.998,dot(r,normalize(vec3(-.42,-.18,1.))));
        float strip=exp(-pow(abs(r.z-.57-.21*r.x)*5.,2.))*smoothstep(.15,.48,r.y);
        c+=F*strip*vec3(1.18,1.61,1.85);
        c+=F*vec3(.49,.62,.75)*smoothstep(.75,.98,-r.y);
    }
    #if DEBUG_MODE == 6
    float nv=max(.0001,dot(n,view)),nl=max(.0,dot(n,key));
    return vec3(4.*nl*nv*visibilitySmithGGX(nv,nl,alpha));
    #endif
    return c*ao*(1.-.46*smoothstep(1.05,2.4,length(p)));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    vec3 c=vec3(0);
    for(int i=0;i<AA;i++)for(int j=0;j<AA;j++){
        vec2 p=(2.*(fragCoord+(vec2(i,j)+.5)/float(AA)-.5)-iResolution.xy)/iResolution.y;
        p=mat2(.988,-.155,.155,.988)*p*1.25+vec2(.125,.064);
        c+=tonemapAgXPunchy(renderScout(p));
    }
    fragColor=vec4(linearToSrgb(c/float(AA*AA)),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
