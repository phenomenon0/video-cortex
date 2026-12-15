#version 300 es
// float fovToFocal(float fovDegrees) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/camera/fn-171-fovToFocal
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

// ---- shader-skills library: camera ----
// Focal length (the z of the view-space ray) for a vertical field of view in degrees.
float fovToFocal(float fovDegrees) { return 1.0 / tan(radians(fovDegrees) * 0.5); }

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
// ABOVE THE INVERSION • an off-axis dolly zoom
// @render time=1.32
const float wide=90., tele=20.;
const float tau=6.28318530718;
const vec2 sun=vec2(.225,.098);

float alpine(vec2 p,int count){
    float base=-3.2+3.25*smoothstep(1.,34.,p.y);
    float amp=2.8+5.4*smoothstep(0.,36.,p.y);
    vec2 q=p*.136+vec2(8.42,1.93);
    float sum=0.;
    for(int j=0;j<9;j++){
        if(j>=count)break;
        float h=gradientNoise(q);
        sum+=amp*(.19-sqrt(.0008+h*h));
        q=mat2(.8,.6,-.6,.8)*q*2.09+3.8;
        amp*=.493;
    }
    return base+sum;
}
vec3 valley(vec2 r,float phase,float distanceCam){
    float d=length(r-sun);
    float haze=exp(-max(r.y,0.)*10.);
    vec3 sky=mix(vec3(.015,.094,.21),vec3(1.43,.48,.145),haze);
    float clouds=fbm(r*vec2(4.,29.)+.009*sin(phase),7);
    sky=mix(sky,vec3(.22,.13,.135)+vec3(.8,.34,.16)*haze,smoothstep(-.12,.48,clouds)*.61);
    sky+=vec3(1.,.56,.19)*(.034/(d+.005)+14.*(1.-smoothstep(.018,.020,d)));
    vec3 rd=normalize(vec3(r,1.));
    vec3 ro=vec3(0.,0.,-distanceCam);
    float t=.8;
    for(int i=0;i<195;i++){
        vec3 p=ro+t*rd;
        if(t>58.||p.y>8.)break;
        float gap=p.y-alpine(p.xz,7);
        if(gap<.00065*t){
            float e=t*(.0012+.6/(distanceCam*iResolution.y));
            vec2 s=vec2(e,0.);
            vec3 n=normalize(vec3(alpine(p.xz-s,9)-alpine(p.xz+s,9),2.*e,alpine(p.xz-s.yx,9)-alpine(p.xz+s.yx,9)));
            vec3 L=normalize(vec3(.66,.375,1.));
            float shadow=1.,stepLen=e*3.;
            for(int k=0;k<13;k++){
                vec3 b=p+L*stepLen;
                shadow=min(shadow,clamp(6.*(b.y-alpine(b.xz,6)+.072)/stepLen,0.,1.));
                stepLen*=1.57;
            }
            float snow=smoothstep(.42,.84,n.y+.22*p.y+.22*fbm(p.xz*3.,4));
            vec3 rock=mix(vec3(.074,.069,.065),vec3(.7,.81,.89),snow);
            vec3 stone=rock*(vec3(.14,.29,.45)*(.24+.76*n.y)+vec3(3.25,1.37,.43)*max(0.,dot(n,L))*shadow);
            float mist=fbm(p.xz*vec2(.44,.92),6);
            float fog=smoothstep(2.45,3.91,-p.y+mist);
            vec3 air=mix(vec3(.043,.112,.195),vec3(1.46,.487,.165),smoothstep(13.,57.,t));
            air+=vec3(.42,.16,.039)*exp(-d*8.);
            return mix(stone,air,1.-exp(-.026*t-1.81*fog));
        }

        t+=max(gap*.226,.002*t);
    }
    return sky;
}

// 24 inflated gores, tangent cone below the shoulder
float envelope(vec3 p){
    float r=length(p.xz), y=p.y-.212;
    float u=atan(p.x,-p.z+.000001)*24.;
    float radius=.46-.036*r*pow(.5-.5*cos(u),3.);
    return max(-.539-p.y,(y>-.19?length(vec2(r,y)):r*.9107-y*.413)-radius);
}

vec3 nylon(vec3 p,vec3 rd,float phase,float aa){
    vec2 e=vec2(.0012,0.);
    vec3 n=normalize(vec3(envelope(p+e.xyy)-envelope(p-e.xyy),envelope(p+e.yxy)-envelope(p-e.yxy),envelope(p+e.yyx)-envelope(p-e.yyx)));
    float u=atan(p.x,-p.z+.000001)*24./tau;
    float id=floor(u+.5), seam=abs(fract(u)-.5);
    float v=12.*(p.y-.04)+.077*cos(u*tau);
    float row=floor(v);
    float cell=hash12(vec2(id,row));
    float stitch=abs(fract(v+.5)-.5);
    vec3 ruby=vec3(.46,.017,.005);
    vec3 gold=vec3(.95,.31,.029);
    vec3 ink=vec3(.009,.039,.057);
    float chevron=abs(mod(id,6.)-3.);
    vec3 dye=mod(id,6.)<2.?gold:ruby;
    if(abs(row-1.-chevron)<1.5)dye=ink;
    if(row==1.+chevron)dye=vec3(.98,.71,.37);
    if(row>6.)dye=ink;
    if(row< -5.)dye=vec3(.024,.021,.025);
    if(p.y<-.51)dye*=.31;
    float wrinkle=fbm(vec2(u*6.,v*1.4),4);
    float fold=gradientNoise(vec2(u*18.,v*3.));
    float crease=exp(-9.*seam)+.72*exp(-12.*stitch);
    float wear=.88+.22*cell+.19*wrinkle+.49*fold*crease;
    wear+=.10*gradientNoise(vec2(u*29.,v*17.));
    vec3 key=normalize(vec3(.87,.39,.51));
    float nl=dot(n,key);
    float rim=pow(1.-clamp(dot(n,-rd),0.,1.),3.);
    float fire=pow(.5+.5*sin(phase-1.8),4.)*(.92+.08*sin(phase*9.));
    vec3 light=vec3(.165,.211,.285)*(.8+.38*n.y);
    light+=vec3(4.2,1.84,.61)*max(0.,nl);
    light+=vec3(1.15,.54,.19)*(.69+.68*n.x)*smoothstep(-.3,.48,p.y);
    light+=vec3(9.,2.8,.37)*fire*exp(-4.8*(p.y+.54));
    vec3 c=dye*light*wear;
    c+=vec3(1.,.46,.155)*rim*(.085+1.25*max(nl,0.));
    c*=.58+.42*smoothstep(.005,.053+aa*4.,seam);
    c*=.72+.28*smoothstep(.0,.034+aa*6.,stitch);
    return c;
}

vec3 flight(vec2 uv,float f,float phase){
    // Shift the principal point left. At z=0 the factor f cancels,
    // while remote ridge magnification still changes with the lens.
    vec3 ray=vec3(uv+vec2(.51,0.),f);
    vec3 ro=vec3(0.,0.,-f);
    vec3 p=ro+ray;
    p.y-=.018*sin(phase);
    vec2 b=p.xy;
    float aa=1./iResolution.y;
    if(abs(b.x)<.60&&abs(b.y-.09)<.72){
        vec3 rd=normalize(ray);
        p-=rd*.78;
        for(int j=0;j<114;j++){
            float h=envelope(p);
            if(h<.00026)return nylon(p,rd,phase,aa);
            if(h>1.)break;
            p+=rd*h*.51;
        }
    }
    vec3 col=valley(ray.xy/f,phase,f);
    float a=abs(b.x);
    if(a<.21&&b.y<-.535){
        float wire=abs(a-(.058+.49*(b.y+.71)));
        wire=min(wire,abs(a-(.042+.15*(b.y+.71))));
        if(b.y>-.71)col=mix(vec3(.009,.006,.004),col,smoothstep(.0004,.002+aa,wire));
        float flame=pow(.5+.5*sin(phase-1.8),5.);
        col+=flame*vec3(6.,1.52,.19)*exp(-length(vec2(54.*a,23.*(b.y+.55))));
        if(abs(a-.042)<.003&&b.y<-.619&&b.y>-.71) col=vec3(.011,.009,.008);
        if(a<.044&&abs(b.y+.628)<.012)col=vec3(.016);
        if(a<.021&&b.y<-.61&&b.y>-.644)col=vec3(.044,.028,.016);
        if(a<.016&&abs(b.y+.61)<.005)col+=flame*vec3(3.,.6,.035);
        if(a<.061+.09*(b.y+.71)&&abs(b.y+.746)<.043){
            float weave=.81+.19*cos(b.y*755.+sin(b.x*392.));
            float lip=exp(-abs(b.y+.71)*260.);
            weave*=.62+.38*smoothstep(.714,.739,-b.y);
            col=vec3(.116,.044,.014)*weave*(.41+.52*smoothstep(.024,.054,b.x));
            if(abs(a-.036)<.004||b.y>-.714)col*=.21;
            col+=vec3(.58,.22,.061)*(.34*lip+smoothstep(.048,.06,b.x));
            col+=flame*vec3(.28,.068,.007)*lip;
        }
    }
    return col;
}

void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float phase=tau*mod(iTime,3.)/3.;
    float fovDegrees=exp(mix(log(tele),log(wide),.5+.5*cos(phase)));
    float f=fovToFocal(fovDegrees);
    vec3 c=vec3(0.);
    for(int j=0;j<4;j++){
        vec2 offset=vec2(float(j),float((j*2+1- j/2)%4))*.25-.375;
        vec2 uv=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        float falloff=max(.4,1.-.28*dot(uv,uv)/4.);
        c+=.25*tonemapAgX(flight(uv,f,phase)*falloff*1.15);
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
