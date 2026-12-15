#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float T=6.2831853;
// Scene units are fractions of the uncropped image height.
float t,px;
vec2 sun;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float hash(float x){
 uint a=uint((x+8192.)*512.);
 a^=a>>16;a*=0x7feb352du;a^=a>>15;a*=0x846ca68bu;a^=a>>16;
 return float(a)*2.3283064e-10;
}
vec2 perp(vec2 v){return vec2(-v.y,v.x);}
float noise(vec2 p){
 vec2 f=fract(p);f=f*f*(3.-2.*f);
 float i=dot(floor(p),vec2(1.,191.));
 return mix(mix(hash(i),hash(i+1.),f.x),mix(hash(i+191.),hash(i+192.),f.x),f.y);
}
float pulse(float phase){float x=.5+.5*cos(T*phase);return sq(sq(x));}
float arrival(float x){return .202+.46*x;}
float wind(float x,float time){
 float q=time-arrival(x);
 return (.98+.38*uOpen)*pulse(q)+.066*sin(T*(q*2.-.15))-.12*pulse(q-.29);
}
vec2 bend(float x,float time,float flex){
 float a=wind(x,time)*flex;
 return vec2(a,-a*(a+.045));
}
float cover(float d,float r,float w){
 return sat((r+.58*w-d)/w)*min(1.,2.*r/w);
}
vec3 field(vec2 p){
 vec2 q=p+vec2(-.019*wind(p.x,t),0);
 float n=noise(q*4.)+.52*noise(q*10.)+.23*noise(q*21.);
 float h=sat(.8*p.y+.72*n-.52);
 vec3 c=mix(vec3(.004,.016,.021),vec3(.041,.092,.067),h*h);
 float d=length(p-sun);
 c+=vec3(1.,.54,.17)*(.32*exp(-4.6*d)+2.25*exp(-13.*d))*(.32+n);
 for(int i=0;i<95;i++){
   float k=float(i)+217.;
   vec2 a=vec2(1.55*hash(k)-.1,hash(k+80.)*1.08);
   float r=.008+.059*sq(hash(k+134.));
   vec2 offset=q-a;
   if(dot(offset,offset)>1.54*r*r)continue;
   float v=length(offset)/r;
   c+=vec3(1.,.72,.29)*sq(hash(k+320.))*(.018+.66*exp(-4.*length(a-sun)))*(1.-smoothstep(.74,1.24,v))*(.7+.55*v);
 }
 for(int i=0;i<36;i++){
   float k=float(i)+52.;
   float x=hash(k)*1.6-.18,y=.038+hash(k+41.)*.39;
   float r=.016+.068*hash(k+117.),b=.013+.027*hash(k+190.);
   if(abs(p.x-x)>2.*r+b+.085)continue;
   float f=wind(x,t)*r*.58;
   vec2 a=vec2(x+f,y-f*f);
   float v=length(p-a);
   float stem=p.x-x-f*sq(sat(p.y/y))+.13*(y-p.y)*(hash(k+75.)-.5);
   c=mix(c,vec3(.045,.064,.012),.29*(1.-smoothstep(.0,b,abs(stem)))*smoothstep(-b,b,y-p.y));
   float z=1.-smoothstep(r*.78-b,r+b,v);
   c=mix(c,vec3(.59,.53,.32)*(.2+h+exp(-4.*length(a-sun))),z*(.082+.21*sat(v/r)));
   c*=1.-.17*(1.-smoothstep(.0,.46*r+b,v));
 }
 return c;
}
void grass(inout vec3 c,vec2 p,float layer){
 for(int i=0;i<42;i++){
   float k=float(i)+97.*layer;
   float x=hash(k)*1.8-.3,y=.09+.47*sq(hash(k+72.));
   float b=mix(.006,.023,layer);
   if(p.y>y+b)continue;
   float h=sat(p.y/y);
   float a=(hash(k+126.)-.5)*.51;
   if(abs(p.x-x-h*a)>.24*h*h+.031)continue;
   float d=p.x-x-h*(a+.16*h*wind(x,t));
   float r=(.004+.012*hash(k+83.))*(1.-h);
   vec3 col=mix(vec3(.006,.017,.011),vec3(.21,.26,.047),hash(k+19.)*h);
   c=mix(c,col,cover(abs(d),r,b)*.83);
 }
}
void globe(inout vec3 c,vec2 p,vec2 root,float R,float flex,float tilt,float id,int count,float blur){
 float w=wind(root.x,t);
 vec2 shift=bend(root.x,t,flex);
 vec2 center=root+shift;
 vec2 q=(p-center)/R;
 float aa=(px+blur)/R;
 float h=sat(p.y/center.y);
 float x=(p.x-root.x+tilt*(1.-h)-shift.x*h*h)/R;
 float r=.049+.014*(1.-h)+.024*smoothstep(.85,1.,h);
 float s=x/r;
 float stria=noise(vec2(s*8.+h*.8,h*26.));
 float side=sign(sun.x-center.x);
 float light=sat(.36+.6*s*side);
 vec3 st=mix(vec3(.016,.032,.008),vec3(.34,.42,.061),light*light);
 st+=vec3(1.,.76,.26)*(.58*exp(-sq((s*side-.85)*9.))+.065*exp(-sq((s+.45)*6.)));
 st*=(.72+.46*stria)*(1.-.83*smoothstep(.7,1.,h));
 c=mix(c,st,cover(abs(x),r,aa)*(1.-smoothstep(.0,aa,q.y)));
 // Reflexed green bracts where the hollow scape meets the receptacle.
 if(q.y<-.05 && q.y>-.49 && abs(q.x)<.43){
   for(int j=0;j<9;j++){
     float b=float(j)+id;
     float f=hash(b+511.)*2.-1.;
     float u=sat((-q.y-.08)/(.21+.16*hash(b+612.)));
     float dx=q.x-f*(.092+.26*u*(1.6-.6*u))+.11*u*w;
     float r0=.032*(1.-u*u);
     vec3 bract=mix(vec3(.014,.024,.003),vec3(.27,.22,.037),(.28+.42*hash(b))*u+.27*sat(dx/.025));
     c=mix(c,bract,cover(abs(dx),r0,aa)*smoothstep(.06,.13,-q.y));
   }
 }
 float radial=length(q);
 bool nearHead=radial<1.45+aa*2.;
 if(!nearHead&&q.x< -2.)return;
 float peak=arrival(root.x);
 float strength=.98+.38*uOpen;
 // Outside the crown, consider only seeds that can reach detachment.
 float clock=fract(t-peak+.175);
 if(!nearHead && (clock>.907 || p.x>root.x+flex*1.5+1.5*R+4.3*clock || p.y>root.y+1.53*R+2.7*clock+.085))return;
 vec2 L=normalize(sun-center);
 for(int i=0;i<count;i++){
   if(i==count/2 && nearHead){
    float e=length(q*vec2(1.,1.1));
    c=mix(c,vec3(.126,.065,.018)*(.42+.65*noise(q*81.)+dot(q,L)*1.8),cover(e,.235,aa));
   }
   float k=float(i)+id;
   float weak=hash(k+301.);
   if(!nearHead && weak<1.66-strength)continue;
   float a=float(i)*2.399963+.24*hash(k)+id;
   float z=(float(i)+.5)*2./float(count)-1.;
   vec2 n=vec2(cos(a),sin(a))*sqrt(1.-z*z);
   // Invert the rising branch of the local cos^8 pressure pulse.
   float adhesion=1.98-weak-.29*n.x-.12*n.y;
   float age=0.,opacity=1.;
   bool fly=strength>adhesion;
   if(fly){
     float release=peak-acos(sqrt(sqrt(sqrt(adhesion/strength))))/3.14159265;
     float dt=fract(t-release);
     age=min(dt,.74);
     opacity=1.-smoothstep(.5,.73,dt);
     if(dt>.73){age=0.;opacity=smoothstep(.73,.965,dt);}
   }
   if(!nearHead&&age==0.)continue;
   float rnd=hash(k+601.);
   float len=.87+.17*rnd;
   vec2 hub=n*len+vec2(.045*w*(.6+n.y),0.);
   vec2 base=n*.195;
   float depth=z; float flight=0.;
   if(age>0.){
     float j=hash(k+909.);
     float f=1.-exp(-age*19.); flight=f;
     float rt=t-age;
     hub=n*len+vec2(.045*wind(root.x,rt)*(.6+n.y),0.)+(bend(root.x,rt,flex)-shift)/R;
     hub+=vec2((1.81+2.43*j)*age*(.53+.47*f),age*(-.35+2.68*rnd)-1.86*age*age+.082*f*sin(19.*age+a))/R;
     vec2 dir=normalize(vec2(.34+.77*sin(15.*age+k),1.));
     base=hub-mix(n*(len-.195)+vec2(.045*wind(root.x,rt)*(.6+n.y),0.),dir*(.62+.19*j),f);
     depth=mix(z,.15+.36*sin(a+11.*age),f);
   }
   vec2 v=q-hub;
   vec2 axis=hub-base;
   float width=aa+.012*sq(depth-.6)+flight*.018*sq(2.*rnd-1.);
   // Conservative box of the curved beak, achene and projected pappus.
   vec2 gap=abs(v+.5*axis)-abs(.5*axis);
   if(max(gap.x,gap.y)>.075+width && dot(v,v)>.128+width*width)continue;
   float lum=(.75+.6*rnd)*(.76+.55*dot(n,L)+.23*depth);
   vec3 white=mix(vec3(.54,.69,.76),vec3(1.,.81,.52),sat(.63+dot(n,L)*.62))*lum*(uLightMode==3?1.94:1.12);
   float l2=max(dot(axis,axis),.00001);
   float u=sat(dot(q-base,axis)/l2);
   
   float bow=u*(1.-u)*(.14*rnd-.072+flight*.07);
   vec2 off=q-base-axis*u-perp(axis)*bow;
   float dist=length(off);
   if(dist<.021+width){
   float across=dot(off,perp(axis))*inversesqrt(l2);
   float b=cover(dist,.0024,width);
   c=mix(c,white*(.17+.66*u+.17*flight),b*opacity*.82);
   float seed=cover(dist,.015*sqrt(max(0.,1.-sq((u-.117)*8.5))),width);
   c=mix(c,vec3(.098,.044,.012)*lum*(.68+.37*cos(590.*across+u*6.)+2.3*smoothstep(.003,.015,across))*(.68+.62*noise(vec2(u*76.,k))),seed*opacity);
   }
   if(dot(v,v)>.126+width*width)continue;
   vec2 D=axis*inversesqrt(l2);
   vec2 m=vec2(dot(v,perp(D)),dot(v,D));
   float foreshorten=sqrt(.023+depth*depth*.977);
   float spread=.205+.155*rnd;
   float lateral=abs(m.x);
   m.y=(m.y-spread*lateral*(1.53-2.7*lateral)-.008*sin(24.*m.x+a)*smoothstep(.0,.16,lateral))/foreshorten;
   float radius=length(m);
   float size=.213+.086*hash(k+777.);
   if(radius>size+width)continue;
   float angle=atan(m.y,m.x==0.?1e-8:m.x)*10.345+k+radius*(rnd-.5)*6.+.15*sin(radius*30.+a+m.x*21.);
   float slope=length(vec2(m.y,m.x/foreshorten))/max(radius,.00001);
   float cell=floor(angle);
   float hair=abs(fract(angle)-.22-.55*hash(cell+k*71.))*radius*.09666;
   float variation=hash(cell+k*61.);
   float tip=size*(.69+.31*variation);
   float fw=width*max(1.,slope);
   // Blend resolved hairs into footprint-averaged coverage.
   float density=mix(cover(hair,.00133,fw),sat(.00266/(.09666*(radius+fw*.95)+.0001)),smoothstep(.048,.135,fw/(radius+.001)));
   density*=.75+.5*variation;
   density*=(1.-smoothstep(tip-width,tip+width,radius));
   c=mix(c,white,opacity*sat(density*.74+.014*(1.-smoothstep(.09,size,radius))));
 }
}
void main(){
 t=fract(uTime/3.);
 float zoom=uCamMode==1?2.5:1.;
 px=1./(zoom*uResolution.y);
 vec2 p=(gl_FragCoord.xy-.5*uResolution)/uResolution.y/zoom;
 p+=uCamMode==1?vec2(.548,.601):vec2(.666667,.5);
 sun=uLightMode==2?vec2(-.03,.63):uLightMode==3?vec2(.62,.74):vec2(1.17,1.05);
 vec3 c=field(p);
 grass(c,p,0.);
 globe(c,p,vec2(.045,.345),.099,.054,-.061,173.,85,.008);
 globe(c,p,vec2(1.064,.284),.125,.09,.087,413.,109,.0047);
 globe(c,p,vec2(.352,.563),.244,.102,-.063,1.,171,0.);
 grass(c,p,1.);
 c+=vec3(1.,.58,.21)*.047*exp(-3.5*length(p-sun));
 c*=1.-.68*dot(p-vec2(.67,.53),p-vec2(.67,.53));
 c=max(c,vec3(.006));
 c=sqrt(clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.));
 c+=(hash(gl_FragCoord.x+2048.*gl_FragCoord.y)-.5)*.013;
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
