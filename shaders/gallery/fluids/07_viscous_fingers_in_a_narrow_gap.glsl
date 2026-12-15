#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float tau=6.283185307;
float hash(vec2 p){
 vec3 q=fract(p.xyx*vec3(.1031,.1030,.0973));
 q+=dot(q,q.yzx+33.33);
 return fract((q.x+q.y)*q.z);
}
float noise(vec2 p){
 vec2 i=floor(p),f=p-i;f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y)-.5;
}
vec2 flow(vec2 p){return vec2(noise(p),noise(p+47.2));}
float sq(float x){return x*x;}
float join(float a,float b,float k){return min(a,b)-.25/k*sq(max(0.,k-abs(a-b)));}
mat2 rot(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
// Implicit arrival front in a warped radial chart. Each fork
// inherits only the time left after the parent reaches it.
float front;
void twig(vec2 p,vec2 v,float r,float endR,float age,float len,float k){
 float growth=clamp(age/len,0.,1.);
 float h=clamp(dot(p,v)/dot(v,v),0.,growth);
 float d=length(p-h*v)-mix(r,endR,h)*smoothstep(-.11,.05,age);
 front=join(front,d+max(0.,-age),k);
}
void arm(vec2 p,float seed,float s,float age){
 // A child cannot extend backwards past the fork.
 if(p.x<-.24 || s*p.y<-.27)return;
 float r=hash(vec2(seed,3.));
 vec2 a=vec2(.32+.19*r,s*(.101+.055*r));
 float t=age-length(a);
 twig(p,a,.073,.059,age,length(a),.085);
 p-=a;
 if(p.x<-.19 || t<-.14)return;
 for(int j=0;j<2;j++){
  float z=seed+float(j)*7.;
  float b=hash(vec2(2.,z));
  float signY=j==0?s:-s;
  vec2 v=vec2(.165+.295*b,signY*(.096+.045*b)+s*.081);
  float life=t*(.59+.65*b);
  twig(p,v,.046,.042,life,length(v),.063);
  vec2 q=p-v;
  life-=length(v);
  if(q.x<-.14 || life<-.12 || abs(q.y)>.29)continue;
  for(int m=0;m<2;m++){
   float c=hash(vec2(z,11.+float(m)));
   vec2 w=vec2(.114+.31*c,(m==0?.092:-.092)+signY*.027+s*.047);
   twig(q,w,.031,.031+.011*c,life*(.45+.89*c),length(w),.046);
  }
 }
}
void tree(vec2 p,float i,float pump){
 i=mod(i,9.);
 float h=hash(vec2(i,23.));
 vec2 q=rot(-i*tau/9.-.14-.087*(h-.5))*p;
 float start=.43+.21*h;
 float age=.65+.84*pump+.20*uOpen+.42*hash(vec2(i,5.));
 twig(q,vec2(start,0),.14,.087,age,start,.11);
 q.x-=start;
 arm(q,i+12.,1.,age-start+.076*sin(i*7.1+pump*2.));
 arm(q,i+31.,-1.,age-start);
}
vec3 film(vec3 x){return sqrt(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.));}
// Entrained air between the plates. Keep the entire lens within its cell.
vec3 air(vec3 col,vec2 p,float freq,float px,float density){
 vec2 u=p*freq;
 vec2 i=floor(u);
 float h=hash(i+13.9);
 if(h>density)return col;
 float r=.027+.165*sq(h/density);
 vec2 x=fract(u)-.5-.50*(vec2(hash(i+48.1),hash(i-17.4))-.5);
 float d=length(x);
 float w=px*freq;
 if(d>r+w)return col;
 vec2 v=x/r;
 float l=dot(v,vec2(-.6,.8));
 float a=smoothstep(-w,w,r-d);
 float rim=smoothstep(.46,1.,d/r);
 vec3 bubble=col*(1.15-.96*rim);
 bubble+=vec3(.78,.9,1.)*(1.8*exp(-34.*dot(v-vec2(-.32,.48),v-vec2(-.32,.48)))+.44*rim*sq(max(0.,-l)));
 return mix(col,bubble,a*min(1.,r/w));
}
void main(){
 float phase=tau*fract(uTime/3.);
 float pump=.5-.5*cos(phase+.33+.22*sin(phase));
 vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
 vec2 xy=uCamMode==1?uv*.40+vec2(.67,.15):uv;
 vec2 p=xy+vec2(.49,.19);
 float rad=length(p);
 vec2 f=flow(p*2.65+.075*pump+.041*sin(phase));
 vec2 g=flow(p*6.2+f*1.1);
 vec2 q=p+.161*f+.042*g+.006*flow(p*19.+g);
 float id=(atan(q.y,abs(q.x)<.000001?.000001:q.x)-.14)*9./tau;
 front=length(q)-(.29+.105*pump);
 tree(q,floor(id),pump);
 tree(q,floor(id)+1.,pump);
 float pixel=(uCamMode==1?.8:2.)/uResolution.y;
 vec2 grad=vec2(dFdx(front),dFdy(front))/pixel;
 float d=front/clamp(length(grad),.78,1.35);
 vec2 n=grad*inversesqrt(.0001+dot(grad,grad));
 float key=dot(n,vec2(-.6,.8));
 float wet=1.-smoothstep(-pixel,pixel,d);
 vec2 a=p*(1.-.22*pump/(.7+rad))+.21*f+.08*g;
 vec2 b=flow(a*7.+g);
 vec2 c=a*14.+b*2.6;
 float vein=noise(c)+.55*noise(c*2.7)+.28*noise(c*6.);
 float grain=hash(gl_FragCoord.xy)-.5;
 float light=exp(-1.27*sq(xy.y-.52*xy.x-.15)-.52*sq(xy.x-.46));
 float band=exp(-abs(d)*34.);
 // Stretched flakes trace the shear in the thinner film.
 float lamina=noise(c*8.+vein);
 float streak=37.*vein+lamina*2.+a.x*31.;
 float thread=sin(streak);
 float mica=mix(sq(max(0.,thread)),.25,smoothstep(.7,3.2,fwidth(streak)))*smoothstep(.02,.43,lamina);
 float fleck=noise(a*308.+b*26.);
 float cloud=vein+.21*lamina+.13*fleck;
 vec3 ocean=vec3(.004,.058,.079)*(.125+1.85*light)*exp2(f.x+cloud*.64);
 float tint=clamp(.20+cloud*.57+f.y*.41+band*.52+.14*light,0.,1.);
 vec3 dye=mix(vec3(.066,.002,.003),vec3(1.14,.151,.012),tint);
 dye+=vec3(.66,.61,.14)*sq(sq(tint));
 dye*=.26+1.17*light+.21*g.y;
 dye*=1.-.28*uOpen;
 dye+=vec3(.32,.17,.057)*mica*(.26+light);
 ocean+=vec3(.008,.054,.078)*mica*light;
 vec3 col=mix(ocean,dye,wet);
 bool rake=uLightMode==2;
 bool back=uLightMode==3;
 if(rake)col*=.19+.68*sq(xy.y+.85);
 if(back)col*=.47+3.4*light;
 float incidence=rake?n.x:key;
 float glint=max(0.,incidence);
 float caustic=max(0.,-incidence);
 float gap=1.02+.32*f.y+.16*g.x+.43*uOpen;
 float z=d/gap;
 col*=1.-.93*exp(-abs(z)*173.);
 col*=1.-.79*exp(-sq((z-.014)/.022))*(1.-incidence)*.5;
 col+=vec3(1.,.44,.076)*exp(-sq((z+.011)/.006))*(.025+.73*caustic)*(.33+light);
 col+=vec3(.26,.82,1.)*exp(-sq((z-.009)/.005))*(.024+.39*glint);
 col+=vec3(1.,.96,.85)*exp(-sq((z+.003)/(.00145+pixel*.48)))*sq(sq(glint))*(rake?4.:1.61);
 col+=vec3(.12,.57,.69)*band*(.012+.065*glint);
 col=air(col,p,11.,pixel,.165);
 vec2 drift=p*(1.-.069*pump/(rad+.4))+.016*sin(phase)*g;
 col=air(col,drift,32.,pixel,.084);
 col=film(col+.003)+grain*.026;
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}
