#version 300 es
// 932 | The other side of rain • Cornu aspersum
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
#define S smoothstep
const float TAU=6.2831853;
float a,px;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float hash(vec2 p){
 uvec2 q=uvec2(ivec2(p));
 uint i=q.x*1597334677u+q.y*3812015801u;
 i=(i^(i>>16))*2246822519u;
 return float(i^(i>>13))*2.3283064e-10;
}
float n(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y)-.5;
}
float fb(vec2 p){return n(p)+.52*n(mat2(1.6,-1.3,1.3,1.6)*p)+.26*n(p*4.26);}
float join(float x,float y,float k){return min(x,y)-.25*k*sq(max(0.,1.-abs(x-y)/k));}
float disc(vec2 d,float k){return 1.-S(.51,1.47,dot(d,d)*k);}
vec3 garden(vec2 p){
 float sun=bell(length((p-vec2(-1.,.84))*1.22));
 float b=fb(p*1.63+4.);
 vec3 c=mix(vec3(.004,.014,.017),vec3(.067,.174,.133),S(-.49,.77,b+p.y*.28));
 c+=sun*vec3(.43,.383,.155)*(.73+b);
 // Fixed out-of-focus highlights, squared radii baked into lens weights.
 float gleam=
 disc(p-vec2(0.97399,0.41578),26.96793)+
 disc(p-vec2(-0.33683,-0.31870),97.57222)+
 disc(p-vec2(1.00146,0.04533),104.35133)+
 disc(p-vec2(-1.48688,-0.51344),65.45638)+
 disc(p-vec2(-0.39664,-0.40250),9.61029)+
 disc(p-vec2(1.30862,-0.08091),40.23722)+
 disc(p-vec2(-0.43931,-0.32983),15.97090)+
 disc(p-vec2(-1.22101,0.02601),23.52023)+
 disc(p-vec2(1.17672,0.11033),64.61641)+
 disc(p-vec2(-1.42737,-0.16831),24.25543)+
 disc(p-vec2(0.24103,0.17719),46.06005)+
 disc(p-vec2(1.39721,0.91283),21.63925)+
 disc(p-vec2(-0.51438,-0.34650),12.57079)+
 disc(p-vec2(0.87872,-0.00581),29.56539)+
 disc(p-vec2(-1.38222,-0.01285),10.74427)+
 disc(p-vec2(0.04048,0.35035),10.79237)+
 disc(p-vec2(-1.09231,0.07167),28.97106);
 c+=gleam*(.036+.28*sun)*vec3(1.,1.,.67);
 return c;
}
vec3 dew(vec2 p,float freq,vec3 c){
 vec2 g=p*freq,i=floor(g);
 float h=hash(i);
 if(h<.64)return c;
 vec2 d=fract(g)-.22-.56*vec2(hash(i+78.),hash(i-7.));
 d.y*=.92;
 float rad=.027+.173*sq((h-.55)/.45);
 d/=rad;
 float r=length(d),aa=px*freq/rad;
 if(r>1.+aa)return c;
 float k=dot(d,vec2(-.61,.79));
 vec3 b=c*(.26+.64*S(-.65,.82,-k));
 b+=vec3(.51,.68,.62)*bell((k+.64)*5.)*(1.-S(.55,1.,r));
 b+=vec3(2.,2.,1.65)*bell(length(d-vec2(-.36,.56))/(.146+.22*aa));
 return mix(c,b,1.-S(1.-aa,1.+aa,r));
}
vec3 shell(vec2 q,float r,float y){
 float z=sqrt(max(.001,1.-r*r));
 vec3 N=vec3(q,z);
 float l=dot(N,uLightMode==2?vec3(-.79,.58,-.19):vec3(-.26,.95,.18));
 float lat=dot(N,vec3(.33,.91,-.249));
 float az=atan(q.x*.94-q.y*.341,max(.19,z+.21*lat));
 float m=fb(vec2(az*15.,lat*6.));
 float growth=az+.14*lat*lat+.017*m+.004*n(q*35.);
 float grain=n(vec2(growth*159.,lat*3.))+.54*n(vec2(growth*335.,lat*11.));
 float b=lat+m*.075+grain*.024;
 float band=bell((b-.62)*15.)+.76*bell((b-.38)*12.)+bell((b-.17)*18.)+bell((b+.19)*9.)+bell((b+.47)*16.);
 float pigment=S(-.5,.78,band+.9*m+.38*grain);
 vec3 c=mix(vec3(.71,.298,.063),vec3(.048,.012,.005),pigment);
 c*=exp(.63*grain+.47*m)*( .065+max(l,0.)*.89);
 c+=vec3(.34,.119,.029)*exp(-z*5.)*(.46+l*.36);
 c+=vec3(.64,.78,.79)*bell(length(q-vec2(-.31,.77))*6.)*(.49+.67*grain);
 // Embossed suture encircling the lower whorl
 float seam=lat+.735+.079*az+.008*m;
 float patina=fb(q*34.);
 c*=exp(patina*.45);
 c+=vec3(.18,.116,.061)*S(.33,.7,patina+.15*m)*(.55+.47*l);
 c+=vec3(.28,.315,.33)*bell(length((q-vec2(-.37,.744))*vec2(7.,18.)))*(.39+grain*.53+patina*.38);
 c*=1.-.84*bell(seam/.036);
 c+=vec3(.115,.061,.032)*bell((seam+.051)/.023)*(.59+grain*.4);
 c+=vec3(.029,.043,.051)*bell((q.y+.68)*6.)*(.51+grain*.36);
 c*=.19+.81*S(.17,.46,abs(y));
 if(uLightMode==3)c+=vec3(.66,.173,.027)*exp(-z*2.)*(1.-.58*pigment);
 return c;
}
float feeler(vec2 p,vec2 root,vec2 tip,float size,float bend){
 vec2 v=tip-root;
 float t=clamp(dot(p-root,v)/dot(v,v),0.,1.);
 vec2 off=p-root-v*t-bend*t*(1.-t)*vec2(-v.y,v.x);
 return join(length(off)-size*(.52+1.35*sq(1.-t)),length(p-tip)-size*.95,size*.48);
}
void main(){
 vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
 a=TAU*fract(uTime/3.);
 float scale=uCamMode==1?.421:1.075;
 px=scale*2./uResolution.y;
 vec2 w=uv*scale+(uCamMode==1?vec2(.147,.085):vec2(.047,.073));
 vec2 p=mat2(.866025,-.5,.5,.866025)*w;
 float x=p.x-.008*sin(a);
 float head=S(.31,.81,x);
 float y=p.y+.048*cos(x*3.6+.45)-head*(.067+.026*sin(a-.5));
 vec2 q=(p-vec2(-.304+.007*sin(a-.65),.115+.009*cos(a)))/vec2(.674,.625);
 float r=length(q)+.006*n(q*16.)+.027*q.x*q.y+.013*sin(9.*q.x+q.y*2.)-.026*q.y;
 vec3 c=vec3(0);
 if(r>.986){
 vec3 clearPane=garden(w);
 c=clearPane;
 c=dew(w+3.,3.8,c);
 c=dew(w+7.,11.,c);
 c=mix(c,dew(w,26.,c),.36);
 c=mix(c,clearPane,uOpen);

 if(x<-.89){
  float path=abs(p.y+.048*cos(3.6*x+.45));
  float residue=path+.011*fb(p*45.)+.009*n(p*140.);
  float wet=(1.-S(.13,.19,path))*S(.91,1.21,-x);
  c+=vec3(.092,.137,.149)*wet*(bell((residue-.14)*137.)+.16+.29*n(p*vec2(9.,277.)));
 }
 }
 if(r<1.015 && (abs(y)>.095 || x<-.85))c=mix(c,shell(q,r,y),1.-S(.987,1.014,r));
 if(abs(y)<(x<.52?.283:.535) && abs(x)<1.31){
 float f=fb(vec2(x,y)*43.),fine=n(vec2(x,y)*236.);
 float s=y<0.?-1.:1.;
 vec2 h=vec2(x,abs(y));
 vec2 eye=vec2(1.118-.061*s+.036*sin(a+s),.391+.027*s+.055*cos(a+s*1.95));
 vec2 palp=vec2(.924+.022*sin(a+2.*s),.129+.023*cos(2.*a+s));
 float neck=length((h-vec2(.621,.004))*vec2(.74,1.))-.171;
 float skin=join(neck,feeler(h,vec2(.683,.087),eye,.023,-.23+.14*sin(a)),.071);
 skin=join(skin,feeler(h,vec2(.731,.072),palp,.016,.19),.035);
 float u=clamp((x+1.235)/1.87,0.,1.);
 float width=.193*sqrt(max(.0,1.-sq(1.-u)))*(.93+.16*sin(5.*u))+.004*f+.002*sin(51.*x-4.*a);
 float sole=length(vec2(x-clamp(x,-1.235,.586),y))-width;
 skin=join(skin,sole-.017-.019*head,.042)+.004*f;
 float lit=(2.*S(-.07,.07,y)-1.)*(uLightMode==2?-1.:1.);
 if(skin<.01 && sole>=-px){
  float rim=bell(skin/.013);
  float pebble=n(vec2(x,y)*112.);
  rim*=.81+.34*pebble;
  float mott=exp(1.28*f+.62*fine+.71*pebble);
  vec3 tissue=vec3(.126,.088,.049)*mott*(.54+.33*lit)+rim*vec3(.33,.21,.077)*(.7+.47*lit);
  tissue+=vec3(.7,.88,1.)*S(.36,.66,f+.45*fine)*(.21+.68*rim);
  tissue+=vec3(.16,.18,.18)*bell((skin+.008+.004*pebble)*230.)*S(-.05,.48,pebble+.22*f);
  tissue*=.3+.7*S(-.008,.038,sole);
  float pupil=length(h-eye);
  tissue*=.022+.978*S(.011,.017,pupil);
  tissue+=vec3(.77)*bell(length(h-eye-vec2(-.006,.006*s))/.004);
  c=mix(c,tissue,1.-S(-.005,.005,skin));
 }
 if(sole<.02){
  float v=y/max(.018,width);
  float center=(1.-S(.47,.88,abs(v)+f*.081))*S(.015,.113,u)*(1.-S(.9,1.,u));
  float phase=TAU*(12.3*u+.173*v*v+.154*sin(12.*u)+.019*f+.066*sin(19.*u-a)) - 5.*a;
  float pressure=sin(phase-.43)*center;
  float wave=.5+.5*cos(phase);
  float lift=wave*wave*center;
  vec2 st=vec2(x+.006*pressure,y);
  st.y+=.0028*pressure*v+.005*f;
  float stria=fb(st*vec2(32.,271.));
  float edge=exp(15.*min(0.,sole));
  float textureV=fb(st*14.)*.144+.095*stria+.074*f+.101*fine;
  float shade=.45+.153*v*(uLightMode==2?-1.:1.)+.123*cos(5.*x+2.);
  vec3 foot=mix(vec3(.61,.363,.189),vec3(.96,.786,.494),edge)*max(.12,shade+textureV)*exp(-(.73+textureV)*lift+.163*pressure);
  foot*=1.-.36*bell((sole+.012+.004*f)/.006);
  foot+=vec3(.91,.99,.98)*bell(sole/.0037)*(.36+.37*lit+.42*f);
  // Air caught along the seal and in shallow contracting furrows
  vec2 g=st*45.;
  vec2 tile=floor(g);
  vec2 micro=fract(g)-.31-.38*vec2(hash(tile),hash(tile+14.));
  float bubble=length(micro)-.21*sq(hash(tile-19.));
  float pocket=S(.73,.98,hash(tile+8.))*(.16+.6*edge+.25*lift);
  foot*=1.-.72*pocket*(1.-S(-.05,.055,bubble));
  foot+=vec3(.93,.96,.85)*pocket*bell(bubble/.067)*S(-.04,.13,micro.y);
  foot+=vec3(.13,.142,.127)*bell((sole+.023+.006*f)*98.)*S(-.29,.36,stria+.38*f);
  if(x>.48){
   float rasp=.5+.5*sin(a*2.+.3);
   vec2 lip=vec2(x-.69,h.y);
   float groove=abs(lip.x+.023-.54*lip.y)+.012*f;
   float jaws=length(vec2(lip.x+.55*lip.y,lip.y*1.16))+.009*f;
   float cleft=bell(groove/.011)*S(.006,.055,h.y);
   float d=length(vec2((lip.x+.30*lip.y)/(.011+.018*rasp),lip.y/.049))+.19*f;
   foot*=1.-.51*cleft*S(.55,.636,x);
   foot*=1.-.61*bell((jaws-.055)/.023);
   foot=mix(foot,vec3(.036,.008,.004)*exp(f*2.),1.-S(.67,1.31,d));
   foot+=vec3(.22,.144,.09)*bell((d-1.26)*4.);
  }
  if(uLightMode==3)foot*=vec3(.89,.59,.42);
  if(uLightMode==2)foot*=.61;
  c=mix(c,foot,1.-S(-px,px,sole));
 }
 }
 c*=1.-.17*dot(uv,uv);
 c=max(vec3(.003,.004,.005),c);
 c=clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
 c=pow(c,vec3(.454545));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
