#version 300 es
// float udTriangle(vec3 p, vec3 a, vec3 b, vec3 c) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-096-udTriangle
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

// ---- shader-skills library: sdf3d ----
// Capsule: segment a-b swept by radius r.
float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}
// Closest point on 3D triangle (a, b, c) to query point p using Voronoi-region barycentric projection. Handles degenerate triangles safely without division by zero.
vec3 closestPointOnTriangle(vec3 p, vec3 a, vec3 b, vec3 c) {
    vec3 ab = b - a;
    vec3 ac = c - a;
    vec3 ap = p - a;
    float d1 = dot(ab, ap);
    float d2 = dot(ac, ap);
    if (d1 <= 0.0 && d2 <= 0.0) return a;

    vec3 bp = p - b;
    float d3 = dot(ab, bp);
    float d4 = dot(ac, bp);
    if (d3 >= 0.0 && d4 <= d3) return b;

    float vc = d1 * d4 - d3 * d2;
    if (vc <= 0.0 && d1 >= 0.0 && d3 <= 0.0) {
        float v = d1 / max(d1 - d3, 1e-12);
        return a + v * ab;
    }

    vec3 cp = p - c;
    float d5 = dot(ab, cp);
    float d6 = dot(ac, cp);
    if (d6 >= 0.0 && d5 <= d6) return c;

    float vb = d5 * d2 - d1 * d6;
    if (vb <= 0.0 && d2 >= 0.0 && d6 <= 0.0) {
        float w = d2 / max(d2 - d6, 1e-12);
        return a + w * ac;
    }

    float va = d3 * d6 - d5 * d4;
    if (va <= 0.0 && (d4 - d3) >= 0.0 && (d5 - d6) >= 0.0) {
        float w = (d4 - d3) / max((d4 - d3) + (d5 - d6), 1e-12);
        return b + w * (c - b);
    }

    float denom = 1.0 / max(va + vb + vc, 1e-12);
    float v = vb * denom;
    float w = vc * denom;
    return a + ab * v + ac * w;
}
// Unsigned Euclidean distance from p to 3D triangle (a, b, c). Subtract a radius for a thickened plate or shell.
float udTriangle(vec3 p, vec3 a, vec3 b, vec3 c) {
    return length(p - closestPointOnTriangle(p, a, b, c));
}

// ---- shader-skills library: raymarch ----
#define ZERO (min(iFrame, 0))
vec2 map(vec3 p);
// Surface normal from 4 tetrahedral samples (cheaper than 6 central differences, and still centered). eps should scale with distance, e.g. 0.0005 * t: that filters distant detail and avoids sparkling.
vec3 calcNormal(vec3 p, float eps) {
    vec3 n = vec3(0.0);
    for (int i = ZERO; i < 4; i++) {
        vec3 e = 0.5773 * (2.0 * vec3((((i + 3) >> 1) & 1), ((i >> 1) & 1), (i & 1)) - 1.0);
        n += e * map(p + e * eps).x;
    }
    return normalize(n);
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

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Akane | paper automaton
// @render time=0.05
// Half thickness, hinge rest angle and excursion in radians.
const float lift=.40, stroke=.27;
const float stock=.007;
float phase;
vec3 A,B,C,D,E,F,G,H;
void fold(){
    A=vec3(.032,.32,.07); B=vec3(.032,-.42,.07);
    C=vec3(.78,-.075,.145); D=vec3(1.62,.77,.06);
    E=vec3(.52,.57,.275); F=vec3(1.14,-.59,.065);
    G=vec3(.54,-.45,.215); H=vec3(.65,-.82,.04);
    D.z+=.075*sin(phase-.8); F.z+=.045*sin(phase-1.);
}
vec3 localWing(vec3 p){
    float w=lift+stroke*sin(phase);
    p.x=abs(p.x);
    p.xz-=A.xz;
    p.xz=mat2(cos(w),-sin(w),sin(w),cos(w))*p.xz;
    p.xz+=A.xz;
    return p;
}
void panel(inout vec2 hit,vec3 p,vec3 a,vec3 b,vec3 c,float id){
    float d=udTriangle(p,a,b,c)-stock;
    if(d<hit.x)hit=vec2(d,id);
}
// Mirror about the spine, then undo the hinge rotation for all six panels.
vec2 map(vec3 p){
    vec2 h=vec2(p.z,0.);
    vec3 q=localWing(p);
    panel(h,q,A,B,C,1.); panel(h,q,A,C,E,2.);
    panel(h,q,E,C,D,3.); panel(h,q,B,C,G,4.);
    panel(h,q,G,C,F,5.); panel(h,q,G,F,H,6.);
    p.x=abs(p.x);
    // Graduated lacquer beads on a fine brass wire
    float body=sdCapsule(p,vec3(0.,-.51,.049),vec3(0.,.34,.067),.024);
    float j=clamp(floor((.05-p.y)/.071+.5),0.,7.);
    float bead=length(p-vec3(0.,.05-.071*j,.063-.003*j))-(.063-.003*j);
    bead=min(bead,sdCapsule(p,vec3(0.,.135,.082),vec3(0.,.245,.082),.082));
    bead=min(bead,length(p-vec3(0.,.365,.071))-.071);
    if(bead<h.x)h=vec2(bead,8.);
    vec3 start=vec3(.023,.4,.095);
    for(int i=1;i<=5;i++){
        float u=float(i)*.2;
        vec3 end=vec3(.023+.06*u+.18*u*u,.4+.55*u-.09*u*u,.095+.13*u+.04*u*u*sin(phase-1.4));
        body=min(body,sdCapsule(p,start,end,.008));
        start=end;
    }
    body=min(body,length(p-start)-.022);
    return body<h.x?vec2(body,7.):h;
}
float shade(vec3 p,vec3 l){
    float s=1., t=.008;
    for(int i=0;i<36;i++){
        float d=map(p+l*t).x;
        s=min(s,5.*d/t);
        if(d<.0002||t>1.7)break;
        t+=d;
    }
    return clamp(s,0.,1.);
}
float inkLine(float d,float w){
    return 1.-smoothstep(w-.002,w+.002,abs(d));
}
// Hand-registered chrysanthemum. Each whorl has a different petal count.
vec2 bloom(vec2 p,float scale){
    p/=scale;
    float r=length(p), a=atan(p.y,p.x+.000001);
    vec2 outInk=vec2(0.);
    for(int i=0;i<3;i++){
        float k=float(i),count=21.-5.*k;
        float theta=(fract(a*count/6.2831853+.5+.37*k)-.5)*6.2831853/count;
        vec2 uv=r*vec2(cos(theta),sin(theta));
        float len=.31-.088*k;
        float d=(length((uv-vec2(.58*len,0.))/vec2(.42*len,.024-.003*k))-1.)*.022;
        outInk=mix(outInk,vec2(.09+.39*k,0.),smoothstep(-.002,.002,-d));
        outInk.y=max(outInk.y,inkLine(d,.0035));
    }
    if(r<.046)outInk=vec2(0.,.95);
    return outInk;
}
float waves(vec2 st){
    st*=4.;
    float v=0.;
    for(int i=0;i<2;i++){
        float row=floor(st.y*2.)-float(i);
        vec2 f=st-vec2(floor(st.x-.5*row+.5)+.5*row,.5*row);
        float r=length(f);
        if(r<.705)v=inkLine(fract(r*6.)-.5,.117)*smoothstep(.09,.18,r);
    }
    return v;
}
vec3 photo(vec2 uv){
    vec3 rd=normalize(vec3(.19,.56,-1.));
    vec3 x=normalize(cross(rd,vec3(.14,1.,0.)));
    vec3 p=vec3(-.065,.15,.4)+1.19*(uv.x*x+uv.y*cross(x,rd))-rd*3.;
    vec2 h;
    for(int i=0;i<116;i++){
        h=map(p);
        if(h.x<.00022)break;
        p+=h.x*rd;
    }
    vec3 n=calcNormal(p,.00018), l=normalize(vec3(-1.,.55,1.05));
    float sh=shade(p+.001*n,l);
    float ao=1.;
    for(int j=1;j<=4;j++){
        float t=.019*float(j*j);
        ao-=.19*clamp(1.-map(p+n*t).x/t,0.,1.);
    }
    vec2 st=localWing(p).xy;
    vec3 base;
    float foil=0., gloss=.03;
    if(h.y==0.){
        vec2 wood=mat2(.9,.44,-.44,.9)*p.xy;
        wood.y+=.064*valueNoise(wood*vec2(1.1,2.3))+.014*valueNoise(wood*vec2(3.,8.));
        float ring=wood.y*90.+3.*valueNoise(wood*vec2(.65,8.));
        vec3 pore=valueNoiseD(wood*vec2(16.,225.));
        float grain=valueNoise(wood*vec2(3.,66.));
        base=vec3(.012,.046,.052)*(.61+.32*grain+.085*sin(ring)+.21*pore.x);
        n=normalize(n+vec3(.4,-.9,0.)*(.023*pore.z+.013*cos(ring)));
        gloss=.005+.009*grain;
    }else if(h.y>=7.){
        base=vec3(.009,.006,.008);
        gloss=.15;
        foil=h.y==7.?1.:inkLine(p.y-.175,.009)+inkLine(p.y-.201,.003);
    }else{
        vec2 s=st+(.0025*valueNoise(st*133.)+.004*valueNoise(st*42.));
        float r=length((s-vec2(.14,-.09))*vec2(.92,1.));
        float paper=valueNoise(st*vec2(54.,245.))*.45+valueNoise(st*vec2(208.,48.))*.28+.27*valueNoise(st*13.);
        vec3 red=mix(vec3(.19,.003,.003),vec3(.91,.066,.007),.28+.6*paper+.12*sin(7.*s.y));
        vec3 blue=vec3(.009,.019,.042);
        base=mix(red,blue,smoothstep(.843,.848,r));
        float wave=waves(mix(st,s,.4))*smoothstep(.85,.87,r);
        foil=max(inkLine(r-.85,.013),inkLine(r-.81,.004));
        foil=max(foil,.24*wave);
        vec2 petals=bloom(s-vec2(.57,.19),1.);
        vec2 small=bloom(s-vec2(.64,-.32),.59);
        petals=max(petals,small);
        base=mix(base,vec3(.98,.73,.38),petals.x);
        foil=max(foil,petals.y);
        float dust=valueNoise(s*65.);
        foil=max(foil,smoothstep(.83,.91,dust)*smoothstep(.51,.79,r));
        // Subtle dark crimp and exposed fibres at the two main mountain folds.
        float crease=min(sdCapsule(vec3(st,0.),vec3(C.xy,0.),vec3(E.xy,0.),0.),
                         sdCapsule(vec3(st,0.),vec3(G.xy,0.),vec3(C.xy,0.),0.));
        base*=.62+.76*paper;
        base*=1.-.33*exp(-120.*crease);
        base+=vec3(.31,.19,.08)*inkLine(crease,.002)*paper;
        n=normalize(n+.032*(hash33(floor(vec3(st*220.,0.)))-.5));
    }
    vec3 refl=reflect(rd,n);
    float strip=exp(-14.*abs(refl.x+.39*refl.y+.31));
    float panelLight=exp(-5.*abs(refl.y-.35));
    float spot=pow(max(dot(normalize(l-rd),n),0.),56.);
    vec3 key=vec3(1.55,1.15,.91)*sh*max(0.,dot(n,l));
    vec3 fill=vec3(.12,.18,.31)*(.65+.35*n.z);
    vec3 c=base*(key+fill*ao)+gloss*(strip+panelLight+3.*sh*spot);
    float leaf=h.y==7.?1.:.36+.64*valueNoise(st*135.);
    vec3 metal=vec3(1.,.51,.103)*(.095+.26*key+leaf*(4.7*strip+1.25*panelLight+5.*spot*sh));
    // Oblique window light falls off across the tabletop.
    float beam=.49+.51*exp(-.63*pow(abs(p.x*.66-p.y-.27),2.));
    return mix(c,metal,foil)*beam*ao*exp(-.43*dot(uv,uv));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    fold();
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 delta=mat2(.5,-.25,.25,.5)*(vec2(i%2,i/2)-.5);
        vec2 uv=(2.*(fragCoord+delta)-iResolution.xy)/iResolution.y;
        c+=.25*tonemapAgX(photo(uv)*1.2);
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
