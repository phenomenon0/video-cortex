#version 300 es
// vec3 curlNoise(vec3 p) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-056-curlNoise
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
// Divergence-free 2D flow field: the curl of scalar gradient noise. Particles advected by it swirl without bunching up.
vec2 curlNoise(vec2 p) {
    vec3 n = gradientNoiseD(p);
    return vec2(n.z, -n.y);
}
// Divergence-free 3D flow field: the curl of a vector potential whose components are three decorrelated gradientNoiseD fields. Analytic, so it costs three noise evaluations and no finite differences.
vec3 curlNoise(vec3 p) {
    vec3 a = gradientNoiseD(p).yzw;                                   // grad of potential.x
    vec3 b = gradientNoiseD(p + vec3(31.416, -47.853, 12.793)).yzw;   // grad of potential.y
    vec3 c = gradientNoiseD(p + vec3(-23.719, 18.274, -56.183)).yzw;  // grad of potential.z
    return vec3(c.y - b.z, a.z - c.x, b.x - a.y);
}
// Cellular (Worley/Voronoi) noise. Returns vec4(F1, F2, nearestCell.xy). F1 = distance to nearest feature point, F2 = second nearest. nearestCell is integer-valued, so hash it for per-cell randomness. jitter in [0,1] (0 = regular grid). Searches 3x3 cells. F2 can be slightly off at jitter 1.
vec4 voronoi(vec2 p, float jitter) {
    vec2 ip = floor(p), fp = fract(p);
    float f1 = 8.0, f2 = 8.0;
    vec2 nearest = vec2(0.0);
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        float d = dot(r, r);
        if (d < f1) { f2 = f1; f1 = d; nearest = ip + g; }
        else if (d < f2) { f2 = d; }
    }
    return vec4(sqrt(f1), sqrt(f2), nearest);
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
// After the wish • orthographic macro, units at 540p
// @render time=0.45
const float TURBULENCE=1.17;
const int SLICES=128;
float bell(float x){return exp(-x*x);}
float grain(vec3 p){return valueNoise(p)-.5;}
vec3 room(vec2 u){
    vec3 c=vec3(.006,.022,.042)*(.12+1.2*bell(length(u-vec2(-210,300))/270.));
    for(int i=0;i<24;i++){
        vec3 h=hash33(vec3(i,4,7));
        vec2 p=(h.xy-.5)*vec2(1320,840)+vec2(154,15);
        float r=length(u-p)/(39.+98.*h.z);
        c+=mix(vec3(.006,.018,.035),vec3(.063,.022,.004),step(.5,h.x))*
           (.08+.92*h.y*h.y)*(1.-smoothstep(.79,1.15,r)+.34*bell(r*.61));
    }
    return c;
}
// Soft faceted charcoal on a rounded square splint.
vec2 surface(vec3 p){
    vec3 q=p;
    q.yz=mat2(.88,-.475,.475,.88)*p.yz;
    float burnt=smoothstep(-255.,-155.,p.x);
    q.y+=burnt*6.;
    vec2 b=abs(q.yz)-vec2(27.-5.*burnt);
    float wood=max(p.x,length(max(b,0.))+min(0.,max(b.x,b.y))-3.);
    wood+=grain(q*vec3(.028,.27,.27))*(.9+2.*burnt);
    float head=length(p*vec3(.73,1.,1.))-60.-p.x*.095;
    head+=14.*grain(p*.043)+6.*grain(p*.124)+1.6*grain(p*.35);
    return vec2(min(wood,head),float(head<wood));
}
float dist(vec3 p){return surface(p).x;}
// Shrinkage fractures follow the grain on the shaft.
vec3 crust(vec2 p,float head){
    vec2 q=p*mix(vec2(.016,.116),vec2(.042,.053),head);
    q+=.31*vec2(valueNoise(q*2.1),valueNoise(q*2.4+6.1));
    q+=.12*vec2(valueNoise(p*.29),valueNoise(p*.28+15.));
    vec4 cell=voronoi(q,.94);
    float gap=cell.y-cell.x;
    float chip=hash12(cell.zw);
    float pores=valueNoise(p*.54);
    float shell=smoothstep(.008,.19,gap)*(.45+.55*chip)+.22*pores;
    return vec3(shell,1.-smoothstep(.0,.092,gap),pores);
}
vec3 splint(vec2 xy,float t,vec3 bg){
    if(xy.x>106.||abs(xy.y)>78.)return bg;
    vec3 p=vec3(xy,78.);
    for(int i=0;i<74;i++){
        float d=dist(p);
        if(d<.12)break;
        p.z-=.54*d;
        if(p.z< -44.)return bg;
    }
    vec2 hit=surface(p);
    if(hit.x>.3)return bg;
    float head=hit.y;
    vec2 e=vec2(.55,0);
    vec3 n=normalize(vec3(dist(p+e.xyy)-dist(p-e.xyy),dist(p+e.yxy)-dist(p-e.yxy),
                           dist(p+e.yyx)-dist(p-e.yyx))+vec3(0,0,.0001));
    vec2 uv=p.xy+vec2(.23,.19)*p.z;
    vec3 ash=crust(uv,head);
    float burnt=smoothstep(-265.,-178.,p.x+32.*grain(p*.052)+25.*n.y);
    vec2 grad=vec2(crust(uv+e.xy,head).x,crust(uv+e.yx,head).x)-ash.x;
    vec3 m=normalize(n-vec3(grad,0)*burnt*2.);
    vec3 l=normalize(vec3(.28,.82,.35));
    float shadow=1.;
    for(int i=1;i<=9;i++){
        float s=float(i*i)*1.55;
        shadow=min(shadow,clamp(3.*dist(p+l*s)/s,0.,1.));
    }
    float contact=mix(smoothstep(66.,116.,-p.x),1.,head);
    float fiber=valueNoise(vec2(p.x*.019,p.y*.57+p.z*.13+grain(p*.043)*.32));
    float soot=smoothstep(-218.,-155.,p.x+32.*grain(p*.041));
    float flakes=smoothstep(-.17,.23,grain(p*.058)+.43*grain(p*.26)+.22*n.y);
    float cover=mix(.085,1.,flakes)*(.36+.64*soot);
    vec3 base=mix(vec3(.75,.40,.16)*(.32+fiber),vec3(.17,.163,.15)*ash.x*ash.x*cover,burnt);
    float diffuse=max(dot(l,m),0.);
    float spec=pow(max(0.,dot(m,normalize(l+vec3(0,0,1)))),23.);
    vec3 c=(base*diffuse+.068*spec)*shadow*vec3(1.45,1.89,2.3);
    c+=base*(.06+.15*contact)+base*vec3(.46,.18,.05)*max(0.,-m.y);
    float pulse=.77+.16*sin(t*2.+p.x*.06)+.07*cos(3.*t+p.y*.09);
    float coal=smoothstep(-.18,.21,grain(p*.036+1.7)+.25*grain(p*.22)-.12*n.y);
    float heat=bell((p.x+68.+24.*grain(p*.049))/88.)*(.6+grain(p*.072));
    float fire=heat*pulse*(.04+ash.y*5.6+pow(ash.z,6.))*(.08+coal)*soot;
    c+=vec3(3.*fire,.46*fire*fire,.036*fire*fire*fire);
    return c;
}
// Integrate a hollow smoke filament across its depth. The circular
// noise path closes at 3 s. Phase delay carries each fold upward.
vec3 plume(vec2 uv,float t){
    float h=uv.y-43.;
    if(h<=0.)return vec3(0);
    float a=t-.019*h;
    float wind=smoothstep(0.,225.,h);
    float w=7.+.228*h;
    float x=uv.x-15.-h*(.16+wind*.76+.23*sin(a)+.09*sin(2.*a+1.));
    if(abs(x)>5.*w)return vec3(0);
    float sum=0.;
    for(int i=0;i<SLICES;i++){
        vec3 p=vec3(x,h,(float(i)+.5-float(SLICES)*.5)*6.*w/float(SLICES));
        vec3 q=vec3(p.x*.013+.78*sin(a),.83*cos(a),p.z*.014);
        vec3 v=curlNoise(q+3.2);
        p+=w*TURBULENCE*.66*v;
        // Use the displaced height as the travel time for smaller folds.
        float b=t-.019*p.y;
        vec3 eddy=curlNoise(vec3(p.x*.028+1.4*sin(b),1.6*cos(b),p.z*.025)+1.2);
        p+=w*TURBULENCE*.21*eddy;
        float r=length(p.xz)/w+.11*TURBULENCE*eddy.y;

        sum+=(bell((r-.72)/.19)+.18*bell(r))*clamp(1.+.38*TURBULENCE*eddy.y,.1,2.);
    }
    return mix(vec3(2.,.35,.08),vec3(.46,.73,1.),smoothstep(0.,85.,h))*sum*
       smoothstep(3.,24.,h)*4.55/(float(SLICES)*(1.+.009*h));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(fragCoord-.5*iResolution.xy)*540./iResolution.y+vec2(147,101);
    float t=6.2831853*fract(iTime/3.);
    vec2 p=mat2(.973,-.231,.231,.973)*uv;
    vec3 bg=room(uv);
    vec3 c=bg;
    if(p.x<110.&&abs(p.y)<82.){
        c=vec3(0);
        for(int i=0;i<4;i++){
            vec2 off=vec2((i*2+i/2+1)%4,i)*.25-.375;
            off*=1.+1.65*smoothstep(190.,345.,-p.x);
            c+=.25*splint(p+off*540./iResolution.y,t,bg);
        }
    }
    vec3 smoke=plume(uv,t);
    // A finer thread peels off the smouldering wood behind the head.
    vec2 tail=uv+vec2(104.,49.);
    tail.x-=.11*tail.y;
    if(tail.y<270.)
        smoke+=.32*(1.-smoothstep(42.,270.,tail.y))*plume(tail*vec2(1.62,1.),t+.43);
    c=c*exp(-.59*smoke.g)+smoke;
    c+=vec3(.026,.002,.0001)*bell(length(p+vec2(53,0))/108.);
    fragColor=vec4(linearToSrgb(tonemapAgX(c))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
