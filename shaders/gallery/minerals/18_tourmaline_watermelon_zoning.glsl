#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-minerals-lib-18-tourmaline-watermelon-zoning
// Study 18: Tourmaline Watermelon Zoning
// A polished transverse section and its longitudinal habit in bladed albite.
// uOpen raises the section and brightens the transmitted-light diffuser.
// Hash: David Hoskins. Smooth booleans and tetrahedral normal: Inigo Quilez.
// Filmic mapping: Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;

// Keep the authored phase at the 1.2-second hero frame across a three-second loop.
float loopAngle(float rate) {
    return 6.28318530718 * fract((uTime - 1.2) / 3.0) + 1.2 * rate;
}

uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265;
const float FAR = 18.0;

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }
mat2 rot2(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }

// Hash without sine (David Hoskins)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.zyx + 31.32);
    return fract((p.x + p.y) * p.z);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float vnoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    vec3 u = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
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
    float s = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise3(p);
        p = p * 2.03 + vec3(11.3, 7.7, 17.1);
        a *= 0.5;
    }
    return s;
}

// Quadratic smooth min/max (Inigo Quilez)
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-5);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// ----------------------------------------------------------------------
// Trigonal outline, subordinate faces and longitudinal growth grooves.
vec2 sdTourmalineCrossSection(vec2 q, float rad, float striaAmp) {
    const vec2 n0 = vec2( 0.0,       -1.0);
    const vec2 n1 = vec2( 0.8660254,  0.5);
    const vec2 n2 = vec2(-0.8660254,  0.5);
    // 3 secondary {11-20} prism bevel normals clipping the 3 corners slightly
    const vec2 m0 = vec2( 0.0,        1.0);
    const vec2 m1 = vec2(-0.8660254, -0.5);
    const vec2 m2 = vec2( 0.8660254, -0.5);

    float dTri = max(max(dot(q, n0), dot(q, n1)), dot(q, n2));
    float dBev = max(max(dot(q, m0), dot(q, m1)), dot(q, m2)) * 0.72;
    float dPoly = max(dTri, dBev);

    // Blend gently with circle for tourmaline's classic convex spherical-triangle sides
    float rCirc = length(q);
    float shapeR = mix(dPoly, rCirc, 0.40);
    float stria = 0.;
    if(striaAmp>0.){
        vec2 u=q/max(rCirc,.001);
        stria=striaAmp*(vnoise2(u*16.)+.52*vnoise2(u*43.)-.76);
    }
    float rNorm = shapeR / max(rad, 1e-4);
    float d = (shapeR - rad - stria) * 0.86;
    return vec2(d, rNorm);
}

// Hero Polished Basal Watermelon Tourmaline Slice local frame
vec3 toHeroLocal(vec3 p) {
    float open = sat(uOpen);
    vec3 c = vec3(0.37, 0.455, 0.22);
    vec3 q = p - c;
    q.xz = rot2(-0.19) * q.xz;
    q.yz = rot2(mix(0.155, 0.038, open)) * q.yz;
    return q;
}

vec2 mapHeroSlice(vec3 p) {
    vec3 q = toHeroLocal(p);
    float rad = 0.49;
    float halfT = 0.095;

    vec2 cs = sdTourmalineCrossSection(q.xy, rad, 0.0062);
    float dFace = abs(q.z) - halfT;
    float d = smax(cs.x, dFace, 0.0085);
    d = smax(d, -p.y, 0.006);

    float subMat = (dFace > cs.x - 0.0045) ? 1.0 : 1.5;
    return vec2(d, subMat);
}

vec3 toPrismLocal(vec3 p) {
    vec3 c = vec3(-0.87, 0.61, -0.12);
    vec3 q = p - c;
    q.xz = rot2(0.55) * q.xz;
    q.xy = rot2(0.105) * q.xy;
    q.yz = rot2(-0.08) * q.yz;
    return q;
}

vec2 mapCompanionPrism(vec3 p) {
    vec3 q = toPrismLocal(p);
    float rad = 0.182;
    float halfH = 0.52;

    vec2 cs = sdTourmalineCrossSection(q.xz, rad, 0.0038);
    float stepTop = 0.011 * smoothstep(-0.001, 0.011, q.x - 0.35 * q.z);
    float dEnds = max(q.y - (halfH - stepTop), -q.y - halfH);

    float slope=max(-q.z,.8660254*abs(q.x)+.5*q.z);
    float dCrown=(q.y-halfH+.074)*.8+(max(slope,-.79*min(-q.z,-.8660254*abs(q.x)+.5*q.z))-.177)*.52;
    float d = smax(cs.x, max(dEnds, dCrown), 0.0075);
    d = smax(d, -p.y, 0.006);

    float subMat = (dEnds > cs.x - 0.0045 || dCrown > cs.x - 0.0045) ? 2.0 : 2.5;
    return vec2(d, subMat);
}

// Three sprays of tabular albite set into a fractured pedestal.
float spray(vec3 q,float turn,float lean){
    q.xz=rot2(turn)*q.xz;
    float best=1.;
    for(int i=0;i<7;++i){
        float k=float(i)-3.;
        float h=hash12(vec2(k,turn));
        vec3 a=q;
        a.xy=rot2(lean+.16*k+.13*h)*a.xy;
        a.x-=.023*k;
        a.z+=.062*(h-.5);
        a.yz=rot2(.42*h-.18)*a.yz;
        vec3 f=abs(a)-vec3(.012+.014*h,.117+.145*h,.042+.057*hash12(vec2(k,lean)));
        best=min(best,max(max(f.x,max(f.y,f.z)),.82*f.y+.55*f.z+.012));
    }
    return best;
}
float mapMatrix(vec3 p){
    vec3 q=p-vec3(-.863,.069,-.12);
    float b=length(q)-.60;
    if(b>.18) return b;
    float breakage=(vnoise3(p*12.)-.5)*.106+(vnoise3(p*43.)-.5)*.032;
    float env=max(length(q*vec3(.81,1.61,1.))-.256,abs(q.z*.66+q.x*.58)-.218);
    float d=(env+breakage)*.54;
    d=min(d,spray(q-vec3(.174,.015,.105),.51,-.48));
    d=min(d,spray(q-vec3(-.151,.024,.087),-.68,.48));
    d=min(d,spray(q-vec3(.018,-.012,.188),1.27,.28));
    return max(d,-p.y);
}

vec2 mapScene(vec3 p) {
    float bound = length(p - vec3(-0.18, 0.50, 0.0)) - 1.68;
    if (bound > 0.95) return vec2(bound, 1.0);

    vec2 hHero  = mapHeroSlice(p);
    vec2 hPrism = mapCompanionPrism(p);
    float dMat  = mapMatrix(p);

    vec2 best = hHero;
    if (hPrism.x < best.x) best = hPrism;
    if (dMat < best.x) best = vec2(dMat, 3.0);
    return best;
}

float mapDist(vec3 p) {
    return mapScene(p).x;
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez)
vec3 calcNormal(vec3 p, float t) {
    float e = max(0.00048, 0.00026 * t);
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

vec2 trace(vec3 ro, vec3 rd, float maxT) {
    float t = 0.02;
    float tPrev = t;
    for (int i = 0; i < 168; i++) {
        vec3 p = ro + rd * t;
        vec2 h = mapScene(p);
        float hitEps = max(0.00036, 0.00020 * t);
        if (h.x < hitEps) {
            if (h.x < 0.0 && i > 0) {
                float a = tPrev, b = t;
                for (int j = 0; j < 5; j++) {
                    float m = 0.5 * (a + b);
                    if (mapDist(ro + rd * m) < 0.0) b = m;
                    else a = m;
                }
                t = 0.5 * (a + b);
                h = mapScene(ro + rd * t);
            }
            return vec2(t, h.y);
        }
        tPrev = t;
        t += clamp(h.x * 0.55, 0.00012, 0.24);
        if (t > maxT) break;
    }
    return vec2(maxT, -1.0);
}

float softShadow(vec3 p, vec3 l, float maxT) {
    float t = 0.025;
    float res = 1.0;
    for (int i = 0; i < 52; i++) {
        float h = mapDist(p + l * t);
        if (h < 0.001) return 0.06;
        res = min(res, clamp(8.0 * h / t, 0.06, 1.0));
        t += clamp(h * 0.68, 0.012, 0.14);
        if (t > maxT) break;
    }
    return res;
}

float calcAO(vec3 p, vec3 n) {
    float ao = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.018 * float(i * i);
        float d = mapDist(p + n * h);
        ao -= max(0.0, h - d) / max(h, 1e-4) * (0.24 / float(i));
    }
    return clamp(ao, 0.14, 1.0);
}

float inspectSweep() {
    return 0.60 * sin(loopAngle(1.18));
}

void getLightRig(vec3 p, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    float sw = inspectSweep();
    if (uLightMode == 1) {
        keyDir  = normalize(vec3(-2.0 + 1.0 * sw, 3.1, 2.3) - p * 0.12);
        keyCol  = vec3(1.32);
        fillDir = normalize(vec3(2.8, 1.7, 0.9));
        fillCol = vec3(0.32);
        rimDir  = normalize(vec3(-0.3, 1.8, -3.2));
        rimCol  = vec3(0.55);
    } else if (uLightMode == 2) {
        keyDir  = normalize(vec3(-3.7, 0.85, 1.15 + 0.7 * sw));
        keyCol  = vec3(1.78, 1.66, 1.50);
        fillDir = normalize(vec3(2.5, 1.2, 1.2));
        fillCol = vec3(0.18, 0.21, 0.24);
        rimDir  = normalize(vec3(1.1, 1.1, -2.9));
        rimCol  = vec3(0.48, 0.54, 0.60);
    } else if (uLightMode == 3) {
        keyDir  = normalize(vec3(0.25 + 0.65 * sw, 1.15, -3.6));
        keyCol  = vec3(2.25, 2.15, 2.00);
        fillDir = normalize(vec3(-1.4, 1.9, 2.6));
        fillCol = vec3(0.18, 0.21, 0.25);
        rimDir  = normalize(vec3(1.8, 1.3, -2.5));
        rimCol  = vec3(1.45, 1.50, 1.56);
    } else {
        keyDir  = normalize(vec3(-1.6 + 1.30 * sw, 2.95, 2.25 - 0.55 * sw) - p * 0.12);
        keyCol  = vec3(1.40, 1.36, 1.28);
        fillDir = normalize(vec3(2.9, 1.7, 0.8));
        fillCol = vec3(0.26, 0.30, 0.36);
        rimDir  = normalize(vec3(0.35 - 0.45 * sw, 1.60, -3.2));
        rimCol  = vec3(1.22, 1.25, 1.30);
    }
}

vec3 studioSky(vec3 d, vec3 p, float rough) {
    float neutral = (uLightMode == 1) ? 1.0 : 0.0;
    float sw = inspectSweep();

    vec3 lowCol  = mix(vec3(0.022, 0.025, 0.030), vec3(0.030), neutral);
    vec3 highCol = mix(vec3(0.20, 0.22, 0.25), vec3(0.22), neutral);
    vec3 c = mix(lowCol, highCol, smoothstep(-0.22, 0.85, d.y));

    vec3 a = normalize(d + vec3(0.04 * p.x, 0.02 * p.y, 0.04 * p.z));
    vec2 uv = a.xz / max(0.16, a.y);
    float blur = 0.024 + rough * 0.78;
    float above = smoothstep(0.02, 0.18, a.y);

    float keyPanel = 1.0 - smoothstep(-blur, blur, max(abs(uv.x + 0.42 - 0.42 * sw) - 0.42, abs(uv.y + 0.22) - 0.56));
    float rimStrip = 1.0 - smoothstep(-blur, blur, max(abs(uv.x - 1.10) - 0.14, abs(uv.y - 0.20) - 1.35));
    float negFlag  = 1.0 - smoothstep(-blur, blur, max(abs(uv.x - 0.20) - 0.24, abs(uv.y + 0.12) - 1.08));

    vec3 backDir = normalize(vec3(0.20 + 0.20 * sw, 0.22, -1.0));
    float backBox = pow(max(dot(a, backDir), 0.0), (uLightMode == 3) ? 3.0 : 5.5);
    float backGain = (uLightMode == 3) ? 4.2 : (1.15 + 0.55 * sat(uOpen));

    vec3 keyCol = mix(vec3(2.60, 2.52, 2.40), vec3(2.15), neutral);
    vec3 rimCol = mix(vec3(1.55, 1.68, 1.85), vec3(1.58), neutral);
    vec3 bCol   = mix(vec3(1.18, 1.15, 1.10), vec3(1.05), neutral);

    if (uLightMode == 2) { keyPanel *= 0.24; backGain *= 0.65; }
    else if (uLightMode == 3) { keyPanel *= 0.16; rimStrip *= 2.1; }

    float flagAtten = 1.0 - 0.84 * negFlag * above;
    return c * flagAtten + above * (keyCol * keyPanel + rimCol * rimStrip) + bCol * backBox * backGain;
}

float ggxSpec(vec3 n, vec3 v, vec3 l, float rough) {
    vec3 h = normalize(v + l);
    float ndl = max(dot(n, l), 0.0);
    float ndv = max(dot(n, v), 0.01);
    float ndh = max(dot(n, h), 0.0);
    float r = max(rough, 0.025);
    float r2 = r * r;
    float a2 = max(0.001, r2 * r2);
    float denom = PI * sq(ndh * ndh * (a2 - 1.0) + 1.0);
    return min(10.0, (a2 / max(denom, 1e-5)) * ndl / max(4.0 * (ndl + 0.10) * (ndv + 0.10), 1e-4));
}

float orenNayar(vec3 n, vec3 v, vec3 l, float rough) {
    float ndl = max(dot(n, l), 0.0);
    float ndv = max(dot(n, v), 0.001);
    float s2 = rough * rough;
    float A = 1.0 - 0.5 * (s2 / (s2 + 0.33));
    float B = 0.45 * (s2 / (s2 + 0.09));
    vec3 vp = normalize(v - n * ndv + vec3(1e-5));
    vec3 lp = normalize(l - n * ndl + vec3(1e-5));
    float cosPhi = max(0.0, dot(vp, lp));
    float sinA = sqrt(max(0.0, 1.0 - ndl * ndl));
    float sinB = sqrt(max(0.0, 1.0 - ndv * ndv));
    float alpha = max(sinA, sinB);
    float tanBeta = min(sinA / max(ndl, 0.05), sinB / max(ndv, 0.05));
    return ndl * (A + B * cosPhi * alpha * tanBeta);
}

// ----------------------------------------------------------------------
// Successive growth episodes have unequal advance on the three major faces.
float band(float x,float w){return exp(-sq(x/w));}
vec3 absorption(vec2 xy,float z,float rad){
    vec2 q=xy/rad;
    float outer=sdTourmalineCrossSection(q,1.,0.).y;
    float n=vnoise2(q*5.+z*.32);
    float f=vnoise2(q*29.);
    vec2 shift=vec2(.086,-.052)*(1.-smoothstep(.36,1.,outer));
    float r=sdTourmalineCrossSection(q-shift,1.,0.).y+.024*(n-.5)+.009*(f-.5)+z*.036;
    float pulses=.66*band(r-.263,.025)+.24*band(r-.298,.006)+.55*band(r-.478,.011)
                +.46*band(r-.513,.004)+.35*band(r-.59,.016);
    float load=.33+.55*n+.32*f+.32*band(r-.39,.16)+pulses;
    vec3 rose=vec3(2.35,14.2,8.45)*load;
    vec3 a=mix(rose,vec3(.85,1.45,2.6),smoothstep(.59,.69,r+.056*n));
    a=mix(a,vec3(4.6,3.,12.),smoothstep(.688,.75,r));
    float stripe=.48*band(r-.818,.009)+.7*band(r-.931,.012);
    vec3 skin=vec3(21.,5.4,12.2)*(.58+.79*n+.31*f+stripe+.95*smoothstep(.835,1.,r));
    return mix(a,skin,smoothstep(.723,.839,r));
}
// A thin, terminating fissure in local coordinates, with smaller en echelon tips.
vec2 feather(vec2 p,float angle,float len,float seed){
    vec2 q=rot2(angle)*p;
    float x=q.x;
    float y=q.y+.023*vnoise2(vec2(10.*x,seed))+.009*vnoise2(vec2(55.*x,seed))+.003*vnoise2(vec2(176.*x,seed));
    float mask=(1.-smoothstep(.42*len,len,abs(x)))*(.25+.93*vnoise2(vec2(x*32.,seed)));
    float dust=vnoise2(q*vec2(56.,187.)+seed);
    float tip=y-.31*abs(x-.03)+.015;
    float cut=band(y,.0012)+.48*band(tip,.0016)*band(x-.03,.092);
    float cloud=band(y,.022)*(smoothstep(.49,.85,dust)+.3*band(y,.007));
    float sliver=vnoise2(vec2(212.*(q.x+.74*y),y*44.)+seed);
    cloud+=.96*band(y+.009,.016)*smoothstep(.57,.92,sliver);
    return mask*vec2(cut+cloud,band(y+.002,.0017)+.52*cloud)*(.33+.95*dust);
}
vec3 shadeBenchSimple(vec3 p, vec3 rd) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLightRig(p, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    float grain=vnoise2(p.xz*345.);
    float slate=fbm3(vec3(p.xz*5.,1.7));
    vec3 baseCol=vec3(.042,.048,.053)*(.42+.84*slate+.27*grain);
    float pool=.35+.76*exp(-.42*dot(p.xz,p.xz));
    float raySh = softShadow(p + vec3(0.0, 0.010, 0.0), keyDir, 3.6);
    float ao=smoothstep(.0,.135,max(0.,mapDist(p+vec3(0,.002,0))));
    float under=length((p.xz-vec2(-.863,-.12))*vec2(.83,1.));
    ao*=smoothstep(.22,.39,under);
    float sh=(.19+.81*raySh)*(.19+.81*ao);
    vec3 col=baseCol*sh*pool;
    // Rear light projected through the tilted slab onto the bench.
    vec3 d=normalize(vec3(-.38+.55*inspectSweep(),1.55,-.87));
    vec3 a=toHeroLocal(p), b=toHeroLocal(p+d)-a;
    float t=-a.z/b.z;
    if(t>0. && t<1.6){
        vec2 xy=a.xy+b.xy*t;
        float r=sdTourmalineCrossSection(xy,.49,0.).y;
        float pen=.09+.28*t;
        vec3 tint=mix(vec3(.91,.075,.19),vec3(.05,.52,.22),smoothstep(.62-pen,.72+pen,r));
        col+=tint*(1.-smoothstep(.87-pen,1.05+pen,r))*exp(-2.3*t)*.18*ao*(uLightMode==3?2.:1.);
    }
    return mix(col,vec3(.016,.019,.025),smoothstep(2.,7.,length(p.xz)));
}

// ----------------------------------------------------------------------
// True 3D Glass-Clear Refractive Tourmaline Raymarch (n = 1.63)
// ----------------------------------------------------------------------
vec3 shadeTourmalineGem(vec3 pEntry, vec3 nEntry, vec3 rd, float matId) {
    vec3 v = -rd;
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLightRig(pEntry, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    bool isHero    = (matId < 1.8);
    bool isPolFace = (abs(matId - 1.0) < 0.25 || abs(matId - 2.0) < 0.25);

    vec3 nSurf = nEntry;
    float surfRough = isPolFace ? 0.028 : 0.115;
    if (!isPolFace) {
        vec3 qLoc = isHero ? toHeroLocal(pEntry) : toPrismLocal(pEntry);
        float cAxis = isHero ? qLoc.z : qLoc.y;
        vec2 crossP = isHero ? qLoc.xy : qLoc.xz;
        float striaMic = (vnoise2(vec2(atan(crossP.y, crossP.x + 1e-7) * 58.0, cAxis * 2.5)) - 0.5) * 0.042;
        nSurf = normalize(nEntry + cross(nEntry, vec3(0.0, 1.0, 0.01)) * striaMic);
    }

    // Vitreous dielectric Fresnel (Tourmaline n = 1.63 -> F0 = 0.057)
    float cosI = sat(dot(nSurf, v));
    float F = 0.057 + 0.943 * pow(max(1.0 - cosI, 1e-5), 5.0);

    vec3 refl = reflect(rd, nSurf);
    float sh = softShadow(pEntry + nEntry * 0.014, keyDir, 3.0);
    vec3 envRefl = studioSky(refl, pEntry, surfRough) * (0.60 + 0.40 * sh);
    if(isHero && !isPolFace) envRefl*=vec3(.18,.29,.23);
    if(!isHero){
        vec3 q=toPrismLocal(pEntry);
        float seam=q.y-.075+.33*q.x+.021*vnoise2(q.xy*22.);
        float axial=vnoise2(vec2(atan(q.z,q.x+.00001)*16.,q.y*1.9));
        envRefl+=vec3(.23,.39,.33)*band(seam,.004)*axial;
    }
    float specKey  = ggxSpec(nSurf, v, keyDir, surfRough) * sh;
    float specFill = ggxSpec(nSurf, v, fillDir, surfRough + 0.07);
    float specRim  = ggxSpec(nSurf, v, rimDir, surfRough + 0.03);
    vec3 directSpec = keyCol * specKey * 1.15 + fillCol * specFill * 0.30 + rimCol * specRim * (uLightMode == 3 ? 1.65 : 0.65);
    vec3 exteriorRefl = envRefl * 0.96 + directSpec;

    // Snell's Law Refraction into Tourmaline (1 / 1.63)
    vec3 inRd = refract(rd, nSurf, 1.0 / 1.63);
    if (dot(inRd, inRd) < 0.01) inRd = rd;
    inRd = normalize(inRd);

    // Glass-clear Beer-Lambert integration through crystal thickness
    vec3 transmittance = vec3(1.0);
    vec3 internalLight = vec3(0.0);
    float clarBoost = mix(1.0, 0.82, sat(uOpen));

    vec3 pCur = pEntry + inRd * 0.005;
    float dt = isHero ? 0.010 : 0.019;
    vec3 start= isHero?toHeroLocal(pEntry):toPrismLocal(pEntry).xzy;
    vec3 axis= (isHero?toHeroLocal(pEntry+inRd):toPrismLocal(pEntry+inRd).xzy)-start;
    float rad=isHero?.49:.182;
    bool exited = false;
    vec3 pExit = pCur;

    float prevD=0.;
    for (int i = 0; i < 28; i++) {
        vec2 sdCheck = isHero ? mapHeroSlice(pCur) : mapCompanionPrism(pCur);
        if (sdCheck.x > 0. && i > 0) {
            exited = true;
            float over=sdCheck.x/max(.000001,sdCheck.x-prevD);
            pExit = pCur - inRd*dt*over;
            break;
        }

        prevD=sdCheck.x;
        vec3 q=start+axis*(.005+float(i)*dt);
        vec3 sig=absorption(q.xy,q.z,rad);
        if(!isHero) sig=mix(sig,vec3(13.,4.8,8.),.54)*.79;
        float pleo=1.+.36*(1.-abs(axis.z));
        vec3 att=exp(-sig*dt*pleo*clarBoost);
        internalLight+=transmittance*(1.-att)*vec3(.012,.009,.012);
        transmittance*=att;
        if(max(transmittance.r,max(transmittance.g,transmittance.b))<.015)break;
        pCur += inRd * dt;
    }

    vec3 beyond = vec3(0.0);
    if (max(transmittance.r, max(transmittance.g, transmittance.b)) >= 0.015) {
        if (!exited) pExit = pCur;
        vec3 nBack = -calcNormal(pExit, 1.0);
        float cosB = sat(dot(-inRd, nBack));
        float Fback = 0.057 + 0.943 * pow(max(1.0 - cosB, 1e-5), 5.0);
        vec3 outRd=refract(inRd,nBack,1.63);
        vec3 bounce=reflect(inRd,nBack);
        vec3 tir=studioSky(bounce,pExit,.08)*.19+vec3(.025,.046,.03);
        // Smooth finite diffuser across the bench horizon, with occlusion at the foot.
        float height=smoothstep(-.08,.64,pExit.y);
        float incidence=smoothstep(-.72,.15,outRd.y);
        vec3 lamp=studioSky(outRd,pExit,.13);
        vec3 passLight=lamp*(.39+.64*height+.31*incidence);
        float escape=smoothstep(.77,.86,cosB);
        beyond=mix(tir,passLight,(1.-Fback)*escape);
        if(!isHero){
            float h=smoothstep(.14,1.18,pEntry.y);
            vec3 local=toPrismLocal(pEntry);
            float u=atan(local.z,local.x+.00001);
            float channels=vnoise2(vec2(u*34.,local.y*2.4));
            float front=local.y+.17*local.x+.012*channels;
            h*=.58+.67*channels+.3*band(front-.23,.046)-.32*band(front-.255,.008);
            beyond=mix(vec3(.18,.29,.21),vec3(.94,1.35,1.29),h)*(.65+.35*escape);
        }
    }

    vec3 transmitted = internalLight + transmittance * beyond;
    if(isHero){
        vec2 a=(start+.039*axis).xy;
        vec2 b=(start+.127*axis).xy;
        vec2 veil=feather(a-vec2(-.18,.14),.91,.30,12.)+feather(b-vec2(.22,-.17),-.73,.26,23.)
                +feather(a-vec2(.32,.14),1.23,.22,7.)+feather(b-vec2(-.29,-.14),.45,.16,1.);
        // Secondary healed planes collect small reflective fluid inclusions.
        for(int k=0;k<12;k++){
            float id=float(k)+4.;
            vec2 uv=(start+axis*(.018+.14*hash12(vec2(id,7.)))).xy;
            vec2 site=vec2(hash12(vec2(id,2.)),hash12(vec2(id,1.)))-.5;
            veil+=.62*feather(uv-site,3.*hash12(vec2(id,3.)),.055+.12*hash12(site),id);
        }
        vec2 q=a/.49;
        float r=sdTourmalineCrossSection(q-vec2(.047,-.036),1.,0.).y+.013*vnoise2(q*21.);
        float grit=vnoise2(a*282.);
        float web=vnoise2(b*41.)*.56+.44*vnoise2(b*121.);
        float bubbles=smoothstep(.62,.86,web)*smoothstep(.55,.87,grit)
                     *(.09+.95*smoothstep(.025,.34,veil.x+veil.y)+.26*band(r-.69,.057));
        float seams=band(r-.506,.004)+band(r-.449,.0025)+band(r-.776,.003)+band(r-.812,.005);
        transmitted*=exp(-1.9*veil.y-.49*seams*(.18+web)-.36*(web-.5));
        transmitted+=sqrt(transmittance)*(.74*bubbles+.085*seams*grit);
        // Narrow front reflection from the edge of a vertical card.
        vec3 specRay=reflect(rd,nEntry);
        float sheen=smoothstep(.24,.34,-specRay.x+.18*specRay.y+.15*inspectSweep());
        transmitted+=vec3(.019,.021,.023)*sheen*smoothstep(.05,.87,pEntry.y);

        transmitted+=veil.x*(.19+.67*band(inspectSweep()-.26,.37))*sqrt(transmittance);
    }
    vec3 col = mix(transmitted, exteriorRefl, F) + directSpec * 0.30;
    return max(col, vec3(0.0));
}

// Shade Pale Pegmatite Albite / Cleavelandite Matrix Base (matId == 3.0)
vec3 shadeMatrix(vec3 p, vec3 n, vec3 rd) {
    vec3 v = -rd;
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLightRig(p, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    float sh = softShadow(p + n * 0.014, keyDir, 3.2);
    float ao = calcAO(p, n);

    float f1 = fbm3(p * 11.5 + vec3(2.1, 4.7, 1.3));
    float bladeStri = 0.5 + 0.5 * sin(p.x * 46.0 + p.z * 32.0 + 3.0 * f1);
    float f2 = vnoise3(p * 64.0);
    float lepi = smoothstep(0.60, 0.84, fbm3(p * 18.0 + vec3(8.3, 1.9, 5.4)));
    float micaSpark = pow(sat(vnoise3(p * 135.0 + vec3(3.1, 7.2, 4.8))), 6.0) * (0.35 + 0.65 * lepi);

    vec3 nRock = normalize(n + vec3(
        vnoise3(p * 54.0 + vec3(1.0, 0.0, 0.0)) - 0.5,
        vnoise3(p * 54.0 + vec3(0.0, 1.0, 0.0)) - 0.5,
        vnoise3(p * 54.0 + vec3(0.0, 0.0, 1.0)) - 0.5
    ) * 0.24 + vec3(bladeStri - 0.5, 0.0, 0.5 - bladeStri) * 0.08);

    vec3 albedo = mix(vec3(0.40, 0.39, 0.37), vec3(0.65, 0.63, 0.59), f1 * 0.72 + 0.28 * bladeStri);
    albedo = mix(albedo, vec3(0.42, 0.20, 0.38), 0.44 * lepi);
    albedo *= (0.86 + 0.24 * f2);

    if (uLightMode == 1) {
        float l = dot(albedo, vec3(0.2126, 0.7152, 0.0722));
        albedo = vec3(sat(0.14 + l * 1.05));
    }

    float diff = orenNayar(nRock, v, keyDir, 0.76) * sh;
    float ndf = max(dot(nRock, fillDir) * 0.5 + 0.5, 0.0);
    float ndr = max(dot(nRock, rimDir), 0.0);
    vec3 hemi = (uLightMode == 1) ? vec3(0.075) : vec3(0.075, 0.078, 0.084);
    if (uLightMode == 3) hemi *= 0.46;

    float spec = ggxSpec(nRock, v, keyDir, 0.34) * sh * 0.075 + ggxSpec(nRock, v, keyDir, 0.09) * sh * micaSpark * 0.85;
    vec3 micaTint = (uLightMode == 1) ? vec3(0.80) : mix(vec3(0.95), vec3(0.92, 0.70, 0.96), lepi);
    vec3 col = ao * ao * albedo * .69 * (keyCol * diff + fillCol * ndf * 0.48 + rimCol * ndr * 0.34 + hemi) + keyCol * micaTint * spec;
    return max(col, vec3(0.0));
}

// Krzysztof Narkowicz ACES filmic curve
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return sat((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)));
}

vec3 render(vec2 offset) {
    vec3 eye, at;
    float focal;
    float camSway = sin(loopAngle(0.0));
    if (uCamMode == 1) {
        // ~2.5x gemological macro framing the deep rubellite crimson core, crystal-clear achroite collar,
        eye   = vec3(0.63 + 0.15 * camSway, 0.72, 1.54);
        at    = vec3(0.475, 0.50, 0.22);
        focal = 3.12;
    } else {
        // Hero 3/4 museum view showcasing the grounded glowing watermelon slice & striated companion prism
        eye   = vec3(0.39 + 0.32 * camSway, 1.27 + .14*cos(loopAngle(0.)), 2.67);
        at    = vec3(-0.034, 0.50, 0.02);
        focal = 2.93;
    }

    vec3 fwd = normalize(at - eye);
    vec3 right = normalize(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);

    float scale = max(1.0, min(uResolution.y, uResolution.x * 0.75));
    vec2 uv = (2.0 * (gl_FragCoord.xy + offset) - uResolution) / scale;
    vec3 rd = normalize(focal * fwd + uv.x * right + uv.y * up);

    float groundT = (rd.y < -0.001) ? min(FAR, -eye.y / rd.y) : FAR;
    vec2 hit = trace(eye, rd, groundT);

    if (hit.y < 0.0) {
        if (groundT >= FAR) {
            return vec3(.016,.019,.025);
        }
        return shadeBenchSimple(eye + rd * groundT, rd);
    }

    vec3 p = eye + rd * hit.x;
    vec3 n = calcNormal(p, hit.x);
    if (abs(hit.y - 3.0) < 0.25) {
        return shadeMatrix(p, n, rd);
    }
    return shadeTourmalineGem(p, n, rd, hit.y);
}

void main() {
    // 2x rotated-grid supersampling
    vec3 c0 = render(vec2(-0.24, 0.18));
    vec3 c1 = render(vec2( 0.24,-0.18));
    vec3 linear = max(vec3(0.0), 0.5 * (c0 + c1));
    float expScale = (uCamMode == 1) ? 0.94 : ((uLightMode == 3) ? 0.86 : 0.96);
    vec3 mapped = acesToneMap(linear * expScale);
    if (uLightMode == 1) {
        float g = dot(mapped, vec3(0.2126, 0.7152, 0.0722));
        mapped = vec3(g);
    }
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    fragColor = vec4(sat(srgb), 1.0);
}
