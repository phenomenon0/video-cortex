#version 300 es
// Directional solidification | cutaway, enlarged microstructure
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-metals-lib-11-dendritic-solidification-front
// Hoskins hash, Quilez distance blends / primitives / normals, Narkowicz filmic fit.
// See THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI     = 3.14159265359;
const float TAU    = 6.28318530718;
const float INV_PI = 0.31830988618;

// -----------------------------------------------------------------------------
// Hash & Procedural Noise Utilities (Hoskins hash-without-sine)
// -----------------------------------------------------------------------------
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    const mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = rot * p * 2.04 + vec2(13.1, 7.7);
        a *= 0.5;
    }
    return v;
}

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    vec3 u = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i);
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);
    return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    const mat3 m = mat3(
        0.00,  0.80,  0.60,
       -0.80,  0.36, -0.48,
       -0.60, -0.48,  0.64
    );
    for (int i = 0; i < 4; i++) {
        v += a * noise3(p);
        p = m * p * 2.02 + vec3(9.4, 17.2, 5.1);
        a *= 0.5;
    }
    return v;
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float getPhase() {
    return fract(uTime / 3.0);
}

// -----------------------------------------------------------------------------
// SDF Primitives & Smooth Booleans (Quilez)
// -----------------------------------------------------------------------------
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdCylinder(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float sdOctPrism(vec3 p, float r, float h) {
    const vec3 k = vec3(-0.9238795325, 0.3826834323, 0.4142135623);
    vec2 q = abs(p.xz);
    q -= 2.0 * min(dot(vec2(k.x, k.y), q), 0.0) * vec2(k.x, k.y);
    q -= 2.0 * min(dot(vec2(-k.x, k.y), q), 0.0) * vec2(-k.x, k.y);
    q -= vec2(clamp(q.x, -k.z * r, k.z * r), r);
    float d2 = length(q) * sign(q.y);
    float dy = abs(p.y) - h;
    return min(max(d2, dy), 0.0) + length(max(vec2(d2, dy), 0.0));
}

// -----------------------------------------------------------------------------
// Dendritic Solidification Microstructure Field
// Competing columnar grain colonies with [100] primary trunks, organic coarsening
// secondary arms, tertiary buds, and active mushy-zone solidification tips.
// -----------------------------------------------------------------------------
// Thermal cycle with a weak horizontal phase lag and chilled edges.
float front(float x){
    return .645+.31*x*x-.113*cos(TAU*getPhase()+.9*x)-.07*clamp(uOpen,0.,1.)
         +.032*sin(12.*x+1.);
}
float sq(float x){return x*x;}
// Signed depth inside the crystal. Fixed sidearm sites, variable growth lengths.
float section(vec2 p){
    p+=.006*(vec2(fbm2(p*51.),fbm2(p*47.+8.))-.47);
    float best=-.07;
    for(int i=-7;i<=7;i++){
        float id=float(i);
        vec2 seed=hash22(vec2(id,17.4));
        float foot=id*.081+(seed.x-.5)*.033;
        float tilt=.136*sin(foot*6.+1.2)+.043*(seed.y-.5);
        float dx=p.x-foot-tilt*(p.y-.44);
        if(abs(dx)>.102) continue;
        float tip=front(foot)+.158*(seed.y-.46)-.067*(1.-smoothstep(.09,.31,seed.x));
        float age=tip-p.y;
        float mature=smoothstep(.05,.48,age);
        float w=.005+.009*mature+.004*noise2(vec2(id,p.y*36.));
        float stem=w*sqrt(clamp(age/.046,0.,1.))-abs(dx);
        stem=min(stem,age);
        float side=sign(dx), x=abs(dx);
        vec2 other=hash22(vec2(id+side,17.4));
        float root=(id+side)*.081+(other.x-.5)*.033;
        float lean=.136*sin(root*6.+1.2)+.043*(other.y-.5);
        float space=abs(root-foot+(lean-tilt)*(p.y-.44));
        float stepY=.018+.009*seed.x;
        float v=p.y+tilt*dx;
        float row=v/stepY+seed.y*8.+side*.21;
        float arms=-.1;
        for(int j=-2;j<=2;j++){
            float k=floor(row+.5)+float(j);
            vec2 h=hash22(vec2(k+side*18.,id+9.83));
            float dy=(row-k+.45*(h.x-.5))*stepY;
            float depth=tip-v+dy;
            float reach=min(.069,space*(.39+.21*h.y))*(.3+.7*smoothstep(.12,.64,h.x));
            float lengthArm=min(max(depth-.01,0.)*.45,reach);
            float thick=(.003+.003*h.y+.005*mature)*smoothstep(.014,.045,depth);
            float sweep=dy-x*(.05+.16*h.y);
            float arm=thick*(1.-.32*smoothstep(.006,.04,x))-length(vec2(max(x-lengthArm,0.),sweep));
            float b=.014+.019*h.x;
            float growth=smoothstep(b,b+.014,lengthArm);
            float bud=.0034-length(vec2(x-b, sweep-clamp(sweep,-.009*h.x*h.x*growth,.017*h.y*h.y*growth)));
            bud=min(bud,lengthArm-b-.002);
            arm=min(arm,depth-.015);
            arms=max(arms,-smin(-arm,-bud,.002));
        }
        best=max(best,-smin(-stem,-arms,.005));
    }
    return best + .003*(fbm2(p*135.)-.46);
}
float eddies(vec2 p){
    vec2 t=vec2(cos(TAU*getPhase()),sin(TAU*getPhase()));
    p*=5.;
    vec2 bend=vec2(fbm2(p+.32*t),fbm2(p-.25*t+13.));
    return fbm2(p+2.6*bend+.24*t);
}
// Hero Geometry: Sectioned Directional-Solidification Ingot on Copper Chill Base
// Grounded on studio bench at y = 0.0
// -----------------------------------------------------------------------------
const float INGOT_R    = 0.58;
const float CHILL_H    = 0.12;
const float INGOT_TOP  = 1.08;
const float CUT_Z      = 0.14;

// Specimen angled slightly so 3/4 camera clearly reveals both cast outer shell and cutaway face
vec3 toLocal(vec3 p) {
    vec3 q = p;
    q.xz = rot2(-0.18) * q.xz;
    return q;
}

vec3 dirToLocal(vec3 d) {
    vec3 q = d;
    q.xz = rot2(-0.18) * q.xz;
    return q;
}

vec3 dirFromLocal(vec3 d) {
    vec3 q = d;
    q.xz = rot2(0.18) * q.xz;
    return q;
}

// Material IDs: 1 = copper chill plinth, 2 = cast ingot shell, 3 = sectioned dendritic face, 4 = molten top pool
vec2 mapHeroMat(vec3 pWorld) {
    vec3 p = toLocal(pWorld);

    // 1. Machined Octagonal Copper Chill Base Plinth (y = 0.0 .. CHILL_H)
    vec3 pChill = p - vec3(0.0, CHILL_H * 0.5, 0.0);
    float dChill = sdOctPrism(pChill, 0.773, CHILL_H * 0.5 - 0.014) - 0.014;
    // Recessed circular seating channel around ingot base
    float dRingGroove = abs(length(p.xz) - 0.622) - 0.009;
    float dGrooveBox = max(dRingGroove, CHILL_H - 0.015 - p.y);
    dChill = smax(dChill, -dGrooveBox, 0.004);
    // Four perimeter thermocouple / clamp bolt pockets on chill plate corners
    vec2 pBolt = abs(p.xz);
    float dClampHole = max(length(pBolt - vec2(0.5, 0.5)) - 0.031, CHILL_H - 0.042 - p.y);
    dChill = smax(dChill, -dClampHole, 0.004);
    dChill = max(dChill, -p.y);

    // 2. Main Cylindrical Alloy Ingot Body (y = CHILL_H .. INGOT_TOP)
    float rDraft = .565 + .022*(p.y-CHILL_H);
    vec3 pIng = p - vec3(0.0, 0.5 * (CHILL_H + INGOT_TOP), 0.0);
    float dCyl = sdCylinder(pIng, rDraft - 0.018, 0.5 * (INGOT_TOP - CHILL_H) - 0.018) - 0.018;
    // 3. Top molten meniscus depression inside crucible rim
    float rTop = length(p.xz);
    float rimWidth = 0.068;
    float insideRim = smoothstep(-.012, .042, rDraft-rimWidth-rTop);
    float phase = getPhase();
    float poolRipple = 0.0045 * sin(rTop * 24.0 - TAU * phase) * insideRim
                     + 0.0035 * (fbm2(p.xz * 7.0 + vec2(0.20 * sin(TAU * phase), 0.20 * cos(TAU * phase))) - 0.5) * insideRim;
    float dPoolDish = (p.y - (INGOT_TOP - 0.058 * insideRim + poolRipple));

    // 4. Front Cutaway Plane exposing the 3D Dendritic Solidification Front
    float cutPlaneZ = CUT_Z - 0.065 * (p.y - CHILL_H);

    float dCut = p.z - cutPlaneZ;
    float dIngot = smax(dCyl, dCut, 0.008);
    dIngot = smax(dIngot, dPoolDish, 0.012);

    float matId = 2.0;
    if (dCut > dCyl - 0.004 && dCut >= dPoolDish - 0.004) {
        matId = 3.0; // sectioned dendritic solidification face
    } else if (dPoolDish > dCyl - 0.005 && insideRim > 0.35 && p.y > INGOT_TOP - 0.095) {
        matId = 4.0; // molten top alloy meniscus pool
    }

    if (dChill < dIngot) {
        return vec2(dChill, 1.0);
    }
    return vec2(dIngot, matId);
}

float mapHero(vec3 p) {
    return mapHeroMat(p).x;
}

float mapScene(vec3 p) {
    return min(mapHero(p), p.y);
}

// Unit-sign tetrahedral normal (Prompt Rule H.2)
vec3 calcNormalHero(vec3 p) {
    const float e = 0.0007;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapHero(p + k.xyy * e) +
        k.yyx * mapHero(p + k.yyx * e) +
        k.yxy * mapHero(p + k.yxy * e) +
        k.xxx * mapHero(p + k.xxx * e)
    );
}

// Hero-only soft shadow (Prompt Rule H.4)
float softShadowHero(vec3 ro, vec3 rd, float tMax, float k) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 64; i++) {
        float h = mapHero(ro + rd * t);
        res = min(res, k * h / t);
        if (res < 0.002 || t > tMax) break;
        t += max(h, 0.015);
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.014 + 0.048 * float(i);
        float d = mapScene(p + h * n);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.1 * occ, 0.10, 1.0);
}

// -----------------------------------------------------------------------------
// Calibrated Physical Blackbody Thermal Emission Ramp (deep cherry -> fiery molten amber)
// Tuned for rich molten contrast so convection eddies & advancing dendrite tips never wash out!
// -----------------------------------------------------------------------------
vec3 blackbodyGlow(float temp01) {
    float t = clamp(temp01, 0.0, 1.0);
    vec3 c0 = vec3(0.0);
    vec3 c1 = vec3(0.28, 0.012, 0.002); // dull cherry red
    vec3 c2 = vec3(0.86, 0.13, 0.008);  // forging crimson-orange
    vec3 c3 = vec3(1.26, 0.36, 0.032);  // fiery molten orange-amber
    vec3 c4 = vec3(1.62, 0.72, 0.12);   // incandescent liquidus gold-orange (never pastel cream!)
    vec3 col = mix(c0, c1, smoothstep(0.00, 0.28, t));
    col = mix(col, c2, smoothstep(0.24, 0.56, t));
    col = mix(col, c3, smoothstep(0.52, 0.84, t));
    col = mix(col, c4, smoothstep(0.80, 1.00, t));
    return col;
}

// -----------------------------------------------------------------------------
// Studio Environment & GGX Microfacet PBR
// -----------------------------------------------------------------------------
vec3 sampleStudioEnv(vec3 dir, float rough, int lightMode) {
    vec3 d = normalize(dir);
    float y = d.y;

    vec3 botCol = vec3(0.013, 0.015, 0.018);
    vec3 midCol = vec3(0.038, 0.047, 0.065);
    vec3 topCol = vec3(0.135, 0.16, 0.21);

    vec3 env = mix(botCol, midCol, smoothstep(-0.25, 0.15, y));
    env = mix(env, topCol, smoothstep(0.12, 0.85, y));

    float sharp = mix(48.0, 3.2, rough);
    vec3 s1 = normalize(vec3(-0.42, 0.76, 0.49));
    vec3 s2 = normalize(vec3( 0.78, 0.44, 0.45));
    vec3 s3 = normalize(vec3(-0.14, 0.56, -0.82));

    float b1 = pow(max(dot(d, s1), 0.0), sharp);
    float b2 = pow(max(dot(d, s2), 0.0), sharp * 0.72);
    float b3 = pow(max(dot(d, s3), 0.0), sharp * 0.85);

    if (lightMode == 2) {
        vec3 sg = normalize(vec3(0.92, 0.22, 0.32));
        env += vec3(2.35, 2.15, 1.90) * pow(max(dot(d, sg), 0.0), sharp * 0.9);
        env += vec3(0.45, 0.52, 0.62) * b1 * 0.45;
    } else if (lightMode == 3) {
        env += vec3(2.75, 2.85, 3.05) * b3;
        env += vec3(0.55, 0.58, 0.64) * b2 * 0.5;
    } else {
        env += vec3(2.05, 1.94, 1.80) * b1;
        env += vec3(0.84, 0.94, 1.10) * b2;
        env += vec3(1.14, 1.18, 1.28) * b3;
    }

    if (lightMode != 1) {
        float warmRef = pow(max(dot(d, normalize(vec3(0.0, 0.65, 0.25))), 0.0), 4.0);
        env += vec3(0.10, 0.04, 0.008) * warmRef;
    } else {
        env = vec3(dot(env, vec3(0.2126, 0.7152, 0.0722)));
    }
    return env;
}

float D_GGX(float NdotH, float alpha) {
    float a2 = alpha * alpha;
    float d = NdotH * NdotH * (a2 - 1.0) + 1.0;
    return a2 / max(PI * d * d, 1e-5);
}

float G_SmithGGX(float NdotV, float NdotL, float roughness) {
    float r = roughness + 1.0;
    float k = (r * r) * 0.125;
    float gv = NdotV / max(NdotV * (1.0 - k) + k, 1e-5);
    float gl = NdotL / max(NdotL * (1.0 - k) + k, 1e-5);
    return gv * gl;
}

vec3 F_Schlick(float cosTheta, vec3 F0) {
    float f = pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
    return F0 + (1.0 - F0) * f;
}

vec3 evalDirectLight(vec3 N, vec3 V, vec3 L, vec3 lightCol, vec3 diffCol, vec3 F0, float roughness, float metallic) {
    float NdotL = max(dot(N, L), 0.0);
    if (NdotL <= 0.0) return vec3(0.0);
    float NdotV = max(dot(N, V), 0.001);
    vec3 H = normalize(V + L);
    float NdotH = max(dot(N, H), 0.0);
    float HdotV = max(dot(H, V), 0.0);

    float alpha = max(roughness * roughness, 0.012);
    float D = D_GGX(NdotH, alpha);
    float G = G_SmithGGX(NdotV, NdotL, roughness);
    vec3 F = F_Schlick(HdotV, F0);

    vec3 spec = (D * G * F) / max(4.0 * NdotV * NdotL, 1e-4);
    vec3 kD = (1.0 - F) * (1.0 - metallic);
    return (kD * diffCol * INV_PI + spec) * lightCol * NdotL;
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// Main Render
// -----------------------------------------------------------------------------
void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution) / min(uResolution.x, uResolution.y);
    float phase = getPhase();
    float drift = 0.0;

    vec3 ro, ta;
    float fov;
    if (uCamMode == 1) {
        // ~2.5x macro close-up locked onto the advancing dendritic solidification front
        ro = vec3(0.46 + drift * 0.45, 0.86, 1.18 - drift * 0.25);
        ta = vec3(-0.02, 0.674, 0.08);
        fov = 2.75;
    } else {
        // True 3/4 establishing view showing curved outer ingot shell, full chill plinth & cutaway dendrites
        ro = vec3(1.76 + drift, 1.58, 2.58 - drift * 0.35);
        ta = vec3(0.0, 0.396, 0.0);
        fov = 1.79;
    }

    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uu * uv.x + vv * uv.y + ww * fov);

    // Conservative raymarching with binary bisection on overshoot
    float t = 0.0;
    float tPrev = 0.0;
    bool hit = false;
    const float hitEps = 0.0005;
    for (int i = 0; i < 160; i++) {
        vec3 p = ro + rd * t;
        float d = mapScene(p);
        if (d < 0.0) {
            float lo = tPrev, hi = t;
            for (int j = 0; j < 5; j++) {
                float mid = 0.5 * (lo + hi);
                if (mapScene(ro + rd * mid) < 0.0) hi = mid;
                else lo = mid;
            }
            t = 0.5 * (lo + hi);
            hit = true;
            break;
        }
        if (d < hitEps) {
            hit = true;
            break;
        }
        tPrev = t;
        t += clamp(d * 0.58, 0.0002, 0.22);
        if (t > 18.0) break;
    }

    vec3 bgCol = sampleStudioEnv(rd, 0.76, uLightMode) * 0.48;
    float vig = 1.0 - 0.24 * dot(uv, uv);
    vec3 col = bgCol * clamp(vig, 0.58, 1.0);

    col=vec3(.009,.012,.018);
    if (hit) {
        vec3 p = ro + rd * t;
        vec2 hm = mapHeroMat(p);
        float dHero = hm.x;
        float matId = hm.y;
        bool isBench = (p.y <= dHero + 0.001);

        vec3 N = isBench ? vec3(0.0, 1.0, 0.0) : calcNormalHero(p);
        vec3 V = -rd;

        vec3 keyDir, fillDir, rimDir;
        vec3 keyCol, fillCol, rimCol;
        if (uLightMode == 1) {
            keyDir  = normalize(vec3(-0.38, 0.78, 0.49));
            fillDir = normalize(vec3( 0.78, 0.42, 0.46));
            rimDir  = normalize(vec3(-0.18, 0.55, -0.82));
            keyCol  = vec3(2.45);
            fillCol = vec3(1.05);
            rimCol  = vec3(1.15);
        } else if (uLightMode == 2) {
            keyDir  = normalize(vec3( 0.90, 0.22, 0.38));
            fillDir = normalize(vec3(-0.55, 0.72, 0.42));
            rimDir  = normalize(vec3(-0.20, 0.48, -0.85));
            keyCol  = vec3(3.10, 2.88, 2.60);
            fillCol = vec3(0.68, 0.76, 0.88);
            rimCol  = vec3(1.12, 1.16, 1.24);
        } else if (uLightMode == 3) {
            keyDir  = normalize(vec3(-0.16, 0.50, -0.85));
            fillDir = normalize(vec3( 0.74, 0.52, 0.42));
            rimDir  = normalize(vec3(-0.78, 0.42, 0.46));
            keyCol  = vec3(3.15, 3.22, 3.35);
            fillCol = vec3(0.84, 0.82, 0.80);
            rimCol  = vec3(0.95, 1.02, 1.12);
        } else {
            keyDir  = normalize(vec3(-0.38, 0.78, 0.49));
            fillDir = normalize(vec3( 0.78, 0.42, 0.46));
            rimDir  = normalize(vec3(-0.16, 0.54, -0.82));
            keyCol  = vec3(2.50, 2.42, 2.32);
            fillCol = vec3(0.92, 1.00, 1.14);
            rimCol  = vec3(1.20, 1.26, 1.36);
        }

        vec3 shOrig = p + N * 0.014;
        float shKey = softShadowHero(shOrig, keyDir, 5.0, 8.5);
        float shFill = softShadowHero(shOrig, fillDir, 5.0, 6.0);
        float ao = calcAO(p, N);

        if (isBench) {
            float grain=fbm2(p.xz*17.)+.25*noise2(p.xz*290.);
            float contact=smoothstep(.0,.25,dHero);
            vec2 dp=p.xz+vec2(1.8,.1);
            col=vec3(.018,.028,.041)*(.38+grain)*(.36+1.6*exp(-.41*dot(dp,dp)))*(.32+.68*shKey)*(.28+.72*contact);
            col+=vec3(.003,.004,.006);
            col=mix(col,vec3(.009,.012,.018),smoothstep(5.,10.,t));
        } else {
            vec3 pLoc = toLocal(p);
            vec3 diffCol = vec3(0.08);
            vec3 F0 = vec3(0.72, 0.75, 0.79);
            float rough = 0.28;
            float metallic = 0.94;
            vec3 emissive = vec3(0.0);
            vec3 mN = N;

            if (matId < 1.5) {
                // 1. Machined Industrial Copper Chill Base Plinth (deep rich brushed copper)
                float lathe = noise2(vec2(length(pLoc.xz)*425.,1.))*.7+.3*noise3(pLoc*280.);
                float patina = fbm3(pLoc * 8.5 + vec3(1.2, 4.5, 2.7));
                vec3 cuBright = vec3(0.86, 0.44, 0.26);
                vec3 cuPatina = vec3(0.52, 0.25, 0.16);
                F0 = mix(cuBright, cuPatina, smoothstep(0.38, 0.80, patina));
                diffCol = vec3(0.14, 0.06, 0.03) * mix(0.80, 1.18, patina);
                rough = clamp(0.24 + 0.15 * patina + 0.04 * lathe, 0.18, 0.44);
                metallic = 0.96;

                vec2 radDir = normalize(pLoc.xz + vec2(1e-5));
                vec3 tangLoc = vec3(radDir.x, 0.0, radDir.y);
                mN = normalize(N + dirFromLocal(tangLoc) * (lathe - 0.5) * 0.17);
            } else if (matId < 2.5) {
                // 2. As-Cast Outer Ingot Shell (dark oxidized nickel-alloy foundry skin)
                float sand = fbm3(pLoc * 24.0);
                float fine = noise3(pLoc * 85.0);
                float heatGrad = smoothstep(0.58, 1.04, pLoc.y);

                vec3 coolShell = vec3(0.46, 0.49, 0.54);
                vec3 hotScale  = vec3(0.24, 0.20, 0.19);
                F0 = mix(coolShell, hotScale, heatGrad * 0.70) * mix(0.84, 1.14, sand);
                diffCol = vec3(0.07, 0.075, 0.085) * mix(0.75, 1.25, sand);
                rough = clamp(0.46 + 0.18 * sand + 0.08 * fine, 0.32, 0.74);
                metallic = mix(0.86, 0.58, heatGrad * 0.55);

                vec3 bump = vec3(
                    noise3(pLoc * 55.0 + vec3(0.2, 0.0, 0.0)) - 0.5,
                    noise3(pLoc * 55.0 + vec3(0.0, 0.2, 0.0)) - 0.5,
                    noise3(pLoc * 55.0 + vec3(0.0, 0.0, 0.2)) - 0.5
                );
                mN = normalize(N + bump * 0.38);

                float shellTemp = smoothstep(0.84, 1.08, pLoc.y) * 0.48;
                if (uLightMode != 1) {
                    emissive = blackbodyGlow(shellTemp) * 0.38;
                }
            } else if (matId < 3.5) {
                float depth=front(pLoc.x)-pLoc.y;
                float liquid=1.-smoothstep(-.06,.21,depth);
                float e=uCamMode==1?.00062:.00148;
                vec2 q=pLoc.xy, o=vec2(e,0.);
                float d=section(q);
                vec2 slope=vec2(section(q+o)-section(q-o),section(q+o.yx)-section(q-o.yx))/(2.*e);
                // Late solid bridges grow across the narrowest interdendritic channels.
                float bridge=smoothstep(.16,.49,depth)*smoothstep(.24,.72,fbm2(q*41.));
                float solid=smoothstep(-.0013,.0014,d+.008*bridge);
                float relief=exp(-abs(d)*231.);
                float etch=fbm2(q*190.);
                float chill=1.-smoothstep(.13,.22,q.y);
                float edge=smoothstep(.497,.56,abs(q.x));
                float grain=fbm2(q*75.);
                solid=mix(solid,smoothstep(.34,.64,grain),max(chill,edge));
                vec2 grad=slope*(.32*relief+.017)*(1.-chill)*(1.-edge)*(1.-.74*bridge);
                grad+=(vec2(etch,grain)-.47)*.32;
                mN=normalize(N-dirFromLocal(vec3(grad,0.))*(1.-liquid*(1.-solid)));
                F0=mix(vec3(.097,.082,.070),vec3(.69,.78,.88),solid)*(.67+etch);
                F0*=1.-.89*liquid;
                rough=.41-.14*solid+.09*grain;
                diffCol=F0*.12;
                float flow=eddies(q);
                // Broad softbox reflection broken up by etched grain facets.
                float sheen=exp(-sq((q.x+.24+.24*q.y+.65*grad.x+.09*(grain-.5))/.30));
                diffCol+=vec3(.28,.32,.36)*solid*(1.-liquid)*(.07+.93*sheen);
                if(uLightMode==1){
                    diffCol+=vec3(liquid*(1.-solid)*(.25+.5*flow));
                    F0+=vec3(liquid*(1.-solid)*.28);
                }
                float heat=smoothstep(-.282,.05,-depth+.17*(flow-.48))*(1.-.88*solid);
                heat*=.5+.58*smoothstep(.21,.69,flow);
                heat*=1.-.48*smoothstep(.62,.78,eddies(q*1.32+1.));
                heat*=1.-.77*edge;
                if(uLightMode!=1)emissive=vec3(.37,.055,.012)*solid*liquid*(.35+max(0.,mN.y)) + vec3(3.4,.46,.025)*heat*heat+vec3(.72,.034,.003)*heat+vec3(.39,.36,.115)*smoothstep(.44,.76,flow)*heat;
            } else {
                float flow=eddies(pLoc.xz);
                float oxide=smoothstep(.39,.65,flow);
                F0=vec3(.15,.09,.04);
                rough=.32;
                if(uLightMode!=1)emissive=mix(vec3(3.4,1.08,.19),vec3(.22,.025,.003),oxide);
            }
            vec3 lit = evalDirectLight(mN, V, keyDir, keyCol * shKey, diffCol, F0, rough, metallic)
                     + evalDirectLight(mN, V, fillDir, fillCol * shFill, diffCol, F0, rough, metallic)
                     + evalDirectLight(mN, V, rimDir, rimCol, diffCol, F0, rough, metallic);

            vec3 R = reflect(-V, mN);
            float NdotV = max(dot(mN, V), 0.0);
            vec3 F_env = F_Schlick(NdotV, F0);

            vec3 envSharp = sampleStudioEnv(R, rough, uLightMode);
            vec3 envBroad = sampleStudioEnv(R, min(0.88, rough * 1.9 + 0.14), uLightMode);
            vec3 envSpec = mix(envSharp, envBroad, 0.32);

            float specAO = clamp(pow(ao, 0.82), 0.15, 1.0);
            lit += envSpec * F_env * specAO * 1.12;

            vec3 envDiff = sampleStudioEnv(mN, 0.94, uLightMode);
            lit += diffCol * envDiff * ao * 0.50;

            lit += emissive;
            if(matId<1.5){

                float f=abs(dot(normalize(pLoc.xz+vec2(.00001)),vec2(.81,-.586)));
                lit*=.34+.23*noise3(pLoc*155.);
                lit+=vec3(.9,.43,.23)*exp(-sq(f/.24))*max(0.,N.y)*ao*shKey*.53;
                if(uLightMode!=1)lit+=vec3(.47,.09,.012)*exp(-sq((pLoc.x-.22)/.36))*max(N.y,0.)*ao*smoothstep(.15,.44,pLoc.z);
            }
            if(matId<1.5 && N.y>.1){
                float gap=max(0.,max(pLoc.z-.14,length(pLoc.xz)-.565));
                lit*=.24+.76*smoothstep(0.,.19,gap);
            }
            col=lit;

        }
    }

    if (uLightMode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }

    col *= 0.92;
    col = acesToneMap(col) * 0.98;
    col = pow(max(col, 0.0), vec3(1.0 / 2.2));

    fragColor = vec4(col, 1.0);
}
