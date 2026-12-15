#version 300 es
// Rotten candle ice columns | spring drawdown at the lake marginn// Voronoi construction after Inigo Quilez. ACES fit by Krzysztof Narkowicz.n// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ice-lib-16-rotten-candle-ice-columns
// Standard uniforms: uResolution, uTime, uOpen, uLightMode, uCamMode.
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
const float IOR_ICE = 1.31;
const float FAR = 38.0;

// -----------------------------------------------------------------------------
// Math & NaN-safe helpers
// -----------------------------------------------------------------------------
float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }

vec3 safeNorm(vec3 v) {
    float l2 = dot(v, v);
    return l2 > 1e-12 ? v * inversesqrt(l2) : vec3(0.0, 1.0, 0.0);
}

float safePow(float x, float e) {
    return pow(max(x, 1e-6), e);
}

float safeAtan(float y, float x) {
    return (abs(x) + abs(y) > 1e-6) ? atan(y, x) : 0.0;
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

// Hash without Sine (adapted from David Hoskins)
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash21(vec2 p) {
    vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float hash31(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float vnoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float n000 = hash31(i);
    float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash31(i + vec3(1.0, 1.0, 1.0));
    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);
    return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

float fbm2(vec2 p) {
    float s = 0.0;
    float a = 0.5;
    const mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    p = m * p;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise2(p);
        p = m * p * 2.05 + vec2(13.1, 27.7);
        a *= 0.5;
    }
    return s;
}

float phase;
float wave(vec2 p){
 return .065*sin(dot(p,vec2(1.1,1.65))-phase)+.034*sin(dot(p,vec2(-2.2,2.4))-2.*phase)+.013*sin(dot(p,vec2(3.1,5.7))-3.*phase);
}
float bank(vec2 q){
 return max(q.y+.22*q.x+.9*sin(.72*q.x)-1.5, q.x-5.7-.46*q.y+1.3*sin(q.y*.73)) + 2.4*(vnoise2(q*.51)-.5);
}
// Grain boundaries from the difference of nearest growth fronts
vec4 grain(vec2 p){
 vec2 b=floor(p), f=p-b, owner=vec2(0.);
 float d=10.,e=10.;
 for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
  vec2 k=vec2(i,j), v=k+.06+.88*hash22(b+k)-f;
  float r=dot(v,v);
  if(r<d){e=d;d=r;owner=k+b;}else e=min(e,r);
 }
 return vec4(.5*(sqrt(e)-sqrt(d)),owner,sqrt(d));
}
vec3 raft(vec3 p){
 vec2 q=p.xz+vec2(.067,-.035)*p.y;
 q+=.17*(vec2(vnoise2(q*1.6+p.y*.28),vnoise2(q*1.3-p.y*.23+17.))-.5);
 vec4 g=grain(q);
 vec2 center=g.yz+.06+.88*hash22(g.yz);
 float b=bank(center);
 float seed=hash21(g.yz+3.13);
 float rim=smoothstep(-2.8,.65,b);
 float gap=.029+.048*rim+.035*uOpen;
 if(b>.55-.55*uOpen || (rim>.75&&seed<.22+.24*uOpen)) return vec3(max(g.x+gap,.55*(bank(q)-2.4)),seed,g.x);
 float H=3.95-1.34*rim+.97*(seed-.5)+1.1*(vnoise2(q*.68)-.5);
 H+=.16*(vnoise2(q*3.7)-.5)-.21*g.w + .067*(vnoise2(q*11.)-.5);
 float flank=gap-g.x+.036*(vnoise2(q*7.+p.y*.48)-.5)+.036*exp(-abs(p.y)*3.);
 float cap=p.y-H;
 float fillet=.072;
 float solid=max(flank,cap)+.25*sq(max(fillet-abs(flank-cap),0.))/fillet;
 return vec3(min(solid,max(p.y-5.15,g.x+.012)),seed,g.x);
}
vec3 splinter(vec3 p,vec2 anchor,float a,float l,float r){
 vec2 c=anchor+.11*vec2(cos(phase+a),sin(phase));
 vec2 dir=vec2(cos(a),sin(a));
 vec2 q=p.xz-c;
 float x=dot(dir,q);
 float h=wave(c)+x*(wave(c+dir*l)-wave(c-dir*l))/(2.*l);
 vec2 yz=vec2(p.y-h+.51*r,dot(q,vec2(-dir.y,dir.x)));
 float wedge=max(abs(yz.x+.19*yz.y),abs(yz.y-.17*yz.x)*1.2);
 float radius=r*(.82-.17*x/l+.22*(vnoise2(vec2(x*2.7,a))-.5));
 float d=max(mix(wedge,length(yz),.4)-radius,abs(x+.63*yz.y)-l+.41*yz.x+.14*vnoise2(yz*6.));
 return vec3(d+.07*(vnoise2(vec2(x,yz.y)*5.)-.5),1.1+x/l,a+2.);
}
vec3 scene(vec3 p){
 vec3 d=raft(p);
 if(p.z>2.2){
  vec3 f=splinter(p,vec2(1.33,4.85),.19,1.49,.43);
  vec3 s=splinter(p,vec2(-2.3,5.4),.54,.86,.31);
  if(s.x<f.x)f=s;
  if(f.x<d.x)d=f;
 }
 return d;
}
vec3 normalAt(vec3 p){
 vec2 k=vec2(1.,-1.);
 float e=.006;
 return safeNorm(k.xyy*scene(p+k.xyy*e).x+k.yyx*scene(p+k.yyx*e).x+k.yxy*scene(p+k.yxy*e).x+k.xxx*scene(p+k.xxx*e).x);
}
float trace(vec3 p,vec3 v,float limit){
 float t=max(0.,(p.y-5.16)/max(.001,-v.y));
 for(int i=0;i<215;i++){
  if(t>limit)break;
  vec3 a=p+t*v;
  if(a.y>5.8&&v.y>0.)break;
  float d=scene(a).x;
  if(d<.004)return t;
  t+=.71*d;
 }
 return -1.;
}
vec3 sun;
vec3 sky(vec3 r){
 float s=max(0.,dot(r,sun));
 return mix(vec3(.025,.055,.072),mix(vec3(1.12,1.22,1.31),vec3(.28,.48,.74),sat(r.y)),smoothstep(.03,.29,r.y))+vec3(1.,.82,.61)*(2.*safePow(s,14.)+16.*safePow(s,320.));
}
vec3 ice(vec3 p,vec3 v){
 vec3 world=p;
 vec3 info=scene(p), n=normalAt(p);
 bool freePiece=info.z>1.5;
 if(freePiece){
  float a=info.z-2.;
  vec2 anchor=a<.35?vec2(1.33,4.85):vec2(-2.3,5.4);
  vec2 center=anchor+.11*vec2(cos(phase+a),sin(phase));
  p.xz-=center-anchor;
  p.y-=wave(center);
  info.z=.1;
 }
 vec2 uv=freePiece?vec2(p.z,p.x):vec2(p.x+.68*p.z,p.y);
 vec3 pits=p*vec3(16.,4.,16.);
 vec3 micro=vec3(vnoise3(pits),vnoise3(pits+15.4),vnoise3(pits+31.7))-.5;
 float wear=fbm2(uv*vec2(3.,2.));
 n=safeNorm(n+micro*(.18+.45*wear)+.18*(vec3(vnoise3(p*48.),vnoise3(p*45.+13.),vnoise3(p*52.-34.))-.5));
 float grooves=fbm2(uv*vec2(11.,.94)+.53*vnoise2(uv*3.));
 float fine=vnoise3(p*28.);
 float snow=(freePiece?.14:1.)*smoothstep(.45,.94,n.y)*smoothstep(.22,.76,grooves+.33*fine);
 vec3 rd=refract(v,n,1./IOR_ICE);
 vec3 inner=p+rd*(.24+.68*info.z);
 vec4 rear=grain(inner.xz+inner.y*vec2(.067,-.035));
 float light=mix(.5,hash21(rear.yz+5.8),smoothstep(.0,.12,rear.x));
 float channel=fbm2(inner.xz*9.+inner.y*.26);
 float bubble=smoothstep(.66,.81,channel+.08*fine);
 float depth=freePiece?.48:sat(p.y*.235);
 float shade=1.;
 for(int i=1;i<=8;i++){
  float t=.09*float(i*i);
  shade=min(shade,.18+.82*sat(3.*scene(world+n*.036+sun*t).x/min(t,.75)));
 }
 float ao=.28+.72*sat(scene(world+n*.34).x*3.);
 float f=.02+.98*safePow(1.-sat(-dot(n,v)),5.);
 float facet=.04+1.65*light*light+.62*sq(grooves)+.24*channel+1.18*exp(-rear.x*28.);
 facet*=.38+1.42*wear;
 vec3 col=mix(vec3(.008,.062,.085),vec3(.44,.74,.83),depth*depth)*facet;
 // Narrow fractures scatter a bright line just inside a darker lip.
 vec3 plane=p+.14*rd;
 float fault=abs(vnoise3(plane*vec3(.71,.92,.52)+3.71)+.054*vnoise3(plane*4.)+.017*vnoise3(plane*24.)-.52);
 float scatter=smoothstep(.45,.83,vnoise3(plane*1.6));
 col+=vec3(.23,.36,.39)*scatter*(1.-smoothstep(.001,.009,fault));
 col*=.62+.75*sat(dot(n,normalize(vec3(-.9,.38,.14))))+.4*info.y;
 col+=vec3(.21,.32,.36)*safePow(sat(1.-abs(dot(n,v))),3.);
 col+=vec3(.62,.93,1.)*(bubble+.43*smoothstep(.6,.78,grooves+.11*fine))*mix(.28,1.,depth);
 col=mix(col,vec3(.86,.99,1.1),snow*.76);
 col*=ao*(.39+shade*(.42+.84*sat(dot(n,sun))));
 col+=vec3(1.,.88,.69)*sat(dot(n,sun))*shade*depth*.58;
 col+=vec3(.115,.19,.22)*smoothstep(.74,.94,fine)*smoothstep(.52,.8,channel);
 vec3 refl=sky(reflect(v,n));
 return mix(col,refl*ao,.8*f)+refl*shade*.034+vec3(1.,.95,.8)*shade*4.*safePow(dot(reflect(v,n),sun),95.);
}
vec3 sampleLake(vec2 pixel){
 vec2 uv=(2.*pixel-uResolution)/uResolution.y;
 vec3 aim= uCamMode==1?vec3(.2,2.45,1.):vec3(0.,1.65,1.);
 float a=.265+.085*sin(phase);
 vec3 eye=aim+vec3(sin(a)*18.,8.1+.42*cos(phase),cos(a)*18.);
 vec3 f=normalize(aim-eye),r=normalize(cross(f,vec3(0,1,0)));
 vec3 v=normalize(f*(uCamMode==1?8.5:3.24)+r*uv.x+cross(r,f)*uv.y);
 float w=-eye.y/v.y;
 for(int i=0;i<3;i++)w=(wave(eye.xz+w*v.xz)-eye.y)/v.y;
 float t=trace(eye,v,w);
 vec3 mist=vec3(.33,.45,.52);
 if(t>=0.)return mix(ice(eye+t*v,v),mist,smoothstep(21.,40.,t));
 vec3 p=eye+w*v;
 vec2 q=p.xz;
 float h=wave(q);
 vec2 slope=(vec2(wave(q+vec2(.02,0)),wave(q+vec2(0,.02)))-h)*50.;
 slope+=.16*(vec2(fbm2(q*3.+.22*sin(phase)),fbm2(q*2.7+.2*cos(phase)))-.5);
 vec3 n=normalize(vec3(-slope.x,1.,-slope.y));
 vec3 ray=reflect(v,n);
 float tr=ray.y<.001?-1.:trace(p+.013*n,ray,19.);
 vec3 reflection=tr<0.?sky(ray):mix(ice(p+.013*n+ray*tr,ray),sky(ray),smoothstep(6.,19.,tr));
 float fres=.022+.978*safePow(1.-sat(-dot(n,v)),5.);
 vec3 below=refract(v,n,.7519);
 float under=trace(p,below,1.65);
 float submerged=under<0.?0.:exp(-2.65*under);

 vec3 lake=vec3(.005,.019,.026)+reflection*(.073+.73*fres);
 if(under>=0.){
  vec3 hit=p+under*below;
  vec3 subNormal=normalAt(hit);
  lake+=submerged*vec3(.06,.147,.16)*(.28+.69*sat(subNormal.y)+.47*vnoise3(hit*9.));
 }
 return mix(lake,mist,smoothstep(24.,51.,w));
}
void main(){
 phase=TAU*fract(uTime/3.);
 sun=normalize(uLightMode==2?vec3(.99,.13,.1):uLightMode==3?vec3(.13,.42,-1.):vec3(-.64,.58,-.85));
 vec3 c=.5*(sampleLake(gl_FragCoord.xy+vec2(.22,.17))+sampleLake(gl_FragCoord.xy-vec2(.22,.17)));
 c=max(c,vec3(.005));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
 fragColor=vec4(pow(clamp(c,0.,1.),vec3(1./2.2)),1.);
}
