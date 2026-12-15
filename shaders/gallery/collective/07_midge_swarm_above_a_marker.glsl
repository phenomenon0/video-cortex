#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
float t,px;
vec3 sun;
float sq(float x){return x*x;}
float d2(vec2 p){return dot(p,p);}
float sat(float x){return clamp(x,0.,1.);}
vec3 rand3(float x){
 uvec3 a=uint(int(x))*uvec3(1597334677u,3812015801u,2798796415u)+uvec3(21347,563,781);
 a=(a^(a>>16))*2246822519u;
 return vec3(a^(a>>13))/4294967296.;
}
vec3 rand3(int i){return rand3(float(i));}
float h(vec2 p){return rand3(p.x+1997.*p.y).x;}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
 return mix(mix(h(i),h(i+vec2(1,0)),f.x),mix(h(i+vec2(0,1)),h(i+1.),f.x),f.y);
}
float line(vec2 p,vec2 b){return length(p-b*sat(dot(p,b)/max(.00001,dot(b,b))));}
float ink(float d,float w){return sat(.5-d/w);}
vec3 meadow(vec2 p){
 vec2 q=p+vec2(3.*sin(t),0);
 float n=noise(q*.003+31.)+.45*noise(q*.007)+.17*noise(q*.015);
 vec2 a=q-vec2(473,408);
 n+=.08*noise(q*.033);
 float shaft=exp(-sq((a.x-.74*a.y)/245.));
 vec3 c=vec3(.009,.026,.033)*(.31+1.23*n)+vec3(.024,.043,.024)*shaft*n;
 float light=exp(-d2(a)/124000.);
 c+=sun*light*(.11+.85*n);
 for(int i=0;i<48;i++){
  vec3 r=rand3(i+747);
  vec2 b=vec2(1350.,980.)*(r.xy-.5);
  float rad=17.+86.*r.z;
  float f=length(p-b)/rad;
  float l=exp(-d2(b-vec2(390,380))/180000.);
  c+=(.7+.3*f)*smoothstep(.0,1.,sat((1.3-f)*2.))* (.03+.97*sq(r.x))* (.05+l)*sun*.48;
 }
 for(int i=0;i<24;i++){
  vec3 r=rand3(417+i);
  float y=p.y+480.;
  float x=p.x-(r.x-.5)*1550.-y*(r.y-.5)*1.6+.00045*y*y+5.*sin(t+7.*r.y);
  float b=exp(-sq(x/(18.+r.z*61.))-sq(y/(155.+340.*r.z)));
  c=mix(c,vec3(.008,.019,.016)+r.y*light*sun*.17,b*.84);
 }
 return c;
}
vec3 spike(vec3 c,vec2 p){
 vec2 a=normalize(vec2(.83,.56+.025*sin(t)));
 vec2 v=p-vec2(-37.+4.*cos(t),-105.+7.*sin(t));
 vec2 q=vec2(dot(v,a),dot(v,vec2(-a.y,a.x)));
 q.y+=.00078*q.x*q.x;
 if(abs(q.y)>82.||q.x>114.)return c;
 float y=q.y;
 float stem=ink(abs(y)-5.+.006*q.x,px)*ink(q.x,px);
 c=mix(c,vec3(.028,.032,.008)*(1.+.3*sin(y*3.))+sun*.32*exp(-sq((y-4.)/2.)),stem);
 if(q.x< -290.)return c;
 for(int j=0;j<144;j++){
  vec3 r=rand3(54+j);
  float x=-256.+1.78*float((j*59)%144)+3.*r.x;
  vec2 z=q-vec2(x,0);
  if(z.x< -9.||z.x>108.)continue;
  float s=(.6+.4*sin(3.14*(-x/260.)))*(.75+.5*r.x);
  vec2 b=vec2(24.+15.*r.y,32.*(2.*r.z-1.))*s;
  if(abs(z.y-.69*b.y)>abs(b.y)*1.03+15.)continue;
  float l=sat(dot(z,b)/max(.00001,dot(b,b)));
  float d=line(z,b);
  float rad=1.+4.4*sin(3.14*l);
  float rib=d/rad;
  float grain=noise(z*vec2(.51,.82));
  float sheen=exp(-sq((rib-.78)*6.));
  vec3 husk=mix(vec3(.055,.023,.006),vec3(.44,.21,.045),r.y)*(.5+sat(b.y*.1));
  c=mix(c,husk*(.18+.61*grain+.48*sheen+.54*l)*(.39+.61*l),ink(d-rad,px));
  for(int k=0;k<8;k++){
   vec3 e=rand3(1017+j*8+k);
   vec2 end=b+vec2(14.+34.*e.x,(e.y-.5)*19.+b.y*.54);
   vec2 u=z-b*.64,dir=end-b*.64;
   float along=sat(dot(u,dir)/dot(dir,dir));
   u.y-=along*(1.-along)*(e.z-.5)*14.;
   float f=line(u,dir);
   c=mix(c,sun*(.07+sq(e.z)*1.75)*(.29+.91*sat(b.y*.1)),exp(-sq(f/(.27+.51*px)))*sat((.69-.47*along)/(.37+px))*1.38);
  }
 }
 return c;
}
vec3 swarm(vec3 c,vec2 p){
 // Bound each batch by its home range, orbit and projected footprint.
 vec2 center=vec2(4.+4.*cos(t),119.+7.*sin(t));
 float spread=1.+.39*uOpen;
 for(int group=0;group<30;group++){
  vec2 anchor=(rand3(group+12).xy+rand3(group+1215).xy-1.)*vec2(367.,241.);
  vec2 local=p-center-anchor*spread;
  if(any(greaterThan(abs(local),vec2(102.,79.)*spread+vec2(117.,92.))))continue;
  for(int j=0;j<5;j++){
  int i=group*7+j;
  vec3 r=rand3(i+712),s=rand3(i+2215);
  vec2 offset=(r.xy-.5)*vec2(204.,158.);
  vec2 home=anchor+offset;
  float phase=6.283185*s.z;
  float w=t*(2.+floor(3.*r.z))+phase;
  vec2 u=vec2(sin(w),cos(w+t+6.*r.y));
  vec2 pos=offset*spread+u*vec2(47.,36.)+vec2(34.*sin(t+home.y*.013),16.*cos(t+home.x*.02))+10.*sin(vec2(9.,11.)*t+35.*r.xy);
  vec2 z=local-pos;
  if(d2(z)>676.)continue;
  float depth=r.z-.5+.14*cos(w);
  float scale=1.85+depth*1.2;
  z/=scale;
  float blur=.65*px/scale+8.*sq(depth);
  float flash=sq(sat(.5+.5*sin(t*(5.+floor(6.*r.y))+phase)));
  float turn=cos(w)+.42*cos(9.*t+35.*r.x);
  float side=tanh(4.*turn);
  float bank=.34*sin(w+t+6.*r.y);
  z=mat2(cos(bank),-sin(bank),sin(bank),cos(bank))*z;
  vec2 tail=vec2(-5.6*side,-2.4);
  float body=min(length(z)-.85,line(z,tail)-.44);
  body=min(body,length(z-vec2(1.08*side,.24))-.56);
  vec2 vane=vec2(-3.9*side+1.4,1.6+3.*flash);
  float wing=line(z,vane);
  float membrane=sin(2.85*sat(dot(z,vane)/dot(vane,vane)));
  float wing2=line(z,vec2(-3.2*side-1.35,3.4-flash));
  float g=max(exp(-sq(wing2)/(.31+sq(blur)*.53))*.72,
              exp(-sq(wing)/(.12+.61*membrane+sq(blur)*.53)));
  g+=.31*exp(-sq(wing-.61*membrane)/(.043+sq(blur)*.44))*membrane;
  float energy=.068+.53*flash;
  c+=sun*(energy*g/(1.+.65*blur*blur)+(.009+flash*.037)*exp(-d2(z)/27.));
  float legs=10.;
  for(int j=0;j<3;j++){
   vec2 knee=vec2((float(j)-1.)*2.4*side+.45,-.9-.4*r.x);
   legs=min(legs,min(line(z,knee),line(z-knee,vec2(-1.3*side,-2.3+.5*float(j)))));
  }
  float coverage=max(ink(body,blur+.53),.39*ink(legs-.12,blur+.24));
  c=mix(c,vec3(.007,.003,.002),coverage/(1.+.18*blur*blur));
  c+=sun*.41*exp(-sq((body-.13)/(.28+.4*blur)))*sat(z.y+.6)/(1.+blur);
  }
 }
 return c;
}
// Project the long axis and lateral appendages through a shared yaw.
float stroke(float d,float r,float aa){
 return ink(d-r,aa+min(aa,r))*min(1.,2.*r/aa);
}
vec3 fly(vec3 c,vec2 z,float yaw,float pitch,float beat,float sway,float aa){
 float sn=sin(pitch),cs=cos(pitch);
 z=mat2(cs,-sn,sn,cs)*z;
 vec2 key=mat2(cs,-sn,sn,cs)*vec2(.64,.768);
 float crossView=sqrt(max(.001,1.-yaw*yaw));
 float foot=0.,bristle=0.;
 for(int k=0;k<2;k++){
  float side=float(k)*2.-1.;
  float span=side*crossView;
  // Plumose flagella.
  vec2 root=vec2(6.8*yaw+span,.4);
  vec2 flag=vec2(10.*yaw+span*4.2,6.+1.6*side+sway);
  vec2 v=z-root;
  float along=sat(dot(v,flag)/dot(flag,flag));
  float radius=2.6*sin(3.14*along);
  float hair=line(v,flag);
  float barbs=sq(sin(along*37.-hair*.65));
  bristle=max(bristle,stroke(hair,.26,aa)+(.26+.34*barbs)*ink(hair-radius,aa+1.));
  // Six independent femur / tibia / tarsus chains.
  for(int m=0;m<3;m++){
   float n=float(m)-1.;
   vec2 hip=vec2(2.*yaw*n+span,-2.);
   vec2 knee=hip+vec2((10.*n-2.)*yaw+span*6.,-6.+3.*n*n+side*1.6+sway);
   vec2 ankle=knee+vec2((14.*n-4.)*yaw+span*4.,-13.+11.*n+6.*n*n+side*3.);
   vec2 toe=ankle+vec2((10.*n-5.)*yaw+span*4.,-9.+5.*n+3.*n*n+side*2.+sway*3.);
   foot=max(foot,max(stroke(line(z-hip,knee-hip),.44,aa),
        max(stroke(line(z-knee,ankle-knee),.32,aa),stroke(line(z-ankle,toe-ankle),.19,aa))));
  }
  // Transparent membrane, strengthened leading edge and branching veins.
  vec2 axis=vec2(-22.*yaw+span*18.,17.+10.*beat+side*(4.+sway*2.));
  vec2 u=z-vec2(-yaw,3.);
  float x=sat(dot(u,axis)/max(.01,dot(axis,axis)));
  float y=(u.y*axis.x-u.x*axis.y)*inversesqrt(max(.01,dot(axis,axis)));
  float width=(3.4+1.3*side*beat)*sqrt(max(0.,x*(1.-x)))*2.*(.46+x);
  float dist=length(u-axis*x)-width;
  float sheet=ink(dist,aa+1.7);
  float vein=min(abs(y-.57*width),min(abs(y+.41*width),abs(y+width*(x-.26)*2.)));
  float gloss=.26+.53*sq(.5+.5*sin(beat*4.+sway+side+2.*yaw));
  c=mix(c,c*.63+sun*(.042+.11*x*x)*gloss+vec3(.012,.024,.03),sheet);
  c+=sun*gloss*(.78*stroke(abs(dist),.35,aa+1.)+.32*sheet*stroke(vein,.17,aa)
              +.075*exp(-sq(dist/3.))*(.4+x));
 }
 c=mix(c,vec3(.005,.003,.002)+.009*sun,sat(max(bristle,foot)));
 c+=sun*(.087*foot+.123*bristle)*sat(.95-c.r*2.);
 // Flexible banded abdomen.
 vec2 tail=vec2(-32.*yaw,-12.-5.*sway);
 float l=sat(dot(z,tail)/dot(tail,tail));
 vec2 curved=z-vec2(0.,(8.+5.*sway)*l*(1.-l));
 float rib=fract(l*8.4);
 float r=2.28-.9*l-.23*exp(-sq((rib-.13)*8.));
 float d=line(curved,tail)-r;
 float thorax=length(z*vec2(.91,1.))-4.28;
 vec2 head=z-vec2(5.5*yaw,.18);
 float eye=length(head)-2.64;
 float hull=min(thorax,min(d,eye));
 vec2 normal=eye<hull+.01?head:thorax<hull+.01?z:curved-tail*l;
 float facing=sat(dot(normal,key)/max(.01,length(normal)));
 float shell=exp(-sq((hull+.48)/(.67+.31*aa)))*facing;
 vec3 tissue=d<thorax&&d<eye?vec3(.082,.039,.012)*(.42+.64*rib):vec3(.019,.008,.004);
 tissue*=(.49+.81*facing)*(.71+.48*noise(z*1.2));
 tissue+=sun*(.46*shell+.26*exp(-d2(head-1.36*key)/.46));
 c=mix(c,tissue,ink(hull,aa));
 return c+sun*.082*exp(-sq(hull/(1.+aa)))*facing;
}
vec3 nearField(vec3 c,vec2 p){
 for(int i=0;i<9;i++){
  vec3 r=rand3(517+i);
  vec2 home=i==0?vec2(-321,114):i==1?vec2(278,48):i==2?vec2(42,282):
            i==3?vec2(-139,248):i==4?vec2(192,174):i==5?vec2(-265,208):
            i==6?vec2(22,72):i==7?vec2(343,284):vec2(-52,148);
  float ph=6.283185*r.x+(i==5?-.52:0.);
  float w=t*(1.+floor(2.99*r.y))+ph+.56*sin(2.*t+ph);
  float a=w+t+4.*r.z;
  vec2 z=p-home*(1.+.27*uOpen)-vec2(71.*sin(w)+18.*cos(3.*t+ph),46.*cos(a))
       -vec2(12.,8.)*sin(vec2(5.,7.)*t+r.xy*20.)-vec2(4.*cos(t),7.*sin(t));
  float scale=(i==5?2.03:i==1?1.46:.53+.55*r.z)*(1.+.12*sin(a));
  if(d2(z)>sq(scale*75.))continue;
  float yaw=.98*tanh(2.85*cos(w)-.47*sin(3.*t+ph)+.52*cos(5.*t+r.x*20.));
  float tilt=yaw*(.12-.33*sin(a)-.12*cos(7.*t+r.y*20.));
  float focal=i==5?.18:i==1?.34:.32+1.2*sq(cos(w));
  c=fly(c,z/scale,yaw,tilt,sin((16.+floor(12.*r.y))*t+ph+2.41),sin(a-.52),px/scale+focal);
 }
 return c;
}
void main(){
 t=6.2831853*fract(uTime/3.);
 px=900./uResolution.y;
 vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
 if(uCamMode==1){p=p/2.5+vec2(-99.,73.);px/=2.5;}
 sun=uLightMode==2?vec3(.94,.32,.09):uLightMode==3?vec3(1.6,1.48,1.14):vec3(1.,.61,.22);
 if(uLightMode==1)sun=vec3(.31);
 vec3 c=nearField(swarm(spike(meadow(p),p),p),p);
 c*=1.-.37*dot(p/760.,p/760.);
 c=sqrt(clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.));
 c+=.021*(h(gl_FragCoord.xy)-.5);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
