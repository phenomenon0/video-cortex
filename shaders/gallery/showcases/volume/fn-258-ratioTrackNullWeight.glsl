#version 300 es
// float ratioTrackNullWeight(float sigmaT, float majorant, inout int boundViolations) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-258-ratioTrackNullWeight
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

// ---- shader-skills library: volume ----
// Ratio-tracking null-collision weight (1 - sigmaT / majorant) with explicit majorant bound checking. Increments boundViolations when sigmaT exceeds majorant beyond floating-point tolerance.
float ratioTrackNullWeight(float sigmaT, float majorant, inout int boundViolations) {
    float maj = max(majorant, 1e-6);
    if (sigmaT > maj + 1e-5) boundViolations += 1;
    return clamp(1.0 - max(sigmaT, 0.0) / maj, 0.0, 1.0);
}

// ---- shader ----
// Tarocco — transmitted light study
// @render time=0.4
const float MAJORANT=6.0;
const float RADIUS=0.88;
const float SOURCE_SWING=0.54;
const int AA=2;
float phase;
int errors=0;

// Condition on the number of events. Integrate independent uniform
// event depths by quadrature before multiplying their expected weights.
vec3 transmit(vec3 pigment,float cloud){
    vec3 w=vec3(0.0);
    for(int j=0;j<4;j++){
        float z=(float(j)+0.5)*0.25;
        vec3 s=pigment*(0.76+0.24*cos(5.0*z+cloud));
        for(int k=0;k<3;k++)w[k]+=0.25*ratioTrackNullWeight(s[k],MAJORANT,errors);
    }
    vec3 term=vec3(exp(-MAJORANT)),sum=term;
    for(int n=1;n<=22;n++){
        term*=w*MAJORANT/float(n);
        sum+=term;
    }
    return sum;
}

// Nearest two juice vesicle axes
vec4 sacs(vec2 p){
    vec2 d=vec2(9.0),v=vec2(0.0);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 g=vec2(i,j);
        vec2 q=g+0.08+0.84*hash22(floor(p)+g)-fract(p);
        float l=dot(q,q);
        if(l<d.x){d=vec2(l,d.x);v=q;}
        else d.y=min(d.y,l);
    }
    return vec4(sqrt(d),v);
}
float wave(vec2 p){
    vec2 v=vec2(cos(phase),sin(phase));
    return fbm(p*2.3+v*SOURCE_SWING,3)+0.32*gradientNoise(p*6.0-v*0.7);
}
float outline(vec2 p){
    return length(p)+0.019*fbm(3.0*p,5)+0.003*gradientNoise(42.0*p);
}
vec3 fruit(vec2 p,float rim,float lime,out vec3 filterLight){
    float rough=fbm(p*19.0,4),grain=gradientNoise(p*116.0);
    vec2 q=p+0.026*vec2(fbm(p*3.0,4),fbm(p*4.0+12.0,4));
    float r=length(q);
    float a=atan(q.y,q.x+0.000001);
    float h=a*(11.0-lime*2.0)+0.74*sin(5.0*a)+0.44*sin(3.0*a)+0.22*rough;
    float sector=floor(h/6.2831853);
    float seam=abs(sin(h*0.5))*r/5.5;
    float inner=r-0.085-0.022*cos(h)-0.024*sin(7.0*a)-0.02*rough;
    float outer=0.896-rim+0.017*rough-0.018*cos(h)+0.022*sin(a*5.0);
    float edge=min(min(seam-0.006-0.002*lime,inner),outer);
    float pulp=smoothstep(-0.003,0.008,edge+0.005*grain);
    // Local axes turn with the individual carpels.
    float angle=(sector+0.5)*6.2831853/(11.0-2.0*lime);
    vec2 axis=vec2(cos(angle),sin(angle));
    vec2 uv=vec2(dot(q,axis),dot(q,vec2(-axis.y,axis.x)));
    uv.y/=0.76+0.45*uv.x;
    vec2 grid=uv*vec2(10.0,34.0)+0.49*rough+0.26*fbm(p*8.0,3);
    vec4 b=sacs(grid);
    float cell=hash12(floor(grid)+floor(fract(grid)+b.zw));
    float gap=b.y-b.x;
    float wall=exp(-10.0*gap);
    float blood=smoothstep(-0.39,0.37,fbm(q*4.7,4)+0.33*rough+0.22*cos(angle*4.0)+0.24*r);
    vec3 pigment=mix(vec3(0.16,3.2,6.0),vec3(3.46,5.96,6.0),blood);
    pigment=mix(pigment,vec3(2.1,1.45,5.76)+vec3(1.1,0.6,0.2)*blood,lime);
    pigment*=0.67+0.33*cell;
    vec3 flesh=transmit(pigment,rough*4.0+cell*5.0);
    flesh*=0.65+0.55*smoothstep(0.0,0.03,edge);
    flesh*=1.0-0.44*wall+0.14*grain+0.25*b.z;
    float peel=smoothstep(0.943,0.968,rim+0.017*rough+0.008*grain);
    float pore=sacs(p*53.0).x;
    float pits=exp(-38.0*pore*pore);
    vec3 pith=mix(vec3(0.57,0.32,0.105),vec3(0.49,0.57,0.2),lime)
        *(0.7+0.49*rough+0.32*grain-0.38*pits);
    pith*=0.67+0.38*smoothstep(0.0,0.04,-edge);
    vec3 skin=mix(vec3(0.44,0.064,0.001),vec3(0.073,0.18,0.004),lime)
        *(0.73+0.46*grain-0.47*pits);
    // Fine filaments follow each segment, fading into its central stem.
    float fiber=gradientNoise(uv*vec2(15.0,125.0)+rough*0.9);
    flesh*=1.0+fiber*0.3;
    flesh+=vec3(0.12,0.05,0.012)*(1.0-smoothstep(0.0,0.055,seam))*max(0.0,fiber+0.4);
    vec3 col=mix(mix(pith,flesh,pulp),skin,peel);
    filterLight=mix(0.1*col,flesh,pulp);
    // Relief in units of slice radius, with rolled cut edge.
    float height=mix(0.003*rough+0.0016*grain-0.002*pits,
        0.004*sqrt(max(0.0,gap))+0.0015*cell+0.0006*grain+0.004*rough,pulp);
    height-=0.015*smoothstep(0.971,1.013,rim);
    vec2 slope=vec2(dFdx(height),dFdy(height))*iResolution.y*RADIUS*0.5;
    vec3 n=normalize(vec3(-slope,1.0));
    vec3 lamp=normalize(vec3(-0.85,0.44+0.19*sin(phase),0.61));
    float spec=max(dot(n,normalize(lamp+vec3(0,0,1))),0.0);
    float lit=max(dot(n,lamp),0.0);
    float shine=pow(spec,62.0)*0.16+pow(spec,146.0)*1.9;
    col*=mix(0.38+1.1*lit,0.74+0.42*lit,pulp);
    col+=vec3(1.0,0.91,0.75)*shine*(0.08+0.92*pulp*smoothstep(-0.3,0.46,fbm(p*6.5,3)));
    return col;
}
float caustic(vec2 p){
    float w=wave(p);
    return 0.23+0.55*smoothstep(-0.32,0.47,w)+1.46*exp(-53.0*w*w);
}
// Almond-shaped seed, partially submerged. Narrow end faces the core.
vec3 seed(vec3 c,vec2 p,vec2 center,float tilt){
    vec2 axis=normalize(center);
    vec2 v=p-center;
    vec2 st=vec2(dot(axis,v),dot(vec2(-axis.y,axis.x),v));
    st.y+=tilt*st.x;
    st/=vec2(0.091,0.039);
    st.y/=max(0.45,1.0+0.32*st.x);
    float d=length(st);
    float h=sqrt(max(0.0,1.0-d*d));
    vec2 l=vec2(dot(axis,vec2(-0.85,0.53)),dot(axis,vec2(0.53,0.85)));
    float lit=clamp(dot(st,l)*0.68+0.58*h,0.0,1.0);
    float flute=gradientNoise(vec2(st.x*2.0,st.y*12.0));
    vec3 ivory=vec3(0.96,0.71,0.34)*(0.24+lit+0.09*flute);
    ivory+=vec3(1.2)*exp(-65.0*dot(st-l*0.42,st-l*0.42));
    c*=1.0-0.68*exp(-4.0*abs(d-1.0));
    return mix(c,ivory,1.0-smoothstep(0.89,1.06,d));
}
vec3 dew(vec3 c,vec2 p,float scale){
    vec2 g=p*scale;
    vec2 id=floor(g);
    vec2 v=fract(g)-0.5-0.4*(hash22(id)-0.5);
    float size=0.024+0.266*pow(hash12(id+2.21),4.0);
    vec2 u=v/size;
    float f=length(u);
    float aa=scale/(size*iResolution.y);
    vec2 l=vec2(-0.84,0.54);
    float x=dot(l,u);
    float spec=exp(-52.0*dot(u-l*0.48,u-l*0.48));
    vec3 drop=c*(0.23+0.4*smoothstep(-0.1,0.8,-x))+vec3(0.52,0.82,1.0)*
      (spec*2.7+0.45*exp(-22.0*abs(f-0.8))*max(-x,0.0));
    c*=1.0-0.75*exp(-2.0*dot(u+0.65*l,u+0.65*l));
    return mix(c,drop,1.0-smoothstep(0.97-aa,1.0+aa,f));
}
vec3 sampleTray(vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.0);
    vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    vec2 p=(uv-vec2(0.485,-0.05))/RADIUS;
    vec2 q=mat2(0.8,0.6,-0.6,0.8)*(uv-vec2(-0.742,0.162))/vec2(0.709,0.681);
    float r=outline(p),s=outline(q);
    vec3 ft,bt;
    vec3 front=fruit(p,r,0.0,ft);
    vec3 back=fruit(q,s,1.0,bt);
    front=seed(front,p,vec2(0.245,0.213),0.19);
    front=seed(front,p,vec2(-0.086,-0.264),-0.21);
    float light=caustic(uv*0.65);
    vec2 source=vec2(-0.25+0.52*cos(phase),0.48+0.25*sin(phase));
    light*=1.36/(1.0+0.53*dot(uv-source,uv-source));
    vec3 bg=vec3(0.009,0.042,0.051)*(0.83+0.68*fbm(uv*9.0,5)+0.22*gradientNoise(uv*120.0));
    bg*=0.35+light;
    bg=dew(dew(bg,uv,4.6),uv+1.0,15.0);
    bg*=0.15+0.85*smoothstep(1.0,1.17,s);
    float lower=1.0-smoothstep(0.996,1.004,s);
    vec3 col=mix(bg,back*light,lower);
    col*=0.09+0.91*smoothstep(1.0,1.19,r);
    // Diffuse fill and forward scatter soften the lower silhouette.
    float overlap=1.0-smoothstep(0.92,1.075,s);
    front*=mix(vec3(1.0),0.23+0.57*bt,overlap*(1.0-smoothstep(0.89,0.984,r)));
    front+=ft*0.14;
    col=mix(front*(0.28+1.55*light),col,smoothstep(0.997,1.003,r));
    col*=1.06-0.18*dot(uv,uv);
    return tonemapAgX(col);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 col=vec3(0.0);
    for(int j=0;j<AA;j++)for(int i=0;i<AA;i++){
        vec2 offset=(vec2(i,j)+0.5)/float(AA)-0.5;
        col+=sampleTray(fragCoord+offset)/float(AA*AA);
    }
    col=linearToSrgb(max(vec3(0.0),mix(vec3(dot(col,vec3(0.21,0.72,0.07))),col,1.14)));
    fragColor=vec4(errors>0?vec3(1.0,0.0,1.0):col,1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
