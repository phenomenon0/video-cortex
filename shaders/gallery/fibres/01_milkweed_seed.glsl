#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fibres-lib-01-milkweed-seed
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// =============================================================================
// 01 · milkweedSeed — Milkweed seed (Asclepias syriaca) with airborne coma tuft
// =============================================================================
// Physical & literature grounding:
//   - Filament architecture: 312 divergent, tapered hollow cellulose
//     filaments (coma/pappus) rooted on the apical crown of a flattened winged
//     teardrop achene, arranged in golden-angle phyllotaxis tiers.
//   - Primary references:
//     * Marschner et al. (2003), "Light Scattering from Human Hair Fibers",
//       ACM TOG 22(3) — R, TT, TRT cylindrical scattering lobes.
//     * Chiang et al. (2016), "A Practical and Controllable Hair and Fur Model
//       for Production Path Tracing", CGF 35(4) — energy-conserving roughness
//       and pigment absorption parameterization.
//     * Yan et al. (2015), "Physically-Accurate Fur Reflectance: Modeling,
//       Measurement and Rendering", ACM TOG 34(6) — hollow-medulla scattering
//       (milkweed floss consists of thin-walled hollow cellulose tubes).
//     * Cummins et al. (2018), "A separated vortex ring underlies the flight
//       of the dandelion", Nature 562 — porous pappus filament splay.
//
// Documented entry points:
//   float seedSDF(vec3 p, out float wingMask)
//   vec3  seedNormal(vec3 p)
//   vec3  evalFilament(int id, float s, float seed, out vec3 tangent, out float rad)
//   vec3  shadeFilamentLight(vec3 p, vec3 T, vec3 V, vec3 L, vec3 lCol, float sh)
//
// Supported uniform controls:
//   uResolution (vec2), uTime (float)
//   uCamPos / uCamTarget (vec3), uCamFov (float, deg)
//   uLightPreset (int)    0=Hero, 1=Front/Key, 2=Grazing, 3=Backlit/Rim, 4=Custom
//   uLightDir (vec3)      normalized custom key direction (preset 4)
//   uInternalLight (float)[0..2] rim/back-accent boost
//   uExposure (float)     linear exposure multiplier (locked 1.0 in presets)
//   uLightMask (int)      bitmask: 1=Key, 2=Fill, 4=Rim
//   uSeed (float)         stable disorder seed
//   uDebugMode (int)      0=Beauty, 1=Tangent/Normal, 2=Component/Strand ID, 3=Coverage/Depth
// =============================================================================

uniform vec2  uResolution;
uniform float uTime;
uniform vec3  uCamPos;
uniform vec3  uCamTarget;
uniform float uCamFov;
uniform int   uLightPreset;
uniform vec3  uLightDir;
uniform float uInternalLight;
uniform float uExposure;
uniform int   uLightMask;
uniform float uSeed;
uniform int   uDebugMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}
vec3 hash31(float p) {
    vec3 p3 = fract(vec3(p) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}
float vnoise3(vec3 p) {
    vec3 i = floor(p), f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float n = i.x + i.y * 57.0 + i.z * 113.0;
    return mix(
        mix(mix(hash11(n + 0.0),   hash11(n + 1.0),   f.x),
            mix(hash11(n + 57.0),  hash11(n + 58.0),  f.x), f.y),
        mix(mix(hash11(n + 113.0), hash11(n + 114.0), f.x),
            mix(hash11(n + 170.0), hash11(n + 171.0), f.x), f.y), f.z);
}

uniform int uLightMode,uCamMode;
uniform float uOpen;
const int bundles=104;
const int hairs=3;
float phase;
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float sq(float a){return a*a;}
// Local origin at the hilum. Thin flange follows the curl of the drying coat.
vec3 coat(vec3 p){
    float y=(p.y+.148)/.15;
    p.x+=.011*y*(1.-y)+.002*sin(35.*p.y);
    p.z+=.14*p.x+.007*sin(19.*p.y)+1.08*p.x*p.x+.0025*sin(p.y*60.+p.x*58.);
    p.x/=max(.64,1.-.31*y);
    return p;
}
float seedSDF(vec3 p,out float wing){
    vec3 q=coat(p);
    float rim=(length(vec2(q.x,(q.y+.148)*.64))-.096)
        +.0018*sin(115.*p.y+31.*p.x)+.001*sin(178.*p.x-133.*p.y);
    float edge=max(rim,abs(q.z)-.004)-.001;
    float body=(length(vec3(q.x/.075,(q.y+.143)/.128,q.z/.033))-1.)*.033;
    float neck=length(p-vec3(0,clamp(p.y,-.041,.001),0))-.013;
    body=min(body,neck);
    wing=smoothstep(-.003,.004,body-edge);
    return min(edge,body);
}
float seedSDFOnly(vec3 p){float w;return seedSDF(p,w);}
vec3 seedNormal(vec3 p){
    const vec2 e=vec2(.00045,0);
    return normalize(vec3(seedSDFOnly(p+e.xyy)-seedSDFOnly(p-e.xyy),
    seedSDFOnly(p+e.yxy)-seedSDFOnly(p-e.yxy),seedSDFOnly(p+e.yyx)-seedSDFOnly(p-e.yyx)));
}
// Shared initial alignment from packing inside the pod. Outer locks bend farther.
struct Lock{vec3 root;vec3 a;vec3 b;vec3 side;vec3 rnd;};
Lock lockAt(int id,float seed){
    float i=float(id),f=(i+.5)/float(bundles);
    vec3 r=hash31(i*1.37+seed*19.7+3.1);
    float az=i*2.399963+.45*r.y;
    vec3 d=vec3(cos(az),0,sin(az));
    float angle=.11+1.28*pow(f,.58)+.32*(r.x-.5);
    float len=.749+.132*r.z;
    vec3 end=len*(d*sin(angle)+vec3(0,cos(angle),0));
    vec3 start=len*normalize(vec3(0,1,0)+.27*d);
    vec3 bow=(.30+.31*r.y)*(start-end)+vec3(.071*sin(phase-.5),0,.04*cos(phase));
    return Lock(d*.010*sqrt(f),end+bow,-bow,vec3(-d.z,0,d.x),r);
}
vec3 at(Lock l,float s){return l.root+s*(l.a+l.b*s);}
vec3 strand(Lock l,int id,float s,float seed,out vec3 tangent,out float rad){
    vec3 r=hash31(float(id)*2.91+seed*11.3+7.7);
    vec3 diverge=(r-.5)*.134;
    float freq=8.+7.*l.rnd.x;
    float a=freq*s+6.*l.rnd.y+.6*r.y+.43*sin(phase+3.*l.rnd.z);
    float amp=.006+.017*r.x;
    float wave=21.*s+5.*r.z+.6*cos(2.*phase+r.y);
    // Residual set from folded ends, strongest on a minority of the hairs.
    float hook=.053*smoothstep(.62,1.,r.y);
    vec3 bend=hook*normalize(vec3(r.x-.5,-.4,r.z-.5));
    vec3 offset=bend*sq(s*s)+diverge*(.36+.64*s)+l.side*(amp*sin(a)+.0039*sin(wave));
    tangent=(l.a+2.*l.b*s+offset+s*(4.*bend*s*s*s+diverge*.64+l.side*(amp*freq*cos(a)+.0819*cos(wave))));
    rad=(.00033+.00032*r.x)*(1.-.87*s*s*s);
    return at(l,s)+offset*s;
}
vec3 evalFilament(int id,float s,float seed,out vec3 tangent,out float rad){
    vec3 p=strand(lockAt(id/hairs,seed),id,s,seed,tangent,rad);
    tangent=normalize(tangent);
    return p;
}
vec3 raySegClosest(vec3 ro, vec3 rd, vec3 a, vec3 b) {
    vec3 ab = b - a;
    vec3 ao = ro - a;
    float ab2 = dot(ab, ab);
    float rdab = dot(rd, ab);
    float rdao = dot(rd, ao);
    float abao = dot(ab, ao);
    float denom = max(ab2 - rdab * rdab, 1e-8);
    float u = clamp((abao - rdab * rdao) / denom, 0.0, 1.0);
    float t = max(u * rdab - rdao, 0.0);
    u = clamp((abao + t * rdab) / max(ab2, 1e-8), 0.0, 1.0);
    return vec3(length((ro + rd * t) - (a + ab * u)), t, u);
}

struct LightRig {
    vec3  keyDir;  vec3 keyCol;
    vec3  fillDir; vec3 fillCol;
    vec3  rimDir;  vec3 rimCol;
};

LightRig getLightRig() {
    LightRig rig;
    int preset=uLightMode==0?uLightPreset:uLightMode;
    int mask=uLightMask==0 && length(uCamPos)==0.?7:uLightMask;
    float mKey  = ((mask & 1) != 0) ? 1.0 : 0.0;
    float mFill = ((mask & 2) != 0) ? 1.0 : 0.0;
    float mRim  = ((mask & 4) != 0) ? 1.0 : 0.0;
    float rimBoost = clamp(uInternalLight, 0.0, 2.0);

    if (preset == 1) {
        rig.keyDir  = normalize(vec3(0.45, 0.55, 0.70));
        rig.keyCol  = vec3(1.00, 0.96, 0.90) * 3.1 * mKey;
        rig.fillDir = normalize(vec3(-0.70, 0.25, 0.55));
        rig.fillCol = vec3(0.55, 0.66, 0.85) * 0.45 * mFill;
        rig.rimDir  = normalize(vec3(0.0, 0.2, -1.0));
        rig.rimCol  = vec3(0.0);
    } else if (preset == 2) {
        rig.keyDir  = normalize(vec3(0.96, 0.16, 0.18));
        rig.keyCol  = vec3(1.00, 0.90, 0.76) * 3.4 * mKey;
        rig.fillDir = normalize(vec3(-0.65, 0.30, 0.45));
        rig.fillCol = vec3(0.42, 0.55, 0.78) * 0.25 * mFill;
        rig.rimDir  = normalize(vec3(-0.90, 0.12, -0.35));
        rig.rimCol  = vec3(0.85, 0.90, 1.00) * 0.30 * mRim;
    } else if (preset == 3) {
        rig.keyDir  = normalize(vec3(-0.18, 0.35, -0.92));
        rig.keyCol  = vec3(1.00, 0.95, 0.86) * (3.0 + 1.2 * rimBoost) * mKey;
        rig.fillDir = normalize(vec3(0.35, 0.30, 0.85));
        rig.fillCol = vec3(0.45, 0.56, 0.76) * 0.22 * mFill;
        rig.rimDir  = normalize(vec3(0.32, 0.22, -0.92));
        rig.rimCol  = vec3(0.92, 0.96, 1.00) * (1.1 + 0.7 * rimBoost) * mRim;
    } else if (preset == 4) {
        vec3 ld = length(uLightDir) > 0.01 ? normalize(uLightDir) : normalize(vec3(0.5, 0.5, 0.7));
        rig.keyDir  = ld;
        rig.keyCol  = vec3(1.00, 0.96, 0.90) * 3.2 * mKey;
        rig.fillDir = normalize(vec3(-ld.x, 0.35, 0.55));
        rig.fillCol = vec3(0.48, 0.60, 0.80) * 0.32 * mFill;
        rig.rimDir  = normalize(vec3(-ld.x * 0.5, 0.35, -0.88));
        rig.rimCol  = vec3(0.95, 0.97, 1.00) * (1.1 * rimBoost) * mRim;
    } else {
        rig.keyDir  = normalize(vec3(0.58, 0.52, 0.62));
        rig.keyCol  = vec3(1.00, 0.93, 0.84) * 2.5 * mKey;
        rig.fillDir = normalize(vec3(-0.72, 0.28, 0.52));
        rig.fillCol = vec3(0.45, 0.58, 0.82) * 0.34 * mFill;
        rig.rimDir  = normalize(vec3(-0.26, 0.42, -0.87));
        rig.rimCol  = vec3(0.98, 0.96, 0.92) * (2.2 + 1.1 * rimBoost) * mRim;
    }
    return rig;
}

float seedShadow(vec3 p, vec3 L) {
    float t = 0.015;
    float res = 1.0;
    for (int i = 0; i < 16; i++) {
        float d = seedSDFOnly(p + L * t);
        if (d < 0.001) return 0.04;
        res = min(res, 10.0 * d / t);
        t += clamp(d, 0.015, 0.14);
        if (t > 1.2) break;
    }
    return clamp(res, 0.04, 1.0);
}

float gaussLobe(float x, float b) {
    return exp(-0.5 * x * x / (b * b)) / (b * 2.5066283);
}

vec3 shadeFilamentLight(vec3 p, vec3 T, vec3 V, vec3 L, vec3 lCol, float sh) {
    if (dot(lCol, lCol) < 1e-6) return vec3(0.0);
    float sI = clamp(dot(L, T), -1.0, 1.0);
    float sR = clamp(dot(V, T), -1.0, 1.0);
    float tI = asin(sI), tR = asin(sR);
    float th = 0.5 * (tI + tR);
    float td = 0.5 * (tI - tR);

    vec3 Lp = L - T * sI;
    vec3 Vp = V - T * sR;
    float cphi = clamp(dot(Lp, Vp) * inversesqrt(max(dot(Lp, Lp) * dot(Vp, Vp), 1e-8)), -1.0, 1.0);
    float chalf = sqrt(0.5 + 0.5 * cphi);
    float shalf = sqrt(0.5 - 0.5 * cphi);
    float cd = max(cos(td), 0.28);
    float cI = sqrt(max(1.0 - sI * sI, 0.0));
    float norm = cI / (cd * cd);

    float F = 0.045 + 0.955 * pow(max(0.,1.0 - cd * chalf), 5.0);
    float beta = 0.135;
    vec3 tint = vec3(0.97, 0.94, 0.88);

    vec3 R = vec3(F * 0.22 * chalf * gaussLobe(th, beta)) * norm;
    float nTT = exp(-6.0 * chalf * chalf) * 0.45 + pow(shalf, 12.0) * 1.05;
    vec3 TT = (1.0 - F) * (1.0 - F) * tint * 0.38 * nTT * gaussLobe(th, 0.72 * beta + 0.03) * norm;
    vec3 TRT = (1.0 - F) * (1.0 - F) * tint * tint * 0.10 * (0.4 + 0.6 * chalf) * gaussLobe(th, 1.8 * beta) * norm;
    vec3 diff = tint * 0.09 * cI * (0.50 + 0.50 * sh);

    vec3 direct = (R + TRT) * sh + TT * mix(0.20, 1.0, sh) + diff;
    return direct * lCol;
}

float relief(vec3 p){
    vec3 q=coat(p);
    return .0032*vnoise3(q*vec3(106,62,52))+.0013*vnoise3(q*vec3(265,220,90))+.00044*vnoise3(q*530.);
}
vec3 shadeSeed(vec3 p,vec3 N,vec3 V,float wing,LightRig rig){
    vec2 e=vec2(.0009,0);
    vec3 g=vec3(relief(p+e.xyy)-relief(p-e.xyy),relief(p+e.yxy)-relief(p-e.yxy),0)/(.0018);
    N=normalize(N-g+dot(N,g)*N);
    vec3 q=coat(p);
    float edge=length(vec2(q.x,(q.y+.148)*.64));
    float crease=.6+.4*smoothstep(.072,.095,edge);
    float veins=vnoise3(vec3(atan(q.x,q.y+.148+.00001)*42.,edge*37.,2.));
    vec3 alb=mix(vec3(.082,.027,.011),vec3(.153,.063,.023),wing)*(.34+300.*relief(p));
    alb*=mix(1.,crease*(.59+.84*veins)+.42*smoothstep(.091,.097,edge),wing);
    alb=mix(alb,vec3(.34,.203,.092)*(.48+.75*vnoise3(p*vec3(520,58,520))),1.-smoothstep(.008,.038,-p.y));
    vec3 c=alb*.14;
    for(int i=0;i<3;i++){
        vec3 L=i==0?rig.keyDir:i==1?rig.fillDir:rig.rimDir;
        vec3 power=i==0?rig.keyCol:i==1?rig.fillCol:rig.rimCol;
        float facing=max(dot(N,L),0.);
        float sheen=pow(max(dot(N,normalize(V+L+1.e-6)),0.),21.);
        c+=power*(alb*(.42*facing+.105*wing*max(0.,-dot(N,L)))+.044*sheen*facing);
    }
    return c*(.55+.45*smoothstep(.012,.063,length(p)));
}
vec3 meadow(vec2 q){
    float n=vnoise3(vec3(q*3.,7.))+.4*vnoise3(vec3(q*6.,2.));
    vec3 c=mix(vec3(.005,.014,.015),vec3(.05,.061,.029),smoothstep(.38,1.36,n));
    c+=vec3(.093,.061,.021)*exp(-4.*dot(q-vec2(-.53,.48),q-vec2(-.53,.48)));
    for(int i=0;i<23;i++){
        vec3 r=hash31(float(i)+17.);
        vec2 d=q-(r.xy-.5)*vec2(1.6,1.25);
        c+=vec3(.033,.027,.015)*r.z*(1.-smoothstep(.044,.102,length(d)));
    }
    return c;
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

vec3 local(vec3 v){
    v.xy=rot(.21+.148*sin(phase-.6))*v.xy;
    v.yz=rot(-.093*cos(phase))*v.yz;
    v.xz=rot(.34*sin(phase+.7))*v.xz;
    return v;
}
void main(){
    phase=TAU*fract(uTime/3.);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec3 crown=vec3(-.035+.041*sin(phase),-.184+.043*cos(phase+.3),.03*cos(phase));
    vec3 ro=uCamPos,target=uCamTarget;
    if(length(ro-target)<.001){ro=vec3(0,.18,2.55);target=vec3(0,.12,0);}
    float fov=uCamFov>1.?uCamFov:35.;
    if(uCamMode==1){target=crown+vec3(.012,-.061,0);fov*=.37;}
    vec3 fw=normalize(target-ro),rt=normalize(cross(fw,abs(fw.y)>.999?vec3(0,0,1):vec3(0,1,0)));
    float scale=2.*tan(radians(.5*fov)),px=scale/uResolution.y;
    vec3 rd=local(normalize(fw+scale*(rt*uv.x+cross(rt,fw)*uv.y)));
    ro=local(ro-crown);
    LightRig rig=getLightRig();
    rig.keyDir=local(rig.keyDir);rig.fillDir=local(rig.fillDir);rig.rimDir=local(rig.rimDir);
    vec3 col=meadow(uv*(uCamMode==1?.37:1.));
    vec3 bestTan=vec3(0);
    float bestId=0.,bestT=1.e5;
    vec3 oc=ro+vec3(0,.146,0);
    vec3 background=col;
    if(dot(oc,oc)-sq(dot(oc,rd))<sq(.197)){
    col=vec3(0);
    for(int sampleId=0;sampleId<4;sampleId++){
    vec2 delta=rot(float(sampleId)*PI*.5)*vec2(.125,.375);
    vec3 ray=normalize(rd+px*local(delta.x*rt+delta.y*cross(rt,fw)));
    vec3 result=background;
    float b=dot(oc,ray),disc=b*b-dot(oc,oc)+sq(.187);
    if(disc>0.){
        float t=max(.001,-b-sqrt(disc));
        for(int j=0;j<110;j++){
            vec3 p=ro+ray*t;
            float w,d=seedSDF(p,w);
            if(d<.00012){
                bestT=t;bestId=.15;bestTan=seedNormal(p);
                result=shadeSeed(p,bestTan,-ray,w,rig);break;
            }
            t+=.61*d;
            if(t>-b+sqrt(disc))break;
        }
    }
    col+=.25*result;
    }
    }
    bool hitSeed=bestId>0.;
    float tSeed=bestT,accumAlpha=0.,weight=0.;
    vec3 sum=vec3(0.);
    for(int i=0;i<bundles;i++){
        Lock l=lockAt(i,uSeed);
        float nearD=100.,s0=0.;
        vec3 a=l.root;
        for(int j=1;j<=8;j++){
            vec3 end=at(l,float(j)*.125);
            vec3 h=raySegClosest(ro,rd,a,end);
            if(h.x<nearD){nearD=h.x;s0=(float(j-1)+h.z)*.125;}
            a=end;
        }
        if(nearD>.206+px*length(ro)*3.)continue;
        for(int k=0;k<hairs;k++){
            int id=i*hairs+k;
            float s=s0,r;
            vec3 T;
            for(int j=0;j<6;j++){
                vec3 q=strand(l,id,s,uSeed,T,r)-ro;
                vec3 perp=T-rd*dot(rd,T);

                s=clamp(s-dot(q,perp)/max(.003,dot(perp,perp)),0.,1.);
            }
            vec3 p=strand(l,id,s,uSeed,T,r);
            T=normalize(T);
            float t=dot(p-ro,rd);
            if(t<=0.||t>tSeed)continue;
            float d=length(p-ro-t*rd);
            float blur=length(vec2(t*px*.56,abs(t-length(ro))*.0054));
            float sigma=length(vec2(blur,.56*r));
            if(d>3.8*sigma)continue;
            float cov=min(.94,.80*r/sigma)*exp(-.5*sq(d/sigma));
            float ao=.045+.955*smoothstep(0.,.245,s);
            ao*=.39+.61*hash11(float(id)*4.71);
            ao*=mix(1.,seedShadow(p,rig.keyDir),1.-smoothstep(.02,.09,s));
            vec3 c=shadeFilamentLight(p,T,-rd,rig.keyDir,rig.keyCol,ao)
                  +shadeFilamentLight(p,T,-rd,rig.fillDir,rig.fillCol,ao)
                  +shadeFilamentLight(p,T,-rd,rig.rimDir,rig.rimCol,ao);
            c=c/(1.+.49*c);
            c*=vec3(1.,.958,.855)*(.36+1.74*ao);
            float w=cov*exp(2.*(length(ro)-t));
            sum+=w*c;weight+=w;
            accumAlpha+=cov*(1.-accumAlpha);
            if(t<bestT&&cov>.06){bestT=t;bestTan=T;bestId=.28+.72*hash11(float(id)*3.17+1.);}
        }
    }
    col=mix(col,sum/max(weight,1.e-6),accumAlpha);
    if (uDebugMode == 1) {
        vec3 nVis = (bestT < 1e4) ? bestTan * 0.5 + 0.5 : vec3(0.05);
        fragColor = vec4(nVis, 1.0);
        return;
    } else if (uDebugMode == 2) {
        vec3 idCol = bestId > 0.0 ? 0.5 + 0.45 * cos(TAU * (bestId + vec3(0.0, 0.33, 0.67))) : vec3(0.04);
        fragColor = vec4(idCol, 1.0);
        return;
    } else if (uDebugMode == 3) {
        float covVis = clamp(accumAlpha, 0.0, 1.0);
        fragColor = vec4(vec3(covVis, hitSeed ? 0.35 : 0.0, 1.0 - covVis) * (covVis > 0.005 || hitSeed ? 1.0 : 0.1), 1.0);
        return;
    }

    float expScale = uExposure > 0.05 ? uExposure : 1.0;
    col = acesToneMap(max(col * expScale, 0.0));
    col = pow(col, vec3(1.0 / 2.2));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
