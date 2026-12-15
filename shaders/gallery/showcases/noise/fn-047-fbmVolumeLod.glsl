#version 300 es
// float fbmVolumeLod(vec3 p, int octaves, float footprint) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-047-fbmVolumeLod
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
// Filtered 3D fBm matching fbm(p, octaves, 2.02, 0.5) at full detail. Supply the larger of the pixel footprint and the step length in lattice cells. Bands fade out at two samples per cell.
float fbmVolumeLod(vec3 p, int octaves, float footprint) {
    const mat3 rotation = mat3(0.00, 0.80, 0.60,
                               -0.80, 0.36, -0.48,
                               -0.60, -0.48, 0.64);
    int count = clamp(octaves, 0, FBM_MAX_OCTAVES);
    if (count == 0) return 0.0;
    float width = max(footprint, 0.0);
    float sum = 0.0, amplitude = 1.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= count || width >= 0.5) break;
        float keep = 1.0 - smoothstep(0.25, 0.5, width);
        sum += amplitude * keep * gradientNoise(p);
        p = 2.02 * (rotation * p) + vec3(17.13, -3.71, 5.29);
        amplitude *= 0.5;
        width *= 2.02;
    }
    // Keep the original normalization even when only the first band is resolved.
    return sum / (2.0 * (1.0 - exp2(-float(count))));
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

// ---- shader ----
// Last breath • macro study of a spent match
// @render time=1.2
const vec2 HEAD=vec2(-.465,-.338);
const int SLICES=96;
const float DENSITY=.72;
float sqM(float x){return x*x;}
mat2 turnM(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}

vec3 bar(vec2 u){
    vec3 c=vec3(.004,.009,.013)+vec3(.028,.07,.085)*exp(-2.*length(u-vec2(-1.,.68)));
    for(int i=0;i<19;i++){
        vec3 seed=hash33(vec3(i,4,15));
        vec2 p=vec2(3.9,2.2)*(seed.xy-.5);
        float r=.038+.214*seed.z;
        float d=length(u-p)/r;
        float b=.44*(1.-smoothstep(.76,1.24,d))+.48*exp(-4.*d*d)+.21*exp(-45.*sqM(d-.88));
        c+=mix(vec3(.08,.27,.34),vec3(1.,.32,.065),smoothstep(-1.,.4,p.x))*b*(.006+.105*seed.z*seed.z)*smoothstep(.42,1.35,length(p));
    }
    return c;
}

// Distance between the nearest two grains shrinks at a fissure.
vec2 plates(vec2 p){
    vec2 d=vec2(8.);
    float tone=0.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 id=floor(p)+vec2(i,j);
        vec3 s=hash33(vec3(id,7.));
        float r=length(id+.08+.84*s.xy-p);
        if(r<d.x){tone=s.z;d=vec2(r,d.x);}
        else d.y=min(d.y,r);
    }
    return vec2(d.y-d.x,tone);
}

// Orthographic relief. The head and the rounded split stick overlap at the collar.
vec3 matchLight(vec2 v,float t,float px,vec3 bg){
    vec2 p=turnM(-.34)*v;
    p.y-=.045*(cos(3.2*clamp(p.x,-.981748,0.))-1.);
    if(abs(p.y)>.30||p.x>.35)return bg;
    float x=p.x;
    float fiber=fbmVolumeLod(vec3(p*vec2(4.,75.),3.),6,75.*px);
    float chip=fbmVolumeLod(vec3(p*26.,4.),6,26.*px);
    float scar=fbmVolumeLod(vec3(p*8.,7.),8,8.*px);
    float burn=smoothstep(-1.08,-.71,x+.31*fiber+.19*scar);
    float r=.214+.068*scar+.039*chip-.048*smoothstep(.04,.24,-x);
    float end=x-clamp(x,-.185,.052);
    float cap=length(vec2(end,p.y))-r;
    float stick=abs(p.y)-.112+.018*burn+.012*fiber;
    float edge=min(cap,max(stick,x));
    if(edge>px)return bg;
    float head=smoothstep(-.012,.012,max(stick,x)-cap);
    float z=sqrt(max(.00001,r*r-end*end-p.y*p.y));
    float bevel=1.-smoothstep(-.022,0.,stick);
    vec3 woodN=normalize(vec3(0.,sign(p.y)*(1.-bevel)+.22*tanh(155.*(p.y-.054)),.14+.86*bevel));
    vec3 n=normalize(mix(woodN,normalize(vec3(end,p.y,z)),head));
    vec3 pos=vec3(p,mix(.09,z,head));
    float coarse=fbmVolumeLod(pos*11.,7,11.*px);
    float grit=fbmVolumeLod(pos*57.,5,57.*px);
    vec2 cells=plates((p+vec2(.039*chip,.051*coarse))*mix(vec2(7.,34.),vec2(13.,15.),head));
    float gap=1.-smoothstep(.004,.128,cells.x+.32*grit);
    float dust=fbmVolumeLod(vec3(p*86.,1.2),4,86.*px);
    float flake=smoothstep(.02,.27,cells.x);
    vec2 bump=vec2(chip+dust*.84,grit)*2.05+vec2(coarse,scar)*.86;
    n=normalize(n+vec3(mix(vec2(.035*chip,.46*fiber),bump,burn),0.));
    float key=max(0.,dot(n,normalize(vec3(-.52,.84,.17))));
    float rim=pow(max(0.,dot(n,normalize(vec3(.61,.78,-.13)))),3.);
    float pores=exp(3.2*grit+2.7*dust+1.5*chip)*(.12+.85*flake)*(.42+cells.y);
    float ash=smoothstep(.014,.34,coarse+.24*scar+.23*grit+.14*p.y);
    vec3 coal=mix(vec3(.019,.017,.016),vec3(.24,.235,.22),ash)*pores;
    float split=fbmVolumeLod(vec3(p*vec2(11.,149.),7.6),4,149.*px);
    vec3 wood=vec3(.55,.28,.115)*exp(2.7*fiber+.9*coarse+1.36*split+.62*dust);
    vec3 albedo=mix(wood,coal,burn);
    float ao=mix(.18+.82*smoothstep(0.,.16,cap),1.,head);
    vec3 c=albedo*ao*(vec3(.22,.21,.24)+vec3(1.17,1.69,2.12)*key+vec3(3.8,2.1,1.)*rim);
    float pulse=.088*sin(3.*t-9.*x)+.045*sin(7.*t+12.*p.y);
    float oxygen=fbmVolumeLod(pos*6.2+5.8,7,6.2*px);
    float heat=smoothstep(-.69,-.14,x+.24*scar)*clamp(.23-coarse*1.75+chip*.49+pulse+.74*p.y+1.54*oxygen+.46*x,0.,1.);
    float fire=heat*(.18+gap*1.58+.39*grit+.22*cells.y);
    c+=vec3(6.,.49*fire,.016*fire*fire)*fire*fire;
    c+=vec3(.28,.026,.001)*heat*pores;
    return mix(c,bg,smoothstep(-px,px,edge));
}

// Unwind a buoyant eddy before integrating a folded sheet along the optical axis.
vec3 vapor(vec2 v,float t,float px,vec3 c,float layer){
    vec2 q=v-vec2(.072,.151);

    // Two staggered upward translations exchange weight at zero visibility.
    float a=fract(t/6.2831853);
    float b=fract(a+.5);
    vec3 stream=vec3(q*3.2,2.7);
    float wind=mix(fbmVolumeLod(stream-vec3(0.,1.9*a,0.),3,3.2*px),
                   fbmVolumeLod(stream-vec3(0.,1.9*b,0.),3,3.2*px),.5+.5*cos(t));
    q+=smoothstep(.02,.9,q.y)*vec2(.23*wind,.149*wind);
    vec2 center=vec2(.55+.066*sin(t),.67+.041*cos(t));
    center+=layer*vec2(.055,.048);
    vec2 d=q-center;
    float spin=(3.82+.51*sin(t)-.85*layer)*exp(-11.*dot(d,d));
    q=center+turnM(spin)*d;
    vec2 counter=vec2(.17+.06*cos(t),.53+.054*sin(t));
    vec2 e=q-counter;
    q=counter+turnM(-1.94*exp(-36.*dot(e,e)))*e;
    float y=q.y;
    float w=.026+(.255+.084*layer)*max(y,0.);
    float x=q.x-.84*y*y-.071*y*sin(10.*y-2.*t);
    // Evaluate the pixel footprint through both eddies before any ray exits.
    vec3 bound=vec3(x,y,1.8*w);
    float pixel=max(px,max(length(dFdx(bound)),length(dFdy(bound))));
    if(abs(x)>3.8*w||y<=0.)return c;
    float dz=3.6*w/float(SLICES);
    float footprint=4.6*max(pixel,dz);
    float mass=0.;
    for(int i=0;i<SLICES;i++){
        float s=(float(i)+.5)*3.6/float(SLICES)-1.8;
        vec3 p=vec3(x,y,s*w);
        float f=fbmVolumeLod(4.6*p+vec3(.32*cos(t),.6*sin(t),3.),7,footprint);
        float phase=layer+9.*y-2.*t+2.6*s+1.6*f;
        float fold=.76*sin(phase)+.23*sin(2.4*s+14.*y-3.*t);
        float offset=x/w+2.35*f+fold;
        mass+=exp(-62.*offset*offset-1.45*s*s)*max(.1,1.+2.*f)*dz;
    }
    float opacity=1.-exp(-DENSITY*mix(.79,.37,layer)*mass*smoothstep(0.,.08,y)/(w*(.15+y)));
    return mix(c,vec3(.52,.78,1.03)+vec3(5.,.78,.04)*exp(-8.*y),opacity);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    float t=6.2831853*fract(iTime/3.);
    float px=2./iResolution.y;
    vec2 v=uv-HEAD;
    vec3 bg=bar(uv);
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 sub=vec2(i%2,i/2)-.5;
        c+=.25*matchLight(v+sub*.5*px,t,.5*px,bg);
    }
    c+=vec3(.109,.016,.001)*exp(-5.*length(v-vec2(.086,.093)))*(1.+.17*sin(3.*t));
    c+=vec3(.19,.024,.001)*exp(-16.*length(v-vec2(.102,.125)))*(1.+.23*sin(3.*t));
    c=vapor(v,t,px,c,1.);
    c=vapor(v,t,px,c,0.);
    c*=1.52*exp(-.32*dot(uv,uv));
    fragColor=vec4(linearToSrgb(tonemapAgX(c))+.009*(hash12(floor(fragCoord))-.5),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
