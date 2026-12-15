#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-leaves-lib-01-ginkgo
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;

// =============================================================================
// 01 · ginkgo — Ginkgo biloba fan blade with dichotomous venation & cleft
// =============================================================================
precision highp int;
uniform int uCamMode;
uniform int uLightMode;
uniform float uOpen;
uniform vec2  uResolution;
uniform float uTime;         // seconds; wind loop repeats every three seconds
uniform float uWindStrength; // normalized broadside gust, 0 (ambient breeze) to 1
uniform vec3  uCamPos;
uniform vec3  uCamTarget;
uniform float uCamFov;
uniform int   uLightPreset; // 0=Hero, 1=Backlit, 2=Grazing, 3=Underside, 4=Custom
uniform vec3  uLightDir;
uniform float uExposure;
uniform int   uDebugMode;   // 0=Beauty, 1=Normal, 2=Side/PartID, 3=Thickness/Vein

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

vec2 boxIntersect(vec3 ro, vec3 rd, vec3 bmin, vec3 bmax) {
    vec3 inv = 1.0 / (rd + vec3(lessThan(abs(rd), vec3(1e-7))) * 1e-7);
    vec3 t0 = (bmin - ro) * inv;
    vec3 t1 = (bmax - ro) * inv;
    vec3 tsm = min(t0, t1);
    vec3 tbg = max(t0, t1);
    float tmin = max(max(tsm.x, tsm.y), tsm.z);
    float tmax = min(min(tbg.x, tbg.y), tbg.z);
    return vec2(tmin, tmax);
}


// Shared growth coordinates. The basal sides spread as the blade unfolds.
float spread(float r){return 1.02+.34*(1.-exp(-3.4*r));}
float sector(float r,float a){
    return (a-.043*sin(4.*r)-.019*sin(6.*a+3.*r)-.004*sin(17.*a-8.*r))/spread(r);
}
vec3 leafVeins(vec2 p,float r,float a){
    float x=clamp(.5+.5*sector(r,a),.00001,.99999)*4.;
    float id=floor(x), local=fract(x)-.5, span=spread(r)*.5;
    float mask=0.,tier=0.;
    for(int i=0;i<5;i++){
        float k=float(i);
        float split=.04+.135*k+.010*k*k+(hash11(id+32.1*k)-.5)*(.035+.013*k);
        float f=smoothstep(split,split+.070+.009*k,r);
        float d=abs(abs(local)-.25*f)*span*max(.022,r);
        tier=(k+f)*.2;
        float width=.00135+.0039*(1.-tier)*(1.-tier);
        mask=exp(-d*d/(width*width));
        if(f<1.)break;
        id=id*2.+step(0.,local);
        local=2.*local-sign(local)*.5;
        span*=.5;
    }
    return vec3(mask,mask*(.00046+.00075*(1.-tier)),tier);
}
float leafPlanform(vec2 p,out float cleftMask){
    float r=length(p),a=atan(p.x,p.y+1.e-8),u=sector(r,a);
    float side=(abs(u)-1.)*max(.018,r);
    float arc=.938-.197*u*u+.052*sin(5.*u-.8)+.019*sin(12.*u+.3)
             +.012*sin(25.*u+1.)+.007*sin(46.*u)+.004*sin(81.*u+3.)
             +.003*sin(122.*u)+.0016*sin(239.*u);
    float fan=smax(side,r-arc,.194);
    float cleft=smax(.562-r,abs(u)*r-.003-.049*smoothstep(.56,.95,r),.022);
    float cut=smax(.781-r,abs(u+.375)*r-.002-.015*smoothstep(.78,.92,r),.012);
    cut=min(cut,smax(.836-r,abs(u-.5)*r-.006,.012));
    cleftMask=1.-smoothstep(.0,.045,cleft);
    return smax(fan,-min(cleft,cut),.025);
}
float leafHeight(vec2 p,float vHeight,out float halfThick){
    float r=length(p),a=atan(p.x,p.y+.0000001),u=sector(r,a);
    float outer=smoothstep(.32,.97,r);
    float cup=.105*p.x*p.x+.112*sin(3.35*p.y);
    float folds=.039*sin(10.*u+1.6*r+.8*sin(4.*u))+.013*sin(23.*u+sin(6.*u)+r)
        +.006*sin(42.*u+2.*r)+.0016*sin(78.*u+2.*sin(9.*u));
    halfThick=.002+.005*exp(-7.*r)+.43*vHeight;
    return cup+outer*(.096*sin(4.*u-.55)-.105*r*r+.014*sin(36.*r+7.*u)*r*r)+r*folds;
}

// Petiole SDF (slender curved stalk attached at blade origin)
float petioleSDF(vec3 p, out float tPet) {
    // Runs from z = 0.04 back to z = -0.72, curving gently downward & slightly right
    float s = clamp(-p.z / 0.72, 0.0, 1.0);
    tPet = s;
    float px = 0.045 * s * s;
    float py = -0.14 * s * s - 0.012 * s;
    // Clamp z to segment [0.04, -0.72]
    float zc = clamp(p.z, -0.72, 0.035);
    float sc = clamp(-zc / 0.72, 0.0, 1.0);
    vec3 closest = vec3(0.045 * sc * sc, -0.14 * sc * sc - 0.012 * sc, zc);
    // Slightly grooved adaxial channel on petiole
    float rad = mix(0.014, 0.008, sc) + 0.006 * smoothstep(0.91, 1.0, sc);
    float d = length(p - closest) - rad;
    return d;
}

// See leaves/GINKGO_WIND.md for the model, source papers and numerical checks.
// x = stalk-tip deflection, y = axial roll in radians, z = residual lobe flex.
vec3 windPose = vec3(0.);
float windStep = 1.;
vec2 windPadding = vec2(0.);

// Inlined from common/wind.glsl for standalone fragment shader hosts.
// Steady periodic response of a damped spring to cos(n*phase).
float windSpringHarmonic(float phase, float n) {
    float ratio = n / 3.35;
    float realPart = 1. - ratio * ratio;
    float loss = 2. * .24 * ratio;
    return (realPart * cos(n * phase) + loss * sin(n * phase))
           / (realPart * realPart + loss * loss);
}

// Returns dimensionless bend, axial roll (radians) and dimensionless edge flex.
vec3 windSample(float seconds, float period, float intensity) {
    float strength = clamp(intensity, 0., 1.);
    if (strength == 0. || period <= 0.) return vec3(0.);
    float phase = 6.28318530718 * (mod(seconds, period) / period);
    float gust = .5 - .5 * cos(phase);
    gust *= gust;
    gust *= gust;
    // sin(phase/2)^8, expanded into four harmonics. Each harmonic gets
    // its own amplitude and phase lag, so the stalk recoils on release.
    float bend = (35. - 56.*windSpringHarmonic(phase,1.) + 28.*windSpringHarmonic(phase,2.)
                  - 8.*windSpringHarmonic(phase,3.) + windSpringHarmonic(phase,4.)) / 128.;
    float load = strength * gust;
    float flutter = smoothstep(.18, .76, load);
    return vec3(strength * bend,
                    .16 * load + .43 * flutter * sin(8.*phase - .55),
                    flutter * sin(8.*phase - 1.18));
}

void prepareGinkgoWind() {
    float phase=TAU*fract(uTime/3.);
    windPose=vec3(.051*sin(phase-.7),.184*sin(phase)+.044*sin(2.*phase-.5),.046*sin(2.*phase-1.))
            +vec3(.076,.63,.044)*windSample(uTime,3.,uWindStrength);
    // Rest XY radius about the stalk centre < 1.25 in the original box.
    // Rotation moves a point by at most radius*abs(angle).
    float turn = 1.25 * abs(windPose.y) + abs(windPose.z);
    windPadding = vec2(turn, turn + 3.1 * abs(windPose.x));

    // Bound the inverse map along any ray inside the inflated box. Twisting
    // cross sections have |centre'| < .44 and |angle'| <= 1.5*abs(roll)/.72.
    vec2 extent = vec2(1.07,.50) + windPadding + vec2(0.,3.1*abs(windPose.x));
    float shear = (1.5/.72)*abs(windPose.x)
                + ((1.5/.72)*length(extent) + .44)*abs(windPose.y);
    float stretch = .5 * (sqrt(4. + shear*shear) + shear);
    windStep = 1. / (stretch * (1. + 4.3*abs(windPose.z)));
}

// Explicit inverse: z is unchanged, so the stalk station is known before
// undoing translation, rotation and lobe flex. Every surface lookup shares it.
vec3 ginkgoRestPoint(vec3 p) {

    float station = (p.z + .90) / .72;
    float u = clamp(station, 0., 1.);
    float bendShape = .5*u*u*(3.-u) + 1.5*max(station-1.,0.);
    p.y -= windPose.x * bendShape;
    float sc = 1.-u;
    vec2 centre = vec2(.045*sc*sc, -.14*sc*sc-.012*sc);
    float angle = windPose.y * u*u*(3.-2.*u);
    float c = cos(angle), s = sin(angle);
    p.xy = centre + mat2(c,-s,s,c)*(p.xy-centre);
    float x = clamp(p.x,-1.,1.);
    float tip = smoothstep(0.,.50,p.z+.18);
    p.y -= windPose.z * x*x*(.7+.3*x)*tip;
    return p;
}

// Returns vec2(signedDistance, partID: 0=blade, 1=petiole)
// attr = vec4(veinMask, sideSign, halfThick, rNorm)
vec2 leafSDF(vec3 p, out vec4 attr) {
    p = ginkgoRestPoint(p);
    vec2 q = p.xz - vec2(0.0, -0.18);
    float r = length(q);
    float ang = atan(q.x, q.y);

    float cleftMask;
    float d2 = leafPlanform(q, cleftMask);
    vec3 v = leafVeins(q, r, ang);

    float halfT;
    float ym = leafHeight(q, v.y, halfT);
    float dy = p.y - ym;
    // Slight ridge emphasis on both faces, stronger underneath
    float ridge = v.y * (dy >= 0.0 ? 0.55 : 0.95);
    float dSlab = abs(dy) - (halfT + ridge);

    // Exact rounded 2D box combination of planform and slab thickness
    vec2 w = vec2(.68*d2, dSlab);
    float dBlade = min(max(w.x, w.y), 0.0) + length(max(w, 0.0)) - 0.0007;
    // Conservative Lipschitz factor for heightfield slope (~1.25 max)
    dBlade *= 0.63;

    float tPet;
    float dPet = petioleSDF(p - vec3(0.0, 0.0, -0.18), tPet);

    float d = smin(dBlade, dPet, 0.013);
    float part = (dPet < dBlade) ? 1.0 : 0.0;

    attr = vec4(v.x, sign(dy + 1e-6), halfT * 2.0, clamp(r / 0.90, 0.0, 1.0));
    return vec2(d, part);
}

vec3 leafNormal(vec3 p, float eps) {
    vec4 a;
    vec2 e = vec2(eps, -eps);
    return normalize(
        sign(e.xyy) * leafSDF(p + e.xyy, a).x +
        sign(e.yyx) * leafSDF(p + e.yyx, a).x +
        sign(e.yxy) * leafSDF(p + e.yxy, a).x +
        sign(e.xxx) * leafSDF(p + e.xxx, a).x
    );
}

float softShadow(vec3 ro, vec3 rd, float mint, float maxt) {
    float res = 1.0;
    if (uWindStrength > 0.) {
        vec2 span = boxIntersect(ro,rd,vec3(-1.02,-.32,-.96)-vec3(windPadding,0.),
                                vec3(1.02,.34,.82)+vec3(windPadding,0.));
        mint = max(mint,span.x);
        maxt = min(maxt,span.y);
        if (maxt <= mint) return 1.;
    }
    float t = mint;
    vec4 a;
    for (int i = 0; i < (uWindStrength > 0. ? 96 : 20); i++) {
        float h = leafSDF(ro + rd * t, a).x;
        if (h < 0.0006) return 0.0;
        res = min(res, 10.0 * h / t);
        t += uWindStrength > 0. ? min(h * windStep, .08) : clamp(h, .008, .08);
        if (t > maxt) break;
    }
    return clamp(res, 0.0, 1.0);
}

vec3 aces(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

void getLighting(out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 backDir, out vec3 backCol, out vec3 bgTop, out vec3 bgBot) {
    bgTop = vec3(0.11, 0.13, 0.12);
    bgBot = vec3(0.045, 0.052, 0.048);
    if (uLightPreset == 1 || uLightMode==3) { // Backlit
        keyDir  = normalize(vec3(-0.15, -0.65, -0.74));
        keyCol  = vec3(3.4, 3.15, 2.55);
        fillDir = normalize(vec3(0.4, 0.8, 0.45));
        fillCol = vec3(0.45, 0.52, 0.58);
        backDir = keyDir;
        backCol = keyCol * 1.25;
        bgTop   = vec3(0.08, 0.095, 0.085);
        bgBot   = vec3(0.03, 0.035, 0.032);
    } else if (uLightPreset == 2 || uLightMode==2) { // Grazing
        keyDir  = normalize(vec3(0.92, 0.24, 0.30));
        keyCol  = vec3(2.9, 2.7, 2.35);
        fillDir = normalize(vec3(-0.6, 0.55, -0.55));
        fillCol = vec3(0.32, 0.38, 0.44);
        backDir = normalize(vec3(-0.7, -0.25, -0.65));
        backCol = vec3(0.7, 0.65, 0.5);
    } else if (uLightPreset == 3) { // Underside
        keyDir  = normalize(vec3(0.45, -0.78, 0.42));
        keyCol  = vec3(2.4, 2.3, 2.05);
        fillDir = normalize(vec3(-0.5, 0.6, -0.4));
        fillCol = vec3(0.55, 0.62, 0.68);
        backDir = normalize(vec3(-0.2, 0.85, -0.45));
        backCol = vec3(1.1, 1.05, 0.85);
    } else if (uLightPreset == 4 && length(uLightDir) > 0.01) {
        keyDir  = normalize(uLightDir);
        keyCol  = vec3(2.5, 2.4, 2.15);
        fillDir = normalize(vec3(-0.5, 0.65, 0.55));
        fillCol = vec3(0.45, 0.52, 0.58);
        backDir = -keyDir;
        backCol = vec3(0.9, 0.85, 0.7);
    } else { // 0 = Hero
        keyDir  = normalize(vec3(0.76, 0.35, 0.61));
        keyCol  = vec3(2.55, 2.42, 2.18);
        fillDir = normalize(vec3(-0.72, 0.48, 0.50));
        fillCol = vec3(0.48, 0.56, 0.62);
        backDir = normalize(vec3(-0.67, -0.55, -0.64));
        backCol = vec3(1.55, 1.48, 1.15);
    }
}

vec3 shadeLeaf(vec3 ro, vec3 rd, float t, float part, vec4 attr, float pxScale) {
    vec3 p = ro + rd * t;
    float eps = clamp(t * pxScale * .49, .00031, .002);
    vec3 N = leafNormal(p, eps);
    vec3 V = -rd;
    // Flip geometric normal to face viewer for two-sided surface shading while preserving true adaxial/abaxial tag
    float side = attr.y; // +1 top (adaxial), -1 bottom (abaxial)
    vec3 Nf = faceforward(N, rd, N);

    float veinMask = attr.x;
    float thick = attr.z;
    float rNorm = attr.w;





    if (uDebugMode == 1) return Nf * 0.5 + 0.5;
    if (uDebugMode == 2) {
        if (part > 0.5) return vec3(0.85, 0.55, 0.20);
        return side > 0.0 ? vec3(0.18, 0.75, 0.32) : vec3(0.20, 0.45, 0.85);
    }
    if (uDebugMode == 3) {
        return vec3(veinMask, clamp(thick * 30.0, 0.0, 1.0), rNorm);
    }

    vec3 keyDir, keyCol, fillDir, fillCol, backDir, backCol, bgTop, bgBot;
    getLighting(keyDir, keyCol, fillDir, fillCol, backDir, backCol, bgTop, bgBot);


    vec3 rest=ginkgoRestPoint(p);
    vec2 q=rest.xz+vec2(0.,.18);
    float r=length(q),a=atan(q.x,q.y+1.e-8),u=sector(r,a);
    float unused;
    float edge=max(0.,-leafPlanform(q,unused));
    float fleck=vnoise(q*165.);
    float tissue=.50*vnoise(q*9.)+.27*vnoise(q*32.)+.15*vnoise(q*85.)+.08*fleck;
    float fibres=vnoise(vec2(u*165.,r*8.))-.5;
    float age=r+.12*sin(5.*u)+.3*(tissue-.5)+.095*fibres;
    vec3 pigment=mix(vec3(.024,.105,.012),vec3(.18,.256,.016),smoothstep(.21,.62,age));
    pigment=mix(pigment,vec3(.81,.358,.013),smoothstep(.52,.88,age));
    pigment=mix(pigment,vec3(.48,.116,.012),smoothstep(.87,1.13,age));
    pigment*=1.+.46*(tissue-.5)+.18*fibres+.16*(fleck-.5);
    pigment=mix(pigment,vec3(.85,.57,.076),.29*veinMask+.09*exp(-edge*156.)*smoothstep(.28,.81,r));
    // Marginal desiccation and scattered tannin spots, in material space.
    float pores=vnoise(q*403.+fleck);
    float fine=vnoise(q*238.+tissue*3.);
    float fringe=exp(-edge*55.)*smoothstep(.35,.85,r);
    float stain=.58*vnoise(q*46.+tissue*2.)+.27*fleck+.15*pores;
    float dry=smoothstep(.77,.89,stain+.18*fringe+.064*age);
    pigment*=1.+.38*(fine-.5)+.28*(pores-.5);
    pigment=mix(pigment,vec3(.092,.023,.004),.71*dry+.14*fringe);
    if(part>.5){
        float end=smoothstep(.61,.73,-q.y);
        pigment=mix(vec3(.28,.325,.036),vec3(.22,.064,.009),end);
        pigment*=.75+.45*vnoise(q*vec2(500.,15.));
    }
    float sh=mix(.32,1.,softShadow(p+Nf*.005,keyDir,.009,.56));
    float nl=dot(Nf,keyDir);
    float wax=pow(max(0.,dot(reflect(rd,Nf),keyDir)),14.)*(.028+.054*fleck);
    if(part<.5) wax*=smoothstep(0.,.005,edge);
    vec3 reflectance=pigment*(vec3(.134,.164,.18)+fillCol*.23*max(dot(Nf,fillDir),0.)
                   +keyCol*.53*max(0.,nl)*sh);
    vec3 optical=exp(-vec3(45.,31.,95.)*thick/max(.36,abs(dot(Nf,backDir))));
    vec3 transmitted=pigment*optical*(.32*backCol*max(0.,-dot(Nf,backDir))
                      +.15*keyCol*max(0.,-nl))*(1.-.59*veinMask);
    return reflectance+transmitted+keyCol*wax*sh;
}

// Pinned, axisymmetric cap. Profile and dielectric Fresnel are inlined
// from materials/lib/18_dew.glsl so this shader can still run standalone.
uniform float uDew; // 0 off, 0..1 scales the contact radius
float dewClampTheta(float angle) { return clamp(angle, .05, PI - .05); }

vec4 dewProfile(float a, float angle, float capLength) {
    float th = dewClampTheta(angle), ct = cos(th), st = sin(th);
    a = max(a, 1e-5);
    float rho0 = a / st;
    float h0 = rho0 * (1. - ct), h = h0;
    if (capLength > 0.) {
        float q = h0 / (2. * capLength * sin(.5 * th));
        h = h0 / sqrt(sqrt(1. + q * q * q * q));
    }
    float rho = max(h / (1. - ct), 1e-5);
    return vec4(rho, max(a - rho * st, 0.), h, -rho * ct);
}

float dewFresnel(float cosi, float eta) {
    float c = clamp(cosi, 0., 1.);
    float s2 = (1. - c * c) / (eta * eta);
    if (s2 >= 1.) return 1.;
    float ct = sqrt(1. - s2);
    float rs = (c - eta * ct) / (c + eta * ct);
    float rp = (eta * c - ct) / (eta * c + ct);
    return .5 * (rs * rs + rp * rp);
}


vec4 pinnedProfile;
const vec2 dewAnchor = vec2(.155,.25); // blade-local XZ in the rest pose

float pinnedDew(vec3 world) {
    vec3 p=ginkgoRestPoint(world);
    float radial=length(p.xz-dewAnchor);
    float reach=pinnedProfile.x+pinnedProfile.y;
    if(radial>reach+.004) return .5*(radial-reach);
    vec2 q=p.xz-vec2(0.,-.18);
    vec3 vein=leafVeins(q,length(q),atan(q.x,q.y));
    float thick;
    float surface=leafHeight(q,vein.y,thick)+thick+.55*vein.y+.0007;
    // Use the actual upper face as the contact surface, including vein relief.
    float height=p.y-surface;
    float shell=length(vec2(max(radial-pinnedProfile.y,0.),height-pinnedProfile.w))-pinnedProfile.x;
    return .5*max(shell,-height-.001);
}

vec3 pinnedNormal(vec3 p) {
    vec2 e=vec2(.00025,0.);
    return normalize(vec3(pinnedDew(p+e.xyy)-pinnedDew(p-e.xyy),
                          pinnedDew(p+e.yxy)-pinnedDew(p-e.yxy),
                          pinnedDew(p+e.yyx)-pinnedDew(p-e.yyx)));
}
vec3 shadePinnedDew(vec3 p, vec3 rd, float pxScale) {
    vec3 n=pinnedNormal(p);
    n=faceforward(n,rd,n);
    vec3 ray=refract(rd,n,1./1.333);
    vec3 key,keyCol,fill,fillCol,back,backCol,sky,ground;
    getLighting(key,keyCol,fill,fillCol,back,backCol,sky,ground);
    vec3 reflected=reflect(rd,n);
    // Finite angular extent of the studio key and overhead strip lights.
    float keyPanel=smoothstep(.88,.97,dot(reflected,key));
    float strip=smoothstep(.91,.98,dot(reflected,normalize(vec3(-.35,.86,-.37))));
    vec3 reflection=mix(ground,sky,.5+.5*reflected.y)+keyCol*(4.*keyPanel+2.*strip);
    vec3 transmitted=mix(ground,sky,.5+.5*ray.y);
    vec4 attr;
    bool inWater=true;
    float t=.0015;
    vec3 origin=p;
    for(int i=0;i<192 && t<.40;i++) {
        vec3 samplePoint=origin+t*ray;
        vec2 hit=leafSDF(samplePoint,attr);
        if(hit.x<.00025) {
            transmitted=shadeLeaf(origin,ray,t,hit.y,attr,pxScale);
            break;
        }
        float stepSize=hit.x;
        if(inWater) {
            float cap=pinnedDew(samplePoint);
            if(cap>.00015) {
                vec3 outward=pinnedNormal(samplePoint);
                vec3 exitRay=refract(ray,-outward,1.333);
                if(dot(exitRay,exitRay)<.01) ray=reflect(ray,outward);
                else { ray=exitRay; inWater=false; }
                origin=samplePoint;
                t=.0015;
                transmitted=mix(ground,sky,.5+.5*ray.y);
                continue;
            }
            stepSize=min(stepSize,max(.0004,-cap));
        }
        t+=stepSize*windStep;
    }
    return mix(transmitted,reflection,dewFresnel(max(dot(-rd,n),0.),1.333));
}

vec3 sampleLeaf(vec2 pixel) {
    prepareGinkgoWind();
    if(uDew>0.) pinnedProfile=dewProfile(.083*clamp(uDew,0.,1.),1.33,.068);
    vec2 res = (uResolution.x > 1.0 && uResolution.y > 1.0) ? uResolution : vec2(960.0, 720.0);
    vec2 uv = (pixel - 0.5 * res) / res.y;

    vec3 camPos = (length(uCamPos) > 0.001) ? uCamPos : vec3(0.39, 2.44, -1.03);
    vec3 camTar = (length(uCamPos) > 0.001) ? uCamTarget : vec3(-0.024, -0.01, -0.101);
    // Allow room for the moving lobes throughout the gust.
    float fov = (uCamFov > 1.0) ? uCamFov : 38.0 + 5.0 * clamp(uWindStrength, 0., 1.);

    if(uCamMode==1 && length(uCamPos)<.001){
        camTar=vec3(.12,.065,.32); camPos=camTar+vec3(.47,2.52,-.81); fov=15.;
    }
    vec3 ww = normalize(camTar - camPos);
    vec3 up = abs(ww.y) > 0.98 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0);
    vec3 uu = normalize(cross(ww, up));
    vec3 vv = cross(uu, ww);
    float fl = 0.5 / tan(radians(fov) * 0.5);
    vec3 rd = normalize(uu * uv.x + vv * uv.y + ww * fl);
    float pxScale = 1.0 / (res.y * fl);

    vec3 keyDir, keyCol, fillDir, fillCol, backDir, backCol, bgTop, bgBot;
    getLighting(keyDir, keyCol, fillDir, fillCol, backDir, backCol, bgTop, bgBot);
    vec2 sky=uv+vec2(.21,.3);
    float haze=.57*vnoise(sky*3.)+.32*vnoise(sky*7.)+.11*vnoise(sky*16.);
    vec3 col=mix(vec3(.0028,.006,.009),vec3(.038,.067,.049),haze*haze);
    col*=.57+.8*smoothstep(-.5,.6,uv.y-uv.x*.4);
    for(int j=0;j<24;j++){
        float k=float(j);
        vec2 centre=vec2(hash11(k+3.1),hash11(k+66.))*vec2(1.6,1.2)-vec2(.8,.54);
        float rad=.04+.092*hash11(k+18.);
        col+=vec3(.029,.029,.014)*hash11(k+17.)*(1.-smoothstep(.69*rad,1.29*rad,length(uv-centre)));
    }
    // Tight world bounding box around ginkgo blade + petiole
    vec2 box = boxIntersect(camPos, rd, vec3(-1.02, -0.32, -0.96) - vec3(windPadding,0.),
                           vec3(1.02, 0.34, 0.82) + vec3(windPadding,0.));
    if (box.y > max(box.x, 0.0)) {
        float t = max(box.x, 0.001);
        float tMax = box.y;
        float prevT = t;
        vec4 attr = vec4(0.0);
        vec2 hit = vec2(1e5, 0.0);
        bool found = false;

        for (int i = 0; i < 512; i++) {
            hit = leafSDF(camPos + rd * t, attr);
            if (uDew>0.) {
                float drop=pinnedDew(camPos+rd*t);
                if(drop<hit.x) hit=vec2(drop,2.);
            }
            if (hit.x < 0.00021) {
                found = true;
                break;
            }
            prevT = t;
            t += hit.x*windStep*.80;
            if (t > tMax) break;
        }

        // Bisection refinement if we stepped inside or near surface
        if (found) {
            if (hit.x < 0.0 && hit.y < 1.5) {
                float lo = prevT, hi = t;
                for (int j = 0; j < 5; j++) {
                    float mid = 0.5 * (lo + hi);
                    vec4 ma;
                    float dm = leafSDF(camPos + rd * mid, ma).x;
                    if (dm < 0.0) hi = mid; else lo = mid;
                }
                t = 0.5 * (lo + hi);
                hit = leafSDF(camPos + rd * t, attr);
            }
            if(hit.y>1.5) col=uDebugMode==0 ? shadePinnedDew(camPos+rd*t,rd,pxScale) : vec3(.20,.86,.95);
            else col = shadeLeaf(camPos, rd, t, hit.y, attr, pxScale);
        }
    }

    if (uDebugMode == 0) {
        float expMul = (uExposure > 0.001) ? uExposure : 1.0;
        col = aces(col * expMul);
        col = pow(col, vec3(1.0 / 2.2));
    }
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return clamp(col,0.,1.);
}
void main(){
    vec2 d=vec2(.235,-.248);
    vec3 color=sampleLeaf(gl_FragCoord.xy+d);
    color+=sampleLeaf(gl_FragCoord.xy-d);
    fragColor=vec4(.5*color,1.);
}
