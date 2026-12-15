#version 300 es
// metals/04 | Anodized titanium interference finish
// Original six-band Airy model retained. Hash: David Hoskins.
// SDF conventions: Inigo Quilez. ACES fit: Krzysztof Narkowicz.
// See glsl-studies/credit.md and THIRD_PARTY_NOTICES.md.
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

// ============================================================================
// Hashing & Procedural Micro-Surface Noise
// ============================================================================
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float valueNoise(vec2 p) {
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
    float s = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        s += a * valueNoise(p);
        p = m * p * 2.04 + 13.7;
        a *= 0.5;
    }
    return s;
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

vec2 cMul(vec2 a, vec2 b) { return vec2(a.x * b.x - a.y * b.y, a.x * b.y + a.y * b.x); }
vec2 cDiv(vec2 a, vec2 b) { return vec2(a.x * b.x + a.y * b.y, a.y * b.x - a.x * b.y) / max(dot(b, b), 1e-6); }

// Single-wavelength Airy thin-film reflectance for Air -> TiO2(n1, d) -> Ti(n2 + i*k2)
float airyReflectance(float lambdaNm, float dNm, float cosTheta0, float n1, float n2, float k2) {
    float sin2Theta0 = max(0.0, 1.0 - cosTheta0 * cosTheta0);
    float cosTheta1 = sqrt(max(0.001, 1.0 - sin2Theta0 / (n1 * n1)));

    // Air -> TiO2 Fresnel (s and p polarizations)
    float r01s = (cosTheta0 - n1 * cosTheta1) / (cosTheta0 + n1 * cosTheta1);
    float r01p = (n1 * cosTheta0 - cosTheta1) / (n1 * cosTheta0 + cosTheta1);

    // TiO2 -> Ti complex Fresnel (effective s and p)
    vec2 nTi = vec2(n2, k2);
    vec2 nFilmS = vec2(n1 * cosTheta1, 0.0);
    vec2 nFilmP = vec2(n1 / cosTheta1, 0.0);
    // Approximate transmitted angle in dense metal (~cosTheta2 near 1)
    vec2 r12s = cDiv(nFilmS - nTi, nFilmS + nTi);
    vec2 r12p = cDiv(nTi - nFilmP, nTi + nFilmP);

    // Optical phase thickness across TiO2 film
    float delta = (4.0 * PI * n1 * dNm * cosTheta1) / lambdaNm;
    vec2 expI = vec2(cos(delta), sin(delta));

    // Airy summation for s-pol
    vec2 r12sE = cMul(r12s, expI);
    vec2 rs = cDiv(vec2(r01s, 0.0) + r12sE, vec2(1.0, 0.0) + r01s * r12sE);

    // Airy summation for p-pol
    vec2 r12pE = cMul(r12p, expI);
    vec2 rp = cDiv(vec2(r01p, 0.0) + r12pE, vec2(1.0, 0.0) + r01p * r12pE);

    return 0.5 * (dot(rs, rs) + dot(rp, rp));
}

// 6-band spectral integration of TiO2 thin-film interference -> linear sRGB reflectance
vec3 evalTiO2Interference(float dNm, float cosTheta) {
    // 6 wavelengths spanning visible spectrum (nm)
    // TiO2 anodic dispersion n1(lambda), Ti substrate n2(lambda), k2(lambda)
    float r640 = airyReflectance(640.0, dNm, cosTheta, 2.34, 2.72, 3.80);
    float r595 = airyReflectance(595.0, dNm, cosTheta, 2.37, 2.60, 3.58);
    float r550 = airyReflectance(550.0, dNm, cosTheta, 2.41, 2.48, 3.36);
    float r510 = airyReflectance(510.0, dNm, cosTheta, 2.45, 2.38, 3.18);
    float r475 = airyReflectance(475.0, dNm, cosTheta, 2.50, 2.29, 3.04);
    float r445 = airyReflectance(445.0, dNm, cosTheta, 2.56, 2.22, 2.94);

    // Smooth CIE-inspired spectral-to-linear-sRGB weights (normalized so flat 1.0 -> white)
    vec3 col =
        r640 * vec3(0.58, 0.04, 0.00) +
        r595 * vec3(0.42, 0.24, 0.00) +
        r550 * vec3(0.08, 0.46, 0.02) +
        r510 * vec3(-0.08, 0.28, 0.16) +
        r475 * vec3(0.00, 0.04, 0.46) +
        r445 * vec3(0.00, -0.06, 0.36);

    // Clamp tiny negative gamut excursions and boost subtle physical chroma clarity
    col = max(col, vec3(0.035));
    // Mode 1: pure neutral metallic grayscale (strip interference chroma)
    if (uLightMode == 1) {
        float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));
        col = vec3(mix(0.42, 0.78, lum));
    }
    // Preserve metallic Titanium reflectivity envelope
    return clamp(col, vec3(0.035), vec3(0.96));
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// Five separately finished coupons. Dimensions in units of 50 mm.
float zone(float x){return clamp(floor(x/.52+.5),-2.,2.);}
float height(float i){return .30+.07*i;}
float profile(vec2 p,vec2 b,float r){
    vec2 d=abs(p)-b+r;
    return length(max(d,0.))+min(max(d.x,d.y),0.)-r;
}
float cut(float side,float y,float depth,float bevel){
    float wall=smax(side,(side-y-bevel)*.707107,.004);
    return smax(wall,-y-depth,.009);
}
float metal(vec3 p){
    float d=10.;
    for(int j=-2;j<=2;j++){
        float i=float(j),h=height(i);
        float edge=profile(p.xz-vec2(.52*i,0),vec2(.255,.66),.044);
        float end=max(p.y-h,-p.y);
        d=min(d,smax(max(edge,end),.707107*(edge+end+.014),.005));
    }
    float i=zone(p.x);
    vec2 q=p.xz-vec2(i*.52,0);
    float y=p.y-height(i);
    // Tools are confined to the interior of their stock.
    if(y<.045){
        float well=profile(q-vec2(0,.337),vec2(.165,.205),.058);
        float disk=length(q+vec2(0,.268))-.169;
        float tool=min(cut(well,y,.058,.019),cut(disk,y,.036,.014));
        if(abs(i)>1.5){
            float bore=length(q-vec2(sign(i)*.139,-.549))-.038;
            tool=min(tool,cut(bore,y,.122,.019));
        }
        d=smax(d,-tool,.003);
        float groove=(abs(p.z-.02)-.010-y)*.707107;
        d=smax(d,-groove,.002);
    }
    return d;
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.00042;
    return normalize(k.xyy*metal(p+e*k.xyy)+k.yyx*metal(p+e*k.yyx)
                    +k.yxy*metal(p+e*k.yxy)+k.xxx*metal(p+e*k.xxx));
}

float bell(float x){return exp(-x*x);}
float phase;
float shadow(vec3 p,vec3 l,float k){
    float t=.005,a=1.;
    for(int j=0;j<26;j++){
        float d=metal(p+l*t);
        d+=smoothstep(.45,.9,p.y+l.y*t)*.45;
        a=min(a,k*d/t);
        if(a<.01||t>3.5||p.y+l.y*t>.9)break;
        t+=max(.005,d);
    }
    return clamp(a,0.,1.);
}
float film(float i){
    return (i< -1.5?28.:i< -.5?53.:i<.5?117.:i<1.5?149.:186.)+120.*uOpen;
}
// Reflection of a translating strip diffuser with a soft skirt, plus fixed edge cards.
vec3 studio(vec3 p,vec3 r,float blur){
    float x=p.x+1.65*r.x+.44*p.z-.59-1.68*sin(phase);
    float w=.19+blur;
    float strip=.49/w*bell(x/w)+.58*bell(x/.75);
    float edge=bell((r.y+.19*p.z-.22)/(.096+blur*.42));
    float rim=bell((r.z+.23*p.z-.75)/(.084+blur*.38));
    float top=.107+.48*bell((r.z+.36*p.z+.51)/.37);
    if(uLightMode==2){strip*=.36;edge*=3.;top*=.56;}
    if(uLightMode==3){strip*=.42;top=.14+1.75*bell((r.z+.38*p.z+.87)/.26);}
    vec3 light=vec3(top+strip)+vec3(.83,.91,1.)*edge*2.2+vec3(1,.94,.85)*rim*2.3;
    float floorLight=.054+.21*bell((r.x+.36*p.x-.18)/.34)+.075*bell((p.y-.12)/.14);
    return mix(vec3(floorLight),light,smoothstep(-.26,.07,r.y));
}
// Laser-marked nominal formation voltages on the front datums.
float lineDist(vec2 p,vec2 a,vec2 b){
    vec2 e=b-a;
    return length(p-a-e*clamp(dot(p-a,e)/dot(e,e),0.,1.));
}
float numeral(vec2 p,int mask){
    float d=10.;
    if((mask&1)!=0)d=min(d,lineDist(p,vec2(-.48,1),vec2(.48,1)));
    if((mask&2)!=0)d=min(d,lineDist(p,vec2(.48,1),vec2(.48,0)));
    if((mask&4)!=0)d=min(d,lineDist(p,vec2(.48,0),vec2(.48,-1)));
    if((mask&8)!=0)d=min(d,lineDist(p,vec2(-.48,-1),vec2(.48,-1)));
    if((mask&16)!=0)d=min(d,lineDist(p,vec2(-.48,0),vec2(-.48,-1)));
    if((mask&32)!=0)d=min(d,lineDist(p,vec2(-.48,1),vec2(-.48,0)));
    if((mask&64)!=0)d=min(d,lineDist(p,vec2(-.48,0),vec2(.48,0)));
    return d;
}
float label(vec2 p,float i){
    p/=.026;
    int code=i< -1.5?6:i< -.5?91:i<.5?109:i<1.5?7:111;
    float d=min(numeral(p+vec2(1.60,0),code),numeral(p,109));
    d=min(d,lineDist(vec2(abs(p.x-1.94),p.y),vec2(0,-1),vec2(.64,1)));
    return 1.-smoothstep(.065,.19,d);
}
vec3 finish(vec3 p,vec3 n,vec3 v){
    float i=zone(p.x);
    vec2 q=p.xz-vec2(i*.52,-.268);
    float y=p.y-height(i);
    float disk=(1.-smoothstep(.168,.17,length(q)))*smoothstep(.028,.034,-y)*max(n.y,0.);
    float blast=smoothstep(.016,.024,p.z)*smoothstep(.76,.99,n.y);
    vec2 uv=vec2(p.x+.12*p.z,p.y+p.z);
    float grain=valueNoise(uv*392.)-.5;
    float mill=valueNoise(vec2(p.x*13.,(p.y+p.z)*290.))-.5;
    float lathe=valueNoise(vec2(length(q)*410.,2.))-.5;
    mill=mix(mill,lathe,disk);
    vec3 across=mix(vec3(0,0,1),normalize(vec3(q.x,.0001,q.y)),disk);
    vec3 micro=across*mill*.066+vec3(.014,0,.012)*grain;
    micro=mix(micro,vec3(grain,0,valueNoise(uv*257.+13.)-.5)*.105,blast);
    vec3 ns=normalize(n+micro);
    vec3 r=reflect(-v,ns);
    float thick=film(i)+4.8*(fbm2(p.xz*4.+p.y)-.47)+2.*smoothstep(.58,.66,abs(p.z));
    vec3 f=evalTiO2Interference(thick,clamp(dot(ns,v),.02,1.));
    f=max(vec3(.016),mix(vec3(dot(f,vec3(.25,.6,.15))),f,1.17));
    float ao=1.;
    for(int j=1;j<=4;j++){
        float t=.009*float(j*j);
        ao-=.22*clamp(1.-metal(p+n*t)/t,0.,1.);
    }
    float vis=shadow(p+n*.002,reflect(-v,n),3.);
    float blur=.055+.26*blast+.052*abs(n.y);
    vec3 env=studio(p,r,blur);
    vec3 l=normalize(vec3(.44+1.3*sin(phase),1.6,-1.)-p);
    vec3 halfV=normalize(l+v);
    float fan=bell(dot(halfV,vec3(across.z,0,-across.x))/.104);
    env=mix(env,.47*env+vec3(.23+1.86*fan),disk);
    float tooth=1.+mix(.245*mill,.25*grain,blast);
    vec3 col=f*(env*(.13+.87*vis)+.046+.048*blast+.072*bell((n.y-.707)/.14))*ao*tooth;
    if(p.z>.6598){
        float mark=label(vec2(q.x,p.y-.081),i);
        col=mix(col,vec3(.5+.1*grain),.8*mark);
    }
    return col;
}
vec3 ground(vec3 p){
    float d=profile(p.xz,vec2(1.295,.66),.044);
    vec3 l=normalize(uLightMode==2?vec3(.95,.29,-.4):vec3(.65,1.,-1.));
    float sh=shadow(p+vec3(0,.002,0),l,3.);
    float g=fbm2(p.xz*8.)+.35*valueNoise(p.xz*196.);
    float pool=bell((p.x+.55*p.z+.8)*.57);
    vec3 base=vec3(.039,.048,.061)*(.64+.52*g)*(.6+.61*pool);
    return base*(.44+.56*sh)*(.4+.6*smoothstep(0.,.19,d));
}
vec3 sampleRay(vec2 pixel){
    vec2 uv=(pixel-.5*uResolution)/uResolution.y;
    bool macro=uCamMode==1;
    vec3 aim=macro?vec3(.05,.29,-.052):vec3(0,.16,.015);
    vec3 eye=normalize(vec3(-.43,.98,1.));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    float dist=macro?3.:6.4;
    vec3 ro=aim+eye*dist;
    float scale=macro?1.01:2.57;
    vec3 rd=normalize(-eye*dist+scale*(uv.x*right+uv.y*up));
    float t=(.442-ro.y)/rd.y;
    float limit=-ro.y/rd.y;
    for(int j=0;j<100;j++){
        vec3 p=ro+t*rd;
        float d=metal(p);
        if(t>=limit)break;
        if(d<.00012)return finish(p,normalAt(p),-rd);
        t+=d*.94;
    }
    return ground(ro+limit*rd);
}
void main(){
    phase=TAU*fract(uTime/3.)-2.51;
    vec2 a=vec2(.375,.125), b=vec2(-.125,.375);
    vec2 p=gl_FragCoord.xy;
    vec3 c=.25*(sampleRay(p+a)+sampleRay(p-a)+sampleRay(p+b)+sampleRay(p-b));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(.963*acesToneMap(max(c*.69,vec3(.006))),vec3(.454545)),1);
}
