#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-30-pressure-ice
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Arctic pack-ice pressure ridge beside a dark tidal lead under low polar twilight sun:
// translucent turquoise fractured ice blocks, wind-drifted sastrugi snow, brash-ice margin, and sea smoke.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform int uView, uLight, uDebug;
uniform float uSlide;    // lateral camera translation in metres
uniform bool uReference; // finer primary traversal for intersection checks
uniform vec3 uEye, uTarget;
out vec4 fragColor;

float sat(float x) { return clamp(x, 0., 1.); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

float hash(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}
vec2 hash2(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.xx + a.yz) * a.zy);
}
float n(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x),
             mix(hash(i + vec2(0, 1)), hash(i + 1.), f.x), f.y);
}
const mat2 R = mat2(.8, .6, -.6, .8);
float fb(vec2 p) {
  return .52 * n(p) + .26 * n(R * p * 2.03 + 17.1) + .14 * n(p * 4.19 - 8.3) +
         .08 * n(R * p * 8.37 + 3.1);
}
float fb3(vec2 p) {
  return .58 * n(p) + .28 * n(R * p * 2.05 + 11.2) + .14 * n(p * 4.13 - 4.7);
}
float ridge(vec2 p) { return 1. - abs(2. * fb(p) - 1.); }

vec3 aces(vec3 x) {
  const mat3 m1 = mat3(.59719, .07600, .02840, .35458, .90834, .13383, .04823, .01566, .83777);
  const mat3 m2 = mat3(1.60475, -.10208, -.00327, -.53108, 1.10813, -.07276, -.07367, -.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + .0245786) - .000090537;
  vec3 b = v * (.983729 * v + .4329510) + .238081;
  return clamp(m2 * (a / b), 0., 1.);
}
uniform float uTime;
uniform int uCamMode,uLightMode;
float phase;
vec3 sun;
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float bank(vec2 q){
 return q.x-.24*q.y+.44+.9*sin(.72*q.y)+.78*(fb(q*1.6)-.5);
}
float edge(vec2 q){return min(bank(q),4.5+.077*q.y-q.x+.64*sin(.43*q.y)+1.25*fb(.48*q)+.36*n(q*4.));}
float ground(vec2 q){
 float a=bank(q);
 float pile=exp(-sq((a+2.)/1.65));
 pile*=1.-smoothstep(10.,24.,q.y)*(.66+.31*n(q*.73));
 vec2 wind=R*q*vec2(.85,4.6);
 float crest=smoothstep(.35,.72,fb(wind+.72*fb(q*2.)));
 crest+=.42*smoothstep(.41,.67,fb(wind*3.+1.4*crest))*(.2+.8*crest);
 return .078+.037*crest+.106*fb(q*vec2(.5,2.))+smoothstep(.0,1.9,-edge(q))*(.11+.12*fb(.6*q))+smoothstep(.01,1.17,-a)*pile*(.32+.76*fb(q*1.4));
}
vec3 sky(vec3 v){
 float y=max(.0,v.y),d=length(v-sun);
 vec3 c=mix(vec3(.93,.678,.56),vec3(.067,.19,.38),smoothstep(.025,.415,y));
 c+=vec3(1.32,.66,.21)*exp(-5.*d)+vec3(3.,1.47,.47)*exp(-25.*d)+vec3(9.,7.,4.)*(1.-smoothstep(.007,.009,d));
 vec2 q=v.xz/max(.038,y+.041)*vec2(1.27,1.42);
 // Two overlapping banks carry vapour eastward across the inversion.
 float time=phase/6.2831853;
 float cloud=0.;
 for(int i=0;i<2;i++){
 float age=fract(time+.5*float(i));
 vec2 a=q+vec2(-.056*age,.004*age+float(i)*.012);
 cloud+=sq(sin(age*3.14159265))*(.72*fb(a)+.21*fb(3.7*a)+.07*n(27.*a));
 }
 float veil=smoothstep(.39,.625,cloud)*smoothstep(.015,.123,y);
 c=mix(c,mix(vec3(.97,.67,.52),vec3(.14,.185,.27),smoothstep(.385,.69,cloud))+vec3(1.44,.69,.25)*exp(-d*6.),.78*veil);
 return c;
}
struct Hit{float t;vec3 N;float id;float thick;float lip;};
float secondT;
void planeCut(inout float nearT,inout float farT,inout vec3 N,vec3 o,vec3 v,vec3 a,float h){
 float b=dot(a,v),t=(h-dot(a,o))/(abs(b)<1e-7?1e-7:b);
 if(b<0.){if(t>nearT){secondT=nearT;nearT=t;N=a;}else secondT=max(t,secondT);}else farT=min(farT,t);
}
void plate(inout Hit H,vec3 ro,vec3 rd,vec3 c,vec3 size,float yaw,float tilt,float roll,float id){
 vec3 o=ro-c,v=rd;
 float t=clamp(-dot(o,v),0.,H.t);
 if(dot(o+t*v,o+t*v)>dot(size,size))return;
 mat2 A=rot(yaw),B=rot(tilt),C=rot(roll);
 o.xz=A*o.xz;v.xz=A*v.xz;o.xy=B*o.xy;v.xy=B*v.xy;o.yz=C*o.yz;v.yz=C*v.yz;
 vec3 iv=sign(v)/max(abs(v),vec3(.000001)),m=-o*iv,k=size*abs(iv);
 vec3 l=m-k,r=m+k;
 float a=max(l.x,max(l.y,l.z)),b=min(r.x,min(r.y,r.z));
 if(b<a||a<.0001||a>H.t)return;
 secondT=max(min(l.x,l.y),min(l.z,max(l.x,l.y)));
 vec3 N=-sign(v)*step(vec3(a),l);
 planeCut(a,b,N,o,v,vec3(.66,.32-id,.73),(.35+.34*id)*size.x+.23*size.z);
 planeCut(a,b,N,o,v,vec3(-.86,-.43+.6*id,-.49),(.34+.38*id)*size.x+.19*size.z);
 planeCut(a,b,N,o,v,vec3(.93,-.26,-.34),size.x*(.52+.45*id)+size.z*.16);
 planeCut(a,b,N,o,v,vec3(-.6,.23,.81),(.74-.45*id)*size.x+.42*size.z);
 planeCut(a,b,N,o,v,vec3(.25,.97,.09),size.y+.083*size.x);
 planeCut(a,b,N,o,v,vec3(-.14,-.98,.18),size.y+.07*size.z);
 planeCut(a,b,N,o,v,vec3(-.41,.88,-.32),.34*size.x+.81*size.y+.12*size.z);
 planeCut(a,b,N,o,v,vec3(.27,-.63,.74),(.49+.25*id)*size.z+.55*size.y);
 if(b<a||a>H.t)return;
 // Break the broad faces at the margins.
 for(int j=0;j<4;j++){
 vec2 w=hash2(vec2(id*52.,j));
 vec2 d=rot(1.57*(float(j)+w.x))*vec2(1,0);
 vec3 cut=vec3(d.x,(w.y-.5)*2.,d.y);
 planeCut(a,b,N,o,v,cut,(.48+.37*w.x)*dot(size,abs(cut)));
 }
 if(b<a||a>H.t)return;
 // Wind and impacts spall the outer few centimetres of a broken edge.
 float lip=min(a-secondT,b-a)*max(.17,abs(dot(normalize(N),v)));
 float scale=min(.056,size.y*.29);
 if(lip<scale*2.&&a<24.){
 vec3 point=o+a*v;
 vec2 q=vec2(point.x+.78*point.y,point.z-.61*point.y);
 float loss=scale*smoothstep(.31,.75,fb(q*18.+id)+.22*(n(q*74.)-.5));
 float wear=1.-smoothstep(.0,scale*2.,lip);
 if(b-a<loss*wear)return;
 }
 N.yz=N.yz*C;N.xy=N.xy*B;N.xz=N.xz*A;
 H=Hit(a,normalize(N),id,b-a,lip);
}
bool outside(vec3 o,vec3 v,float end,vec2 q,float s){
 vec3 d=vec3(q.x,.63,q.y)-o;
 return length(d-v*clamp(dot(d,v),0.,end))>1.53*s+.82;
}
// Longest two wave components carry free brash. Analytic height and derivatives.
vec3 swell(vec2 q){
 vec2 k=vec2(1.9,3.2),l=vec2(-4.7,1.6);
 float a=dot(k,q)-3.*phase,b=dot(l,q)-3.*phase+1.;
 return vec3(.006*sin(a)+.0035*sin(b),.006*k*cos(a)+.0035*l*cos(b));
}
Hit ice(vec3 o,vec3 v,float end){
 Hit h=Hit(end,vec3(0,1,0),-1.,0.,1.);
 plate(h,o,v,vec3(-2.15,1.35,3.8),vec3(2.03,.245,1.13),1.11,1.18,.44,.4);
 plate(h,o,v,vec3(-3.,1.23,4.),vec3(1.74,.24,.92),-.14,-1.06,.11,.7);
 plate(h,o,v,vec3(-1.92,1.1,3.15),vec3(1.36,.185,.87),.91,.72,-.29,.81);
 plate(h,o,v,vec3(-1.43,.79,2.82),vec3(1.47,.148,.49),1.21,.95,.28,.36);
 for(int i=0;i<95;i++){
 float j=float(i);
 vec2 a=hash2(vec2(j,17)),b=hash2(vec2(j,4));
 float z=-4.+j*.29+.58*(a.y-.5),x=.24*z-.44-.9*sin(.72*z)-3.8*a.x;
 float s=(.36+.88*b.y)*(.58+.46*smoothstep(-3.,2.,z))*(1.-.51*exp(-sq((z-6.1)/1.36)));
 // A rafted reach behind the sail and a jumble of short crushed blocks in front.
 float raft=smoothstep(3.6,5.3,z)*(1.-smoothstep(10.,12.,z));
 float crush=1.-smoothstep(-2.,1.4,z);
 s*=1.-.35*crush-.21*raft;
 float old=smoothstep(10.,15.,z);
 x-=raft*.45+1.54*old;
 s*=1.-.55*old;
 if(edge(vec2(x,z))>-.09)continue;
 if(outside(o,v,h.t,vec2(x,z),s))continue;
 float tilt=mix((b.x-.5)*2.6,.21-.84*a.x,smoothstep(.1,1.,sin(z*1.04)));
 plate(h,o,v,vec3(x,ground(vec2(x,z))-(.077+.084*crush+.34*old)*s,z),s*vec3(1.,.089+.16*a.x,.25+.6*b.x),mix(a.y*4.+.6*sin(z),.85+.72*a.y,raft),mix(tilt,-.14-.25*b.x,raft),mix(1.45*(a.x-.45),.12*b.y,raft),b.y);
 }
 for(int i=0;i<84;i++){
 vec2 a=hash2(vec2(i,56)),b=hash2(vec2(i,24));
 float z=-3.+float(i)*.135,x=.24*z-.44-.9*sin(.72*z)-1.9*a.x;
 float s=.08+.48*b.y*b.y;
 if(edge(vec2(x,z))>-.05)continue;
 if(outside(o,v,h.t,vec2(x,z),s))continue;
 plate(h,o,v,vec3(x,ground(vec2(x,z))-.25*s,z),s*vec3(1.,.31,.61),a.y*6.,(b.x-.5)*1.9,a.x-.5,b.y);
 }
 for(int i=0;i<94;i++){
 vec2 a=hash2(vec2(i,211)),b=hash2(vec2(i,245));
 float z=-3.95+6.5*a.x;
 float x=.24*z-.44-.9*sin(.72*z)-.78*sq(a.y)-.15;
 if(edge(vec2(x,z))>-.045)continue;
 float s=.055+.29*sq(b.x)*(.58+.51*n(vec2(z*2.,14.)));
 if(outside(o,v,h.t,vec2(x,z),s))continue;
 plate(h,o,v,vec3(x,ground(vec2(x,z))-.09*s,z),s*vec3(1.,.17+.27*b.y,.35+.54*a.y),a.x*2.+b.y*3.,a.y*1.45-.91,b.x-.61,b.y);
 }
 for(int i=0;i<104;i++){
 vec2 a=hash2(vec2(i,99)),b=hash2(vec2(i,101));
 float z=-3.7+float(i)*.083,x=.24*z-.44-.9*sin(.72*z)-1.42*a.x;
 float s=.035+.24*sq(b.y);
 if(a.x<.14||edge(vec2(x,z))>-.04)continue;
 if(outside(o,v,h.t,vec2(x,z),s))continue;
 plate(h,o,v,vec3(x,ground(vec2(x,z))-.29*s,z),s*vec3(1.,.44,.68),a.y*6.,b.x*2.9,a.x,b.x);
 }
 // Detached brash, with most of the draft below the waterline.
 for(int i=0;i<136;i++){
 float j=float(i),group=floor(j/17.);
 vec2 a=hash2(vec2(i,77)),b=hash2(vec2(i,79)),eddy=hash2(vec2(group,116));
 float center=-2.78+2.32*group+.95*(eddy.x-.5);
 float spread=a.y-.5;
 float z=center+spread*(.86+1.58*eddy.y);
 float shore=.24*z-.44-.9*sin(.72*z);
 float x=shore+.21+(.3+eddy.x*1.32)*sq(a.x)+.38*eddy.y;
 if(group==2.||group==5.)x=4.5+.077*z+.64*sin(.43*z)-.95*sq(a.x);
 float sizeBias=1.-smoothstep(.08,.51,abs(spread));
 float s=.029+(.067+.21*sizeBias)*sq(b.x);
 if(mod(j,17.)==0.)s=.164+.196*eddy.y;
 if(outside(o,v,h.t,vec2(x,z),s))continue;
 vec3 wave=swell(vec2(x,z));
 float spin=2.9*eddy.y+1.74*b.y;
 vec2 local=rot(spin)*wave.yz;
 plate(h,o,v,vec3(x,wave.x-.175*s,z),s*vec3(1.,.27,.32+.64*a.y),spin,.09*(a.x-.43)-local.x,.09*(a.y-.63)+local.y,a.x);
 }
 return h;
}
vec3 render(vec2 pix){
 vec3 eye=vec3(1.48,1.27,-5.45),look=vec3(-.38,.63,3.);
 if(uView==1||uCamMode==1){eye=vec3(.28,1.05,-.22);look=vec3(-2.,1.48,3.6);}
 if(uView==2){eye=vec3(6.,3.,13.);look=vec3(-2.,1.,2.);}
 if(length(uEye-uTarget)>.001){eye=uEye;look=uTarget;}
 vec3 f=normalize(look-eye),right=normalize(cross(abs(f.y)>.999?vec3(0,0,1):vec3(0,1,0),f)),up=cross(f,right);
 eye+=right*uSlide;
 vec2 uv=(2.*pix-uResolution)/uResolution.y;
 vec3 v=normalize(f+.41*(uv.x*right+uv.y*up));
 Hit h=ice(eye,v,130.);
 float t=.001;int steps=0;
 for(int i=0;i<520;i++){
 steps=i;
 vec3 p=eye+t*v;
 if(t>=h.t||p.y>2.&&v.y>=0.)break;
 if(p.y>1.69){t+=(p.y-1.68)/max(.001,-v.y);continue;}
 float l=edge(p.xz)+ .34*(p.y-.085)+.044*(fb(p.xz*8.+p.y*4.)-.5),g=max(l,p.y-ground(p.xz)),sea=p.y-swell(p.xz).x,d=min(sea,g);
 if(d<.0007){
 vec2 e=vec2(.004,0),q=p.xz;
 vec3 N=normalize(vec3(ground(q-e)-ground(q+e),.008,ground(q-e.yx)-ground(q+e.yx)));
 if(l>p.y-ground(q))N=normalize(vec3(edge(q+e)-edge(q-e),.00272,edge(q+e.yx)-edge(q-e.yx)));
 h=Hit(t,N,sea<=g?-3.:-2.,1.,1.);break;
 }
 t+=max(t*.00052,d*(uReference?.32:.57));
 }
 vec3 col=sky(v);
 float az=dot(v.xz,vec2(1.,.63));
 // Remote hummock fields in a shallow inversion.
 float pack=.003+.023*fb(vec2(az*10.,9.))+.003*n(vec2(az*280.,1.));
 col=mix(col,vec3(.54,.53,.61)+vec3(.61,.31,.12)*exp(-5.*length(v-sun)),1.-smoothstep(pack-.002,pack+.003,v.y));
 col=mix(col,vec3(.46,.51,.59)+.24*fb(vec2(az*90.,v.y*550.)),1.-smoothstep(.14*pack,.37*pack,v.y));
 if(h.t<130.){
 vec3 p=eye+h.t*v,N=h.N;
 if(h.id==-2.)N=normalize(mix(N,vec3(0,1,0),.92*smoothstep(9.,32.,h.t)));
 Hit shadow=ice(p+.006*N,sun,18.);
 float vis=shadow.id<0.?1.:.09*exp(-4.*shadow.thick);
 if(h.id!=-3.&&vis>.1){
 for(float t=.035;t<6.;t*=1.55){
 vec3 r=p+N*.012+t*sun;
 if(r.y>1.55)break;
 vis=min(vis,smoothstep(-.021-t*.021,.013+t*.021,max(edge(r.xz),r.y-ground(r.xz))));
 }
 }
 float openSky=1.;
 float above=p.y-ground(p.xz);
 if(h.id>=0.&&edge(p.xz)<0.)openSky*=.31+.69*smoothstep(.0,.29,above);
 if(h.id!=-3.){
 Hit roof=ice(p+.008*N,normalize(N+vec3(.15,1.,.22)),2.);
 Hit side=ice(p+.008*N,normalize(N+vec3(-.84,.42,-.54)),1.35);
 openSky*=.18+.47*smoothstep(.0,1.3,roof.t)+.35*smoothstep(.0,.88,side.t);
 }
 if(h.id==-2.){
 float f=smoothstep(7.,16.,h.t);
 vis=mix(vis,.34,f);
 openSky=mix(openSky,1.,f);
 }
 float snow=h.id==-2.?smoothstep(.18,.58,N.y):smoothstep(.52,.91,N.y);
 vec3 albedo=mix(mix(vec3(.035,.32,.49),vec3(.42,.78,.82),max(h.id,.0)*.34+.04),vec3(.95,.98,1.),snow);
 col=albedo*(vec3(.27,.425,.65)*(.61+.39*N.y)*openSky+vec3(3.7,1.86,.83)*vis*sat(dot(N,sun)));
 if(h.id==-2.&&N.y>.3){
 vec2 w=R*p.xz;
 col*=.74+.34*fb(w*vec2(6.,42.))+.18*n(w*125.)*(1.-smoothstep(.004,.01,h.t/uResolution.y));
 }
 if(h.id>=0.||h.id==-2.&&N.y<.3){
 vec3 tangent=normalize(cross(N,abs(N.y)<.82?vec3(0,1,0):vec3(1,0,0)));
 vec2 st=vec2(dot(p,tangent),dot(p,cross(N,tangent)))+h.id*13.;
 if(h.id<0.)st=vec2(p.z+.32*p.x,p.y)+.035*fb(p.xz*9.);
 vec2 drift=rot(h.id*3.7)*st;
 float bands=fb(drift*vec2(2.,21.)+.34*fb(st*5.));
 float milk=.58*fb(st*2.)+.42*bands;
 float frost=.31*fb(st*24.)+.14*fb(st*75.)+.55*milk;
 float chips=smoothstep(.52,.74,frost+.155*N.y-.095*max(0.,h.id));
 float rind=exp(-max(h.lip,.0)*16.)*smoothstep(.21,.74,fb(st*27.));
 chips+=.83*rind;
 float fissure=0.;
 // Subsurface fracture planes continue across adjoining faces.
 for(int k=0;k<3;k++){
 float j=float(k);
 vec2 a=rot(j*1.37+h.id*7.)*vec2(p.x+.83*p.z,p.y-.31*p.z);
 float w=1.1+j*1.36;
 float crack=abs(fract(a.x*w+.31*n(a*3.2)+.11*fb(a*16.)+.34*abs(fract(a.y*2.6)-.5))-.5)/w;
 fissure+=exp(-crack/max(.003,h.t/uResolution.y*.47))*smoothstep(.36,.68,fb(a*3.+j));
 }
 float glow=exp(-2.45*h.thick)*(.14+.86*openSky)*(.28+.7*milk);
 col*=.66+.61*milk;
 // Broad reflected sky on sheltered, bare faces, fading beneath granular frost.
 vec3 direction=reflect(v,N);
 float film=(1.-snow)*sat(1.-chips)*openSky;
 col+=film*(.042+.26*pow(1.-sat(-dot(v,N)),3.))*mix(vec3(.07,.16,.23),vec3(.93,.76,.6),exp(-4.*abs(direction.y)));
 float rim=pow(1.-sat(-dot(v,N)),2.);
 col+=openSky*vec3(.91,.53,.38)*(.13+rim)*sat(dot(N,sun)+.24)*(.28+.72*vis);

 col+=vec3(.32,.39,.46)*openSky*(chips+1.17*fissure)*(.63+(.89*fb(st*89.)-.44)*(1.-smoothstep(.003,.014,h.t/uResolution.y)));
 col+=vec3(.082,.61,.58)*glow*(.38+1.24*smoothstep(.58,2.5,p.y))*(1.-snow*.83)+vec3(.24,.3,.32)*pow(1.-sat(-dot(v,N)),4.)*openSky;
 }
 if(h.id>=0.){
 float wet=smoothstep(.0,.068,p.y);
 col*=mix(vec3(.16,.32,.46),vec3(1.),wet);
 }
 if(h.id==-3.){
 vec2 q=p.xz;
 vec2 slope=-swell(q).yz;
 float fetch=smoothstep(0.,.76,edge(q));
 for(int j=0;j<17;j++){
 float i=float(j),k=6.+i*i*.46;
 vec2 axis=rot(.42+2.13*hash(vec2(i,19.)))*vec2(1,0);
 float omega=floor(sqrt(9.81*k)/2.094+.5);
 slope+=axis*.012*cos(k*dot(axis,q)-omega*phase+5.*i+2.*n(q*.81+i))*(1.-smoothstep(.4,2.,k*h.t/(max(.05,-v.y)*uResolution.y)));
 }
 N=normalize(vec3(slope.x*(.45+.55*fetch),1.,slope.y*(.45+.55*fetch)));
 vec3 r=reflect(v,N);
 Hit mirror=ice(p,r,26.);
 vec3 ref=sky(r);
 ref+=vec3(1.36,.81,.46)*exp(-sq(length(r-sun)*31.));
 float dist=.01;
 for(int j=0;j<45;j++){
 if(dist>min(12.,mirror.t))break;
 vec3 a=p+dist*r;
 if(a.y>.92)break;
 float d=max(edge(a.xz),a.y-.16);
 if(d<.004){mirror=Hit(dist,vec3(0),.2,0.,1.);break;}
 dist+=max(.023,d*.6);
 }
 if(mirror.id>=0.)ref=mix(vec3(.032,.099,.15),vec3(.27,.4,.52),sat(.2+.62*mirror.N.y+.28*mirror.id));
 col=mix(vec3(.009,.037,.062),ref,.026+.88*pow(1.-sat(dot(-v,N)),4.));
 }
 col=mix(col,sky(normalize(vec3(v.x,.01,v.z))),1.-exp(-h.t*(.0028+.017*smoothstep(6.,30.,h.t))));
 if(uDebug==1)return .5+.5*N;
 }
 if(uDebug==2)return vec3(float(steps)/520.,0,h.t/130.);
 // Wind tears low streamers off the warmer lead. Integrate only up to the first surface.
 float mist=0.;
 for(int j=0;j<13;j++){
 float d=2.8+float(j)*1.28;
 if(d>=h.t)break;
 vec3 a=eye+v*d;
 if(a.y>1.35||a.y<.0)continue;
 float l=edge(a.xz);
 if(l<-.8)continue;
 vec2 w=vec2(a.x-.54*a.y+.16*a.z,a.y*2.2+a.z*.18);
 float m=0.;
 for(int k=0;k<2;k++){
 float age=fract(phase/6.2831853+float(k)*.5);
 m+=sq(sin(3.14159265*age))*fb(w*1.75-vec2(age*1.2,age*.58+float(k)*.31));
 }
 mist+=smoothstep(-.8,.68,l)*smoothstep(.37,.79,m)*(1.-smoothstep(.05,1.25,a.y))*smoothstep(0.,1.42,h.t-d);
 }
 return aces(mix(col,vec3(1.05,.74,.57),1.-exp(-.114*mist)));
}
void main(){
 phase=6.2831853*fract(uTime/3.);
 sun=normalize(uLight==1?vec3(.32,.94,-.34):uLight==2||uLightMode==2?vec3(.82,.16,.42):uLightMode==3?vec3(-.23,.18,1.):vec3(.16,.134,1.));
 vec3 c=pow(max(.5*(render(gl_FragCoord.xy+vec2(.22,.28))+render(gl_FragCoord.xy-vec2(.22,.28))),0.),vec3(1./2.2));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1);
}
