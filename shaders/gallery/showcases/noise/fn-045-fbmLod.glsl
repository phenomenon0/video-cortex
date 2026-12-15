#version 300 es
// float fbmLod(vec2 p, int octaves, float footprint) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-045-fbmLod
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
// Screen-filtered 2D fBm with the same spectrum as fbm(p, octaves). Pass the pixel width in input lattice cells. Each octave fades between 4 and 2 pixels per cell. Unresolved bands contribute their mean (zero).
float fbmLod(vec2 p, int octaves, float footprint) {
    int count = clamp(octaves, 0, FBM_MAX_OCTAVES);
    if (count == 0) return 0.0;
    float width = max(footprint, 0.0);
    float sum = 0.0, amplitude = 1.0;
    const mat2 rotation = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= count || width >= 0.5) break;
        float keep = 1.0 - smoothstep(0.25, 0.5, width);
        sum += amplitude * keep * gradientNoise(p);
        p = 2.01 * (rotation * p) + vec2(17.13, -3.71);
        amplitude *= 0.5;
        width *= 2.01;
    }
    // Normalize by the requested spectrum so removing detail never boosts the remaining bands.
    return 1.4 * sum / (2.0 * (1.0 - exp2(-float(count))));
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
// UNDERTOW • late light on an basalt strand
// @render time=0.45
const float RUNUP = .235;
const float EXPOSURE = 1.45;
const vec2 SUN = vec2(-.94,.341);
float grain(vec2 q) {
    float pixel = max(length(dFdx(q)),length(dFdy(q)));
    return fbmLod(q,8,pixel);
}
// Clipped, tilted cooling blocks. Intersect a low roof with five pairs of facets.
float block(vec2 p, vec2 center, vec2 size, float tilt) {
    vec2 v = p-center;
    vec2 a = vec2(cos(tilt),sin(tilt));
    vec2 q = vec2(dot(v,a),dot(v,vec2(-a.y,a.x)))/size;
    float edge = max(max(abs(q.x),abs(q.y)),max(abs(.79*q.x+.59*q.y),abs(.57*q.x-.87*q.y)));
    edge=max(edge,abs(.95*q.y-.28*q.x+.12));
    float top = min(.68+.21*q.x-.12*q.y,.82-.38*q.x-.25*abs(q.y));
    float wall = 1.8*(1.-edge);
    float bevel = max(.15-abs(top-wall),0.);
    return size.y*(min(top,wall)-bevel*bevel/.6);
}
float reef(vec2 p) {
    float h = block(p,vec2(.51,.145),vec2(.29,.207),.48);
    h=max(h,block(p,vec2(.28,.014),vec2(.152,.132),.93));
    h=max(h,block(p,vec2(.75,.30),vec2(.139,.112),.08));
    h=max(h,block(p,vec2(.43,.37),vec2(.117,.077),-.27));
    h=max(h,block(p,vec2(.59,-.086),vec2(.115,.085),.3));
    h=max(h,block(p,vec2(.09,-.18),vec2(.106,.083),.58));
    h=max(h,block(p,vec2(-.09,-.21),vec2(.055,.051),.08));
    h=max(h,block(p,vec2(.91,.395),vec2(.066,.055),.75));
    h=max(h,block(p,vec2(1.15,-.42),vec2(.115,.079),-.33));
    h=max(h,block(p,vec2(1.30,-.46),vec2(.051,.037),.75));
    // Cooling joints cut across the larger blocks.
    float seam = p.y-.39*p.x+.102+.024*sin(16.*p.x)+.007*sin(39.*p.x);
    float branch = abs(p.x+.27*p.y-.447-.034*sin(p.y*17.))+max(-seam,0.);
    float joint = min(branch,abs(seam)+max(.0,p.x-.63)*.42);
    return h-.036*exp(-joint*135.)*smoothstep(.005,.055,h);
}
float sq(float x){return x*x;}
struct Relief {
    float bed,silt,grit,chip,base,h,shore,dam,curl,froth,fizz,d,seaLevel,contact,crest,chop,web;
    vec2 rockUV;
    vec3 heights;
};
// Evaluate the same three surfaces at adjacent points for continuous normals.
Relief sampleBeach(vec2 u, float t) {
    vec2 p = mat2(.84,-.542586,.542586,.84)*u;
    float bed = grain(p*2.8);
    float silt = grain(p*vec2(23.,6.));
    float grit = .8*grain(91.*u)+.6*grain(103.*p+3.);
    float chip = grain(u*34.);
    vec2 warp = vec2(grain(u*9.),grain(u*11.+17.));
    vec2 rockUV = u+.032*warp+.006*vec2(chip,grit);
    float base = reef(rockUV);
    float h = base+.009*chip+.003*grit+.021*warp.x;
    float shore = p.x+.14*bed+.025*silt;
    float surge = t+.87*p.y+.48*bed;
    float tide = .392+RUNUP*sin(surge);
    float dam = exp(-max(0.,-base)*9.);
    vec2 q = p-vec2(tide-.11*dam,.063*cos(surge));
    float curl = grain(q*3.8);
    q += .066*vec2(curl,grain(4.1*q+7.));
    float froth = grain(q*15.);
    float fizz = grain(q*68.);
    float d = tide-shore+.19*curl+.056*froth-.072*dam;
    float seaLevel = smoothstep(-.03,.075,d)*(.023+.066*max(d,0.));
    float contact = h-seaLevel;
    // The offshore breaker advances one wavelength in three seconds.
    float phase = 4.7*shore-t+1.05*curl+.6*bed;
    float crest = exp(4.*(cos(phase)-1.));
    float chop = grain(q*vec2(22.,10.)+vec2(cos(t),sin(t))*.35);
    float relief = .069*crest+.029*curl+.015*chop+.004*fizz;
    float web = 1.-smoothstep(.012,.108,abs(froth+.24*fizz));

    float cap = .012*froth+.005*fizz+.006*web+.025*crest;
    return Relief(bed,silt,grit,chip,base,h,shore,dam,curl,froth,fizz,d,seaLevel,contact,crest,chop,web,
                  rockUV,vec3(h,relief,cap));
}
vec3 normalAt(float dx,float dy,float stepSize) {
    return normalize(vec3(-dx,-dy,stepSize));
}
vec3 photograph(vec2 fragCoord) {
    vec2 uv = (2.0 * fragCoord - iResolution.xy) / iResolution.y;
    float t = 6.2831853 * fract(iTime / 3.0);
    float px = 2./iResolution.y;
    vec2 u = uv + .036*vec2(cos(t),sin(t)) + .043*uv*sin(t);
    px *= 1.+.043*sin(t);

    float stepSize = .74*px;
    Relief r0 = sampleBeach(u,t);
    vec3 dx = sampleBeach(u+vec2(stepSize,0.),t).heights-r0.heights;
    vec3 dy = sampleBeach(u+vec2(0.,stepSize),t).heights-r0.heights;
    vec3 L = normalize(vec3(SUN,.43));
    vec3 H = normalize(L+vec3(0.,0.,1.));
    float shadow=1.;
    float ao=0.;
    for(int i=1;i<=13;i++){
        float r=.008*float(i)+.002*float(i*i);
        float rise = reef(r0.rockUV+SUN*r)-max(r0.h,r0.seaLevel);
        shadow=min(shadow,smoothstep(-.009-.13*r,.009+.13*r,.43*r-rise));
        ao=max(ao,clamp(rise/(r+.028),0.,1.)*exp(-7.*r));
    }
    vec3 key=vec3(1.38,.94,.58)*shadow;
    vec3 sky=vec3(.21,.34,.47)*(1.-.7*ao);
    vec3 N=normalAt(dx.x,dy.x,stepSize);
    float wet=1.-smoothstep(.01,.115,r0.contact+.04*r0.chip);
    vec3 stone=mix(vec3(.043,.051,.055),vec3(.21,.141,.084),smoothstep(-.32,.57,r0.chip+.5*r0.silt));
    stone *= (1.+.68*r0.grit)*(1.-.61*wet);
    stone *= sky*(.52+.48*N.z)+key*max(dot(N,L),0.);
    stone += key*(.12+.56*wet)*pow(max(0.,dot(N,H)),32.);
    stone += sky*wet*.18*sq(1.-N.z);
    // Falling water leaves a thin reflecting film on the porous beach.
    float film=1.-smoothstep(.58,.78,r0.shore+.067*r0.silt+.015*r0.grit);
    vec3 beach = vec3(.068,.048,.036)*max(.05,1.+1.1*r0.grit+.5*r0.silt+.42*r0.bed);
    beach *= (.99-.78*film)*(sky+.62*key);
    beach += film*sky*(.25+.1*r0.silt+.12*r0.bed);
    beach *= 1.-.66*exp(-abs(r0.contact)*55.);

    // Two old high-water lines collect sorted chips of basalt.
    float line = min(abs(r0.shore-.78+.04*r0.silt),abs(r0.shore-1.16-.08*r0.bed));
    beach *= 1.-.32*exp(-line*36.);
    float scatter = clamp(.027+.52*exp(-line*22.)+.53*exp(-abs(r0.base)*7.)+.26*r0.bed,0.,1.);
    for (int i=0;i<2;i++) {
        float scale = i==0 ? 16. : 39.;
        vec2 cell = u*scale+float(i)*61.;
        vec2 id = floor(cell);
        vec2 seed = hash22(id);
        vec2 v = fract(cell)-.5+.50*(seed-.5);
        float radius = .048+.135*seed.x;
        float cover = smoothstep(.0,.08,scatter-hash12(id+37.));
        float w = px*scale*.66;
        v.y *= 1.+.6*seed.y;
        float m = length(v)+.025*r0.chip;
        float edge = 1.-smoothstep(radius-w,radius+w,m);
        float shade = 1.-smoothstep(.4*radius,radius+w*1.5,length(v+.69*radius*SUN));
        beach *= 1.-.75*cover*shade;
        vec3 facet = normalize(vec3(v/radius,.71));
        vec3 pebble = (.017+.083*seed.y*seed.y)*(sky+key*max(dot(facet,L),0.));
        pebble += key*.29*pow(max(0.,dot(facet,H)),17.);
        beach = mix(beach,pebble,cover*edge);
    }
    vec3 waterN=normalAt(dx.y,dy.y,stepSize);
    float depth = smoothstep(.05,1.97,r0.d+.68*r0.bed+.2*r0.silt);
    vec3 water=mix(vec3(.005,.139,.131),vec3(.001,.012,.026),depth);
    water *= (.58+.55*shadow)*(1.+.53*r0.curl+.27*r0.chop);
    water += sky*(.032+.45*sq(1.-waterN.z));
    water += key*(.48+2.7*exp(-sq((u.y-.59+.32*u.x)*1.6)))*pow(max(dot(waterN,H),0.),80.);

    float rim = exp(-abs(r0.contact)*32.);
    // Capillary foam collects at the lip, the breaker and submerged ledges.
    float density = .85*exp(-max(r0.d,0.)*8.)+.57*r0.crest+.39*rim+.23*r0.dam+.48*r0.curl+.32*r0.chop;
    float suds = smoothstep(.36,.72,density+.40*r0.web+.42*r0.fizz-.30*abs(r0.froth));
    vec3 foamN=normalAt(dx.z,dy.z,stepSize);
    vec3 foam = (sky+key*(.45+.51*dot(foamN,L)))*(.88+.68*r0.fizz);
    water=mix(water,foam,suds);
    float lip = smoothstep(-px*1.6,px*1.6,r0.d);
    beach *= 1.-.58*exp(-abs(r0.d)*63.);
    vec3 col=mix(beach,water,lip);
    float aa=max(px,fwidth(r0.contact)*.55);
    col=mix(col,stone,smoothstep(-aa,aa,r0.contact));
    col *= 1.-.17*dot(uv*vec2(.61,.86),uv*vec2(.61,.86));
    return tonemapAgX(max(col,0.)*EXPOSURE);
}
void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec3 color=vec3(0.);
    for(int i=0;i<4;i++) {
        vec2 offset=vec2(float(i%2),float(i/2))-.5;
        color+=.25*photograph(fragCoord+mat2(.44,.22,-.22,.44)*offset);
    }
    fragColor=vec4(linearToSrgb(color),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
