#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ceramics-lib-13-sgraffito-slip-cross-section
// Study 13: Sgraffito Slip Cross Section
// Thick-walled wheel-thrown iron-rich dark red-brown stoneware cylinder-bowl
// specimen coated in a crisp, thick opaque cream-white kaolin engobe (slip)
// layer, hand-carved in true 3D SDF relief with U-gouge and V-stylus botanical
// scrolls, leaves, and hatched border bands that cut straight through the white
// slip into the raw terracotta-umber clay core beneath. A clean front-right
// beveled cross-section cutaway slices right across the carved motif so the
// stratified clay core -> thick white slip coat -> carved trough wall -> clear
// glaze pooling meniscus is readable in both Hero and Macro views.
// uOpen (0..1) deepens the sgraffito carving and widens the beveled cutaway.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;

uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265;
const float TAU = 6.28318530;
const float FAR = 18.0;

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

vec3 safeNorm(vec3 v) {
    float l = length(v);
    return l > 1e-6 ? v / l : vec3(0.0, 1.0, 0.0);
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-5);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// Hash without sine (David Hoskins)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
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

float fbm2(vec2 p) {
    float s = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        s += a * vnoise2(p);
        p = m * p * 2.03 + vec2(9.1, 17.3);
        a *= 0.5;
    }
    return s;
}

// 2D segment distance (Inigo Quilez)
float sdSegment2D(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h);
}

vec2 planeA,planeB;
float opening;
float section(vec3 p){return min(dot(p.xz,planeA),dot(p.xz,planeB));}
float angleAt(vec3 p){return atan(p.x,p.z+1.e-8);}
float stem(float y){return .064*sin(10.*y+.4);}
float leaf(vec2 p,vec2 span,float bow,float w){
    float t=sat(dot(p,span)/dot(span,span));
    float arch=4.*t*(1.-t);
    float d=length(p-t*span-normalize(vec2(-span.y,span.x))*bow*arch);
    return max(d-w*arch*(1.15-.32*t),.005*arch-d);
}
// Tapered loop-tool strokes flank an uncut vein. Stylus stipples at the blossom.
float drawing(float a,float y){
    float u=(a+.43)*6./TAU;
    vec2 p=vec2((fract(u+.5)-.5)*.68,y-.545);
    p.y+=.003*sin(17.*a+2.*y)+.001*sin(45.*a);
    p.x+=.005*sin(22.*y+floor(u+.5)*2.);
    float band=abs(p.y)-.36;
    float d=abs(abs(band)-.033)-.008;
    if(abs(p.y)>.31){
        vec2 q=vec2((fract(u*8.+.5)-.5)*.085,band);
        d=min(d,sdSegment2D(q,vec2(-.016,-.019),vec2(.016,.019))-.006);
    }else{
        d=min(d,max(abs(p.x-stem(p.y))-.011+.009*p.y,abs(p.y+.046)-.228));
        for(int i=0;i<4;i++){
            float k=float(i),h=-.266+.114*k;
            float side=mod(k,2.)==0.?1.:-1.;
            vec2 q=p-vec2(stem(h),h);
            d=min(d,leaf(q,vec2(side*(.265-.014*k)-stem(h),.141+.018*sin(3.7*k)),side*.036,.053-.003*k));
        }
        vec2 q=p-vec2(stem(.222),.228);
        float a0=atan(q.x,q.y+1.e-8);
        float l=length(q);
        d=min(d,min(l-.014,abs(l-.039-.010*cos(6.*a0))-.008));
        // A returning tendril curls into the space below the blossom.
        vec2 curl=p-vec2(.154,.218);
        float turn=mod(PI-atan(curl.y,curl.x+1.e-8),TAU);
        d=min(d,length(curl+vec2(.061,0))-.007);
        float spiral=abs(length(curl)-(.061-.0066*turn));
        d=min(d,max(spiral-.007,.001-turn));
        d=min(d,sdSegment2D(p,vec2(stem(.118),.118),vec2(.096,.165))-.007);
        d=min(d,sdSegment2D(p,vec2(.096,.165),vec2(.093,.218))-.007);
        d=min(d,length(curl-vec2(-.019,0))-.012);
        vec2 bud=vec2(abs(p.x)-.301,p.y);
        d=min(d,abs(length(bud)-.018)-.006);
        d=min(d,sdSegment2D(vec2(bud.x,abs(bud.y)),vec2(0,.044),vec2(.008,.27))-.005);
    }
    return d+.00058*sin(a*93.+y*68.)+.00029*sin(216.*a-167.*y)+.00073*(vnoise2(vec2(a*86.,y*118.))-.5);
}
float radius(float y){
    y=clamp(y,.075,1.08);
    return .727-.169*sq((y-.56)*1.82)+.023*smoothstep(.978,1.074,y)
        +.0013*sin(40.*y+sin(14.*y));
}
float coat(float y){return .014*smoothstep(.099,.142,y)*(1.-smoothstep(1.045,1.085,y));}
float mapVessel(vec3 p){
    float r=length(p.xz),y=p.y,b=radius(y),h=r-b-coat(y);
    float exterior=h;
    if(abs(h)<.05 && y>.124 && y<.97){
        float tool=drawing(angleAt(p),y);
        float depth=.022+.005*opening;
        // Intersect sloping cutter sides with a radiused gouge floor.
        float cut=smin(-tool+.29*h,depth+h,.008);
        exterior=smax(h,cut,.005);
    }
    float cavity=smax(r-b+.092-.0018*sin(y*53.+p.x*2.),.151-y,.132);
    float wall=smax(smax(exterior,-cavity,.012),y-1.08,.061);
    wall=smax(wall,.071-y,.075);
    float foot=smax(abs(r-.456)-.055,abs(y-.047)-.047,.023);
    return smax(smin(wall,foot,.022),section(p),.005);
}
vec3 calcNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.00058;
    return safeNorm(
        k.xyy * mapVessel(p + k.xyy * e) +
        k.yyx * mapVessel(p + k.yyx * e) +
        k.yxy * mapVessel(p + k.yxy * e) +
        k.xxx * mapVessel(p + k.xxx * e)
    );
}

float visibility(vec3 p,vec3 light){
    float t=.007,v=1.;
    for(int i=0;i<52;i++){
        float d=mapVessel(p+t*light);
        v=min(v,3.6*d/t);
        if(d<.0001 || t>2.6)break;
        t+=clamp(d*.74,.004,.21);
    }
    return smoothstep(-.05,1.,v);
}
float card(vec3 r,vec3 dir,vec2 size,float blur){
    vec3 w=normalize(dir),u=normalize(cross(vec3(0,1,0),w));
    vec2 q=abs(vec2(dot(r,u),dot(r,cross(w,u))))/max(.01,dot(r,w))-size;
    return 1.-smoothstep(-blur,blur,max(q.x,q.y));
}
vec3 shade(vec3 p,vec3 n,vec3 rd,bool hit){
    vec3 key=normalize(uLightMode==2?vec3(1,.22,.25):uLightMode==3?vec3(-.45,1,-1.5):vec3(-.85,1.35,1.2));
    float sh=visibility(p+n*.002,key);
    float r=length(p.xz),y=p.y;
    if(!hit){
        float grain=fbm2(p.xz*8.)+.3*vnoise2(p.xz*240.);
        float pool=exp(-.35*dot(p.xz-.6,p.xz-.6));
        float ao=smoothstep(.44,.92,r);
        return vec3(.046,.061,.067)*(.65+.55*grain)*(.38+.8*pool)*(.29+.71*sh)*(.19+.81*ao);
    }
    float h=r-radius(y);
    float raw=max(smoothstep(-.003,-.0004,section(p)),1.-smoothstep(.078,.12,y));
    float inner=(1.-smoothstep(-.081,-.051,h))*smoothstep(.115,.148,y);
    vec2 uv=vec2(p.x+.71*p.z,y+.18*p.z);
    vec2 uv2=vec2(p.z-.71*p.x,y-.21*p.x);
    float blend=smoothstep(.11,.61,abs(.71*p.x-p.z));
    if(y>1.053 || (y<.167 && r<.42)){uv=p.xz;uv2=p.xz;}
    else if(y<.115){uv=vec2(angleAt(p)*.5,y);uv2=uv;}
    if(raw>.5 && section(p)>-.01){uv=vec2(r,y);uv2=uv;}
    float cloud=mix(fbm2(uv2*9.),fbm2(uv*9.),blend);
    float grit=mix(vnoise2(uv2*340.),vnoise2(uv*340.),blend);
    float fired=mix(vnoise2(uv2*114.),vnoise2(uv*114.),blend);
    float slip=smoothstep(-.0008,.0013,h+.0016*(fired-.5))*smoothstep(.001,.004,coat(y));
    float pool=(1.-slip)*(1.-inner)*(1.-raw)*smoothstep(.002,.011,coat(y));
    vec3 clay=mix(vec3(.21,.059,.024),vec3(.405,.16,.069),cloud);
    clay*=1.+raw*(.64*(grit-.5)+.53*(fired-.5));
    clay*=1.-.67*smoothstep(.80,.94,fired);
    vec3 liner=mix(vec3(.114,.031,.009),vec3(.365,.135,.031),cloud+.19*(vnoise2(vec2(p.x*7.,y*95.+p.z))-.5));
    vec3 ivory=mix(vec3(.59,.395,.21),vec3(.91,.808,.592),.41+.6*cloud);
    ivory*=1.-.65*smoothstep(.82,.95,.52*fired+.48*grit);
    ivory*=1.-.28*exp(-sq(h/.004));
    vec3 base=mix(mix(clay,liner,inner),ivory,slip)*(1.-.58*pool);
    vec3 bump=vec3(grit,vnoise2(uv*218.),fired)-.5;
    vec3 N=normalize(n+bump*(.027+.24*raw)+vec3(0,.034*(vnoise2(vec2(p.x*6.,y*128.+p.z))-.5),0));
    float ao=1.;
    for(int i=1;i<=5;i++){
        float d=.009*float(i*i);
        ao-=.136*sat(1.-min(mapVessel(p+n*d),p.y+n.y*d)/d);
    }
    ao*=1.-.54*inner*(1.-smoothstep(.12,1.08,y));
    vec3 fill=normalize(vec3(1,.65,.52));
    vec3 light=vec3(.24,.18,.13)*raw*smoothstep(.0,.08,y)+vec3(.136,.126,.12)*(.81+.33*N.y)+vec3(.92,.89,.84)*max(dot(N,key),0.)*sh
        +vec3(.39,.41,.45)*max(dot(N,fill),0.)+vec3(.29,.23,.17)*max(dot(N,normalize(vec3(-.6,.66,-1))),0.);
    vec3 R=reflect(rd,N);
    float b=.115+.04*fired;
    vec3 env=vec3(.07,.086,.11)+vec3(2.3,2.2,2.)*card(R,vec3(-1.,.09,.24),vec2(.145,.61),b)+vec3(4.6,4.25,3.9)*card(R,key,vec2(.36,.57),b)*sh
       +vec3(1.6,2.,2.35)*card(R,fill,vec2(.13,.85),b)
       +vec3(3.,2.6,2.1)*card(R,vec3(-.55,.43,-1),vec2(.52,.14),b);
    base*=.91+.12*grit+.06*fired;
    float fres=.043+.71*pow(sat(1.+dot(rd,N)),5.);
    return ao*(base*light+env*fres*(1.-raw)*ao);
}
// ACES Filmic Tone Mapping (Krzysztof Narkowicz)
vec3 acesToneMap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}

vec3 renderSample(vec2 offset){
    float phase=TAU*(fract(uTime/3.)-.4);
    float az=.182+.192*sin(phase),tilt=.29+.074*cos(phase);
    bool close=uCamMode==1;
    if(close)az+=.31;
    vec3 target=close?vec3(-.177,.605,.658):vec3(0,.539,0);
    vec3 v=vec3(sin(az)*cos(tilt),sin(tilt),cos(az)*cos(tilt));
    vec3 right=normalize(cross(vec3(0,1,0),v));
    vec2 uv=(gl_FragCoord.xy+offset-.5*uResolution)/min(uResolution.y,uResolution.x*.75);
    vec3 ro=target+(right*uv.x+cross(v,right)*uv.y)*(close?.55:1.76)+v*2.;
    float floorT=ro.y/v.y,t=1.;
    bool hit=false;
    for(int i=0;i<340;i++){
        if(t>min(floorT,3.35))break;
        float d=mapVessel(ro-t*v);
        if(d<.00023){hit=true;break;}
        t+=.56*d;
    }
    vec3 p=ro-v*(hit?t:floorT);
    return shade(p,hit?calcNormal(p):vec3(0,1,0),-v,hit);
}
void main() {
    opening=sat(uOpen);
    float a=-.112-.11*opening,b=1.28+.15*opening;
    planeA=vec2(cos(a),-sin(a));planeB=vec2(-cos(b),sin(b));
    vec3 c0 = renderSample(vec2(-0.24, 0.18));
    vec3 c1 = renderSample(vec2(0.24, -0.18));
    vec3 lin = 0.5 * (c0 + c1);
    vec3 mapped = acesToneMap(lin * 0.96);
    vec3 srgb = pow(max(mapped, vec3(1e-6)), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.299, 0.587, 0.114));
        srgb = vec3(g);
    }
    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
