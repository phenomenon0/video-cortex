#version 300 es
// Study 02: Tenmoku Oil-Spot Glaze (Yuteki Tenmoku / Jian Chawan)
// 3D curved tea-bowl (chawan) wall specimen with dark iron-rich unglazed stoneware
// foot grounded on a studio bench. Thick glossy iron-black tenmoku glaze pools into
// heavy tear-drop drips above the foot and bursts with iridescent silver-rust-blue
// crystalline hematite oil spots (3D recessed dimples with raised glassy rims and
// view-dependent thin-film metallic sheen).
// uOpen (0..1) shifts firing atmosphere from subtle brown hare's-fur to dense
// metallic silver oil spots.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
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

// Register-only hashes (no sine, no local arrays)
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

float hash13(vec3 p) {
    uvec3 k = uvec3(ivec3(floor(p)));
    uint v = (k.x * 2246822519u) ^ (k.y * 3266489917u) ^ (k.z * 668265263u);
    v = (v ^ (v >> 13u)) * 2246822519u;
    return float(v >> 8u) / 16777216.0;
}

float vnoise(vec2 p) {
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
        s += a * vnoise(p);
        p = m * p * 2.03 + vec2(15.3, 27.9);
        a *= 0.5;
    }
    return s;
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-5);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// Hash: David Hoskins. Quadratic blends: Inigo Quilez. Filmic: K. Narkowicz.
// See credit.md#shader-ceramics-lib-02-tenmoku-oil-spot-glaze
float phase, firing;
float bell(float x){return exp(-x*x);}
float profile(float y,float a){
    return .586+.66*y-.136*y*y-.009*bell((y-.732)/.046)
        +.002*sin(5.*a+4.*y)+.0014*sin(38.*y+sin(a*2.));
}
// Distance along the meridian from the tapered body, and height above glaze edge.
vec3 section(vec3 p){
    vec2 q=p.xz-vec2(0,.44);
    float a=atan(q.x,-q.y+1e-7),r=length(q);
    float h=p.y+.003*sin(4.*a+.2)*p.y;
    float y=clamp(h,.108,.803);
    float x=r-profile(y,a);
    float w=.062-.042*y;
    float clay=smax(abs(x)-w,max(.076-h,h-.828),.044);
    float foot=smax(abs(r-.637)-.066,abs(p.y-.061)-.061,.013);
    clay=smin(clay,foot,.023);
    float edge=.215+.019*sin(7.*a)+.012*sin(17.*a+.7)+.006*sin(31.*a);
    float z=h-edge;
    float bead=smax(abs(x)-w-.013,max(-z,h-.841),.061);
    bead-=.012*bell((z-.025)/.031);
    // Pendant lobes build up below the dipping line.
    for(int i=0;i<5;i++){
        float b=float(i);
        float da=a-(-1.04+b*.46+.14*sin(b*7.8));
        float fall=.015+.052*sq(cos(b*2.34));
        float end=.214-fall;
        float radius=.024+.031*sq(sin(2.3*b+.38))+.22*max(0.,h-end);
        float drop=length(vec2(da*.69,h-clamp(h,end,.265)))-radius;
        float wall=abs(x)-w-.006-.024*bell((h-end)/.047);
        bead=smin(bead,smax(drop,wall,.049),.038);
    }
    float cut=abs(q.x)*cos(1.27)+q.y*sin(1.27);
    return vec3(smax(min(clay,bead),cut,.005),clay-bead,cut);
}
float map(vec3 p){return section(p).x;}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.00036,0);
    return normalize(vec3(map(p+e.xyy)-map(p-e.xyy),map(p+e.yxy)-map(p-e.yxy),map(p+e.yyx)-map(p-e.yyx)));
}
// Bubble footprints span adjacent cells. Return local radius, seed and slope.
vec4 bubbles(vec2 uv,float density){
    vec2 id=floor(uv),f=uv-id;
    vec4 best=vec4(3.,0.,0.,0.);
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 g=vec2(i,j),c=id+g;
        vec2 d=g+.04+.92*hash22(c+7.)-f;
        float h=hash12(c+23.);
        float radius=(.064+.395*sq(h))*(.94+.27*firing)*smoothstep(0.,.18,density-hash12(c+61.));
        float dist=length(d)/max(radius,.0001);
        if(dist<best.x)best=vec4(dist,hash12(c-17.),d/max(radius,.0001));
    }
    return best;
}
vec3 studio(vec3 r,float blur){
    float az=-1.12+1.03*sin(phase)+float(uLightMode==2)*1.6;
    r.xz=rot2(az)*r.xz;
    float b=blur+.027;
    vec3 c=vec3(.022,.028,.037)+vec3(.19,.22,.26)*bell((r.y-.75)/.39);
    float window=(1.-smoothstep(.108-b,.108+b,abs(r.x)))*(1.-smoothstep(.36-b,.36+b,abs(r.y-.46)))*smoothstep(.15,.5,r.z);
    c+=vec3(2.45,2.75,3.2)*(window+1.35*bell((r.x+.12)/(.034+b))*window)*(.13+.87*float(uLightMode!=3));
    c+=vec3(.9,.94,1.)*bell((r.x-.25)/(.22+b))*bell((r.y-.53)/.39)*sat(r.z);
    c+=vec3(4.,2.8,1.7)*bell((r.y-.24)/(.06+b))*smoothstep(.6,1.,r.x);
    c+=vec3(5.,6.,7.)*bell((r.y-.56)/(.09+b))*sat(-r.z)*(uLightMode==3?3.:1.);
    return c;
}
vec3 ceramic(vec3 p,vec3 n,vec3 rd,vec2 info){
    vec2 q=p.xz-vec2(0,.44);
    float a=atan(q.x,-q.y+1e-7);
    vec2 uv=vec2(a*.86,p.y);
    vec3 tangent=vec3(cos(a),0,sin(a));
    vec3 meridian=cross(n,tangent);
    vec3 light=normalize(vec3(-.65+.45*sin(phase),1.,.66));
    if(uLightMode==2)light=normalize(vec3(1,.28,.15));
    if(uLightMode==3)light=normalize(vec3(-.3,.6,-1));
    float lit=sat(dot(n,light));
    float ao=.24+.76*smoothstep(0.,.21,p.y);
    if(info.x<.0002||info.y>-.002){
        vec2 st=vec2(info.y>-.002?length(q):.74*a,p.y);
        float grit=vnoise(st*398.),rock=fbm2(st*74.);
        float tool=vnoise(st*vec2(9,185));
        vec3 clay=mix(vec3(.037,.019,.014),vec3(.139,.072,.048),rock);
        clay*=.33+.92*grit+.22*tool;
        clay*=.55+.45*smoothstep(.0,.038,-info.x+float(info.y>-.002));
        clay+=vec3(.12,.086,.053)*smoothstep(.78,.94,grit);
        clay*=1.-.78*smoothstep(.7,.91,grit);
        return clay*(.33+lit)*ao+vec3(.003);
    }
    float streak=fbm2(uv*vec2(95,6));
    float pool=fbm2(uv*6.);
    vec2 warp=vec2(fbm2(uv*14.),fbm2(uv*17.+71.))-.47;
    vec2 flow=uv+.017*warp+vec2(.003*streak,.012*pool);
    float density=.39+.62*pool+.22*firing;
    vec4 spot=bubbles(flow*vec2(13,13.8),density);
    vec4 smallSpot=bubbles(rot2(.72)*flow*34.,density-.14);
    if(smallSpot.x<spot.x)spot=smallSpot;
    vec4 fleck=bubbles(rot2(-.82)*flow*91.,.16+.33*pool);
    float dust=(1.-smoothstep(.32,1.13,fleck.x))*smoothstep(.30,.63,pool);
    float grain=vnoise(rot2(.53)*uv*1460.);
    float chips=fbm2(uv*213.);
    float d=spot.x+.52*(chips-.46)+.21*(grain-.5);
    float lip=smoothstep(.765,.84,p.y);
    float activeZone=(1.-lip)*smoothstep(.174,.27,p.y);
    float core=(1.-smoothstep(.74,1.1,d))*activeZone;
    float ring=bell((d-.94)/.19)*activeZone;
    float oxide=sat(streak*1.6+pool*.65-.88);
    vec3 body=mix(vec3(.003,.003,.005),vec3(.049,.014,.005),oxide*oxide);
    body=mix(body,vec3(.136,.040,.011)*(.36+streak),lip*lip);
    body+=vec3(.064,.021,.007)*ring;
    body+=vec3(.052,.037,.028)*dust*activeZone;
    body+=vec3(.008,.004,.001)*sq(chips)*streak;
    vec2 slope=spot.zw*(.048*bell((spot.x-.61)/.34)-.042*bell((spot.x-1.)/.16))*activeZone;
    slope+=.032*warp+.008*(chips-.45);
    vec3 ns=normalize(n+tangent*slope.x+meridian*slope.y);
    vec3 r=reflect(rd,ns);
    float facing=sat(dot(-rd,ns));
    vec3 glass=studio(r,.017)*(.044+.956*pow(1.-facing,5.));
    float hue=1.08+spot.y*1.34+2.*(1.-facing)+1.45*chips+.52*d+.28*sin(phase);
    vec3 tint=.57+.39*cos(hue+vec3(0,1.0,2.25));
    tint=mix(tint,vec3(.84,.87,.91),.29+.53*firing);
    float flake=smoothstep(.29,.71,.48*chips+.52*grain);
    float dendrite=fbm2(uv*vec2(218.,131.)+warp*5.);
    float iron=smoothstep(.24,.65,dendrite+.23*grain-.095);
    tint=mix(vec3(.26,.096,.039),tint,smoothstep(.12,.74,iron+.4*spot.y));
    vec3 metal=tint*(.23+1.18*flake)*(.31+.69*iron)*(.081+.125*lit+.145*studio(r,.28));
    return (.25+.75*ao)*(body*(.52+lit)+glass+metal*core*(.58+.42*spot.y))+.001;
}
vec3 render(vec2 shift){
    vec3 eye=vec3(.64,1.54,2.56),at=vec3(0,.405,-.16);
    float lens=3.15;
    if(uCamMode==1){eye=vec3(.16,.89,1.);at=vec3(.04,.52,-.39);lens=6.2;}
    vec3 f=normalize(at-eye),right=normalize(cross(f,vec3(0,1,0))),up=cross(right,f);
    vec2 uv=(2.*(gl_FragCoord.xy+shift)-uResolution)/max(1.,min(uResolution.y,.75*uResolution.x));
    vec3 rd=normalize(f*lens+right*uv.x+up*uv.y);
    float end=rd.y<-.001?min(18.,-eye.y/rd.y):18.;
    float t=max(0.,(eye.z-.34)/max(.001,-rd.z));
    for(int i=0;i<145;i++){
        vec3 p=eye+t*rd;
        if(t>end||p.z<-.75)break;
        vec3 s=section(p);
        if(s.x<.00012)return ceramic(p,normalAt(p),rd,s.yz);
        t+=s.x*.58;
    }
    vec3 p=eye+rd*end;
    vec2 q=p.xz-vec2(0,.44);
    float shadow=1.;
    vec3 l=normalize(vec3(-.65+.45*sin(phase),1.,.66));
    if(uLightMode==3)l=normalize(vec3(-.3,.6,-1));
    if(uLightMode==2)l=normalize(vec3(1,.28,.15));
    t=.008;
    for(int i=0;i<36;i++){
        float d=map(p+l*t);
        shadow=min(shadow,2.8*d/t);
        if(d<.0002||t>2.9)break;
        t+=max(.009,d*.67);
    }
    float contact=max(abs(length(q)-.637)-.065,abs(q.x)*cos(1.27)+q.y*sin(1.27));
    float stone=mix(fbm2(p.xz*7.)+.22*vnoise(p.xz*230.),.57,smoothstep(1.,5.,length(p.xz)));
    return vec3(.091,.102,.106)*(.56+.65*stone)*(.29+.71*sat(shadow))*(.2+.8*smoothstep(0.,.22,contact))*(.13+.87*exp(-.33*dot(p.xz+.5,p.xz+.5)));
}
void main(){
    phase=2.*PI*fract(uTime/3.);
    firing=sat(uOpen);
    vec3 c=.5*(render(vec2(.25,.16))+render(vec2(-.25,-.16)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(sat(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14)),vec3(.454545)),1.);
}
