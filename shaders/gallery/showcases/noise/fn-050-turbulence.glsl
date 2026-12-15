#version 300 es
// float turbulence(vec2 p, int octaves) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-050-turbulence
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
// Perlin's turbulence: fBm of |noise|. The absolute value folds every zero crossing into a sharp crease, at every scale.
float turbulence(vec2 p, int octaves) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * abs(gradientNoise(p));
        norm += amp;
        amp *= 0.5;
        p = 2.01 * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return 1.4 * sum / max(norm, 1e-8);   // |2D gradient noise| <= sqrt(2)/2
}
float turbulence(vec3 p, int octaves) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * min(abs(gradientNoise(p)), 1.0);
        norm += amp;
        amp *= 0.5;
        p = 2.01 * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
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
// Sentinel | sun through the mangroves
// @render time=1.2
const float TURN = 6.283185307;
const float FIBERS = 155.;
float bell(float x){return exp(-x*x);}
float rim(vec2 p){
    vec2 q=p*vec2(.96,1.39);
    return length(q)+.095*q.x*q.x*abs(q.y)-1.+.032*fbm(p*4.,4);
}
// Smaller circumorbital plates grow into larger cheek scales.
vec3 scute(vec2 p){
    float d=rim(p);
    float angle=atan(p.y*1.4,p.x+1e-7);
    vec2 q=vec2(44.*angle/TURN+1.7*d,log(1.+4.*max(0.,d-.046))*3.2);
    q+=.32*vec2(gradientNoise(6.*p),gradientNoise(8.*p+8.));
    vec2 id=floor(q);
    float a=8., b=8., seed=0.;
    for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++){
        vec2 c=id+vec2(i,j);
        vec2 key=vec2(mod(c.x,44.),c.y);
        vec2 v=q-c-.5-.71*(hash22(key)-.5);
        float f=length(v);
        if(f<a){b=a;a=f;seed=hash12(key+16.);}
        else b=min(b,f);
    }
    float h=(1.-exp(-8.*(b-a)))*(.94-.64*a*a);
    float edge=smoothstep(.045,.094,d);
    float skin= .046*h*edge + .058*bell((d-.045)*21.) + .074*bell((d-.16)*7.);
    skin+=.004*fbm(p*45.,4)+.006*fbm(p*15.,3);
    return vec3(skin, mix(.38,seed,edge), mix(.8,h,edge));
}
vec3 hideColor(vec2 p,vec3 l,float d,float sun){
    vec2 k=vec2(.003,0.);
    vec3 s=scute(p);
    vec3 n=normalize(vec3(scute(p-k).x-scute(p+k).x,scute(p-k.yx).x-scute(p+k.yx).x,.006));
    float pigment=fbm(p*2.5,5)+.27*s.y+.14*gradientNoise(30.*p);
    vec3 al=mix(vec3(.009,.029,.039),vec3(.073,.26,.21),smoothstep(-.26,.42,pigment));
    al=mix(al,vec3(.58,.33,.105),smoothstep(.4,.63,pigment+.21*bell((d-.14)*9.)));
    float shine=max(0.,dot(n,normalize(l+vec3(0,0,1))));
    float ao=.17+.83*smoothstep(.0,.69,s.z);
    float key=(.42+.92*sun)*(.68+.38*p.y);
    vec3 lit=al*(vec3(.16,.24,.31)+key*max(dot(n,l),0.)*vec3(1.3,1.,.68));
    lit+=vec3(.65,.85,1.)*(.25*pow(shine,14.)+.88*pow(shine,95.))*key;
    // Trace the brow height along the key for a short soft cast shadow.
    float block=0.;
    for(int j=1;j<=4;j++){
        float stepLen=.029*float(j);
        float rise=scute(p+l.xy*stepLen).x-s.x;
        block=max(block,smoothstep(-.24,.29,rise/stepLen-l.z));
    }
    lit*=1.-.69*block;
    return ao*lit*(.36+.64*smoothstep(.0,.048,d));
}
// Crossfade the angular chart away from its branch cut.
float folds(float x,float u,float freq){
    float t=turbulence(vec2(freq*x,u),5);
    if(x>.8)t=mix(t,turbulence(vec2(freq*(x-1.),u),5),smoothstep(.8,1.,x));
    return t;
}
vec3 iris(vec2 p,float aperture,float sun){
    float r=length(p);
    vec2 axes=vec2(aperture,.605);
    float edge=length(p/axes)-1.;
    vec3 black=vec3(.001,.0016,.0022);
    if(edge<-.04||r>1.04)return black;
    // Follow material points on nested ellipses between sphincter and limbus.
    float lo=0.,hi=1.;
    for(int i=0;i<13;i++){
        float mid=.5*(lo+hi);
        if(length(p/mix(axes,vec2(1.),mid))>1.)lo=mid;else hi=mid;
    }
    float u=.5*(lo+hi);
    vec2 v=p/mix(axes,vec2(1.),u);
    float x=.5+atan(v.y,v.x+1e-7)/TURN;
    vec2 tissue=vec2(v.x,v.y)*(.56+u);
    float m=fbm(tissue*6.,4);
    x=fract(x+.005*m);
    float t=folds(x,u*3.,36.);
    float f=folds(fract(x+.0015*t),u*2.2,FIBERS);
    float ring=u+.24*t+.11*m;
    float spots=fbm(tissue*23.,4);
    float cord=bell((ring-.42)*25.);
    float density=.24+1.22*t+1.65*f+spots*.42;
    density*=1.-.82*smoothstep(.27,.5,spots+.38*m);
    density*=1.-.76*cord;
    density+=.88*bell((ring-.462)*53.)+.48*bell((ring-.22)*42.);
    vec3 col=mix(vec3(.26,.058,.014),vec3(1.,.53,.122),smoothstep(.1,.58,ring+.3*m));
    col=mix(col,vec3(.09,.25,.21),smoothstep(.58,1.,ring+.33*m));
    col*=density*density*(.36+.77*sun)*(.58-.39*p.y+.22*p.x);
    col*=smoothstep(.0,.085,u+.012*spots)*(1.-smoothstep(.77,1.,r+.06*m));
    return black+col;
}
vec3 glassLight(vec2 p,float sun,float sway){
    vec3 n=normalize(vec3(p*.81,sqrt(max(.01,1.-.6561*dot(p,p)))));
    vec3 ray=reflect(vec3(0,0,-1),n);
    vec2 q=ray.xy+vec2(.05*sway,0.);
    float leaves=fbm(q*5.+ray.z,6);
    float sky=smoothstep(.18,.54,q.y+.49*leaves-.12*q.x);
    float gap=smoothstep(-.19,.02,leaves+.17*ray.z);
    vec2 h=q-vec2(-.48,.55);
    float light=length(h);
    vec3 env=vec3(.35,.62,.87)*(.035+.35*gap)*sky*(.54+.46*q.y);
    env+=vec3(1.,.86,.65)*(.32*bell(light*4.)+6.*bell(light*15.)+22.*bell(light*42.))*(.12+gap);
    float glitter=smoothstep(.21,.42,leaves+.2*gradientNoise(q*21.));
    env+=vec3(.85,.95,1.)*sky*glitter*(.23+4.*bell(light*3.8));
    return env*(.22+.68*sun)*(.48+2.*pow(1.-n.z,2.));
}
vec3 scene(vec2 p,float phase){
    float sun=.5-.5*cos(phase);
    vec3 l=normalize(vec3(-.7+.14*sin(phase),.85,.62));
    p=mat2(.985,-.173,.173,.985)*p;
    p.x+=.09;
    float d=rim(p);
    vec3 col=vec3(0.);
    if(d>-.008)col=hideColor(p,l,d,sun);
    if(d<.008){
        vec2 q=(p-vec2(.052*sin(phase),.014*cos(phase)))*.993;
        vec3 eye=iris(q,.225+.106*cos(phase-.37),sun);
        eye*=1.-.93*smoothstep(-.26,.0,d+.11*p.y);
        eye+=glassLight(q,sun,sin(phase))*(1.-smoothstep(-.16,.01,d));
        col=mix(eye,col,smoothstep(-.004,.004,d));
    }
    col+=vec3(.65,.79,.84)*bell((d+.009)*311.)*smoothstep(.21,.73,-p.y+.56*gradientNoise(p*17.));
    return tonemapAgXPunchy(col*2.1*exp(-.52*dot(p,p)));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 color=vec3(0.);
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    float blur=.017*smoothstep(1.08,1.95,length(uv+vec2(.16,0.)));
    int samples=blur>.0003 ? 16 : 4;
    for(int i=0;i<16;i++){
        if(i>=samples)break;
        vec2 offset=vec2(i%2,(i/2)%2)*.5-.25;
        float theta=float(i)*2.399963;
        vec2 disk=sqrt((float(i)+.5)/float(samples))*vec2(cos(theta),sin(theta));
        color+=scene(uv+2.*offset/iResolution.y+disk*blur,TURN*fract(iTime/3.))/float(samples);
    }
    fragColor=vec4(linearToSrgb(color)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
