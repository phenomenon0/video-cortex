#version 300 es
// float smoothVoronoi(vec2 p, float k) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-059-smoothVoronoi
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
// Sepia • the passing shadow
// @render time=0.4
#define DEBUG_MODE 0 // 1 pigment field, 2 skin normal, 5 signal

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
// Smooth Voronoi: a soft-min of distances to feature points. Cells become blobs with no creases. k controls smoothness (large = sharper; around 8-32). Searches 5x5 cells so low k has no seams.
float smoothVoronoi(vec2 p, float k) {
    vec2 ip = floor(p), fp = fract(p);
    float acc = 0.0;
    for (int j = -2; j <= 2; j++)
    for (int i = -2; i <= 2; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + hash22(ip + g) - fp;
        acc += exp2(-k * length(r));
    }
    return -log2(acc) / k;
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
const float softK=8.0, sharpK=31.0;
const float period=3.0;
float bell(float x) { return exp(-x*x); }
float lobe(vec3 a,vec3 b,float power) { return pow(max(dot(a,b),0.0),power); }

// Local coordinates of the sloping socket. A heavy brow overhangs the globe.
vec2 socket(vec2 p) {
    return vec2(p.x/.90,(p.y+.068*p.x*p.x+.032*sin(4.0*p.x))/.54);
}
struct Skin { float h; float rim; float cell; float signal; float grain; float band; };
Skin mantle(vec2 p,float t) {
    vec2 q=socket(p);
    float r=length(q);
    float s=fbm(p*3.3,5);
    float rim=r-1.0+.09*s+.04*q.x*q.y;
    float wave=.5+.5*cos(3.1*p.x-.9*p.y+2.2*s-t);
    float signal=smoothstep(.04,.96,wave);
    vec2 st=p*vec2(3.9,5.6)+vec2(.75*s,.35*fbm(p*4.0+11.,4)+.25*sin(4.*p.x));
    float cell=smoothVoronoi(st,mix(sharpK,softK,signal));
    float grain=smoothVoronoi(p*25.0+1.7*st,14.0);
    float band=fbm(p*vec2(1.7,4.0),4);
    float fold=rim+.1*s+.047*sin(q.x*6.+q.y*3.);
    float h=.145*bell((rim-.155)/.195)+.032*bell((rim-.035)/.045)
           +(.066+.08*band)*bell((fold-.49)/.144)
           +.034*bell((fold-.81)/.19)+.105*band+.035*s;
    h+=smoothstep(.04,.38,rim)*(.027*bell(cell*2.3)+.0038*bell(grain*2.5));
    h+=.0019*fbm(p*42.,3);
    return Skin(h,rim,cell,signal,grain,band);
}

vec3 hide(vec2 p,Skin m,vec3 n,vec3 light,float blur) {
    float edge=m.cell-.22*m.signal+.11*m.band;
    float copper=smoothstep(.14,.46,edge);
    float fleck=smoothstep(.09,.3,m.grain+.14*m.signal);
    vec3 base=mix(vec3(.083,.014,.006),vec3(.69,.255,.065),copper);
    float blue=smoothstep(.32,.54,edge+.42*m.band);
    base=mix(base,vec3(.018,.196,.19),blue);
    base=mix(base,vec3(.74,.56,.28),.69*bell((edge-.46)*13.));
    base*=mix(.18,1.,fleck);
    base+=vec3(.44,.68,.59)*smoothstep(.52,.75,m.grain)*blue;
    base=mix(vec3(.25,.085,.034)*(1.+m.band),base,smoothstep(.03,.27,m.rim));
    float ao=smoothstep(-.04,.13,m.rim)*(.64+.36*smoothstep(-.05,.09,m.h));
    float spec=lobe(n,normalize(light+vec3(0,0,1)),mix(96.,21.,blur));
    vec3 diff=vec3(.092,.116,.145)+vec3(1.4,1.08,.79)*max(dot(n,light),0.);
    vec3 lit=base*diff+vec3(.72,.88,1.)*spec*.54;
    lit+=vec3(.037,.19,.25)*lobe(n,normalize(vec3(.9,.25,.25)),6.);
    // Broad compression shadow beneath the orbital fold.
    float under=smoothstep(.0,.6,-socket(p).y)*bell((m.rim-.32)*8.);
    float sheen=bell((m.rim-.035)*47.)*max(0.,-socket(p).y);
    return lit*ao*(1.-.58*under)+vec3(.12,.26,.29)*sheen*(.5+m.band);
}

// Reflected water surface seen in the convex cornea
vec3 sea(vec3 ray,float t) {
    vec2 v=ray.xy;
    vec2 swell=vec2(.045*sin(t),.042*cos(t));
    float ripple=fbm(v*vec2(5.,16.)+swell*4.,5);
    float sky=smoothstep(.25,.95,v.y+.25*ripple);
    float strip=bell((v.y-.71-.09*ripple)*17.)*bell((v.x+.32)*2.9);
    vec3 col=vec3(.095,.29,.42)*sky*(.75+ripple);
    col+=vec3(.72,.92,1.)*strip*(.42+.76*ripple);
    col+=vec3(7.,6.4,5.)*bell(length((v-vec2(-.49,.68)-swell*.38)*vec2(25.,46.)));
    float glitter=bell((v.y-.59-.14*ripple)*38.)*smoothstep(.06,.31,ripple);
    col+=vec3(2.,3.,3.)*glitter*bell((v.x+.41)*3.);
    return col;
}

vec3 globe(vec2 q,float rim,float t,float px) {
    vec3 n=normalize(vec3(q*vec2(.67,.52),sqrt(max(.08,1.-dot(q,q)*.41))));
    vec3 ray=reflect(vec3(0,0,-1),n);
    vec2 a=q-vec2(.056*tanh(3.*sin(t-.5)),.023*cos(t));
    a*=1.-.075*dot(a,a);
    float x=a.x;
    float y=a.y-.115*cos(7.7*x)+.15*cos(3.9*x)+.063;
    float slit=.172+.038*cos(t-.25);
    float pupil=length(vec2(x/.755,y/slit))+.017*fbm(a*47.,3);
    // Project the pixel footprint onto the curved slit, including its tips.
    float slope=.8855*sin(7.7*x)-.585*sin(3.9*x);
    float dy=y/(slit*slit);
    float aa=px*clamp(length(vec2((x/.570025+dy*slope)/.90,dy/.54))*.52,.84,6.);
    float mask=smoothstep(1.-aa,1.+aa,pupil);
    // Relax the pupil bend toward the limbus; fibres fork around crypts.
    vec2 v=vec2(x,mix(y,a.y,.26+.71*smoothstep(.26,.91,length(a))));
    v+=.011*vec2(fbm(a*16.,4),fbm(a*22.+31.,4));
    float r=length(v);
    vec2 d=v/max(.055,r);
    float folds=fbm(d*9.+r*2.,4);
    float ridges=fbm(d*vec2(36.,29.)+r*3.2+folds*.66,3);
    float threads=gradientNoise(d*86.+r*6.+ridges);
    float f=folds*.84+ridges+.49*threads;
    float crypt=smoothVoronoi(a*vec2(19.,12.)+2.*folds,13.);
    float collar=bell((r-.54-.09*folds)*8.);
    f+=.16*fbm(a*88.,3)+collar*.5*(crypt-.49);
    float rings=sin(38.*r+folds*7.+ridges*3.);
    vec3 iris=mix(vec3(.085,.024,.012),vec3(.97,.56,.17),smoothstep(-.45,.48,f+.12*rings));
    iris=mix(iris,vec3(.067,.235,.216),smoothstep(.56,.97,length(q))*clamp(.7+folds,0.,1.));
    iris*=.64+.36*smoothstep(.03,.24,crypt)+.18*folds;
    iris+=vec3(.35,.23,.09)*collar*bell((crypt-.46)*12.);
    iris*=.25+.75*smoothstep(1.,1.43,pupil);
    iris+=vec3(.89,.45,.09)*bell((pupil-1.12)*17.);
    float shadow=smoothstep(.0,.21+.41*max(q.y,0.),-rim);
    iris*=shadow*(.56-.42*q.y)*(.92+.39*q.x)*(.34+.66*bell(length(q)*1.26));
    vec3 eye=mix(vec3(.0007,.0014,.0022),iris,mask);
    eye+=vec3(.007,.019,.032)*bell((ray.y-.18)*2.8)*bell((ray.x+.32)*2.);
    eye+=sea(ray,t)*smoothstep(.0,.12,-rim);
    eye+=vec3(.056,.145,.19)*bell((rim+.05)*32.)*max(-q.y,0.);
    return eye;
}

vec3 sampleScene(vec2 uv,float t,float px,vec2 jitter) {
    vec2 p=mat2(.974,-.226,.226,.974)*uv+vec2(.235,.025);
    float defocus=smoothstep(.91,2.08,length(p*vec2(.88,1.3)));
    p+=jitter*(px+.034*defocus);
    Skin m=mantle(p,t);
    float e=.0035+.008*defocus;
    vec2 grad=vec2(mantle(p+vec2(e,0),t).h, mantle(p+vec2(0,e),t).h)-m.h;
    vec3 n=normalize(vec3(-grad/e+p*.34,1));
    vec3 light=normalize(vec3(-.52,.87,.38));
    vec3 col=hide(p,m,n,light,defocus);
    if(m.rim<.015) col=mix(globe(socket(p),m.rim,t,px),col,smoothstep(-.013,.013,m.rim));
    col*=exp(-.62*dot(uv,uv)+.32*uv.y);
    if(DEBUG_MODE==1) col=vec3(m.cell);
    if(DEBUG_MODE==2) col=.5+.5*n;
    if(DEBUG_MODE==5) col=vec3(m.signal);
    return tonemapAgX(max(col,vec3(0))*2.2);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord) {
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    float t=6.28318530718*fract(iTime/period);
    vec3 sum=vec3(0);
    for(int i=0;i<8;i++) {
        float phi=float(i)*2.39996+hash12(fragCoord)*6.28318;
        vec2 offset=sqrt((float(i)+.5)/8.)*vec2(cos(phi),sin(phi))*.59;
        sum+=sampleScene(uv,t,2./iResolution.y,offset);
    }
    fragColor=vec4(linearToSrgb(sum/8.)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
