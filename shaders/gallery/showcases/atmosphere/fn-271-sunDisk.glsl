#version 300 es
// vec3 sunDisk(vec3 rd, vec3 sunDir, float angularRadius, float pixelAngle) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/atmosphere/fn-271-sunDisk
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

// ---- shader-skills library: atmosphere ----
// Sun disk with antialiased edge and limb darkening (Neckel 1996). angularRadius in radians (the real sun is 0.00476; art often uses 3-10x). pixelAngle is the angular size of a pixel (about 2 / (iResolution.y * focal)). Returns a 0..1 shape tinted by limb darkening; multiply by a bright sun color (10-50).
vec3 sunDisk(vec3 rd, vec3 sunDir, float angularRadius, float pixelAngle) {
    float ang = acos(clamp(dot(rd, sunDir), -1.0, 1.0));
    float edge = 1.0 - smoothstep(angularRadius - pixelAngle, angularRadius + pixelAngle, ang);
    float r = clamp(ang / angularRadius, 0.0, 1.0);
    float muLimb = sqrt(max(1.0 - r * r, 0.0));
    vec3 limb = pow(vec3(muLimb), vec3(0.397, 0.503, 0.652));
    return edge * limb;
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Coronal rain | false-color solar observatory, compressed time
// @render time=0.65
const float RADIUS = 0.045;
const float SIZE = 0.79;
const vec2 CENTER = vec2(-0.32,-0.03);
const float EXPOSURE = 0.104;

float sqrS(float x){return x*x;}
vec2 turbulence(vec2 p){
    return vec2(fbm(p,4),fbm(p+17.5,4));
}

// Umbra, radial penumbral filaments and an outer plage
float umbra(vec2 p){
    float r = length(p);
    vec2 axis = p/max(r,0.001);
    float streaks = fbm(axis*17.0+2.0*p,3);
    float d = r+0.22*streaks;
    return 0.94*smoothstep(0.28,0.56,d)+0.06
        -0.48*smoothstep(0.31,0.53,d)*(1.0-smoothstep(0.59,1.07,d))
        +0.45*exp(-9.0*sqrS(d-1.16));
}

float region(vec2 p){
    return umbra(p)*umbra((p-vec2(1.6,0.28))*1.9)
        *umbra((p-vec2(-2.4,-0.55))*1.28)*umbra((p-vec2(-1.7,-1.1))*3.2);
}

float surfaceS(vec2 q,vec2 cycle){
    // Stereographic chart compresses granulation toward the limb
    vec2 p=q/(1.0+sqrt(max(0.0,1.0-dot(q,q))));
    vec2 curl=turbulence(p*6.5);
    vec2 cell=p+0.042*curl+0.008*turbulence(p*29.0+0.11*cycle);
    vec4 cells=voronoi(p*118.0+0.42*curl+0.10*cycle,1.0);
    float convection=smoothstep(0.0,0.35,cells.y-cells.x)-0.5;
    float fine=fbm(p*103.0+0.11*cycle,3);
    float field=fbm(cell*9.0,5);
    float network=1.0-smoothstep(0.0,0.16,abs(field));
    float granules=0.56+0.29*convection+0.40*fine+0.38*field+0.28*network;
    vec2 s = p+0.013*turbulence(p*37.0);
    float spots=region((s-vec2(0.175,0.092))*19.0)*region((s+vec2(0.32,0.124))*34.0);
    vec2 f = cell-vec2(0.32,0.19);
    float plage = exp(-18.0*abs(length(f*vec2(0.73,1.1))-0.15));
    // Cool absorbing filament above the southern hemisphere
    vec2 band=mix(p,cell,0.34)-vec2(0.075,-0.239);
    float y=band.y-0.048*sin(11.0*band.x)+0.017*cos(28.0*band.x);
    float thread=fbm(vec2(19.0*band.x,210.0*y)+0.23*cycle,4);
    float tau=exp(-sqrS(y*59.0)-sqrS(band.x*5.6))*max(0.0,1.42+1.7*thread);
    return exp(-tau)*max(0.03,granules)*spots*(1.0+plage*(0.55+2.4*network));
}

// Local coordinates are tangent and altitude. Nested sheared arches share
// footpoints. The angle along a strand drives its travelling density wave.
float loops(vec2 p,float t,float spread,float height,float lean){
    float h=p.y;
    float tilt=h/height;
    p.x-=lean*h+0.10*h*sin(t+3.0*tilt);
    vec2 b=p/vec2(spread,height);
    float a=atan(max(0.001,b.y),abs(b.x)+0.0001);
    float flow=b.x<0.0?a:3.14159265-a;
    vec2 drift=vec2(cos(t),sin(t));
    float bend=fbm(p*7.0+drift*0.23,5);
    float radius=length(b)+0.12*bend+0.04*tilt*sin(t+2.0*flow);
    float halo=exp(-6.0*abs(radius-0.88));
    float strands=0.0;
    for(int i=0;i<19;i++){
        float id=float(i);
        vec2 seed=hash22(vec2(id,13.0));
        float u=flow*2.0-t+id*21.0;
        float line=radius-0.61-0.58*seed.x-0.12*sin(2.0*flow+id)
                  -0.043*sin(4.0*flow+id+t);
        float knot=0.5+0.5*cos(u+1.1*sin(3.0*flow+id));
        float width=0.012+0.026*seed.y;
        strands+=exp(-abs(line)/width)*(0.08+2.1*knot*knot*knot);
    }
    float gas=fbm(vec2(radius*54.0,flow*3.0)+drift*0.36,4);
    return smoothstep(-0.19,0.015,h)*(0.72*halo+strands)*(1.0+0.78*gas);
}

vec3 plate(vec2 uv,float t) {
    vec2 q=(uv-CENTER)/SIZE;
    vec3 rd=normalize(vec3(q*tan(RADIUS),1.0));
    float pixelAngle=2.0*tan(RADIUS)/(SIZE*iResolution.y);
    vec3 disk=sunDisk(rd,vec3(0,0,1),RADIUS,pixelAngle);
    float r=length(q);
    vec2 cycle=vec2(cos(t),sin(t));
    vec2 n=q/max(r,0.001);
    float h=max(0.0,r-1.0);
    vec2 w=n+0.09*h*turbulence(q*4.0+0.1*cycle);
    float rays=fbm(w*41.0+cycle*0.19,4);
    float plumes=fbm(w*6.5,5);
    float corona=(0.16*exp(-2.4*h)+0.45*exp(-10.0*h)+3.0*exp(-115.0*h))
                 *sqrS(max(0.08,0.78+0.51*rays+1.15*plumes));
    float flame=0.0;
    if(q.x>0.55){
        vec2 b=vec2(dot(q,vec2(-0.28,0.96)),dot(q,vec2(0.96,0.28))-0.92);
        flame=loops(b,t,0.255,0.68,-0.18)+0.47*loops(b+vec2(0.15,0.015),t+2.0,0.16,0.39,-0.31);
    }
    if(q.x< -0.63) flame+=0.6*loops(vec2(q.y+0.28,-q.x-0.93),-t,0.136,0.18,0.45);
    vec3 light=vec3(1.0,0.074,0.013)*corona*smoothstep(0.97,1.0,r);
    if(r<1.0)light+=disk*vec3(21.0,3.45,0.17)*surfaceS(q,cycle)
        *(0.45+0.68*disk.g);
    // Concentrated emission at the loop bases and diffuse scattering.
    float base=exp(-sqrS((r-0.955)*15.0));
    light+=vec3(1.0,0.24,0.042)*(2.8*base*flame+0.58*exp(-13.0*abs(r-1.0)));
    light+=vec3(4.0,0.55,0.05)*flame+vec3(0.65,0.32,0.09)*flame*flame;
    return tonemapAgX(max(light,vec3(0))*EXPOSURE);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 sum=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(i%2,i/2)*0.5-0.25;
        vec2 uv=(2.0*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        sum+=plate(uv,6.2831853*fract(iTime/3.0));
    }
    fragColor=vec4(linearToSrgb(sum*0.25)+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
