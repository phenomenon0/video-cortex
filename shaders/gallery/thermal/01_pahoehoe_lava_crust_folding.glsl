#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// Pahoehoe | pressure front under a chilled basalt skin
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-thermal-lib-01-pahoehoe-lava-crust-folding
// David Hoskins hash and Krzysztof Narkowicz filmic curve, see THIRD_PARTY_NOTICES.md.
float phase,opening,px;
float hash12(vec2 p){
 vec3 h=fract(p.xyx*.1031);
 h+=dot(h,h.yzx+33.33);
 return fract((h.x+h.y)*h.z);
}
float n(vec2 p){
 vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
 return mix(mix(hash12(i),hash12(i+vec2(1,0)),f.x),
            mix(hash12(i+vec2(0,1)),hash12(i+1.),f.x),f.y)-.5;
}
const mat2 rot=mat2(.8,.6,-.6,.8);
float rock(vec2 p){return n(p)+.49*n(rot*p*2.13)+.26*n(p*4.51+9.);}
float sq(float x){return x*x;}
float cord(float a){
 return sqrt(.51-.5*cos(a+.38*sin(a-.85)));
}
// Inverse material displacement. The moving skin sticks at the margins.
vec2 material(vec2 p,out float wave){
 vec2 q=mat2(.923,.385,-.385,.923)*p;
 float x=q.x-.15*sin(q.y*2.2+.6);
 float theta=phase-3.6*q.y-1.8*x*x;
 wave=.5+.5*cos(theta);
 q.y-=.057*(1.-smoothstep(.36,.84,abs(x)))*sin(theta);
 return q;
}
// height, signed skin clearance, fold coordinate, pressure
vec4 sheet(vec2 p){
 float wave;
 vec2 q=material(p,wave);
 float x=q.x-.15*sin(q.y*2.2+.6);
 float side=x+.07*rock(q*2.3);
 float bank=abs(side)-.76+.09*sin(3.*q.y);
 float live=1.-smoothstep(-.23,.12,bank);
 float strain=live*wave;
 float y=q.y;
 float bend=y+.92*x*x+.095*rock(vec2(x*2.,y*2.6));
 float f=bend;
 float a=21.*f+2.8*n(vec2(x*1.7,f*3.));
 float fold=cord(a);
 float relief=.078*fold*(.89+.75*n(q*3.))+.023*cord(2.37*a+3.*n(q*4.));
 // The colder neighbouring flows have independent axes and pitches.
 float old=q.y-.26*x+.49*sq(abs(x)-1.28)+.24*rock(q*1.52);
 float a2=31.*old+2.*n(q*3.);
 float rugged=rock(q*5.);
 relief=mix(.052*cord(a2)+.022*cord(1.69*a2)+.044*rugged,relief,live);
 f=mix(old,bend,smoothstep(.24,.8,live));
 relief*=.68+.52*smoothstep(-.4,.4,rock(q*2.8));
 float h=.095+.105*live+.062*strain+.104*rock(q*1.6)+.032*rugged+relief;
 // Shear along levees and transverse splits across the swelling tongue.
 float jag=.072*rugged+.026*rock(q*20.);
 float split=abs(bend-.31+jag)-.046*live;
 float shear=abs(bank+jag)-.004+.055*n(q*2.);
 float fork=abs(x+.24-.24*y+jag)+.36*max(0.,abs(y-.04)-.42)-.009;
 float gap=min(shear,min(split,fork))+.053*n(q*9.)-.037*wave-.029*opening;
 h-=.049*(1.-smoothstep(-.006,.065,gap));
 return vec4(h,gap,f,wave);
}
float micro(vec2 p,vec4 s){
 float w; p=material(p,w);
 vec2 u=vec2(p.x,s.z);
 float wrinkle=rock(u*vec2(9.,58.));
 return .005*wrinkle+.0026*rock(rot*p*75.)+.0013*n(u*vec2(60,270))-.003*smoothstep(.28,.49,n(p*88.));
}
float surface(vec2 p){vec4 s=sheet(p);return s.x+micro(p,s);}
vec3 shade(vec2 uv){
 vec3 eye=normalize(vec3(.04,.75,1.));

 // Screen right and up in the ground plane.
 vec3 right=normalize(vec3(eye.y,-eye.x,0.));
 vec3 up=cross(right,eye);
 vec3 o=vec3(0.,.04,.24)+right*uv.x+up*uv.y;
 float t=(o.z-.76)/eye.z,prev=t;
 for(int i=0;i<150;i++){
  vec3 b=o-eye*t;
  float d=b.z-sheet(b.xy).x;
  if(d<.0001)break;
  prev=t;t+=min(.041,d*.24);
 }
 for(int i=0;i<6;i++){
  float m=.5*(prev+t);vec3 b=o-eye*m;
  if(b.z>sheet(b.xy).x)prev=m;else t=m;
 }
 vec3 b=o-eye*t;vec2 p=b.xy;vec4 s=sheet(p);
 vec2 e=vec2(max(.00069,.58*px),0.);
 vec3 N=normalize(vec3(surface(p-e)-surface(p+e),surface(p-e.yx)-surface(p+e.yx),2.*e.x));
 vec3 L=normalize(vec3(-.64,-.59,.63));
 if(uLightMode==2)L=normalize(vec3(.98,.1,.19));
 if(uLightMode==3)L=normalize(vec3(.1,-1.,.34));
 float sh=1.,ao=0.;
 for(int i=0;i<15;i++){
  float r=.009*exp(.31*float(i));
  vec3 l=b+L*r;
  sh=min(sh,4.*(l.z+.004-sheet(l.xy).x)/r);
  vec2 v=vec2(cos(2.4*float(i)),sin(2.4*float(i)));
  ao+=clamp((sheet(p+v*r).x-b.z)/r,0.,1.);
 }
 ao=exp(-.27*ao); sh=smoothstep(0.,1.,sh);
 float w; p=material(p,w);
 float grain=rock(p*94.),dust=rock(p*14.);
 vec3 R=reflect(-eye,N);
 float shine=pow(max(dot(R,L),0.),14.)*sh;
 float sky=smoothstep(-.1,.75,R.z);
 float key=max(dot(N,L),0.)*sh;
 vec3 c=vec3(.77,.85,1.)*(.009+.063*key+.027*sky+.32*shine)*ao*(1.+.63*grain+.36*dust);
 float d=s.y+.016*grain+.025*rock(p*37.);
 // Fine secondary openings follow compressed seams, dying out on the banks.
 float seam=abs(sin(10.5*s.z+1.15*n(vec2((p.x-.15*sin(p.y*2.2+.6))*1.7,s.z*3.))));
 float seamGap=.11*seam+.028*dust+.012*grain+.028*abs(p.x)-.022*s.w;
 d=min(d,seamGap+.007+.083*smoothstep(-.39,.25,rock(p*3.2))+.055*smoothstep(.51,.84,abs(p.x)));
 float heat=(1.-smoothstep(-.044,.012,d))*(.69+.34*s.w+.41*dust+.34*grain);
 heat=max(0.,heat);
 if(uLightMode!=1){
  c*=1.-.91*smoothstep(.0,.5,heat);
  c+=vec3(2.9*sq(heat),.32*sq(sq(heat)),.012*sq(sq(heat))*heat);
  c+=vec3(.134,.008,.0006)*exp(-max(d,0.)*42.);
 }else c=vec3((.095+.28*key+.055*sky)*ao*(1.+.35*grain));
 c=max(c,vec3(.004));
 return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
}
void main(){
 phase=6.2831853*fract(uTime/3.);
 opening=clamp(uOpen,0.,1.);
 px=(uCamMode==1?.91:2.18)/uResolution.y;
 vec2 uv=(gl_FragCoord.xy-uResolution*.5)*px;
 vec2 offset=px*vec2(.21,.26);
 fragColor=vec4(.486*(shade(uv-offset)+shade(uv+offset)),1.);
}
