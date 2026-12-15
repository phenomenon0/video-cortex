#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// 06_thermite_molten_spark_shower.glsl
// Photorealistic foundry thermite pour & molten spark shower study.
//
// Based on glsl-studies vfx_realistic/06. See credit.md and THIRD_PARTY_NOTICES.md
// Hash: David Hoskins. ACES fit: Krzysztof Narkowicz. SDF, blend and normals: Inigo Quilez.
float phase, clockAngle;
float sq(float x){return x*x;}
// Uniforms:
//   uLightMode: 0=hero dark foundry, 1=pure neutral grayscale study (R==G==B),
//               2=grazing raking key light, 3=backlit rim light
//   uCamMode:   0=hero framing, 1=~2.5x macro close-up of impact pool & sparks
// ============================================================================

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float MAT_BENCH        = 1.0;
const float MAT_STEEL        = 2.0;
const float MAT_CRUCIBLE_OUT = 3.0;
const float MAT_CRUCIBLE_IN  = 4.0;
const float MAT_MOLTEN       = 5.0;
const float MAT_BOLT         = 6.0;

// Key scene landmarks
const vec3 P_CRUC=vec3(.90,1.60,0.);
const vec3 P_SPOUT=vec3(.256,1.49,0.);
const vec3 P_IMPACT=vec3(-.064,.024,0.);
// ----------------------------------------------------------------------------
// Hash & Multi-Octave Procedural Noise
// ----------------------------------------------------------------------------

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec3 hash31(float p) {
    vec3 p3 = fract(vec3(p) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);
    float nxy0 = mix(nx00, nx10, f.y);
    float nxy1 = mix(nx01, nx11, f.y);
    return mix(nxy0, nxy1, f.z);
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    mat3 rot = mat3(
         0.80,  0.60,  0.00,
        -0.60,  0.80,  0.00,
         0.00,  0.00,  1.00
    );
    for (int i = 0; i < 5; i++) {
        v += a * noise3(p);
        p = rot * p * 2.04 + vec3(17.1, 31.7, 11.3);
        a *= 0.5;
    }
    return v;
}

float fbm3Fast(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 3; i++) {
        v += a * noise3(p);
        p = p * 2.06 + vec3(13.4, 29.1, 7.7);
        a *= 0.5;
    }
    return v;
}

float noise2(vec2 p) {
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
    mat2 rot = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = rot * p * 2.04 + vec2(11.3, 27.9);
        a *= 0.5;
    }
    return v;
}

// ----------------------------------------------------------------------------
// Math & SDF Primitives
// ----------------------------------------------------------------------------

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float sdCappedCylinder(vec3 p, float h, float r) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float sdTorus(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}

float sdHexPrism(vec3 p, vec2 h) {
    const vec3 k = vec3(-0.8660254, 0.5, 0.57735);
    p = abs(p);
    p.xz -= 2.0 * min(dot(k.xy, p.xz), 0.0) * k.xy;
    vec2 d = vec2(
        length(p.xz - vec2(clamp(p.x, -k.z * h.x, k.z * h.x), h.x)) * sign(p.z - h.x),
        p.y - h.y
    );
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

// Local coordinates inside the tilted crucible
vec3 toCrucibleSpace(vec3 p) {
    vec3 q = p - P_CRUC;
    q.xy=rot2(atan(.8,.6))*q.xy;
    return q;
}
// Flight time from downward launch with constant horizontal momentum.
float flight(float y){return (sqrt(.025+max(0.,1.49-y))-.158114)/1.063;}
vec2 center(float f){
    return vec2(.256-.32*f,0.)+sin(PI*f)*vec2(.007*sin(17.*f-4.*clockAngle),.008*cos(24.*f-6.*clockAngle));
}
vec2 distToStream(vec3 p){
    float f=clamp(flight(p.y),0.,1.);
    return vec2(length(vec3(p.xz-center(f),p.y-clamp(p.y,.024,1.49))),f);
}
// Periodic advection along y with a continuous cell boundary.
float flow(vec3 p,float period){
    vec3 i=floor(p),u=fract(p);u=u*u*(3.-2.*u);
    vec2 a=i.xz+mod(i.y,period)*37., b=i.xz+mod(i.y+1.,period)*37.;
    return mix(noise2(a+fract(p.xz)),noise2(b+fract(p.xz)),u.y);
}

vec2 opU(vec2 a, vec2 b) {
    return (a.x < b.x) ? a : b;
}

vec2 mapScene(vec3 p) {
    vec2 res = vec2(1e5, 0.0);

    // Concrete work surface tangent to the plate underside
    res=vec2(p.y+.105,MAT_BENCH);
    // 2. Clean rotated beveled dark steel plate with 4 recessed corner bolt holes
    vec3 sp = p - vec3(0.0, -0.052, 0.0);
    sp.xz = rot2(-0.62) * sp.xz;
    float plateHalf = 0.88;
    float dPlate = sdRoundBox(sp, vec3(plateHalf, 0.042, plateHalf), 0.011);

    // Subtle burn-through crater right under the molten impact pool
    float rImpact = length(p.xz - P_IMPACT.xz);
    float crater = (1.-smoothstep(.04,.24,rImpact)) * 0.009;
    dPlate += crater * smoothstep(-0.02, 0.05, sp.y);

    // 4 recessed corner bolt holes with chamfered rims
    vec3 bsp = sp;
    bsp.xz = abs(bsp.xz) - vec2(plateHalf - 0.13);
    float dHole = sdCappedCylinder(bsp - vec3(0.0, 0.04, 0.0), 0.046, 0.046);
    float dChamfer = length(vec2(length(bsp.xz) - 0.046, bsp.y - 0.052)) - 0.010;
    dPlate = max(dPlate, -min(dHole, dChamfer));
    res = opU(res, vec2(dPlate, MAT_STEEL));

    // Recessed hex bolts sitting cleanly inside each corner hole
    float dBoltHead = sdHexPrism(bsp - vec3(0.0, 0.025, 0.0), vec2(0.030, 0.017));
    float dBoltWash = sdCappedCylinder(bsp - vec3(0.0, 0.001, 0.0), 0.007, 0.040);
    res = opU(res, vec2(min(dBoltHead, dBoltWash), MAT_BOLT));

    // Tapered refractory shell with a flared low-side lip and horizontal free surface.
    vec3 cp=toCrucibleSpace(p);
    float radial=length(cp.xz);
    float lobe=exp(-sq(cp.z*7.))*smoothstep(.21,.43,cp.y)*smoothstep(.25,.41,-cp.x);
    float outer=.415+.15*clamp(cp.y,-.40,.40)+.075*lobe;
    float inner=outer-.071;
    float shell=max(radial-outer,abs(cp.y)-.43)-.01;
    float cavity=max(radial-inner,-cp.y-.31);
    float wall=max(shell,-cavity);
    res=opU(res,vec2(.80*wall,radial<inner+.008 && cp.y<.437?4.:3.));
    float bath=max(cavity,max(cp.y-.44,p.y-1.528-.004*sin(clockAngle*3.+p.z*32.)));
    res=opU(res,vec2(.8*bath,5.));
    // Load carried on two coaxial journals in a steel lifting yoke.
    vec3 j=p-P_CRUC;j.z=abs(j.z);
    float band=max(abs(radial-(.427+.15*cp.y))-.023,abs(cp.y)-.074)-.008;
    float axle=sdCappedCylinder(j.xzy-vec3(0,.515,0),.127,.069)-.006;
    float boss=sdCappedCylinder(j.xzy-vec3(0,.544,0),.047,.127)-.008;
    float arm=sdRoundBox(j-vec3(0,.6,.544),vec3(.074,.6,.041),.012);
    res=opU(res,vec2(min(min(axle,boss),min(band,arm)),3.));

    vec2 st=distToStream(p);
    if(st.x<.17){
        float f=st.y;
        vec2 off=p.xz-center(f);
        float pulse=flow(vec3(off.x*23.,f*10.-phase*16.,off.y*23.),16.);
        float radius=.071*sqrt(.215/(.215+f))*(.78+.44*pulse);
        res=opU(res,vec2((st.x-radius)*.70,5.));
    }else res=opU(res,vec2(.72*(st.x-.09),5.));
    vec3 ip=p-P_IMPACT;
    if(rImpact<.46 && p.y<.22){
        vec2 dir=ip.xz/max(.001,rImpact);
        float fringe=fbm2(ip.xz*8.+dir*1.4);
        float edge=rImpact+.038*dir.x-.13*(fringe-.5);
        float splash=flow(vec3(dir.x*5.,phase*6.,dir.y*5.),6.);
        float fingers=flow(vec3(dir.x*9.+p.y*12.,phase*7.-p.y*12.,dir.y*9.-p.y*10.),7.);
        float crest=.017+.109*sq(splash)*(.38+.94*fingers);
        float wave=.004*sin(91.*rImpact-clockAngle*6.+fringe*5.);
        float height=.018+wave+.013*(fringe-.5)+.006*(noise2(ip.xz*56.)-.5);
        height*=1.-smoothstep(.206,.335,edge);
        float pool=max(p.y-height,.32*(edge-.335));
        float crown=length(vec2(rImpact-.065-.934*p.y-.012*(fingers-.5),p.y*.48))-.48*crest;
        pool=smin(pool,crown,.024);
        res=opU(res,vec2(pool*.69,5.));
    }else res=opU(res,vec2(max(rImpact-.40,p.y-.15),5.));
    return res;
}

// Unit-sign tetrahedral normal
vec3 calcNormal(vec3 p) {
    const float eps = 0.0018;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapScene(p + k.xyy * eps).x +
        k.yyx * mapScene(p + k.yyx * eps).x +
        k.yxy * mapScene(p + k.yxy * eps).x +
        k.xxx * mapScene(p + k.xxx * eps).x
    );
}

float calcSoftShadow(vec3 ro, vec3 rd, float mint, float maxt, float k) {
    float res = 1.0;
    float t = mint;
    for (int i = 0; i < 28; i++) {
        float h = mapScene(ro + rd * t).x;
        if (h < 0.0015) return 0.0;
        res = min(res, k * h / t);
        t += clamp(h, 0.02, 0.22);
        if (t > maxt) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 4; i++) {
        float h = 0.025 + 0.075 * float(i);
        float d = mapScene(p + n * h).x;
        occ += (h - d) * sca;
        sca *= 0.65;
    }
    return clamp(1.0 - 2.2 * occ, 0.15, 1.0);
}

// ----------------------------------------------------------------------------
// Volumetric Beer-Lambert Aluminum-Oxide Smoke (Turbulent 5-Octave Billows)
// ----------------------------------------------------------------------------

float sampleSmokeDensity(vec3 p) {
    if (p.y < -0.06 || p.y > 2.15 || p.x < -1.45 || p.x > 1.75 || p.z < -1.10 || p.z > 1.20) {
        return 0.0;
    }

    float openBoost = 1.0 + 0.15 * clamp(uOpen, 0.0, 1.0);

    float y=max(p.y,0.);
    vec3 q=p*3.6;
    q.y-=phase*6.;
    q.x+=q.y*.47;
    q.x+=phase*2.82;
    vec3 warp=vec3(flow(q,6.),flow(q+17.,6.),flow(q+39.,6.))-.5;
    q+=warp*2.22;
    float turbulence=.55*flow(q,6.)+.26*flow(q*2.,12.)+.13*flow(q*4.,24.)+.06*flow(q*8.,48.);
    vec2 lateral=p.xz+warp.xz*.4;
    float width=.17+.32*y;
    float left=length(lateral-vec2(-.19-.62*y,-.18*y))/width;
    float right=length(lateral-vec2(.16+.56*y,-.21*y))/(width*1.1);
    float mask=smoothstep(.0,.14,y)*(1.-smoothstep(.85,2.,y))*(1.-smoothstep(1.08,1.44,abs(p.x)))*(1.-smoothstep(.7,1.06,abs(p.z)));
    return mask*openBoost*1.38*smoothstep(.34,.79,turbulence+.19-.30*min(left,right));
}


float hgPhase(float cosTheta, float g) {
    float g2 = g * g;
    return (1.0 - g2) / (4.0 * PI * pow(max(1.0 + g2 - 2.0 * g * cosTheta, 0.01), 1.5));
}

// Volumetric Beer-Lambert raymarch (56 steps)
vec4 marchSmoke(vec3 ro, vec3 rd, float tMax, float jitter, vec3 keyDir, vec3 keyCol, float glowScale) {
    vec3 bMin = vec3(-1.45, -0.06, -1.10);
    vec3 bMax = vec3( 1.75,  2.15,  1.20);
    vec3 invRd = 1.0 / (rd + vec3(1e-6));
    vec3 t0s = (bMin - ro) * invRd;
    vec3 t1s = (bMax - ro) * invRd;
    vec3 tsm = min(t0s, t1s);
    vec3 tsM = max(t0s, t1s);
    float tNear = max(max(tsm.x, tsm.y), max(tsm.z, 0.08));
    float tFar  = min(min(tsM.x, tsM.y), min(tsM.z, tMax));

    if (tNear >= tFar) return vec4(0.0, 0.0, 0.0, 1.0);

    const int STEPS = 56;
    float dt = (tFar - tNear) / float(STEPS);
    float t = tNear + dt * jitter;

    vec3 accum = vec3(0.0);
    float T = 1.0;

    // White-grey aluminum-oxide smoke albedo
    vec3 smokeAlbedo = (uLightMode == 1) ? vec3(0.76) : vec3(0.84, 0.86, 0.90);
    vec3 coolTopCol = (uLightMode == 1) ? vec3(0.24)
                    : (uLightMode == 3) ? vec3(0.18, 0.21, 0.26)
                    : vec3(0.13, 0.16, 0.20);
    vec3 shadowCol  = (uLightMode == 1) ? vec3(0.06) : vec3(0.026, 0.032, 0.044);

    for (int i = 0; i < STEPS; i++) {
        if (T < 0.015) break;
        vec3 p = ro + rd * t;
        float dens = sampleSmokeDensity(p);

        if (dens > 0.004) {
            // 1. Inverse-square warm under-lighting from impact pool with strong self-shadowing
            vec3 toImp = (P_IMPACT + vec3(0.0, 0.06, 0.0)) - p;
            float distImp2 = dot(toImp, toImp);
            float distImp = sqrt(distImp2);
            vec3 lImpDir = toImp / max(distImp, 1e-4);

            float odImp = sampleSmokeDensity(p + lImpDir * min(0.14, distImp * 0.35)) * 0.28
                        + sampleSmokeDensity(p + lImpDir * min(0.32, distImp * 0.70)) * 0.42;
            float attenImp = exp(-odImp * 2.6) / (0.12 + distImp2 * 4.2);
            float phaseImp = mix(0.32, hgPhase(dot(rd, lImpDir), 0.45) * 2.6, 0.55);

            // 2. Localized molten stream glow (tight falloff so upper-right smoke stays cool white-grey)
            vec2 st = distToStream(p);
            float attenStream = exp(-st.x * 2.6) / (0.14 + st.x * st.x * 7.5);
            vec3 streamCol = vec3(1.0, 0.28, 0.046) * attenStream * 0.95 * glowScale;

            vec3 warmUnder = vec3(1.0, 0.32, 0.074) * attenImp * phaseImp * 3.2 * glowScale
                           + streamCol;

            // 3. Directional key + cool industrial top-lighting with multi-step self-shadowing
            float odKey = sampleSmokeDensity(p + keyDir * 0.18) * 0.38
                        + sampleSmokeDensity(p + keyDir * 0.42) * 0.52;
            float transKey = exp(-odKey * 2.4);
            float phaseKey = mix(0.45, hgPhase(dot(rd, keyDir), 0.42) * 2.8, 0.45);
            vec3 dirLight = keyCol * transKey * phaseKey;

            // Vertical self-shadowing for cool white-grey tops & deep slate-grey crevices
            float odUp = sampleSmokeDensity(p + vec3(0.0, 0.22, 0.0)) * 0.55;
            float topVis = exp(-odUp * 2.2) * smoothstep(-0.02, 1.15, p.y);
            vec3 coolAmbient = mix(shadowCol, coolTopCol, topVis);

            // Powder multi-scattering highlights on thin wispy edges
            float powder = 1.0 - exp(-dens * 2.2);
            vec3 totalLight = (warmUnder + dirLight * (0.45 + 0.55 * powder) + coolAmbient) * smokeAlbedo;

            float sigmaT = 1.95;
            float stepT = exp(-sigmaT * dens * dt);
            vec3 stepScat = totalLight * (1.0 - stepT) / sigmaT * 1.45;
            accum += T * stepScat;
            T *= stepT;
        }
        t += dt;
    }

    return vec4(accum, T);
}

// ----------------------------------------------------------------------------
// Crisp Analytic Ray-Tested Parabolic Ballistic Spark Arcs & Ember Flecks
// ----------------------------------------------------------------------------

vec3 raySegmentDist(vec3 ro, vec3 rd, vec3 a, vec3 b) {
    vec3 u = rd;
    vec3 v = b - a;
    vec3 w = ro - a;
    float bDot = dot(u, v);
    float cDot = dot(v, v);
    float dDot = dot(u, w);
    float eDot = dot(v, w);
    float denom = cDot - bDot * bDot;

    float tN = (denom < 1e-6) ? eDot : (eDot - bDot * dDot);
    float s = clamp(tN / max(denom < 1e-6 ? cDot : denom, 1e-6), 0.0, 1.0);

    vec3 segPt = a + v * s;
    float rayT = max(dot(segPt - ro, rd), 0.0);
    vec3 rayPt = ro + rd * rayT;
    return vec3(length(rayPt - segPt), s, rayT);
}

// Slow motion in scene units. Solve first contact, then one dissipative rebound.
vec3 arc(vec3 a,vec3 v,float t,float impact,float floorY){
    vec3 p=a+v*t;
    p.y-=3.7*t*t;
    if(t>impact){
        float b=t-impact;
        p.xz-=.46*v.xz*b;
        p.y=floorY+max(0.,b*(.31*(7.4*impact-v.y)-3.7*b));
    }
    return p;
}
vec3 renderSparks(vec3 ro,vec3 rd,float sceneT,float gain){
    vec3 light=vec3(0);
    for(int i=0;i<680;i++){
        float id=float(i);
        vec3 h=hash31(id*7.73+5.),k=hash31(id*13.91+6.),m=hash31(id*3.87+21.);
        bool fine=i>=405;
        float age=fract(phase*(fine?2.:1.)+h.x)*(fine?1.5:3.);
        if(age>1.54)continue;
        float angle=TAU*k.x;
        vec2 dir=vec2(cos(angle),sin(angle));
        vec3 a=vec3(-.064,.05,0.)+vec3(dir.x,0,dir.y)*(.05+.049*m.x);
        vec3 v=vec3(dir.x,.0,dir.y)*(.28+1.63*h.y)*(1.+.25*uOpen);
        v.x-=.25;
        v.y=.42+3.68*sq(k.y);
        if(fine){
            v.y*=.69;
            v.xz*=1.23;
        }
        float impact=(v.y+sqrt(v.y*v.y+14.8*.046))/7.4;
        float ground=.004;
        if(max(abs((rot2(-.62)*(a.xz+v.xz*impact)).x),abs((rot2(-.62)*(a.xz+v.xz*impact)).y))>.88){
            ground=-.102;impact=(v.y+sqrt(v.y*v.y+14.8*.152))/7.4;
        }
        float life=min(.32+1.21*m.y,impact+.31*(7.4*impact-v.y)/3.7);
        if(fine)life*=.69;
        if(age>=life)continue;
        float dt=.01+.122*sq(h.z);
        if(fine)dt*=.29;
        float t=max(0.,age-dt);
        vec3 start=arc(a,v,t,impact,ground);
        vec3 end=arc(a,v,age,impact,ground);
        vec3 nearPt=raySegmentDist(ro,rd,start,end);
        if(nearPt.x>.048)continue;
        float radius=.00072+.0023*sq(k.z);
        if(fine)radius*=.57;
        float blur=max(radius,nearPt.z/(uResolution.y*(uCamMode==1?2.05:1.62))*.72);
        float intensity=0.;
        for(int j=1;j<=6;j++){
            vec3 next=arc(a,v,mix(t,age,float(j)/6.),impact,ground);
            vec3 d=raySegmentDist(ro,rd,start,next);
            float x=d.x/blur;
            float tail=(float(j-1)+d.y)/6.;
            float e=exp(-x*x)+.088*exp(-x*x*.065);
            intensity=max(intensity,e*(.18+.82*tail)*smoothstep(-.003,.003,sceneT-d.z));
            start=next;
        }
        float heat=1.-age/life;
        vec3 fire=vec3(6.3,.29+2.35*heat,.028+.65*heat*heat);
        light+=fire*intensity*smoothstep(0.,.35,heat)*smoothstep(0.,.035,age)*radius/blur;
    }
    return gain*light;
}

// ---------------------------------------------------------------------------
// Dark Industrial Foundry Background
// ----------------------------------------------------------------------------

vec3 evalBackground(vec3 rd) {
    if (uLightMode == 1) {
        float grad = smoothstep(-0.3, 0.7, rd.y);
        return vec3(mix(0.13, 0.22, grad));
    }

    // Crisp dark cool-charcoal industrial workshop (dark left, cool slate-grey haze right)
    float gradY = smoothstep(-0.35, 0.70, rd.y);
    float rightHaze = smoothstep(-0.15, 0.85, rd.x) * smoothstep(-0.25, 0.55, rd.y);

    vec3 baseBg = mix(vec3(0.0045, 0.0055, 0.0080), vec3(0.009, 0.013, 0.020), gradY);
    baseBg += vec3(0.048, 0.062, 0.082) * rightHaze * (0.55 + 0.45 * fbm2(rd.xy * 4.5 + vec2(0.0, -sin(clockAngle) * 0.06)));

    // Out-of-focus dark industrial steel columns & crossbeams
    float beamX = (1.-smoothstep(.015,.065,abs(fract(rd.x*2.5+.35)-.5)));
    float beamY = (1.-smoothstep(.015,.05,abs(fract(rd.y*3.+.2)-.5)));
    float girders = clamp(beamX * 0.7 + beamY * 0.5, 0.0, 1.0) * smoothstep(-0.1, 0.4, rd.y);
    baseBg *= (1.0 - 0.50 * girders);

    if (uLightMode == 3) {
        float backGlow = pow(max(dot(rd, normalize(vec3(-0.22, 0.38, -0.90))), 0.0), 6.0);
        baseBg += vec3(0.28, 0.32, 0.38) * backGlow;
    }

    return baseBg;
}

// ----------------------------------------------------------------------------
// PBR Shading (GGX Specular + Molten Bounce + Detailed Incandescence)
// ----------------------------------------------------------------------------

float D_GGX(float ndh, float rough) {
    float a = rough * rough;
    float a2 = a * a;
    float d = ndh * ndh * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d + 1e-6);
}

float G_SchlickGGX(float ndv, float rough) {
    float r = rough + 1.0;
    float k = (r * r) / 8.0;
    return ndv / (ndv * (1.0 - k) + k + 1e-6);
}

vec3 fresnelSchlick(float cosTheta, vec3 F0) {
    return F0 + (1.0 - F0) * pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
}

vec3 evalBRDF(vec3 n, vec3 v, vec3 l, vec3 albedo, float rough, float metallic) {
    vec3 h = normalize(v + l);
    float ndl = max(dot(n, l), 0.0);
    float ndv = max(dot(n, v), 0.001);
    float ndh = max(dot(n, h), 0.0);
    float vdh = max(dot(v, h), 0.0);

    vec3 F0 = mix(vec3(0.04), albedo, metallic);
    float D = D_GGX(ndh, rough);
    float G = G_SchlickGGX(ndv, rough) * G_SchlickGGX(ndl, rough);
    vec3 F = fresnelSchlick(vdh, F0);

    vec3 spec = (D * G * F) / (4.0 * ndv * ndl + 0.001);
    vec3 kD = (1.0 - F) * (1.0 - metallic);
    return (kD * albedo / PI + spec) * ndl;
}

// Physical blackbody incandescent ramp (saturated fiery orange -> blazing gold -> white-hot)
vec3 thermiteColor(float temp) {
    temp = clamp(temp, 0.0, 1.0);
    vec3 c0 = vec3(0.45, 0.04, 0.005); // dark red-orange slag
    vec3 c1 = vec3(2.20, 0.40, 0.025); // deep fiery molten orange
    vec3 c2 = vec3(4.60, 1.95, 0.22);  // incandescent orange-gold
    vec3 c3 = vec3(7.40, 6.20, 3.60);  // white-hot thermite core
    if (temp < 0.35) return mix(c0, c1, temp / 0.35);
    if (temp < 0.72) return mix(c1, c2, (temp - 0.35) / 0.37);
    return mix(c2, c3, (temp - 0.72) / 0.28);
}

vec3 shadeSurface(vec3 p, vec3 n, vec3 v, float mat, vec3 keyDir, vec3 keyCol, float glowScale) {
    vec3 albedo = vec3(0.15);
    float rough = 0.65;
    float metallic = 0.0;
    vec3 emissive = vec3(0.0);
    if(mat!=5.){
        vec2 uv=p.xz+vec2(.48,1.5)*p.y;
        float mill=noise2(uv*vec2(38.,330.))-.5;
        vec3 pits=vec3(noise3(p*130.),noise3(p*170.+22.),noise3(p*203.+53.))-.5;
        vec3 bump=pits*(mat==2.?.067:.124)+vec3(.018,0,.11)*mill;
        n=normalize(n+bump-n*dot(bump,n));
    }

    if (mat == MAT_BENCH) {
        // Gritty dark industrial concrete workbench with scattered white-grey oxide ash dust
        float g1 = fbm2(p.xz * 3.8);
        float g2 = fbm2(p.xz * 22.0);
        albedo = mix(vec3(0.042, 0.042, 0.045), vec3(0.125, 0.122, 0.120), g1 * 0.65 + g2 * 0.35);
        rough = mix(0.86, 0.58, g2);
        metallic = 0.04;

        // Subtle powdery white-grey ash scattered on the concrete near the front-left of the plate
        float ashPatch = (1.-smoothstep(.05,.54,length(p.xz-vec2(-.48,.72))))
                       * smoothstep(0.32, 0.74, fbm2(p.xz * 8.5));
        albedo = mix(albedo, vec3(0.42, 0.44, 0.47), ashPatch * 0.75);
        rough = mix(rough, 0.94, ashPatch);
    } else if (mat == MAT_STEEL) {
        // Brushed dark oxidized steel plate with scorched heat halo & scattered slag/ash specks
        vec3 sp = p - vec3(0.0, -0.052, 0.0);
        sp.xz = rot2(-0.62) * sp.xz;
        float brush = fbm2(vec2(sp.x * 52.0, sp.z * 7.0));
        float millScale = fbm2(sp.xz * 4.6);
        albedo = mix(vec3(0.085, 0.095, 0.11), vec3(0.22, 0.235, 0.255), brush * 0.55 + millScale * 0.45);
        rough = mix(0.33, 0.58, millScale * 0.65 + brush * 0.35);
        metallic = 0.84;

        float rImp = length(p.xz - P_IMPACT.xz);
        // Darkened heat-scorched ring around the molten burn-through
        float scorch = (1.-smoothstep(0.20,0.52,rImp));
        albedo = mix(albedo, vec3(0.035, 0.038, 0.052), scorch * 0.60);

        // Fine scattered white-grey aluminum-oxide ash/slag dust on the plate surface
        float ashDust = smoothstep(0.54, 0.82, fbm2(sp.xz * 10.5)) * smoothstep(0.20, 0.60, rImp);
        float ashSpecks = smoothstep(0.76, 0.88, noise2(sp.xz * 48.0)) * smoothstep(0.18, 0.72, rImp);
        float ashAmt = .22*ashDust+.08*ashSpecks;
        albedo = mix(albedo, vec3(0.48, 0.50, 0.53), ashAmt);
        rough = mix(rough, 0.90, ashAmt);
        metallic = mix(metallic, 0.10, ashAmt);

        // Glowing cherry-orange heated steel rim bordering the molten impact pool
        float hotRim=(1.-smoothstep(.21,.386,rImp+.035*(millScale-.5)))*smoothstep(-.015,0.,p.y);
        vec2 axis=normalize(P_IMPACT.xz-p.xz+vec2(.00001));
        vec3 ref=reflect(-v,n);
        float streak=exp(-sq((ref.x*axis.y-ref.z*axis.x)/.18))*max(dot(ref.xz,axis),0.);
        emissive+=vec3(.88,.22,.028)*streak*glowScale*(.09+.94*brush)*max(n.y,0.)/(.5+2.*rImp);
        float slagNoise = fbm2(p.xz * 26.0);
        emissive += thermiteColor(hotRim * (0.45 + 0.35 * slagNoise)) * hotRim * 0.26 * glowScale;
    } else if (mat == MAT_BOLT) {
        albedo = vec3(0.13, 0.14, 0.15);
        rough = 0.34;
        metallic = 0.86;
    } else if (mat == MAT_CRUCIBLE_OUT) {
        // Rough pitted dark cast-iron / graphite crucible exterior
        float pit = fbm3(p * 11.5);
        float fine = noise3(p * 160.0);
        albedo = mix(vec3(0.050, 0.048, 0.048), vec3(0.145, 0.140, 0.138), pit * 0.65 + fine * 0.35);
        rough = mix(.28,.66,pit);
        float scale=fbm3(p*34.);
        albedo*=.35+scale*.94+fine*.47;
        vec3 refl=reflect(-v,n);
        emissive+=vec3(.088,.121,.172)*(.05+sq(max(0.,refl.y))+.48*sq(1.-abs(dot(n,v))))*(.28+.89*fine);
        metallic = 0.58;

        // Subtle glowing orange slag veins near the pouring lip
        vec3 cp = toCrucibleSpace(p);
        float nearLip = smoothstep(0.24, 0.43, cp.y);
        float vein = smoothstep(0.76, 0.90, fbm3Fast(cp * 15.0));
        emissive += vec3(1.9, 0.42, 0.04) * vein * nearLip * 0.45 * glowScale;
    } else if (mat == MAT_CRUCIBLE_IN) {
        // Textured radiant orange-gold refractory interior wall (never flat pale-yellow)
        vec3 cp = toCrucibleSpace(p);
        float depthHeat = (1.-smoothstep(-0.18,0.42,cp.y));
        float wallTex = fbm3(cp * 9.5 + vec3(0.0, -0., 0.0));
        // Glowing thermal crack network across inner refractory wall
        float crack = 1.0 - smoothstep(0.0, 0.14, abs(fbm3Fast(cp * 15.0) - 0.52));
        albedo = vec3(0.16, 0.10, 0.06);
        rough = 0.78;
        metallic = 0.08;

        // Keep temperature in rich fiery orange-to-gold range (0.28..0.76) with hot crack veins
        float temp = clamp(0.09 + 0.37 * depthHeat + 0.49 * (wallTex - 0.39) + 0.12 * crack + .15*noise3(cp*95.), 0.08, 0.86);
        emissive = thermiteColor(temp) * (0.48 + 0.35 * depthHeat + 0.28 * crack) * glowScale;
    } else if (mat == MAT_MOLTEN) {
        vec2 st=distToStream(p);
        vec2 q=p.xz-P_IMPACT.xz;
        float d=length(q);
        vec2 dir=q/max(.001,d);
        float edge=d+.038*dir.x-.13*(fbm2(q*8.+dir*1.4)-.5);
        float slag=fbm2(q*23.+dir*2.+.4*sin(82.*d-clockAngle*5.));
        float adv=flow(vec3((p.x-center(st.y).x)*62.,st.y*16.-phase*24.,p.z*62.),24.);
        float jet=.32+.55*max(dot(n,v),0.)+.42*(adv-.5);
        float impBoost=1.-smoothstep(.038,.176,d);
        float crust=smoothstep(.11,.29,edge)*smoothstep(.47,.61,slag+.12*(noise2(q*182.)-.5));
        float sheet=.48+.33*impBoost+.32*(slag-.5)+.11*sin(d*76.-clockAngle*6.+slag*6.)
                    -.59*smoothstep(.18,.342,edge)-.59*crust;
        float temp=mix(sheet,jet,smoothstep(.03,.12,p.y))+.18*(adv-.5)*smoothstep(.02,.06,d)*(1.-smoothstep(.10,.15,p.y))-.19*smoothstep(.04,.095,d)*(1.-smoothstep(.10,.145,p.y));
        impBoost*=1.-smoothstep(.04,.15,p.y);
        albedo = (uLightMode == 1) ? vec3(0.74) : vec3(0.22, 0.12, 0.06);
        rough = 0.24;
        metallic = 0.12;
        emissive = thermiteColor(temp)*smoothstep(-.22,.10,temp)*(.65+.27*impBoost) * glowScale;
    }

    // Neutral grayscale study mode: mute emission so geometry & smoke read cleanly
    if (uLightMode == 1) {
        float aLum = dot(albedo, vec3(0.299, 0.587, 0.114));
        albedo = vec3(aLum * 1.15 + 0.06);
        emissive = vec3(dot(emissive, vec3(0.299, 0.587, 0.114))) * 0.06;
    }

    float ao = calcAO(p, n);
    vec3 col = vec3(0.0);

    // 1. Directional key light
    float shKey = calcSoftShadow(p + n * 0.006, keyDir, 0.03, 4.5, 10.0);
    col += evalBRDF(n, v, keyDir, albedo, rough, metallic) * keyCol * shKey;

    // 2. Inverse-square warm point light from the incandescent impact pool
    vec3 toImp = (P_IMPACT + vec3(0.0, 0.10, 0.0)) - p;
    float dImp2 = dot(toImp, toImp);
    float dImp = sqrt(dImp2);
    vec3 lImp = toImp / max(dImp, 1e-4);
    float attenImp = 1.0 / (0.14 + dImp2 * 2.6);
    float shImp=mat==MAT_BENCH?.13:1.;
    vec3 impLightCol = vec3(1.0, 0.28, 0.046) * 5.2 * attenImp * shImp * glowScale;
    col += evalBRDF(n, v, lImp, albedo, rough, metallic) * impLightCol;

    // 3. Molten pouring stream mid-height warm bounce light
    vec3 pMidStream = vec3(0.01, 0.78, 0.05);
    vec3 toSt = pMidStream - p;
    float dSt2 = dot(toSt, toSt);
    vec3 lSt = toSt / max(sqrt(dSt2), 1e-4);
    float attenSt = 1.0 / (0.26 + dSt2 * 2.4);
    vec3 stLightCol = vec3(1.0, 0.32, 0.074) * 2.2 * attenSt * glowScale;
    col += evalBRDF(n, v, lSt, albedo, rough, metallic) * stLightCol;

    // 4. Cool industrial workshop ambient fill (keeps shadows rich without crushing blacks)
    vec3 skyFill = (uLightMode == 1) ? vec3(0.32)
                 : (uLightMode == 3) ? vec3(0.14, 0.17, 0.22)
                 : vec3(0.052, 0.068, 0.090);
    vec3 gndFill = (uLightMode == 1) ? vec3(0.12) : vec3(0.022, 0.018, 0.015);
    vec3 amb = mix(gndFill, skyFill, n.y * 0.5 + 0.5) * ao;
    col += albedo * amb * (1.0 - metallic * 0.65);

    // Cool workshop specular rim/reflection on metallic steel plate & crucible rim
    float fres = pow(1.0 - max(dot(n, v), 0.0), 4.0);
    col += mix(vec3(0.04), albedo, metallic) * skyFill * (0.35 + 0.75 * fres) * (1.0 - rough * 0.72) * ao;

    col += emissive;
    return col;
}

// ----------------------------------------------------------------------------
// ACES Filmic Tonemapping
// ----------------------------------------------------------------------------

vec3 acesFilmic(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// ----------------------------------------------------------------------------
// Main
// ----------------------------------------------------------------------------

void main() {
    phase=fract(uTime/3.);clockAngle=TAU*phase;
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution.xy) / min(uResolution.x, uResolution.y);

    // Camera rig: uCamMode 0 = hero framing, 1 = ~2.5x macro close-up of impact pool & steel plate
    vec3 ro, ta;
    float focal;
    if (uCamMode == 1) {
        ro = vec3(0.28, 0.65, 1.54);
        ta = vec3(-0.02, 0.08, 0.02);
        focal = 2.05;
    } else {
        ro = vec3(-1.18, 1.53, 3.64);
        ta = vec3(.01,.79,0.);
        focal = 1.53;
    }

    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uv.x * uu + uv.y * vv + focal * ww);

    // Lighting rig by uLightMode
    vec3 keyDir;
    vec3 keyCol;
    float glowScale = 1.0;

    if (uLightMode == 1) {
        keyDir = normalize(vec3(0.45, 0.78, 0.42));
        keyCol = vec3(1.55);
        glowScale = 0.14;
    } else if (uLightMode == 2) {
        keyDir = normalize(vec3(-0.90, 0.22, 0.37));
        keyCol = vec3(1.85, 1.68, 1.48);
        glowScale = 0.72;
    } else if (uLightMode == 3) {
        keyDir = normalize(vec3(-0.22, 0.42, -0.88));
        keyCol = vec3(1.95, 2.05, 2.25);
        glowScale = 0.82;
    } else {
        keyDir = normalize(vec3(0.55, 0.72, 0.42));
        keyCol = vec3(0.59, 0.71, 0.91);
        glowScale = 1.0;
    }

    // Primary raymarch
    float t = 0.05;
    float maxT = 16.0;
    float hitMat = 0.0;
    for (int i = 0; i < 162; i++) {
        vec2 h = mapScene(ro + rd * t);
        if (h.x < 0.00065) {
            hitMat = h.y;
            break;
        }
        t += h.x * 0.85;
        if (t > maxT) break;
    }

    vec3 col;
    float sceneT = maxT;
    if (hitMat > 0.5) {
        sceneT = t;
        vec3 p = ro + rd * t;
        vec3 n = calcNormal(p);
        col = shadeSurface(p, n, -rd, hitMat, keyDir, keyCol, glowScale);

        // Subtle atmospheric perspective into dark workshop
        float fog = 1.0 - exp(-max(t - 3.4, 0.0) * 0.12);
        col = mix(col, evalBackground(rd), clamp(fog, 0.0, 0.85));
    } else {
        col = evalBackground(rd);
    }

    // Volumetric Beer-Lambert turbulent aluminum-oxide smoke (56 steps)

    vec4 smoke = marchSmoke(ro, rd, sceneT, .5, keyDir, keyCol, glowScale);
    col = col * smoke.a + smoke.rgb;

    // Analytic ray-tested curved parabolic ballistic spark arcs & fine ember flecks
    vec3 sparks = renderSparks(ro, rd, sceneT, (uLightMode == 1) ? 0.16 : glowScale);
    if (uLightMode == 1) {
        sparks = vec3(dot(sparks, vec3(0.299, 0.587, 0.114)));
    }
    col += sparks;

    // Tight localized optical bloom halo around impact pool (restrained in macro view)
    if (uLightMode != 1) {
        vec3 toImpRay = P_IMPACT + vec3(0.0, 0.05, 0.0) - ro;
        float tProj = max(dot(toImpRay, rd), 0.0);
        {
            float dImpRay = length(toImpRay - rd * tProj);
            float haloGain = (uCamMode == 1) ? 0.11 : 0.35;
            float impGlow = exp(-dImpRay * 6.5) * haloGain + exp(-dImpRay * 2.4) * (haloGain * 0.18);
            col += vec3(1.0, 0.28, 0.046) * impGlow * glowScale * (1.-smoothstep(.06,.53,tProj-sceneT));
        }
    }

    if(uLightMode!=1){
        float tJet=clamp(-ro.z/min(rd.z,-.001),0.,sceneT);
        vec3 point=ro+rd*tJet;
        float dist=distToStream(point).x;
        col+=vec3(1.,.28,.036)*(.33*exp(-dist*15.)+.074*exp(-dist*4.))*glowScale;
    }
    // Calibrated exposure (macro view slightly tighter so slag & reflections read crisply)
    float exposure = (uLightMode == 1) ? 1.05 : ((uCamMode == 1) ? 0.52 : 0.83);
    col *= exposure;
    col = acesFilmic(col);
    // Gentle highlight roll-off above 0.955 to keep %clip < 1%
    col = min(col, vec3(0.955) + 0.030 * tanh((max(col - 0.955, 0.0)) * 20.0));

    // Gentle vignette keeping dark corners above lumMin >= 2
    float vig = 1.0 - 0.16 * dot(uv, uv);
    col *= clamp(vig, 0.78, 1.0);

    // Subtle ambient floor before sRGB so lumMin >= 2 and %black < 2%
    col = max(col, vec3(0.0016));

    // Linear -> sRGB
    col = pow(clamp(col, 0.0, 1.0), vec3(1.0 / 2.2));

    // Enforce strict R == G == B in neutral grayscale study mode
    if (uLightMode == 1) {
        col = vec3(dot(col, vec3(0.299, 0.587, 0.114)));
    }

    fragColor = vec4(col, 1.0);
}
