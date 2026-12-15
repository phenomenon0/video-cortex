#version 300 es
// float sdStar(vec2 p, float r, int n, float m) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf2d/fn-110-sdStar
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
const float PI  = 3.14159265358979;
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
// Random vec2 in [0,1)^2 for an integer-valued 2D input.
vec2 hash22(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x2545u))).xy;
}

// ---- shader-skills library: noise ----
// Unit gradient for a 2D lattice point.
vec2 latticeGradient(vec2 cell) {
    float a = TAU * hash12(cell);
    return vec2(cos(a), sin(a));
}
// 2D simplex noise with analytic gradient. Returns vec3(value, d/dx, d/dy). Sums three radial kernels (0.5 - r^2)^4 on a triangular lattice instead of blending four square-cell corners, so it has fewer axis-aligned artifacts than gradientNoise. rotation (radians) spins every lattice gradient: animating it gives flow noise that churns in place instead of sliding (Perlin and Neyret 2001). Scaled so |value| <= 1 exactly.
vec3 simplexNoiseD(vec2 p, float rotation) {
    const float SKEW = 0.36602540378;     // (sqrt(3) - 1) / 2: square lattice -> triangle lattice
    const float UNSKEW = 0.21132486541;   // (3 - sqrt(3)) / 6
    vec2 cell = floor(p + (p.x + p.y) * SKEW);
    vec2 d0 = p - cell + (cell.x + cell.y) * UNSKEW;
    vec2 o = (d0.x > d0.y) ? vec2(1.0, 0.0) : vec2(0.0, 1.0);   // which of the cell's two triangles holds p
    vec2 corners[3] = vec2[3](cell, cell + o, cell + 1.0);
    vec2 offsets[3] = vec2[3](d0, d0 - o + UNSKEW, d0 - 1.0 + 2.0 * UNSKEW);
    mat2 spin = rot2(rotation);
    vec3 sum = vec3(0.0);
    for (int k = 0; k < 3; k++) {
        vec2 d = offsets[k];
        float t = max(0.5 - dot(d, d), 0.0);
        vec2 g = spin * latticeGradient(corners[k]);
        float gd = dot(g, d);
        float t3 = t * t * t;
        // value t^4 (g.d); gradient t^4 g - 8 t^3 (g.d) d
        sum += vec3(t3 * t * gd, t3 * t * g - 8.0 * t3 * gd * d);
    }
    return 99.2 * sum;   // 1 / max over the simplex of sum t^4 |d|
}
vec3 simplexNoiseD(vec2 p) { return simplexNoiseD(p, 0.0); }
// 2D simplex noise.
float simplexNoise(vec2 p) { return simplexNoiseD(p, 0.0).x; }

// ---- shader-skills library: sdf2d ----
// Star with n points and outer radius r. m in [2, n] sets the inner angle: m = 2 is the spikiest and m = n is a regular n-gon.
float sdStar(vec2 p, float r, int n, float m) {
    float an = PI / float(n);
    float en = PI / m;
    vec2 acs = vec2(cos(an), sin(an));
    vec2 ecs = vec2(cos(en), sin(en));
    float len = length(p);
    if (len < 1e-12) return -r * acs.x;
    float bn = mod(atan(p.x, p.y), 2.0 * an) - an;
    p = len * vec2(cos(bn), abs(sin(bn)));
    p -= r * acs;
    p += ecs * clamp(-dot(p, ecs), 0.0, r * acs.y / ecs.y);
    return length(p) * sign(p.x);
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader ----
// Low water | a cushion of coral and bone under the surge
// @render time=0.65
const float RADIUS=.83;
const float DIVISOR=3.76; // installed library convention, see notes
const float SQUASH=.745;
float phase;
vec2 orbit;
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}

float bell(float x){return exp(-x*x);}
float sat1(float x){return clamp(x,0.,1.);}

// Move in the animal's frame. Tangential travel grows towards the free tips.
vec2 localPoint(vec2 p){
    float r=length(p);
    float sweep=.155*sin(3.8*p.y+1.7*p.x)+.075*cos(4.2*p.x);
    float lift=smoothstep(.38,.96,r);
    return turn(-.38+r*sweep+lift*.067*sin(phase-5.*r+2.*p.y))*p
        *(1.+.046*sin(5.*p.x-2.*p.y)+.022*lift*sin(phase+4.*p.x));
}
float outline(vec2 q){
    return sdStar(q,RADIUS,5,DIVISOR)-.059+.004*simplexNoise(q*13.);
}
// Rounded cross section without a crease at the medial axis.
float mantle(vec2 q){
    float depth=max(0.,-outline(q));
    float width=max(.048,.21-.178*length(q));
    float v=sat1(depth/width);
    return (.057+.52*width)*sqrt(v*(2.-v))+.032*bell(length(q)/.24);
}
// Cellular ossicles, retaining the vector to the closest centre.
vec3 seed(vec2 p){
    vec2 b=floor(p);
    vec3 best=vec3(9.);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 id=b+vec2(i,j);
        vec2 h=hash22(id);
        vec2 v=p-id-.14-.72*h;
        if(dot(v,v)<dot(best.xy,best.xy))best=vec3(v,fract(h.y*31.));
    }
    return best;
}
vec3 shade(vec3 albedo,vec3 n,float shine){
    vec3 L=normalize(vec3(-.84,.76,.67));
    vec3 V=vec3(0.,-.667,.745);
    float dif=max(0.,dot(n,L));
    float glint=max(0.,dot(n,normalize(V+L)));
    return albedo*(vec3(.095,.19,.25)*(n.z*.55+.45)+vec3(1.6,1.35,1.02)*dif)
        +shine*vec3(.83,.97,1.)*(.29*pow(glint,22.)+pow(glint,98.));
}
// Irregular staggered files of calcified plates, compressed along each ray.
vec3 plates(vec2 q){
    float a=length(q)<.001?0.:atan(q.x,q.y);
    float k=floor(a/1.25663706+.5);
    vec2 ray=turn(k*1.25663706)*q;
    float w=max(.046,.21-.178*ray.y);
    float across=ray.x/w;
    float row=across*3.55+.11*sin(22.*ray.y+5.*across);
    float j=floor(row+.5);
    float u=-14.*log(max(.15,1.-.86*ray.y))+.5*mod(j,2.)+k*1.73;
    vec2 id=vec2(j,floor(u+.5));
    vec2 h=hash22(id+23.*k);
    vec2 offset=vec2(row,u)-id+.22*(h-.5);
    float t=length(offset)*(.90+.35*h.x);
    float activeRow=smoothstep(.0,.045,.59*ray.y-abs(ray.x))*(1.-smoothstep(3.,4.,abs(j)))*smoothstep(.085,.23,ray.y)*(1.-smoothstep(.83,.9,ray.y));
    float big=1.-.28*mod(j,2.);
    float bump=activeRow*big*(bell(t*4.)+.3*bell(t*2.3));
    return vec3(bump,activeRow*bell(t*2.65),activeRow*bell((t-.31)*13.));
}

// A separate field of low, tightly packed ossicles over the disk.
vec3 disk(vec2 q){
    vec3 s=seed(q*28.+.24*simplexNoise(q*16.));
    float mask=(1.-smoothstep(.125,.265,length(q)));
    float t=length(s.xy);
    return mask*vec3(bell(4.*t)*(.4+.65*s.z),bell(4.6*t)*s.z,bell(14.*(t-.29)));
}
float sieve(vec2 q){
    vec2 u=(q-vec2(-.092,.109))*vec2(1.,1.16);
    return 1.-smoothstep(.012,.025,length(u)+.003*simplexNoise(89.*q));
}
float hide(vec2 q){
    return mantle(q)+.012*plates(q).x+.011*disk(q).x+.009*sieve(q)+.0013*simplexNoise(q*63.);
}
vec3 creature(vec2 p,vec2 q,float d){
    float e=.002;
    vec2 x=vec2(e,0.);
    vec2 slope=vec2(hide(q+x)-hide(q-x),hide(q+x.yx)-hide(q-x.yx))/(2.*e);
    mat2 J=mat2(localPoint(p+x)-localPoint(p-x),localPoint(p+x.yx)-localPoint(p-x.yx))/(2.*e);
    vec3 n=normalize(vec3(-transpose(J)*slope,1.));
    vec3 plaque=plates(q)+disk(q);
    vec3 pores=seed(q*72.+.36*simplexNoise(19.*q));
    float cell=length(pores.xy);
    float tip=bell(cell*4.2);
    float mottling=.5+.32*simplexNoise(8.*q)+.21*simplexNoise(22.*q)+.12*simplexNoise(52.*q);
    vec3 pigment=mix(vec3(.23,.003,.006),vec3(1.,.164,.012),sat1(mottling));
    pigment*=.64+.36*bell(cell*2.)+.21*pores.z;
    pigment*=1.-.52*plaque.z;
    pigment=mix(pigment,vec3(1.,.63,.26),sat1(plaque.y*.83));
    pigment=mix(pigment,vec3(1.,.87,.57),sat1(smoothstep(.59,1.12,plaque.x)+.19*tip));
    pigment=mix(pigment,vec3(1.,.68,.31)*(.73+.26*simplexNoise(q*125.)),sieve(q));
    vec3 color=shade(pigment,n,.102);
    color+=vec3(.13,.021,.003)*bell((d+.019)*37.);
    return color*(.38+.62*smoothstep(.0,.028,-d));
}
// Scattered basalt, quartz and greenstone set in coarse sand.
vec3 beach(vec2 p){
    vec3 sand=seed(p*107.);
    float grit=bell(length(sand.xy)*2.);
    vec3 c=vec3(.32,.24,.145)*(.3+grit)*(.4+sand.z);
    c*=.7+.35*simplexNoise(5.*p)+.15*simplexNoise(23.*p);
    for(int layer=0;layer<3;layer++){
        float f=float(layer);
        vec2 a=turn(f*1.9)*p*(14.*exp2(-1.6*f))+17.*f;
        vec2 b=floor(a);
        for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
            vec2 id=b+vec2(i,j);
            vec2 h=hash22(id);
            vec2 s=hash22(id+91.);
            vec2 v=a-id-.5-.59*(h-.5);
            if(dot(v,v)>.64)continue;
            mat2 rot=turn(h.x*7.);
            vec2 scale=vec2(.23+.38*s.x,.15+.26*s.y);
            vec2 uv=rot*v/scale;
            float mineral=simplexNoise(uv*2.+id);
            float r=length(uv)+.07*mineral;
            c*=1.-.83*(1.-smoothstep(.81,1.31,length(uv+rot*vec2(-.09,.1))));
            if(r>1.04)continue;
            float z=sqrt(max(.001,1.-r*r));
            float hue=fract(h.x*42.);
            vec3 stone=mix(vec3(.014,.028,.037),vec3(.107,.18,.165),hue);
            if(hue>.76)stone=mix(vec3(.261,.141,.076),vec3(.61,.55,.41),smoothstep(.84,1.,hue));
            float vein=bell((uv.y+.19*mineral+.6*uv.x+h.y-.5)*32.);
            stone=mix(stone,vec3(.48,.51,.44),vein*.64*step(.64,s.y));
            float gritRock=simplexNoise(p*93.);
            stone*=.88+.27*mineral+.17*gritRock+.08*simplexNoise(p*191.);
            vec3 n=normalize(vec3(turn(-f*1.9)*transpose(rot)*(uv*.19/scale)+.13*vec2(mineral,gritRock),z));
            c=mix(c,shade(stone,n,.09)*(.42+.58*z),1.-smoothstep(.95,1.04,r));
        }
    }
    return c;
}
float flux(vec2 p){
    vec2 x=turn(.53)*p*vec2(1.85,2.7);
    float a=simplexNoise(x+.44*orbit);
    float b=simplexNoise(x*1.61-.31*orbit+.36*a);
    float fold=abs(a+.41*b);
    return .77+.27*b+.32*a+.82*bell(fold*7.)+.56*bell(fold*19.);
}
vec3 samplePool(vec2 uv){
    vec2 p=(uv+vec2(.017,.022))*vec2(.785,.785/SQUASH);
    p+=.005*vec2(simplexNoise(3.*p+.42*orbit),simplexNoise(4.*p-.35*orbit));
    vec2 q=localPoint(p);
    float d=outline(q);
    vec3 col;
    if(d<0.)col=creature(p,q,d);
    else{
        vec2 toLight=vec2(-.123,.056);
        float occluder=outline(localPoint(p+toLight));
        float mid=outline(localPoint(p+.53*toLight));
        float shadow=.11+.89*smoothstep(-.05,.082,min(occluder,mid+.021));
        shadow*=.27+.73*smoothstep(.0,.065,d);
        col=beach(p)*shadow*vec3(.32,.64,.77);
    }
    col*=flux(p+.32*mantle(q));
    // Glancing patches of reflected sky under the rippled surface.
    float sky=simplexNoise(vec2(2.1,5.)*p+.32*orbit+.27*simplexNoise(p*5.-orbit*.25));
    col+=vec3(.052,.106,.153)*smoothstep(.29,.98,sky)*smoothstep(-.65,1.,uv.y);
    col+=vec3(.001,.009,.015)*(1.+uv.y);
    return col*(1.36*exp(-.45*dot(uv,uv)));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.28318530718*fract(iTime/3.);
    orbit=vec2(cos(phase),sin(phase));
    vec3 c=vec3(0.);
    for(int i=0;i<12;i++){
        float j=float(i)+.5;
        vec2 diskSample=turn(2.39996*j)*vec2(sqrt(j/12.),0.);
        vec2 frame=(2.*fragCoord-iResolution.xy)/iResolution.y;
        float coc=.59+2.25*pow(smoothstep(.44,1.24,length(frame*vec2(.68,1.))),3.);
        vec2 offset=diskSample*coc;
        vec2 uv=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        vec3 radiance=samplePool(uv);
        c+=(1./12.)*radiance/(1.+.45*radiance);
    }
    fragColor=vec4(linearToSrgb(c),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
