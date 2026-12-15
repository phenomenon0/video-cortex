#version 300 es
// vec3 fresnelSchlick(float u, vec3 f0) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/shading/fn-184-fresnelSchlick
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
// MORPHO — rain in the understory
// @render time=1.32
#define DEBUG_MODE 0 // 5 isolates the water Fresnel weight at 4x
#define SAMPLES 20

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
// Random float in [0,1) for an integer-valued input.
float hash11(float p) { return uintToUnit(pcgHash(uint(int(floor(p))))); }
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

// ---- shader-skills library: shading ----
// Schlick Fresnel. u is VoH for lights and NoV for environment reflections and rims. f0 = 0.04 for dielectrics (plastic, skin, stone, water ~0.02); for metals f0 = base color.
vec3 fresnelSchlick(float u, vec3 f0) {
    float m = clamp(1.0 - u, 0.0, 1.0);
    float m2 = m * m;
    return f0 + (1.0 - f0) * (m2 * m2 * m);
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
const float waterF0=.02;
const float contactHeight=.44; // centre height in radii
float phase; // one cycle every three seconds
vec3 sun;
float bell(float x){return exp(-x*x);}
float cut(float x,float w){return 1.-smoothstep(-w,w,x);}

// Warp into the fan of cells between veins.
vec3 wing(vec2 p){
    float y=p.y-.36*p.x+.11*p.x*p.x;
    float u=p.x+.27*y;
    float v=y/max(.23,1.+.19*p.x)+.035+.032*sin(3.1*u+2.*y);
    float grain=gradientNoise(p*47.);
    float d=abs(fract(v*1.24)-.5)*.806;
    float fork=abs(v+.403+.51*max(0.,u-.33));
    d=min(d,fork);
    float drift=gradientNoise(vec2(u*3.,v*7.));
    vec2 q=vec2(16.*u+1.19*sin(6.*v)+drift,22.*v+.55*sin(5.*u+3.*v)+.3*drift);
    q+=.42*vec2(gradientNoise(.44*q),gradientNoise(.37*q+17.));
    // Shingles grow toward the margin. Resolve overlaps in root order.
    float a=.5,h=0.,b=0.,ribs=0.,w=.5;
    for(int i=-1;i<=1;i++){
        float row=floor(q.x)+float(i);
        float k=q.y+.5*row+.32*hash11(row);
        for(int j=-1;j<=1;j++){
            vec2 cell=vec2(row,floor(k)+float(j));
            vec2 r=hash22(cell);
            float x=q.x-row+.53*(r.x-.5);
            float z=(k-cell.y-.5+.21*(r.y-.5)+.12*x*(r.x-.5))/(1.04+.29*r.y);
            float rib=39.*z+4.*r.y;
            float edge=x-1.31*z*z+.047*cos(rib)+.035*grain;
            if(edge>0. && abs(z)<.505 && x<2.4){
                a=r.x; w=r.y; h=z; b=edge; ribs=cos(rib);
            }
        }
    }
    float tilt=.38*p.x+.8*p.y+.28*sin(phase)+.26*drift+.39*(a-.5)+.22*h-.19;
    float flash=bell(tilt*2.5);
    vec3 pigment=mix(vec3(.009,.038,.168),vec3(.004,.39,.54),smoothstep(-.31,.53,tilt+.45*w));
    float margin=u+.17*sin(7.8*v)+.22*drift+.2*a;
    pigment=mix(pigment,vec3(.054,.029,.018),smoothstep(.83,1.04,margin));
    // Broken submarginal markings follow the cell, including worn edges.
    vec2 mark=vec2(u,v)-vec2(1.26,.01);
    mark.x-=.32*mark.y;
    float spot=length(mark*vec2(1.23,1.55));
    spot=min(spot,length((mark-vec2(.033,.19))*vec2(2.2,3.2)));
    spot=min(spot,length((mark-vec2(-.048,-.185))*vec2(1.8,3.7)));
    spot+=.062*a+.069*drift+.021*grain;
    pigment=mix(pigment,vec3(1.24,.85,.46),cut(spot-.19,.022));
    float ridge=(.68+.32*ribs)*(.38+.62*cut(abs(h)-.41,.11));
    float relief=(.26+.74*smoothstep(.0,.26,b))+.52*bell((b-.037)*33.);
    vec3 c=pigment*(.42+1.95*flash)*(.41+1.02*a)*ridge*relief;
    c+=vec3(.27,.48,.57)*bell((tilt+.12*ribs)*11.)*ridge*relief*w*w;
    // Scales creep up the sides of the vein, leaving its crown exposed.
    float vein=d+.002*grain-.004*drift;
    float lip=.008*(w-.5)+.004*cos(h*6.);
    float width=max(.007,.019-.005*p.x);
    vec3 chitin=vec3(.015,.009,.008)*(.8+grain)+vec3(.083,.072,.052)*bell((vein/width-.57)*4.)*max(.0,.69+grain+drift);
    return mix(chitin,c*(1.-.72*bell(vein/.053)),smoothstep(width+lip,width+lip+.006,vein));
}
vec3 canopy(vec3 r){
    float hole=r.y-.3*r.x+.36*gradientNoise(3.1*r.xy+1.5*r.z)+.18*gradientNoise(9.*r.yz);
    vec3 sky=vec3(.038,.06,.09)+vec3(2.,3.3,4.3)*smoothstep(.29,.42,hole);
    float angle=length(r-sun);
    sky+=vec3(1.,.83,.57)*(310.*cut(angle-.085,.012)+21.*bell(angle*4.));
    sky+=vec3(32.,16.,4.)*bell(length(r-vec3(.84,.47,.27))*8.);
    sky+=vec3(6.,9.,12.)*bell((r.y-.86-.3*r.x)*19.);
    return sky;
}
vec3 picture(vec2 p){
    vec2 q=vec2(0.);
    float dist=99.,rad=.1,shadow=1.;
    vec2 shape=vec2(1.);
    vec3 drops[12]=vec3[12](
        vec3(-.31,-.036,.425),vec3(.72,.268,.184),vec3(-.96,-.48,.097),
        vec3(.35,.535,.056),vec3(.466,.418,.034),vec3(.81,-.48,.087),
        vec3(-1.23,.05,.146),vec3(-.88,.182,.043),vec3(-.18,.51,.04),
        vec3(.545,-.37,.029),vec3(-1.10,-.338,.026),vec3(.20,-.268,.053));
    for(int i=0;i<12;i++){
        float r=drops[i].z;
        // Pinned beads flex slightly in the breeze. Opposite changes of
        // the two axes preserve volume. The smaller beads lead the large one.
        float stretch=1.+.032*sin(2.*phase-4.*r)+.019*cos(phase+float(i));
        vec2 axes=vec2(stretch,1./stretch);
        vec2 s=(p-drops[i].xy)/(r*axes);
        vec2 offset=s+.60*sun.xy;
        shadow*=1.-.89*cut(length(offset)-1.04,.55);
        shadow*=1.-.72*bell((length(s)-.87)*3.);
        if(length(s)<dist){q=s;dist=length(s);rad=r;shape=axes;}
    }
    if(dist>=1.){
#if DEBUG_MODE == 5
        return vec3(0.);
#else
        return wing(p)*shadow;
#endif
    }
    float height=sqrt(max(0.,1.-dist*dist));
    vec3 n=normalize(vec3(q/shape,height));
    // Orthographic view along -Z gives NoV = n.z.
    vec3 F=fresnelSchlick(n.z,vec3(waterF0));
    vec3 ray=vec3(0,0,-1);
    vec3 T=refract(ray,n,.75);
    vec2 foot=q*shape-T.xy*(contactHeight+height)/T.z;
    // Broad caustic on the sunward ray bundle's far side.
    float focus=bell(length(foot+.72*sun.xy)*3.7);
    vec3 c=wing(p+rad*(foot-q*shape))*(.21+6.5*focus);
    c+=vec3(1.2,.76,.29)*bell(length(foot+.62*sun.xy)*13.);
    vec3 R=reflect(ray,n);
    vec3 env=canopy(R);
    // A grazing ray sees the adjacent wing reflected back into the bead.
    if(R.z<0.){
        vec2 hit=p+rad*R.xy*(height+contactHeight)/max(.18,-R.z);
        vec3 bounce=wing(hit)*1.5;
        // Wing cuticle catches skylight near the horizon.
        vec3 cuticle=fresnelSchlick(-R.z,vec3(.045));
        bounce=mix(bounce,canopy(vec3(R.xy,-R.z)),cuticle);
        bounce+=vec3(.6,1.3,1.6)*bell((R.z+.89)*11.)*smoothstep(-.45,.5,-q.x+q.y);
        env=mix(env,bounce,smoothstep(0.,.28,-R.z));
    }
#if DEBUG_MODE == 5
    return F*4.;
#endif
    return mix(c,env,F);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    sun=normalize(vec3(-.65+.34*sin(phase),.62+.24*cos(phase),.52));
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 c=vec3(0.);
    for(int j=0;j<SAMPLES;j++){
        float f=float(j)+.5;
        float angle=f*2.399963;
        vec2 disc=vec2(cos(angle),sin(angle))*sqrt(f/float(SAMPLES));
        float blur=.008*pow(abs(uv.y-.48*uv.x-.11),2.);
        vec2 p=uv+disc*(1.25/iResolution.y+blur);
        c+=tonemapAgXPunchy(picture(p)*1.97*exp(-.43*dot(p,p)));
    }
    fragColor=vec4(linearToSrgb(c/float(SAMPLES))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
