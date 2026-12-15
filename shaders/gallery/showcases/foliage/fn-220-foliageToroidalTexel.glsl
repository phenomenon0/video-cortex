#version 300 es
// ivec2 foliageToroidalTexel(ivec2 cell, ivec2 dim) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/foliage/fn-220-foliageToroidalTexel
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

// ---- shader-skills library: foliage ----
// Wrap an arbitrary signed world cell index into toroidal texture coordinates [0, dim - 1]. Avoids undefined negative integer modulo in GLSL ES 3.00.
ivec2 foliageToroidalTexel(ivec2 cell, ivec2 dim) {
    ivec2 safeDim = max(dim, ivec2(1));
    ivec2 q = ivec2(floor(vec2(cell) / vec2(safeDim)));
    ivec2 r = cell - q * safeDim;
    if (r.x < 0) r.x += safeDim.x;
    if (r.x >= safeDim.x) r.x -= safeDim.x;
    if (r.y < 0) r.y += safeDim.y;
    if (r.y >= safeDim.y) r.y -= safeDim.y;
    return r;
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
// Wild fruit • hanging at the woodland edge
// @render time=1.2
const float turn = 6.28318530718;
float clampUnit(float x){return clamp(x,0.,1.);}
mat2 swivel(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float radiusAt(float y){
    return .80*sqrt(max(0.,1.-y*y))*(1.+.35*y);
}
// Each latitude has its own circumference. Signed columns straddle the
// front meridian and signed rows straddle the equator.
vec4 skin(vec3 p,float twist){
    float lon=atan(p.x,p.z+.000001)/turn+twist;
    float lat=asin(clamp(p.y,-1.,1.))*5.;
    float pit=0.,seed=1.,tint=0.;
    for(int k=-1;k<=1;k++){
        int row=int(floor(lat+.5))+k;
        if(row < -7 || row>6) continue;
        float radius=radiusAt(sin(float(row)*.2));
        int count=max(3,int(26.*radius+.5));
        float u=lon*float(count)+.5*float(row)+.2*sin(float(row)*4.);
        for(int j=0;j<=1;j++){
            int col=int(floor(u))+j;
            ivec2 slot=foliageToroidalTexel(ivec2(col,row),ivec2(count,14));
            vec2 h=hash22(vec2(slot)+13.);
            vec2 q=vec2(u-float(col),lat-float(row))+(h-.5)*.36;
            q=swivel((h.y-.5)*.55)*q;
            float d=dot(q,q);
            pit+=exp(-10.*d);
            q.x*=1.+.85*q.y;
            float s=length(q*vec2(1.8,1.))-.188-.058*h.x;
            if(s<seed){seed=s;tint=h.y;}
        }
    }
    float offset=length(p.xz)-radiusAt(p.y);
    float flesh=offset+.060*pit;
    float pip=length(vec2((seed+.21)*.14,offset+.039))-.027;
    return vec4(min(flesh,pip),pit,flesh-pip,tint);
}
// Backlit gaps between leaves, projected through a wide aperture.
vec3 canopy(vec2 uv,float a){
    vec2 p=uv+.025*vec2(cos(a),sin(a));
    float shade=fbm(p*1.54,3);
    float sun=exp(-1.5*dot(p+vec2(1.,-.86),p+vec2(1.,-.86)));
    vec3 c=vec3(.003,.009,.014)+vec3(.022,.068,.052)*smoothstep(-.32,.38,shade);
    c+=vec3(.17,.19,.062)*sun;
    for(int i=0;i<68;i++){
        vec3 h=hash33(vec3(float(i)+7.,1.,11.));
        vec2 d=p-(h.xy-.5)*vec2(4.3,2.6)+.02*vec2(sin(a+h.z*8.),0.);
        d.x+=d.y*.14;
        float r=.055+.20*h.z;
        float b=length(d)/r;
        float glow=(1.-smoothstep(.38+.46*h.z,1.24,b))*(.72+.32*smoothstep(.5,.92,b));
        c+=glow*(.05+.95*h.z*h.z)*mix(vec3(.004,.017,.014),vec3(1.2,1.,.35),sun*sun*sun);
    }
    return c;
}
// Curled calyx blades. Project a shadow footprint down the fruit before
// compositing the overlapping folds, ribs and translucent margins.
vec3 crown(vec3 c,vec2 p,float a){
    vec2 s=p-vec2(0,.934);
    float x=s.x+.33*s.y*s.y+.075*s.y;
    if(s.y>0. && abs(x)<.048){
        float v=x/.048;
        c=mix(vec3(.011,.029,.004),vec3(.38,.52,.058),pow(.5-.5*v,2.))
          *(.85+.18*sin(26.*v+1.5*sin(s.y*16.))+.12*gradientNoise(s*86.));
    }
    vec4 top=vec4(0.);
    for(int i=0;i<9;i++){
        float f=float(i);
        float ang=(i==0? -1.31:i==1?1.64:i==2?-1.06:i==3?1.48:i==4?-.79:i==5?1.05:i==6?-.50:i==7?.61:.055);
        vec3 h=hash33(vec3(f,8.,2.));
        float span=i==0?.47:i==1?.55:i==3?.41:.44+.31*h.x+(i<4?.12:0.);
        mat2 rot=swivel(ang+.12*h.z);
        vec2 q=rot*s;
        float t=clamp(-q.y/span,0.,1.);
        float curl=(h.z-.5)*.42+.045*sin(a*2.+f);
        float bend=t*t*curl+.033*sin(6.*t+f)*t;
        q.x+=bend;
        float w=(.075+.07*h.y)*pow(max(0.,sin(3.14159265*t)),.84)*(1.25-.55*t);
        w+=.036*(1.-smoothstep(.0,.22,t));
        float v=q.x/max(.0001,w);
        vec2 shadow=rot*(s-vec2(.039,-.061)*(.44+t));
        float dist=max(abs(shadow.x+bend)-w,max(shadow.y,-shadow.y-span));
        if(i>=2)c*=.38+.62*smoothstep(-.034,.018+.065*t,dist);
        if(q.y>.022 || q.y< -span || abs(v)>1.23)continue;
        float veins=abs(fract(t*10.-abs(v)*.62+.15*sin(t*29.+f))-.5);
        float rib=exp(-abs(q.x)*206.);
        float edge=abs(v)+.055*veins+.031*gradientNoise(q*82.);
        float fold=.54+.28*sin(v*4.+t*5.+f)+.19*sin(v*2.-t*7.)+.19*v;
        float grain=fbm(q*vec2(85.,36.),3);
        vec3 leaf=mix(vec3(.027,.078,.005),vec3(.16,.31,.019),clampUnit(fold+.43*grain));
        leaf*=.75+.4*smoothstep(.0,.16,veins)+.25*grain;
        leaf+=vec3(.25,.29,.046)*(rib+.83*smoothstep(.83,1.,edge));
        leaf*= (.22+.93*smoothstep(.0,.78,t))*(.29+.91*clampUnit(.4-ang*.5));
        leaf+=vec3(.6,.64,.16)*smoothstep(.92,1.,edge)*clampUnit(-ang+.2)*t;
        float alpha=1.-smoothstep(-.0016,.0016,(edge-1.)*w);
        top=mix(top,vec4(leaf,1.),alpha);
    }
    return c*(1.-top.a)+top.rgb;
}
vec3 fruit(vec3 pos,float twist,vec4 hit){
    vec2 e=vec2(.0014,0.);
    vec3 n=normalize(vec3(skin(pos+e.xyy,twist).x,skin(pos+e.yxy,twist).x,skin(pos+e.yyx,twist).x)-hit.x);
    vec3 st=pos;
    st.xz=swivel(-twist*turn)*st.xz;
    vec4 rough=gradientNoiseD(st*51.);
    vec4 fine=gradientNoiseD(st*112.);
    vec3 bump=.071*rough.yzw+.049*fine.yzw;
    bump.xz=swivel(twist*turn)*bump.xz;
    n=normalize(n+bump);
    vec3 macro=normalize(vec3(pos.x,-radiusAt(pos.y)*(radiusAt(pos.y+.001)-radiusAt(pos.y-.001))*500.,pos.z));
    vec3 l=normalize(vec3(-1.,.46,.19));
    float facing=dot(macro,l);
    float direct=clampUnit(dot(n,l)*.86+.21)*smoothstep(-.47,.1,facing);
    float wrap=clampUnit(.52+.52*facing);
    float pit=clampUnit(hit.y);
    float gold=smoothstep(-.001,.001,hit.z);
    float m=fbm(st*6.,4,2.01,.5)+.18*rough.x+.13*fine.x;
    float stain=clampUnit(.43+.75*m+.31*pos.y);
    vec3 red=mix(vec3(.31,.001,.003),vec3(.91,.021,.004),stain);
    vec3 c=red*(vec3(.055,.059,.11)+vec3(.61,.18,.1)*wrap*wrap+direct*1.03);
    c*=1.-.81*pit;
    c*=.56+.44*smoothstep(.0,.013,abs(hit.z));
    vec3 pip=mix(vec3(.21,.049,.004),vec3(.96,.52,.095),clampUnit(hit.w+.22*m+pos.y*.32));
    float glint=clampUnit(dot(n,normalize(vec3(-.61,.46,1.))));
    pip*=.056+.115*wrap+.7*direct+.57*pow(glint,3.);
    pip+=vec3(.9,.66,.37)*pow(glint,32.)*.81;
    pip*=.42+.58*smoothstep(.0,.016,hit.z);
    c=mix(c,pip,gold);
    vec3 ref=reflect(vec3(0,0,-1),n);
    float fres=.038+.69*pow(1.-clampUnit(n.z),4.);
    float sky=clampUnit(.54+.46*ref.y);
    vec3 spec=vec3(.28,.43,.63)*sky*sky;
    float key=clampUnit(dot(l,ref));
    spec+=vec3(1.,.89,.72)*(3.*pow(key,9.)+26.*pow(key,72.))*smoothstep(-.33,.18,facing);
    spec+=vec3(.44,.68,1.)*5.*pow(clampUnit(dot(ref,normalize(vec3(.96,.2,-.52)))),24.);
    c+=spec*fres*(1.-.72*pit)*(.94+.26*fine.x);
    c+=vec3(1.,.21,.018)*pow(clampUnit(1.-macro.z),2.)*wrap*wrap*.78;
    return c*(1.-.83*smoothstep(.59,.97,pos.y));
}
// Pinned dew, with an approximate transmitted red lobe and reflected canopy.
vec3 dew(vec3 c,vec3 pos,float twist,vec3 bead){
    float angle=bead.x-turn*twist;
    vec2 centre=vec2(sin(angle)*radiusAt(bead.y),bead.y);
    vec2 q=(pos.xy-centre)/bead.z;
    q.x/=cos(angle);
    q.x*=1.+.15*q.y;
    float d=length(q);
    if(d>1.55)return c;
    float caustic=length(q-vec2(.61,-.35));
    c*=.54+.46*smoothstep(.86,1.53,length(q-vec2(.19,-.12)));
    if(d>=1.)return c;
    vec3 n=normalize(vec3(q,sqrt(max(.00001,1.-d*d))+.12));
    vec3 ray=reflect(vec3(0,0,-1),n);
    float f=.035+.87*pow(1.-n.z,3.);
    vec3 env=mix(vec3(.006,.013,.011),vec3(.82,1.28,1.5),smoothstep(.12,.49,ray.y));
    float sun=pow(clampUnit(dot(ray,normalize(vec3(-1.,.55,.13)))),65.);
    vec3 lens=vec3(.28,.005,.001)*(.37+.54*n.z)+.37*c;
    lens+=vec3(1.8,.32,.025)*exp(-13.*caustic*caustic);
    lens=mix(lens,env,f)+vec3(5.,4.6,3.4)*sun;
    return mix(c,lens,1.-smoothstep(.93,1.,d));
}
vec3 plate(vec2 uv,float a){
    vec3 col=canopy(uv,a);
    vec2 p=swivel(.58+.069*sin(a))*(uv*1.21-vec2(.72,.914))+vec2(0,1.20);
    float twist=.038*sin(a+.56);
    p.x+=.041*sin(5.*p.y+.3)+.018*p.y;
    float r=radiusAt(p.y);
    if(r>0. && abs(p.x)<r){
        vec3 pos=vec3(p,sqrt(max(0.,r*r-p.x*p.x)));
        vec4 hit=vec4(0.);
        for(int i=0;i<38;i++){
            hit=skin(pos,twist);
            if(hit.x<.00038 || pos.z<-.14)break;
            pos.z-=max(.00042,hit.x*.70);
        }
        if(hit.x<.001){
            col=fruit(pos,twist,hit);
            col=dew(col,pos,twist,vec3(-.404,.332,.065));
            col=dew(col,pos,twist,vec3(-.196,.329,.021));
            col=dew(col,pos,twist,vec3(-.51,.237,.032));
            col=dew(col,pos,twist,vec3(.302,-.228,.041));
            col=dew(col,pos,twist,vec3(.397,-.291,.016));
        }
    }
    if(p.y>.06)col=crown(col,p,a);
    return col*(1.-.54*smoothstep(.68,2.22,length(uv)));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float a=turn*fract(iTime/3.);
    vec3 col=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 uv=(2.*(fragCoord+swivel(float(i)*1.5707963)*vec2(.125,.375))-iResolution.xy)/iResolution.y;
        vec3 light=plate(uv,a);
        col+=.25*tonemapAgX(light*1.23);
    }
    fragColor=vec4(linearToSrgb(col)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
