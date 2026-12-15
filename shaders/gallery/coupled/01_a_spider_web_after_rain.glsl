#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;

float px,t,wind,load,center,anchor,fall,R,stretch;
vec3 gold,sky;
vec2 key;
float sq(float x){return x*x;}
float hash(float x){return fract(sin(x*71.32+1.234)*4351.63);}
float noise(vec2 p){
 vec2 f=fract(p);f=f*f*(3.-2.*f);
 float i=dot(floor(p),vec2(1,127));
 return mix(mix(hash(i),hash(i+1.),f.x),mix(hash(i+127.),hash(i+128.),f.x),f.y);
}
float bell(vec2 p){return exp(-dot(p,p));}
vec3 garden(vec2 p){
 vec2 q=p+vec2(.009*wind,0);
 float a=noise(q*4.1)+.35*noise(q*10.)+.085*noise(q*24.);
 vec3 c=vec3(.002,.007,.009)+vec3(.017,.075,.079)*sq(a)*smoothstep(-.6,.4,q.y+.35*q.x);
 c+=gold*(.32+.55*a)*bell((q-vec2(-.48,.31))*vec2(3.,3.6));
 c+=sky*.08*bell((q-vec2(.39,-.46))*4.);
 // Defocused canopy openings, with brighter edges on the aperture.
 for(int i=0;i<19;i++){
  float j=float(i);
  vec2 b=vec2(hash(j+5.)*1.6-.8,hash(j+84.)*1.3-.65);
  float r=.018+.115*hash(j+104.);
  vec2 off=(q-b)/r;
  float d=dot(off,off);
  c+=mix(gold,sky,smoothstep(-.4,.1,b.x))*(.014+.24*sq(sq(hash(j+640.))))*(1.-smoothstep(.62,1.39,d))*(.6+.54*d);
 }
 c+=gold*.09*bell((q-vec2(-.49,-.26))*vec2(10.,9.));
 c*=1.-.47*exp(-sq((q.x+.31-.4*q.y)*11.))-.27*exp(-sq((q.x-.54+.23*q.y)*15.));
 c+=vec3(.029,.063,.044)*sq(a)*bell((q-vec2(-.3,-.5))*3.5);
 return c*(1.-.74*dot(p,p));
}
// Inverted morning canopy seen through a water lens.
vec3 water(vec2 n,vec2 pos,float r,float blur){
 float z=sqrt(max(.0001,1.-dot(n,n)));
 vec2 v=-n/(z+.37)+pos*.62;
 float leaves=noise(v*3.5)+.48*noise(v*9.3)+.18*noise(v*25.);
 float h=v.y+.17*v.x+.48*(leaves-.81);
 float sun=bell((v-vec2(-.55,.58))*3.1);
 vec3 c=sky*(.07+.21*leaves)+gold*(.08+.26*leaves+sun*2.);
 c*=.26+.74*smoothstep(.04,.36,h+.15*noise(13.*v));
 c=mix(vec3(.012,.026,.026)*sq(leaves),c,smoothstep(-.08,.04,h));
 float hedge=noise(v*vec2(8.,3.))+.47*noise(v*vec2(29.,9.));
 c=mix(vec3(.004,.011,.012)*(.4+hedge),c,smoothstep(-.03,.02,v.y+.26-.26*v.x+.52*(hedge-.8)));
 for(int i=0;i<7;i++){
  float j=float(i);
  float f=v.x-.6+j*.23+.18*hash(j+5.)+v.y*(.5-.16*j)+.12*sq(v.y);
  float tip=v.y-.08-.53*hash(j);
  float seed=abs(f+.009*sin(87.*tip))+.18*abs(tip+.084);
  c*=.18+.82*smoothstep(.014,.036,seed);
  c*=.09+.91*smoothstep(.0,.018,abs(f)+.027*tip+max(tip,0.));
 }
 c*=.1+.9*smoothstep(.11,.6,z);
 float gl=length(n-key);
 c+=gold*(.31*exp(-gl*gl*22.)+6.*(1.-smoothstep(.039,.067+blur,gl))+.54*exp(-gl*gl*440.));
 c+=sky*.24*bell((n-vec2(.61,.52))*vec2(4.,14.))*(.2+leaves);
 c+=sky*.28*exp(-sq((length(n)-.86)*26.))*smoothstep(.24,.84,n.y);
 c+=mix(sky,gold,.5+.5*n.y)*(.13+.64*abs(n.x))*exp(-6.*z);
 c+=gold*1.9*bell((n+key*1.1)*vec2(15.,18.));
 return c;
}
void silk(inout vec3 c,vec2 p,float h,float along,float id,float blur,float wet){
 float d=abs(h);
 if(d>.024+blur*2.+px*2.)return;
 float w=px+blur;
 float l=.12+.77*sq(sin(along*17.+id))+.21*noise(vec2(along*190.,id));
 vec3 hue=mix(gold,sky,.5+.47*sin(8.*along+id));
 if(blur<.0015){
  float bead=fract(along*148.+.47*sin(811.*along+id)+id)-.5;
  l+=.29*exp(-sq(bead*8.))*noise(vec2(along*62.,id));
  c+=hue*.17*exp(-sq((h-.0015-.0008*sin(121.*along))/w));
 }
 c+=hue*l*(.00115/w*exp(-sq(d/w))+.054*exp(-d*240.));
 float a=along*19.+id*57.;
 for(int k=-1;k<=1;k++){
  if(abs(fract(a)-.5-float(k))>.68+w*31.)continue;
  float j=floor(a)+float(k);
  float r=(.0014+.012*sq(sq(hash(j+43.))))*wet;
  if(id==20.||id==4.)r*=.14+.86*smoothstep(.004,.023,min(abs(p.x+.414),abs(p.x-.315)));
  vec2 delta=vec2((a-j-.26-.48*hash(j))/19.,h+.26*r);
  float dist=length(delta);
  if(dist<r+w*1.6){
   float f=r/(r+blur);
   vec2 uv=delta/max(r,w);
   vec3 b=hue*(.47+1.26*bell((uv-key)*1.7));
   if(blur<.0035)b=mix(b,water(uv,p,r,blur/r),smoothstep(.45,1.,f));
   c=mix(c,b,f*(1.-smoothstep(r-w,r+w*1.6,dist)));
  }
 }
}
vec2 beadA,beadB;
float ra,rb;
// Rounded Green function for a point force on a pinned silk span.
float deflect(float s,float m){
 float l=s/m,r=(1.-s)/(1.-m);
 return .5*(l+r-sqrt(sq(l-r)+.012));
}
float strand(float x){
 float s=(x+.414)/.729;
 float y=.12+.14*x+wind*.007;
 float shift=.019*sq(ra/.055),shiftB=.012*sq(rb/.041);
 float sag=(load-shift-shiftB)*deflect(s,(center+.414)/.729);
 sag+=shift*deflect(s,(beadA.x+.414)/.729)+shiftB*deflect(s,(beadB.x+.414)/.729);
 return y-.098*s*(1.-s)-sag;
}
// Carry lens coordinates through the same meniscus as the contour.
vec3 joinWater(vec3 a,vec2 q,float radius,float k){
 float b=length(q)-radius;
 float f=clamp(.5+.5*(a.z-b)/k,0.,1.);
 return vec3(mix(a.xy,q/radius,f),mix(a.z,b,f)-k*f*(1.-f));
}
vec3 shape(vec2 p){
 float origin=mix(anchor,-.079+.074*uOpen,smoothstep(1.8,1.84,t)*(1.-step(2.21,t)));
 vec2 q=p-vec2(center,origin-.57*R-fall);
 q.y/=stretch;
 q.x*=sqrt(stretch)*(1.+clamp(q.y/R,-1.,1.)*(.075+.17*(stretch-1.)));
 vec3 field=vec3(q/R,length(q)-R);
 if(ra>.00001)field=joinWater(field,p-beadA,ra,min(.024,.7*ra));
 if(rb>.00001)field=joinWater(field,p-beadB,rb,min(.022,.7*rb));
 // Capillary bridge thins during recoil, leaving the wet contact behind.
 float neck=smoothstep(1.82,1.91,t)*(1.-smoothstep(1.91,1.968,t));
 if(neck>.001){
  vec2 bridge=p-vec2(center,anchor);
  bridge.y-=clamp(bridge.y,-.055*neck,0.);
  field=joinWater(field,bridge,.009*neck,.018*neck);
 }
 return joinWater(field,p-vec2(center,anchor),.012,.013);
}
void main(){
 float zoom=uCamMode==1?2.5:1.;
 px=1./(zoom*uResolution.y);
 vec2 p=(gl_FragCoord.xy-.5*uResolution)*px+vec2(.037,-.035)*(zoom>1.?1.:0.);
 t=3.*fract(uTime/3.);
 wind=sin(6.2831853*t/3.);
 gold=vec3(1.,.575,.212);sky=vec3(.41,.79,1.);
 key=vec2(-.53,.56);
 if(uLightMode==2){key=vec2(.83,.29);gold=vec3(1.,.32,.12);sky*=.62;}
 if(uLightMode==3){key=vec2(-.32,.85);gold=vec3(.83,.91,1.)*1.55;sky*=1.4;}
 float a=smoothstep(.03,1.07,t),b=smoothstep(.52,1.44,t);
 float release=smoothstep(1.866,1.985,t);
 float age=max(t-1.84,0.);
 float refill=smoothstep(2.21,3.,t);
 ra=.055*(1.-smoothstep(.78,1.,t)+refill);
 rb=.041*(1.-smoothstep(1.14,1.4,t)+refill);
 // Transfer the incoming volumes into the pendant bead.
 float va=ra/.055,vb=rb/.041;
 float volume=.064*.064*.064+.055*.055*.055*(1.-va*va*va)+.041*.041*.041*(1.-vb*vb*vb);
 R=pow(max(volume,.000001),1./3.);
 R=mix(R,.012+.052*refill,step(2.21,t));
 fall=4.95*age*age*(1.-step(2.21,t));
 stretch=1.+.17*smoothstep(1.25,1.78,t)+.38*smoothstep(1.68,1.92,t)-.55*smoothstep(1.92,2.06,t);
 center=.048-.016*sin(a*3.14159)+wind*.007;
 load=(.076+.031*a+.017*b+300.*(volume-.064*.064*.064)*smoothstep(.48,.85,t))*(1.-release)+.076*refill+
 release*(.017+.042*cos(37.*age)*exp(-5.*age))*(1.-refill);
 load*=1.-.41*uOpen;
 
 float x=mix(-.284,center,a*(1.-step(2.2,t))),y=mix(.258,center,b*(1.-step(2.2,t)));
 beadA=vec2(x,0);beadB=vec2(y,0);
 anchor=strand(center);
 beadA.y=strand(x)-.48*ra;beadB.y=strand(y)-.49*rb;
 vec3 c=garden(p);
 for(int i=-2;i<=1;i++){
  float j=float(i);
  float x0=j<0.?-.414+(j+1.)*.38:.315+j*.48;
  float slope=-x0*1.25;
  float dy=p.y-(.12+.14*x0+wind*.007);
  silk(c,p,(p.x-x0-slope*dy)*inversesqrt(1.+slope*slope),p.y,j+8.,.00032+.025*abs(p.y-.1),1.04);
 }
 for(int i=1;i<=5;i++){
  float j=float(i);
  float height=.123+.14*p.x+.131*j+.008*sin(j*36.)+wind*.007;
  float span=.365*(1.-1.25*(height-.12-.14*p.x));
  float arc=fract(.5+(p.x+.044*span/.365)/max(.077,span*2.));
  height-=.57*span*arc*(1.-arc);
  silk(c,p,p.y-height,p.x,j+28.,.003*j+.006*abs(p.x),1.3);
 }
 if(p.x>-.414&&p.x<.315)silk(c,p,p.y-strand(p.x),p.x,4.,0.,.69);
 else silk(c,p,p.y-.12-.14*p.x-wind*.007+.032*abs(sin((p.x-(p.x<0.?-.414:.315))*8.)),p.x,20.,.001,1.4);
 // Wet junctions at the two load-bearing radii.
 float pin=p.x<0.?-.414:.315;
 vec2 node=p-vec2(pin,.12+.14*pin+wind*.007);
 c+=mix(sky,gold,.54)*(.49*bell(node*112.)+.56*bell(node*350.));
 vec3 lens=shape(p);
 if(lens.z<px){
  vec2 n=lens.xy;
  vec3 drop=water(n,p,R,0.);
  float silkY=(strand(p.x)-p.y);
  float filament=abs(silkY-.013*(1.-dot(n,n)));
  drop*=1.-.54*exp(-sq(filament/(.00075+px)));
  drop+=gold*.44*exp(-sq((filament-.00135)/(.00036+px)))*sq(n.x);
  c=mix(c,drop,1.-smoothstep(-px,px,lens.z));
 }
 c+=gold*.095*smoothstep(.02,.06,R)*bell((p-vec2(center,anchor-.57*R-fall)-key*R)*32.);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
 fragColor=vec4(sqrt(clamp(c,0.,1.))+.007*(hash(gl_FragCoord.x+gl_FragCoord.y*81.)-.5),1.);
}
