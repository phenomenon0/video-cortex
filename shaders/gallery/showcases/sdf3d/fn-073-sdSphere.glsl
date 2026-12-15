#version 300 es
// float sdSphere(vec3 p, float r) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-073-sdSphere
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
// 2D rotation matrix. `rot2(a) * v` rotates v counter-clockwise by a radians. (cos, sin) is renormalized because GLSL ES leaves trig precision undefined: on SwiftShader and some mobile GPUs a raw cos/sin pair is far enough from unit length that rotations stop preserving distances.
mat2 rot2(float a) {
    vec2 cs = normalize(vec2(cos(a), sin(a)));
    return mat2(cs.x, cs.y, -cs.y, cs.x);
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

// ---- shader-skills library: sdf3d ----
// Sphere of radius r.
float sdSphere(vec3 p, float r) { return length(p) - r; }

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

// ---- shader ----
// Fern scout | Salticidae
// @render time=1.2
const float EYE = 0.306;
const float TILT = 0.125;
float phase, px;
float sq(float a){return a*a;}
float halo(float x){return exp(-x*x);}
float cover(float d,float w){return 1.0-smoothstep(-w,w,d);}
float oval(vec2 p,vec2 r){return (length(p/r)-1.0)*min(r.x,r.y);}
vec3 grove(vec2 p){
    vec3 c=mix(vec3(.006,.023,.026),vec3(.19,.35,.11),smoothstep(-1.3,2.0,p.y-p.x*.5+fbm(p*2.,4)));
    for(int i=0;i<38;i++){
        vec3 h=hash33(vec3(i,15,24));
        float r=.04+.27*h.z;
        float d=length(p-(h.xy-.5)*vec2(4.2,2.4))-r;
        c+=mix(vec3(.07,.19,.13),vec3(.55,.46,.19),h.x)*cover(d,.025+r*.27)*(.35+.65*halo(d/.038));
    }
    return c*vec3(.19,.28,.32);
}
// Sample the same grove in world space through both pairs of lenses.
vec3 canopy(vec3 v,vec2 origin){
    vec3 q=v+vec3(.22*origin,0.);
    float gap=fbm(q.xy*vec2(4.,3.)+q.z*vec2(.65,-.44),5)+.76*v.y-.44;
    vec3 sky=mix(vec3(.09,.19,.36),vec3(.68,.92,1.),smoothstep(.18,.85,v.y));
    vec3 c=vec3(.0018,.004,.006)+sky*(.14+.86*smoothstep(-.16,.22,gap))*smoothstep(.12,.95,v.y);
    vec2 w=v.xy-vec2(-.53,.64);
    float window=length(w*vec2(.8,1.4)+.042*vec2(gradientNoise(q.xy*18.),gradientNoise(q.yx*23.)));
    c+=vec3(1.,.88,.69)*(13.*cover(window-.197,.017)+.63*halo(window/.35))*smoothstep(.08,.43,v.z);
    c+=vec3(4.,6.,8.)*halo((v.x-.955)*46.)*halo((v.y-.12)*7.)*smoothstep(.05,.32,v.z);
    c+=vec3(.11,.19,.052)*halo((v.y+.72-.08*v.x+.08*gap)*12.)*smoothstep(-.25,.63,v.x);
    return c;
}
vec3 lens(vec3 base,vec2 p,vec2 center,float r,float tilt){
    vec2 q=p-center;
    // d is the signed miss distance at the ray's point of closest approach.
    float d=sdSphere(vec3(q,0.),r);
    if(d>.059)return base;
    float z=sqrt(max(0.,-d*(2.*r+d)));
    vec3 n=normalize(vec3(rot2(-tilt)*q,z));
    vec3 v=reflect(vec3(0,0,-1),n);
    float fresnel=.205+1.8*pow(max(0.,1.-n.z),5.);
    vec3 glass=canopy(v,center)*fresnel;
    glass+=vec3(.009,.021,.028)*halo((n.z-.42)*7.)*(.65-.5*n.y);
    float ripple=fbm(p*86.,3);
    float a=dot(n.xy,vec2(-.54,.84));
    float lip=halo((d-.012+.002*ripple)/.006)*(.7+.43*ripple);
    vec3 rim=vec3(.009,.005,.003)+vec3(.43,.25,.128)*lip*(.042+pow(abs(a),4.));
    return mix(mix(base,rim,cover(d-.026+.006*ripple,.006)),glass,cover(d,px));
}
// A local grid of follicles. Tangent and curvature vary per strand.
// Evaluate root inclusion at the tangent plane of the silhouette.
vec3 coat(vec2 p,vec2 flow,float edge,vec2 grad,vec3 base,vec3 pigment,float size){
    vec2 cell=floor(p/size);
    vec3 light=vec3(0.);
    float density=0.;
    for(int j=-3;j<=3;j++)for(int i=-3;i<=3;i++){
        vec2 id=cell+vec2(i,j);
        vec2 local=p/size-id;
        vec2 delta=local-.5;
        if(abs(dot(delta,vec2(flow.y,-flow.x)))>1.8||dot(delta,flow)<-.74)continue;
        for(int k=0;k<5;k++){
            vec3 b=hash33(vec3(id,k));
            vec3 h=hash33(vec3(id,k+11));
            vec2 a=local-b.xy;
            vec2 dir=rot2(.69*(h.z-.5))*flow;
            float t=dot(a,dir);
            float len=.94+1.95*h.y;
            if(t<0.||t>len)continue;
            float f=t/len;
            float w=abs(dot(a,vec2(-dir.y,dir.x))+.52*(b.z-.5)*f*f)*size;
            float width=.00125*(1.2-f);
            float opacity=cover(w-width,px*.84)*min(1.,2.*width/px)*cover(edge-size*dot(a,grad),.005);
            float glint=(.055+3.1*pow(h.x,4.))*(.66+.78*f);
            density+=opacity;
            light+=opacity*glint*mix(vec3(.68,.41,.28),vec3(1.,1.04,1.14),b.z);
        }
    }
    return mix(base,pigment*light/max(.001,density),1.-exp(-density*1.5));
}
vec3 limb(vec3 c,vec2 p,vec2 a,vec2 b,float r,float blur){
    vec2 axis=b-a;
    float t=clamp(dot(p-a,axis)/dot(axis,axis),0.,1.);
    vec2 off=(p-a-axis*t)/r;
    float d=length(off);
    float light=dot(off,vec2(-.58,.81));
    float band=halo((t-.81)/.09)+.36*halo((t-.28)/.16);
    vec3 pigment=mix(vec3(.038,.013,.006),vec3(.56,.23,.063),band);
    vec3 val=pigment*(.22+smoothstep(-.4,.86,light))+vec3(.53,.32,.18)*halo((light-.81)/.26);
    return mix(c,val*(.66+.18*gradientNoise(p*18.)),cover((d-1.)*r,blur));
}
vec3 mandible(vec3 col,vec2 m,float side){
    // Dark folded fangs emerge under the basal segments.
    vec2 fang=m-vec2(.026,-.671);
    float hook=length(fang*vec2(1.,1.22));
    float fangD=abs(hook-.177)-.033*smoothstep(-.018,.165,fang.x);
    fangD=max(fangD,max(-fang.x,fang.y));
    vec3 horn=vec3(.016,.006,.004)+vec3(.13,.062,.027)*halo((hook-.19)/.008)*smoothstep(.0,.12,fang.x);
    col=mix(col,horn,cover(fangD,px));
    vec2 jaw=rot2(.10)*(m-vec2(.184,-.488));
    jaw.x+=.019*sq(jaw.y/.3);
    vec2 g=jaw/vec2(.163+.123*jaw.y,.262);
    g.x*=1.+.064*sin(27.*jaw.y+.43);
    float z=sqrt(max(.0,1.-dot(g,g)));
    vec2 grain=jaw*vec2(93.,26.)+vec2(side*9.,0.);
    grain.x+=3.*sq(g.y)+.62*gradientNoise(14.*jaw);
    float flutes=sin(34.*g.x+4.*g.y+.6*gradientNoise(grain*.3));
    float stripe=fbm(grain,3)+.26*flutes;
    vec3 n=normalize(vec3(side*g.x+.20*stripe,g.y+.08*gradientNoise(grain*2.),z));
    vec3 v=reflect(vec3(0,0,-1),n);
    float facing=dot(n,normalize(vec3(-.53,.41,.67)));
    vec3 beetle=mix(vec3(.108,.015,.21),vec3(.009,.19,.28),smoothstep(.18,.6,n.z+.21*stripe));
    beetle=mix(beetle,vec3(.042,.73,.32),smoothstep(.65,1.14,n.z+.12*stripe+.15*facing));
    float shine=halo((v.x+.54)*8.)*halo((v.y-.59)*4.)+.39*halo((v.x-.79)*11.)*halo(v.y*2.4);
    float ao=smoothstep(-.98,-.32,g.x)*smoothstep(-.02,.44,z)*(.2+.8*smoothstep(-.24,-.063,-jaw.y));
    vec3 c=beetle*(.078+max(0.,facing))*(.82+.68*stripe)+shine*vec3(.64,1.,.84);
    float boundary=(length(g)-1.)*.17;
    c+=vec3(.14,.49,.61)*halo((v.x+.89)*11.)*halo((v.y+.1)*2.2);
    col=mix(col,c*ao,cover(boundary,px));
    if(boundary<.07 && jaw.y>.058){
        float edge=.159-jaw.y-.047*g.x*g.x;
        vec3 tuft=coat(jaw+vec2(side*.43,0.),normalize(vec2(.54*g.x,-1.)),edge,vec2(0.,-1.),col,vec3(.12,.066,.032),.022);
        col=mix(col,tuft,smoothstep(.058,.109,jaw.y)*smoothstep(.0,.045,m.x)*cover(boundary-.018,.049));
    }
    return col;
}
vec3 portrait(vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    px=1.36/iResolution.y;
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 col=grove(uv);
    float tilt=TILT*sin(phase+.42*sin(phase))+.074;
    vec2 p=rot2(tilt)*(uv-vec2(.081*cos(phase),.036*sin(phase)))*1.046;
    float side=p.x<0.?-1.:1.;
    vec2 m=vec2(abs(p.x),p.y);
    vec2 knee=vec2(1.29+.081*side,.32+.16*side);
    vec2 body=vec2(abs(uv.x),uv.y);
    col=limb(col,body,vec2(.65,-.44),vec2(1.87,.11),.146,.093);
    col=limb(col,body,knee,vec2(1.84,-1.13),.148,.057);
    col=limb(col,body,vec2(.66,-.42),knee,.162,.049);
    col=limb(col,body,vec2(.35,-.38),vec2(1.28,-.86+.12*side),.19,.042);
    col=limb(col,body,vec2(1.28,-.93+.12*side),vec2(1.21,-1.3),.139,.058);
    vec2 h=p-vec2(0.,.04);
    vec2 s=h/vec2(1.076,.683);
    float edge=(pow(sq(sq(s.x))+sq(sq(s.y)),.25)-1.)*.77;
    vec2 big=m-vec2(.353,.143), small=m-vec2(.849,.249);
    float socket=min(length(big)-EYE,length(small)-.158);
    if(edge<.14){
        float patchiness=fbm(p*9.,4);
        float stripe=p.y+.21*p.x*p.x+.09*patchiness;
        vec3 fur=mix(vec3(.033,.019,.016),vec3(1.09,.254,.038),smoothstep(.21,.32,stripe));
        fur=mix(fur,vec3(.87,.69,.48),halo((socket-.077+.025*patchiness)/.056));
        fur=mix(fur,vec3(.86,.68,.51),halo((stripe+.236)/.077));
        vec2 outward=normalize(s*s*s+vec2(.0001));
        float light=.14+1.12*smoothstep(-.49,.71,p.y-.61*p.x);
        light+=3.9*halo(edge/.084)*max(.0,outward.y-.49*outward.x);
        fur*=light*(.76+.54*patchiness)*(.085+.915*smoothstep(.012,.108,socket));
        col=mix(col,fur*.22,cover(edge,.012));
        vec2 nearest=length(big)-EYE<length(small)-.158?big:small;
        vec2 flow=mix(vec2(p.x*.8,p.y-.13),nearest*vec2(side,1.),.69*halo(socket/.17));
        flow=normalize(flow+.106*vec2(gradientNoise(12.*p),gradientNoise(11.*p)));
        if(socket>0.)col=coat(p,flow,edge,outward,col,fur,.024);
    }
    col=lens(col,p,vec2(side*.353,.143),EYE,tilt);
    col=lens(col,p,vec2(side*.849,.249),.158,tilt);
    col=mandible(col,m,side);
    float lift=sin(phase+side*1.26);
    vec2 palp=rot2(-.39-.13*lift)*(m-vec2(.575+.046*cos(phase+side),-.526+.074*lift));
    float pe=oval(palp,vec2(.154,.256));
    vec3 hair=vec3(1.02,.81,.54)*(.22+.78*cover(pe+.047,.115))*(.84-.36*side+palp.y);
    col*=1.-.68*cover(pe-.027,.069);
    col=mix(col,hair*.3,cover(pe,.016));
    if(pe<.13)col=coat(palp,normalize(vec2(palp.x*1.71,-.24)),pe,normalize(palp*vec2(1.,.36)),col,hair,.031);
    col*=1.45/(1.+.35*dot(uv,uv));
    return tonemapAgX(col);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 a=vec2(.375,.125);
    vec2 b=vec2(-a.y,a.x);
    vec3 c=portrait(fragCoord+a)+portrait(fragCoord-a);
    c+=portrait(fragCoord+b)+portrait(fragCoord-b);
    fragColor=vec4(linearToSrgb(c*.25),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
