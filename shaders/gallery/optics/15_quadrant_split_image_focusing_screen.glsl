#version 300 es
// SDF primitives and tetrahedral gradient after Inigo Quilez. ACES fit by Krzysztof Narkowicz.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-optics-lib-15-quadrant-split-image-focusing-screen
// Quadrant split-image focusing screen: precision SLR ground-glass & Fresnel
// field screen with a central 4-quadrant opposing split-image rangefinder prism
// and microprism collar, shearing a backlit test chart dynamically with focus.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;
const float TAU = 6.28318530718;
const float FAR = 18.0;

// Focusing screen carriage & optical zone radii
float SCREEN_Y, focus;
const float SCREEN_HALF_T = 0.024;
const vec2 APERTURE_HALF = vec2(0.88, 0.60);
const float R_SPLIT = 0.275;       // Central 4-quadrant split-image wedge circle
const float R_MICRO = 0.415;       // Surrounding microprism pyramid collar
const float TARGET_Y = 0.028;      // Backlit resolution chart plane beneath carriage
const float IOR_GLASS = 1.52;

// -----------------------------------------------------------------------------
// Math & SDF Utilities
// -----------------------------------------------------------------------------
float sq(float x) { return x * x; }

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float valueNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float sdBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float sdCylinderY(vec3 p, float r, float halfH, float bev) {
    vec2 d = vec2(length(p.xz) - r + bev, abs(p.y) - halfH + bev);
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - bev;
}

float sdCylinderX(vec3 p, float r, float halfLen, float bev) {
    vec2 d = vec2(length(p.yz) - r + bev, abs(p.x) - halfLen + bev);
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - bev;
}

vec2 opU(vec2 a, vec2 b) { return (a.x < b.x) ? a : b; }

// The rack travel, prism disparities and field blur share one focus coordinate.
float getDefocus(){return focus;}

// 3D Focusing Screen & Viewfinder Carriage Geometry
// -----------------------------------------------------------------------------
// Physical 3D micro-relief on top surface of focusing screen:
//   - Inside R_SPLIT: four internal wedge normals behind a flat protective face
//   - R_SPLIT..R_MICRO: microprism collar ring of tiny 4-sided pyramids
//   - Outer field: concentric Fresnel field-lens step grooves
float screenSurfaceHeight(vec2 xz) {
    float r = length(xz);
    float h = 0.0;
    // Split wedges are bonded below a flat cover so step walls cannot
    // occlude the target. Feather the exposed pyramids into both lands.
    if(r>R_SPLIT && r<R_MICRO){
        vec2 tile=abs(fract(xz/.024)-.5);
        h=.024*.28*(.5-max(tile.x,tile.y))*smoothstep(0.,.008,min(r-R_SPLIT,R_MICRO-r));
    }
    // Subpixel condenser relief is filtered in the optical shading pass.
    return h;
}

float sdFocusingGlass(vec3 p) {
    float hSurf = screenSurfaceHeight(p.xz);
    vec3 q = p - vec3(0.0, SCREEN_Y + hSurf * 0.5, 0.0);
    // Conservative Lipschitz scaling on the fine micro-relief
    return sdBox(q, vec3(APERTURE_HALF.x + 0.03, SCREEN_HALF_T + hSurf * 0.5, APERTURE_HALF.y + 0.03), 0.006) * 0.85;
}

// Material IDs:
// 0 = Matte slate optical bench
// 1 = Multi-zone optical glass focusing screen (4-quadrant split + microprism + Fresnel matte)
// 2 = Black-anodized machined aluminum viewfinder carriage & support pillars
// 3 = Brushed precision brass (leaf retaining clips, knurled focus micrometer barrel, fasteners)
// 4 = Brushed stainless steel (guide rods, shafts)
// 5 = Backlit optical calibration target card resting on bench beneath screen
vec2 mapHero(vec3 p) {
    vec2 res = vec2(FAR, -1.0);
    float defocus = getDefocus();

    // 1. Focusing screen glass plate (elevated at y = SCREEN_Y)
    res = opU(res, vec2(sdFocusingGlass(p), 1.0));

    // 2. Machined SLR viewfinder screen carriage frame around the glass
    {
        vec3 fp = p - vec3(0.0, SCREEN_Y + 0.006, 0.0);
        float dOuter = sdBox(fp, vec3(1.08, 0.044, 0.78), 0.014);
        // Inner viewing window aperture (chamfered bezel)
        float dWin=sdBox(fp,vec3(.866,.08,.586),.024);
        float pocket=sdBox(fp-vec3(0,.027,0),vec3(.915,.057,.635),.003);
        dOuter=max(dOuter,-min(pocket,dWin));
        float lip=sdBox(fp-vec3(0,.044,0),vec3(.924,.006,.644),.005);
        dOuter=max(dOuter,-lip);

        // Lifting handle tab on rear-left bezel (classic Olympus/Nikon focusing screen tab)
        float dTab = sdBox(p - vec3(-0.78, SCREEN_Y + 0.022, -0.84), vec3(0.11, 0.018, 0.09), 0.007);
        dOuter = min(dOuter, dTab);

        // uOpen opens a front-right bezel inspection cutaway showing the side thickness of the glass screen
        if (uOpen > 0.01) {
            float cutX = mix(1.0, 0.71, clamp(uOpen, 0.0, 1.0));
            float dCut = sdBox(p - vec3(0.595, SCREEN_Y + 0.02, cutX), vec3(0.325, 0.08, 0.153), 0.005);
            dOuter = max(dOuter, -dCut);
        }
        res = opU(res, vec2(dOuter, 2.0));

        // Four corner stainless support pillars holding carriage above backlit target card
        vec3 post=vec3(abs(p.x)-.997,p.y,abs(p.z)-.699);
        float stem=sdCylinderY(post-vec3(0,.148,0),.038,.086,.003);
        float sleeve=sdCylinderY(post-vec3(0,SCREEN_Y-.104,0),.055,.066,.005);
        float foot=sdCylinderY(post-vec3(0,.045,0),.073,.017,.004);
        res=opU(res,vec2(stem,4.));
        res=opU(res,vec2(min(foot,sleeve),2.));
        vec3 head=post-vec3(0,SCREEN_Y+.056,0);
        float cap=sdCylinderY(head,.036,.006,.003);
        head.xz=rot2(.8*p.x+p.z)*head.xz;
        cap=max(cap,-sdBox(head-vec3(0,.005,0),vec3(.005,.004,.042),.001));
        res=opU(res,vec2(cap,4.));
    }

    // Formed leaf: flat screwed end, offset bend, and narrow glass contact.
    vec3 cp=vec3(abs(p.x),p.y-SCREEN_Y,p.z);
    float bend=smoothstep(.872,.915,cp.x);
    float leaf=sdBox(vec3(cp.x-.939,cp.y-.030-.026*bend,cp.z),
                     vec3(.096,.006,.065+.032*bend),.005)*.58;
    vec3 screw=cp-vec3(.982,.072,0.);
    float screwD=sdCylinderY(screw,.032,.010,.004);
    screw.xz=rot2(.52*p.x)*screw.xz;
    screwD=max(screwD,-sdBox(screw-vec3(0,.008,0),vec3(.005,.005,.038),.001));
    res=opU(res,vec2(min(leaf,screwD),3.));

    // 4. Precision Knurled Brass Focus Micrometer Drum on Right Side (rotates with focus sweep!)
    {
        vec3 mp = p - vec3(1.24, SCREEN_Y + 0.006, 0.0);
        // Connecting anodized focus yoke & stainless shaft
        float dShaft = sdCylinderX(p - vec3(1.13, SCREEN_Y + 0.006, 0.0), 0.030, 0.075, 0.004);
        res = opU(res, vec2(dShaft, 4.0));

        // Knurled brass focus wheel rotating in sync with defocus
        float kAng = atan(mp.z, mp.y+1.e-8) + defocus * 1.45;
        float knurl = 0.0035 * sin(kAng * 36.0) * (1.-smoothstep(.066,.079,abs(mp.x)));
        float dDrum = sdCylinderX(mp, 0.115 + knurl, 0.092, 0.010);
        res = opU(res, vec2(.75*dDrum, 3.0));
        float bearing=sdCylinderX(p-vec3(1.103,SCREEN_Y+.006,0),.063,.023,.005);
        res=opU(res,vec2(bearing,2.));

        // Anodized end-cap index ring on micrometer drum
        float dCap = sdCylinderX(mp - vec3(0.092, 0.0, 0.0), 0.088, 0.014, 0.004);
        res = opU(res, vec2(dCap, 2.0));
    }

    // 5. Backlit Optical Calibration Target Card on Bench (extends wider than frame so reference lines show!)
    {
        float dCard = sdBox(p - vec3(0.0, TARGET_Y * 0.5, 0.0), vec3(1.145, TARGET_Y * 0.5, 0.847), 0.006);
        res = opU(res, vec2(dCard, 5.0));
    }

    return res;
}

vec2 mapScene(vec3 p) {
    vec2 hero = mapHero(p);
    if (p.y < hero.x) return vec2(p.y, 0.0);
    return hero;
}

vec3 calcNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.00065;
    return normalize(
        k.xyy * mapScene(p + k.xyy * e).x +
        k.yyx * mapScene(p + k.yyx * e).x +
        k.yxy * mapScene(p + k.yxy * e).x +
        k.xxx * mapScene(p + k.xxx * e).x
    );
}

// -----------------------------------------------------------------------------
// High-Contrast Backlit Optical Calibration Chart (with Analytic Blur Support)
// -----------------------------------------------------------------------------
// blurAmt in [0.002, 0.045] models real ground-glass optical defocus circle of confusion!
float stroke(float x,float width,float blur){
    return smoothstep(-blur,blur,x+width)-smoothstep(-blur,blur,x-width);
}
vec3 evalCalibrationChart(vec2 p,float b,int mode){
    vec2 a=abs(p);
    float r=length(p);
    vec3 ink=vec3(.008,.013,.022);
    vec3 paper=vec3(.93,.888,.744);
    vec2 grid=abs(fract(p/.08+.5)-.5)*.08;
    vec3 c=paper*(1.-.19*stroke(min(grid.x,grid.y),.001,b));
    c=mix(c,ink,stroke(min(a.x,a.y),.020,b));
    c=mix(c,vec3(.75,.045,.009),stroke(a.x-.066,.009,b));
    c=mix(c,vec3(.009,.223,.48),stroke(a.y-.066,.009,b));
    c=mix(c,ink,max(stroke(r-.168,.012,b),stroke(r-.347,.010,b)));
    c=mix(c,ink,.92*max(stroke(r-.205,.003,b),stroke(r-.512,.005,b)));
    if(a.x>.41&&a.y>.12){
        // Graduated horizontal and vertical line pairs, with a finite blur footprint.
        for(int j=0;j<3;j++){
            float pitch=.054-float(j)*.014;
            vec2 g=a-vec2(.631,.21+.092*float(j));
            float mask=stroke(g.x,.124,b)*stroke(g.y,.032,b);
            float axis=p.x*p.y>0.?g.x:g.y;
            float contrast=exp(-sq(1.45*b/pitch));
            float lines=.5+.5*contrast*clamp(cos(TAU*axis/pitch)*pitch/max(.006,3.*b),-1.,1.);
            c=mix(c,ink,mask*lines);
        }
    }
    return mix(c,vec3(.023,.029,.034),smoothstep(-.003,.003,max(a.x-1.101,a.y-.792)));
}

// -----------------------------------------------------------------------------
// Studio Lighting & Environment
// -----------------------------------------------------------------------------
void getLighting(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 rimDir, out vec3 rimCol, out float envGain) {
    if (mode == 2) {
        keyDir = normalize(vec3(-0.78, 0.26, 0.56));
        keyCol = vec3(2.9, 2.65, 2.35);
        rimDir = normalize(vec3(0.75, 0.38, -0.54));
        rimCol = vec3(0.75, 0.95, 1.25);
        envGain = 0.64;
    } else if (mode == 3) {
        keyDir = normalize(vec3(0.12, 0.52, -0.84));
        keyCol = vec3(3.0, 2.95, 2.88);
        rimDir = normalize(vec3(-0.55, 0.45, 0.70));
        rimCol = vec3(0.55, 0.72, 0.90);
        envGain = 0.88;
    } else if (mode == 1) {
        keyDir = normalize(vec3(-0.38, 0.80, 0.46));
        keyCol = vec3(2.2);
        rimDir = normalize(vec3(0.65, 0.48, -0.58));
        rimCol = vec3(1.1);
        envGain = 0.92;
    } else {
        keyDir = normalize(vec3(-0.38, 0.82, 0.43));
        keyCol = vec3(2.30, 2.25, 2.18);
        rimDir = normalize(vec3(0.68, 0.46, -0.56));
        rimCol = vec3(0.95, 1.15, 1.40);
        envGain = 0.88;
    }
}

vec3 studioEnv(vec3 d, float rough, int mode) {
    vec3 base = mix(vec3(0.048, 0.056, 0.068), vec3(0.16, 0.19, 0.24), smoothstep(-0.15, 0.75, d.y));
    float blur = 0.06 + rough * 0.62;
    vec2 uv = d.xz / max(0.18, d.y);
    float above = smoothstep(0.05, 0.25, d.y);

    float softbox = 1.0 - smoothstep(-blur, blur, max(abs(uv.x + 0.22) - 0.85, abs(uv.y - 0.12) - 0.62));
    float strip = 1.0 - smoothstep(-blur, blur, max(abs(uv.x - 1.25) - 0.22, abs(uv.y + 0.10) - 1.25));

    // At the environment pole the surface normal has no azimuth.
    float az = dot(d.xz, d.xz) > 1e-12 ? atan(d.z, d.x) : 0.0;
    float win1 = exp(-sq((az - 2.10) / (0.16 + rough * 0.45))) * smoothstep(-0.05, 0.18, d.y) * (1.-smoothstep(0.30,0.72,d.y));
    float win2 = exp(-sq((az + 0.90) / (0.18 + rough * 0.52))) * smoothstep(-0.05, 0.18, d.y) * (1.-smoothstep(0.28,0.68,d.y));

    vec3 env = base;
    env += above * (vec3(1.48, 1.44, 1.38) * softbox + vec3(1.10, 1.34, 1.64) * strip);
    env += vec3(1.38, 1.34, 1.26) * win1 + vec3(0.92, 1.10, 1.34) * win2;

    if (mode == 2) {
        env *= 0.62;
        env += vec3(1.85, 1.65, 1.40) * exp(-sq((az - 2.45) / (0.12 + rough * 0.35))) * smoothstep(-0.05, 0.22, d.y) * (1.-smoothstep(0.18,0.55,d.y));
    } else if (mode == 3) {
        env += vec3(2.15, 2.10, 2.02) * exp(-sq((az + 1.55) / (0.28 + rough * 0.45))) * smoothstep(-0.05, 0.35, d.y);
    } else if (mode == 1) {
        env = vec3(dot(env, vec3(0.2126, 0.7152, 0.0722)));
    }
    return env;
}

// -----------------------------------------------------------------------------
// Raymarching, Shadows, AO & PBR
// -----------------------------------------------------------------------------
vec2 traceScene(vec3 ro, vec3 rd, float maxT) {
    float t = 0.002;
    float tPrev = 0.0;
    for (int i = 0; i < 140; i++) {
        vec2 h = mapScene(ro + rd * t);
        if (h.x < 0.00050) {
            if (h.x < 0.0 && i > 0) {
                float a = tPrev, b = t;
                for (int k = 0; k < 4; k++) {
                    float m = 0.5 * (a + b);
                    if (mapScene(ro + rd * m).x < 0.0) b = m; else a = m;
                }
                t = 0.5 * (a + b);
                h = mapScene(ro + rd * t);
            }
            return vec2(t, h.y);
        }
        tPrev = t;
        t += clamp(h.x * 0.76, 0.00020, 0.28);
        if (t > maxT) break;
    }
    return vec2(maxT, -1.0);
}

float calcShadow(vec3 p, vec3 ldir) {
    float res = 1.0;
    float t = 0.022;
    for (int i = 0; i < 34; i++) {
        vec2 h = mapHero(p + ldir * t);
        if (h.y == 1.0) {
            res = min(res, 0.78 + 0.22 * clamp(h.x * 4.5 / t, 0.0, 1.0));
            t += clamp(abs(h.x) * 0.75, 0.020, 0.18);
        } else {
            res = min(res, clamp(6.0 * h.x / t, 0.0, 1.0));
            if (res < 0.02) break;
            t += max(h.x * 0.85, 0.014);
        }
        if (t > 3.0) break;
    }
    return clamp(res, 0.06, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float ao = 1.0;
    for (int i = 1; i <= 4; i++) {
        float h = 0.022 * float(i * i);
        float d = mapScene(p + n * h).x;
        ao -= clamp((h - d) / h, 0.0, 1.0) * (0.20 / float(i));
    }
    return clamp(ao, 0.24, 1.0);
}

float D_GGX(float NoH, float a) {
    float a2 = a * a;
    float d = NoH * NoH * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d + 1e-6);
}

vec3 F_Schlick(float cosT, vec3 F0) {
    float x = clamp(1.0 - cosT, 0.0, 1.0);
    float x2 = x * x;
    return F0 + (1.0 - F0) * (x2 * x2 * x);
}

vec3 shadePBR(vec3 p, vec3 n, vec3 v, vec3 baseCol, float metal, float rough, float ao, vec3 keyDir, vec3 keyCol, vec3 rimDir, vec3 rimCol, float envGain, int mode) {
    float a = max(rough * rough, 0.02);
    vec3 F0 = mix(vec3(0.04), baseCol, metal);
    float NoV = max(dot(n, v), 0.001);
    float sh = calcShadow(p + n * 0.014, keyDir);

    vec3 H1 = normalize(v + keyDir);
    float NoL1 = max(dot(n, keyDir), 0.0);
    float NoH1 = max(dot(n, H1), 0.0);
    float VoH1 = max(dot(v, H1), 0.0);
    vec3 F1 = F_Schlick(VoH1, F0);
    float spec1 = D_GGX(NoH1, a) / (4.0 * (NoL1 + 0.14) * (NoV + 0.14));
    vec3 diff1 = (1.0 - F1) * (1.0 - metal) * baseCol / PI;
    vec3 direct = (diff1 + F1 * min(spec1, 4.0)) * keyCol * NoL1 * sh;

    vec3 H2 = normalize(v + rimDir);
    float NoL2 = max(dot(n, rimDir), 0.0);
    float NoH2 = max(dot(n, H2), 0.0);
    float VoH2 = max(dot(v, H2), 0.0);
    vec3 F2 = F_Schlick(VoH2, F0);
    float spec2 = D_GGX(NoH2, a) / (4.0 * (NoL2 + 0.14) * (NoV + 0.14));
    vec3 diff2 = (1.0 - F2) * (1.0 - metal) * baseCol / PI;
    direct += (diff2 + F2 * min(spec2, 4.0)) * rimCol * NoL2;

    vec3 R = reflect(-v, n);
    vec3 envS = studioEnv(R, rough, mode);
    vec3 envD = studioEnv(n, 0.85, mode);
    vec3 Fv = F_Schlick(NoV, F0);
    vec3 ibl = ((1.0 - metal) * (1.0 - Fv) * baseCol * envD * 0.50 + Fv * envS * mix(0.85, 0.35, rough)) * envGain * ao;

    vec3 refl=normalize(R+vec3(.67*p.x,0,.71*p.z));
    float window=exp(-sq((refl.x+.31)/.23))+.6*exp(-sq((refl.z+.49)/.12));
    vec3 lit=direct+ibl*(.14+.86*window)+metal*baseCol*window*.39*ao;
    return max(vec3(.002),lit*ao*ao);
}

// -----------------------------------------------------------------------------
// Multi-Zone Optical Focusing Screen Shader
// -----------------------------------------------------------------------------
vec3 shadeFocusingScreen(vec3 p, vec3 n, vec3 rd, int mode) {
    vec3 keyDir, keyCol, rimDir, rimCol;
    float envGain;
    getLighting(mode, keyDir, keyCol, rimDir, rimCol, envGain);
    vec3 v = -rd;

    float defocus = getDefocus();
    vec2 xz = p.xz;
    float r = length(xz);

    // Analytic high-precision micro-optical surface normal for each focusing screen zone!
    vec3 nOpt = n;
    float surfRough = 0.04;
    vec3 transmitted = vec3(0.0);

    // Linearized pupil sampling of the projected target.

    vec2 baseSampleXZ = xz; // aerial image registered at the screen plane

    if (r < R_SPLIT) {
        // === ZONE 1: Central 4-Quadrant Opposing Split-Image Rangefinder Prisms ===
        float sx = (xz.x >= 0.0) ? 1.0 : -1.0;
        float sz = (xz.y >= 0.0) ? 1.0 : -1.0;

        // Crisp 3D angled glass wedge normal per quadrant (catches distinct specular sheen!)
        nOpt = normalize(vec3(-sz * 0.057, 1.0, sx * 0.057));
        surfRough = 0.025;

        // Opposing effective pupil offsets proportional to optical defocus:
        //   - Crossing Z=0 flips dx -> vertical target bars shear dramatically LEFT vs RIGHT!
        //   - Crossing X=0 flips dz -> horizontal target bars shear dramatically UP vs DOWN!
        vec2 splitShift = defocus * vec2(sz * 0.058, -sx * 0.058);

        // Inside the clear polished split-image wedges, the image stays razor-sharp (aerial image!),
        // making the misaligned shear unmistakable!
        transmitted = evalCalibrationChart(baseSampleXZ + splitShift, 0.0014, mode);

        // Bond lines between adjacent prism faces.
        float seamX = 1.0 - smoothstep(0.0012, 0.0032, abs(xz.x));
        float seamZ = 1.0 - smoothstep(0.0012, 0.0032, abs(xz.y));
        float seamRing = 1.0 - smoothstep(0.0018, 0.0052, abs(r - R_SPLIT));
        float seam = max(max(seamX, seamZ), seamRing);
        transmitted *= (1.0 - 0.64 * seam);

        // Subtle physical crown-glass facet tint differentiating the four opposing wedge orientations!
        float qParity = sx * sz;
        if (mode != 1) {
            vec3 facetGlaze = mix(vec3(0.95, 0.98, 1.03), vec3(1.02, 0.99, 0.95), 0.5 + 0.5 * qParity);
            transmitted *= facetGlaze;
            // Delicate glass-edge internal glint along the 4-way split junction
            transmitted += vec3(0.16, 0.22, 0.28) * max(seamX, seamZ) * 0.42;
        }
    } else if (r < R_MICRO) {
        // === ZONE 2: Crystalline Microprism Collar (4-Sided Pyramid Array) ===
        float pitch = 0.024;
        vec2 cellUV = fract(xz / pitch) - 0.5;
        vec2 fDir;
        if (abs(cellUV.x) > abs(cellUV.y)) {
            fDir = vec2(sign(cellUV.x), 0.0);
        } else {
            fDir = vec2(0.0, sign(cellUV.y));
        }
        nOpt = normalize(vec3(fDir.x * 0.28, 1.0, fDir.y * 0.28));
        surfRough = 0.038;

        // Each microprism facet deflects light in its facet direction by defocus
        vec2 microShift = fDir * defocus * 0.056;
        vec3 sFacet = evalCalibrationChart(baseSampleXZ + microShift, 0.0035 + abs(defocus) * 0.0055, mode);

        // Crisp faceted microprism edge sparkle / shading contrast
        float ridge = 1.0 - smoothstep(0.02, 0.075, abs(abs(cellUV.x) - abs(cellUV.y)));
        float cellBorder = smoothstep(0.43, 0.49, max(abs(cellUV.x), abs(cellUV.y)));
        float facetShade = 0.77 + 0.31 * dot(nOpt, keyDir);
        transmitted = sFacet * facetShade * (1.0 - 0.34 * max(ridge, cellBorder));

        // Crisp collar perimeter hairline
        float collarEdge = 1.0 - smoothstep(0.0018, 0.0048, abs(r - R_MICRO));
        transmitted *= (1.0 - 0.45 * collarEdge);
    } else {
        // === ZONE 3: Frosted Ground-Glass Field + Directional Concentric Fresnel Condenser Grooves ===
        float pitchF = 0.014;
        float gFrac = fract((r - R_MICRO) / pitchF);
        vec2 radDir = xz / max(r, 1e-4);
        float grooveSlope = mix(0.11, 0.22, clamp((r - R_MICRO) / 0.55, 0.0, 1.0));
        float frost1 = valueNoise(xz * 340.0) - 0.5;
        float frost2 = valueNoise(xz * 340.0 + vec2(37.1, 19.4)) - 0.5;
        nOpt = normalize(vec3(radDir.x * grooveSlope + frost1 * 0.08, 1.0, radDir.y * grooveSlope + frost2 * 0.08));
        surfRough = 0.20;

        // Optical defocus blur on the matte ground glass (sharp when defocus=0, creamy soft when defocused!)
        float defBlur = 0.0024 + abs(defocus) * 0.037;
        transmitted = evalCalibrationChart(baseSampleXZ, defBlur, mode);

        // Directional optical Fresnel groove sheen ("bow-tie" catchlight along light-facing arcs, NOT flat gray circles!)
        float grooveStep = 1.0 - smoothstep(0., .27, min(gFrac,1.-gFrac));
        float lightAlign = dot(radDir, normalize(keyDir.xz));
        float bowTie = exp(-sq(dot(radDir, normalize(vec2(-keyDir.z, keyDir.x))) / 0.45));
        transmitted *= (0.97 + 0.13 * lightAlign * grooveStep - 0.12 * grooveStep + 0.18 * frost1);
        transmitted += ((mode == 1) ? vec3(0.05) : vec3(0.055, 0.062, 0.072)) * bowTie * (0.4 + 0.6 * grooveStep);

        // Engraved black SLR viewfinder framing brackets & central metering hairlines
        vec2 cropP = abs(xz) - vec2(0.70, 0.46);
        float onCorner = (step(0.56, abs(xz.x)) * (1.0 - smoothstep(0.0020, 0.0042, abs(cropP.y))) * step(abs(xz.x), 0.705))
                       + (step(0.34, abs(xz.y)) * (1.0 - smoothstep(0.0020, 0.0042, abs(cropP.x))) * step(abs(xz.y), 0.465));
        float vfTick = ((1.0 - smoothstep(0.0018, 0.0038, abs(xz.y))) * step(R_MICRO + 0.04, abs(xz.x)) * step(abs(xz.x), 0.66))
                     + ((1.0 - smoothstep(0.0018, 0.0038, abs(xz.x))) * step(R_MICRO + 0.04, abs(xz.y)) * step(abs(xz.y), 0.43));
        float etch = clamp(onCorner + vfTick * 0.85, 0.0, 1.0);
        transmitted = mix(transmitted, vec3(0.04, 0.05, 0.06), etch * 0.88);
    }

    // Subtle glass transmittance attenuation (optical crown glass)
    float transGain = (mode == 1) ? 0.66 : ((mode == 2) ? 0.62 : ((mode == 3) ? 0.96 : 0.78));
    float edge=min(.91-abs(xz.x),.63-abs(xz.y));
    transmitted *= transGain*(.99-.49*sq(r))*(.42+.58*smoothstep(0.,.085,edge));

    // Exterior Fresnel & specular reflection from the actual 3D micro-prism / wedge / Fresnel normal!
    float NoV = clamp(dot(v, nOpt), 0.001, 1.0);
    float f0 = sq((IOR_GLASS - 1.0) / (IOR_GLASS + 1.0));
    float fresnel = f0 + (1.0 - f0) * pow(1.0 - NoV, 5.0);

    vec3 R = reflect(rd, nOpt);
    vec3 envR = studioEnv(R, surfRough, mode) * envGain;
    vec3 H1 = normalize(v + keyDir);
    vec3 H2 = normalize(v + rimDir);
    float specExp = mix(220.0, 42.0, surfRough * 3.5);
    float sp1 = pow(max(dot(nOpt, H1), 0.0), specExp) * mix(1.35, 0.45, surfRough * 3.0);
    float sp2 = pow(max(dot(nOpt, H2), 0.0), specExp * 0.6) * mix(0.65, 0.25, surfRough * 3.0);
    vec3 reflCol = envR + keyCol * sp1 + rimCol * sp2;

    // Side wall of glass plate (visible when uOpen > 0 exposes the edge cutaway)
    float isSide = smoothstep(.0,.005,-edge+.005);
    if (isSide > 0.05) {
        vec3 sideCol = studioEnv(reflect(rd, n), 0.08, mode) * ((mode == 1) ? vec3(0.55) : vec3(0.35, 0.72, 0.66));
        transmitted = mix(transmitted, sideCol, isSide * 0.82);
    }

    // Combine transmitted backlit optical image + crisp surface Fresnel reflection
    float reflMix = clamp(fresnel * 0.60 + 0.004, 0.025, 0.78);
    // In Grayscale (L=1), emphasize the 3D glass wedge/microprism facet relief slightly more so geometry pops!
    if (mode == 1) {
        reflMix = clamp(reflMix * 1.45 + 0.08, 0.12, 0.85);
    }
    vec3 col = mix(transmitted, reflCol, reflMix);

    if (mode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }
    float land=min(abs(r-R_SPLIT),abs(r-R_MICRO));
    col=mix(col,vec3(.023,.039,.048),.86*stroke(land,.002,.0015));
    col+=vec3(.23,.32,.38)*stroke(land-.004,.0006,.0012);
    float shade=1.-smoothstep(.0,.035,max(.852-abs(xz.x),abs(xz.y)-.061));
    return col*(1.-.53*shade);
}

// -----------------------------------------------------------------------------
// Opaque Hardware & Backlit Target Card Shading
// -----------------------------------------------------------------------------
vec3 shadeOpaque(vec3 p, vec3 n, vec3 rd, float matId, int mode) {
    vec3 keyDir, keyCol, rimDir, rimCol;
    float envGain;
    getLighting(mode, keyDir, keyCol, rimDir, rimCol, envGain);
    vec3 v = -rd;
    float ao = calcAO(p, n);

    vec3 baseCol = vec3(0.12);
    float metal = 0.0;
    float rough = 0.45;
    vec3 emissive = vec3(0.0);

    if (matId < 0.5) {
        // Matte slate laboratory optical table
        vec2 gp = p.xz;
        vec2 cell = fract(gp / 0.38 + 0.5) - 0.5;
        float rHole = length(cell) * 0.38;
        float holeMask = 1.0 - smoothstep(0.016, 0.022, rHole);
        float rad = exp(-0.15 * dot(gp, gp));
        baseCol = vec3(.017,.028,.039)*(.55+.48*rad)*(.61+.58*valueNoise(gp*4.)+.27*valueNoise(gp*158.));
        baseCol = mix(baseCol, vec3(0.015, 0.019, 0.024), holeMask * 0.85);
        baseCol*=1.-.9*holeMask;
        baseCol+=vec3(.055)*stroke(rHole-.021,.002,.002)*smoothstep(-.04,.04,cell.y);
        metal = 0.06;
        rough = 0.72;
    } else if (matId < 2.5) {
        // Black-anodized machined SLR viewfinder carriage
        float brushed = 0.83 + .32*valueNoise(p.xz*vec2(8,492));
        baseCol = vec3(.031,.041,.055) * brushed;
        metal = 0.76;
        rough = 0.27;
        // Subtle engraved white alignment index ticks on top front/back bezel edge
        if (p.y > SCREEN_Y + 0.044 && abs(p.z) > 0.65 && abs(p.z) < 0.73) {
            float tick=stroke(fract(p.x*5.+.5)*.2-.1,.003,.0015);
            float minor=stroke(fract(p.x*25.+.5)*.04-.02,.00135,.0013);
            tick=max(tick,minor*(1.-smoothstep(.675,.679,abs(p.z))));
            float inSpan = step(abs(p.x), 0.62);
            baseCol=mix(baseCol,abs(p.x)<.018?vec3(.92,.068,.012):vec3(.72,.74,.76),tick*inSpan*.85);
            metal = mix(metal, 0.15, tick * inSpan);
        }
    } else if (matId < 3.5) {
        // Warm brushed precision brass (retaining leaf clips, knurled focus drum)
        baseCol = vec3(.84,.438,.108);
        metal = 0.91;
        rough = 0.21;
    } else if (matId < 4.5) {
        // Brushed stainless steel pillars & micrometer shaft
        baseCol = vec3(0.66, 0.69, 0.73);
        metal = 0.92;
        rough = 0.19;
    } else {
        // Exposed backlit optical calibration target card resting on bench beneath carriage
        // Grounded with real carriage shadow & subtle backlit contrast so elevated screen pops in 3D!
        vec3 chart = evalCalibrationChart(p.xz, 0.0022, mode);
        float shCard = calcShadow(p + n * 0.012, keyDir);
        baseCol = chart * 0.42;
        metal = 0.02;
        rough = 0.40;
        float emGain = .073;
        emissive = chart * emGain * (0.58 + 0.42 * shCard);
    }

    if (mode == 1) {
        baseCol = vec3(dot(baseCol, vec3(0.2126, 0.7152, 0.0722)));
    }

    vec3 col = shadePBR(p, n, v, baseCol, metal, rough, ao, keyDir, keyCol, rimDir, rimCol, envGain, mode) + emissive;
    if (mode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }
    if(matId<.5){
        float gap=length(max(abs(p.xz)-vec2(1.145,.847),0.));
        col*=.15+.85*smoothstep(0.,.18,gap);
        col*=.45+.65*exp(-sq(length(p.xz+vec2(.8,.3))*.75));
        col*=.72+.36*valueNoise(p.xz*320.)+.16*valueNoise(p.xz*12.);
        col*=1.-.85*stroke(length(fract(p.xz/.38+.5)-.5)*.38,.017,.003);
    }else if(matId>4.5){
        float foot=length(abs(p.xz)-vec2(.997,.699));
        col*=.14+.86*smoothstep(.068,.128,foot);
        col*=.39+.61*smoothstep(.61,.85,abs(p.z));
    }else{
        vec2 local=abs(p.xz)-vec2(.997,.699);
        if(abs(p.z)<.15)local=abs(p.xz)-vec2(.982,0.);
        float radius=length(local);
        float grain=valueNoise(p.xz*vec2(21,640));
        if(radius<.036 && p.y>SCREEN_Y+.054){
            float fan=dot(local/max(.001,radius),normalize(vec2(-.6,.8)+p.xz*.45));
            col*=.51+1.7*exp(-sq(fan/.38))+.25*valueNoise(vec2(radius*722.,0));
        }else if(p.y>SCREEN_Y+.048 && p.x<1.075){
            col*=.52+.48*smoothstep(.03,.052,radius);
            col*=.79+.36*grain+.13*valueNoise(p.xz*297.);
        }
        if(p.x>1.148){
            float a=atan(p.z,p.y-SCREEN_Y-.006+1e-8)+1.45*focus;
            float mark=stroke(a,.088,.015)*(1.-smoothstep(1.173,1.178,p.x));
            col=mix(col,vec3(.97,.05,.007),mark);
        }
    }
    return col;
}

// -----------------------------------------------------------------------------
// ACES Filmic Tonemapping (Narkowicz 2015)
// -----------------------------------------------------------------------------
vec3 acesFilm(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// Camera & Main
// -----------------------------------------------------------------------------
vec3 renderSample(vec2 fragCoord) {
    vec2 uv = (2.0 * fragCoord - uResolution) / max(1.0, min(uResolution.y, uResolution.x * 0.75));

    vec3 ro, ta;
    float focal;
    if (uCamMode == 1) {
        // Macro close-up: tight oblique view right across the central 4-quadrant split-image
        // wedge seams, sheared vertical/horizontal target bars, and surrounding microprism pyramids!
        ro = vec3(.22, 1.46, .67);
        ta = vec3(0., SCREEN_Y, 0.); ro.y+=SCREEN_Y-.34;
        focal = 2.65;
    } else {
        // Hero elevated 3/4 view: whole SLR viewfinder carriage, brass focus micrometer drum,
        // exposed unbroken target chart beneath, and central 4-quadrant sheared split-image prism!
        ro = vec3(.53, 3.22, 1.86);
        ta = vec3(.085,.207,.034);
        focal = 2.86;
    }

    vec3 fw = normalize(ta - ro);
    vec3 ri = normalize(cross(fw, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(ri, fw);
    vec3 rd = normalize(focal * fw + uv.x * ri + uv.y * up);

    vec2 hit = traceScene(ro, rd, FAR);
    vec3 bg = mix(vec3(0.040, 0.048, 0.060), vec3(0.086, 0.104, 0.128), smoothstep(-0.1, 0.65, rd.y));
    if (uLightMode == 1) bg = vec3(dot(bg, vec3(0.2126, 0.7152, 0.0722)));

    vec3 col;
    if (hit.y < 0.0) {
        col = bg;
    } else {
        vec3 p = ro + rd * hit.x;
        vec3 n = calcNormal(p);
        if (hit.y == 1.0) {
            col = shadeFocusingScreen(p, n, rd, uLightMode);
        } else {
            col = shadeOpaque(p, n, rd, hit.y, uLightMode);
        }
        if (hit.y < 0.5) {
            float fog = 1.0 - exp(-0.042 * max(hit.x - 2.6, 0.0) * max(hit.x - 2.6, 0.0));
            col = mix(col, bg, clamp(fog, 0.0, 0.96));
        }
    }

    if (uLightMode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }
    return col;
}

void main() {
    float drive=sin(TAU*(fract(uTime/3.)-.24));
    focus=drive*(.32+.68*drive*drive);
    SCREEN_Y=.34+.043*focus;
    vec3 c0 = renderSample(gl_FragCoord.xy + vec2(-0.24, 0.18));
    vec3 c1 = renderSample(gl_FragCoord.xy + vec2( 0.24,-0.18));
    vec3 linear = max(vec3(0.0), 0.5 * (c0 + c1));

    vec3 mapped = acesFilm(linear * 1.08);
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.2126, 0.7152, 0.0722));
        srgb = vec3(g);
    }
    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
