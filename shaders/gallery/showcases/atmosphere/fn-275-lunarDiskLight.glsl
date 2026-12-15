#version 300 es
// float lunarDiskLight(vec2 xy, vec3 lightDirection) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/atmosphere/fn-275-lunarDiskLight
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
// THE PALE EYE | compressed phase survey
// @render time=0.52
#define DEBUG_MODE 0 // 6 direct irradiance

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;
// Squared length.
float dot2(vec2 v) { return dot(v, v); }
float dot2(vec3 v) { return dot(v, v); }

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

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: atmosphere ----
// Lambertian light on the visible hemisphere of a projected disk. xy are in disk radii; +z faces the viewer.
float lunarDiskLight(vec2 xy, vec3 lightDirection) {
    float r2 = dot(xy, xy);
    if (r2 > 1.0) return 0.0;
    vec3 normal = vec3(xy, sqrt(max(1.0-r2, 0.0)));
    return max(dot(normal, lightDirection), 0.0);
}

// ---- shader ----
const float radius=0.732;
const float tilt=-0.424;
const float opening=0.216;
float band(float x,float a,float b,float w){
    return smoothstep(a-w,a+w,x)*(1.0-smoothstep(b-w,b+w,x));
}
// Normal optical depth. Narrow resonances sit in a diffuse sheet of dust.
float ice(float r,float w){
    if(r<1.08||r>2.45)return 0.0;
    float grain=valueNoise(vec2(r*163.0,3.0));
    float fine=valueNoise(vec2(r*54.0,19.0));
    float tau=0.012*band(r,1.13,2.41,0.045)
        +0.064*band(r,1.25,1.49,0.026)
        +0.29*band(r,1.49,1.86,w)
        +0.39*band(r,1.62,1.79,w)
        +0.13*band(r,1.93,2.215,w)
        +0.044*band(r,2.25,2.29,w)
        +0.11*band(r,2.34,2.348,w);
    tau*=1.0-0.93*band(r,2.135,2.157,w)-0.74*band(r,1.58,1.596,w);
    return tau*(0.16+grain*grain+0.9*fine);
}
vec3 clouds(vec3 n,float t,vec3 pole){
    // Advect local longitude into an elliptical vortex in the north temperate jet.
    vec2 p=vec2(n.x,dot(n,pole));
    p.x+=0.026*n.z*sin(t+4.0*p.y);
    vec2 eye=vec2(0.35,0.49);
    vec2 v=(p-eye)*vec2(1,1.85);
    float d=length(v);
    float a=5.8*exp(-16.0*d*d)+0.13*sin(t)*exp(-23.0*d*d);
    p=eye+mat2(cos(a),sin(a),-sin(a),cos(a))*v/vec2(1,1.85);
    float eddies=fbm(p*7.0,6);
    float y=p.y+0.066*eddies+0.009*fbm(p*32.0,4);
    float bands=fbm(vec2(p.x*2.5,y*19.0),6,2.08,0.62);
    float wisps=fbm(vec2(p.x*12.0,y*115.0),4);
    float k=0.18*sin(y*24.0)+bands+0.25*wisps+0.18*eddies;
    vec3 gas=mix(vec3(0.009,0.035,0.084),vec3(0.062,0.34,0.42),smoothstep(-0.43,0.22,k));
    gas=mix(gas,vec3(0.47,0.78,0.77),smoothstep(0.08,0.59,k));
    float storm=1.0-smoothstep(0.13,0.32,d+0.08*eddies);
    gas=mix(gas,vec3(1.0,0.64,0.32),storm*smoothstep(-0.21,0.32,k));
    gas*=0.25+0.75*smoothstep(0.028,0.068,d+0.02*eddies);
    return gas*(0.92+0.27*wisps);
}
vec3 distant(vec2 uv){
    float dust=fbm(uv*2.2,6);
    float lane=exp(-3.2*abs(uv.y-0.51*uv.x-0.21+0.4*dust));
    vec3 sky=vec3(0.00055,0.0011,0.0022)+vec3(0.013,0.017,0.024)*lane*pow(max(0.0,0.5+0.55*dust),3.0);
    vec2 st=uv*38.0;
    vec3 h=hash32(floor(st));
    float d=dot2(fract(st)-0.2-0.6*h.xy);
    sky+=mix(vec3(1.0,0.74,0.53),vec3(0.54,0.78,1.0),h.x)*pow(h.z,24.0)*(0.36*exp(-156.0*d)+0.016*exp(-19.0*d));
    return sky;
}

// Bowl, raised rim and apron, with slope measured in projected moon radii.
vec3 basin(vec2 m,vec2 center,float size){
    vec2 p=(m-center)/size;
    float d=length(p);
    float lip=exp(-30.0*(d-1.0)*(d-1.0));
    float slope=0.55*band(d,0.42,0.96,0.18)-0.33*band(d,1.02,1.32,0.14);
    return vec3(slope*p/max(0.001,d),0.32*lip-0.15*(1.0-smoothstep(0.7,1.0,d)));
}
vec3 satellite(vec2 m,vec3 L){
    float lit=lunarDiskLight(m,L);
    vec3 normal=vec3(m,sqrt(max(0.0,1.0-dot(m,m))));
    vec2 p=m+0.023*(hash22(floor(m*31.0))-0.5);
    vec3 g=basin(p,vec2(0.32,0.24),0.23)+basin(p,vec2(0.18,-0.46),0.146)
        +basin(p,vec2(-0.19,0.5),0.12)+basin(p,vec2(0.58,-0.17),0.082)
        +basin(p,vec2(0.12,0.6),0.067)+basin(p,vec2(-0.43,-0.26),0.27);
    vec2 slope=g.xy+0.17*valueNoiseD(m*11.0).yz+0.13*valueNoiseD(m*27.0).yz;
    vec3 tangent=vec3(slope,0.0);
    vec3 rough=normalize(normal-(tangent-normal*dot(normal,tangent)));
    float relief=dot(rough-normal,L);
    lit=max(0.0,lit+smoothstep(-0.17,0.1,dot(normal,L))*relief);
    float rock=0.58+0.6*fbm(m*3.2,4,2.15,0.72)+g.z;
    return rock*(vec3(0.014,0.023,0.042)+vec3(1.64,1.41,1.16)*lit);
}
vec3 survey(vec2 uv,float t,float px){
    float c=cos(tilt),s=sin(tilt);
    vec2 q=mat2(c,-s,s,c)*(uv-vec2(0.026,0.0))/radius;
    vec3 pole=vec3(0,sqrt(1.0-opening*opening),opening);
    vec3 L=normalize(vec3(1,0.49+0.17*sin(t),-0.26+0.81*cos(t)));
    float direct=lunarDiskLight(q,L);
    float r=length(q);
    vec3 n=vec3(q,sqrt(max(0.0,1.0-r*r)));
    vec3 col=distant(uv);
    float mu=dot(pole,L);
    float edge=max(dot(q,L.xy)+0.12,0.0);
    vec3 haze=vec3(0.14,0.59,1.0);
    if(r<1.0){
        float d=-dot(n,pole)/mu;
        float shade=d>0.0?exp(-ice(length(n+d*L),0.014)/mu):1.0;
        vec3 albedo=clouds(n,t,pole);
        vec3 bounce=vec3(0.005,0.012,0.022)+vec3(0.072,0.052,0.035)*exp(-5.0*abs(dot(n,pole)))*(1.0-n.z);
        col=albedo*(bounce+direct*shade*vec3(2.3,2.02,1.66));
        col+=haze*(0.022+smoothstep(-0.14,0.38,dot(n,L))*shade)*(0.34*exp(-5.0*n.z)+0.84*exp(-27.0*n.z));
    }else{
        col+=haze*(0.008+edge)*(0.57*exp(-236.0*(r-1.0))+0.055*exp(-28.0*(r-1.0)));
    }
    vec3 ring=vec3(q,-dot(q,pole.xy)/pole.z);
    if(r>1.0||ring.z>n.z){
        float R=length(ring);
        // Integrate across the projected radial footprint of this subpixel.
        float span=px*length(vec2(q.x,q.y/(opening*opening)))/(radius*max(R,0.001));
        float tau=0.0;
        for(int k=0;k<5;k++){
            tau+=0.2*ice(R+(float(k)-2.0)*0.23*span,0.003);
        }
        float d=max(0.0,-dot(ring,L));
        float sun=smoothstep(0.984,1.016,length(ring+d*L));
        vec3 tint=mix(vec3(0.43,0.243,0.122),vec3(0.94,0.79,0.55),smoothstep(0.02,0.44,tau));
        float phase=0.61+0.50*pow(1.0-L.z,2.0);
        vec3 scatter=tint*phase*(sun*mu/(mu+opening)+0.01);
        col=mix(col,scatter,1.0-exp(-tau/opening));
    }
    vec2 m=(q-vec2(-1.6+0.085*sin(t),-0.76+0.047*cos(t)))/0.127;
    if(length(m)<1.0)col=satellite(m,L);
#if DEBUG_MODE == 6
    col=vec3(direct);
#endif
    return col;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 col=vec3(0);
    for(int j=0;j<2;j++)for(int i=0;i<2;i++){
        vec2 uv=(2.0*fragCoord+vec2(i,j)-0.5-iResolution.xy)/iResolution.y;
        col+=0.25*(1.0-exp(-survey(uv,TAU*fract(iTime/3.0),1.0/iResolution.y)));
    }
    fragColor=vec4(linearToSrgb(max(col,vec3(0))),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
