#version 300 es
// Fiber-optic faceplate bundle | electronics/10
// Original chart glyphs, geometry and hex packing from glsl-studies.
// David Hoskins hash, Krzysztof Narkowicz ACES fit, Inigo Quilez normal.
// See THIRD_PARTY_NOTICES.md and credit.md in gokayfem/glsl-studies.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// -----------------------------------------------------------------------------
// Constants & Scene Parameters
// -----------------------------------------------------------------------------
const float PI = 3.14159265359;
const float CARD_H = 0.016;
const float CARD_RAD = 0.002;
const float CARD_TOP = CARD_H + 2.0*CARD_RAD;
const vec2  CARD_HALF = vec2(1.34, 0.96);
const float CARD_CORNER = 0.038;

const float PUCK_R = 0.74;
const float PUCK_H = 0.435;
const float PUCK_CH = 0.018;
const float PUCK_RAD = 0.0035;

// -----------------------------------------------------------------------------
// Hash & Procedural Noise
// -----------------------------------------------------------------------------
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float noise2D(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash12(i + vec2(0.0, 0.0)), hash12(i + vec2(1.0, 0.0)), u.x),
        mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x),
        u.y
    );
}

// -----------------------------------------------------------------------------
// Puck Motion (uOpen slides faceplate laterally across the target card)
// -----------------------------------------------------------------------------
vec2 getPuckCenter() {
    float s = smoothstep(0.0, 1.0, clamp(uOpen, 0.0, 1.0));
    float travel=0.5-0.5*cos(2.*PI*fract(uTime/3.)-0.8*PI);
    return mix(vec2(-.08,.02)+vec2(.49,-.065)*travel,vec2(.56,-.06)-vec2(.12,-.025)*travel,s);
}

// -----------------------------------------------------------------------------
// 2D SDF Primitives for High-Contrast Optical Target Card
// -----------------------------------------------------------------------------
float sdBox2D(vec2 p, vec2 b) {
    vec2 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
}

float sdSegment2D(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a;
    vec2 ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}

float sdRing2D(vec2 p, float r, float halfW) {
    return abs(length(p) - r) - halfW;
}

// Bold geometric DIN-style glyphs (normalized roughly to [-0.5, 0.5] x [-0.7, 0.7])
float glyphF(vec2 p) {
    float d = sdSegment2D(p, vec2(-0.36, -0.62), vec2(-0.36, 0.62));
    d = min(d, sdSegment2D(p, vec2(-0.36, -0.62), vec2(0.38, -0.62)));
    d = min(d, sdSegment2D(p, vec2(-0.36, -0.02), vec2(0.24, -0.02)));
    return d - 0.125;
}

float glyphO(vec2 p) {
    vec2 q = abs(p) - vec2(0.02, 0.24);
    float d = abs(length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 0.38);
    return d - 0.125;
}

float glyphP(vec2 p) {
    float d = sdSegment2D(p, vec2(-0.36, -0.62), vec2(-0.36, 0.62));
    d = min(d, sdSegment2D(p, vec2(-0.36, -0.62), vec2(0.10, -0.62)));
    d = min(d, sdSegment2D(p, vec2(-0.36, 0.02), vec2(0.10, 0.02)));
    vec2 q = p - vec2(0.10, -0.30);
    float arc = abs(length(q) - 0.32);
    if (q.x < 0.0) arc = min(length(q - vec2(0.0, -0.32)), length(q - vec2(0.0, 0.32)));
    d = min(d, arc);
    return d - 0.125;
}

float glyph1(vec2 p) {
    float d = sdSegment2D(p, vec2(0.05, -0.62), vec2(0.05, 0.62));
    d = min(d, sdSegment2D(p, vec2(-0.26, -0.34), vec2(0.05, -0.62)));
    d = min(d, sdSegment2D(p, vec2(-0.26, 0.62), vec2(0.32, 0.62)));
    return d - 0.12;
}

float glyph0(vec2 p) {
    vec2 q = abs(p) - vec2(0.0, 0.26);
    float d = abs(length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 0.36);
    // Subtle precision slash through zero
    float sl = sdSegment2D(p, vec2(-0.20, 0.24), vec2(0.20, -0.24));
    return min(d - 0.12, sl - 0.055);
}

// -----------------------------------------------------------------------------
// Printed Calibration Target Card Texture (Crisp High-Contrast Red & Black)
// -----------------------------------------------------------------------------
float mask(float d,float w){return 1.-smoothstep(-w,w,d);}
vec3 chart(vec2 p,float w){
    vec2 a=abs(p);
    float r=length(p);
    float k=abs(sdBox2D(p,vec2(1.265,.885)))-.006;
    float red=abs(sdBox2D(p,vec2(1.24,.86)))-.002;
    vec2 q=a-vec2(1.136,.748);
    k=min(k,min(abs(length(q)-.041)-.004, max(min(abs(q.x),abs(q.y))-.003,length(q)-.07)));
    // Interrupt the vertical rule around the legend.
    red=min(red,min(max(a.y-.007,a.x-1.21),max(a.x-.007,max(.51-a.y,a.y-.695))));
    red=min(red,abs(r-.571)-.009);
    red=min(red,r-.034);
    float tick=abs(p.x-.05*round(p.x/.05));
    float major=abs(p.x-.25*round(p.x/.25));
    k=min(k,max(max(tick-.003,a.y-(major<.02?.046:.026)),max(.225-a.x,a.x-1.16)));
    k=min(k,abs(r-.184)-.005);
    k=min(k,max(max(r-.141,.048-r),-sign(p.x)*p.y));
    float size=.156;
    vec2 g=(p-vec2(0,-.336))/size;
    k=min(k,size*min(glyphO(g),min(glyphF(g+vec2(1.34,0)),glyphP(g-vec2(1.34,0)))));
    g=(p-vec2(0,.338))/.154;
    red=min(red,.154*min(glyph1(g+vec2(.64,0)),glyph0(g-vec2(.64,0))));
    // Orthogonal line pairs with progressively finer pitch.
    for(int j=0;j<3;j++){
        float t=.028-.006*float(j);
        vec2 b=a-vec2(.695+.192*float(j),.247);
        if(p.x*p.y>0.) b=b.yx;
        b.x-=clamp(round(b.x/(2.*t)),-1.,1.)*2.*t;
        k=min(k,sdBox2D(b,vec2(.5*t,2.5*t)));
    }
    vec2 strip=p-vec2(.0,.802);
    float box=sdBox2D(strip,vec2(.96,.033));
    k=min(k,abs(box)-.003);
    k=min(k,max(box,(abs(fract(p.x/.192+.25)-.5)-.25)*.192));
    // Graduated ruling at the opposite margin
    float f=abs(p.x-.02*round(p.x/.02));
    float h=abs(p.x-.1*round(p.x/.1))<.009?.08:.037;
    k=min(k,max(max(f-.002,a.x-.965),max(-.788-p.y,p.y+.788-h)));
    vec3 paper=vec3(.87,.82,.71);
    return mix(mix(paper,vec3(.009,.011,.015),mask(k,w)),vec3(.75,.021,.006),mask(red,w));
}
vec4 hexGrid(vec2 p) {
    const vec2 s = vec2(1.0, 1.73205080757);
    const vec2 hs = s * 0.5;
    vec2 a = mod(p, s) - hs;
    vec2 b = mod(p - hs, s) - hs;
    vec2 gv = (dot(a, a) < dot(b, b)) ? a : b;
    vec2 id = p - gv;
    return vec4(gv, id);
}

float sdHexagon(vec2 p) {
    p = abs(p);
    return max(dot(p, vec2(0.5, 0.86602540378)), p.x);
}

// -----------------------------------------------------------------------------
// 3D Signed Distance Field
// -----------------------------------------------------------------------------
float sdCard(vec3 p) {
    vec2 q = abs(p.xz) - (CARD_HALF - CARD_CORNER);
    float d2 = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - CARD_CORNER;
    vec2 w = vec2(d2, abs(p.y - CARD_H * 0.5 - CARD_RAD) - CARD_H * 0.5);
    return min(max(w.x, w.y), 0.0) + length(max(w, 0.0)) - CARD_RAD;
}

float sdFaceplate(vec3 p, vec2 center) {
    float x = length(p.xz - center);
    float halfH = PUCK_H * 0.5;
    float y = abs(p.y - (CARD_TOP + halfH));
    float R0 = PUCK_R - PUCK_RAD;
    float H0 = halfH - PUCK_RAD;
    float dx = x - R0;
    float dy = y - H0;
    float dc = (dx + dy + PUCK_CH) * 0.70710678;

    if (dx <= 0.0 && dy <= 0.0 && dc <= 0.0) {
        return max(max(dx, dy), dc) - PUCK_RAD;
    }
    float dTop   = length(vec2(max(x - (R0 - PUCK_CH), 0.0), dy));
    float dSide  = length(vec2(dx, max(y - (H0 - PUCK_CH), 0.0)));
    vec2 pa = vec2(x - (R0 - PUCK_CH), y - H0);
    vec2 ba = vec2(PUCK_CH, -PUCK_CH);
    float t = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    float dChamf = length(pa - ba * t);
    return min(min(dTop, dSide), dChamf) - PUCK_RAD;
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
float pixel;
vec2 center;
vec3 key;
float sq(float x){return x*x;}
float dist(vec3 p){return sdFaceplate(p,center);}
vec3 normalAt(vec3 p){
    vec2 e=vec2(1,-1);
    float h=.00035;
    return normalize(e.xyy*dist(p+e.xyy*h)+e.yyx*dist(p+e.yyx*h)
                    +e.yxy*dist(p+e.yxy*h)+e.xxx*dist(p+e.xxx*h));
}
float shade(vec2 p){
    vec2 b=key.xz*PUCK_H/key.y;
    float t=clamp(dot(center-p,b)/dot(b,b),0.,1.);
    float d=length(p+b*t-center)-PUCK_R;
    float a=.016+.16*t;
    return (.27+.73*smoothstep(-a,a,d))*(1.-.68*exp(-max(0.,length(p-center)-.722)*23.));
}
vec3 base(vec2 p,float w){
    float grain=noise2D(p*344.)-.5;
    float edge=sdBox2D(p,CARD_HALF-CARD_CORNER)-CARD_CORNER;
    float shadow=shade(p);
    vec3 bench=vec3(.023,.035,.052)*(.64+.48*noise2D(p*5.)+.28*grain+.19*noise2D(p*92.));
    bench*=1.-.78*exp(-max(edge,0.)*43.);
    vec3 ink=chart(p,w)*(.73-.12*p.x+.12*grain);
    return mix(bench,ink,mask(edge,w))*shadow;
}
vec3 optic(vec3 p,vec3 v,float w){
    vec2 l=p.xz-center;
    vec3 n=normalAt(p);
    vec3 r=reflect(-v,n);
    float cosV=clamp(dot(n,v),0.,1.);
    float F=.05+.95*pow(1.-cosV,5.);
    float z=(p.y-CARD_TOP)/PUCK_H;
    const float pitch=.0125;
    vec4 cell=hexGrid(l/pitch);
    vec2 id=round(cell.zw*vec2(2.,1.15470054));
    float gain=hash12(id);
    float h=mix(length(cell.xy),sdHexagon(cell.xy),.55);
    float aa=w/pitch;
    float core=mask(h-.436,aa*.56);
    float resolve=1.-smoothstep(.19,.48,aa);
    core=mix(.745,core,resolve);
    vec2 at=center+mix(l,cell.zw*pitch,resolve);
    vec3 ink=chart(at,max(.0065,w*.7));
    float light=uLightMode==2?.57:uLightMode==3?.82:1.;
    float aperture=smoothstep(.38,.74,v.y);
    vec3 signal=ink*exp(-PUCK_H*vec3(.55,.15,.13))*(.49+.16*aperture)*light;
    signal*=1.+(.19*(gain-.5)-.06*h)*resolve;
    vec3 face=mix(vec3(.023,.041,.052)+signal*.13,signal,core);
    // A narrow strip and broad diffuser reflected in the polished output plane.
    float u=r.x+.36*r.z+.22*p.x;
    float band=mask(abs(u+.655)-.037,.012)+.42*mask(abs(u+.584)-.009,.006);
    vec3 sky=vec3(.073,.119,.159)+vec3(1.4,1.73,2.)*(band+.74*smoothstep(.065,.19,u));
    if(uLightMode==3)sky+=vec3(.9,1.,1.1)*smoothstep(.0,.7,-l.y);
    face=face*(1.-F)+sky*F;
    if(n.y>.9999)return face;
    vec3 radial=normalize(vec3(l.x,0,l.y));
    float sideView=clamp(dot(v,radial),.0,1.);
    float relief=(core-.74)*.51+(gain-.5)*.63*resolve;
    float stria=1.+relief*smoothstep(.04,.45,sideView);
    float keyLight=max(0.,dot(radial,key));
    float x=dot(radial,vec3(v.z,0.,-v.x))/length(v.xz);
    float glint=1.8*exp(-sq((x+.52)/.19))+.57*exp(-sq((x-.72)/.09));
    float line=mask(abs(x+.43)-.036,.027)+.42*mask(abs(x+.34)-.009,.012);
    vec3 wall=vec3(.012,.035,.047)*(.45+keyLight+glint)*stria;
    wall+=vec3(.08,.155,.19)*(glint*.6+line)*(.38+.62*z)*stria;
    // Downward reflection intersects the printed plane outside the contact patch.
    vec2 bounce=p.xz+r.xz*(p.y-CARD_TOP)/max(.01,-r.y);
    float blur=.004+.048*z;
    wall+=base(bounce,blur)*(.048+.12*F)*(.38+.62*z);
    wall+=ink*vec3(.037,.099,.091)*exp(-9.*(1.-z))*stria;
    wall*=.16+.84*smoothstep(.005,.21,z);
    wall+=vec3(.12,.23,.27)*pow(1.-sideView,5.)*(.32+z);
    float bevel=smoothstep(.01,.38,n.y)*(1.-smoothstep(.87,.9999,abs(n.y)));
    vec3 edge=vec3(.025,.072,.089)*stria+ink*core*.109;
    edge+=vec3(.68,.92,1.)*(.08+.8*mask(abs(r.x+.42)-.17,.055)+1.2*mask(abs(r.x-.61)-.085,.03)+.52*glint);
    edge+=vec3(.6,.93,1.)*smoothstep(.78,.98,abs(n.y));
    return mix(mix(wall,face,smoothstep(.81,.9999,n.y)),edge,bevel);
}
vec3 draw(vec2 uv){
    bool closeup=uCamMode==1;
    vec3 target=vec3(.085+.18*smoothstep(0.,1.,uOpen),.215,0.);
    if(closeup)target=vec3(center.x+.18,.435,center.y+.291);
    vec3 view=normalize(closeup?vec3(.38,.96,1.):vec3(.35,1.13,1.));
    vec3 right=normalize(cross(vec3(0,1,0),view));
    float range=closeup?2.9:4.3;
    vec3 eye=target+view*range;
    vec3 ray=normalize(uv.x*right+uv.y*cross(view,right)-view*range);
    float t=(CARD_TOP+PUCK_H-eye.y)/ray.y;
    float end=(CARD_TOP-eye.y)/ray.y;
    for(int i=0;i<85;i++){
        vec3 p=eye+t*ray;
        float d=dist(p);
        if(d<.00006)return optic(p,-ray,pixel*t/range);
        t+=d;
        if(t>end)break;
    }
    vec3 q=eye+end*ray;
    float w=pixel*end/range*.58;
    if(sdCard(q)<.0001)return base(q.xz,w);
    vec3 b=eye-ray*(eye.y/ray.y);
    if(sdCard(b+vec3(0,CARD_RAD,0))<.0001)return vec3(.23,.21,.18)*shade(b.xz);
    return base(b.xz,w);
}
void main(){
    center=getPuckCenter();
    key=normalize(uLightMode==2?vec3(-1,.29,.2):uLightMode==3?vec3(.13,.68,-1):vec3(-.78,1.,.38));
    pixel=(uCamMode==1?.735:1.966)/uResolution.y;
    vec2 q=gl_FragCoord.xy-uResolution*.5;
    vec3 c=vec3(0);
    for(int j=0;j<4;j++){
        vec2 a=vec2(float(j)-1.5,0.);
        a.y=(j==0?-.5:j==1?1.5:j==2?-1.5:.5);
        c+=.25*draw((q+.25*a)*pixel);
    }
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(acesToneMap(c),vec3(1./2.2)),1.);
}
