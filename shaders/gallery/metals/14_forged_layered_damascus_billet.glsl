#version 300 es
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
        p = rot * p * 2.04 + vec2(12.3, 6.7);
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
        p = m * p * 2.02 + vec3(7.4, 15.1, 4.3);
        a *= 0.5;
    }
    return v;
}

// Forged layered damascus billet | inspection under a traversing strip light
// Narkowicz ACES fit, Hoskins hashes and Quilez distance primitives.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-metals-lib-14-forged-layered-damascus-billet
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

// -----------------------------------------------------------------------------
// True 3D Volumetric Forged Damascus Lamination Field (1095 + 15N20 Steel)
float evalHammerDimples(vec3 p) {
    vec2 hp = p.xz * 7.2 + vec2(3.1, 1.7);
    vec2 hi = floor(hp);
    vec2 hf = hp - hi;
    float depth = 0.0;
    for (int gy = -1; gy <= 1; gy++) {
        for (int gx = -1; gx <= 1; gx++) {
            vec2 g = vec2(float(gx), float(gy));
            vec2 cell = hi + g;
            vec2 rnd = hash22(cell + vec2(2.9, 14.3));
            vec2 diff = g + 0.16 + 0.68 * rnd - hf;
            float rad = mix(0.68, 0.96, hash12(cell + vec2(9.1, 4.7)));
            float nr = length(diff) / rad;
            if (nr < 1.09) {
                float bowl = (1.0 - nr * nr);
                // Smooth-max overlapping spherical hammer dents
                float k = 0.18;
                float h = clamp(0.5 + 0.5 * (bowl - depth) / k, 0.0, 1.0);
                depth = mix(depth, bowl, h) + k * h * (1.0 - h);
            }
        }
    }
    return 0.0068 * (0.45 - depth);
}

// Swept curved plunge-line x coordinate separating brut-de-forge heel from ground bevel/flat
float getPlungeX(float z) {
    return -0.36 + 0.11 * smoothstep(-0.34, 0.34, z) - 0.045 * (z * z) / 0.12;
}

// Material IDs: 1 = ground & acid-etched Damascus face, 2 = raw brut-de-forge hammered heel
float mapHero(vec3 p){
    float t=smoothstep(.22,.92,p.x);
    float height=.279-.013*t;
    float raw=1.-smoothstep(-.06,.0,p.x-getPlungeX(p.z));
    float d=sdRoundBox(p-vec3(0,height*.5,0),vec3(.887,height*.5-.017,.313-.032*t),.017);
    d=smax(d,(-p.x-.87+.15*abs(p.z))*.98,.042);
    d=smax(d,(p.x-.868+.29*p.z)*.96,.015);
    float slope=smax(0.,p.z+.035,.038);
    float cut=smin(.88*(p.x-getPlungeX(p.z)),.86*(p.y-.252+.49*slope),.066);
    d=smax(d,cut,.016);
    vec3 q=p-vec3(clamp(p.x,-.185,.655),.311,-.172);
    d=smax(d,.092-length(q),.012);
    if(raw>.0 && abs(d)<.03)
        d+=raw*smoothstep(.025,.14,p.y)*(1.65*evalHammerDimples(p)+.0028*(noise3(p*22.)-.5));
    return d;
}
vec3 calcNormalHero(vec3 p) {
    const float e = 0.00055;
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

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
float sq(float a){return a*a;}
float strata(vec3 p){
    // Stretched depressions from separate die impressions, carried along the draw.
    vec2 u=p.xz*vec2(3.06,4.78)+vec2(1.13,3.52);
    float w=fbm2(u*.87+4.8)-.47;
    u+=vec2(.46*w,.78*w+.17*sin(3.2*p.x));
    float pull=0.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 id=floor(u)+vec2(i,j);
        vec2 v=u-id-.17-.66*hash22(id);
        float h=hash12(id+7.7);
        pull+=(h>.33?1.:-.78)*exp(-dot(v,v)*(7.+6.*h));
    }
    float fold=sin(9.*p.x-4.*p.z+5.*w)+.4*sin(16.*p.x+7.*p.z+3.*w);
    float L=p.y+.053*pull+.016*fold+.12*w+.014*(fbm3(p*vec3(9,5,14))-.5);
    return L*mix(72.,92.,clamp(uOpen,0.,1.))+.24*sin(L*90.)+.14*sin(L*171.);
}
float scan;
vec3 lamps(vec3 p,vec3 r,float blur){
    vec3 d=normalize(r+.62*(p-vec3(0,.18,0)));
    float x=d.x+.22*d.z;
    float key=exp(-sq((x-scan)/(.145+blur)))*smoothstep(.04,.66,d.y);
    float bar=exp(-sq((x+.87)/(.072+blur)))*smoothstep(-.6,.15,d.y);
    float rim=exp(-sq((d.y-.17)/(.08+blur)));
    vec3 light=vec3(.085,.107,.138)*(.85+.30*d.y);
    light+=vec3(1.48,1.36,1.15)*key+vec3(.72,.92,1.24)*bar;
    light+=vec3(.97,.84,.68)*rim*(.18+.95*abs(d.x));
    light+=vec3(.43,.54,.67)*exp(-sq((d.z+.68)/.23))*smoothstep(.05,.73,d.y);
    light+=vec3(.31,.35,.4)*smoothstep(.17,.82,-d.y)*(.64+.5*cos(7.*d.z));
    return light;
}
vec3 render(vec2 pixel){
    vec3 eye=normalize(vec3(.69,.94,1.));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec2 uv=(pixel-.5*uResolution)/min(uResolution.x/2.14,uResolution.y/1.52);
    vec3 target=vec3(.041,.112,-.041);
    if(uCamMode==1){uv*=.43;target=vec3(.08,.219,.065);}
    vec3 ro=target+3.85*eye,rd=normalize(uv.x*right+uv.y*up-3.85*eye);
    vec3 key=normalize(vec3(-.6,1.,-.65));
    if(uLightMode==2)key=normalize(vec3(.96,.22,.16));
    if(uLightMode==3)key=normalize(vec3(.14,.41,-1));
    float floorT=-ro.y/rd.y;
    float t=(.294-ro.y)/rd.y;
    bool hit=false;
    for(int i=0;i<90;i++){
        float h=mapHero(ro+t*rd);
        if(h<.000035){hit=true;break;}
        t+=h*.72;
        if(t>floorT)break;
    }
    if(!hit){
        vec3 p=ro+floorT*rd;
        float sh=softShadowHero(p+.001*vec3(0,1,0),key,1.7,2.9);
        float ao=smoothstep(0.,.235,mapHero(p));
        vec2 a=p.xz;
        float marks=noise2(a*vec2(6,395))-.5;
        float grit=.55*fbm2(a*12.)+.45*noise2(a*366.);
        float pool=exp(-1.7*dot(a+.42,a+.42));
        return vec3(.044,.051,.057)*(.62+.79*grit+.14*marks+.13*(noise2(vec2(5.*a.y,301.*a.x+189.*a.y))-.5))*(.64+pool)*(.42+.58*sh)*(.26+.74*ao);
    }
    vec3 p=ro+t*rd,n=calcNormalHero(p);
    float ao=.36+.64*smoothstep(0.,.12,p.y);
    for(int j=1;j<=3;j++){
        float l=.034*float(j);
        ao*=.67+.33*clamp(mapHero(p+n*l)/l,0.,1.);
    }
    float grain=noise3(p*418.)-.5;
    float stain=fbm3(p*24.);
    float raw=1.-smoothstep(-.031,-.019,p.x-getPlungeX(p.z)+.011*(stain-.48)+.005*grain);
    vec3 forged=vec3(0.);
    if(raw>0.){
        float oxide=smoothstep(.56,.74,stain+.13*grain);
        float crest=smoothstep(-.002,.0015,evalHammerDimples(p)+.0018*grain);
        vec3 b=normalize(n+.26*(vec3(noise3(p*99.),noise3(p*124.),noise3(p*97.+8.))-.5));
        vec3 scale=mix(vec3(.054,.058,.066),vec3(.128,.075,.036),oxide);
        vec3 glint=lamps(p,reflect(rd,b),.09);
        forged=ao*(scale*(.6+.41*dot(b,key))*(.76+.65*grain)+glint*(.019+.071*crest*crest));
        if(raw>.999)return forged;
    }
    float s=strata(p);
    float width=.38+.10*sin(2.3*floor(s)+.45)+.064*cos(4.1*floor(s));
    float dist=abs(fract(s)-.5)-width*.5;
    // Project the local layer gradient onto the pixel footprint at the hit.
    vec3 grad=vec3(strata(p+vec3(.0004,0,0)),strata(p+vec3(0,.0004,0)),strata(p+vec3(0,0,.0004)))-s;
    float pitch=(uCamMode==1?.43:1.)*t/(3.85*min(uResolution.x/2.14,uResolution.y/1.52));
    vec3 projected=grad+n*dot(grad,rd)/max(.10,-dot(n,rd));
    float footprint=length(projected)*pitch/.0004;
    float aa=clamp(.58*footprint,.016,.23);
    float nickel=1.-smoothstep(-aa,aa,dist);
    float edge=exp(-sq(dist/(aa+.025)));
    float unresolved=smoothstep(.39,1.,footprint);
    nickel=mix(nickel,.38,unresolved);
    edge*=1.-unresolved;
    vec3 ridge=grad-n*dot(n,grad);
    float brush=noise2(vec2(p.x*12.,(p.z-p.y*.57)*490.))-.5;
    vec3 b=normalize(n+ridge*sign(fract(s)-.5)*edge*6.5+vec3(grain*.021,0.,brush*.048));
    vec3 env=lamps(p,reflect(rd,b),.03);
    vec3 dark=vec3(.017,.02,.024)*(.46+stain+.41*grain+.42*max(0.,dot(n,key)))+env*.038;
    vec3 bright=env*vec3(.65,.68,.71)*(1.+.37*brush+.14*grain);
    return mix(ao*mix(dark,bright,clamp(nickel+.32*edge,0.,1.)),forged,raw);
}
void main(){
    float a=TAU*fract(uTime/3.);
    scan=-.32+.55*sin(a+.17);
    if(uLightMode==2)scan-=.46;
    if(uLightMode==3)scan+=.38;
    vec3 c=.5*(render(gl_FragCoord.xy+vec2(-.24,.17))+render(gl_FragCoord.xy+vec2(.24,-.17)));
    c=pow(acesToneMap(max(c,vec3(.002))),vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
