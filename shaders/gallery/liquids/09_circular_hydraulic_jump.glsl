#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-liquids-lib-09-circular-hydraulic-jump
// An impinging jet spreads across a cobalt-decorated porcelain basin.
// uResolution: framebuffer dimensions in pixels. Optional uTime: seconds (default 0).
precision highp float;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;
const float PI=3.14159265;
vec2 frame() {
    return (2.*gl_FragCoord.xy-uResolution)/min(uResolution.x,uResolution.y);
}

float hash(vec2 p) {
    vec3 q=fract(p.xyx*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p) {
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float terrain(vec2 p) {
    mat2 m=mat2(1.62,1.19,-1.19,1.62);
    return .54*noise2(p)+.27*noise2(m*p+7.1)+.13*noise2(m*m*p+19.)+
           .06*noise2(m*m*m*p-8.3);
}

precision highp int;
uniform int uCamMode,uLightMode;
uniform float uOpen,uLoop;
float t,R,px;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float stroke(float d,float w){return 1.-smoothstep(w-px,w+px,abs(d));}
vec3 env(vec3 d, vec3 p){
 d=normalize(d+.36*p);
 d.xy=rot(uLightMode==2?1.3:uLightMode==3?-.42:0.)*d.xy;
 vec3 sky=mix(vec3(.005,.012,.023),vec3(.22,.36,.48),smoothstep(.12,.97,d.z));
 float panel=smoothstep(.0,.05,min(.24-abs(d.x+.43),.45-abs(d.z-.54)))*smoothstep(.0,.3,d.y);
 panel*=.18+.82*smoothstep(.009,.027,abs(d.x+.34));
 float strip=.59*bell((d.x-.52+.13*d.z)/.047)*smoothstep(-.33,.3,d.y);
 return sky+vec3(4.,5.,6.)*panel+vec3(10.,8.,5.)*strip+vec3(1.4,2.,2.5)*bell((d.z+.18)/.11);
}
float edge(vec2 v){
 return R+.029*(noise2(v*4.+vec2(cos(t),sin(t)))-.5)+.014*(noise2(v*14.+vec2(sin(3.*t),cos(2.*t)))-.5);
}
float water(vec2 p){
 float r=length(p);vec2 v=p/max(.001,r);
 float d=r-edge(v);
 // Hyperbolic impact flare is shared with the incoming column at z=.055.
 float film=.006+.00175/max(.031,r-.042*(1.+.085*sin(t)))
 +smoothstep(.125,.24,r)*(.000095*sin(72.*r-9.*t+noise2(v*6.)*2.)+.00011*sin(111.*r-13.*t+noise2(v*13.)*4.));
 if(d<-.045)return film;
 float swell=noise2(p*5.+vec2(cos(t),sin(t)));
 float x=d+.032*swell;
 float pool=.061+.009*(swell-.5)+.0022*sin(x*39.-4.*t+4.*swell)*exp(-3.*d)+.0013*sin(d*65.-6.*t+6.*noise2(p*7.))*exp(-4.*d)
 +.004*noise2(p*13.+v*sin(2.*t))+.0015*noise2(p*27.+vec2(sin(t),cos(t)));
 float curl=noise2(30.*p+vec2(sin(t*4.),cos(3.*t)))+.41*noise2(67.*p+vec2(cos(t*5.),sin(t*5.)));
 return mix(film,pool,smoothstep(-.018,.032,d)) + bell((d-.036)/.045)*(.022+.036*(curl-.7))*smoothstep(-.045,.0,d);
}
vec3 blossom(vec3 c,vec2 p,float size,float turn){
 vec2 q=rot(turn)*p/size;
 float a=atan(q.y,q.x+.00001),r=length(q);
 float k=cos(5.*a+.26*sin(3.*a));
 float petal=.77+.22*k-.09*bell((k-1.)/.048)+.04*sin(9.*a);
 float mask=1.-smoothstep(-px,px,size*(r-petal));
 float wash=smoothstep(.07,.83,r+.07*sin(a*31.)+.12*sin(a*14.));
 c=mix(c,mix(vec3(.016,.081,.18),vec3(.77,.81,.75),wash*(.78+.35*terrain(p*66.))),mask);
 float st=stroke(sin(11.*a+.6*sin(5.*a))*r*size*.091,.001)*smoothstep(.05,.1,r)*(1.-smoothstep(.28,.33,r));
 return mix(c,vec3(.93,.51,.12),max(st,stroke((r-.31)*size,.005)*smoothstep(.69,.96,cos(22.*a+1.2*sin(5.*a)))));
}
vec3 porcelain(vec2 p){
 float paint=terrain(p*22.);
 p+=.004*(paint-.5);
 float r=length(p-vec2(.075,.03));
 vec3 c=vec3(.006,.031,.076)*(.59+.56*terrain(p*4.)+.5*paint+.18*noise2(300.*p));
 float y=p.y-.43*p.x-.042*sin(7.*p.x)-.09+.016*(terrain(p*12.)-.5);
 float stem=stroke(y,.009+.006*sin(9.*p.x));
 stem=max(stem,stroke(y-.24*sin(4.*p.x),.006)*(1.-smoothstep(.44,.54,abs(p.x-.21))));
 c=mix(c,vec3(.21,.39,.45),stem*(1.-smoothstep(.79,.96,abs(p.x))));
 for(int i=0;i<8;i++){
  float j=float(i),x=-.82+.21*j;
  vec2 l=p-vec2(x,.43*x+.042*sin(7.*x)+.09);
  l=rot(-.35+1.22*cos(j*3.1))*l;
  float f=l.x/(.14+.046*sin(7.7*j));
  float w=.043*sin(PI*clamp(f,0.,1.));
  float b=l.y-.033*sin(f*3.);
  float leaf=smoothstep(.0,.003,w-abs(b));
  c=mix(c,vec3(.19,.42,.5)*(.52+.6*paint),leaf*(1.-.81*stroke(b,.002)));
 }
 c=blossom(c,p-vec2(.32,.25),.216,.7);
 c=blossom(c,p-vec2(.58,.54),.11,.1);
 c=blossom(c,p-vec2(.78,.39),.135,1.2);
 c=blossom(c,p-vec2(-.49,-.12),.158,1.);
 c=blossom(c,p-vec2(-.72,-.23),.089,.8);
 float bands=max(stroke(r-1.08,.016),stroke(r-1.04,.004));
 return mix(c,vec3(.78,.78,.63),bands)*(.81+.38*paint);
}
float jet(vec3 p){
 float z=max(.001,p.z-.006);
 float f=sin(t+1.1*z);
 float phase=21.*z+7.*t+1.8*sin(9.*z+3.*t);
 float radius=(.042+.009*z)*(1.+.085*f)+.0013*sin(phase)+.0007*sin(2.2*z+phase*2.);
 float ramp=smoothstep(.049,.115,z);
 radius=mix(.042*(1.+.085*sin(t)),radius,ramp);
 return length(p.xy-vec2(ramp*.0018*sin(.67*z+phase),0))-radius-.00175/z;
}
// Small entrained air pockets in the rough water just downstream.
vec3 air(vec3 c, vec2 q, float envelope){
 vec2 cell=floor(q);
 float seed=hash(cell);
 vec2 uv=fract(q)-.5+.31*(vec2(hash(cell+3.),hash(cell-6.))-.5);
 float size=.065+.195*seed*seed;
 float rr=length(uv)/size;
 float aa=min(.85,min(.08,px*34.)/size);
 float coverage=(1.-smoothstep(1.-aa,1.+aa,rr))*envelope;
 vec3 bubble=c*.38+vec3(.31,.55,.66)*(.21+bell((rr-.81)/.19))+
    vec3(1.5)*bell(length(uv/size-vec2(-.35,.38))/.32);
 return mix(c,bubble,coverage);
}
vec3 shade(vec2 s){
 const float a=.65,b=.759934;
 vec3 eye=vec3(0,-b,a);
 vec3 base=vec3(s.x,s.y/a,0);
 vec3 dir=eye/a;
 float hi=.15,lo=0.;
 for(int i=1;i<=26;i++){
  float z=.15*(1.-float(i)/26.);
  if(z<water((base+dir*z).xy)){lo=z;break;}
  hi=z;
 }
 for(int i=0;i<7;i++){
  float z=(lo+hi)*.5;
  if(z<water((base+dir*z).xy))lo=z;else hi=z;
 }
 vec3 p=base+lo*dir;
 vec2 e=vec2(.002,0);
 vec3 n=normalize(vec3(water(p.xy-e)-water(p.xy+e),water(p.xy-e.yx)-water(p.xy+e.yx),.004));
 float r=length(p.xy),d=r-edge(p.xy/max(.001,r));
 float h=s.y/b;
 bool stream=false;
 if(abs(s.x)<.23 && h>-.12){
  hi=h+.28;lo=max(h-.13,.055);
  for(int i=1;i<=52;i++){
   float z=mix(h+.28,lo,float(i)/52.);
   if(jet(base+dir*z)<0.){lo=z;stream=true;break;}hi=z;
  }
  if(stream){
   for(int i=0;i<8;i++){
    float z=(lo+hi)*.5;
    if(jet(base+dir*z)<0.)lo=z;else hi=z;
   }
   p=base+dir*lo;
   n=normalize(vec3(normalize(p.xy),(jet(p+e.yyx)-jet(p-e.yyx))/.004));
  }
 }
 vec3 ref=reflect(-eye,n);
 float F=.021+.979*pow(1.-clamp(dot(n,eye),0.,1.),5.);
 vec3 ray=refract(-eye,n,1./1.333);
 vec2 q=p.xy+ray.xy*p.z/max(.22,-ray.z);
 vec3 c=porcelain(q);
 float light=.4+.92*bell(length(q+vec2(.35,-.3))*.95);
 c*=light*(1.-.48*smoothstep(.91,1.29,length(q)))*exp(-vec3(3.,.9,.34)*p.z);
 if(stream || r<.18){
  float u=n.x+.055*sin(p.z*13.+5.*t)+.032*sin(p.z*34.+11.*t);
  vec3 through=normalize(vec3(-u*1.5,.65-1.9*u*u,.34+.6*n.z));
  c=mix(c,env(through,p)*.105+vec3(.026,.06,.081)*(.72+.34*sin(17.*u+1.3*sin(15.*p.z+4.*t)))+vec3(.5,.63,.72)*bell((u-.58)*11.),smoothstep(.021,.145,p.z));
 }else{
  float focus=sin(41.*d-4.*t+4.*noise2(p.xy*6.))+sin(64.*d-6.*t+5.*noise2(p.xy*8.));
  c*=1.+smoothstep(.042,.12,d)*(.34*focus+.72*bell((focus-1.31)*4.));
  c*=1.-.53*bell((d+.002)/.026);
  c+=vec3(.115,.29,.35)*bell((d-.033)/.042)*smoothstep(.28,.8,terrain(p.xy*65.+vec2(cos(t*3.),sin(3.*t))));
 }
 c=mix(c,env(ref,p),F);
 if(!stream && d>-.018 && d<.21){
  vec2 v=p.xy/max(.001,r);
  float pack=smoothstep(.32,.66,noise2(v*15.+vec2(cos(t),sin(t))));
  vec2 carried=p.xy-v*(R-.68+.017*sin(2.*t+4.*v.x));
  c=air(c,carried*34.,pack*bell((d-.069)/.046)*smoothstep(-.018,.021,d));
  c=air(c,carried*65.+7.,.68*bell((d-.05)/.034)*smoothstep(-.018,.021,d));
 }
 float br=length(base.xy-vec2(.075,.03));
 if(br>1.14&&!stream){
  float w=(br-1.14)/.1;
  vec3 rim=vec3(.67,.69,.62)*(.5+.36*cos(4.*w)+.26*s.y+.073*noise2(base.xy*155.))+vec3(.8)*bell((w-.36)/.047)+vec3(.21,.16,.09)*bell((w-.77)/.05);
  vec3 slate=vec3(.035,.041,.049)*(.26+terrain(s*17.))*smoothstep(1.18,1.48,br);
  c=mix(c,mix(rim,slate,smoothstep(.98,1.,w)),smoothstep(0.,.22,w));
 }
 return max(c,.003);
}
// ACES approximation by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md
void main(){
 t=2.*PI*fract(uTime/3.);
 R=.68+.074*sin(t-.69);
 float zoom=uCamMode==1?.345:.995;
 px=2.*zoom/uResolution.y;
 vec2 s=frame()*zoom+(uCamMode==1?vec2(.54,.19):vec2(.075,.032));
 vec3 c=.5*(shade(s+px*vec2(.24,.2))+shade(s-px*vec2(.24,.2)));
 c=clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
 c=pow(c,vec3(.45455));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
