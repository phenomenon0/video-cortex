#version 300 es
// float remap(float x, float a, float b, float c, float d) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/common/fn-006-remap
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
// Sunbreak • Light moving through the canopy
// @render time=1.15
#define DEBUG_MODE 0

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;
// Linear remap of x from [a,b] to [c,d] (unclamped).
float remap(float x, float a, float b, float c, float d) {
    return c + (d - c) * (x - a) / (b - a);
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
const float R=.717;
const float OPEN=.354, CLOSED=.076;
const float TURN=6.283185307;
float sqLen(vec2 v){return dot(v,v);}
float bell(float v){return exp(-v*v);}
float spot(vec2 v){return exp(-sqLen(v));}

// Reflection in the clear spectacle. A gap in the crown, branches and sun.
vec3 crown(vec2 p,float phase,float light){
    vec3 n=vec3(p,sqrt(max(.01,1.-dot(p,p))));
    vec3 v=reflect(vec3(0,0,-1),n);
    vec2 s=v.xy-vec2(-.33+.052*sin(phase),.48);
    vec2 u=s*vec2(.94,1.6);
    float tree=fbm(u*4.5,5)+.33*fbm(u*36.,3);
    float sky=smoothstep(-.085,.07,.38-length(u)+.42*tree);
    float limb=abs(u.x+.26+.4*u.y+.023*fbm(u*8.,3));
    sky*=smoothstep(.011,.037,limb);
    vec3 env=vec3(.32,.58,.89)*sky*(.105+.33*spot(u*3.));
    env+=vec3(.014,.032,.058)*smoothstep(.04,.8,v.y);
    env+=vec3(1.,.91,.68)*(.43*spot(s*13.)+15.*spot(s*42.))*(.17+light);
    env+=vec3(.08,.16,.17)*bell((v.y+.67+.19*v.x)/.054)*spot((v.xy-vec2(.44,-.77))*4.);
    return env;
}

vec3 eye(vec2 p,float light,float phase,float px){
    float r=max(length(p),.00001);
    vec2 dir=p/r;
    float width=remap(.5-.5*cos(phase-.39),0.,1.,OPEN,CLOSED);
    // Shallow scallops along the aperture increase as the muscle contracts.
    float h=.53;
    float pinch=.19*bell(width/.16);
    float baseRadius=1./max(length(dir/vec2(width,h)),.1);
    float w=width*(1.+pinch*cos(23.*baseRadius*dir.y));
    float pupil=1./max(length(dir/vec2(w,h)),.1);
    float t=remap(r,pupil,R,0.,1.);
    #if DEBUG_MODE == 5
    return vec3(t,1.-t,0.);
    #endif
    // Material space, pinned at the limbus. Extrapolate inside the pupil
    // for the antialiased lip, then mask the opaque interior.
    vec2 q=dir*mix(.325,R,t);
    float cloud=fbm(q*9.,4);
    float lace=fbm(q*33.,4);
    vec2 across=vec2(-dir.y,dir.x);
    vec2 strand=dir+across*(.062*cloud+.013*lace);
    float f=fbm(strand*39.+dir*t*3.,3);
    float g=fbm(strand*13.+dir*t*1.6,4);
    float filament=fbm((dir+across*(.038*cloud+.006*lace))*83.+dir*t*5.,2);
    float fleck=fbm(q*84.,3);
    float folds=t+.22*g+.12*cloud+.052*lace;
    float crypt=smoothstep(.04,.24,g-.32*lace+.19*cloud);
    vec3 iris=mix(vec3(.67,.126,.01),vec3(.86,.52,.106),smoothstep(.04,.46,folds));
    iris=mix(iris,vec3(.16,.235,.116),smoothstep(.47,1.05,folds+.49*cloud));
    iris*=exp(1.83*f+1.25*g+1.28*lace+cloud+1.36*filament+.94*fleck);
    iris*=1.-.87*smoothstep(.22,.36,cloud+.36*lace+.18*fleck);
    iris*=1.-.89*crypt*(1.-smoothstep(.24,.68,t));
    iris*=1.-.83*bell((folds-.28)/.049);
    iris+=vec3(.63,.36,.097)*bell((folds-.33)/.025);
    iris*=.034+.966*smoothstep(.015,.118,t+.026*lace);
    iris*=1.-.97*smoothstep(.74,.99,t+.13*g+.05*lace);
    iris*=.076+1.12*smoothstep(-.39,.52,-p.y+.42*p.x+.093*cloud);
    float edge=(length(p/vec2(w,h))-1.)*min(w,h);
    vec3 c=mix(vec3(.0007,.0013,.002),iris,smoothstep(-px,px,edge));
    c+=crown(p,phase,light);
    return c;
}

// Polar rows gather into a narrow raised lip at the orbit.
// x runs along the radius, y around it. Wrap cell IDs at the cut.
vec3 skin(vec2 p,float rim){
    float r=length(p);
    vec2 d=p/r;
    float a=atan(p.y,p.x);
    float grain=fbm(p*5.,4);
    float band=fbm(p*2.2,4);
    vec2 q=vec2(8.*rim+1.35*(1.-exp(-max(0.,rim)*10.)),a*76./TURN);
    q+=vec2(.43*grain,.68*band+.17*sin(a*5.+rim*9.));
    float first=8.,second=8.,id=0.;
    vec2 local=vec2(0.),other=vec2(0.);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 cell=floor(q)+vec2(i,j);
        vec2 key=vec2(cell.x,mod(cell.y,76.));
        vec2 v=q-cell-.5-.78*(hash22(key)-.5);
        float dist=length(v);
        if(dist<first){
            second=first;other=local;
            first=dist;local=v;id=hash12(key);
        }else if(dist<second){second=dist;other=v;}
    }
    float gutter=second-first;
    vec2 slope=local*1.24+(.94*exp(-gutter*13.))*
        (local/max(first,.01)-other/max(second,.01));
    float ring=bell((rim-.049)/.053);
    float ridge=bell((rim-.193)/.13);
    slope.x+=ring*(rim-.049)*29.+ridge*(rim-.193)*8.+.42*max(0.,rim-.27);
    vec2 curl=vec2(-d.y,d.x);
    vec3 pores=valueNoiseD(p*99.);
    vec3 n=normalize(vec3(d*slope.x+curl*slope.y+.116*pores.yz+vec2(.36,p.y*.39),1.));
    vec3 L=normalize(vec3(-.74,.85,.46));
    vec3 H=normalize(L+vec3(0,0,1));
    float lambert=max(0.,dot(n,L));
    float gloss=max(0.,dot(n,H));
    float pigment=band+.52*grain+.22*(id-.5);
    vec3 c=mix(vec3(.007,.052,.056),vec3(.084,.32,.224),smoothstep(-.26,.17,pigment));
    c=mix(c,vec3(.52,.29,.068),smoothstep(.18,.35,pigment+.065*ring));
    c=mix(c,vec3(.29,.165,.044),.68*ring);
    c*=exp(1.23*(id-.5)+.68*grain+.6*(pores.x-.5));
    float occlusion=.11+.89*smoothstep(-.012,.128,gutter);
    c*=vec3(.08,.15,.21)+vec3(1.25,1.,.68)*lambert;
    c+=vec3(.54,.85,1.)*(.11*pow(gloss,9.)+.52*pow(gloss,63.));
    c*=occlusion*(.16+.84*smoothstep(-.005,.038,rim));
    c*=1.-.62*bell((rim-.105)/.036);
    c*=.45+.55*smoothstep(-.65,.53,p.y-.49*p.x+.24*grain);
    return c;
}

vec3 portrait(vec2 uv,float phase,float px){
    float light=.5-.5*cos(phase);
    vec2 p=mat2(.98,.199,-.199,.98)*(uv+vec2(.224,-.01));
    p.x*=1.045;
    float r=length(p);
    float rim=r-.741+.106*p.y*p.y+.026*p.y+.014*fbm(p*8.,4);
    vec3 c=vec3(0.);
    if(rim<px){
        c=eye(p,light,phase,px);
        c*=.065+.935*smoothstep(.0,.086,-rim);
        c+=vec3(.52,.68,.73)*bell((rim+.008+.003*fbm(p*14.,3))/.0027)
            *smoothstep(.31,.95,-p.y+.48*p.x+.85*fbm(p*19.,3));
    }
    if(rim> -px)c=mix(c,skin(p,rim),smoothstep(-px,px,rim));
    float sun=smoothstep(-.52,.22,light*1.15-.62-.46*p.x+.27*p.y);
    c*=(.39+1.42*sun)*exp(-.29*sqLen(uv));
    return tonemapAgX(c);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float px=2./iResolution.y;
    float phase=TURN*mod(iTime,3.)/3.;
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 c=vec3(0.);
    for(int i=0;i<12;i++){
        // Spiral lens samples defocus the receding cheek.
        float angle=float(i)*2.39996;
        vec2 shift=vec2(cos(angle),sin(angle))*sqrt((float(i)+.5)/12.);
        float blur=.009*smoothstep(.94,1.96,length(uv+vec2(.224,-.01)));
        c+=portrait(uv+(px*.59+blur)*shift,phase,px*.38)/12.;
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
