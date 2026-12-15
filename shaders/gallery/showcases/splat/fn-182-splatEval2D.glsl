#version 300 es
// float splatEval2D(vec2 pixelOffsetPx, vec3 conic) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/splat/fn-182-splatEval2D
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

// ---- shader-skills library: splat ----
// Evaluate the 2D elliptical Gaussian weight at `pixelOffsetPx = fragPx - centerPx` for `conic` = inv(cov2D). Smoothly tapers to 0 at 3 sigma (Mahalanobis^2 = 9) to avoid hard bounding-ellipse rings.
float splatEval2D(vec2 pixelOffsetPx, vec3 conic) {
    float q = conic.x * pixelOffsetPx.x * pixelOffsetPx.x
            + 2.0 * conic.y * pixelOffsetPx.x * pixelOffsetPx.y
            + conic.z * pixelOffsetPx.y * pixelOffsetPx.y;
    if (q < 0.0 || q >= 9.0) return 0.0;
    return exp(-0.5 * q) * (1.0 - smoothstep(6.25, 9.0, q));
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
// Daybreak | @render time=0.35
const float TURN = 6.283185307;
const float LIGHT = 1.35;
const float FUR_LENGTH = 0.041; // 3 sigma must fit inside one .125 cell
const float RESPONSE_DELAY = .65; // radians after the sun brightens
const float MINOR_SWING = .115;

// Inverse covariance in the rotated image plane. Axis points down the shaft.
// Offsets and sigmas use the same scene-to-pixel conversion.

float hair(vec2 delta, vec2 axis, vec2 sigma, float px){
    vec2 k = (px*px)/(sigma*sigma);
    vec3 conic = vec3(k.y,0.,k.y)+(k.x-k.y)*axis.xxy*axis.xyy;
    vec2 pixelOffsetPx = delta/px;
    return splatEval2D(pixelOffsetPx,conic);
}

float lid(vec2 p){
    float x=p.x;
    float y=p.y-.09*x*x+.045*x;
    return length(vec2(.742*x,y*(1.+.28*x*x)+.18*x*x*y/sqrt(.009+y*y)))-.693;
}

// Coat whorl: hairs follow the socket, fanning out over the cheek.
vec3 coat(vec2 p,float px,float t){
    vec2 cell=floor(p/.125);
    float shade=0., shine=0.,silver=0.;
    float blur=smoothstep(.91,1.79,length(p));
    for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++){
        vec2 id=cell+vec2(x,y);
        for(int j=0;j<55;j++){
            vec3 h=hash32(id+float(j)*31.42);
            vec2 c=(id+h.xy)*.125;
            vec2 r=hash22(id+float(j)*18.2+7.);
            float d=lid(c);
            vec2 dir=normalize(vec2(.67*c.x,c.y-.09*c.x*c.x)+vec2(.00001));
            float ang=atan(dir.y,dir.x)+1.26*exp(-2.65*abs(d))+.32*sin(c.x*6.+c.y*4.)+.16*sin(c.y*14.-c.x*8.);
            ang+=.43*(r.x-.5)+.016*sin(t+c.x*3.);
            vec2 u=vec2(cos(ang),sin(ang));
            float width=max(.00195,px*.45)+.004*blur*blur;
            float g=hair(p-c,u,vec2(FUR_LENGTH*(.54+.46*r.y),width),px)*.002/width;
            shade+=g*(h.z-.5);
            shine+=g*pow(h.z,11.);
            silver+=g*smoothstep(.962,1.,r.y);
        }
    }
    float d=lid(p);
    float streak=fbm(vec2(p.x*2.,p.y*4.),3);
    float stripe=smoothstep(-.62,.59,sin(11.*p.y-3.*p.x+streak*2.1+2.*shade));
    vec3 tint=mix(vec3(.034,.021,.018),vec3(.38,.151,.046),stripe);
    float cream=1.-smoothstep(.12,.38,d+.09*streak+.12*p.y+.065*shade);
    tint=mix(tint,vec3(.59,.394,.224),cream);
    float key=exp(-2.*pow(abs(p.x+.86+.32*p.y),2.))*(.85+.56*p.y);
    vec3 col=tint*(.37+.58*shine)*exp(.75*shade)+vec3(1.,.79,.51)*(.26*silver+.21*shine);
    return col*(vec3(1.45,.97,.65)*key+vec3(.15,.21,.28)*(.95+.58*p.x));
}

vec3 eye(vec2 p,float px,float t){
    float r=length(p);
    vec2 u=p/max(.00001,r);
    if(r<.105) return vec3(.001,.002,.003);

    float b=.26-MINOR_SWING*cos(t-RESPONSE_DELAY);
    float edge=inversesqrt(dot(u*u,1./vec2(b*b,.548*.548))+.00001);
    float v=clamp((r-edge)/(.864-edge),0.,1.);
    vec2 q=u*(7.+2.*v);
    // Stretch the pigment with the same radial coordinate as the splat centers.
    vec2 stroma=u*mix(.35,.864,v);
    float rough=fbm(stroma*18.,4);
    float fold=fbm(q+.18*rough,4);
    float rays=fbm(u*(41.+4.*v)+rough*.4,3);
    float fibers=0.;
    vec2 bent=p+vec2(-u.y,u.x)*(.008*rough+.005*fold);
    float a=atan(bent.y,bent.x)/TURN+.5;
    for(int j=-17;j<=17;j++){
        float id=mod(floor(a*860.)+float(j),860.);
        vec3 h=hash32(vec2(id,27.));
        float ang=((id+h.x)/860.-.5)*TURN;
        vec2 dir=vec2(cos(ang),sin(ang));
        float start=inversesqrt(dot(dir*dir,1./vec2(b*b,.548*.548)));
        vec2 center=dir*mix(start,.864,h.y);
        fibers+=hair(bent-center,dir,vec2(.032+.09*h.z,max(px*.47,.0028)),px)*h.z;
    }
    float lace=fbm(26.*stroma+fold+rough*.42,4);
    float ring=v+.135*fold+.05*rough+.045*lace;
    float crypt=abs(ring-.31-.12*rays);
    float ridge=exp(-30.*crypt);
    vec3 c=mix(vec3(.74,.258,.031),vec3(.174,.365,.229),smoothstep(.16,.48,ring));
    c*=exp(.86*fold+.75*rays+.36*rough+.54*lace)*(.31+fibers*.33+ridge*.48);
    float scallop=r-edge+.006*rough;
    c*=.16+.94*smoothstep(.0,.13,ring);
    c+=vec3(.48,.24,.066)*exp(-abs(scallop-.014-.006*fold)*120.)*(.7+.5*lace);
    c*=1.-.48*exp(-abs(scallop-.032-.009*rays)*82.);
    c*=1.-smoothstep(.632,.86,r+.04*rough);
    c=mix(vec3(.001,.002,.003),c,smoothstep(-px,2.*px,scallop));
    return c;
}
// Reflection of a break in the canopy across the curved cornea.
vec3 sky(vec2 q,float t){
    vec3 n=vec3(q*.94,sqrt(max(.01,1.-.8836*dot(q,q))));
    vec3 ray=reflect(vec3(0,0,-1),n);
    vec2 w=ray.xy/(1.+.55*ray.z);
    float wind=.014*sin(t+5.*w.x);
    float leaves=fbm(w*8.+wind,5);
    float canopy=smoothstep(.01,.17,w.y+.08+leaves*.29);
    canopy*=smoothstep(-.19,.15,.49-length(w+vec2(.28,-.21))+.21*leaves);
    float sun=length(w-vec2(-.349,.29));
    float disk=1.-smoothstep(.023,.039,sun);
    vec3 cloud=mix(vec3(.32,.57,.91),vec3(1.,.88,.71),exp(-6.*sun));
    vec3 skyColor=cloud*(.155+.053*leaves)*(.035+canopy);
    skyColor+=vec3(1.,.845,.6)*(6.*disk+1.8*exp(-27.*sun)+.22*exp(-8.*sun))*canopy;
    return skyColor*(.53+smoothstep(.19,.96,length(q)));
}

// Guard hairs arch over the socket and cast narrow shadows.
vec3 guards(vec2 p,vec3 col,float px){
    for(int j=0;j<44;j++){
        vec3 h=hash32(vec2(j,17));
        float x=h.x*1.84-.92;
        float y=sqrt(max(.001,.697*.697-.55*x*x))/(1.+.28*x*x)-.16*x*x;
        y+=.09*x*x-.045*x;
        float s=p.x-x;
        float len=.075+.35*h.y;
        float z=s/len;
        float curve=y+.097+(.96*h.z-.69)*s-.064*z*z;
        float width=max(.0015,px*.54);
        float fade=smoothstep(0.,.17,z)*(1.-smoothstep(.47,1.,z));
        float dist=p.y-curve;
        col*=1.-.41*fade*exp(-abs(dist+.016)*118.);
        col=mix(col,mix(vec3(.001),vec3(.76,.48,.24),pow(h.z,7.)),fade*.71*exp(-.5*dist*dist/(width*width)));
    }
    return col;
}

vec3 photo(vec2 p,float t,float px){
    float grain=fbm(p*36.,3);
    float d=lid(p)+.006*grain;
    float light=.76+.29*cos(t);
    vec2 q=p-vec2(.044*sin(t)-.035,.012*cos(t));
    vec3 c=vec3(0.);
    if(d<.235){
        vec3 iris=eye(q,px,t);
        iris*=smoothstep(-.025,.36,-d-.215*p.y+.035*grain)*(.91-.88*p.y+.48*p.x);
        vec3 gloss=sky(q,t)*smoothstep(-.04,.13,-d-.083*p.y);
        float rim=exp(-abs(d-.012)*209.);
        float wet=pow(.5-.48*sin(6.*p.x+p.y*3.+grain),3.)*(.65-.59*p.y);
        vec3 skin=vec3(.007,.004,.004)*exp(.69*grain+.77*fbm(p*89.,2));
        skin+=vec3(.46,.61,.8)*rim*(.012+wet*wet*3.);
        float bead=exp(-abs(d+.004)*320.)*smoothstep(.22,.57,grain)*smoothstep(.0,.5,-p.y);
        gloss+=vec3(1.3,1.2,.94)*bead;
        skin+=vec3(.036,.023,.019)*exp(-abs(d-.054)*83.)*(.5+.47*grain);
        c=mix(iris+gloss,skin,smoothstep(-px,px,d));
    }
    if(d>.012){
        vec3 fur=coat(p,px,t);
        float border=smoothstep(.019,.096,d+clamp(.018*grain+.016*log(.025+fur.r),-.09,.006));
        c=mix(c,fur,border);
    }
    c=guards(p,c,px);
    return LIGHT*light*c*exp(-.34*dot(p,p));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float px=2./iResolution.y;
    vec2 p=(fragCoord-.5*iResolution.xy)*px;
    p=mat2(.987,-.16,.16,.987)*p*1.04+vec2(-.13,.035);
    vec3 c=photo(p,TURN*fract(iTime/3.),px*1.04);
    fragColor=vec4(linearToSrgb(tonemapAgX(max(c,vec3(0.))))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
