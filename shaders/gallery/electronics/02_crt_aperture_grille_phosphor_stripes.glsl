#version 300 es
// Hash adapted from David Hoskins, SDF primitives and smooth minimum after Inigo Quilez.
// ACES fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-electronics-lib-02-crt-aperture-grille-phosphor-stripes
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// Trinitron CRT Aperture Grille & Phosphor Stripes Study
// 3D thick curved leaded-glass CRT bezel module grounded on dark studio bench
// ============================================================================

const float PI = 3.14159265359;
const float SCREEN_YC = 0.99;
const float SCREEN_HW = 0.85;
const float SCREEN_HH = 0.62;
const float GLASS_THICK = 0.088;

// Material IDs
const float MAT_BEZEL      = 1.0;
const float MAT_BEZEL_TRIM = 2.0;
const float MAT_GLASS      = 3.0;
const float MAT_METAL      = 4.0;
const float MAT_RUBBER     = 5.0;
const float MAT_LED        = 6.0;
const float MAT_KNOB       = 7.0;

// ----------------------------------------------------------------------------
// Hash & Procedural Noise
// ----------------------------------------------------------------------------
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float valueNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 3; i++) {
        v += a * valueNoise(p);
        p = m * p * 2.03 + 17.1;
        a *= 0.5;
    }
    return v;
}

// ----------------------------------------------------------------------------
// SDF Primitives & Operators
// ----------------------------------------------------------------------------
float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float sdRoundRect2D(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float sdCylinderZ(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xy), p.z)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float sdCylinderY(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

vec2 opU(vec2 a, vec2 b) {
    return (a.x < b.x) ? a : b;
}

// Cylindrical Trinitron faceplate front Z profile (strong horizontal curve, subtle vertical curve)
float crtFrontZ(vec2 xy) {
    float dy = xy.y - SCREEN_YC;
    return 0.448 - 0.148 * xy.x * xy.x - 0.018 * dy * dy;
}

// ----------------------------------------------------------------------------
// Hero SDF (CRT Bezel Module grounded on y = 0)
// ----------------------------------------------------------------------------
vec2 mapHero(vec3 p) {
    // 1. Four low-profile rubber feet resting on y = 0
    vec3 pf = p;
    pf.x = abs(pf.x) - 0.84;
    pf.z = abs(p.z + .36) - .66;
    float height = mix(.08,.06,smoothstep(-.56,-.16,p.z));
    vec2 res = vec2(sdCylinderY(vec3(pf.x,p.y-height*.5,pf.z),.108,height*.5-.007)-.007,MAT_RUBBER);

    // Cast front frame and pressed steel sleeve with inset joint.
    float front = sdRoundBox(p-vec3(0,.92,.258), vec3(1.067,.827,.189),.033);
    float sleeve = sdRoundBox(p-vec3(0,.92,-.675),vec3(1.025,.81,.667),.03);
    vec3 slot=vec3(abs(p.x)-1.056,p.y-1.32,p.z+.72);
    slot.z-=.056*clamp(round(slot.z/.056),-9.,9.);
    slot.y-=.264*clamp(round(slot.y/.264),-1.,0.);
    sleeve=max(sleeve,-sdRoundBox(slot,vec3(.04,.099,.004),.007));
    float joint=sdRoundBox(p-vec3(0,.92,.029),vec3(1.02,.80,.038),.012);
    float dBody=min(front,min(joint,sleeve));

    // Chamfered rectangular-rounded screen cavity cutout in front bezel
    vec2 qScr = p.xy - vec2(0.0, SCREEN_YC);
    // Taper the aperture opening inward as z goes back (45-deg chamfer lip)
    float zFront=crtFrontZ(p.xy);
    float bevelExpand=clamp((p.z-zFront)*.43,0.,.08);
    float aperture=sdRoundRect2D(qScr,vec2(.758,.528),.091);
    float cavity=max(aperture-bevelExpand,.18-p.z);
    dBody=smax(dBody,-cavity,.009);

    // Bottom recessed control strip trough (y: 0.155..0.285)
    float dCtrlRecess = sdRoundBox(p - vec3(0.0, 0.22, 0.485), vec3(0.88, 0.060, 0.028), 0.012);
    dBody = smax(dBody, -dCtrlRecess, 0.008);

    res = opU(res, vec2(dBody, MAT_BEZEL));

    // Continuous pressure seal, seated against the faceplate.
    float seal=max(abs(aperture+.006)-.015,abs(p.z-zFront-.008)-.008);
    res=opU(res,vec2(seal,MAT_BEZEL_TRIM));
    float glass=max(aperture,max(p.z-zFront,zFront-GLASS_THICK-p.z))*.96;
    res=opU(res,vec2(glass,MAT_GLASS));

    // 5. Bottom control strip hardware: power button, glowing status LED, 3 knurled micro-knobs
    // Power square button (left)
    float dPwrBtn = sdRoundBox(p - vec3(-0.75, 0.22, 0.468), vec3(0.038, 0.029, 0.023), 0.004);
    res = opU(res, vec2(dPwrBtn, MAT_BEZEL_TRIM));

    // Status LED jewel
    float dLed = sdCylinderZ(p - vec3(-0.64, 0.22, 0.465), 0.011, 0.018) - 0.003;
    res = opU(res, vec2(dLed, MAT_LED));

    // Input selectors and three recessed spindle controls.
    vec3 key=p-vec3(-.405,.215,.457);
    key.x-=.099*clamp(round(key.x/.099),0.,3.);
    res=opU(res,vec2(sdRoundBox(key,vec3(.034,.019,.014),.003),MAT_BEZEL_TRIM));
    vec3 pk=p-vec3(.44,.21,.476);
    pk.x-=.17*clamp(round(pk.x/.17),0.,2.);
    res=opU(res,vec2(sdCylinderZ(pk,.037,.032)-.003,MAT_KNOB));
    vec3 bolt=vec3(abs(p.x)-.993,abs(p.y-.92)-.715,p.z-.477);
    float screw=sdCylinderZ(bolt,.019,.005)-.003;
    vec2 crossSlot=abs(bolt.xy);
    screw=max(screw,-max(max(min(crossSlot.x,crossSlot.y)-.003,max(crossSlot.x,crossSlot.y)-.012),.481-p.z));
    res=opU(res,vec2(screw,MAT_METAL));
    return res;
}

vec2 mapScene(vec3 p) {
    vec2 hero = mapHero(p);
    float dBench = p.y;
    return (dBench < hero.x) ? vec2(dBench, 0.0) : hero;
}

// ----------------------------------------------------------------------------
// Unit-Weight Tetrahedral Normal (Zero-Bug Rule #1)
// ----------------------------------------------------------------------------
vec3 calcHeroNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.0008;
    return normalize(
        k.xyy * mapHero(p + k.xyy * e).x +
        k.yyx * mapHero(p + k.yyx * e).x +
        k.yxy * mapHero(p + k.yxy * e).x +
        k.xxx * mapHero(p + k.xxx * e).x
    );
}

// ----------------------------------------------------------------------------
// Clean Hero-Only Soft Shadow (Zero-Bug Rule #3: min(res, k*h/t), no ph)
// ----------------------------------------------------------------------------
float calcSoftShadow(vec3 ro, vec3 rd, float tMax, float k) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 48; i++) {
        float h = mapHero(ro + rd * t).x;
        if (h < 0.0005) return 0.0;
        res = min(res, k * h / t);
        t += max(h, 0.015);
        if (t > tMax) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.02 + 0.055 * float(i);
        float d = mapScene(p + h * n).x;
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.6 * occ, 0.12, 1.0);
}

// ----------------------------------------------------------------------------
// CRT Signal Generators: Retro SMPTE Bars & Lissajous Oscilloscope
// ----------------------------------------------------------------------------
vec3 evalSMPTE(vec2 uv) {
    // uv in [-1, 1] x [-1, 1]
    float x01 = clamp(uv.x * 0.5 + 0.5, 0.0, 0.9999);
    float y01 = clamp(uv.y * 0.5 + 0.5, 0.0, 0.9999);

    float x=x01*7.;
    float w=.015;
    vec3 top=vec3(.76);
    top.b-=.69*smoothstep(1.-w,1.+w,x);
    top+=vec3(-.69,0.,.69)*smoothstep(2.-w,2.+w,x);
    top.b-=.69*smoothstep(3.-w,3.+w,x);
    top+=vec3(.69,-.69,.69)*smoothstep(4.-w,4.+w,x);
    top.b-=.69*smoothstep(5.-w,5.+w,x);
    top+=vec3(-.69,0.,.69)*smoothstep(6.-w,6.+w,x);
    float j=round(x*.5-.25);
    vec3 mid=vec3(.06)+.70*vec3(mod(j,2.),step(1.5,j),1.)*
        (1.-smoothstep(.5-w,.5+w,abs(x-.5-j*2.)));
    vec3 low=mix(vec3(.04,.16,.34),vec3(.95),smoothstep(1.25-w,1.25+w,x));
    low=mix(low,vec3(.24,.05,.42),smoothstep(2.5-w,2.5+w,x));
    low=mix(low,vec3(.045),smoothstep(3.75-w,3.75+w,x));
    low+=.075*(1.-smoothstep(.15,.18,abs(x-5.83)))-.03*(1.-smoothstep(.15,.18,abs(x-5.17)));
    vec3 col=mix(low,mid,smoothstep(.247,.253,y01));
    col=mix(col,top,smoothstep(.327,.333,y01));
    col*=col;
    return col;
}

float sdSegment2D(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a;
    vec2 ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h);
}

vec3 evalOscilloscope(vec2 uv) {
    // Deep P31 phosphor bed
    vec3 col = vec3(0.012, 0.048, 0.042);

    // Subtle illuminated graticule grid (10x8 divisions)
    vec2 gridUV = uv * vec2(5.0, 4.0);
    vec2 gDist = abs(fract(gridUV + 0.5) - 0.5) / max(fwidth(gridUV), vec2(0.015));
    float gridLine = 1.0 - smoothstep(0.6, 1.8, min(gDist.x, gDist.y));
    // Center axis ticks
    vec2 axisDist = abs(uv) / max(fwidth(uv), vec2(0.004));
    float axisLine = 1.0 - smoothstep(0.7, 1.9, min(axisDist.x, axisDist.y));
    col += vec3(0.03, 0.16, 0.14) * (gridLine * 0.38 + axisLine * 0.45);

    // Lissajous parametric figure: x = 0.74 sin(3t + phi), y = 0.64 sin(2t + 0.6)
    float phi = 0.65 + .72*sin(2.*PI*uTime/3.);
    const int STEPS = 112;
    float minD = 1e5;
    float minD2 = 1e5;
    vec2 prev = vec2(0.74 * sin(phi), 0.64 * sin(0.6));
    vec2 prev2 = vec2(0.74 * sin(phi - 0.22), 0.64 * sin(0.6 - 0.15));

    for (int i = 1; i <= STEPS; i++) {
        float t = (float(i) / float(STEPS)) * 2.0 * PI;
        vec2 cur = vec2(0.74 * sin(3.0 * t + phi), 0.64 * sin(2.0 * t + 0.6));
        minD = min(minD, sdSegment2D(uv, prev, cur));
        prev = cur;

        // Subtle persistence ghost trace
        vec2 cur2 = vec2(0.74 * sin(3.0 * t + phi - 0.22), 0.64 * sin(2.0 * t + 0.45));
        minD2 = min(minD2, sdSegment2D(uv, prev2, cur2));
        prev2 = cur2;
    }

    // Core beam + phosphor green-cyan halo
    float core = exp(-minD * 58.0);
    float innerGlow = exp(-minD * 18.0);
    float outerHalo = exp(-minD * 6.5);
    float ghost = exp(-minD2 * 24.0) * 0.28;

    vec3 beamCol = vec3(0.10, 0.95, 0.72) * innerGlow * 0.95
                 + vec3(0.05, 0.55, 0.48) * outerHalo * 0.35
                 + vec3(0.75, 1.00, 0.95) * core * 1.15
                 + vec3(0.06, 0.68, 0.55) * ghost;

    return col + beamCol;
}

vec3 evalSignalRaw(vec2 uv) {
    float openT = smoothstep(0.0, 1.0, clamp(uOpen, 0.0, 1.0));
    if(openT<.001) return evalSMPTE(uv);
    return mix(evalSMPTE(uv),evalOscilloscope(uv),openT);
}

// Sum the first two harmonics of a blurred stripe. Fade each harmonic
// before its own Nyquist limit to keep the channel averages stable.
vec3 evalTrinitronPhosphor(vec2 uv) {
    float edge=sdRoundRect2D(uv,vec2(.91,.89),.094);
    float mask=1.-smoothstep(-.017,.005,edge);
    float x=uv.x*98., y=uv.y*84.;
    float dx=fwidth(x),dy=fwidth(y);
    vec3 a=2.*PI*(x+vec3(.333333,0.,-.333333));
    vec3 stripes=max(vec3(.018),1.+1.37*cos(a)*(1.-smoothstep(.055,.59,dx))
                       +.44*cos(2.*a)*(1.-smoothstep(.04,.22,dx)));
    vec3 signal=evalSignalRaw(uv);
    float power=dot(signal,vec3(.23,.67,.1));
    float scan=1.+(.55-.25*min(power,1.))*cos(2.*PI*y)*(1.-smoothstep(.17,.57,dy));
    float fw=max(.0004,fwidth(uv.y));
    float wire=1.-.48*(1.-smoothstep(.0,.0017+fw,abs(abs(uv.y)-.34)))*min(1.,.002/fw);
    // Slow-motion field refresh with a bright leading edge and decaying wake.
    float age=fract(uTime/3.+uv.y*.5+.47);
    float gate=smoothstep(0.,.018,age);
    float field=.31+gate*(1.23*exp(-2.65*age)+1.1*exp(-34.*age));
    field-=(1.23*exp(-2.65)+1.1*exp(-34.))*smoothstep(.87,1.,age);
    vec3 glow=signal;
    if(uOpen<.001) {
        for(int i=1;i<=5;i++){
            vec2 d=vec2(.004*float(i),0.);
            glow+=evalSMPTE(uv+d)+evalSMPTE(uv-d)+evalSMPTE(uv+d.yx)+evalSMPTE(uv-d.yx);
        }
        glow/=21.;
    }
    // Fine variation in the deposited powder, resolved only at close range.
    float powder=valueNoise(uv*vec2(1130.,854.))-.5;
    float resolved=1.-smoothstep(.095,.24,dx);
    signal*=1.+resolved*(.26*powder+.07*(hash12(vec2(floor(x*3.+.5),1.))-.5));
    vec3 bed=vec3(.006,.009,.011)*(1.+resolved*.31*powder);
    return bed+mask*field*(1.-.13*dot(uv,uv))*(signal*stripes*scan*wire*1.38+.115*glow);
}

// ----------------------------------------------------------------------------
// Studio Environment: Softboxes + Negative-Fill Flags (Zero-Bug Rule #4)
// ----------------------------------------------------------------------------
vec3 evalStudioEnv(vec3 rd, int lightMode) {
    // Base neutral dark studio dome
    float up = clamp(rd.y * 0.5 + 0.5, 0.0, 1.0);
    vec3 bg = mix(vec3(0.045, 0.048, 0.052), vec3(0.11, 0.115, 0.125), smoothstep(0.2, 0.95, up));

    // Overhead main studio softbox
    vec3 sbTopDir = normalize(vec3(-0.22, 0.88, 0.42));
    float sbTop = smoothstep(0.84, 0.94, dot(rd, sbTopDir));

    // Left vertical strip softbox (catches cylindrical glass curve cleanly)
    vec3 sbLeftDir = normalize(vec3(-0.82, 0.26, 0.51));
    float sbLeft = smoothstep(0.88, 0.96, dot(rd, sbLeftDir));

    // Right vertical strip softbox
    vec3 sbRightDir = normalize(vec3(0.84, 0.22, 0.49));
    float sbRight = smoothstep(0.90, 0.97, dot(rd, sbRightDir));

    // Negative-fill studio flags (carve crisp dark reflection bands on curved glass)
    vec3 flag1Dir = normalize(vec3(-0.46, 0.18, 0.87));
    float flag1 = smoothstep(0.86, 0.95, dot(rd, flag1Dir));
    vec3 flag2Dir = normalize(vec3(0.52, 0.12, 0.84));
    float flag2 = smoothstep(0.87, 0.95, dot(rd, flag2Dir));

    if (lightMode == 1) {
        // Pure neutral grayscale studio
        bg = vec3(mix(0.06, 0.15, smoothstep(0.15, 0.95, up)));
        bg += vec3(1.10) * sbTop + vec3(0.65) * sbLeft + vec3(0.50) * sbRight;
    } else if (lightMode == 2) {
        // Grazing: dramatic side strip softboxes, dim overhead
        bg *= 0.72;
        bg += vec3(0.45) * sbTop + vec3(1.65, 1.60, 1.52) * sbLeft + vec3(0.85, 0.92, 1.05) * sbRight;
    } else if (lightMode == 3) {
        // Backlit: bright rear cyclorama glow
        float backGlow = smoothstep(0.15, 0.95, -rd.z) * smoothstep(-0.1, 0.55, rd.y);
        bg += vec3(0.95, 0.97, 1.02) * backGlow * 1.45;
        bg += vec3(0.55) * sbTop + vec3(0.45) * sbLeft + vec3(0.45) * sbRight;
    } else {
        // Hero studio lighting
        bg += vec3(1.18, 1.15, 1.10) * sbTop
            + vec3(0.85, 0.90, 0.98) * sbLeft
            + vec3(0.58, 0.56, 0.54) * sbRight;
    }

    // Apply negative-fill flags
    bg *= (1.0 - 0.72 * max(flag1, flag2));
    return max(bg, vec3(0.02));
}

// ----------------------------------------------------------------------------
// Studio PBR Direct Lighting Helper
// ----------------------------------------------------------------------------
float D_GGX(float NoH, float rough) {
    float a = rough * rough;
    float a2 = a * a;
    float d = (NoH * NoH) * (a2 - 1.0) + 1.0;
    return a2 / max(PI * d * d, 1e-5);
}

float G_Schlick(float NoV, float NoL, float rough) {
    float r = rough + 1.0;
    float k = (r * r) * 0.125;
    float gv = NoV / (NoV * (1.0 - k) + k);
    float gl = NoL / (NoL * (1.0 - k) + k);
    return gv * gl;
}

vec3 shadeDirectLight(vec3 p, vec3 N, vec3 V, vec3 L, vec3 lightCol,
                      vec3 albedo, float rough, float metal, float shadow) {
    float NoL = max(dot(N, L), 0.0);
    if (NoL <= 0.0001) return vec3(0.0);

    vec3 H = normalize(V + L);
    float NoV = max(dot(N, V), 0.001);
    float NoH = max(dot(N, H), 0.0);
    float VoH = max(dot(V, H), 0.0);

    vec3 F0 = mix(vec3(0.04), albedo, metal);
    vec3 F = F0 + (1.0 - F0) * pow(1.0 - VoH, 5.0);
    float D = D_GGX(NoH, rough);
    float G = G_Schlick(NoV, NoL, rough);

    vec3 spec = (D * G * F) / max(4.0 * NoV * NoL, 0.001);
    vec3 kD = (1.0 - F) * (1.0 - metal);
    return (kD * albedo / PI + spec) * lightCol * NoL * shadow;
}

// ----------------------------------------------------------------------------
// ACES Filmic Tone Mapping
// ----------------------------------------------------------------------------
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// ----------------------------------------------------------------------------
// Main Render
// ----------------------------------------------------------------------------
// Finite emitter footprint on the satin bench and inside the lip.
vec3 diffuseBars(vec2 uv){
    vec3 acc=vec3(0.);
    float weight=0.;
    for(int i=0;i<7;i++){
        float x=(float(i)-3.)/3.5;
        float dx=uv.x-x;
        float w=exp(-10.*dx*dx);
        acc+=w*evalSMPTE(vec2(x,.5));
        weight+=w;
    }
    return acc/max(.001,weight)*smoothstep(-.88,-.1,uv.y);
}
vec3 render(vec2 coord) {
    vec2 uv = (coord - 0.5 * uResolution.xy) / uResolution.y;

    // Camera setup: uCamMode 0 = Hero 3/4, uCamMode 1 = ~2.5x Macro on curved phosphor glass & bezel corner
    vec3 ro, ta;
    float fl;
    if (uCamMode == 1) {
        ro = vec3(0.76, 1.18, 1.56);
        ta = vec3(.08, .79, .36);
        fl = 2.55;
    } else {
        ro = vec3(2.35, 2.06, 4.95);
        ta = vec3(0.0, 0.86, -.18);
        fl = 2.24;
    }

    vec3 fw = normalize(ta - ro);
    vec3 rt = normalize(cross(fw, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(rt, fw);
    vec3 rd = normalize(uv.x * rt + uv.y * up + fl * fw);

    // Raymarch scene
    float t = 0.0;
    float matId = -1.0;
    bool hit = false;
    const float TMAX = 18.0;

    for (int i = 0; i < 210; i++) {
        vec3 p = ro + rd * t;
        vec2 h = mapScene(p);
        if (h.x < 0.00025) {
            hit = true;
            matId = h.y;
            break;
        }
        t += h.x * 0.92;
        if (t > TMAX) break;
    }

    // Studio cyclorama background
    vec3 col = vec3(.014,.024,.040);
    if (uLightMode != 1) {
        float bgVig = 1.0 - 0.25 * dot(uv, uv);
        col *= bgVig;
    }

    if (hit) {
        vec3 p = ro + rd * t;
        float dHero = mapHero(p).x;
        // Zero-Bug Rule #2: exact bench classification
        bool isBench = (p.y <= dHero + 0.001);

        vec3 N = isBench ? vec3(0.0, 1.0, 0.0) : calcHeroNormal(p);
        vec3 V = -rd;
        float NoV = max(dot(N, V), 0.001);
        float ao = calcAO(p, N);

        // Configure studio light rig per uLightMode
        vec3 keyDir, fillDir, rimDir;
        vec3 keyCol, fillCol, rimCol;
        float emitScale = 1.0;

        if (uLightMode == 1) {
            // Pure neutral grayscale, emission muted
            keyDir  = normalize(vec3(-0.55, 0.78, 0.62));
            fillDir = normalize(vec3( 0.72, 0.42, 0.55));
            rimDir  = normalize(vec3( 0.20, 0.65, -0.74));
            keyCol  = vec3(1.85);
            fillCol = vec3(0.62);
            rimCol  = vec3(0.75);
            emitScale = 0.0;
        } else if (uLightMode == 2) {
            // Grazing raking light
            keyDir  = normalize(vec3(-0.92, 0.28, 0.26));
            fillDir = normalize(vec3( 0.75, 0.22, 0.62));
            rimDir  = normalize(vec3( 0.45, 0.75, -0.48));
            keyCol  = vec3(2.35, 2.26, 2.12);
            fillCol = vec3(0.35, 0.39, 0.46);
            rimCol  = vec3(1.15, 1.22, 1.35);
            emitScale = 0.55;
        } else if (uLightMode == 3) {
            // Backlit silhouette & rim
            keyDir  = normalize(vec3(-0.28, 0.62, -0.73));
            fillDir = normalize(vec3( 0.55, 0.38,  0.74));
            rimDir  = normalize(vec3( 0.68, 0.52, -0.52));
            keyCol  = vec3(2.30, 2.34, 2.42);
            fillCol = vec3(0.45, 0.47, 0.52);
            rimCol  = vec3(1.75, 1.72, 1.68);
            emitScale = 0.72;
        } else {
            // Hero balanced studio lighting
            keyDir  = normalize(vec3(-0.52, 0.76, 0.64));
            fillDir = normalize(vec3( 0.74, 0.40, 0.54));
            rimDir  = normalize(vec3( 0.26, 0.62, -0.74));
            keyCol  = vec3(1.88, 1.84, 1.78);
            fillCol = vec3(0.56, 0.61, 0.70);
            rimCol  = vec3(0.95, 1.00, 1.12);
            emitScale = 1.0;
        }

        // Shadow on key light using Zero-Bug Rule #3 (bias p + N * 0.014)
        float shKey = calcSoftShadow(p + N * 0.014, keyDir, 6.0, 10.0);

        if (isBench) {
            // Dark studio bench with subtle micro-textured satin grain
            float grain = fbm2(p.xz * 6.5) * 0.025 + fbm2(p.xz * 26.0) * 0.012;
            vec3 benchAlbedo = (uLightMode == 1)
                ? vec3(0.13 + grain * 0.4)
                : vec3(.018,.025,.035) + grain*.30;
            float benchRough = 0.36 + grain * 1.4;

            vec3 lit = shadeDirectLight(p, N, V, keyDir, keyCol, benchAlbedo, benchRough, 0.0, shKey);
            lit += shadeDirectLight(p, N, V, fillDir, fillCol, benchAlbedo, benchRough, 0.0, 0.85);
            lit += shadeDirectLight(p, N, V, rimDir, rimCol, benchAlbedo, benchRough, 0.0, 0.85);

            // Studio environment reflection on bench
            vec3 R = reflect(-V, N);
            float fres = 0.035 + 0.965 * pow(1.0 - NoV, 5.0);
            vec3 envR = evalStudioEnv(R, uLightMode);
            lit += benchAlbedo * evalStudioEnv(N, uLightMode) * 0.55 * ao;
            lit += envR * fres * (1.0 - benchRough) * 0.55 * ao;

            // Soft CRT screen bounce glow cast onto the bench in front of the monitor
            if (emitScale > 0.01 && p.z > 0.25) {
                float openT = smoothstep(0.0, 1.0, clamp(uOpen, 0.0, 1.0));
                vec3 bounceTint = mix(vec3(0.36, 0.44, 0.48), vec3(0.08, 0.65, 0.48), openT);
                float dFront = length(vec2(p.x * 0.72, (p.z - 0.55) * 0.85));
                float spill = exp(-dFront * 1.35) * smoothstep(0.22, 0.62, p.z);
                vec3 phosphor=mix(diffuseBars(vec2(clamp((p.x-.26*p.z)/.86,-1.,1.),.6)),bounceTint, .62+.38*openT);
                lit+=phosphor*spill*.16*emitScale*ao;
            }

            // Distance fade into studio cyclorama

            float contact=length(max(abs(p.xz+vec2(0,.44))-vec2(1.045,.88),0.));
            lit*=.26+.74*smoothstep(.0,.45,contact);
            col=mix(lit*.56,col,smoothstep(1.6,6.,length(p.xz)));
        } else if (matId > MAT_GLASS - 0.5 && matId < MAT_GLASS + 0.5) {
            // ================================================================
            // Thick Curved Leaded CRT Glass with Parallax Depth & Phosphors
            // ================================================================
            vec3 R = reflect(-V, N);
            float F0 = 0.048;
            float fresnel = F0 + (1.0 - F0) * pow(1.0 - NoV, 5.0);

            // Refract view ray through thick leaded glass (IOR = 1.54) to recessed phosphor plane
            vec3 Rglass = refract(rd, N, 1.0 / 1.54);
            float tGlass = GLASS_THICK / max(-dot(N,Rglass), 0.28);
            for(int i=0;i<2;i++){
                vec3 q=p+Rglass*tGlass;
                tGlass+=(q.z-crtFrontZ(q.xy)+GLASS_THICK)/max(.28,-Rglass.z-.296*q.x*Rglass.x-.036*(q.y-SCREEN_YC)*Rglass.y);
            }
            vec3 pPhos = p + Rglass * tGlass;
            vec2 phosUV = (pPhos.xy - vec2(0.0, SCREEN_YC)) / vec2(SCREEN_HW - 0.065, SCREEN_HH - 0.045);

            // Beer-Lambert leaded-glass tint absorption
            vec3 glassTrans = exp(-vec3(0.28, 0.19, 0.23) * tGlass * 2.8);

            // Phosphor emission (muted cleanly in uLightMode == 1)
            vec3 phosCol = vec3(0.085);
            if (emitScale > 0.001) {
                phosCol = evalTrinitronPhosphor(phosUV) * emitScale;
            } else {
                // In neutral mode 1, show subtle curved-glass depth & neutral inner border
                vec2 ed = 1.-smoothstep(vec2(.95),vec2(1.02),abs(phosUV));
                phosCol = mix(vec3(0.055), vec3(0.11), ed.x * ed.y);
            }

            // Front-surface studio softbox specular reflection + direct studio specular highlights
            vec3 envSpec = evalStudioEnv(R, uLightMode);
            vec3 directSpec = shadeDirectLight(p, N, V, keyDir, keyCol, vec3(0.02), 0.06, 0.0, shKey)
                            + shadeDirectLight(p, N, V, fillDir, fillCol, vec3(0.02), 0.08, 0.0, 1.0)
                            + shadeDirectLight(p, N, V, rimDir, rimCol, vec3(0.02), 0.08, 0.0, 1.0);

            // Subtle secondary internal glass reflection offset by parallax
            vec3 secSpec = evalStudioEnv(normalize(R + vec3(0.03, -0.02, 0.0)), uLightMode) * 0.12 * glassTrans;

            // Combine transmitted phosphor glow + crisp glass reflections
            col = phosCol * glassTrans * (1.0 - fresnel * 0.65)
                + (envSpec * 0.72 + directSpec * 0.85) * fresnel
                + directSpec * 0.22
                + secSpec * fresnel;

            // Subtle ambient studio floor lift so darkest glass edges stay > lum 10
            vec2 window=R.xy/max(.15,R.z)+p.xy*.27;
            float pane=1.-smoothstep(.0,.027,sdRoundRect2D(window-vec2(-.83,.35),vec2(.24,.19),.006));
            pane*=smoothstep(.003,.02,abs(window.x+.89));
            col+=vec3(.63,.81,1.)*pane*fresnel*1.85+vec3(.002);
        } else {
            // ================================================================
            // Opaque Bezel, Trim, Metal Hardware, Knobs, LED & Rubber Feet
            // ================================================================
            vec3 albedo = vec3(0.18);
            float rough = 0.42;
            float metal = 0.0;
            vec3 emissive = vec3(0.0);

            // Subtle molded polymer micro-stipple texture on bezel
            float stipple = fbm2(p.xy * 42.0 + p.z * 18.0) - 0.5;

            if (matId < MAT_BEZEL + 0.5) {
                // Vintage Sony PVM charcoal-slate matte studio bezel
                albedo = (uLightMode == 1)
                    ? vec3(0.22 + stipple * 0.015)
                    : vec3(.053,.066,.085) + stipple*.018;
                rough = 0.44 + stipple * 0.04;
            } else if (matId < MAT_BEZEL_TRIM + 0.5) {
                // Darker satin inner trim ring & power button
                albedo = (uLightMode == 1)
                    ? vec3(0.14)
                    : vec3(.018,.023,.03);
                rough = 0.34;
            } else if (matId < MAT_METAL + 0.5) {
                // Brushed anodized aluminum badge & hex bolts
                albedo = (uLightMode == 1)
                    ? vec3(0.55)
                    : vec3(0.56, 0.58, 0.61);
                rough = 0.26;
                metal = 0.85;
            } else if (matId < MAT_RUBBER + 0.5) {
                // Matte rubber feet
                albedo = vec3(0.075);
                rough = 0.78;
            } else if (matId < MAT_LED + 0.5) {
                // Power status LED jewel
                albedo = vec3(0.08, 0.14, 0.10);
                rough = 0.16;
                if (emitScale > 0.01) {
                    float openT = smoothstep(0.0, 1.0, clamp(uOpen, 0.0, 1.0));
                    emissive = mix(vec3(0.18, 1.15, 0.42), vec3(0.10, 1.10, 0.85), openT) * emitScale;
                }
            } else {
                // Knurled dark metallic rotary micro-knobs
                albedo = (uLightMode == 1)
                    ? vec3(0.26)
                    : vec3(.12,.138,.16);
                rough = 0.30;
                metal = 0.65;
            }

            vec2 surface=p.xy+p.z*vec2(.89,.41);
            float grain=valueNoise(surface*359.)-.5;
            if(matId==MAT_BEZEL){
                if(p.z<.037) albedo*=.59;
                if(p.z<.034 && p.z>.021) albedo*=.26;
                if(abs(p.x)<1.048 && abs(p.x)>.99 && p.z<-.18) albedo*=.06;
                if(p.z>.31 && abs(p.x)<.91 && p.y>.31 && p.y<1.68 && p.z<.474) albedo*=.29;
                if(p.z>.442 && p.z<.454 && abs(p.x)<.895 && abs(p.y-.22)<.075) albedo*=.42;
                N=normalize(N+vec3(grain,valueNoise(surface*393.)-.5,grain)*.068);
                albedo*=1.+grain*.26;
            }
            if(matId==MAT_BEZEL_TRIM && p.z>.47 && p.y<.27){
                albedo= p.x<-.6 ? vec3(.49,.073,.014):vec3(.18,.205,.24);
            }
            if(matId==MAT_KNOB) {
                vec2 k=p.xy-vec2(.44,.21);
                float id=round(k.x/.17);
                k.x-=id*.17;
                float angle=atan(k.x,k.y+.000001);
                albedo*=.69+.31*mix(cos(angle*26.),1.,smoothstep(.15,.8,N.z));
                if(N.z>.85 && abs(angle-.45+id*.54)<.10 && length(k)>.013)albedo=vec3(.94);
            }
            vec3 lit = shadeDirectLight(p, N, V, keyDir, keyCol, albedo, rough, metal, shKey);
            lit += shadeDirectLight(p, N, V, fillDir, fillCol, albedo, rough, metal, 0.90);
            lit += shadeDirectLight(p, N, V, rimDir, rimCol, albedo, rough, metal, 0.92);

            // Studio environment ambient & specular IBL
            vec3 R = reflect(-V, N);
            vec3 F0 = mix(vec3(0.04), albedo, metal);
            vec3 fres = F0 + (1.0 - F0) * pow(1.0 - NoV, 5.0);
            vec3 envDiff = evalStudioEnv(N, uLightMode);
            vec3 envSpec = evalStudioEnv(R, uLightMode);
            lit += albedo * (1.0 - metal) * envDiff * 0.62 * ao;
            lit += envSpec * fres * (1.0 - rough * 0.78) * 0.65 * ao;

            // Subtle recessed inner-bezel chamfer bounce ONLY on inward-facing lip (never on outer front bezel)
            if (emitScale > 0.01 && p.z > 0.33 && p.z < 0.445) {
                vec2 qScr = p.xy - vec2(0.0, SCREEN_YC);
                float dEdge = sdRoundRect2D(qScr, vec2(SCREEN_HW - 0.015, SCREEN_HH - 0.015), 0.060);
                float inward = smoothstep(.38,.81,-dot(N.xy,qScr/max(length(qScr),.001)));
                if (inward > 0.01 && dEdge < 0.030 && dEdge > -0.045) {
                    float openT = smoothstep(0.0, 1.0, clamp(uOpen, 0.0, 1.0));
                    vec3 softTint = mix(vec3(0.42, 0.46, 0.50), vec3(0.10, 0.72, 0.54), openT);
                    float proximity = exp(-max(dEdge, 0.0) * 40.0);
                    lit += mix(diffuseBars(qScr/vec2(.81,.59)),softTint,.45+.55*openT) * inward * proximity * emitScale * .022*smoothstep(.33,.36,p.z)*(1.-smoothstep(.415,.445,p.z))*smoothstep(-.045,-.01,dEdge);
                }
            }

            col=lit*(.45+.55*ao)*(.87+.27*p.y)+emissive;
            if(matId==MAT_RUBBER)col+=.006;
            if(p.z>.44 && p.y<.31)col+=vec3(.008,.32,.092)*exp(-length(p.xy-vec2(-.64,.22))*69.)*emitScale;
            if(matId==MAT_BEZEL && abs(p.z-.445)<.001 && abs(p.y-.22)<.07){
                // Silk screened RGB reference chips and channel indices.
                vec2 r=p.xy-vec2(.076,.222);
                float i=round(r.x/.036);
                r.x-=i*.036;
                if(i>=0. && i<3. && abs(r.x)<.014 && abs(r.y)<.016)
                    col+=i==0.?vec3(.55,.04,.027):i==1.?vec3(.07,.47,.18):vec3(.05,.17,.6);
                vec2 g=p.xy-vec2(-.405,.262);
                float j=round(g.x/.099);
                g.x-=j*.099;
                if(j>=0. && j<=3. && abs(g.y)<.004 && abs(g.x)<.017)col+=j==0.?vec3(.82,.34,.055):vec3(.23);
            }
            if(matId==MAT_BEZEL && p.z>.441 && p.z<.45) {
                vec2 k=p.xy-vec2(.44,.21);
                k.x-=.17*round(k.x/.17);
                float angle=atan(k.x,k.y+.000001);
                if(p.x>.36 && p.x<.86 && abs(angle)<2.5 && abs(length(k)-.054)<.004 && abs(sin(angle*8.))<.37) col+=.39;
            }
        }
    }

    // Exposure calibration + ACES filmic tone mapping (keeps hero lum cleanly in 10..246)
    col *= 1.05;
    col = acesToneMap(col);
    col = pow(max(col, 0.0), vec3(1.0 / 2.2));
    // Gentle studio floor guard against 0-crushed blacks
    col = clamp(col, vec3(0.035), vec3(0.965));

    if(uLightMode==1)col=vec3(dot(col,vec3(.299,.587,.114)));
    return col;
}
void main(){
    vec3 a=render(gl_FragCoord.xy+vec2(-.23,.24));
    vec3 b=render(gl_FragCoord.xy+vec2(.23,-.24));
    fragColor=vec4(.5*(a+b),1.);
}
