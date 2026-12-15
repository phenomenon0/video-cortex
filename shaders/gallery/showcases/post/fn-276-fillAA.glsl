#version 300 es
// float fillAA(float d) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/post/fn-276-fillAA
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
// Three of a kind • lithographed reel strips
// @render time=2.55
#define DEBUG_MODE 0 // 5 printed mask

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
// Squared length.
float dot2(vec2 v) { return dot(v, v); }
float dot2(vec3 v) { return dot(v, v); }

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

// ---- shader-skills library: sdf3d ----
// Axis-aligned box with half-extents b.
float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}
// Unsigned distance to a 3D quadratic Bezier curve A-B-C; subtract a radius for a tube. Solves the closest-point cubic analytically. Falls back to a segment when the curve is straight.
float sdQuadraticBezier(vec3 pos, vec3 A, vec3 B, vec3 C) {
    vec3 a = B - A;
    vec3 b = A - 2.0 * B + C;
    vec3 c = a * 2.0;
    vec3 d = A - pos;
    float bb = dot(b, b);
    if (bb < 1e-10) {
        vec3 pa = pos - A, ca = C - A;
        return length(pa - ca * clamp(dot(pa, ca) / dot(ca, ca), 0.0, 1.0));
    }
    float kk = 1.0 / bb;
    float kx = kk * dot(a, b);
    float ky = kk * (2.0 * dot(a, a) + dot(d, b)) / 3.0;
    float kz = kk * dot(d, a);
    float pp = ky - kx * kx;
    float q = kx * (2.0 * kx * kx - 3.0 * ky) + kz;
    float h = q * q + 4.0 * pp * pp * pp;
    float res;
    if (h >= 0.0) {
        h = sqrt(h);
        vec2 x = (vec2(h, -h) - q) / 2.0;
        vec2 uv = sign(x) * pow(abs(x), vec2(1.0 / 3.0));
        float t = clamp(uv.x + uv.y - kx, 0.0, 1.0);
        res = dot2(d + (c + b * t) * t);
    } else {
        float z = sqrt(-pp);
        float v = acos(clamp(q / (pp * z * 2.0), -1.0, 1.0)) / 3.0;
        float m = cos(v);
        float n = sin(v) * 1.7320508;
        vec2 t = clamp(vec2(m + m, -n - m) * z - kx, 0.0, 1.0);
        res = min(dot2(d + (c + b * t.x) * t.x), dot2(d + (c + b * t.y) * t.y));
    }
    return sqrt(res);
}

// ---- shader-skills library: sdf2d ----
// Axis-aligned rectangle with half-extents b.
float sdBox(vec2 p, vec2 b) {
    vec2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}
// Unsigned distance to segment a-b. Subtract a width to get a stroke.
float sdSegment(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}
// Unsigned distance to a quadratic Bezier curve A-B-C. Solves the closest-point cubic analytically. Falls back to a segment when the curve degenerates to a line. Float error in the cubic solve is about 1e-4.
float sdQuadraticBezier(vec2 pos, vec2 A, vec2 B, vec2 C) {
    vec2 a = B - A;
    vec2 b = A - 2.0 * B + C;
    vec2 c = a * 2.0;
    vec2 d = A - pos;
    float bb = dot(b, b);
    if (bb < 1e-10) return sdSegment(pos, A, C);
    float kk = 1.0 / bb;
    float kx = kk * dot(a, b);
    float ky = kk * (2.0 * dot(a, a) + dot(d, b)) / 3.0;
    float kz = kk * dot(d, a);
    float pp = ky - kx * kx;
    float q = kx * (2.0 * kx * kx - 3.0 * ky) + kz;
    float h = q * q + 4.0 * pp * pp * pp;
    float res;
    if (h >= 0.0) {
        h = sqrt(h);
        vec2 x = (vec2(h, -h) - q) / 2.0;
        vec2 uv = sign(x) * pow(abs(x), vec2(1.0 / 3.0));
        float t = clamp(uv.x + uv.y - kx, 0.0, 1.0);
        res = dot2(d + (c + b * t) * t);
    } else {
        float z = sqrt(-pp);
        float v = acos(clamp(q / (pp * z * 2.0), -1.0, 1.0)) / 3.0;
        float m = cos(v);
        float n = sin(v) * 1.7320508;
        vec2 t = clamp(vec2(m + m, -n - m) * z - kx, 0.0, 1.0);
        res = min(dot2(d + (c + b * t.x) * t.x), dot2(d + (c + b * t.y) * t.y));
    }
    return sqrt(res);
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
// Antialiased fill of a 2D SDF: 1 inside, 0 outside, box-filtered across one pixel. Uses screen derivatives, so call it outside non-uniform branches and loops. For a fixed pixel size use fillAA(d, px).
float fillAA(float d) {
    float w = length(vec2(dFdx(d), dFdy(d)));
    return clamp(0.5 - d / max(w, 1e-6), 0.0, 1.0);
}
// Antialiased fill with an explicit pixel size px (e.g. 2.0 / iResolution.y for the standard uv). Safe in loops and branches.
float fillAA(float d, float px) { return clamp(0.5 - d / px, 0.0, 1.0); }
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const float PITCH = 0.86;
const float RADIUS = 1.24;
float bellCurve(float x){return exp(-x*x);}
float rimBox(vec2 p,vec2 b,float r){return sdBox(p,b-r)-r;}

// Spot inks on unwrapped reel stock. All coverage evaluated in uniform flow.
vec3 inkPrint(vec2 p,float id,out float coverage){
    vec3 black=vec3(.014,.006,.009),red=vec3(.85,.016,.022);
    vec3 gold=vec3(1.,.54,.025),green=vec3(.012,.29,.084);
    vec3 cream=vec3(.84,.65,.37);
    vec2 q=p;
    q.y-=.15*q.x;
    vec2 pair=vec2(abs(q.x)-.144,q.y+.121-.022*q.x);
    float cherries=length(pair)-.153;
    float stalk=min(sdQuadraticBezier(q,vec2(-.15,-.04),vec2(.02,.09),vec2(.027,.3)),
                    sdQuadraticBezier(q,vec2(.15,-.04),vec2(.135,.14),vec2(.027,.3)))-.015;
    vec2 l=q-vec2(-.107,.206);
    float leaf=max(length(l-vec2(.076,-.129)),length(l+vec2(.076,-.129)))-.217;
    float fruit=min(cherries,min(stalk,leaf));
    vec2 z=p;
    z.x-=.24*z.y;
    float seven=min(sdBox(z-vec2(0,.203),vec2(.216,.065)),sdSegment(z,vec2(.145,.18),vec2(-.061,-.245))-.068);
    vec2 citrus=mat2(.92,-.39,.39,.92)*p;
    float lemon=length(citrus*vec2(.87,1.18))-.24-.026*smoothstep(.218,.28,abs(citrus.x));
    // Keep the unused margin constant across symbol changes in a derivative quad.
    float d=min(.10,id<.5?fruit:(id<1.5?seven:lemon));
    coverage=fillAA(d-.024);
    vec3 paint=mix(red,green,fillAA(min(leaf,stalk)));
    paint=mix(paint,red,fillAA(cherries+.01));
    paint=mix(paint,vec3(.33,.003,.017),fillAA(max(cherries+.009,.134-length(pair-vec2(-.024,.04)))));
    float glint=sdSegment(vec2(q.x-.144*sign(q.x),pair.y),vec2(-.085,.047),vec2(-.051,.082))-.021;
    float front=length(q-vec2(.144,-.118))-.153;
    paint=mix(paint,black,fillAA(max(abs(front)-.009,q.x-.062)));
    paint=mix(paint,cream,fillAA(glint));
    paint=mix(paint,black,fillAA(sdSegment(q,vec2(-.14,.185),vec2(.022,.291))-.006));
    vec3 alt=mix(red,gold,fillAA(seven+.044));
    vec3 pulp=mix(gold,vec3(.83,.21,.013),fillAA(max(lemon+.014,.19-length((citrus-vec2(-.018,.055))*vec2(.81,1.12)))));
    pulp=mix(pulp,cream,fillAA(sdSegment(citrus,vec2(-.145,.077),vec2(-.062,.12))-.019));
    alt=mix(alt,pulp,id>1.5?1.:0.);
    vec3 c=mix(cream,black,coverage);
    c=mix(c,id<.5?paint:alt,fillAA(d));
    return c;
}

// Analytic outward normal avoids differentiating across reel IDs.
vec2 outward(vec2 p,vec2 b,float r){
    vec2 a=abs(p)-b+r;
    vec2 n=a.x>a.y?vec2(1,0):vec2(0,1);
    return sign(p)*mix(n,normalize(max(a,0.)+1e-7),step(.00001,max(a.x,a.y)));
}
float patina(vec2 p){
    return .52*valueNoise(p*6.)+.31*valueNoise(p*27.)+.17*valueNoise(p*145.);
}
// Rounded brass rolls reflect a broad window, dark flags and a tungsten strip.
vec3 metalSample(vec2 p,vec2 n,float slope,float wear){
    vec2 tang=vec2(-n.y,n.x);
    float grind=valueNoise(vec2(dot(p,tang)*9.,dot(p,n)*230.))-.5;
    vec2 v=n*(slope+.023*grind)+.009*(valueNoiseD(p*88.).yz);
    vec3 N=normalize(vec3(v,sqrt(max(.001,1.-dot(v,v)))));
    vec3 R=reflect(normalize(vec3(.135*p.x-.14,.09*p.y,-1.)),N);
    float h=R.y-.28*R.x+.07*sin(5.*p.x);
    float sky=smoothstep(.06,.24,h)*(1.-smoothstep(.58,.9,h));
    float key=bellCurve((R.x+.54+.17*p.x)*4.)+bellCurve((R.x-.79)*7.);
    vec3 env=vec3(.032,.021,.022)+vec3(.43,.61,.86)*(.2+key)*sky;
    env+=vec3(1.,.76,.46)*(.12+.88*key)*(4.*bellCurve((h+.55)*6.)+.52*bellCurve((h+.19)*8.));
    env+=vec3(1.,.97,.87)*(key*1.5+ .09)*bellCurve((h-.29)*7.);
    env+=vec3(.58,.8,1.)*bellCurve((R.x+.83)*6.)*(.4+.3*sin(7.*p.y));
    return env*vec3(1.,.68,.31)*(.5+wear+.32*grind)*2.2;
}
// Integrate the narrow specular bands over the pixel footprint.
vec3 brass(vec2 p,vec2 n,float slope,float wear){
    float span=min(.45,length(vec2(dFdx(slope),dFdy(slope))));
    vec3 color=vec3(0.);
    for(int i=0;i<5;i++){
        float k=(float(i)-2.)*.2;
        color+=metalSample(p,n,slope+k*span,wear);
    }
    return color*.2;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    float t=mod(iTime,3.), phase=2.0943951*t;
    vec2 p=mat2(.994,-.113,.113,.994)*uv*1.056;
    p/=1.-.071*p.x+.026*p.y;
    p.x-=.144;
    float lane=clamp(floor(p.x/PITCH+.5),-1.,1.);
    vec2 q=p-vec2(lane*PITCH,0.);
    float u=clamp((t-.18-.107*lane)/(1.58+.34*lane),0.,1.);
    float spring=sin(55.*(u-.83))*bellCurve((u-.88)*16.)*smoothstep(0.,.065,1.-u);
    float y=asin(clamp(q.y/RADIUS,-.95,.95))*RADIUS;
    float roll=y+6.*u*u*(3.-2.*u)+.042*spring;
    vec2 paper=vec2(q.x,fract(roll+.5)-.5);
    vec2 stock=vec2(q.x+3.*lane,mod(roll,6.));
    float fiber=valueNoise(stock*vec2(147,104));
    float fox=patina(stock);
    float seam=smoothstep(5.7,6.,stock.y);
    stock.y-=6.;
    fiber=mix(fiber,valueNoise(stock*vec2(147,104)),seam);
    fox=mix(fox,patina(stock),seam);
    float mask;
    vec3 c=inkPrint(paper*(1.016+.013*lane)+.0019*(fiber-.5),mod(floor(roll+.5),3.),mask);
    c*=.69+.35*fox+.23*fiber;
    c=mix(c,vec3(.52,.33,.16),.62*smoothstep(.79,.92,.56*fiber+.44*fox));
    // Window, recessed return and shadow falling onto the curved strip
    vec2 aperture=vec2(.36,.573);
    float win=rimBox(q,aperture,.068);
    vec2 wn=outward(q,aperture,.068);
    float depth=.048+.42*q.y*q.y;
    float occ=rimBox(q+depth*vec2(-.43,.62),aperture,.068);
    float light=.042+1.62*bellCurve((q.y-.085)*3.25);
    float shadow=1.-.87*smoothstep(-1.36*depth,.29*depth,occ);
    c*=light*shadow*(.16+.84*smoothstep(.005,.088,-win));
    c+=vec3(.16,.19,.21)*bellCurve((q.y-.22)*18.)*shadow;
    float wear=patina(p);
    float winBack=rimBox(q+vec2(.017,.029),aperture,.068);
    vec3 wall=vec3(.069,.04,.021)*(.48+wear)*(.19+.78*max(-wn.y,0.));
    c=mix(c,wall,fillAA(-winBack));
    // Reflections in cover glass
    float gl=p.y-.42*p.x+.062*sin(phase);
    c+=vec3(.039,.067,.099)*(.17+bellCurve((gl-.56)*5.)+.41*bellCurve((gl-.31)*32.));
    c*=.47+.53*smoothstep(0.,.036,-win);

    vec2 size=vec2(1.353,.685);
    float frame=rimBox(p,size,.128);
    vec2 fn=outward(p,size,.128);
    vec3 panel=vec3(.003,.036,.033)*(.27+wear)*(.63+.64*bellCurve((p.x+.75)*1.53));
    panel+=vec3(.035,.065,.089)*bellCurve((gl-.89)*4.)*(.3+wear);
    float flutes=cos(178.*p.y);
    panel*=1.+.18*flutes;
    panel*=.16+.84*smoothstep(.054,.215,rimBox(p+vec2(-.034,.051),size,.128));
    vec3 plate=vec3(.012,.02,.021)*(.32+wear)*(.8+.42*p.y);
    plate+=vec3(.036,.04,.04)*bellCurve((gl-.44)*4.)*wear;
    plate*=.2+.8*smoothstep(.024,.082,win);
    panel=mix(panel,plate,fillAA(frame));
    panel=mix(panel,brass(p,fn,frame/.052,wear),fillAA(abs(frame)-.052));
    panel=mix(panel,brass(p,fn,(frame+.065)/.006,wear),fillAA(abs(frame+.065)-.006));
    panel=mix(panel,brass(p,wn,(win-.016)/.024,wear),fillAA(abs(win-.016)-.024));
    c=mix(c,panel,fillAA(-win+.007));
    // Inset jewelled payline lamps with ribbed glass
    vec2 lamp=vec2(abs(p.x)-1.561,p.y);
    float r=length(lamp);
    vec2 ln=lamp/max(.00001,r);
    float on=smoothstep(2.21,2.31,t)*(1.-smoothstep(2.85,3.,t));
    c*=.24+.76*smoothstep(.122,.191,length(lamp+vec2(-.013,.029)));
    c=mix(c,brass(p,ln,(r-.111)/.022,wear),fillAA(r-.133));
    vec3 gem=vec3(.22,.003,.001)*(.45+.4*cos(293.*r));
    gem+=vec3(3.,.38,.014)*on*(.26+.17*cos(295.*r)+1.5*bellCurve(r*19.));
    gem+=vec3(1.,.78,.51)*bellCurve(length(lamp+vec2(.036,-.047))*58.)*2.;
    c=mix(c,gem,fillAA(r-.088));
    c+=on*vec3(.23,.034,.001)*bellCurve(r*5.);
    c*=1.-.126*dot(uv,uv);
#if DEBUG_MODE == 5
    c=vec3(mask);
#endif
    fragColor=vec4(linearToSrgb(tonemapAgX(c*1.55))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
