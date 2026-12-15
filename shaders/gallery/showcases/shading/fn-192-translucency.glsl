#version 300 es
// float translucency(vec3 n, vec3 v, vec3 l, float distortion, float power, float thickness) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/shading/fn-192-translucency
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
// Fast translucency (Barre-Brisebois and Bouchard 2011): light passing through thin parts, seen from the back. distortion bends the light along the normal (0.2-0.5). thickness is 0 (thin) .. 1 (thick); see sdfThickness.
float translucency(vec3 n, vec3 v, vec3 l, float distortion, float power, float thickness) {
    vec3 h = normalize(l + n * distortion);
    return pow(clamp(dot(v, -h), 0.0, 1.0), power) * (1.0 - thickness);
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
// Moro | cut light
// @render time=0.15
const float bend=.38;
const float scatterPower=4.5;
const float turn=6.2831853;
mat2 spin2(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}

// Nearest juice sac, wall clearance and seed variation
vec4 sac(vec2 p){
    vec2 f=fract(p);
    float a=8.0,b=8.0,h=0.0,h2=0.0;
    vec2 offset=vec2(0);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 id=vec2(i,j);
        vec2 seed=hash22(floor(p)+id);
        vec2 d=f-id-0.1-0.8*seed;
        float t=dot(d,d);
        if(t<a){b=a;h2=h;a=t;offset=d;h=seed.x;}
        else if(t<b){ b=t; h2=seed.x; }
    }
    float gap=sqrt(b)-sqrt(a);
    // Short diffusion length across adjacent vesicles.
    return vec4(offset,gap,mix(.5*(h+h2),h,smoothstep(0.0,.22,gap)));
}

// Air-water interface. A dark band of total reflection between the
// transmitted centre and the two reflections of the overhead strip.
vec3 pearl(vec3 c,vec2 d,float blur,vec3 glint){
    float r=length(d);
    float b=blur+.035;
    float cover=1.0-smoothstep(1.0-b,1.0+b,r);
    float rim=smoothstep(.47-b,.84+b,r);
    float edge=smoothstep(.82-b,.99+b,r);
    float key=length((d-vec2(-.36,.5))*vec2(1,1.35));
    float low=length((d-vec2(.28,-.61))*vec2(.73,1.6));
    vec3 glass=c*(.75-.71*rim)+glint*(.06+.43*edge+
        (4.0*exp(-key*key/(.041+b*b))+1.7*exp(-low*low/(.026+b*b)))/(1.0+25.0*b*b));
    return mix(c,glass,cover/(1.0+b));
}

// Projected streams wrap above and below the gate. Random phases are
// constant per stream, and lateral sway closes at the same time.
vec3 fizz(vec3 c,vec2 uv,float t,int layer){
    for(int i=0;i<92;i++){
        vec2 id=vec2(i,layer);
        vec2 seed=hash22(id+16.0);
        vec2 a=hash22(id+43.0);
        float rad=.005+.062*pow(a.x,5.0);
        if(layer==1)rad*=.55;
        float y=mod(seed.y*2.6+t/turn*2.6,2.6)-1.3;
        float x=3.8*(seed.x-.5)+.04*sin(t*2.0+6.0*a.y)+.05*y;
        vec2 d=(uv-vec2(x,y))/rad;
        if(dot(d,d)<6.0){
            float blur=layer==0?.13+.76*a.y:.055+.08*a.y;
            c=pearl(c,d,blur,vec3(.55,.9,1.0)*(.24+.75*a.y));
        }
    }
    return c;
}

vec3 slice(vec2 p,vec3 light,vec3 view,float bevel,float flux){
    vec3 fine=valueNoiseD(p*138.0);
    float grain=fine.x;
    float stain=fbm(p*5.0,4);
    float r=length(p)+0.047*stain+0.005*grain;
    vec2 q=p+vec2(.054,-.026)*(1.0-r);
    float theta=atan(q.y,q.x+float(dot(q,q)==0.0))+.088*sin(3.0*q.x+q.y)+.045*stain;
    float u=theta*11.0/turn;
    float sector=mod(floor(u),11.0);
    float angle=(sector+0.5)*turn/11.0;
    vec2 local=spin2(-angle)*q;
    float seam=length(q)*sin((0.5-abs(fract(u)-0.5))*turn/11.0);
    float radial=min(.896-r,length(q)-.056);
    // Ease segment corners back from the membrane.
    float dist=min(seam,radial)-.025*pow(max(0.0,1.0-abs(seam-radial)/.1),2.0)
        +.009*(grain-.5);
    float flesh=smoothstep(.004,.017,dist);
    float peel=smoothstep(.941,.973,r);
    vec2 tissue=local*vec2(12,29)+sector*13.0;
    tissue.y+=2.3*local.y*sin(local.x*6.0)+.47*valueNoise(p*15.0);
    vec4 cell=sac(tissue+.2*valueNoise(p*39.0));
    float wall=1.0-smoothstep(.0,.13,cell.z);
    float red=smoothstep(-.29,.29,stain+.29*(cell.w-.5)-.17*local.y+.08*p.x);
    vec3 pulp=mix(vec3(1,.226,.005),vec3(.245,.002,.008),red);
    pulp*=.78+.34*grain+.27*wall;
    vec3 pith=vec3(1,.71,.41)*(.48+.64*grain+.18*stain);
    float groove=1.0-smoothstep(.0,.005,abs(dist-.005));
    vec3 base=mix(mix(pith,vec3(.87,.115,.001),peel),pulp,flesh);
    // Optical thickness, independent of the geometric cut depth.
    float thick=mix(.815+.176*peel,.075+.56*cell.w+.20*wall+.12*red,flesh);
    vec2 slope=spin2(angle)*(cell.xy*vec2(.42,.79))*flesh+.048*fine.yz;
    vec3 n=normalize(vec3(slope+p*bevel,1));
    float tr=translucency(n,view,light,bend,scatterPower,thick);
    vec3 halfV=normalize(view+normalize(vec3(-.55,-.28,.78)));
    float spec=pow(max(dot(n,halfV),0.0),226.0);
    float sheen=pow(max(dot(n,normalize(vec3(.25,-.15,1))),0.0),65.0);
    vec3 c=base*(mix(.29+.19*p.y,.034,flesh)+flux*tr)*(1.0-.62*groove);
    c+=vec3(.72,.86,1)*(.035+.91*flesh)*(2.35*spec+.088*sheen);
    // Torn, recessed navel and broken filaments within the albedo.
    float pit=length(q)+.012*sin(theta*7.0)+.014*grain;
    c*=.12+.88*smoothstep(.022,.057,pit);
    float fiber=valueNoise(vec2(25.0*local.x,170.0*local.y)+stain*3.0);
    c*=1.0+(fiber-.5)*(.52-.25*flesh);
    // Nucleation on the cut surface
    vec2 pos=p*12.0;
    vec2 seed=hash22(floor(pos));
    vec2 d=fract(pos)-.23-.54*seed;
    float radius=.035+.19*pow(seed.y,5.0);
    if(seed.x>.56 && r<.995){
        c*=1.0-.46*exp(-dot(d+vec2(-.026,.043),d+vec2(-.026,.043))/(radius*radius));
        c=pearl(c,d/radius,.045,vec3(1,.92,.75));
    }
    return c;
}

vec3 shot(vec2 uv,float t){
    vec2 wave=vec2(sin(t),cos(t));
    float rays=fbm(vec2(uv.x-.41*uv.y,uv.y*.19)*3.1+.21*wave,4);
    vec3 c=vec3(.005,.085,.097)*exp(2.15*uv.y-.59*pow(abs(uv.x+.6),2.0)+1.05*rays)
        +vec3(.002,.011,.017)*exp(-uv.y);
    // Backscatter from the illuminated water around the fruit
    vec2 halo=uv-vec2(.61*wave.x,.23);
    c+=vec3(.29,.21,.056)*exp(-2.6*dot(halo,halo));;
    c=fizz(c,uv,t,0);
    float tilt=.76+.084*sin(t+.5);
    float cs=cos(tilt),sn=sin(tilt);
    vec2 center=vec2(-.24+.04*cos(t),.067+.041*sin(t));
    vec2 screen=spin2(-.42-.05*sin(t))*(uv-center)/1.024;
    vec2 p=screen/vec2(1,cs);
    float radius=1.0+.009*sin(5.0*p.x)+.003*cos(13.0*p.x);
    float depth=.173;
    float sideY=-sqrt(max(0.0,radius*radius-p.x*p.x));
    float z=(screen.y-sideY*cs)/sn;
    vec3 view=vec3(0,sn,cs);
    vec3 light=normalize(vec3(.44*wave.x,-sn+.16*wave.y,-cs));
    float beam=uv.x+.34*uv.y-.64*wave.x;
    float flux=1.12+8.9*exp(-3.5*beam*beam+uv.y*.64);
    if(length(p)<radius){
        c=slice(p,light,view,smoothstep(radius-.019,radius,length(p)),flux);
    }else if(abs(p.x)<radius && z<0.0 && z>-depth){
        vec2 st=vec2(atan(p.x,-sideY+.00001),z);
        vec3 pores=valueNoiseD(st*80.0);
        vec4 pits=sac(st*39.0);
        vec2 relief=.18*pores.yz+.33*pits.xy;
        vec3 n=normalize(vec3(p.x,sideY,0)+vec3(-sideY,p.x,0)*relief.x+
            vec3(0,0,relief.y+smoothstep(-.024,0.0,z)-1.2*smoothstep(depth-.02,depth,-z)));
        float key=max(0.0,dot(n,normalize(vec3(-.82,-.37,.26))));
        vec3 rind=vec3(.91,.145,.002)*(.55+.64*pores.x)*(.52+.48*smoothstep(.05,.3,length(pits.xy)));
        c=rind*(.042+1.04*key+.12*flux*exp(-34.0*abs(depth+z)));
        c+=vec3(.58,.83,1)*pow(max(dot(n,normalize(vec3(-.51,-.75,.42))),0.0),55.0);
    }
    // A line of gas beads clinging to the rough upper shoulder.
    for(int k=0;k<72;k++){
        vec2 seed=hash22(vec2(k,111));
        if(seed.x<.32)continue;
        float a=.18+2.7*(float(k)+.52*seed.x)/72.0;
        vec2 dir=vec2(cos(a),sin(a));
        float rr=1.0+.009*sin(5.0*dir.x)+.003*cos(13.0*dir.x);
        float size=.0025+.012*seed.y*seed.y;
        vec2 delta=screen-dir*vec2(1,cs)*(rr+.43*size);
        if(dot(delta,delta)<size*size*1.4)
            c=pearl(c,spin2(.42)*delta/size,.06,vec3(.67,.95,1));
    }
    return fizz(c,uv,t,1);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float t=turn*fract(iTime/3.0);
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 sub=(vec2(i%2,i/2)-.5)*.5;
        vec2 uv=(2.0*(fragCoord+sub)-iResolution.xy)/iResolution.y;
        c+=.25*tonemapAgXPunchy(shot(uv,t));
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
