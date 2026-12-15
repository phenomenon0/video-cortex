#version 300 es
// Caramelized creme brulee crack | food/07
// Original study 34ee446. See credit.md and THIRD_PARTY_NOTICES.md.
// Hash without Sine – David Hoskins. ACES fit – Krzysztof Narkowicz.
// Quadratic distance blend and tetrahedral normals – Inigo Quilez.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// Constants & Material IDs
// ============================================================================
const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const int MAT_NONE      = 0;
const int MAT_BENCH     = 1;
const int MAT_PORCELAIN = 2;
const int MAT_CUSTARD   = 3;
const int MAT_CARAMEL   = 4;
const int MAT_CRUMB     = 5;

const vec2 IMPACT_CENTER = vec2(0.09, 0.18);
const float RAMEKIN_H    = 0.90;
const float RAMEKIN_RIN  = 1.13;
const float CUSTARD_Y    = 0.775;

// ============================================================================
// Safe Math & Procedural Noise Helpers
// ============================================================================
float safeSqrt(float x) { return sqrt(max(x, 0.0)); }

vec3 safeNorm(vec3 v) {
    float l = dot(v, v);
    return l > 1e-10 ? v * inversesqrt(l) : vec3(0.0, 1.0, 0.0);
}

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
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = m * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-5);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sq(float a){return a*a;}
float sdRamekin(vec3 p) {
    // Quick bounding cylinder check
    float r = length(p.xz);
    if (r > 1.55 || p.y < -0.20 || p.y > 1.15) {
        return length(vec2(max(r - 1.38, 0.0), max(abs(p.y - 0.46) - 0.52, 0.0))) + 0.05;
    }

    // Subtle taper from base (1.13) to top rim (1.27)
    float t = clamp(p.y / RAMEKIN_H, 0.0, 1.0);
    float rOuter = mix(1.12, 1.26, smoothstep(0.0, 1.0, t));

    // Foot ring step at the very bottom (y = 0.0 .. 0.07)
    float footInset = 0.055 * (1.0 - smoothstep(0.035, 0.085, p.y));
    rOuter -= footInset;

    // Classic French vertical flutes (32 crisp ribs) along the exterior mid-wall
    float ang = atan(p.z, p.x + 1e-7);
    float fluteMask = smoothstep(0.10, 0.19, p.y) * (1.0 - smoothstep(0.73, 0.84, p.y));
    // Smooth C-infinity flute profile (no infinite derivative at groove bottoms)
    float fluteWave = 0.5 + 0.5 * cos(ang * 42.0);
    float fluteDepth = 0.026 * fluteMask * (fluteWave * (0.65 + 0.35 * fluteWave));
    rOuter += fluteDepth;

    // Smooth rolled lip bulge near y = RAMEKIN_H
    float lipBulge = 0.020 * exp(-sq((p.y - 0.875) / 0.055));
    rOuter += lipBulge;

    // Outer solid cylinder-frustum with rounded bottom and top edges
    float dOuterWall = r - rOuter;
    float dBottom = -p.y;
    float dTop = p.y - RAMEKIN_H;

    // Smoothly bevel bottom edge & top lip
    float dBody = smax(dOuterWall, dBottom, 0.020);
    dBody = smax(dBody, dTop, 0.034);

    // Inner cavity (negative inside hollow interior, open to y = +infinity!)
    float rInner = mix(1.01, RAMEKIN_RIN, smoothstep(0.10, 0.90, t));
    float dCavWall = r - rInner;
    float dCavFloor = 0.11 - p.y;
    float dCavity = smax(dCavWall, dCavFloor, 0.06);

    // Subtract open-top cavity from solid body with smooth rolled inner lip
    float dRamekin = smax(dBody, -dCavity, 0.022);

    return dRamekin * 0.58;
}

// The same impact pyramid deforms the custard and its brittle cap.
// Each supporting line of the crush polygon defines a hinge.
const vec2 hinges[7]=vec2[7](vec2(.44,.026),vec2(.22,.25),vec2(-.12,.298),
 vec2(-.42,.13),vec2(-.36,-.14),vec2(-.14,-.26),vec2(.284,-.224));
const float reach[7]=float[7](.96,.50,1.2,.87,1.12,.49,1.41);
float fracture(vec2 x,out float sink){
 vec2 p=x-IMPACT_CENTER;
 p+=.033*(vec2(vnoise2(x*7.),vnoise2(x*6.+41.))-.5)
   +.006*(vec2(vnoise2(x*34.),vnoise2(x*41.+5.))-.5);
 float r=length(p), level=-10.,crack=3.;
 float op=clamp(uOpen,0.,1.);
 for(int i=0;i<7;i++){
   vec2 a=hinges[i], b=hinges[(i+1)%7];
   vec2 n=vec2(b.y-a.y,a.x-b.x);
   level=max(level,dot(n,p)/dot(n,a));
   vec2 dir=normalize(a);
   float u=dot(p,dir);
   float w=(.004+(.013+.016*op)*(1.-smoothstep(.04,.49,r)))*(1.-smoothstep(.32,reach[i]+.12,r));
   crack=min(crack,max(length(p-dir*max(u,0.))-w,u-reach[i]));
 }
 float h=clamp(1.-smax(level,.22,.34),0.,1.);
 sink=(.118+.061*op)*h*(1.-.14*sin(p.x*14.+p.y*5.));
 sink-=.014*exp(-sq((level-1.13)*6.))*(.5+.5*sin(p.y*21.+1.));
 float ring=abs(level-1.)*.26-(.008+.01*op)*(.85+.43*sin(14.*p.y+3.*p.x));
 float hole=.36+.17*op+.13*sin(17.*p.y+4.)+.115*sin(14.*p.x);
 // Broken tips stop short of the depression at different distances.
 float chip=min(max(.136-p.y,.5*p.x+.25),.64);
 hole=max(hole,min(.58+op*.14,chip+.22-1.6*abs(p.x+.08)));
 hole=max(hole,min(.67+op*.13,.66-2.8*abs(p.y+.075)-1.35*abs(p.x-.13)));
 return min(crack,min(ring,(level-hole)*.23));
}
vec2 food(vec3 p){
 float r=length(p.xz);
 float bound=max(max(r-1.14,p.y-.854),.39-p.y);
 if(bound>.012)return vec2(bound,3.);
 float sink;
 float gap=fracture(p.xz,sink);
 float chipNoise=vnoise2(p.xz*103.+p.y*64.);
 float seam=gap;
 gap+=.004*(chipNoise-.5);
 float base=.788-sink+.023*smoothstep(1.05,1.14,r)
            +.008*(vnoise2(p.xz*11.)-.5);
 vec2 q=(p.xz-IMPACT_CENTER)*vec2(4.5,5.9);
 float soft=.788-(.077+.049*clamp(uOpen,0.,1.))*exp(-dot(q,q))+.009*(vnoise2(p.xz*16.)-.5);
 float cream=p.y-mix(base,soft,smoothstep(.002,.043,-seam))-.009*smoothstep(.0,.067,-seam);
 float cap=p.y-base-.024-.009*(vnoise2(p.xz*22.)-.5);
 float edge=smax(-gap,cap,.004);
 return vec2(max(max(.39-p.y,r-1.14),min(cream,edge))*.49,cream<edge?3.:4.);
}
vec2 scene(vec3 p){
 float d=sdRamekin(p);
 vec2 f=food(p);
 return d<f.x?vec2(d,2.):f;
}
float map(vec3 p){return scene(p).x;}
vec3 calcNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.00055;
    return safeNorm(
        k.xyy * map(p + k.xyy * e) +
        k.yyx * map(p + k.yyx * e) +
        k.yxy * map(p + k.yxy * e) +
        k.xxx * map(p + k.xxx * e)
    );
}

float vanillaSpecks(vec3 p) {
    // 2 scales of distinct dark organic vanilla pod seeds in 3D
    vec3 g1 = floor(p * 22.0);
    vec3 f1 = fract(p * 22.0);
    float r1 = hash13(g1 + vec3(1.3, 7.1, 3.7));
    float speck1 = 0.0;
    if (r1 > 0.62) {
        vec3 c = 0.18 + 0.64 * vec3(hash13(g1 + 11.1), hash13(g1 + 23.7), hash13(g1 + 41.3));
        float d = length((f1 - c) * vec3(1.0, 1.35, 1.0));
        speck1 = 1.0 - smoothstep(0.08, 0.21, d);
    }

    vec3 g2 = floor(p * 44.0);
    vec3 f2 = fract(p * 44.0);
    float r2 = hash13(g2 + vec3(5.9, 2.3, 9.1));
    float speck2 = 0.0;
    if (r2 > 0.68) {
        vec3 c = 0.18 + 0.64 * vec3(hash13(g2 + 19.3), hash13(g2 + 37.9), hash13(g2 + 53.1));
        float d = length(f2 - c);
        speck2 = (1.0 - smoothstep(0.08, 0.23, d)) * 0.85;
    }

    return clamp(speck1 + speck2, 0.0, 1.0);
}

vec3 acesFilm(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}

// Each gas pocket has a sunken centre, a rolled lip and a darker cooked wall.
vec3 bubbles(vec2 q){
 vec3 sum=vec3(0);
 for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
  vec2 cell=floor(q)+vec2(i,j);
  vec2 d=q-cell-.1-.8*hash22(cell);
  float radius=.056+.32*sq(hash12(cell+7.));
  float t=length(d)/radius;
  float lip=exp(-sq((t-.83)*5.));
  sum+=vec3(d/max(length(d),.001)*(.29*lip-.17*exp(-sq((t-.5)*4.))),lip+.55*(1.-smoothstep(.58,.89,t)));
 }
 return sum;
}
vec3 key;
float shadow(vec3 p,vec3 l){
 float vis=1.,t=.008;
 for(int i=0;i<23;i++){
  float d=map(p+t*l);
  vis=min(vis,6.*d/t);
  t+=max(.005,d);
  if(t>.65||vis<.01)break;
 }
 return smoothstep(0.,1.,vis);
}
vec3 windowLight(vec3 r,vec3 p,float rough){
 vec3 v=normalize(r+.34*vec3(p.x,p.y-.8,p.z));
 float d=length(v-key);
 float mainBox=1.-smoothstep(.26-rough,.28+rough,d);
 float strip=1.-smoothstep(.07,.09+rough,abs(v.x-.48)+max(0.,abs(v.z+.6)-.21));
 return vec3(1.,.945,.86)*(mainBox*1.55+.16*exp(-3.*d*d))
     +vec3(.71,.85,1.)*strip*.59*smoothstep(.0,.35,v.y);
}
vec3 bench(vec2 x){
 vec2 q=mat2(.93,.37,-.37,.93)*x;
 q.y+=.09*fbm2(q*vec2(1.4,3.))+.021*vnoise2(q*vec2(3.,10.));
 float g=fbm2(q*vec2(1.4,18.))+.31*vnoise2(q*vec2(9.,138.));
 vec3 wood=mix(vec3(.04,.022,.013),vec3(.102,.055,.031),g*g);
 float ao=smoothstep(1.04,1.45,length(x));
 float castShadow=smoothstep(.89,1.61,length(x+key.xz*.61));
 return wood*(.12+.88*ao)*(.19+.81*castShadow)+vec3(.034,.032,.031)*ao*castShadow*exp(-sq((x.y+1.)*.61));
}
vec3 shade(vec3 p,vec3 V,int id){
 vec3 N=calcNormal(p);
 float r=length(p.xz);
 float sh=shadow(p+N*.004,key);
 float lam=max(0.,dot(N,key));
 vec3 light=vec3(.14,.16,.19)+vec3(1.,.94,.82)*sh*lam;
 if(id==2){
  float ao=.35+.65*smoothstep(0.,.25,p.y);
  float inner=(1.-smoothstep(1.13,1.19,r))*smoothstep(.73,.85,p.y);
  vec3 body=(.54+.46*max(0.,dot(N,normalize(vec3(-1.,.41,.62)))))*vec3(.92,.886,.83)*light+vec3(.13,.11,.09)*max(N.y,0.);
  body*=mix(vec3(1),vec3(.79,.58,.36),inner);
  float stain=inner*smoothstep(.43,.67,fbm2(p.xz*18.)+.14*vnoise2(p.xz*103.))*(1.-smoothstep(.83,.88,p.y));
  body*=mix(vec3(1),vec3(.39,.16,.05),stain);
  float gleam=exp(-sq((reflect(-V,N).x+.64)*9.))*smoothstep(.05,.21,p.y)*(1.-smoothstep(.68,.84,p.y));
  return ao*(body+.26*gleam+vec3(.117,.11,.097)*(.5+.5*N.x)+.16*pow(max(0.,dot(N,normalize(vec3(-1.,.24,.93)))),8.)+windowLight(reflect(-V,N),p,.056)*.86);
 }
 if(id==3){
  float depth; float reveal=-fracture(p.xz,depth);
  return mix(vec3(.58,.33,.12),vec3(1.,.82,.47),smoothstep(.0,.036,reveal))*(vec3(.46,.39,.31)+.68*lam*smoothstep(.004,.068,reveal))*(1.-.84*vanillaSpecks(p))
       +.095*windowLight(reflect(-V,N),p,.23);
 }
 vec2 x=p.xz;
 float large=fbm2(x*3.8+5.);
 float small=fbm2(x*17.3);
 float fleck=vnoise2(x*105.);
 vec2 bx=x+.006*(vec2(vnoise2(x*54.),vnoise2(x*44.+7.))-.5);
 vec3 gas=bubbles(bx*17.)*.66+bubbles(bx*35.+41.)*.57+bubbles(bx*86.)*.42;
 gas*=.32+.83*smoothstep(.32,.66,small);
 float heat=clamp(1.02*large+.72*small+.25*fleck-.45+.14*smoothstep(.89,1.14,r)+.18*gas.z,0.,1.);
 float side=1.-smoothstep(.3,.78,N.y);
 float density=.22+1.04*heat*heat;
 vec3 trans=exp(-vec3(1.19,3.48,7.6)*density)*vec3(1.14,.84,.42);
 trans*=exp(-vec3(3.4,2.9,1.2)*smoothstep(.65,1.05,heat));
 float flake=fbm2(vec2(x.x+.43*x.y,p.y)*vec2(154.,246.));
 trans=mix(trans,vec3(.87,.26,.022)*(.17+1.28*flake)*(.46+.54*sh),.76*side);
 vec2 ripple=vec2(vnoise2(x*64.),vnoise2(x*67.+11.))-.5;
 vec2 grad=gas.xy+.108*ripple+side*.48*(vec2(flake,fleck)-.5);
 vec3 B=normalize(N+vec3(grad.x,0.,grad.y));
 float fres=.055+.55*pow(1.-clamp(dot(B,V),0.,1.),5.);
 vec3 reflection=windowLight(reflect(-V,B),p,.065);
 float ao=1.-.48*smoothstep(1.04,1.14,r);
 return ao*(trans*(.34+.94*lam*sh)+reflection*fres*3.*(.3+.7*sh));
}
vec3 render(vec2 uv){
 float phase=TAU*fract(uTime/3.);
 bool macro=uCamMode==1;
 float a=-.2+.29*sin(phase),e=(macro?.63:.79)-.091*cos(phase);
 vec3 target=macro?vec3(IMPACT_CENTER.x,.77,IMPACT_CENTER.y):vec3(0,.458,0);
 vec3 ro=target+(macro?2.6:6.)*vec3(sin(a)*cos(e),sin(e),cos(a)*cos(e));
 vec3 w=normalize(target-ro),u=normalize(cross(w,vec3(0,1,0)));
 vec3 rd=normalize(w*(macro?3.45:2.07)+uv.x*u+uv.y*cross(u,w));
 float t=max(0.,(.91-ro.y)/rd.y),end=-ro.y/rd.y;
 vec3 c=vec3(0.);
 for(int i=0;i<320;i++){
  if(t>end)break;
  vec3 p=ro+t*rd;
  vec2 hit=scene(p);
  if(hit.x<.00024){c=shade(p,-rd,int(hit.y));break;}
  t+=hit.x;
 }
 if(c.r==0.)c=bench((ro+end*rd).xz);
 c=acesFilm(c*(1.-.4*dot(uv,uv)));
 if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
 return pow(c*.962+.001,vec3(.45455));
}
void main(){
 key=normalize(uLightMode==2?vec3(-1.,.24,.15):uLightMode==3?vec3(.21,.45,-1.):vec3(-.67,.96,-.62));
 vec2 uv=gl_FragCoord.xy-.5*uResolution;
 vec2 d=vec2(.23,-.19);
 fragColor=vec4(.5*(render((uv+d)/uResolution.y)+render((uv-d)/uResolution.y)),1.);
}
