#version 300 es
// Summoning circle ascension pillar | original study and provenance
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx-animated-lib-10-summoning-circle-ascension-pillar
// David Hoskins hash, Krzysztof Narkowicz ACES fit, Inigo Quilez SDF primitives.
// See THIRD_PARTY_NOTICES.md. Original non-bundled look reference: Seedream v4.5.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// ============================================================================
// Math & Procedural Utilities (including Seamless Periodic fBM)
// ============================================================================

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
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
    mat2 m = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = m * p * 2.03 + 17.1;
        a *= 0.5;
    }
    return v;
}

// Tileable 2D value noise with exact integer period -> bit-exact seamless 3.0s animation
float vnoisePeriodic(vec2 p, vec2 period) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    vec2 i00 = mod(i, period);
    vec2 i10 = mod(i + vec2(1.0, 0.0), period);
    vec2 i01 = mod(i + vec2(0.0, 1.0), period);
    vec2 i11 = mod(i + vec2(1.0, 1.0), period);
    float a = hash12(i00);
    float b = hash12(i10);
    float c = hash12(i01);
    float d = hash12(i11);
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// 4-octave tileable fBM: shifting p by phase * period is 100% seamless across all octaves
float fbmPeriodic(vec2 p, vec2 period) {
    float v = 0.0;
    float a = 0.52;
    for (int i = 0; i < 4; i++) {
        v += a * vnoisePeriodic(p, period);
        p = p * 2.0 + vec2(3.7, 5.1);
        period *= 2.0;
        a *= 0.5;
    }
    return v;
}

// ============================================================================
// 2D Geometric SDF Primitives for Arcane Summoning Circle & Floating Sigils
// ============================================================================

float sdRing(float r, float rad, float halfW) {
    return abs(r - rad) - halfW;
}

float sdBox2(vec2 p, vec2 b) {
    vec2 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
}

float sdEqTriangle(vec2 p, float r) {
    const float k = 1.73205080757;
    p.x = abs(p.x) - r;
    p.y = p.y + r / k;
    if (p.x + k * p.y > 0.0) p = vec2(p.x - k * p.y, -k * p.x - p.y) * 0.5;
    p.x -= clamp(p.x, -2.0 * r, 0.0);
    return -length(p) * sign(p.y);
}


float fall(float a,float b,float x){return 1.-smoothstep(b,a,x);}
float footprint;
float lineMask(float d,float w){
    float a=max(.001,footprint);
    return (1.-smoothstep(max(w-a,0.),w+a,abs(d)))*min(1.,2.*w/(w+a));
}
float lineGlow(float d,float w,float halo){
    return lineMask(d,w)+.37*exp(-abs(d)/halo);
}
vec3 stoneFloorPattern(vec2 p) {
    float r = length(p);
    float th = atan(p.y, p.x);

    float ringIdx = floor(r * 1.45);
    float ringF = fract(r * 1.45);
    float segCount = max(6.0, floor(6.0 + ringIdx * 5.0));
    float segShift = hash11(ringIdx * 13.7 + 1.3) * TAU;
    float thS = mod(th + segShift, TAU);
    float segF = fract(thS / TAU * segCount);
    float segIdx = floor(thS / TAU * segCount);

    float nWarp = (vnoise2(p * 3.5) - 0.5) * 0.055;
    float dRing = min(ringF, 1.0 - ringF) / 1.45;
    float dSeg = min(segF, 1.0 - segF) * (TAU * max(r, 0.25) / segCount);
    float seamDist = min(dRing, dSeg) + nWarp * 0.28;

    float crackN = abs(fbm2(p * 2.8 + vec2(3.1, 7.4)) - 0.5);
    float crack = .32*fall(0.020, 0.003, crackN) * smoothstep(0.35, 1.4, r);

    float mortar = fall(0.028, 0.004, seamDist);
    float bevel = smoothstep(0.004, 0.052, seamDist);
    float id = hash12(vec2(ringIdx, segIdx));

    float h = bevel * (0.80 + 0.20 * id) - crack * 0.25;
    return vec3(clamp(h, 0.0, 1.0), max(mortar, crack * 0.72), id);
}

// ============================================================================
// Arcane Summoning Circle Inscribed on Floor (y = 0)
// ============================================================================

vec3 evaluateSummoningCircle(vec2 p, float phase) {
    float ang = phase * TAU;
    float r = length(p);
    float gold = 0.0;
    float cyan = 0.0;
    float groove = 0.0;

    // Seamless outward radial ignition pulse over 3.0s
    float pulseR = fract(phase) * 3.55;
    float pulseEnv = sin(phase * PI);
    float dPulse = (r - pulseR) * 4.2;
    float pulseWave = exp(-(dPulse * dPulse)) * pulseEnv;
    float breathe = 0.90 + 0.10 * sin(ang * 2.0);

    // Zone 1: Focused Central Pillar Impact Pool & Inner Golden Double Ring
    float coreCyan = exp(-r * r * 14.0) * (1.15 + 0.20 * sin(ang * 2.0));
    float coreGold = exp(-r * r * 6.5) * (0.65 + 0.15 * sin(ang));
    cyan += coreCyan;
    gold += coreGold;

    vec2 pInner = rot2(ang * 0.25) * p;
    float rInner1 = sdRing(r, 0.44, 0.009);
    float rInner2 = sdRing(r, 0.52, 0.012);
    gold += lineGlow(rInner1, 0.012, 0.032) * 0.95 + lineGlow(rInner2, 0.014, 0.040) * 1.05;
    groove = max(groove, max(lineMask(rInner1, 0.016), lineMask(rInner2, 0.018)));

    float thIn = atan(pInner.y, pInner.x);
    float spokeA = abs(fract(thIn / TAU * 16.0 + 0.5) - 0.5) * (TAU * max(r, 0.1) / 16.0);
    float spokeMask = smoothstep(0.26, 0.30, r) * fall(0.46, 0.43, r);
    gold += lineMask(spokeA, 0.009) * spokeMask * 0.78;

    // Zone 2: Inner Electric-Cyan 8-Pointed Octagram Star (+ang/4)
    vec2 pStar = rot2(ang * 0.25) * p;
    vec2 pStar45 = rot2(PI * 0.25) * pStar;
    float octOuter = min(abs(sdBox2(pStar, vec2(0.84))), abs(sdBox2(pStar45, vec2(0.84))));
    float octInner = min(abs(sdBox2(pStar, vec2(0.76))), abs(sdBox2(pStar45, vec2(0.76))));

    float cyanStar = lineGlow(octOuter, 0.014, 0.048) * 1.25
                   + lineGlow(octInner, 0.009, 0.026) * 0.65;

    float thOct = atan(pStar.y, pStar.x);
    float octSector = mod(thOct + PI / 8.0, PI / 4.0) - PI / 8.0;
    vec2 pOctTip = vec2(cos(octSector), sin(octSector)) * r;
    float tipDot = length(pOctTip - vec2(1.188, 0.0));
    cyanStar += fall(0.048, 0.012, tipDot) * 1.35 + exp(-tipDot * 18.0) * 0.45;

    float rMid0 = sdRing(r, 0.72, 0.010);
    gold += lineGlow(rMid0, 0.013, 0.036) * 0.95;
    cyan += cyanStar * (1.0 + 0.38 * pulseWave);
    groove = max(groove, lineMask(octOuter, 0.020));

    // Zone 3: Mid Fiery-Gold Ring + 4 Cardinal Cyan Seal Medallions (-ang/4)
    vec2 pMid = rot2(-ang * 0.25) * p;
    float rBand1 = sdRing(r, 1.24, 0.011);
    float rBand2 = sdRing(r, 1.33, 0.008);
    float rBand3 = sdRing(r, 1.88, 0.012);
    float rBand4 = sdRing(r, 1.97, 0.016);
    gold += lineGlow(rBand1, 0.014, 0.042)
          + lineGlow(rBand2, 0.010, 0.026) * 0.72
          + lineGlow(rBand3, 0.014, 0.042)
          + lineGlow(rBand4, 0.018, 0.058) * 1.25;
    groove = max(groove, max(lineMask(rBand1, 0.018), lineMask(rBand4, 0.022)));

    float thMid = atan(pMid.y, pMid.x);
    float qSector = mod(thMid + PI * 0.25, PI * 0.5) - PI * 0.25;
    vec2 pMed = vec2(cos(qSector), sin(qSector)) * r - vec2(1.60, 0.0);
    float dMed = length(pMed);

    float medOuter = sdRing(dMed, 0.24, 0.010);
    float medInner = sdRing(dMed, 0.16, 0.007);
    float medCross = min(abs(pMed.x), abs(pMed.y));
    float medBox = abs(sdBox2(rot2(PI * 0.25) * pMed, vec2(0.115)));
    float medGlow = lineGlow(medOuter, 0.013, 0.042) * 1.25
                  + lineGlow(medInner, 0.010, 0.028) * 0.90
                  + lineMask(medBox, 0.009) * 0.90
                  + lineMask(medCross, 0.008) * fall(0.24, 0.22, dMed) * 0.75
                  + fall(0.042, 0.010, dMed) * 1.15;
    cyan += medGlow * (1.0 + 0.45 * pulseWave);
    groove = max(groove, lineMask(medOuter, 0.018));

    float outsideMed = smoothstep(0.25, 0.30, dMed);
    float bigOct = min(abs(sdBox2(pMid, vec2(1.38))), abs(sdBox2(rot2(PI * 0.25) * pMid, vec2(1.38))));
    float bandMask = smoothstep(1.23, 1.28, r) * fall(1.96, 1.90, r);
    gold += lineGlow(bigOct, 0.011, 0.030) * bandMask * outsideMed * 0.95;

    float runeAng = fract(thMid / TAU * 48.0);
    float runeId = floor(thMid / TAU * 48.0);
    float runeOn = step(0.18, hash11(mod(runeId,12.0) * 19.3 + 4.1));
    float runeDash = smoothstep(0.12, 0.24, runeAng) * fall(0.88, 0.76, runeAng);
    float runeBand = fall(0.042, 0.014, abs(r - 1.285));
    gold += runeDash * runeBand * runeOn * 0.78;

    // Zone 4: Outer Golden 12-Pointed Star Crown (+ang/12)
    vec2 pCrown = rot2(ang / 12.0) * p;
    float thCr = atan(pCrown.y, pCrown.x);
    float crSeg = mod(thCr + PI / 12.0, TAU / 12.0) - PI / 12.0;
    vec2 pTri = vec2(cos(crSeg), sin(crSeg)) * r - vec2(2.14, 0.0);
    float dTri = sdEqTriangle(vec2(pTri.y, -pTri.x), 0.16);
    float crownMask = smoothstep(1.96, 2.00, r);
    gold += lineGlow(abs(dTri), 0.013, 0.044) * crownMask * 1.15;
    groove = max(groove, lineMask(abs(dTri), 0.016) * crownMask);

    // Zone 5: Outer Temple Boundary Circle & 6 Satellite Sub-Circles (-ang/6)
    vec2 pOut = rot2(-ang / 6.0) * p;
    float rOut1 = sdRing(r, 2.68, 0.009);
    float rOut2 = sdRing(r, 3.05, 0.011);
    float rOut3 = sdRing(r, 3.38, 0.009);
    gold += lineGlow(rOut1, 0.011, 0.028) * 0.62
          + lineGlow(rOut2, 0.013, 0.036) * 0.75 * smoothstep(.30,.34,length(vec2(cos(mod(atan(pOut.y,pOut.x)+PI/6.,TAU/6.)-PI/6.),sin(mod(atan(pOut.y,pOut.x)+PI/6.,TAU/6.)-PI/6.))*r-vec2(3.05,0)))
          + lineGlow(rOut3, 0.011, 0.028) * 0.52;

    float thOut = atan(pOut.y, pOut.x);
    float satSec = mod(thOut + PI / 6.0, TAU / 6.0) - PI / 6.0;
    vec2 pSat = vec2(cos(satSec), sin(satSec)) * r - vec2(3.05, 0.0);
    float dSat = length(pSat);
    float satR1 = sdRing(dSat, 0.30, 0.009);
    float satR2 = sdRing(dSat, 0.245, 0.007);
    float satTri = min(abs(sdEqTriangle(pSat, 0.165)), abs(sdEqTriangle(vec2(pSat.x, -pSat.y), 0.165)));
    gold += lineGlow(satR1, 0.012, 0.032) * 0.78
          + lineGlow(satR2, 0.009, 0.024) * 0.60
          + lineMask(satTri, 0.009) * 0.65
          + fall(0.032, 0.009, dSat) * 0.55;
    groove = max(groove, lineMask(satR1, 0.014));

    float pulseBoost = 1.0 + 0.55 * pulseWave;
    gold *= breathe * pulseBoost;
    cyan *= (0.94 + 0.06 * cos(ang * 2.0)) * pulseBoost;

    return vec3(gold, cyan, groove);
}

// ============================================================================
vec2 intersectCylinderY(vec3 ro, vec3 rd, float R) {
    float a = dot(rd.xz, rd.xz);
    float b = dot(ro.xz, rd.xz);
    float c = dot(ro.xz, ro.xz) - R * R;
    float disc = b * b - a * c;
    if (disc < 0.0 || a < 1e-6) return vec2(1e9, -1e9);
    float s = sqrt(disc);
    return vec2((-b - s) / a, (-b + s) / a);
}

float sdFloatingSigil(vec2 uv, int style, float phase) {
    float r = length(uv);
    float g = 0.0;

    if (style == 0) {
        vec2 dUV = rot2(PI * 0.25) * uv;
        float outerSq = abs(sdBox2(dUV, vec2(0.56)));
        float innerSq = abs(sdBox2(dUV, vec2(0.46)));
        float innerCirc = abs(r - 0.30);
        float centerSq = abs(sdBox2(uv, vec2(0.16)));
        float crossL = min(abs(uv.x), abs(uv.y));
        float crossMask = fall(0.58, 0.54, max(abs(dUV.x), abs(dUV.y)));

        g += lineGlow(outerSq, 0.026, 0.060) * 1.25;
        g += lineGlow(innerSq, 0.017, 0.036) * 0.78;
        g += lineGlow(innerCirc, 0.020, 0.045) * 1.05;
        g += lineMask(centerSq, 0.017) * 0.92;
        g += lineMask(crossL, 0.013) * crossMask * 0.72;
        g += fall(0.075, 0.018, r) * 1.10;

        vec2 cNode = abs(uv) - vec2(0.40, 0.0);
        vec2 cNode2 = abs(uv) - vec2(0.0, 0.40);
        g += fall(0.060, 0.018, min(length(cNode), length(cNode2))) * 1.15;
    } else {
        vec2 rUV = rot2(phase * TAU * 0.25) * uv;
        float c1 = abs(r - 0.56);
        float c2 = abs(r - 0.44);
        float c3 = abs(r - 0.20);
        float sq = abs(sdBox2(rUV, vec2(0.31)));
        float sq2 = abs(sdBox2(rot2(PI * 0.25) * rUV, vec2(0.31)));
        g += lineGlow(c1, 0.026, 0.060) * 1.25;
        g += lineGlow(c2, 0.017, 0.036) * 0.85;
        g += lineGlow(c3, 0.018, 0.042) * 0.95;
        g += lineMask(min(sq, sq2), 0.015) * 0.85;
        g += fall(0.065, 0.018, r) * 1.05;
    }
    return g;
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 0.975);
}

const vec3 gold=vec3(1.,.318,.034), ice=vec3(.035,.67,1.);
vec2 polar(float a){return vec2(cos(a),sin(a));}
float sq(float x){return x*x;}
float phase,ang,charge,em;
vec3 key;

vec3 altar(vec2 p,vec3 rd){
    float r=length(p);
    vec3 tile=stoneFloorPattern(p);
    float grit=fbm2(p*23.);
    float h=tile.x*.025+grit*.008+fbm2(p*5.)*.015;
    vec2 dx=dFdx(p),dy=dFdy(p);
    vec2 grad=vec2(dFdx(h),dFdy(h))*inverse(mat2(dx,dy));
    vec3 n=normalize(vec3(-grad.x,1.,-grad.y));
    float mineral=fbm2(p*3.+grit*.3);
    float alb=(.36+tile.z*.45+mineral*.37)*(.37+grit*1.22)*(1.-.83*tile.y);
    float lit=max(dot(n,key),0.);
    vec3 c=vec3(.006,.013,.026)*alb*(.5+lit*1.25);
    vec3 refl=reflect(rd,n);
    float sheen=pow(max(.001,dot(refl,key)),31.);
    c+=vec3(.06,.115,.16)*sheen*alb;
    float streak=exp(-sq((p.x+refl.x*1.7)/.52))*smoothstep(0.,1.,p.y);
    c+=gold*alb*(.36*streak+.12)*charge/(.48+r*r);
    footprint=clamp(.38*max(length(dx),length(dy)),.001,.045);
    vec3 seal=evaluateSummoningCircle(p,phase);
    // Inlaid wedges between crown and satellites.
    float sector=atan(p.y,p.x+1.e-6)*72./TAU+phase*6.;
    vec2 local=vec2((fract(sector)-.5)*.22,r-2.485);
    float code=hash11(mod(floor(sector),6.)+4.);
    float stroke=abs(abs(local.x)+.63*abs(local.y)-.062);
    if(code>.5)stroke=min(stroke,abs(local.x));
    if(code<.35)stroke=min(stroke,abs(local.y));
    float mark=lineMask(stroke,.009)*fall(.11,.092,abs(local.y))*fall(.094,.082,abs(local.x));
    seal.x+=.46*mark;
    float w=.52+.49*mineral+.4*grit;
    float wave=exp(-sq((r-3.55*phase)*4.))*sin(PI*phase);
    c+=em*w*(gold*seal.x*.83+ice*seal.y*.88);
    c+=em*alb*(gold*(.048*exp(-abs(r-1.94)*5.)+.06*wave)+ice*.054*exp(-abs(r-1.)*4.));
    return mix(c,vec3(.004,.009,.02)+vec3(.007,.021,.032)*exp(-sq(p.x*5./max(r,1.)))*(.52+.5*fbm2(rd.xy*8.)),smoothstep(3.4,6.5,r));
}

// Clip a ray against the planes of a tumbling mineral fragment.
void facet(vec3 o,vec3 d,vec3 axis,float b,inout float lo,inout float hi,inout vec3 normal){
    vec3 n=normalize(axis);
    float v=dot(n,d);
    if(abs(v)<1.e-7){if(dot(o,n)>b)hi=-1.;return;}
    float t=(b-dot(o,n))/v;
    if(v<0.){if(t>lo){lo=t;normal=n;}}else hi=min(t,hi);
}
void stones(vec3 ro,vec3 rd,inout float depth,inout vec3 color){
    for(int i=0;i<14;i++){
        float f=float(i),id=hash11(2.4+f*13.7);
        float a=f*2.39996+ang;
        float y=.46+.187*f+.13*sin(2.*ang+f);
        vec3 center=vec3(polar(a)*(1.32+.49*id),y).xzy;
        float s=.04+.11*id*id;
        vec3 o=ro-center,d=rd;
        if(length(cross(o,d))>2.5*s)continue;
        mat2 yaw=rot2(a+f),pitch=rot2(f*1.2-ang);
        o.xz=yaw*o.xz;d.xz=yaw*d.xz;
        o.xy=pitch*o.xy;d.xy=pitch*d.xy;
        float l=0.,u=depth;
        vec3 n=vec3(0.);
        for(int j=0;j<6;j++){
            float k=float(j);
            vec2 v=polar(k*TAU/6.);
            facet(o,d,vec3(v,.31*sin(k*7.+f)).xzy,s*(.57+.21*sin(k*3.+f)),l,u,n);
        }
        facet(o,d,vec3(.31,1.,.19),s,l,u,n);
        facet(o,d,vec3(.23,-1.,-.13),s*.84,l,u,n);
        facet(o,d,vec3(-.7,.64,-.34),s*.72,l,u,n);
        facet(o,d,vec3(.5,-.55,.77),s*.59,l,u,n);
        if(l>=u)continue;
        depth=l;
        vec3 local=o+d*l;
        float rough=fbm2((local.xy+local.z*vec2(.46,.75))*55.+f);
        n.xy=n.xy*pitch;n.xz=n.xz*yaw;
        vec3 light=normalize(vec3(-center.x,.1,-center.z));
        float rim=pow(max(.001,1.+dot(rd,n)),4.);
        color=(.43+rough)*(vec3(.009,.015,.033)+vec3(.067,.1,.15)*max(dot(n,key),0.)
             +gold*(.78+rim)*max(dot(light,n),0.)*charge+ice*.14*max(-n.y,0.));
        color+=rim*vec3(.14,.21,.29)+gold*pow(max(dot(reflect(rd,n),light),.001),14.);
    }
}

// Front-to-back extinction through a rising, pleated column and its spiral wake.
vec3 column(vec3 ro,vec3 rd,float depth,vec3 bg){
    vec2 hit=intersectCylinderY(ro,rd,1.65);
    float nearT=max(hit.x,0.),farT=min(hit.y,depth);
    if(nearT>=farT)return bg;
    float stepT=(farT-nearT)/148.;
    float tr=1.;
    vec3 sum=vec3(0.);
    for(int i=0;i<148;i++){
        vec3 p=ro+rd*(nearT+(float(i)+.5)*stepT);
        float y=p.y,r=length(p.xz);
        float adv=y*1.6-8.*phase;
        float a=atan(p.z,p.x+1.e-7);
        float env=fall(4.54,3.31,y)*fall(1.65,1.28,r);
        float pulse=.8+.28*cos(y*1.62-ang+2.6);
        float width=.18+.26*exp(-y*3.)+.055*sin(y*3.-ang);
        float core=exp(-sq(r/(width*.4)));
        vec3 flux=vec3(1.,.185,.024)*.088*exp(-2.5*r)*pulse;
        if(r<.84){
            vec2 q=vec2(a*8./TAU,adv);
            float warp=fbmPeriodic(q,vec2(8));
            float v=fbmPeriodic(vec2(q.x*3.+warp*2.,adv*1.5),vec2(24,12));
            float sheet=exp(-sq((r-width*(.44+warp*1.3))/.066));
            float shaft=exp(-sq(r/(width*1.55)));
            flux+=vec3(1.,.88,.52)*core*11.+gold*(shaft*(.32+v)+sheet*v*v*v*14.)*pulse;
            flux+=ice*exp(-y*4.-r*r*4.)*1.7;
        }
        float R=(.43+.58*smoothstep(.05,1.45,y)+.13*sin(3.*y-ang))*(1.-.67*smoothstep(3.16,4.6,y));
        if(abs(r-R)<.55){
            float theta=y*2.92-ang+.36*sin(2.*y-ang);
            float z=mod(a-theta+PI,TAU)-PI;
            vec2 q=vec2(adv,z*1.8);
            float w=fbmPeriodic(q,vec2(8,12))-.47;
            float x=r-R+.22*z+w*.36;
            float f=fbmPeriodic(vec2(adv,x*14.+w*3.),vec2(8,16));
            float body=exp(-sq(x/.104)-sq(z/.69));
            float silk=exp(-sq((x+.064*sin(z*4.+w*4.))/.048)-sq(z/.47));
            float filament=exp(-sq((x+.16+.057*sin(adv*PI*.75+z*4.))/.025)-sq((z+.27)/.84));
            float wake=exp(-sq((x-.16)/.05)-sq((z-.56)/.59));
            flux+=smoothstep(.0,.45,y)*fall(.55,.39,abs(r-R))*
                (gold*(body*(.24+f*f*f*11.)+wake*f*5.+filament*(1.+f*4.))+vec3(1.,.74,.21)*silk*3.1);
        }
        float absorption=env*(core*4.+flux.r*.24);
        sum+=tr*env*flux*stepT;
        tr*=exp(-absorption*stepT);
        if(tr<.02)break;
    }
    return bg*tr+sum*em;
}
vec3 sparks(vec3 ro,vec3 rd,float depth){
    vec3 c=vec3(0);
    for(int i=0;i<116;i++){
        float f=float(i);
        float life=fract(phase+hash11(f+9.17));
        float y=life*(2.3+1.95*hash11(f*1.42));
        float a=f*2.39996+ang;
        float r=.31+1.78*hash11(f*17.+5.)*(1.-.35*life);
        vec3 v=vec3(polar(a)*r,y).xzy-ro;
        float t=dot(v,rd);
        if(t>depth)continue;
        vec3 delta=v-t*rd;
        delta.y*=.55;
        float d=dot(delta,delta);
        float w=max(.008,t/uResolution.y*.86);
        c+=(mod(f,5.)==0.?ice:gold)*sin(PI*life)*(2.8*exp(-d/(w*w))+.19*exp(-d/.00086));
    }
    return c;
}
void main(){
    phase=fract(uTime/3.);ang=TAU*phase;
    charge=.85+.24*cos(ang-2.5);
    em=(uLightMode==1?.21:uLightMode==0?1.:.62)*(uCamMode==1?.72:1.);
    key=normalize(uLightMode==2?vec3(1,.15,.2):uLightMode==3?vec3(-.2,.5,-1):vec3(.42,.81,.28));
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    bool macro=uCamMode==1;
    vec3 ro=macro?vec3(2.1,2.45,3.6):vec3(0,5.6,10.5);
    vec3 target=macro?vec3(.48,.53,.67):vec3(0,1.34,0);
    vec3 f=normalize(target-ro),right=normalize(cross(f,vec3(0,1,0)));
    vec3 rd=normalize(f*(macro?1.66:1.50)+right*uv.x+cross(right,f)*uv.y);
    float depth=-ro.y/min(rd.y,-.012);
    vec3 c=altar((ro+depth*rd).xz,rd);
    stones(ro,rd,depth,c);
    footprint=.007;
    for(int i=0;i<6;i++){
        float k=float(i),a=k*TAU/6.-ang/6.;
        vec3 center=vec3(3.05*polar(a),.53+.12*sin(ang+6.*a+ang)+.18*(1.-sin(a))).xzy;
        vec3 v=center-ro;
        float t=dot(v,f)/dot(rd,f);
        if(t>=depth)continue;
        vec3 p=t*rd-v;
        vec2 q=vec2(dot(p,right),dot(p,cross(right,f)))/.265;
        if(length(q)<1.4){
            q.x/= .72+.28*abs(sin(a));
            float sig=sdFloatingSigil(q,0,phase);
            c+=em*ice*(.85*sig+.13*exp(-dot(q,q)*2.))*fall(1.35,.89,length(q))*(.66-.12*sin(a));
        }
    }
    c=column(ro,rd,depth,c)+sparks(ro,rd,depth)*em;
    if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
    fragColor=vec4(pow(acesToneMap(c),vec3(.454545)),1.);
}
