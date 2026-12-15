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
        p = rot * p * 2.03 + vec2(11.3, 7.1);
        a *= 0.5;
    }
    return v;
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float getPhase() {
    return fract(uTime / 3.0);
}

// -----------------------------------------------------------------------------
// SDF Primitives & Smooth Operations (Quilez)
// -----------------------------------------------------------------------------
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
// 304L coupon. See credit.md#shader-metals-lib-12-peened-weld-toe-and-heat-tint
// Hoskins hash, Quilez distance blends and normals, Narkowicz ACES.
// Distances relative to the inside corner, with the table at y=-.13.
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float radiusAt(float x){
 return .148+.005*sin(x*9.)+.009*(noise2(vec2(x*9.,3.))-.5)+.003*sin(38.*x);
}
float wave(float x,float s){
 return 17.5*(x-.093*s*s+.009*sin(12.*x)+.016*noise2(vec2(x*8.,s*1.7))+.002*noise2(vec2(x*69.,s*8.)));
}
float width(){return .031+.012*clamp(uOpen,0.,1.);}
float bore(vec3 p){return length(vec2(abs(p.x)-.56,p.z-.612));}
float joint(vec3 p){
 float base=sdRoundBox(p-vec3(0,-.065,.252),vec3(.783,.057,.583),.008);
 if(p.z>.30)base=smax(base,bore(p)*(-1.)+.062+clamp(.026+p.y,0.,.034),.003);
 float web=sdRoundBox(p-vec3(0,.335,-.068),vec3(.702,.329,.062),.006);
 web=smax(web,(abs(p.x)+p.y-1.19)*.7071,.009);
 float d=min(web,base);
 if(p.z>.27||p.y>.27||p.z<-.06||p.y<-.06||abs(p.x)>.75)
   return min(d,max(max(max(p.z,p.y)-.20,abs(p.x)-.68),-.021-min(p.y,p.z)));
 float x=p.x, leg=radiusAt(x), s=(p.z-p.y)/leg;
 float tail=max(abs(x)-.548,0.);
 float r=length(vec2(s,tail/.122));
 float w=wave(x,clamp(s,-1.,1.));
 float f=fract(w);
 float pool=smoothstep(0.,.28,f)*(1.-smoothstep(.28,1.,f));
 float ridge=(.003+.0025*hash12(vec2(floor(w),4.)))*pool;
 float end=length(vec2(x-.592,(p.z-p.y)*.65));
 float cap=(.012*(1.-min(r*r,1.))+ridge*(1.-smoothstep(.53,.92,r)))
           +bell(end/.046)*(.0013*cos(210.*end)-.009);
 float fillet=(p.z+p.y-leg)*.7071-cap;
 fillet+=.115*sq(tail/.125);
 fillet=max(fillet,-min(p.y,p.z)-.014);
 float joined=smin(d,fillet,.022);
 float arc=abs(p.z-p.y)-leg;
 float groove=bell(arc/width())*(1.-smoothstep(.535,.615,abs(x)));
 return joined+.009*groove;
}
float mapHero(vec3 p){return joint(p);}
float mapScene(vec3 p){return min(joint(p),p.y+.13);}
vec3 calcNormalHero(vec3 p) {
    const float e = 0.0006;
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

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.012 + 0.044 * float(i);
        float d = mapScene(p + h * n);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.15 * occ, 0.10, 1.0);
}

// -----------------------------------------------------------------------------
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
// Rounded overlapping needle imprints, evaluated only at the surface.
float strikes(vec2 uv){
 vec2 a=floor(uv),b=uv-a;
 float z=0.;
 for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
  vec2 g=vec2(i,j);
  vec2 v=g+.1+.8*hash22(a+g)-b;
  float d=dot(v,v)/(.37+.35*hash12(a+g+23.));
  z=smax(z,max(1.-d,0.),.22*max(.001,1.-d));
 }
 return z;
}
float pin(vec2 a){return strikes(a*47.)+.26*strikes(a*92.+3.);}
vec3 tint(float h){
 vec3 c=mix(vec3(.68,.70,.72),vec3(.83,.50,.17),smoothstep(.0,.34,h));
 c=mix(c,vec3(.49,.155,.075),smoothstep(.3,.51,h));
 c=mix(c,vec3(.34,.079,.30),smoothstep(.47,.65,h));
 c=mix(c,vec3(.063,.145,.44),smoothstep(.61,.83,h));
 return mix(c,vec3(.115,.36,.42),smoothstep(.82,1.07,h));
}
float phase;
vec3 reflectors(vec3 p,vec3 r,float blur){
 vec3 a=p+r*1.52;
 float sweep=1.48*sin(phase+.51);
 float strip=bell((a.x+.65-sweep+.21*a.z)/(.135+blur));
 float window=bell((a.x+1.2)/(.38+blur))*smoothstep(-.3,.45,a.y);
 float rim=bell((a.z+.59)/(.18+blur))*smoothstep(.1,.9,a.y);
 vec3 c=vec3(.047,.058,.079)+vec3(.13,.155,.19)*smoothstep(-.32,.96,r.y);
 c+=vec3(.65,.72,.83)*window+vec3(1.24,1.14,.97)*strip*(.45+.55*smoothstep(-.4,.5,a.y));
 c+=vec3(.83,.94,1.1)*rim;
 c+=vec3(1.,.85,.65)*.85*bell((a.x-1.15)/(.22+blur));
 if(uLightMode==2)c=.48*c+vec3(2.4,1.8,1.4)*bell((r.x-.92)/.19);
 if(uLightMode==3)c=.41*c+vec3(1.7,2.,2.5)*bell((r.z+.77)/.28);
 return c;
}
vec3 pixel(vec2 uv){
 vec3 ta=vec3(0,.103,.21),ro=vec3(1.82,1.95,3.12);
 float focal=2.04;
 if(uCamMode==1){ta=vec3(.12,.062,.092);ro=ta+vec3(.61,.52,.85);focal=2.47;}
 vec3 w=normalize(ta-ro),u=normalize(cross(w,vec3(0,1,0))),v=cross(u,w);
 vec3 rd=normalize(w*focal+uv.x*u+uv.y*v);
 float farT=(-.13-ro.y)/rd.y;
 float t=max(0.,(ro.z-.85)/(-rd.z)),prev=t;
 for(int i=0;i<168;i++){
  vec3 q=ro+t*rd;
  float h=joint(q);
  if(h<0.){
   for(int j=0;j<5;j++){float m=(prev+t)*.5;if(joint(ro+m*rd)<0.)t=m;else prev=m;}
   break;
  }
  if(h<.00010)break;
  prev=t;t+=h*.53;
  if(t>=farT){t=farT;break;}
 }
 vec3 p=ro+t*rd;
 float d=joint(p);
 bool floorHit=p.y+.13<=d+.00025||d>.0004;
 if(floorHit)p=ro+rd*farT;
 vec3 n=floorHit?vec3(0,1,0):calcNormalHero(p);
 vec3 L=normalize(vec3(-.85+.65*sin(phase),1.4,.65));
 if(uLightMode==2)L=normalize(vec3(1.,.23,.18));
 if(uLightMode==3)L=normalize(vec3(-.4,.65,-1.));
 float sh=softShadowHero(p+n*.009,L,3.,6.);
 float ao=calcAO(p,n);
 if(floorHit){
  float gap=length(max(abs(p.xz-vec2(0,.252))-vec2(.791,.591),0.));
  float grain=fbm2(p.xz*4.)+.27*noise2(p.xz*290.);
  return vec3(.038,.049,.062)*(.48+.78*grain)*(.38+.62*sh)*(.28+.72*smoothstep(0.,.16,gap))*ao;
 }
 float x=p.x,leg=radiusAt(x),s=(p.z-p.y)/leg;
 float arc=abs(p.z-p.y)-leg;
 float run=1.-smoothstep(.537,.613,abs(x));
 float track=(1.-smoothstep(.46,1.3,abs(arc)/width()))*run;
 float crown=(1.-smoothstep(.80,1.03,length(vec2(s,max(abs(x)-.548,0.)/.122))))*smoothstep(.055,.12,p.y+p.z);
 float zone=smoothstep(-.013,.0,min(p.y,p.z))*(1.-smoothstep(.55,.786,abs(x)));
 track*=zone*smoothstep(.095,.126,p.y+p.z);
 bool lower=p.z>p.y;
 float across=max(p.z,p.y);
 vec2 st=vec2(x,across);
 float grain=noise2(st*vec2(9,281))-.5;
 float fine=noise2(st*vec2(42,577))-.5;
 float cloud=fbm2(st*vec2(8,14))-.5;
 float heat=max(0.,length(vec2(across,max(abs(x)-.52,0.)*1.24))-leg);
 float h=1.12*exp(-sq(heat/(.158+.017*sin(6.*x)+.038*cloud)))*zone;
 h*=sqrt(.80+.20*sq(dot(rd,n)))+.016*grain+.12*cloud+.057*(fbm2(st*57.)-.5);
 vec3 metal=mix(tint(h),vec3(.52,.54,.56),.16)*(.93-.33*h);
 float ripple=wave(x,s);
 float flow=fbm2(vec2(ripple*3.,s*7.));
 float chill=noise2(vec2(ripple*15.+flow*1.6,s*10.))-.5;
 float crystal=noise2(vec2(x*580.,s*86.))-.5;
 float scuff=noise2(vec2(x*44.+s,across*1090.))-.5;
 float scratch=noise2(vec2(x*6.,(across+.012*x)*325.));
 float patina=fbm2(st*vec2(30.,41.))-.5;
 metal=mix(metal,tint(-.02+.17*flow+.19*abs(s)+.033*cos(TAU*ripple)+.04*chill),crown);
 float rough=mix(.192+.09*cloud,.065,crown);
 vec3 axis=lower?vec3(0,0,1):vec3(0,1,0);
 n=normalize(n+axis*(.036*grain+.024*fine+.045*cloud+.019*scuff)*(1.-crown)+
 vec3(1.,-.5,.5)*crown*((flow-.5)*.145+.082*chill+.049*crystal));
 if(track>.001){
  vec2 a=vec2(x,arc*.82)+(lower?0.:17.);
  float e=uCamMode==1?.00055:.00165;
  vec2 slope=vec2(pin(a+vec2(e,0))-pin(a-vec2(e,0)),pin(a+vec2(0,e))-pin(a-vec2(0,e)))*.0013/e;
  vec3 tangent=normalize(cross(vec3(1,0,0),n))*(lower?1.:-1.);
  n=normalize(n+track*(vec3(slope.x,0,0)+tangent*slope.y));
  metal=mix(metal,vec3(.74,.76,.77),track);
  rough=mix(rough,.12,track);
 }
 vec3 r=reflect(rd,n);
 vec3 env=reflectors(p,r,rough);
 // The opposing plate intercepts the reflected ray in the inside corner.
 float reach=lower?p.z/max(-r.z,.001):p.y/max(-r.y,.001);
 vec3 hit=p+reach*r;
 float block=(1.-smoothstep(.63,.77,abs(hit.x)))*(1.-smoothstep(.58,.82,lower?hit.y:hit.z))*smoothstep(.0,.05,reach);
 block*=smoothstep(.0,.04,lower?p.z:p.y);
 block*=lower?smoothstep(.7,.97,n.y):smoothstep(.7,.97,n.z);
 vec3 bounce=reflectors(hit,lower?vec3(r.xy,-r.z):vec3(r.x,-r.y,r.z),.32)*.40;
 env=mix(env,bounce,block*.87);
 vec3 F=mix(metal,vec3(1.),pow(clamp(1.+dot(rd,n),0.,1.),5.));
 float cavity=1.-smoothstep(.065,.092,bore(p));
 vec3 col=F*(env+.115*sh*max(dot(n,L),0.))*ao;
 float boreCut=1.-smoothstep(.087,.092,bore(p));
 float lathe=noise2(vec2(720.*bore(p),atan(p.z-.612,abs(x)-.56+.000001)*3.))-.5;
 float mill=noise2(vec2(26.*x,(p.y+p.z)*480.))-.5;
 col*=1.+mix(.17*grain+.16*fine+.16*cloud+.13*scuff+.12*patina-.19*smoothstep(.78,.99,scratch),.31*chill+.24*crystal+.19*patina,crown);
 col*=1.+.35*boreCut*lathe+.18*mill;
 col*=1.-.20*track;
 return col*(1.-.85*cavity*smoothstep(.01,.08,-p.y));
}
void main(){
 phase=TAU*getPhase();
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec2 dx=vec2(.33,.12)/uResolution.y;
 vec3 c=(pixel(uv+dx)+pixel(uv-dx)+pixel(uv+vec2(-dx.y,dx.x))+pixel(uv-vec2(-dx.y,dx.x)))*.13;
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(pow(.95*acesToneMap(c),vec3(.454545)),1.);
}
