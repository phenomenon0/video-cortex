#version 300 es
// float strokeAA(float d, float hw, float px) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/post/fn-278-strokeAA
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

// ---- shader-skills library: post ----
// Antialiased fill of a 2D SDF: 1 inside, 0 outside, box-filtered across one pixel. Uses screen derivatives, so call it outside non-uniform branches and loops. For a fixed pixel size use fillAA(d, px).
float fillAA(float d) {
    float w = length(vec2(dFdx(d), dFdy(d)));
    return clamp(0.5 - d / max(w, 1e-6), 0.0, 1.0);
}
// Antialiased fill with an explicit pixel size px (e.g. 2.0 / iResolution.y for the standard uv). Safe in loops and branches.
float fillAA(float d, float px) { return clamp(0.5 - d / px, 0.0, 1.0); }
// Antialiased stroke of half-width hw around the zero line of a 2D SDF.
float strokeAA(float d, float hw, float px) { return fillAA(abs(d) - hw, px); }
// Subpixel offset in [-0.5, 0.5)^2 for sample i of a supersampling loop (R2 low-discrepancy sequence). Better coverage than a regular grid for any sample count.
vec2 aaOffset(int i) {
    return fract(0.5 + float(i) * vec2(0.7548776662, 0.5698402910)) - 0.5;
}
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Train | grazing light through a peacock's upper tail coverts
// @render time=1.2
const float pitch = .019;
const float breeze = .058;
const float tilt = .345;
float bell(float x){return exp(-x*x);}
float ramp(float x,float width){return smoothstep(-width,width,x);}

// Out-of-focus train, with the same directional growth behind the focal vane.
vec3 underwing(vec2 v,float t){
    vec2 p=mat2(.87,.49,-.49,.87)*v;
    float u=p.y+.09*p.x*p.x+.33*sin(2.1*p.x+.3)+.025*sin(t+p.x);
    float fuzz=valueNoise(vec2(p.x*2.,u*42.));
    float pool=bell((u-.42)*2.)*bell((p.x+1.2)*1.3);
    float farEye=length((v-vec2(1.82,-1.3))*vec2(.82,1.));
    vec3 haze=vec3(.004,.044,.084)*bell((farEye-.62)*4.)+vec3(.088,.054,.009)*bell((farEye-.96)*6.);
    return (.36*haze+mix(vec3(.0015,.006,.009),vec3(.013,.051,.036),pool))
         *(.25+fuzz*fuzz+valueNoise(vec2(p.x,u*13.)));
}

// A continuum of roots along the rachis fans out and turns back at the tip.
float flow(vec2 p,float t){
    float x=p.x-.19;
    float u=p.y*(1.+.18*x*x)+.49*(sqrt(x*x+.054)-x);
    float loose=smoothstep(.38,.99,u);
    u+=loose*(.038*sin(5.*x+5.*u+.45*sin(t-x))+.022*sin(10.*u+2.*x));
    u+=.011*sin(u*22.+p.x*4.)+.005*sin(45.*u-3.*x);
    return u;
}

// Local structural color varies with barbule angle, especially in the blue mantle.
vec3 ocellus(vec2 p,float angle,float scatter){
    float y=p.y;
    float x=p.x+.15*y*y;
    float r=length(vec2(x*.81,y))+.009*sin(12.*y-4.*x)+scatter;
    float heart=length(vec2((x-.032)*.80,p.y*1.08))+.137*bell(y/.109)*ramp(-x-.12,.13);
    float a=clamp(angle+.5,0.,1.);
    vec3 blue=mix(vec3(.018,.038,.62),vec3(.0,.58,.92),a);
    vec3 dye=mix(vec3(.003,.004,.025),blue,ramp(heart-.263+scatter,.018));
    dye=mix(dye,vec3(.001,.68,.59),ramp(r-.377,.05));
    dye=mix(dye,vec3(.048,.032,.012),ramp(r-.425,.011));
    dye=mix(dye,mix(vec3(.43,.094,.016),vec3(.87,.49,.061),a),ramp(r-.443,.014));
    dye=mix(dye,vec3(.88,.61,.145),ramp(r-.547,.051));
    dye=mix(dye,vec3(.048,.29,.125),ramp(r-.584,.015));
    dye=mix(dye,vec3(.002,.38,.24),ramp(r-.641,.042));
    dye=mix(dye,mix(vec3(.028,.138,.052),vec3(.29,.31,.067),a),ramp(r-.754,.103));
    return dye;
}

vec3 plume(vec2 uv,float px,float t){
    uv*=1.21; px*=1.21;
    vec2 p=mat2(cos(tilt),-sin(tilt),sin(tilt),cos(tilt))*uv-vec2(.23,-.112);
    float wind=t-1.52*p.x;
    p.y-=breeze*(.81+.21*p.x)*sin(wind)+.048*p.x*p.x;
    float s=sign(p.y);
    float merge=smoothstep(-.42,.38,p.x);
    float y=mix(abs(p.y),sqrt(p.y*p.y+.00036),merge);
    vec2 q=vec2(p.x,y*(1.+.045*sin(wind+.6)+.022*s));
    q.x+=.065*q.y*q.y*sin(wind+.9)+.035*s*y;
    float u=flow(q,t);
    // Normalize the implicit contour by its local gradient for screen-space coverage.
    vec2 grad=vec2(flow(q+vec2(.001,0.),t)-u,flow(q+vec2(0.,.001),t)-u)*1000.;
    float g=max(.80,length(grad));
    float loose=smoothstep(.60,.96,length(q*vec2(.74,1.)));
    float axis=q.x+.68*q.y;
    float phase=.49*sin(wind+.42)+.94*p.x+.76*p.y+.34*cos(5.*p.y+1.3*p.x);
    vec3 bg=underwing(uv,t);
    vec3 col=bg*(.36+.64*smoothstep(.76,1.,q.y));
    float index=floor(u/pitch+.5);
    for(int j=-1;j<=1;j++){
        float k=index+float(j);
        vec2 id=vec2(k,8.*s);
        vec2 seed=hash22(id),h=hash22(id+17.);
        float wav=sin(axis*(6.+4.*seed.y)+31.*h.x+.46*sin(wind));
        float delta=(seed.x-.5)*.24+(.068+.27*loose)*wav;
        float d=(u-pitch*(k+delta))/g;
        float gap=pitch/g;
        float limit=.804+seed.y*.214+.036*sin(2.2*k)+.14*smoothstep(.81,1.5,k*pitch);
        float tip=length(vec2(max(q.x,0.)*.68,q.y));
        float taper=1.-smoothstep(limit-.21,limit,tip);
        float hw=gap*(.43-.21*loose)*(.86+.28*h.y)*taper;
        float mask=strokeAA(d,hw,px)*min(1.,2.*hw/px);
        float fine=axis*95.+h.y*8.;
        float glint=valueNoise(vec2(fine,k));
        float vane=valueNoise(vec2(axis*9.,k+7.*s));
        float angle=phase+.26*(seed.x-.5)+.25*(vane-.5)+.08*wav;
        vec3 dye=ocellus(vec2(q.x,p.y*(1.+.045*sin(wind+.6))),angle,.019*(h.x-.5)+.012*(vane-.5));
        float flash=bell((angle-.22)*2.55);
        float shaft=strokeAA(d,.14*gap,px);
        float flank=strokeAA(d-.21*gap,.088*gap,px);
        float tooth=.5+.5*sin(6.2831853*(axis*69.+abs(d)*56.+h.x));
        float ribs=mix(.5,tooth,1.-smoothstep(.003,.007,px));
        float light=(.15+1.76*flash+.48*bell((angle+.85)*3.))*(.43+1.09*vane);
        vec3 barb=dye*light*(.33+1.22*glint)*(.59+.77*ribs)*(.83-.47*shaft+.73*flank);
        barb+=vec3(.58,.84,1.)*.085*bell((angle-.12)*8.)*flank*glint*glint;
        col=mix(col,barb,mask);
    }
    float width=.024*smoothstep(.18,1.72,-p.x);
    float quill=smoothstep(.19,.49,-p.x);
    col*=1.-.84*quill*bell((p.y+.85*width)/(1.65*width+.003));
    float b=clamp(p.y/(width+.0001),-2.,2.);
    vec3 keratin=vec3(.56,.32,.104)*(.09+.68*bell((b-.32)*1.67)+.45*bell((b-.51)*7.));
    keratin*=.78+.34*valueNoise(vec2(14.*p.x,7.*b));
    col=mix(col,keratin,strokeAA(p.y,width,px)*quill);
    return col;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float px=2./iResolution.y;
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 uv=(2.*(fragCoord+aaOffset(i))-iResolution.xy)/iResolution.y;
        vec3 l=plume(uv,.65*px,6.2831853*fract(iTime/3.));
        l*=1.52*exp(-.32*dot(uv,uv));
        c+=l/(1.+l)*.25;
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
