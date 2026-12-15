#version 300 es
// float simplexNoise(vec2 p) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-039-simplexNoise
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
// Cellular (Worley/Voronoi) noise. Returns vec4(F1, F2, nearestCell.xy). F1 = distance to nearest feature point, F2 = second nearest. nearestCell is integer-valued, so hash it for per-cell randomness. jitter in [0,1] (0 = regular grid). Searches 3x3 cells. F2 can be slightly off at jitter 1.
vec4 voronoi(vec2 p, float jitter) {
    vec2 ip = floor(p), fp = fract(p);
    float f1 = 8.0, f2 = 8.0;
    vec2 nearest = vec2(0.0);
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        float d = dot(r, r);
        if (d < f1) { f2 = f1; f1 = d; nearest = ip + g; }
        else if (d < f2) { f2 = d; }
    }
    return vec4(sqrt(f1), sqrt(f2), nearest);
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader ----
// The Skerries | vertical aerial, one incoming swell per loop
// @render time=1.2
const float SUN_SLOPE=0.38;
const float SPACING=0.615;
const vec2 SUN=vec2(-0.8,0.6);

float swell(vec2 p,int count,float falloff){
    float n=0.0,w=0.54;
    for(int i=0;i<7;i++){
        if(i>=count) break;
        n+=w*simplexNoise(p);
        p=mat2(1.6,1.25,-1.25,1.6)*p+3.4;
        w*=falloff;
    }
    return n;
}
float stack(vec2 p,vec2 center,vec2 scale){
    vec2 b=abs(p-center)/scale;
    return (1.0-max(max(b.x,b.y),0.71*(b.x+b.y)))*scale.y;
}
// A long fault and three shorter broken ridges. Height zero is still water.
float geology(vec2 p,out vec3 info){
    vec2 r=mat2(0.8,-0.6,0.6,0.8)*p;
    float h=stack(r,vec2(-0.18,0.205),vec2(0.226,0.121));
    h=max(h,stack(r,vec2(-0.02,0.021),vec2(0.127,0.046)));
    h=max(h,stack(r,vec2(0.112,-0.24),vec2(0.173,0.087)));
    h=max(h,stack(r,vec2(0.22,-0.42),vec2(0.08,0.032)));
    float erosion=swell(p*6.4,5,0.52);
    vec2 u=r*vec2(7.5,16.0)+0.28*erosion;
    vec4 block=voronoi(u,0.85);
    float crack=block.y-block.x;
    float grain=hash12(block.zw);
    float lip=smoothstep(0.0,0.115,crack);
    info=vec3(grain,lip,erosion);
    return 0.56*h+0.054*erosion+0.028*(grain-0.52)*lip
         -0.014*(1.0-lip)-0.012*block.x+0.003*simplexNoise(r*vec2(39,126));
}
float relief(vec2 p){
    vec3 unused;
    return geology(p,unused);
}
float visibility(vec2 p,float z){
    float shade=1.0;
    float t=0.004;
    for(int i=0;i<11;i++){
        float clearance=z+t*SUN_SLOPE-relief(p+t*SUN);
        shade=min(shade,smoothstep(-0.16,0.16,clearance/t));
        t*=1.5;
    }
    return shade;
}
vec3 basalt(vec2 p,vec3 data,float z,float sun,float px){
    vec2 e=vec2(px,0);
    vec2 grad=vec2(relief(p+e)-relief(p-e),relief(p+e.yx)-relief(p-e.yx))/(2.0*px);
    vec3 N=normalize(vec3(-grad,1.0));
    vec3 L=normalize(vec3(SUN,SUN_SLOPE));
    float lambert=max(0.0,dot(N,L));
    float wet=1.0-smoothstep(0.0,0.033,z);
    vec2 r=mat2(0.8,-0.6,0.6,0.8)*p;
    float bands=swell(r*vec2(24,155)+data.z*2.0,2,0.45);
    float rust=smoothstep(0.20,0.57,bands+0.45*data.x+0.5*data.z);
    vec3 stone=mix(vec3(0.095,0.101,0.106),vec3(0.32,0.154,0.065),rust);
    stone*= (0.62+0.73*data.x+0.41*bands)*(0.41+0.59*data.y)*(1.0-0.68*wet);
    float spec=pow(max(0.0,dot(N,normalize(L+vec3(0,0,1)))),mix(13.0,55.0,wet));
    return stone*(vec3(0.23,0.33,0.46)*N.z+vec3(2.3,1.78,1.14)*lambert*sun)
          +sun*spec*(0.075+0.57*wet);
}
vec3 exposureSample(vec2 fragCoord){
    vec2 p=(fragCoord-0.5*iResolution.xy)/iResolution.y*0.87;
    float px=1.0/iResolution.y*0.87;
    float a=TAU*fract(iTime/3.0);
    vec2 orbit=vec2(cos(a),sin(a));
    vec3 data;
    float z=geology(p,data);
    // Bend the swell on the broad shelf, ignoring individual fissures.
    float shoal=exp(-3.4*length((p+vec2(0.24,-0.07))*vec2(0.85,1.4)))
              +0.8*exp(-4.8*length(p-vec2(0.24,-0.15)));
    vec2 dir=normalize(vec2(0.39,1.0));
    float offshore=dot(p,dir);
    vec2 q=p+0.009*orbit;
    float current=swell(q*4.5,5,0.48);
    float phase=TAU*(offshore+0.075*current-0.19*shoal)/SPACING+a;
    float tide=0.003+0.008*cos(phase)+0.002*current;
    float sun=visibility(p,max(z,tide));
    vec3 rock=basalt(p,data,z-tide,sun,max(px,0.0019));
    // Orbital water displacement and smaller cross-wind ripples
    vec2 flow=p-0.022*sin(phase)*dir+0.009*orbit.yx;
    vec2 eddy=vec2(swell(flow*9.0,4,0.52),swell(flow*9.0+31.0,4,0.52));
    vec2 uv=flow+0.020*eddy;
    float churn=swell(uv*18.0,4,0.57);
    float fines=0.68*swell(uv*60.0,3,0.53)
              +0.45*simplexNoise(143.0*(p-0.006*sin(phase)*dir)+0.16*orbit);
    float depth=max(0.0,tide-z);
    float bank=clamp(0.47-offshore+0.24*current+0.16*eddy.y,0.0,1.0);
    vec3 sea=mix(vec3(0.002,0.025,0.052),vec3(0.013,0.315,0.265),bank*bank);
    sea*=1.0+0.25*churn+0.26*eddy.x;
    sea=mix(sea,rock*vec3(0.38,0.9,0.84),exp(-depth*48.0));
    float breaker=phase+0.57*eddy.x+0.30*churn;
    float crest=exp(-11.0*(1.0-cos(breaker)));
    float wake=exp(-2.4*(1.0-cos(breaker-0.87)));
    float impact=exp(-depth*43.0)*(0.62+0.38*cos(phase-0.9));
    float energy=(0.83*crest+0.36*wake)*smoothstep(-0.9,0.16,0.21-offshore+current*0.63)+impact;
    sea+=vec3(0.01,0.19,0.16)*(0.43*wake+crest+impact);
    // Lacy streaks open into holes as the water drains.
    float lace=exp(-9.0*abs(churn+0.29*eddy.y));
    float foam=smoothstep(0.32,0.84,energy+0.46*churn+0.41*fines+0.24*lace);
    foam*=smoothstep(0.0,0.21,energy);
    vec3 froth=mix(vec3(0.21,0.44,0.53),vec3(1.85,1.86,1.76),
        smoothstep(0.25,1.43,energy+0.66*churn-0.58*fines));
    // Sheltered face below the curling lip, aerated spray above it.
    float trough=exp(-17.0*(1.0-cos(breaker+0.47)));
    sea*=1.0-0.45*trough*smoothstep(0.09,0.45,energy);
    froth*=1.0+0.27*fines+0.17*sin(breaker+0.65);
    sea=mix(sea,froth,foam);
    sea*=mix(vec3(0.19,0.33,0.44),vec3(1),sun);
    // Analytic ripple normals keep highlights independent of fragment quads.
    vec2 wind=vec2(p.x,p.y*1.75)+0.008*orbit;
    vec2 slope=0.038*simplexNoiseD(15.0*wind).yz
             +0.024*simplexNoiseD(33.0*wind-0.29*orbit.yx).yz
             +0.016*simplexNoiseD(68.0*wind+0.21*orbit).yz;
    slope.y*=1.32;
    slope+=0.085*sin(phase)*dir+0.12*eddy;
    vec2 glint=slope-0.78*(p-vec2(-0.47,0.38));
    float g2=dot(glint,glint);
    float width=0.007+px*4.0;
    sea+=sun*(1.0-foam)*vec3(1.0,0.82,0.58)*(0.006/width*exp(-g2/width)+0.041*exp(-14.0*g2));
    vec3 col=mix(sea,rock,smoothstep(-px,px,z-tide));
    col*=1.0-0.55*dot(p,p);
    return col*(1.0+0.19*col)/(1.0+col);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 col=vec3(0);
    vec2 offset=vec2(0.125,0.375);
    for(int i=0;i<4;i++){
        col+=0.25*exposureSample(fragCoord+offset);
        offset=vec2(-offset.y,offset.x);
    }
    fragColor=vec4(linearToSrgb(col),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
