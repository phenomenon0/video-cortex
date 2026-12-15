#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float TAU=6.2831853;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float hash(vec2 p){
 uvec2 k=uvec2(ivec2(p))*uvec2(1664525u,2246822519u);
 uint n=k.x^k.y; n=(n^(n>>16))*2246822519u;
 return float(n^(n>>13))*2.3283064e-10;
}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float t,px,bank;
vec3 X,Y,Z,L,H,key,col;
vec2 p;
const vec3 ink=vec3(.009,.006,.004);
vec3 pond(vec2 q){
 vec2 drift=vec2(sin(t),cos(t));
 float a=noise(q*3.+.05*drift),b=noise(q*7.+a*.45+.08*drift);
 float light=sat(.41+q.y*.98-q.x*.72);
 float reed=noise(q*vec2(22.,2.)+q.y*2.+.2*drift);
 vec3 c=mix(vec3(.005,.024,.024),vec3(.29,.28,.081),light*light);
 c*=.21+2.95*a*b+reed*.38;
 c+=vec3(.13,.079,.018)*light*a;
 for(int i=0;i<3;i++){
  float j=float(i);
  vec2 v=q*(2.9+j*3.)+j*12.4+drift*.065;
  vec2 k=floor(v);float r=hash(k+17.);
  vec2 d=fract(v)-.5+.36*(vec2(hash(k),hash(k+9.))-.5);
  float size=.09+.19*hash(k-11.);
  float dist=length(d)/size;
  c+=mix(vec3(.17,.31,.29),vec3(1.,.73,.32),light)*sq(sat((r-.54)*2.15))*(1.-smoothstep(.56,1.12,dist))*(.12+light*light*.71)*smoothstep(.19,.69,a+.16*b);
 }
 float wake=length((q-vec2(-.095,-.41))*vec2(1.,3.5));
 q.y+=.004*sin(wake*63.-3.*t)*exp(-5.*wake);
 float pool=noise(q*vec2(6.,43.)+.21*drift+2.*a);
 c+=vec3(.053,.096,.099)*smoothstep(.37,.98,pool)*smoothstep(.13,.56,-q.y)*b;
 return c*(uLightMode==3?2.1:uLightMode==2?.61:1.);
}
void line(vec2 a,vec2 b,float w,float end,vec3 c){
 vec2 ab=b-a;float h=sat(dot(p-a,ab)/max(.00001,dot(ab,ab)));
 float d=length(p-a-h*ab);
 col=mix(col,c,sat(.5+(mix(w,end,h)-d)/px));
}
vec2 pos(float x,float y,float z){return (X*x+Y*y+Z*z).xy;}
vec3 shell(vec3 c,vec3 n,float gloss,float ao){
 float nd=dot(L,n),nh=max(0.,dot(n,H));
 vec3 env=vec3(.21,.29,.32)+vec3(.24,.31,.12)*max(-n.y,0.);
 return ao*(c*(env+key*(.09+.91*max(nd,0.)))+key*(gloss*(pow(nh,88.)+.15*pow(nh,16.))+.22*pow(1.-n.z,3.)*sat(nd+.48)));
}
void oval(vec2 center,vec2 radius,float rot,vec3 pigment,int part,float ao){
 vec2 a=vec2(cos(rot),sin(rot)),b=vec2(-a.y,a.x);
 vec2 q=vec2(dot(p-center,a),dot(p-center,b))/radius;
 float d=dot(q,q);if(d>1.6)return;
 if(part==1){q.x+=.16*q.y*q.y;q.y-=.094*q.x*q.x;d=dot(q,q);}
 float z=sqrt(max(0.,1.-d));
 vec3 n=normalize(vec3(a*q.x*radius.y/radius.x+b*q.y,z));
 float f=noise(q*12.)+.55*noise(q*42.)-.77;
 float gloss=.31;
 if(part==1){
  pigment=mix(vec3(.142,.244,.06),vec3(.004,.046,.041),smoothstep(-.75,.47,n.y+.06*f));
  pigment=mix(pigment,vec3(.009,.083,.163),sat(n.y));
  pigment*=1.-.93*exp(-5.*dot(q+.12,q+.12));
  vec2 cells=q*54./(.63+z*.37);
  cells.x+=.5*mod(floor(cells.y),2.);
  pigment*=.74+.32*hash(floor(cells))+.23*smoothstep(.21,.49,length(fract(cells)-.5));
  pigment*=.34+.66*smoothstep(.0,.5,z);
  gloss=.21;
 }else if(part==2){
  float s=q.x-.42*q.y+.11*q.y*q.y+.017*f;
  pigment*=.65+.45*z+.34*q.y+.12*sin(s*9.);
  pigment*=1.-.72*smoothstep(.57,.63,abs(s));
  float seam=s+.18+.11*q.y+.013*f;
  pigment*=1.-.53*exp(-sq(seam*36.));
  pigment+=vec3(.087,.087,.026)*exp(-sq((seam+.053)*21.));
  pigment*=.43+.57*smoothstep(-.54,.37,q.y);
  pigment*=.52+.48*smoothstep(-.79,-.25,q.x);
 }
 pigment*=1.+.18*f;
 vec3 c=shell(pigment,n,gloss,ao);
 if(part==2){
  float fuzz=hash(floor(q*112.));
  c+=key*.18*smoothstep(.66,1.,fuzz)*sat(1.-2.4*z)*sat(dot(n,L)+.5);
 }
 if(part==1){
  vec2 e=q-vec2(-.25,.42);
  c+=key*(.69*exp(-185.*dot(e,e))+.34*exp(-340.*sq(e.y-.21*e.x))*exp(-19.*sq(e.x-.17)));
  c+=vec3(.05,.075,.082)*smoothstep(.18,.48,q.y+.15*f)*z;
 }
 col=mix(col,c,sat(.5+(1.-sqrt(d))*min(radius.x,radius.y)/px));
}
void abdomen(){
 vec2 axis=normalize(X.xy),up=vec2(-axis.y,axis.x);
 float x=dot(p,axis)/length(X.xy);
 if(x<3.||x>64.)return;
 float bend=.00295+.001*sin(t+.3)+.00032*sin(2.*t-.08*x);
 float y=dot(p,up)+bend*sq(x-4.);
 if(x>60.){
  for(int j=-1;j<=1;j+=2){
   float s=float(j);
   line(61.*X.xy+up*(-bend*3249.+s*.56),64.*X.xy+up*(-bend*3600.+s*.23),.26,.07,ink);
  }
 }
 if(abs(y)>3.||x>62.)return;
 float u=(x-4.)/58.;
 float v=u*8.4+.65*(1.-exp(-8.*u))+.95*pow(u,8.);
 float k=fract(v),id=floor(v);
 float r=1.38+.94*exp(-sq((x-8.)*.25))+.27*sin(u*3.7)-.44*exp(-sq((x-16.)*.29))-.35*smoothstep(.89,1.,u);
 r*=.94+.06*smoothstep(0.,.13,k)-.08*smoothstep(.93,1.,k);
 float h=clamp(y/r,-1.,1.),z=sqrt(max(0.,1.-h*h));
 vec3 n=normalize(vec3(up*h,0.)+z*normalize(vec3(-X.xy*X.z,dot(X.xy,X.xy)))+X*(.28*exp(-sq(k*16.))-.23*exp(-sq((1.-k)*15.))));
 float f=noise(vec2(x,y)*6.)-.5;
 float stripe=.52-.44*exp(-sq((k-.82)*5.))-.31*exp(-sq((k-.14)*10.))+.1*sin(id*2.);
 stripe+=.051*sin(19.*k+1.71*id)+.02*f;
 float dark=max(smoothstep(stripe-.04,stripe+.04,h+.07*f),1.-smoothstep(.017,.046,min(k,1.-k)));
 dark=max(dark,smoothstep(.89,.98,u));
 vec3 c=mix(vec3(.022,.22,.435),vec3(.009,.013,.019),dark);
 c*=.84+.38*f+.13*sin(3.3*id);
 c*=.28+.72*smoothstep(-.84,-.23,h+.14*f);
 c*=1.-.65*exp(-sq((h+.51+.09*sin(k*3.))/.051));
 c*=.58+.42*smoothstep(.02,.22,k);
 c+=vec3(.055,.101,.124)*exp(-sq((h-.19-.063*f)*11.))*smoothstep(.03,.22,k);
 float shade=1.-.41*exp(-sq((x-9.-3.2*sin(t*7.+2.57-2.9*bank))*.43));
 c*=shade;
 col=mix(col,shell(c,n,.27,.36+.64*smoothstep(4.,10.,x)),sat(.5+(r-abs(y))/px));
}
void legs(float s){
 for(int i=0;i<3;i++){
  float j=float(i);
  vec2 a=pos(-3.+j*2.,s*1.8,-2.);
  vec2 b=pos(-7.+4.9*j,s*(3.6+j),-5.5-j-.52*sin(t+j+s));
  vec2 c=pos(-4.+6.4*j,s*2.4,-4.3-j);
  line(a,b,.32,.19,ink);
  line(a+vec2(.04,.18),b+vec2(.0,.12),.07,.033,vec3(.17,.108,.054));
  for(int k=1;k<6;k++){
   vec2 spine=mix(b,c,float(k)*.15);
   line(spine,spine+vec2(.26,-.41),.048,.009,ink);
  }line(b,c,.18,.11,ink);
  line(c,c+pos(2.,-s,.56),.12,.035,ink);
 }
}
void body(){
 abdomen();
 if(abs(p.x)>16.||abs(p.y)>13.)return;
 legs(-1.);legs(1.);
 oval(pos(2.,0.,0.),vec2(4.4,3.45),-.18,vec3(.09,.15,.031),2,.82);
 oval(pos(-1.,0.,0.),vec2(5.,4.05),.31,vec3(.101,.251,.043),2,1.);
 oval(pos(-5.,0.,0.),vec2(2.,2.6),0.,ink,0,.67);
 for(int i=0;i<2;i++){
  float j=float(i);
  oval(pos(-1.4+j*3.2,2.,2.65),vec2(1.43,.68),-.49,vec3(.052,.067,.016),0,.76);
 }
 oval(pos(-7.,-2.,.6),vec2(3.,3.03),-.5,ink,1,.82);
 oval(pos(-8.,0.,-.72),vec2(3.05,2.84),-.55,vec3(.38,.35,.064),0,.86);
 oval(pos(-9.,1.1,-1.91),vec2(1.86,.91),-.45,vec3(.112,.073,.012),0,.84);
 oval(pos(-9.5,0.,.13),vec2(1.53,.88),.34,ink,0,.94);
 line(pos(-9.,0.,.5),pos(-10.5,-.51,2.6),.11,.021,ink);
 line(pos(-9.,.47,.5),pos(-11.2,.5,2.1),.11,.024,ink);
 oval(pos(-7.,2.,.55),vec2(3.42,3.02),-.48,ink,1,1.);
}
float grid(float x){return abs(fract(x+.5)-.5);}
void wing(float side,float aft,float offset,inout vec3 result){
 float beat=7.*t+.69+.37*sin(2.*t)+.08*side+offset;
 float phase=beat+aft*(2.57-2.9*bank-.76*uOpen);
 float angle=.05+.49*sin(phase);
 float sweep=mix(-.19,.21,aft)+.085*cos(phase);
 vec3 radial=Y*(side*cos(angle))+Z*sin(angle);
 vec3 span=normalize(radial+sweep*X);
 vec3 chord=normalize(X-sweep*radial);
 vec3 normal=cross(chord,span)*side;
 float twist=.39*cos(phase)-.09;
 chord=chord*cos(twist)+normal*sin(twist);
 normal=cross(chord,span)*side;
 vec2 root=pos(-1.6+3.45*aft,2.15*side,3.12);
 vec2 q=p-root;
 float det=span.x*chord.y-span.y*chord.x;
 if(abs(det)<.002)return;
 float x=dot(q,vec2(chord.y,-chord.x))/det;
 float u=x/(49.-2.*aft);
 if(u<0.||u>1.)return;
 float y=dot(q,vec2(-span.y,span.x))/det;
 float w=(6.9+aft*(3.2-2.7*u))*(.14+.86*smoothstep(0.,.32-.19*aft,u))*sqrt(sat((1.-u)*5.));
 float v=(y+(.28+1.46*sin(u*3.14)-1.14*sq(u))*smoothstep(0.,.34,u)+.18*w)/max(w,.001);
 float aa=px/max(.02,abs(det));
 if(v<-.04||v>1.04)return;
 float edge=min(v,1.-v)*w;
 float branch=v*(5.+aft*1.2+u*4.)+sin(u*4.+v*3.)*.24;
 branch+=.135*sin(v*12.+x*.42)+.042*sin(x*1.67+v*23.);
 float rib=floor(branch);
 float bars=x*(.82+.146*sin(rib*4.76))+.27*sin(branch*2.7+x*.63)+.21*sin(x*1.74);
 float meshDist=min(grid(branch)*.89+.012,grid(bars)*1.05+.025);
 float fork=min(abs(v-.088),abs(v-.27-.29*u*u))*w;
 float lineWidth=min(edge-.024,min(meshDist,fork-.007));
 float m=sat(.5+(.047-lineWidth)/aa);
 float stigma=smoothstep(.78,.8,u)*(1.-smoothstep(.87,.88,u))*(1.-smoothstep(.09,.14,v));
 vec3 n=normal*sign(normal.z);
 float sun=pow(sat(dot(n,H)),24.);
 vec3 reflection=key*(.09+.91*sun)+vec3(.082,.134,.16)*sq(1.-n.z);
 vec3 spectral=.78+.17*cos(vec3(1.2,3.1,5.2)+4.*n.y+v*3.+.14*x);
 vec3 membrane=result*.91+reflection*spectral*(.26+.084*sin(branch*6.28)+.12*cos(x*.7));
 vec3 vein=mix(ink,vec3(.35,.21,.043),1.-smoothstep(.02,.07,v))+key*(.07+sun)*sq(sin(x*2.7+branch));
 vein+=key*(.025+.38*pow(sat(-n.y+.25),4.))*sat(1.-abs(v)*18.);
 result=mix(result,mix(mix(membrane,vein,m),ink,stigma),sat(.5+edge/aa));
}
// The chord excursion is under 9 mm. Allow another 2 mm for
// shutter movement, antialiasing and the small bend at the tip.
bool nearWing(float side,float aft){
 float phase=7.*t+.69+.37*sin(2.*t)+.08*side+aft*(2.57-2.9*bank-.76*uOpen);
 float angle=.05+.49*sin(phase);
 vec3 dir=Y*(side*cos(angle))+Z*sin(angle)+(mix(-.19,.21,aft)+.085*cos(phase))*X;
 vec2 d=normalize(dir).xy*(49.-2.*aft);
 vec2 q=p-pos(-1.6+3.45*aft,2.15*side,3.12);
 q-=d*sat(dot(q,d)/max(1.e-7,dot(d,d)));
 return dot(q,q)<121.;
}
void wings(float s){
 bool fore=nearWing(s,0.),hind=nearWing(s,1.);
 if(!fore&&!hind)return;
 vec3 acc=vec3(0);
 for(int i=-2;i<=2;i++){
  vec3 c=col;
  float dt=float(i)*.012*(1.-uOpen);
  if(hind)wing(s,1.,dt,c);
  if(fore)wing(s,0.,dt,c);
  acc+=c;
 }
 col=acc*.2;
}
void main(){
 t=TAU*fract(uTime/3.);
 float scale=uCamMode==1?35.:96.;
 px=scale/uResolution.y;
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)*px;
 vec2 drift=vec2(4.*sin(t)+1.8*sin(2.*t-.6),2.4*cos(2.*t)+1.3*sin(3.*t)+.16*sin(14.*t));
 p=uv+(uCamMode==1?vec2(-4.,0.):vec2(9.,1.25)-drift);
 bank=.17*sin(t-.83)+.074*sin(3.*t);
 float yaw=.65+.115*sin(t+2.),pitch=-.434+.054*cos(t);
 X=vec3(cos(yaw),-sin(yaw)*sin(pitch),-sin(yaw)*cos(pitch));
 Y=vec3(sin(yaw),cos(yaw)*sin(pitch),cos(yaw)*cos(pitch));
 Z=cross(Y,X);
 Y=Y*cos(bank)+Z*sin(bank); Z=cross(Y,X);
 float roll=-.205+.056*sin(t-.7);
 mat2 tilt=mat2(cos(roll),sin(roll),-sin(roll),cos(roll));
 X.xy=tilt*X.xy;Y.xy=tilt*Y.xy;Z.xy=tilt*Z.xy;
 L=normalize(uLightMode==2?vec3(1.,.31,.1):uLightMode==3?vec3(-.4,.55,-1.):vec3(-.62,.84,.41));
 H=normalize(L+vec3(0,0,1));key=vec3(1.26,1.05,.72);
 col=pond((uv+(uCamMode==1?drift:vec2(0)))/87.);
 wings(-1.);body();wings(1.);
 if(abs(p.x)<5.&&abs(p.y)<7.){
  for(int i=0;i<2;i++){
   vec2 a=pos(-1.6+3.45*float(i),2.15,3.12);
   line(a+vec2(-1.,.44),a+vec2(.64,-.54),.44,.28,ink);
   line(a+vec2(.34,.34),a+vec2(.91,-1.21),.21,.086,vec3(.16,.106,.03));
   oval(a+vec2(.21,.15),vec2(.62,.34),-.91,vec3(.19,.12,.031),0,.86);
  }
 }
 col*=1.25-.72*dot(uv/scale,uv/scale);
 col=clamp(col*(2.51*col+.03)/(col*(2.43*col+.59)+.14),0.,1.);
 col=pow(col,vec3(.4545))+.007+.019*(hash(gl_FragCoord.xy)-.5);
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}
