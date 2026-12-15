#version 300 es
// float hash12(vec2 p) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/hash/fn-021-hash12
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
// June, after rain
// @render time=1.2
const float DENSITY=4.45;
const int SAMPLES=36;
const float ANGLE=.62;
vec3 garden(vec2 uv,float t){
    vec2 p=uv+.03*vec2(sin(t),cos(t));
    vec3 c=mix(vec3(.002,.008,.009),vec3(.14,.26,.04),smoothstep(-.35,.62,gradientNoise(p*2.)));
    for(int i=0;i<26;i++){
        vec3 a=hash32(vec2(float(i),17.));
        float r=length(p-a.xy*vec2(2.,1.5)+vec2(.1,.4));
        c+=vec3(.58,.74,.24)*a.z*a.z*(1.-smoothstep(.11,.18,r));
    }
    return c*vec3(.12,.18,.21);
}
float glint(vec3 n,vec3 h,float k){
    vec3 d=n-h;
    return exp(-k*dot(d,d));
}
vec3 flesh(vec2 u,vec3 n,vec3 l){
    // Compact bowls overlap across staggered rows. Retain nearest achene coordinates.
    vec2 a=u+.19*vec2(gradientNoise(u*.76),gradientNoise(u*.69+7.));
    vec2 slope=vec2(0.),v=vec2(0.);
    float pit=0.,dist=100.,h=0.,angle=0.;
    for(int j=0;j<2;j++){
        float row=floor(a.y)+float(j);
        float offset=.5*mod(row,2.);
        for(int i=0;i<2;i++){
            vec2 id=vec2(floor(a.x-offset)+float(i),row);
            float rnd=hash12(id);
            vec2 center=id+vec2(offset,0.)+.34*(hash22(id+51.)-.5);
            float tilt=.79*(rnd-.5);
            vec2 q=rot2(tilt)*(a-center);
            vec2 w=q*vec2(1.18,1.)/(.92+.18*rnd);
            float r=dot(w,w);
            float f=max(0.,1.-r*3.);
            pit+=f*f*f*f;
            slope-=rot2(-tilt)*(w*vec2(6.8,5.5))*f*f*f;
            if(r<dist){
                dist=r; v=q*vec2(9.8,5.6)/(.75+.43*hash12(id+13.));
                h=rnd;angle=tilt;
            }
        }
    }
    vec3 tissue=gradientNoiseD(u*4.);
    vec3 pore=gradientNoiseD(u*19.);
    vec3 grain=gradientNoiseD(u*43.);
    float mottling=gradientNoise(u*1.5)+.5*tissue.x;
    slope+=.105*tissue.yz+.062*pore.yz+.036*grain.yz;
    v.x*=1.+.32*v.y;
    v.x+=.055*sin(5.*v.y+h*31.);
    float d=length(v);
    float seed=1.-smoothstep(.955,1.025,d);
    float line=sin(24.*v.x+2.*v.y+grain.x);
    vec2 dome=v*vec2(.84,.54)/sqrt(max(.035,1.-d*d));
    dome.x+=.082*line;
    slope=mix(slope,rot2(-angle)*(dome+.053*grain.yz),seed);
    vec3 b=normalize(vec3(n.z,0.,-n.x));
    vec3 normal=normalize(n+slope.x*b+slope.y*cross(n,b));
    vec3 V=vec3(0.,0.,1.);
    vec3 H=normalize(l+V);
    float nl=max(0.,dot(normal,l));
    float macroLight=max(0.,dot(n,l)*.74+.26);
    float occlusion=(1.-.85*pit)*(1.-.8*exp(-5.*abs(d-1.)));
    // Longitudinal groove and pale seam along the hull
    float scar=exp(-44.*(v.x+.22)*(v.x+.22));
    vec3 gold=mix(vec3(.31,.074,.003),vec3(1.,.67,.15),h)*(.88+.15*line+.45*grain.x-.46*scar);
    gold+=vec3(.34,.21,.08)*exp(-114.*(v.x-.38)*(v.x-.38));
    vec3 skin=vec3(.76,.005,.007)*exp(.65*mottling+.29*pore.x+.29*grain.x);
    skin.g+=.021*pit;
    vec3 col=skin*(vec3(.021,.004,.005)+vec3(.42,.19,.09)*macroLight+.89*nl*macroLight)*occlusion;
    col=mix(col,gold*(.14+.75*nl+.22*macroLight)*(1.-.74*smoothstep(.56,1.,d)),seed);
    float gloss=glint(normal,H,155.)*3.7+glint(normal,H,21.)*.13;
    gloss+=glint(normal,normalize(vec3(.82,.3,.56)),95.)*2.;
    col+=vec3(1.,.93,.8)*gloss*mix(occlusion,.25,seed)*(.07+.93*macroLight);
    col+=vec3(.04,.062,.11)*pow(1.-clamp(normal.z,0.,1.),4.)*occlusion;
    return col;
}
// A pinned footprint with small, area-preserving cap oscillations.
vec3 dew(vec2 u,vec3 n,vec3 l,float t){
    vec2 cell=floor(u);
    float h=hash12(cell+113.);
    vec2 center=cell+.28+.44*hash22(cell+7.);
    float radius=.021+.149*h*h*h*h;
    if(h<.47)radius=0.;
    if(all(equal(cell,vec2(1.,2.)))){
        center=vec2(1.45,2.46);
        radius=.357;
    }
    if(radius==0.)return flesh(u,n,l);
    float wobble=.031*sin(2.*t+6.28*h)+.012*sin(3.*t);
    vec2 q=(u-center)*vec2(1.+wobble,1./(1.+wobble))/radius;
    float r=length(q)*(.99+.025*gradientNoise(u*8.));
    vec3 b=normalize(vec3(n.z,0.,-n.x));
    vec3 up=cross(n,b);
    vec2 lightDir=normalize(vec2(dot(l,b),dot(l,up))+.00001);
    float shade=1.-.76*(1.-smoothstep(.85,1.31,length(q+.32*lightDir)))*(1.-smoothstep(1.,1.20,r));
    if(r>=1.)return flesh(u,n,l)*shade;
    float z=sqrt(max(0.,1.-r*r));
    vec3 N=normalize(vec3(q,z+.16)+.28*n);
    vec3 V=vec3(0.,0.,1.);
    vec3 D=refract(-V,N,.751);
    vec2 hit=u+radius*z*vec2(dot(D,b),dot(D,up))/max(.45,-dot(D,n));
    vec3 c=flesh(hit,n,l)*(.09+.7*z);
    float caustic=exp(-84.*(r-.79)*(r-.79))*smoothstep(.39,.87,-dot(q,lightDir));
    c+=vec3(1.,.074,.006)*caustic*(.35+.82*smoothstep(.1,.32,radius));
    vec3 R=reflect(-V,N);
    float F=.032+.968*pow(1.-clamp(N.z,0.,1.),5.);
    vec3 sky=mix(vec3(.016,.002,.004),vec3(.43,.65,.88),smoothstep(.36,.48,R.y+.18*R.x));
    vec3 H=normalize(l+V);
    c=mix(c,sky,F);
    c+=vec3(1.,.93,.81)*(16.*glint(N,H,630.)+.24*glint(N,H,26.)+4.*glint(N,normalize(H+vec3(.18,.04,.0)),950.));
    c+=vec3(.56,.82,1.)*glint(N,normalize(vec3(-.82,.15,.61)),160.);
    return c;
}
vec3 exposure(vec2 uv,float t,vec2 aperture){
    vec2 p=rot2(ANGLE)*(uv+vec2(.68,.57)-.04*vec2(cos(t),sin(t)));
    p/=vec2(1.82,2.27);
    p.x/=1.+.21*p.y;
    float depth=sqrt(max(0.,1.-dot(p,p)));
    p+=aperture*(.75/iResolution.y+.025*max(0.,abs(depth-.89)-.042));
    if(dot(p,p)>=1.)return garden(uv,t);
    float z=sqrt(max(.000001,1.-dot(p,p)));
    vec2 u=vec2(atan(p.x,z)*sqrt(1.-p.y*p.y),asin(p.y))*vec2(1.,1.14)*DENSITY;
    vec3 l=normalize(vec3(-.17+.47*cos(t),.94,.07+.13*sin(t)));
    return dew(u,vec3(p,z),l,t)*(.23+.88*smoothstep(-.41,.36,p.y-.56*p.x+.12*cos(t)));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    float t=6.2831853*fract(iTime/3.);
    vec3 c=vec3(0.);
    for(int i=0;i<SAMPLES;i++){
        float a=float(i)*2.39996+6.2831853*hash12(floor(fragCoord));
        vec2 lens=vec2(cos(a),sin(a))*sqrt((float(i)+.5)/float(SAMPLES));
        c+=tonemapAgX(exposure(uv,t,lens)*1.32);
    }
    fragColor=vec4(linearToSrgb(c/float(SAMPLES)),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
