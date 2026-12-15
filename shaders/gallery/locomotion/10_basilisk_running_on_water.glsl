#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
const float TAU=6.2831853;
float px,t,f;
vec2 hip,sh,head;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float hash(vec2 p){
 vec3 h=fract(p.xyx*vec3(.1031,.103,.0973));
 h+=dot(h,h.yzx+33.33);return fract((h.x+h.y)*h.z);
}
float noise(vec2 p){
 vec2 i=floor(p),u=fract(p);u=u*u*(3.-2.*u);
 return mix(mix(hash(i),hash(i+vec2(1,0)),u.x),mix(hash(i+vec2(0,1)),hash(i+1.),u.x),u.y);
}
float fb(vec2 p){return .53*noise(p)+.28*noise(p*2.21)+.13*noise(p*4.67)+.06*noise(p*9.31);}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float join(float a,float b,float k){return min(a,b)-.25*k*sq(max(0.,1.-abs(a-b)/k));}
float oval(vec2 p,float a,float b){return (length(p/vec2(a,b))-1.)*min(a,b);}
float bone(vec2 p,vec2 a,vec2 b,float ra,float rb){
 vec2 v=b-a;float h=sat(dot(p-a,v)/dot(v,v));return length(p-a-h*v)-mix(ra,rb,h);
}
float cover(float d){return 1.-smoothstep(-px*.65,px*.65,d);}
vec3 film(vec3 c){c=max(c,.0008);return sqrt(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.));}
vec3 forest(vec2 p){
 vec2 q=vec2(p.x*.94+6.*t/TAU,p.y*1.58);
 float fade=smoothstep(0.,1.,t/TAU);
 vec2 back=q-vec2(6,0);
 float a=mix(fb(q+8.),fb(back+8.),fade);
 float b=mix(fb(q*2.8+1.),fb(back*2.8+1.),fade);
 float e=smoothstep(.29,.72,.6*a+.4*b);
 vec3 c=mix(vec3(.006,.025,.023),vec3(.19,.255,.073),e*e);
 c+=vec3(.19,.116,.052)*bell((p.x+1.6)*.78)*smoothstep(.05,2.3,p.y);
 for(int i=0;i<3;i++){
  float k=float(i);
  vec2 z=p*(1.44+k*.89)+vec2((14.+7.*k)*t/TAU,k*12.);
  vec2 g=floor(z);g.x=mod(g.x,14.+7.*k);float h=hash(g);
  float r=length(fract(z)-.28-.44*vec2(hash(g+7.),hash(g+2.)));
  c+=vec3(1.,.84,.48)*smoothstep(.66,.98,h)*(.035+.52*e)*(1.-smoothstep(.04,.274,r));
 }
 return c;
}
// Projected swept muscle volumes. First component is contour, second is local radius.
vec2 leg(vec2 p,float phase,float side){
 float a=fract(phase);
 vec2 H=hip+vec2(.054*side*cos(TAU*a),-.015*side);
 float recovery=smoothstep(.51,.91,a);
 vec2 A=vec2(hip.x+.34-1.87*min(a,.5)+.935*recovery,
 .038-.165*sin(7.854*min(a,.4))+.327*bell((a-.681)*6.48)*smoothstep(.38,.55,a)*(1.-smoothstep(.88,1.,a)));
 A.y-=side*.037;
 vec2 v=A-H;
 vec2 K=(H+A)*.5+normalize(vec2(-v.y,v.x))*sqrt(max(.006,.221-.25*dot(v,v)))*(.74+.22*sin(TAU*(a-.47)));
 vec2 M=mix(H,K,.39)+vec2(.016,.018);
 float thigh=join(bone(p,H,M,.129,.121),bone(p,M,K,.121,.056),.019);
 vec2 B=mix(K,A,.38)+vec2(-.018,0);
 float shin=join(bone(p,K,B,.056,.078),bone(p,B,A,.078,.029),.017);
 float d=join(thigh,shin,.032);
 float angle=-.086-1.43*smoothstep(.15,.406,a)+1.79*smoothstep(.47,.867,a)-.36*smoothstep(.88,1.,a);
 
 vec2 F=A+rot(angle)*vec2(.166,0);
 d=join(d,bone(p,A,F,.035,.025),.012);
 for(int i=-2;i<=2;i++){
  float j=float(i),len=.29-.055*abs(j-.55);
  mat2 R=rot(angle+j*(.15-.11*bell((a-.53)*6.)));
  vec2 J=F+R*vec2(len*.68,j*.006);
  vec2 E=J+R*vec2(.32*len,-.026);
  d=min(d,min(bone(p,F,J,.012,.0075),bone(p,J,E,.008,.002)));
 }
 return vec2(d,mix(.117,.035,smoothstep(.0,.37,length(p-K))*smoothstep(.21,.45,length(p-H))));
}
vec2 arm(vec2 p,float a,float s){
 vec2 E=sh+vec2(-.265+.077*cos(a),-.164+.082*sin(a));
 vec2 W=E+rot(-.59+.63*sin(a+.7))*vec2(.246,0);
 vec2 P=W+vec2(.067,-.046);
 float d=join(bone(p,sh,E,.072,.033),join(bone(p,E,mix(E,W,.33),.039,.047),bone(p,mix(E,W,.33),W,.047,.018),.006),.021);
 d=join(d,bone(p,W,P,.022,.016),.009);
 for(int i=-2;i<=2;i++){
  float j=float(i);vec2 J=P+rot(-.68+.28*j+.25*s)*vec2(.122-.016*abs(j),0);
  d=min(d,min(bone(p,P,J,.008,.005),bone(p,J,J+vec2(.013,-.032),.006,.001)));
 }
 return vec2(d,.055);
}
vec2 core(vec2 p){
 vec2 w=p-hip;
 float u=max(0.,-w.x);
 float line=w.y+.53*u/(1.+1.5*u)-.068*sin(5.*u-TAU*f)*smoothstep(0.,.7,u);
 float r=.149*exp(-1.04*u)+.018;
 float d=length(vec2(max(0.,w.x),line))-r;
 vec2 q=rot(-.68)*w;
 q.y+=.041*sin(5.*q.x);
 float belly=oval(q-vec2(.427,.009),.556,.211);
 d=join(d,belly,.091);
 d=join(d,bone(p,sh,head-vec2(.066,0),.14,.158),.075);
 vec2 h=p-head;
 float face=join(oval(h,.235,.167),bone(h,vec2(.056,.001),vec2(.367,-.035),.151,.05),.028);
 float crest=bone(h,vec2(-.083,.109),vec2(-.262,.25),.12,.036);
 face=join(face,crest,.041);
 face=join(face,oval(h-vec2(-.045,-.052),.148,.137),.026);
 face=join(face,oval(h-vec2(.079,.11),.092,.068),.016);
 face=join(face,bone(h,vec2(-.101,-.095),vec2(.104,-.121),.084,.027),.024);
 d=join(d,face,.047);
 float serr=fract(q.x*34.+.22*noise(q*24.));
 d-=.013*smoothstep(-.024,.0,d)*max(0.,1.-abs(serr-.48)*3.)*smoothstep(.13,.17,q.y)*(1.-smoothstep(.88,1.02,q.x))*smoothstep(-.26,.06,w.x);
 return vec2(d,mix(r,.201,smoothstep(-.15,.18,w.x)));
}
vec3 skin(vec2 p,vec2 field,int id,float side){
 float d=field.x,r=field.y;
 vec2 gr=vec2(dFdx(d),dFdy(d))/px;
 if(d>px)return vec3(0);
 vec2 h=p-head,w=p-hip;
 vec2 q=rot(-.68)*w;
 float face=id==0?smoothstep(-.34,-.135,h.x):0.;
 vec2 uv=id==0?mix(q,h,face):p-(p.y>hip.y+.26?sh:hip);
 float n=fb(uv*17.),fine=noise(uv*291.);
 float flute=sin(188.*(h.x+.98*h.y+.021*n));
 if(face>.2)n+=.081*flute*smoothstep(.12,.249,h.y);
 vec2 sc=(uv+.022*n)*vec2(72.,94.);
 sc.x+=.5*floor(sc.y);
 vec2 cell=fract(sc)-.5+.16*(hash(floor(sc)+5.)-.5);
 float rnd=hash(floor(sc)),ridge=1.-smoothstep(.31,.54,length(cell));
 float band=sin(24.*q.x+4.*n+q.y*6.);
 float dark=smoothstep(.36,.9,band)*smoothstep(.3,.68,n);
 vec3 c=mix(vec3(.009,.081,.048),vec3(.178,.367,.065),sat(1.8*n-.36));
 c*=1.-.78*dark;
 if(id==0){
  float stripe=smoothstep(.34,.68,sin(18.*w.x+2.*n))*smoothstep(.02,.48,-w.x);
  c*=1.-stripe*.71;
  float vent=mix(q.y,h.y+.04,face);
  c=mix(c,vec3(.61,.64,.264),smoothstep(.065,.152,-vent+.059*(n-.5))*smoothstep(-.36,.08,w.x));
  vec2 dots=q*vec2(6.5,9.);
  dots.y+=.43*sin(12.*q.x)+.32*n;
  float spot=length(fract(dots+.28*n)-.5);
  c=mix(c,vec3(.29,.76,.62),(1.-smoothstep(.065,.205,spot))*smoothstep(-.035,.096,q.y)*(1.-face)*smoothstep(.01,.29,w.x));
  float crease=h.y+.079-.049*h.x+.011*cos(h.x*11.);
  float mouth=smoothstep(-.123,-.064,h.x)*(1.-smoothstep(.356,.405,h.x));
  c=mix(c,vec3(.52,.596,.189)*(.54+.63*n),mouth*bell((crease+.017)*41.));
  c*=1.-.94*mouth*bell(crease*187.);
  c*=1.-.92*cover(oval(h-vec2(.319,.007),.013,.007));
  float fold=sin(138.*(h.x-.42*h.y+.022*n));
  c*=1.+.25*fold*bell((h.x+.244)*11.)*smoothstep(.0,.15,-h.y);
  c*=1.-.63*bell((h.y-.012+.19*h.x+.013*n)*45.)*smoothstep(-.332,-.175,h.x)*(1.-smoothstep(.04,.11,h.x));
  float ear=oval(h+vec2(.123,.034),.039,.046);
  c*=.28+.72*smoothstep(-.008,.003,ear);
 }
 if(id==0){
  float cheek=bell((h.x+.033)*10.)*bell((h.y+.02)*17.);
  c*=1.+.47*cheek;
  float arc=h.y-.084+.75*sq(h.x-.08);
  c+=vec3(.27,.213,.05)*bell(arc*94.)*bell((h.x-.088)*8.);
  c*=1.-.42*bell((h.y+.113-.15*h.x)*147.)*bell((h.x-.16)*7.)*(.4+.6*sin(122.*h.x));
  c*=1.-.43*bell((q.y+.029+.032*sin(8.*q.x)+.02*n)*55.)*bell((q.x-.4)*3.3);
 }
 float slope=clamp(1.+d/r,0.,1.);
 vec3 N=normalize(vec3(gr*slope+.105*cell+.07*(fine-.5),sqrt(max(.012,1.-slope*slope))));
 vec3 L=normalize(uLightMode==2?vec3(.96,.18,.06):uLightMode==3?vec3(-.56,.76,-.6):vec3(-.47,.86,.36));
 float sun=max(0.,dot(N,L));
 float spec=pow(max(.001,dot(N,normalize(L+vec3(0,0,1)))),27.);
 float rim=sq(1.-N.z)*max(0.,N.y-.42*N.x);
 c*=.58+.28*rnd+.24*ridge+.19*fine;
 c=c*(vec3(.185,.255,.28)+vec3(1.54,1.39,.77)*sun)+vec3(1,.93,.7)*(.24*spec*ridge+rim*(uLightMode==3?1.98:.69));
 if(id==0){
  vec2 e=h-vec2(.081,.041);float R=length(e);
  float lid=length(e*vec2(.91,1.14)+vec2(.0,-.002));
  c*=1.-.56*bell((lid-.063)*120.)+.76*bell((lid-.052)*156.)+.36*bell((lid-.076)*198.);
  c*=1.-.69*bell((R-.053)*120.);
  vec3 eye=vec3(.51,.225,.022)*(.58+.56*noise(normalize(e+.00001)*19.))*smoothstep(.016,.02,R)*(1.-smoothstep(.037,.046,R));
  eye+=vec3(.12,.19,.205)*smoothstep(.003,.032,e.y)+2.7*bell(length(e-vec2(-.012,.018))*178.);
  c=mix(c,eye,cover(lid-.043));
 }
 return c*(side<0.?.36:1.);
}
vec3 animal(vec2 p,vec3 c){
 vec2 body=core(p);
 for(int i=0;i<3;i++){
  float s=float(i-1),a=f+float(i==0)*.5;
  vec2 l=leg(p,a,s),b=arm(p,a*TAU,s);
  vec2 field=i==1?body:(l.x<b.x?l:b);
  vec3 col=skin(p,field,i==1?0:1,s);
  if(i==2){
   float blend=smoothstep(.034,.184,min(length(p-sh),length(p-hip)));
   c*=1.-.58*exp(-max(0.,field.x)*34.)*blend;
   col=mix(c,col,blend);
  }
  c=mix(c,col,cover(field.x));
 }
 return c;
}
void main(){
 t=fract(uTime/3.)*TAU;f=fract(5.*t/TAU+.114+.025*sin(t*2.));
 float a=TAU*f;
 hip=vec2(-.327+.041*sin(t),.58-.047*sin(2.*a+.46));
 sh=hip+vec2(.689,.595+.035*sin(a));
 head=sh+vec2(.397,.246-.021*sin(a));
 float zoom=uCamMode==1?2.5:1.;
 px=3./(zoom*uResolution.y);
 vec2 p=(gl_FragCoord.xy-.5*uResolution)*px+(uCamMode==1?mix(head-vec2(.21,.086),hip-vec2(0,.37),uOpen):vec2(0,.78-.2*uOpen));
 vec3 c=forest(p);
 float y=p.y;
 float track=t/TAU;
 vec2 water=p*vec2(3.7,34.)+vec2(35.*track,0);
 float wave=.5;
 if(y<.36){
  vec2 back=water-vec2(35.,0);
  wave=mix(fb(water+noise(water*.57)),fb(back+noise(back*.57)),smoothstep(.13,.87,track));
 }
 if(y<.28){
  vec3 lake=mix(vec3(.008,.029,.029),vec3(.13,.218,.198),smoothstep(.25,.83,wave));
  lake+=vec3(1.,.8,.44)*smoothstep(.677,.89,wave)*bell(p.x+1.);
  c=mix(c,lake,1.-smoothstep(.065,.255,y));
 }
 vec2 rp=p;
 if(y<-.01)rp=vec2(p.x+(wave-.5)*.64,-y+(wave-.5)*.38);
 c*=1.-.46*bell((p.x+.32)*1.8)*bell(p.y*9.);
 vec3 runner=animal(rp,c);
 c=mix(c,runner,mix(.235,1.,smoothstep(-.024,.014,y)));
 // Cull spray outside the maximum ballistic envelope.
 if(p.y<.81 && p.x<.59) for(int j=0;j<3;j++){
  float age=(fract(2.*f)+float(j))*.5;
  float x=p.x-.093+age*1.87;
  float seed=mod(floor(2.*(5.*t/TAU+.114+.025*sin(t*2.)))-float(j),10.);
  float depth=.037*(mod(seed,2.)*2.-1.);
  y=p.y-depth;
  if(abs(x)>.241+age*1.312 || y<-.24 || y>.06+age*(4.-5.8*age)+.17) {
    if(y>.23||abs(x)>.25+age*.7)continue;
  }
  float R=length(vec2(x,y*5.));
  float ring=R-.089-.59*age+.164*(wave-.5)+.034*(noise(p*vec2(25.,116.)+age*12.)-.5);
  float spray=fb(vec2(x*35.+seed,y*21.-age*7.));
  float life=smoothstep(.0,.036,age)*(1.-smoothstep(.36,.76,age));
  float wake=(1.-smoothstep(.45,1.47,age))*(.25+1.15*spray);
  float wall=abs(x+.21*y)-.066-.32*age-.41*y+.21*(spray-.5);
  float height=(.091+3.78*age)*exp(-4.9*age)*smoothstep(0.,.048,age);
  float sheet=life*(1.-smoothstep(.004,.101,abs(wall)))*smoothstep(-.05,.015,y)*
     (1.-smoothstep(.0,.04,y-height*(.13+spray)))*smoothstep(.22,.57,spray);
  c=mix(c,mix(vec3(.013,.061,.056),vec3(.46,.65,.68),smoothstep(.39,.75,spray)),sheet);
  c+=vec3(.95,1.,.85)*sheet*bell(wall*113.)*smoothstep(.32,.7,spray);
  float pit=length(vec2(x+.046*sin(6.28*age),4.1*y+.049*(wave-.5)));
  c+=vec3(.33,.54,.51)*life*(.24+spray)*bell((pit-.134+.062*(spray-.5))*84.)*smoothstep(.22,.6,wave);
  c*=1.-.84*(1.-smoothstep(.06,.132,pit))*smoothstep(0.,.05,age)*(1.-smoothstep(.29,.5,age));

  c*=1.-.59*wake*smoothstep(.0,.029,age)*exp(-age*2.)*(1.-smoothstep(-.05,.01,ring));
  c+=vec3(.46,.61,.63)*bell(ring*84.)*exp(-age)*wave*wake*smoothstep(.0,.046,age);
  if(age>.74 || y<-.078 || y>age*(4.-5.8*age)+.04 || x<-.19-age*1.25 || x>.14+age*.8)continue;
  for(int i=0;i<64;i++){
   float k=float(i);vec2 z=vec2(hash(vec2(k,5.+seed)),hash(vec2(k,9.+seed)));
   vec2 pos=vec2((z.x-.61)*(.27+age*2.04),age*(.64+3.35*z.y-5.8*age));
   if(any(greaterThan(abs(vec2(x,y)-pos),vec2(.024,.031))))continue;
   float radius=.0018+.014*sq(hash(vec2(k,11)));
   vec2 v=vec2(x,y)-pos;
   v.x+=.24*v.y*(.61-z.x);
   v.y*=.55+.32*z.x;
   float d=length(v)-radius;
   vec3 drop=vec3(.029,.063,.065)+vec3(.32,.4,.38)*bell((length(v)/radius-.84)*6.)+vec3(1.6,1.54,1.22)*bell(length(v+.38*radius*vec2(1,-1))/(.39*radius));
   c=mix(c,drop,cover(d)*smoothstep(-.043,.02,pos.y)*smoothstep(0.,.033,age));
  }
 }
 vec2 screen=gl_FragCoord.xy/uResolution-.5;
 c*=1.2-.96*dot(screen,screen);
 c=film(c)+.024*(hash(gl_FragCoord.xy)-.5);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1);
}
