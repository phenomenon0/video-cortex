#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fibres-lib-03-silk-membrane
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;

// =============================================================================
// 03 · silkMembrane — Suspended translucent tensile silk canopy with thin zones
// =============================================================================
// Physical & literature grounding:
//   - Form: an anticlastic hyperbolic-paraboloid silk membrane suspended between
//     four asymmetric anchor corners with scalloped parabolic edges — deliberately
//     distinct from an ovoid cocoon shell — built from three overlapping
//     anisotropic filament networks, localized thinned/fenestrated windows, and
//     free stray gossamer threads spanning the concave margins.
//   - Primary references:
//     * Aliaga et al. (2017), "An Appearance Model for Textile Fibers", CGF 36(4)
//       — multi-strand anisotropic reflection & transmission.
//     * Khungurn et al. (2015), "Matching Real Fabrics with Micro-Appearance
//       Models", ACM TOG 35(1) — optical depth & fibre density modulation.
//     * Chiang et al. (2016), CGF 35(4) — cylindrical R/TT/TRT silk lobes.
//     * Artiukh (2026), "Cocoon" notes — separating front/back light paths and
//       sub-pixel ribbon coverage for gossamer strays.
//
precision highp int;
uniform int uCamMode,uLightMode;
// Supported uniform controls:
//   uResolution, uTime, uCamPos, uCamTarget, uCamFov,
//   uLightPreset (0=Hero, 1=Front/Key, 2=Grazing, 3=Backlit, 4=Custom),
//   uLightDir, uInternalLight (rear lamp boost), uExposure, uLightMask,
//   uSeed, uDebugMode (0=Beauty, 1=Tangent/Normal, 2=Layer ID, 3=Optical Depth)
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
float hash12(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
float vnoise2(vec2 p) {
    vec2 i = floor(p), f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash12(i + vec2(0.0, 0.0)), hash12(i + vec2(1.0, 0.0)), f.x),
        mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), f.x),
        f.y
    );
}
float fbm2(vec2 p) {
    float s = 0.0, a = 0.5;
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        s += a * vnoise2(p);
        p = rot * p * 2.04 + vec2(13.1, 7.7);
        a *= 0.5;
    }
    return s;
}


// Closest distance from ray to segment for stray margin gossamer threads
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

int preset;
struct LightRig {
    vec3 keyDir;  vec3 keyCol;
    vec3 fillDir; vec3 fillCol;
    vec3 backDir; vec3 backCol;
};

LightRig getLightRig() {
    LightRig rig; int mask=uLightMask==0 && uCamFov==0.?7:uLightMask;
    float mKey  = ((mask & 1) != 0) ? 1.0 : 0.0;
    float mFill = ((mask & 2) != 0) ? 1.0 : 0.0;
    float mBack = ((mask & 4) != 0) ? 1.0 : 0.0;
    float rearBoost = clamp(uInternalLight, 0.0, 2.0);

    if (preset == 1) {
        // Front / Key ONLY (same lamp intensity in front of the sheet!)
        rig.keyDir  = normalize(vec3(0.32, 0.42, 0.85));
        rig.keyCol  = vec3(1.00, 0.95, 0.88) * 3.4 * mKey;
        rig.fillDir = normalize(vec3(-0.65, 0.30, 0.65));
        rig.fillCol = vec3(0.52, 0.62, 0.80) * 0.42 * mFill;
        rig.backDir = normalize(vec3(0.0, 0.1, -1.0));
        rig.backCol = vec3(0.0);
    } else if (preset == 2) {
        // Grazing / Raking (skims across the saddle relief & overlapping strands)
        rig.keyDir  = normalize(vec3(0.95, 0.24, 0.20));
        rig.keyCol  = vec3(1.00, 0.90, 0.76) * 3.8 * mKey;
        rig.fillDir = normalize(vec3(-0.60, 0.35, 0.55));
        rig.fillCol = vec3(0.45, 0.58, 0.82) * 0.28 * mFill;
        rig.backDir = normalize(vec3(-0.85, -0.15, -0.50));
        rig.backCol = vec3(1.00, 0.86, 0.68) * 0.65 * mBack;
    } else if (preset == 3) {
        // Backlit (same lamp moved BEHIND the sheet -> dramatic warm transmission through thin windows!)
        rig.keyDir  = normalize(vec3(-0.22, -0.18, -0.96));
        rig.keyCol  = vec3(1.00, 0.90, 0.74) * (3.4 + 1.2 * rearBoost) * mKey;
        rig.fillDir = normalize(vec3(0.35, 0.45, 0.82));
        rig.fillCol = vec3(0.42, 0.52, 0.72) * 0.18 * mFill;
        rig.backDir = normalize(vec3(0.18, 0.22, -0.96));
        rig.backCol = vec3(1.00, 0.84, 0.60) * (1.8 * rearBoost) * mBack;
    } else if (preset == 4) {
        vec3 ld = length(uLightDir) > 0.01 ? normalize(uLightDir) : normalize(vec3(0.35, 0.45, 0.8));
        rig.keyDir  = ld;
        rig.keyCol  = vec3(1.00, 0.94, 0.86) * 3.5 * mKey;
        rig.fillDir = normalize(vec3(-ld.x, 0.35, 0.60));
        rig.fillCol = vec3(0.46, 0.58, 0.78) * 0.32 * mFill;
        rig.backDir = normalize(vec3(-0.12, -0.10, -0.98));
        rig.backCol = vec3(1.00, 0.85, 0.64) * (1.8 * rearBoost) * mBack;
    } else {
        // Hero: warm side-front key + translucent rear lamp showing both silk sheen & thin-zone glow
        rig.keyDir  = normalize(vec3(0.62, 0.48, 0.62));
        rig.keyCol  = vec3(1.00, 0.95, 0.88) * 2.4 * mKey;
        rig.fillDir = normalize(vec3(-0.70, 0.30, 0.55));
        rig.fillCol = vec3(0.46, 0.58, 0.80) * 0.32 * mFill;
        rig.backDir = normalize(vec3(-0.16, -0.12, -0.98));
        rig.backCol = vec3(1.00, 0.86, 0.66) * (2.6 + 1.4 * rearBoost) * mBack;
    }
    return rig;
}


vec3 acesToneMap(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}


// Patch coordinates span [-1,1] on both material axes.
float phase;
vec2 sq2(vec2 x){return x*x;}
float sq(float x){return x*x;}
float gathers(vec2 d,float tilt){
 float r=dot(d,vec2(.59,.41)),t=(d.y-d.x*tilt)/(.34+r);
 float envelope=r*exp(-r*4.45-2.7*t*t);
 return envelope*(.156*sin(9.*t+1.5*r+sin(5.*t))+.036*sin(21.*t-2.*r)+.011*sin(37.*t+.8));
}
vec3 sheet(vec2 q){
 float x=q.x,y=q.y,a=1.-x*x,b=1.-y*y;
 // Move along the approximate normal of the resting saddle. The
 // product of the two edge factors pins both coordinates on every side.
 float lift=a*b*(.056*sin(phase-1.85*x+.55*y)+.008*sin(5.*y+3.*x-phase*2.+2.*x*y));
 float z=.185*x*y-.074*x+.026*y+.047*a*b+lift;
 z+=gathers(1.-q,.79)-gathers(1.+q,1.17)+.68*gathers(1.-q*vec2(-1,1),1.3)-.88*gathers(1.+q*vec2(-1,1),.93);
 return vec3(x*(.774-.121*b)-.057*y+.026*x*y-lift*(.185*y-.074-.094*x*b)/.69,
             y*(.532-.113*a)+.063*x-.036*a-lift*(.185*x+.026-.094*y*a)/.47,z);
}
vec3 lamp(vec3 L,vec3 V,vec3 N,vec3 U,vec3 W,float tau,float blend){
 float d=dot(N,L);
 vec3 H=normalize(L+V+N*.00001);
 float spec=mix(exp(-65.*sq(dot(W,H))),exp(-65.*sq(dot(U,H))),blend);
 return vec3(.86,.91,.97)*((.039+.86*spec)*max(d,0.)+.008)
   +exp(-vec3(.86,1.15,1.6)*tau)*max(-d,0.)*.026;
}
void main(){
 phase=TAU*fract(uTime/3.);
 preset=uLightMode>=2?uLightMode:uLightPreset;
 LightRig r=getLightRig();
 vec3 ro=length(uCamPos-uCamTarget)<.01?uCamTarget+vec3(.25,.32,2.45):uCamPos;
 vec3 F=normalize(uCamTarget-ro),R=normalize(cross(F,abs(F.y)>.999?vec3(0,0,1):vec3(0,1,0))),B=cross(R,F);
 float pixel=2.*tan(radians(uCamFov>1.?uCamFov:36.)*.5)/uResolution.y;
 if(uCamMode==1)pixel*=.092;
 vec2 s=(gl_FragCoord.xy-.5*uResolution)*pixel;
 vec3 D=normalize(F+s.x*R+s.y*B),V=-D;
 vec3 bg=vec3(.004,.007,.011)+vec3(.022,.037,.052)*exp(-20.*dot(s+.16,s+.16));
 // Broad diffused light behind the sample, visible through open interstices.
 vec2 rear=s-vec2(-.078,.047);
 float disk=exp(-24.*dot(rear,rear));
 bg+=vec3(1.,.68,.37)*disk*(preset==3?.19:.003)*length(r.backCol+r.keyCol*max(0.,-r.keyDir.z));
 vec3 col=bg;
 // Intersect the projected material patch, retaining its two material tangents.
 vec3 X=R-s.x*F,Y=B-s.y*F;
 mat3x2 P=transpose(mat2x3(X,Y));
 vec2 q=clamp(s*length(ro)/vec2(.71,.49),-1.,1.);
 vec3 p,U,W;
 for(int i=0;i<7;i++){
    p=sheet(q);
    U=(sheet(q+vec2(.0005,0))-p)*2000.;
    W=(sheet(q+vec2(0,.0005))-p)*2000.;
    mat2 J=mat2(P*U,P*W);
    if(i==6||abs(determinant(J))<.00001)break;
    q=clamp(q-clamp(inverse(J)*(P*(p-ro)),-.38,.38),-1.04,1.04);
 }
 float e=1.-max(abs(q.x),abs(q.y)),aa=max(fwidth(e),.00001);
 // Pack more ends near the longer, highly stressed peripheral paths.
 vec2 grid=q*vec2(147.,98.)*(1.+vec2(.055,.09)*q.yx*q.yx*(.6+.4*q*q));
 grid+=.68*vec2(vnoise2(q*4.+uSeed),vnoise2(q*5.-9.+uSeed))+.19*vec2(vnoise2(q*19.),vnoise2(q*17.+2.));
 float bias=dot(q,vec2(112.,-156.))+3.2*fbm2(q*6.+uSeed)+.32*vnoise2(q*46.);
 float filterBias=1.-smoothstep(.22,.78,fwidth(bias));
 vec2 fw=.00001+sqrt(sq2(dFdx(grid))+sq2(dFdy(grid)));
 vec3 N=normalize(cross(U,W));
 U=normalize(U);W=normalize(W);
 if(dot(N,V)<0.)N=-N;
 float tau=0.,blend=.5;
 if(e>-aa && length(P*(p-ro))<.001 && dot(p-ro,D)>0.){
    float thin=.98*exp(-10.*dot(q+vec2(.36,-.29),q+vec2(.36,-.29)))+.94*exp(-8.*dot(q-vec2(.42,-.27),q-vec2(.42,-.27)))+.54*exp(-20.*dot(q+vec2(.16,.73),q+vec2(.16,.73)));
    thin=clamp(thin+.38*(fbm2(q*6.+uSeed)-.5),0.,.97);
    vec2 id=floor(grid+.5),f=grid-id;
    vec2 variation=vec2(hash12(vec2(id.x+uSeed,17.2)),hash12(vec2(id.y+uSeed,43.6)));
    vec2 yarnNoise=vec2(vnoise2(vec2(id.x,grid.y*.56)),vnoise2(vec2(id.y,grid.x*.58)))-.5;
    variation=mix(vec2(.5),variation,1.-smoothstep(vec2(.26),vec2(.65),fw));
    f+=.058*yarnNoise;
    vec2 resolved=1.-smoothstep(vec2(.125),vec2(.49),fw);
    vec2 radius=(.345-.214*thin)*(.91+.18*variation+.13*yarnNoise*resolved);
    float parity=cos(PI*id.x)*cos(PI*id.y);
    radius*=1.+.085*vec2(-1,1)*parity*cos(PI*f.yx)*min(resolved.x,resolved.y);
    vec2 cover=mix(2.*radius,1.-smoothstep(radius-fw*.56,radius+fw*.56,abs(f)),resolved);
    float over=.5+.5*cos(PI*id.x)*cos(PI*id.y)*min(resolved.x,resolved.y);
    float unionArea=cover.x+cover.y-cover.x*cover.y;
    blend=clamp((cover.y*(1.-cover.x*(1.-over))+.005)/(unionArea+.01),0.,1.);
    vec2 crown=sqrt(max(vec2(0.),1.-sq2(f/radius)));
    // Finer laid silk crossing the gauze on the bias, sparse in thin windows.
    float laid=mix(.068,exp(-sq((fract(bias)-.5)/.038)),filterBias)*(1.-thin);
    laid*=mix(.72,.22+.94*hash11(floor(bias)+uSeed),filterBias);
    float rim=exp(-max(e,0.)*125.);
    tau=.009+.028*(1.-thin)+.14*laid+dot(cover*(.62+.38*mix(vec2(.7),crown,resolved)),vec2(.43))+rim;
    vec2 slope=.17*vec2(-sin(PI*f.x),sin(PI*f.y))*cos(PI*id.x)*cos(PI*id.y)*resolved;
    U=normalize(U+N*slope.x);
    W=normalize(W+N*slope.y);
    // Flattened silk bundles, with shadow on the lower yarn at contact.
    vec2 local=clamp(f/radius,-1.,1.);
    vec2 twist=TAU*((3.1+.64*variation)*local+.39*grid.yx+.76*yarnNoise+variation);
    vec2 silk=(cos(twist)+.56*sin(1.9*twist+variation*9.))*(1.-smoothstep(vec2(.019),vec2(.06),fw));
    vec2 contour=resolved*(.78*(crown-.74)+.31*silk+.24*(variation-.5));
    float occlusion=mix(cover.y*over,cover.x*(1.-over),blend)*min(resolved.x,resolved.y);
    vec2 contact=exp(-9.*max(vec2(0.),abs(f)-radius))*resolved;
    float shade=mix(contact.y*over,contact.x*(1.-over),blend);
    float shine=max(.07,1.+mix(contour.x,contour.y,blend)-.46*shade-.14*occlusion);
    float edge=max(0.,e);
    float cord=exp(-sq((edge-.006)/(.004+aa*.4)));
    shine*=1.-.3*exp(-60.*edge)+.85*cord;
    vec3 c=r.keyCol*lamp(r.keyDir,V,N,U,W,tau,blend)+r.fillCol*lamp(r.fillDir,V,N,U,W,tau,blend)+r.backCol*lamp(r.backDir,V,N,U,W,tau,blend);
    // Open windows have fewer binding filaments between bundles.
    tau*=1.-.38*thin*(1.-rim);
    float opacity=1.-exp(-tau*1.23/max(.47,abs(dot(N,V))));
    vec3 scatter=c*shine*opacity;
    float transmission=1.-opacity;
    if(preset==3){
       transmission=exp(-tau*2.8);
       scatter*=.79;
    }
    vec3 biasT=normalize(U*1.39+W);
    float glint=exp(-46.*sq(dot(biasT,normalize(V+r.keyDir+N*.0001))));
    scatter+=r.keyCol*laid*(.026+.069*glint);
    col=mix(bg,bg*transmission+scatter,smoothstep(-aa*.55,aa*.55,e));
 }
 // Free silk filaments bridging the bowed selvages.
 for(int i=0;i<16;i++){
   float j=float(i)+uSeed;
   float l=-.97+1.48*hash11(j*4.23+1.1),h=min(.985,l+.22+.4*hash11(j*3.27+4.));
   float side=i%2==0?1.:-1.;
   vec3 a=sheet(i%4<2?vec2(l,side):vec2(side,l));
   vec3 b=sheet(i%4<2?vec2(h,side):vec2(side,h));
   vec3 hit=raySegClosest(ro,D,a,b);
   float px=max(.00001,pixel*hit.y);
   float weight=min(.56,.00049/px)*exp(-sq(hit.x/(px*.62+.00018)));
   if(e<0.||hit.y<length(p-ro))col=mix(col,vec3(.43,.44,.42),weight*.74);
 }
 for(int i=0;i<4;i++){
   vec2 k=vec2(i%2,i/2)*2.-1.;
   vec3 A=sheet(k),C=A+vec3(k*.98,.08);
   vec3 h=raySegClosest(ro,D,A,C);
   float w=max(.00001,pixel*h.y);
   col=mix(col,vec3(.42,.39,.32)*(.44+.56*exp(-sq(h.x/.0012)))*(.85+.15*cos(640.*h.z)),1.-smoothstep(.002-w*.5,.002+w*.5,h.x));
 }
 if(uDebugMode==1)col=.5+.5*U;
 if(uDebugMode==2)col=vec3(blend,1.-blend,.1);
 if(uDebugMode==3)col=vec3(tau*.5,1.-tau*.5,.25);
 if(uDebugMode>0 && tau==0.)col=vec3(.04);
 if(uDebugMode==0)col=pow(acesToneMap(max(vec3(0),col*(uExposure>.05?uExposure:1.))),vec3(1./2.2));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1);
}
