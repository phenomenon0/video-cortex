#version 300 es
// 933 | Araneus diadematus, dew line
// Projected articulated surfaces. One stride advances one period of the silk.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float TAU=6.283185307;
float sat(float x){return clamp(x,0.,1.);}
float sq(float a){return a*a;}
float hash(vec2 v){
 vec3 p=fract(v.xyx*vec3(.1031,.103,.0973));
 p+=dot(p,p.yzx+33.33);return fract((p.x+p.y)*p.z);
}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fb(vec2 p){return .47*noise(p)+.30*noise(2.13*p+7.)+.15*noise(4.81*p)+.08*noise(10.4*p);}
vec2 P,B;
float px,t;
vec3 L,C,key;
vec3 forest(vec2 p){
 vec2 q=p+vec2(.014,.007)*sin(TAU*t);
 float haze=fb(q*2.3+3.);
 vec3 c=mix(vec3(.005,.018,.021),vec3(.073,.18,.129),smoothstep(.27,.77,haze+.14*p.y));
 float sun=exp(-1.55*dot(p-vec2(-.94,.88),p-vec2(-.94,.88)));
 c+=vec3(.66,.33,.089)*sun*(.15+haze);
 for(int i=0;i<3;i++){
  vec2 v=q*(1.8+float(i)*1.31)+float(i)*3.3;
  vec2 id=floor(v);float k=hash(id+5.);
  float r=length(fract(v)-.31-.38*vec2(hash(id),hash(id-3.)));
  c+=(vec3(.14,.24,.17)+sun*vec3(1.3,.74,.26))*sq(k*k*k)*.61*(.65+.35*smoothstep(.11,.23,r))*(1.-smoothstep(.116,.30,r));
 }
 return c*.67;
}
vec3 lit(vec3 base,vec3 n,float gloss,float ao){
 float diffuse=sat(dot(n,L)*.79+.21);
 float h=sat(dot(n,normalize(L+vec3(0,0,1))));
 float rim=sq(1.-n.z)*sat(dot(n.xy,L.xy)+.24);
 return ao*(base*(vec3(.095,.128,.17)+key*diffuse)+key*(gloss*pow(h,32.)+.23*rim));
}
void bone(vec2 a,vec2 b,float r,float endR,float id,float fog){
 vec2 v=b-a,d=P-a;
 float u=sat(dot(d,v)/dot(v,v));
 vec2 w=d-u*v;
 if(dot(w,w)>sq(r*1.12+.027))return;
 float rad=mix(r,endR,u)*(1.+.11*exp(-sq((u-.91)*15.))-.073*sin(u*3.14));
 float dist=length(w);
 if(dist>rad+.026)return;
 vec2 axis=normalize(v),uv=vec2(dot(d,axis),dot(d,vec2(-axis.y,axis.x)));
 float s=uv.y<0.?-1.:1.;
 float h=(uv.x-(.39+.24*sin(id*3.))*abs(uv.y))*116.;
 float k=hash(vec2(floor(h),id+s*.41));
 float spine=(1.-smoothstep(0.,px*140.+.07,abs(fract(h)-.5)))*sat((rad+.021*k*k*k-dist)*560.)*step(.001,u)*step(u,.999);
 C=mix(C,mix(vec3(.017,.007,.004),key*.48,sat(dot(L.xy,w)*48.)),spine*.68);
 float aa=px*.64+fog;
 if(dist>rad+aa)return;
 float m=noise(uv*330.+id);
 float fibre=noise(uv*vec2(68.,620.)+id);
 float band=smoothstep(-.18,.78,sin(u*(12.+2.*cos(id))+id+.81*m+.35*fibre)+.43*sin(u*29.+id+uv.y*39.)) *smoothstep(.05,.22,u)*(1.-smoothstep(.78,.99,u));
 vec3 n=vec3(w/rad,sqrt(max(0.,1.-sq(dist/rad))));
 vec3 base=mix(vec3(.067,.019,.009),vec3(.46,.189,.05),band)*(.44+.49*m+.59*fibre);
 vec3 col=lit(base,n,.088,.54+.46*smoothstep(.1,.31,length(P-B)));
 float seam=smoothstep(.83,.99,u);
 col*=1.-.54*seam;
 col+=key*(band*.024+.096*pow(fibre,4.)+.12*exp(-sq((u-.86)*28.))*sat(dot(L,n)));
 col+=vec3(.07,.098,.12)*sq(sat(dot(n,vec3(.62,-.75,.12))))*(.3+.7*fibre);
 C=mix(C,col,1.-smoothstep(rad-aa,rad+aa,dist));
}
void leg(int i,float side,bool web){
 bool front=i==0;
 float j=float(i),id=j+side*6.;
 float offset=(front?.08:i==1?.57:i==2?.17:.68)+(side>0.?.49:0.);
 float f=fract(t+offset);
 float x=front?.941:i==1?.447:i==2?-.19:-.79;
 float y=side*(front?.397:i==1?.753:i==2?.72:.566);
 y+=.044*sin(id*4.);
 float slope=side*(front?.29:i==1?.062:i==2?-.14:-.336);
 float reach=smoothstep(.0,.316,f);
 float lift=sin(3.141593*reach)*(.113+(front?.064+.07*uOpen:0.));
 float tap=front?(.057+.053*uOpen)*exp(-sq((f-.398)*27.)):0.;
 float foot=x+.39*(reach-f-.31);
 // A light test, release and firmer second grip on the front pair.
 float load=smoothstep(.27,.32,f)*(1.-smoothstep(.87,1.,f));
 if(front)load*=mix(.36,1.,smoothstep(.405,.49,f))*(1.-.99*exp(-sq((f-.398)*27.)));
 float sag=(.044+.014*sin(id*8.))*load;
 float fog=side>0.?.0021:.00034; if(web){
 float dy=P.x-foot;
 float freeY=y+slope*(P.x-x)+.044*sq(P.x-x);
 // A moving family of cross-threads. Each new footfall catches a
 // different junction. Skew around the loaded curve keeps the knot pinned.
 if(front){
  float h=P.y-freeY+sag*exp(-abs(dy)*5.);
  float v=P.x-x+.39*(t+offset-.69)-side*h*.43;
  float crossD=abs(fract(v/.39+.5)-.5)*.39;
  float blur=px*.66+.0016+.011*abs(h);
  float mask=smoothstep(-.32,.0,side*h)*(1.-smoothstep(.26,.94,side*h));
  C+=vec3(.74,.87,.71)*mask*(.00068/blur)*exp(-sq(crossD/blur))*(.51+.49*cos(21.*h+side*3.+TAU*t));
 }
 if(P.y>freeY+.04 || P.y<freeY-.102)return;
 float yy=freeY-sag*exp(-abs(dy)*5.);
 float e=P.y-yy;
 float aa=px*.68+fog+.006*smoothstep(.19,1.12,abs(dy));
 if(abs(e)<.04){
  float u=(P.x+t*.39)/.39;
  float shine=.14+.83*sq(.5+.5*sin(TAU*u+id+sin(3.*TAU*u)));
  vec3 silk=mix(vec3(.41,.76,.94),key*1.6,shine);
  C+=silk*shine*.00135/aa*exp(-sq(e/aa))*smoothstep(.0,.05,abs(dy)+.017);
  float z=u*7.+id,k=hash(vec2(mod(floor(z),7.),id));
  float r=.001+.010*k*k*k;
  vec2 dp=vec2((fract(z)-.5)*.39/7.,e+.4*r);
  float m=length(dp);
  C=mix(C,C*.36+vec3(.24,.39,.34)*smoothstep(.0,r,-dp.y)+key*2.*exp(-dot(dp-r*L.xy*.64,dp-r*L.xy*.64)/(.084*r*r+px*px)),(1.-smoothstep(r-aa,r+aa,m))*sat(r/aa));
 }
 return;}
 vec2 toe=vec2(foot,y+slope*(foot-x)+.044*sq(foot-x)-sag+lift+tap);
 vec2 root=B+vec2(.186-.051*j,side*.055);
 vec2 hip=root+vec2(.044-.024*j,side*.068);
 vec2 ankle=toe+vec2(front?-.053:i==3?.052:-.007,-side*.063+.024);
 vec2 delta=ankle-hip;
 float len=length(delta);
 vec2 dir=delta/len;
 float span=front?.47:i==1?.366:i==2?.317:.43;
 float bend=sqrt(max(.003,span*span-.25*len*len));
 vec2 knee=hip+delta*.474+vec2(-dir.y,dir.x)*bend*side*(front?-.13:i==1?.23:i==2?.22:.18)+vec2(0,.088+.031*sin(TAU*f));
 vec2 pat=knee+normalize(ankle-knee)*.075+vec2(0,.019);
 vec2 shin=mix(pat,ankle,.53)+vec2(.012*side,.028);
 // Conservative bounds include all segments, their joint swell and setae.
 vec2 lo=min(min(root,hip),min(knee,min(shin,min(pat,min(ankle,toe)))));
 vec2 hi=max(max(root,hip),max(knee,max(shin,max(pat,max(ankle,toe)))));
 if(any(greaterThan(abs(2.*P-lo-hi),hi-lo+.142)))return;
 C*=1.-.46*exp(-dot(P-toe,P-toe)*2050.)*load;
 bone(root,hip,.039,.033,id,fog);
 bone(hip,knee,.031,.024,id+1.,fog);
 bone(knee,pat,.025,.023,id+2.,fog);
 bone(pat,shin,.021,.015,id+3.,fog);
 bone(shin,ankle,.015,.008,id+4.,fog);
 bone(ankle,toe,.009,.003,id+5.,fog);
}
void body(bool belly){
 vec2 q=(P-B-(belly?vec2(-.195,.053):vec2(.115,0)))/(belly?vec2(.277,.232):vec2(.164,.134));
 if(abs(q.x)>1.1)return;
 q.y*=belly?1.-.253*q.x:1.+.32*q.x-.14*smoothstep(.5,.97,q.x);
 float d=length(q);
 if(d>1.08)return;
 // Sweep fine guard hairs back from the abdominal shoulders.
 float angle=atan(q.y,abs(q.x)<.00001?.00001:q.x);
 float fil=angle*(635./TAU)+d*32.;
 float seed=hash(vec2(floor(fil),3.));
 float fuzz=sat((1.004+.066*seed*seed-d)*84.)*(1.-smoothstep(.02,.43,abs(fract(fil)-.5)));
 C=mix(C,mix(vec3(.022,.011,.007),key*.78,sat(dot(q,L.xy))),fuzz*.55);
 float grain=noise(q*78.);
 float f=fb(q*9.+.43);
 float z=sqrt(max(.0,1.-d*d));
 vec3 n=normalize(vec3(q,z)+.125*(vec3(f,grain,noise(q*44.))-.5));
 vec2 v=q+vec2(f-.5,fb(q*14.)-.5)*.205;
 float a=abs(v.y);
 vec3 base;
 if(belly){
  float edge=a-.50-.117*sin(v.x*15.+a*4.)-.2*v.x;
  float pattern=.57*smoothstep(.0,.09,edge)+.67*smoothstep(.31,.66,f)+.19*cos(24.*v.x-10.*a);
  pattern-=.39*exp(-sq(edge*17.));
  float pit=length(vec2(abs(v.x-.06)-.21,a-.315));
  n.xy+=.21*exp(-sq((pit-.055)*32.))*vec2(sign(v.x-.06),sign(v.y));
  n=normalize(n);
  pattern*=.32+.68*smoothstep(.0,.078,pit);
  base=mix(vec3(.066,.016,.008),vec3(.57,.184,.049),sat(pattern));
  float spots=min(length(vec2((v.x-.355)*.51,a)),length(vec2(v.x-.39,a-.27)));
  spots=min(spots,length(vec2(v.x+.135,a-.04))*1.21);
  spots=min(spots,length(vec2(v.x+.46,a-.21))*1.6);
  base=mix(base,vec3(1.38,1.25,.98),1.-smoothstep(.055,.11,spots+.051*(grain-.5)));
 }else{
  float groove=sin(15.*atan(abs(q.y)+.01,q.x+.38)+.3*f);
  n.xy+=.165*vec2(-abs(q.y),q.x+.38)*groove;
  n=normalize(n);
  float stripe=smoothstep(.27,.39,a+.12*sin(v.x*8.))*(1.-smoothstep(.59,.81,a));
  base=mix(vec3(.081,.025,.011),vec3(.49,.235,.092),stripe+.2*f)*(.78+.27*groove);
 }
 float hair=noise(vec2(q.x*24.,(q.y+.27*q.x*q.y)*123.));
 base*=.36+grain*.36+f*.33+hair*.51;
 vec3 color=lit(base,n,belly?.027:.17,belly?.92:.21+.79*smoothstep(-.49,.25,q.x));
 color+=key*sq(hair)*(.011+.17*sat(dot(n,L)));
 float coat=noise(vec2(q.x*56.,(q.y+.39*q.x*q.y)*220.));
 color+=key*pow(coat,5.)*(.05+.27*sat(dot(n,L)));
 color+=key*sq(sat(dot(q,L.xy)))*smoothstep(.82,1.,d)*(.04+.55*coat);
 color+=vec3(.052,.077,.104)*pow(sat(dot(n,vec3(.59,-.78,.18))),6.)*(.23+hair);
 if(!belly){
  vec2 eye=vec2(q.x-.76,abs(q.y)-.117);
  if(abs(q.y)>.255)eye=vec2(q.x-.641,abs(q.y)-.349);
  if(q.x<.695&&abs(q.y)<.255)eye.x+=.15;
  if(q.x<.59&&abs(q.y)>.255)eye.x+=.095;
  eye*=vec2(16.,14.);
  float e=length(eye);
  color*=.38+.62*smoothstep(1.,2.2,e);
  color=mix(color,vec3(.006,.009,.012)+.09*sq(e)+key*1.5*exp(-19.*dot(eye-L.xy*.48,eye-L.xy*.48)),1.-smoothstep(.73,1.,e));
 }
 float aa=px*(belly?4.:7.);
 C=mix(C,color,1.-smoothstep(1.-aa,1.+aa,d+.034*(hair-.5)));
}
void main(){
 t=fract(uTime/3.);
 float phase=TAU*t;
 vec2 p=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
 float scale=uCamMode==1?.44:1.06;
 px=2.*scale/uResolution.y;
 P=mat2(.977,.213,-.213,.977)*p*scale+vec2(.026,.011);
 B=vec2(.019*sin(phase-.7)-.024*cos(2.*phase+.3),.025*cos(phase)+.014*sin(2.*phase));
 if(uCamMode==1)P+=B-vec2(.043,.026);
 L=normalize(uLightMode==2?vec3(.97,.25,.061):uLightMode==3?vec3(-.43,.67,-.64):vec3(-.52,.76,.465));
 key=vec3(1.62,1.11,.642);
 C=forest(p*.82);
 float yaw=.047*sin(phase+.7);

 for(int i=0;i<8;i++)leg(i%4,i<4?1.:-1.,true);
 for(int i=0;i<4;i++)leg(i,1.,false);
 for(int i=0;i<4;i++)leg(i,-1.,false);
 // Rotate the head, palps and abdomen inside the support polygon.
 P-=B;P=mat2(cos(yaw),sin(yaw),-sin(yaw),cos(yaw))*P+B;
 if(abs(P.x-B.x-.29)<.17 && abs(P.y-B.y)<.21)
 for(int i=-1;i<=1;i+=2){
  float s=float(i);
  vec2 a=B+vec2(.234,.052*s),b=a+vec2(.081,.033*s),c=b+vec2(.035,-.022*s+.014*cos(phase+s));
  bone(a,b,.019,.015,3.,0.);
  bone(b,c,.016,.009,4.,0.);
  bone(B+vec2(.243,.022*s),B+vec2(.306,.018*s),.026,.012,9.,0.);
 }
 body(false);body(true);
 C*=1.-.215*dot(p*.85,p*.85);
 C=clamp((C*(2.51*C+.03))/(C*(2.43*C+.59)+.14),0.,1.);
 C=pow(C,vec3(.45455));
 C+=.019*(hash(gl_FragCoord.xy)-.5);
 C=max(C,vec3(.018));
 if(uLightMode==1)C=vec3(dot(C,vec3(.2126,.7152,.0722)));
 fragColor=vec4(C,1.);
}
