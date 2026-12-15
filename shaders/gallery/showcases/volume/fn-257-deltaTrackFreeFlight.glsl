#version 300 es
// float deltaTrackFreeFlight(float majorant, float u) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-257-deltaTrackFreeFlight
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

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// Stephen Hill's ACES fit (RRT + ODT, sRGB primaries). Contrasty and saturated; blues drift purple when very bright. Darker than AgX at the same exposure: multiply the input by about 1.6 to compensate.
vec3 tonemapACES(vec3 c) {
    c = max(c, 0.0) * mat3(0.59719, 0.35458, 0.04823,
                           0.07600, 0.90834, 0.01566,
                           0.02840, 0.13383, 0.83777);
    c = (c * (c + 0.0245786) - 0.000090537) / (c * (0.983729 * c + 0.4329510) + 0.238081);
    c = c * mat3(1.60475, -0.53108, -0.07367,
                 -0.10208, 1.10813, -0.00605,
                 -0.00327, -0.07276, 1.07602);
    return clamp(c, 0.0, 1.0);
}

// ---- shader-skills library: volume ----
// Exponential free-flight distance -ln(1 - u) / majorant for delta and ratio tracking in bounded media. Clamps u away from 1 and majorant away from 0 to prevent NaN or division by zero.
float deltaTrackFreeFlight(float majorant, float u) {
    float xi = clamp(u, 0.0, 0.999999);
    return -log(max(1.0 - xi, 1e-6)) / max(majorant, 1e-6);
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Sanguinello | transmitted light study
const float TAU_F = 6.283185307;
const int FLIGHTS = 32;

// Nearest two juice vesicles and the identity of the first.
vec3 vesicles(vec2 p){
    vec3 v=vec3(8.0);
    for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++){
        vec2 k=floor(p)+vec2(i,j);
        vec2 q=k+0.1+0.8*hash22(k)-p;
        float d=dot(q,q);
        if(d<v.x) v=vec3(d,v.x,hash12(k));
        else v.y=min(v.y,d);
    }
    v.xy=sqrt(v.xy);
    return v;
}

const float CUT=0.575;
const float DEPTH=0.19;
const float TILT=0.79;
const vec2 OFFSET=vec2(0.74,-0.06);
const vec2 CENTRE=vec2(-0.365,0.095);
float beam(vec2 p,float t){
    float x=p.x+0.62*p.y-0.89*sin(t)+0.14*cos(t)*p.y;
    return 0.27+1.9*exp(-3.8*x*x)+0.5*exp(-35.0*(x+0.87)*(x+0.87));
}
// Integrate first interactions in a locally homogeneous column.
// Flight in units of slice thickness. A miss sees the source directly.
vec3 pulpLight(vec2 p,float t,float density,vec3 dye){
    vec3 l=vec3(0.0);
    for(int i=0;i<FLIGHTS;i++){
        float z=deltaTrackFreeFlight(density,(float(i)+0.5)/float(FLIGHTS));
        float depth=min(z,1.0);
        vec3 incident=exp(-dye*(1.0-0.58*depth));
        l+=z<1.0 ? 0.29*incident*beam(p+vec2(-0.24,0.13)*z,t) : exp(-dye)*beam(p,t);
    }
    return l/float(FLIGHTS);
}
float rim(vec2 p){
    return length(p)-1.0+0.023*fbm(3.2*p,4)+0.003*fbm(p*48.0,2);
}
float notch(vec2 p){
    return dot(vec2(p.x,abs(p.y)),vec2(sin(CUT),-cos(CUT)));
}
float shape(vec2 p,float signCut){
    return max(rim(p),signCut*notch(p));
}
float sq(float x){return x*x;}

// Backlit slate-textured glass. Water beads focus the window on their far edges.
vec3 slate(vec2 p,float t){
    vec2 st=mat2(0.91,0.41,-0.41,0.91)*p;
    float f=fbm(st*vec2(5.0,14.0),5);
    float grit=fbm(st*vec2(76.0,154.0),3);
    vec3 c=vec3(0.028,0.047,0.061)*exp(1.1*f+0.62*grit);
    float sky=exp(-1.9*sq(p.x+0.6*p.y+0.5-0.3*sin(t)));
    c*=0.5+sky*(1.15+p.y);
    for(int j=0;j<2;j++){
        vec2 u=p*(j==0?4.8:12.0)+float(j)*19.0;
        vec2 id=floor(u);
        vec2 q=fract(u)-0.5+0.51*(hash22(id)-0.5);
        float rnd=hash12(id);
        q/=0.03+0.178*pow(rnd,4.0);
        float d=length(q);
        float w=0.06+0.15*float(j);
        float lens=1.0-smoothstep(1.0-w,1.0+w,d);
        vec2 key=vec2(-0.52+0.09*cos(t),0.61);
        c*=1.0-0.68*exp(-1.7*sq(length(q+key*0.6)));
        vec3 glass=c*(0.22+1.6*exp(-5.0*sq(length(q+key))));
        glass+=vec3(0.7,0.88,1.0)*(0.095*pow(min(1.0,d),5.0)+2.3*exp(-42.0*sq(length(q-key*0.76)))+0.1*exp(-9.0*sq(length(q+key))));
        c=mix(c,glass,lens);
    }
    return c;
}
// Tapered seed coat, rolled lip, recessed hilum and small wet highlight.
vec3 pip(vec3 pulp,vec2 pos,float a,float light){
    vec2 z=mat2(cos(a),-sin(a),sin(a),cos(a))*pos/vec2(0.080,0.033);
    z.y/=clamp(1.0+0.38*z.x,0.5,1.5);
    float r=length(z);
    float glint=exp(-13.0*dot(z-vec2(0.18,0.45),z-vec2(0.18,0.45)));
    float lip=exp(-190.0*sq(r-0.84));
    float seam=exp(-83.0*sq(z.y-0.09*sin(3.0*z.x)));
    float hilum=exp(-28.0*sq(length(z+vec2(0.69,0.0))));
    vec3 shell=vec3(1.0,0.72,0.31)*(0.59+0.26*z.y+0.25*lip-0.12*seam-0.31*hilum);
    shell*=0.69+0.32*light;
    shell+=vec3(0.9,0.99,0.85)*glint;
    pulp*=1.0-0.76*exp(-6.0*abs(r-1.0));
    return mix(pulp,shell,1.0-smoothstep(0.87,1.0,r));
}
vec3 photo(vec2 uv,float t){
    vec2 p=(uv-CENTRE)/vec2(1.0,TILT);
    vec2 floorP=p+vec2(0.0,DEPTH/TILT);
    float contact=min(shape(floorP,1.0),shape(floorP-OFFSET,-1.0));
    vec2 s=floorP+vec2(-0.105,0.115);
    float shade=min(shape(s,1.0),shape(s-OFFSET,-1.0));
    vec3 ground=slate(floorP,t)*(0.16+0.84*smoothstep(-0.12,0.19,shade))
        *(1.0-0.84*exp(-21.0*max(contact,0.0)));
    ground*=0.77+0.33*beam(p,t);
    // Both cut faces are planes. Solve y directly before testing their
    // radial extent, including the narrow tip where the planes meet.
    vec2 w=p-OFFSET;
    float mainTop=shape(p,1.0), wedgeTop=shape(w,-1.0);
    float tip=-w.x*tan(CUT);
    bool wedgeFace=w.x>=0.0 && w.y<tip && (tip-w.y)*TILT<=DEPTH
                   && rim(vec2(w.x,tip))<=0.0;
    float piece=(wedgeTop<=0.0 || wedgeFace ||
        (mainTop>0.0 && w.x>0.72 && w.y<0.0))?-1.0:1.0;
    vec2 q=piece<0.0?w:p;
    float top=piece<0.0?wedgeTop:mainTop;
    float h=0.0;
    if(top>0.0){
        float plane=q.x*tan(CUT)*piece;
        if(q.x>=0.0 && q.y<plane && (piece<0.0 || notch(q)>0.0)
           && rim(vec2(q.x,plane))<=0.0){
            h=(plane-q.y)*TILT;
            q.y=plane;
        }else{
            float y=-sqrt(max(1.0-q.x*q.x,0.0));
            for(int i=0;i<6;i++){
                y+=rim(vec2(q.x,y))/max(0.32,-y);
                y=clamp(y,-1.1,0.0);
            }
            h=(y-q.y)*TILT;
            q.y=y;
        }
    }
    float edge=rim(q);

    float side=smoothstep(-0.006,0.006,top);
    float rad=length(q);
    vec2 b=q-vec2(-0.028,0.019)*(1.0-rad);
    float a=atan(b.y,b.x+0.000001);
    float angle=a*11.0/TAU_F+0.085*sin(3.0*a)+0.06*sin(5.0*a)+0.06*fbm(b*6.0,4);
    float mid=(floor(angle)+0.5)*TAU_F/11.0;
    vec2 local=mat2(cos(mid),-sin(mid),sin(mid),cos(mid))*b;
    float seam=length(b)*(0.5-abs(fract(angle)-0.5))*TAU_F/11.0;
    vec2 grain=q+vec2(0.22,1.0)*h;
    float fibre=fbm(grain*47.0,3);
    float core=length(b)-0.067+0.035*fbm(q*19.0,3);
    float inner=-edge-0.104+0.036*fbm(7.0*q,4);
    float dist=min(inner,min(core,seam-0.005))-0.011*fibre;
    dist-=0.022*exp(-50.0*abs(inner-seam));
    dist=mix(dist,min(inner,core)-0.012*fibre,side);
    float flesh=smoothstep(-0.004,0.009,dist);
    float threads=fbm(local*vec2(19.0,205.0)+fibre+28.0*h,3);
    flesh*=1.0-0.48*smoothstep(0.05,0.49,threads)*exp(-25.0*abs(dist));
    vec2 coord=local*vec2(10.0,36.0)+vec2(4.0,32.0)*h;
    coord.y+=2.4*sin(local.x*3.0+mid*4.0)+1.1*fbm(9.0*q,4);
    vec3 v=vesicles(coord+0.18*fibre);
    float bulge=smoothstep(0.0,0.51,v.y-v.x);
    float pigment=fbm(4.2*grain,5)+0.16*(v.z-0.5)+0.09*fibre;
    float red=smoothstep(-0.16,0.22,pigment+0.14*rad);
    vec3 dye=mix(vec3(0.04,1.67,5.5),vec3(1.3,6.7,7.2),red);
    float sigma=0.32+1.48*v.z+0.51*bulge;
    vec3 juice=3.7*pulpLight(p,t,sigma,dye);
    juice*=0.72+0.52*bulge+0.23*fibre+0.24*threads;
    float lamp=beam(p,t);
    vec3 pith=vec3(0.89,0.59,0.28)*(0.39+0.54*lamp)*exp(0.57*fibre+0.33*fbm(grain*132.0,3));
    pith*=1.0-0.8*smoothstep(0.02,0.067,-core);
    vec3 c=mix(pith,juice,flesh);
    float peel=smoothstep(-0.043,-0.028,edge+0.018*fibre+0.008*threads);
    vec2 rindUV=mix(q,vec2(a+0.04*h,h),side);
    vec3 glands=vesicles(rindUV*58.0);
    float pore=exp(-17.0*glands.x*glands.x);
    vec3 rind=vec3(1.0,0.18,0.006)*(0.8+0.38*glands.z-0.48*pore+0.4*fibre);
    c=mix(c,rind,peel);
    // Relief and a broad strip reflected in the juice film.
    float height=mix(0.001*fibre,0.005*bulge+0.00065*fibre+0.001*v.z,flesh);
    height=mix(height,-0.002*pore+0.0005*fibre,peel);
    height-=0.013*exp(-78.0*abs(top));
    vec2 slope=vec2(dFdx(height),dFdy(height))*iResolution.y*0.5;
    vec3 n=normalize(vec3(-slope,1.0));
    vec3 halfV=normalize(vec3(-0.27+0.17*cos(t),0.28,1.0));
    float spec=max(dot(n,halfV),0.0);
    c*=mix(1.0,0.23+0.18*max(-q.x,0.0),side)*(1.0-0.77*smoothstep(0.11,DEPTH,h));
    c+=vec3(1.0,0.94,0.84)*(0.89*pow(spec,82.0)+0.068*pow(spec,23.0))
        *(0.07+0.8*flesh+0.23*peel)*(1.0-0.85*side);
    // Pitted oil glands catch the long, cool window near the left rim.
    float sheen=exp(-14.0*sq(q.x+0.81+0.09*cos(t)));
    c+=side*peel*vec3(0.41,0.36,0.31)*sheen*(0.5+fibre)*(1.0-pore)*exp(-7.0*h);
    if(side==0.0 && rad<0.55){
        c=pip(c,q-vec2(-0.306,0.084),2.94,lamp);
        c=pip(c,(q-vec2(-0.145,-0.288))*1.26,-2.04,lamp);
    }
    float outside=max(max(h-DEPTH,-h),shape(q,piece));
    return mix(c,ground,smoothstep(0.0,0.004,outside));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 c=vec3(0.0);
    for(int k=0;k<4;k++){
        vec2 offset=vec2(k%2,k/2)*0.5-0.25;
        vec2 uv=(2.0*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        vec3 light=photo(uv,TAU_F*fract(iTime/3.0));
        light*=1.0-0.1*dot(uv,uv);
        c+=0.25*tonemapACES(max(light,vec3(0.0)));
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
