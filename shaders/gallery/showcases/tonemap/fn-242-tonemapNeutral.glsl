#version 300 es
// vec3 tonemapNeutral(vec3 c) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/tonemap/fn-242-tonemapNeutral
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
// Chroma — raking light over a box of cedar pencils
// @render time=0.54
#define AA 3
// @variant DEBUG_MODE=2
// @variant DEBUG_MODE=5
#define DEBUG_MODE 0 // 0 final | 2 normals | 5 HDR shoulder

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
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

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// Khronos PBR Neutral: leaves [0, ~0.76] almost untouched and compresses only highlights, preserving hue.
vec3 tonemapNeutral(vec3 c) {
    const float startCompression = 0.76;
    const float desaturation = 0.15;
    c = max(c, 0.0);
    float x = min(c.r, min(c.g, c.b));
    float offset = x < 0.08 ? x - 6.25 * x * x : 0.04;
    c -= offset;
    float peak = max(c.r, max(c.g, c.b));
    if (peak < startCompression) return c;
    const float d = 1.0 - startCompression;
    float newPeak = 1.0 - d * d / (peak + d - startCompression);
    c *= newPeak / peak;
    float g = 1.0 - 1.0 / (desaturation * (peak - newPeak) + 1.0);
    return mix(c, vec3(newPeak), g);
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const float EXPOSURE = 1.08;
const float PITCH = 2.20;
const float ROUNDING = .135;
const vec3 paint[7] = vec3[7](
 vec3(.46,.012,.122),vec3(.77,.026,.019),vec3(.99,.25,.018),
 vec3(.95,.59,.023),vec3(.024,.38,.165),vec3(.009,.27,.57),vec3(.13,.044,.39));
const float lengths[7] = float[7](2.04,2.62,1.94,3.12,2.35,1.24,2.19);
const float rolls[7] = float[7](.27,.08,-.26,.19,-.09,.32,-.13);
float bell(float x){return exp(-x*x);}
float pointY(int k){return lengths[k]+.48*float(k-3)*PITCH;}
float slope(int k){return .254+.026*sin(float(k)*3.7);}
float noiseAt(vec2 p){return valueNoise(p)-.5;}

// Intersect a view ray with the top faces and tangent arcs of the milled stock.
// Include back-facing vertices to keep the projected silhouette continuous.
float stock(float x,float turn,out vec2 normal){
    float h = -5.;
    normal = vec2(0.,1.);
    for(int j=-2;j<=2;j++){
        float a = turn+float(j)*1.04719755;
        vec2 n = vec2(sin(a),cos(a));
        float halfFace = (.905-ROUNDING)*.57735027;
        if(n.y>.001){
            float z = (.905-x*n.x)/n.y;
            if(abs(x*n.y-z*n.x)<=halfFace && z>h){h=z;normal=n;}
        }
        vec2 center = (.905-ROUNDING)*n+halfFace*vec2(n.y,-n.x);
        float dx = x-center.x;
        if(abs(dx)<ROUNDING){
            float dz = sqrt(max(0.,ROUNDING*ROUNDING-dx*dx));
            if(center.y+dz>h){h=center.y+dz;normal=vec2(dx,dz)/ROUNDING;}
        }
    }
    return h;
}

vec3 paper(vec2 p,float key){
    float shadow = 1.;
    vec3 dust = vec3(0.);
    float coverage = 0.;
    for(int j=0;j<7;j++){
        vec2 q = vec2(p.x-float(j-3)*PITCH,pointY(j)-p.y);
        float w = clamp(.042+slope(j)*(q.y-.58),0.,1.);
        float pen = .17+.18*(1.-w);
        float castShadow = smoothstep(-pen,pen,w-abs(q.x-1.04))*smoothstep(-.03,.71,q.y);
        float contact = bell(q.x/(.44+w))*smoothstep(-.2,1.9,q.y);
        shadow *= (1.-.88*castShadow)*(1.-.76*contact);
        vec2 u = q+vec2(.19,.03);
        if(dot(u,u)<1.9){
            vec2 cell = floor(p*13.);
            vec2 f = fract(p*13.)-.8*hash22(cell)-.1;
            float s = hash12(cell+54.);
            float grit = smoothstep(.71,1.,s-.54*dot(u,u*vec2(.84,1.55))+.53*noiseAt(p*4.));
            float spot = (1.-smoothstep(.01,.30,length(f*vec2(.74,1.3))))*grit;
            coverage += spot;
            dust += spot*paint[j]*(.22+.66*hash12(cell-3.));
        }
    }
    float tooth = .36*noiseAt(p*41.)+.21*noiseAt(p*19.)+.16*noiseAt(p*4.);
    float grazing = bell(.49*(p.y+.38*p.x-3.));
    vec3 board = vec3(.048,.059,.066)*(1.+tooth)*(.49+.74*grazing);
    return (board*(1.-coverage)+dust)*(.11+.89*shadow)*key;
}

vec3 scene(vec2 uv,float phase) {
    vec2 p = mat2(.90152,.43273,-.43273,.90152)*uv*4.97;
    int k = clamp(int(floor(p.x/PITCH+3.5)),0,6);
    float x = p.x-float(k-3)*PITCH;
    float y = pointY(k)-p.y;
    float seed = float(k)*23.7;
    vec2 t = vec2(x+seed,y+seed);
    float m = slope(k);
    float r = .042+m*y;
    vec2 face;
    float h = stock(x,rolls[k],face);
    float lamp = 5.75*sin(phase-1.02);
    float key = .55+.52*bell((p.x-lamp)*.19)+.24*bell((uv.x+.7)*.9);
    if(abs(x)>r || y<0. || h< -1.){
#if DEBUG_MODE == 5
        return vec3(0.);
#elif DEBUG_MODE == 2
        return vec3(.5,.5,1.);
#else
        return paper(p,key);
#endif
    }
    float z = sqrt(max(0.,r*r-x*x));
    float theta = atan(x,max(.0001,z));
    float grain = noiseAt(t*vec2(39.,3.));
    float fibre = noiseAt(t*vec2(17.,.72));
    float pore = noiseAt(t*48.);
    float cut = z-h+.018*grain+.009*pore;
    float lead = r-.353-.009*sin(4.*theta+seed)-.009*pore;
    bool wood = cut<0. && lead>0.;
    vec3 n;
    vec3 pigment = paint[k];
    vec3 albedo = pigment;
    float rough = .066;
    float gloss = 1.;
    float foil = 0.;
    if(cut<0.){
        // A rotating blade leaves shallow helical ridges across the axial grain.
        float v = y+.029*theta+.006*fibre;
        float knife = noiseAt(vec2(v*31.,theta*1.7+seed));
        float score = sin(89.*v+4.*knife+seed);
        float facet = floor(theta*6.+.5)/6.;
        float a = mix(theta,facet,.31)+.046*knife+.055*pore;
        n = normalize(vec3(sin(a),m+.029*score+.115*knife,cos(a)));
        if(wood){
            float ring = noiseAt(vec2(z*9.+x*4.+seed+.36*fibre,x*1.7));
            float splinter = noiseAt(vec2(t.x*61.+.48*fibre,t.y*5.));
            float grainTone = .53+.24*fibre+.36*grain+.51*ring+.28*splinter+.25*pore;
            albedo = mix(vec3(.32,.108,.042),vec3(1.,.76,.48),clamp(grainTone,0.,1.));
            albedo *= (1.+.12*knife+.013*score)*(1.-.37*bell(cut*43.));
            n.x += .15*splinter+.14*grain;
            gloss = .11;
            rough = .29;
        }else{
            albedo *= (.74+.35*pore+.21*knife+.025*score);
            rough = .16;
            gloss = .57;
            n = normalize(n+vec3(0.,.72*bell(y*27.),0.));
        }
    }else{
        // Varnish follows the grain. A recessed foil lozenge and twin rules
        // share the local coordinates of the upper flat.
        float u = x*cos(rolls[k])-h*sin(rolls[k]);
        float v = y-4.78;
        float d = abs(u)+.64*abs(v)-.196;
        float outline = abs(d)-.023;
        float rail = max(abs(abs(u)-.32)-.012,.01-v);
        float star = sqrt(abs(u))+.78*sqrt(abs(v))-.34;
        float stamp = min(min(outline,rail),star*.5)+.014*pore;
        foil = 1.-smoothstep(-.009,.009,stamp);
        n = vec3(face.x,0.,face.y);
        n.x += .036*fibre+.041*grain+.018*pore+.082*bell(cut*29.);
        n.y += .017*pore;
        n.x -= .19*bell(stamp*58.)*sign(u)*sign(d);
        albedo *= (1.+.065*fibre+.081*grain+.057*pore)*(1.-.6*bell(stamp*35.));
        albedo = mix(albedo,vec3(.57,.29,.073)*(.83+.43*pore),foil);
        gloss += foil*3.;
        rough += .09*foil+.024*grain;
    }
    n = normalize(n);
    vec3 L = normalize(vec3(-1.,.68,.75));
    float diffuse = max(0.,dot(n,L));
    float ao = 1.-.68*smoothstep(.67,1.04,abs(x))*smoothstep(1.8,3.9,y);
    vec3 fill = vec3(.145,.17,.22)*(.56+.44*n.z);
    vec3 body = albedo*(fill+vec3(1.38,1.23,1.04)*diffuse*key)*ao;
    // A pivoting stripbox and a cool stationary edge card.
    float dx = lamp-p.x+.30*p.y+.32*cos(phase);
    float dy = -1.1+1.7*cos(phase)-p.y;
    float delta = n.x-.124*dx;
    float strip = (.33*bell(delta/(rough+.16))+2.45*bell(delta/rough));
    strip *= bell((n.y-.08*dy)/(.119+rough))*bell(dx*.23);
    float rim = .63*bell((n.x-.67)/(rough+.032))*bell((p.y-1.)*.28);
    float sky = .18*bell((n.x+.49)/(rough+.15));
    vec3 refl = strip*vec3(1.,.89,.73)+rim*vec3(.59,.75,1.)+sky;
    refl *= mix(vec3(1.),vec3(1.,.61,.16),foil)*gloss*ao;
    vec3 hdr = body+refl;
#if DEBUG_MODE == 2
    return n*.5+.5;
#elif DEBUG_MODE == 5
    vec3 c = hdr*EXPOSURE;
    float lo = min(c.r,min(c.g,c.b));
    float offset = lo<.08 ? lo-6.25*lo*lo : .04;
    return vec3(step(.76,max(c.r,max(c.g,c.b))-offset));
#else
    return hdr;
#endif
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 c = vec3(0.);
    float phase = 6.2831853*fract(iTime/3.);
    for(int j=0;j<AA;j++)for(int i=0;i<AA;i++){
        vec2 uv = (2.*(fragCoord+(vec2(i,j)+.5)/float(AA)-.5)-iResolution.xy)/iResolution.y;
#if DEBUG_MODE == 0
        c += tonemapNeutral(EXPOSURE*scene(uv,phase));
#else
        c += scene(uv,phase);
#endif
    }
    fragColor = vec4(linearToSrgb(c/float(AA*AA))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
