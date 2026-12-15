#version 300 es
// Chiton overlapping plates | Tonicella-inspired, animal/16
// Original provenance and morphological references in credit.md, animal/16.
// David Hoskins hash, Inigo Quilez smooth maximum and soft shadow methods,
// Krzysztof Narkowicz filmic curve. See THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float TAU=6.283185307;
float phase;
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float hash(vec2 p){
 vec3 a=fract(p.xyx*.1031);
 a+=dot(a,a.zyx+31.32);
 return fract((a.x+a.y)*a.z);
}
float n(vec2 p){
 vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fb(vec2 p){
 mat2 m=mat2(1.61,1.22,-1.22,1.61);
 float v=.53*n(p);
 p=m*p+13.;v+=.27*n(p);
 p=m*p+19.;v+=.14*n(p);
 return v+.06*n(m*p);
}
// Fractures in the host cobble, with branching chipped shoulders.
float joint(vec2 p){
 float f=.085*(fb(12.*p)-.5)+.15*(n(3.*p)-.5);
 float a=p.y-.41*p.x+f;
 float b=p.x+.38*p.y-.29*f;
 return min(abs(abs(a-.088)-.879),abs(b+.98)+max(.46-p.y,0.));
}
float oval(vec2 p){
 vec2 q=abs(p)/vec2(.98,.545);
 return sqrt(dot(q,q)-.47*sq(min(q.x,1.)*min(q.y,1.)));
}
// Height, valve number (-2 stone, -1 mantle), distance to free lip, shell radius
vec4 scene(vec2 p){
 float r=oval(p);
 float base=.043-.08*dot(p,p)+.088*(n(p*3.1+9.)-.5)+.036*(n(p*10.)-.5);
 if(r>1.015){
  float j=joint(p);
  base-=smoothstep(1.015,1.19,r)*(.052*exp(-32.*j)+.068*exp(-7.*j)+.09*smoothstep(1.22,1.65,r));
 }
 if(r>1.04)return vec4(base,-2,0,r);
 float rock=base;
 float rim=r+.018*(n(p*29.)-.5)+.023*(n(p*7.)-.5);
 float foot=mix(.048-.08*dot(p,p),base,smoothstep(.68,.997,rim))+(.040+.057*smoothstep(.0,.235,1.-rim))*smoothstep(-.008,.065,1.-rim);
 foot=max(base,foot);
 if(rim>=1.008)return vec4(rock,-2,0,rim);
 float x=p.x,y=abs(p.y);
 float v=sqrt(y*y+.00032);
 float s=oval(p*vec2(1.19,1.366));
 float u=(x+.157*v-.042*exp(-v*16.)+.004*sin(21.*x+10.*p.y))/.184+3.;
 float id=clamp(floor(u)+1.,0.,7.);
 float edge=id-u;
 float side=smoothstep(.01,.12,y);
 float flex=.022*sin(phase-x*3.6)+.078*sat(uOpen);
 float arch=.31-.191*s*s-.079*v+flex*sat(1.-s*s);
 float ridge=y*2.4-edge;
 float wedge=(.006*smoothstep(-.16,.08,ridge)+.004*exp(-sq(7.*ridge)))*side*(1.-smoothstep(.86,1.,edge));
 float lift=.026*sat(1.-edge)+wedge-.026*(1.-smoothstep(0.,.123,edge));
 if(id==7.)lift=.029*exp(-sq((x-.657)*16.)-sq(y*10.))*smoothstep(0.,.38,1.-edge);
 float shell=arch+lift-.108*smoothstep(.91,1.075,s);
 if(shell<foot||s>1.08)return vec4(foot,-1,0,rim);
 return vec4(shell,id,edge,s);
}
vec4 finishAt(vec2 p,vec4 h){
 float id=h.y,e=h.z,r=h.w;
 float fine=n(p*325.);
 if(id< -1.5){
  float g=fb(p*34.),a=fb(p*5.+3.)+.34*(g-.5);
  float j=joint(p);
  float crust=smoothstep(.561,.62,a+.11*(fine-.5))*smoothstep(.01,.09,j);
  float pit=smoothstep(.66,.82,g);
  vec3 c=mix(vec3(.012,.024,.032),vec3(.10,.126,.118),g);
  c=mix(c,mix(vec3(.087,.014,.045),vec3(.32,.101,.135),sat(.45+3.*(.63-a)+g-.52))*(.24+g),crust);
  c*=mix(.27,1.,smoothstep(.0,.047,j))*mix(.21,1.,smoothstep(1.003,1.135,r));
  return vec4(c*(.36+.47*fine)*(1.-.85*pit),.008*g+.001*fine-.005*pit+.002*crust);
 }
 if(id<0.){
  float ang=atan(p.y,p.x);
  float b=fb(p*16.)+.13*cos(ang*16.+5.*n(p*6.))+.36*(fb(p*63.)-.5);
  vec2 q=vec2(ang*394./TAU,r*57.);
  q+=.83*vec2(n(p*29.),n(p*31.)); q.x+=.5*floor(q.y); q+=.2*(hash(floor(q))-.5);
  float sc=1.-smoothstep(.18,.56,length(fract(q)-.5));
  vec3 c=mix(vec3(.056,.015,.014),vec3(.37,.146,.056),smoothstep(.36,.78,b));
  return vec4(c*(.56+.68*sc+.3*fine),.00155*sc+.001*fine);
 }
 float y=abs(p.y),a=hash(vec2(id,2.));
 vec2 q=vec2(e,y*4.);
 if(id==0.||id==7.)q=vec2(length(vec2(abs(p.x)-(id==7.?.657:.535),y*.81))*3.8,atan(y+.00001,abs(p.x)-(id==7.?.657:.535))*.44);
 float w=fb(q*vec2(4.,8.)+a*7.);
 // Pigment deposited along changing growth fronts and radial sectors
 float lateral=smoothstep(-.12,.14,y*2.4-e);
 float grain=fb(p*102.);
 float age=q.x+.19*q.y;
 float bend=abs(fract(q.y*2.37+.32*w+.33*a+.21*n(q*3.))-.5);
 float line=age*(2.9+.36*a)+bend*(.75+.63*w)+.79*w+.15*grain+.45*a;
 float d=abs(fract(line)-.5);
 float field=fb(q*vec2(3.,4.)+a*15.)+.24*(grain-.5);
 float band=smoothstep(.24,.57,field+.16*lateral);
 vec3 c=mix(vec3(.103,.009,.021),vec3(.65,.088,.034),smoothstep(.24,.64,field));
 c=mix(c,vec3(.88,.30,.065),smoothstep(.56,.84,w+.16*grain)*.75);
 float width=.08+.16*field;
 c=mix(c,vec3(.025,.009,.025),1.-smoothstep(width,width+.058,d));
 c=mix(c,vec3(.062,.30,.39),band*(1.-smoothstep(.51*width,.85*width,d)));
 c=mix(c,vec3(.98,.73,.46),(.37+.63*band)*(1.-smoothstep(.12*width,.54*width,d)));
 if(id==0.||id==7.)c=mix(mix(vec3(.19,.044,.018),vec3(.85,.44,.19),grain),c,smoothstep(.055,.224,q.x));
 float radial=atan(y,max(.002,e*.184));
 if(id==0.||id==7.)radial=q.y*2.27;
 float rib=sin(radial*54.+w*2.)*smoothstep(.03,.17,y)*lateral;
 float stria=sin(132.*age+7.*w+grain)*(grain+.12);
 if(id==0.||id==7.){rib*=smoothstep(.08,.34,q.x);stria*=smoothstep(.08,.34,q.x);}
 float pit=smoothstep(.78,.985,fine);
 float lip=id==7.?0.:1.-smoothstep(.025,.116,e+.036*(grain-.5));
 c=mix(c,mix(vec3(.28,.084,.037),vec3(.93,.71,.44),grain),lip);
 return vec4(c*(.46+.4*w+.62*grain-.54*pit+.079*rib+.05*stria),.00024*fine+.0002*stria+.0011*w+.00052*rib-.00052*pit);
}
vec3 sampleScene(vec2 uv){
 float az=.42+.23*sin(phase),el=.94+.13*cos(phase);
 vec3 V=vec3(sin(az)*cos(el),-cos(az)*cos(el),sin(el));
 vec3 R=vec3(cos(az),sin(az),0);
 vec3 target=uCamMode==1?vec3(.04,-.19,.2):vec3(0,0,.115);
 vec3 o=target+(R*uv.x+cross(V,R)*uv.y)*(uCamMode==1?.67:1.72);
 vec3 p=o+V*((.46-o.z)/V.z);
 vec3 prev=p;
 for(int i=0;i<110;i++){
  float d=p.z-scene(p.xy).x;
  if(d<.000035){
   if(d<0.)for(int k=0;k<10;k++){
    vec3 mid=.5*(prev+p);
    if(mid.z<scene(mid.xy).x)p=mid;else prev=mid;
   }
   break;
  }
  prev=p;
  p-=V*d*.49;
 }
 vec4 h=scene(p.xy),m=finishAt(p.xy,h);
 float eps=max(uCamMode==1?.00062:.00124,(uCamMode==1?.34:.77)/uResolution.y);
 vec2 grad=vec2(0.);
 for(int i=0;i<4;i++){
  vec2 v=i==0?vec2(1,0):i==1?vec2(-1,0):i==2?vec2(0,1):vec2(0,-1);
  vec2 q=p.xy+eps*v;
  vec4 b=scene(q);
  grad+=v*(b.x+(b.y==h.y?finishAt(q,b).w:m.w));
 }
 vec3 N=normalize(vec3(-grad,2.*eps));
 vec3 L=normalize(uLightMode==2?vec3(-1,.12,.21):uLightMode==3?vec3(.2,1,.36):vec3(-.53,.38,.87));
 float sh=1.,ao=0.,t=.006;
 for(int i=0;i<18;i++){
  vec3 a=p+t*L;
  sh=min(sh,sat(.5+3.5*(a.z+.002-scene(a.xy).x)/t));
  t*=1.33;
 }
 for(int i=0;i<12;i++){
  float a=float(i)*2.4,d=.014*exp2(float(i%4));
  ao+=sat((scene(p.xy+d*vec2(cos(a),sin(a))).x-p.z)/d);
 }
 ao=exp(-.235*ao);
 if(h.y==-1.)ao*=.45+.55*smoothstep(.76,.878,h.w);
 if(h.y>=0.)ao*=1.-.29*smoothstep(.88,1.,h.w);
 float nd=sat(dot(N,L)),sp=sat(dot(N,normalize(L+V)));
 vec3 lit=m.rgb*(vec3(.26,.34,.46)*ao*(uLightMode>=2?1.36:1.)+vec3(1.29,1.09,.89)*nd*sh)*(.72+.28*ao);
 lit+=(h.y< -1.5?.25:1.)*sh*(.095*pow(sp,36.)+.46*pow(sp,280.));
 lit+=vec3(.7,.87,1.)*(.015+.25*pow(1.-sat(dot(N,V)),4.))*ao*smoothstep(.1,.8,reflect(-V,N).z);
 return lit*mix(.52,1.,smoothstep(.04,.93,ao))+.002;
}
void main(){
 phase=TAU*fract(uTime/3.);
 vec2 uv=gl_FragCoord.xy-.5*uResolution;
 vec2 d=vec2(.28,.18);
 vec3 c=.5*(sampleScene((uv-d)/uResolution.y)+sampleScene((uv+d)/uResolution.y));
 c*=1.-.42*dot(uv/uResolution.y,uv/uResolution.y);
 c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1);
}
