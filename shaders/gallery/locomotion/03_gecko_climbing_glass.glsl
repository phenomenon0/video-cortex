#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
#define S smoothstep
#define T 6.2831853
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float hash(vec2 x){
 vec3 p=fract(x.xyx*vec3(.1031,.1030,.0973));
 p+=dot(p,p.yzx+33.33);
 return fract((p.x+p.y)*p.z);
}
float noise2(vec2 p){
 vec2 a=floor(p),f=fract(p); f=f*f*(3.-2.*f);
 return mix(mix(hash(a),hash(a+vec2(1,0)),f.x),mix(hash(a+vec2(0,1)),hash(a+1.),f.x),f.y);
}
mat2 rot(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
float join(float a,float b,float k){return min(a,b)-.25*k*sq(max(0.,1.-abs(a-b)/k));}
float t,ph,px;
float slip(float s,float h){return fract(ph+(s*h<0.?.5:0.)+(h<0.?.066:0.)+.177);}
float spine(float y){
 return .051*sin(t-6.6*y)*(1.-.78*S(.18,.49,y))+.045*S(.45,1.,-y)*sin(8.*y-t);
}
vec2 wrist(float s,float h,float f){
 float u=S(.645,.957,f);
 return vec2(s*((h>0.?.355:.39)+.053*sin(3.14159*u)+s*h*.015),(h>0.?.183:-.483)+.60*(.30+u-f));
}
float ld=5.,lh=0.,shadow=1.,printMask=0.,pad=0.,peel=0.,fold=0.,load=0.;
vec2 st=vec2(0);
vec2 axis(vec2 v,vec2 w){return vec2(dot(v,w),v.x*w.y-v.y*w.x)/length(v);}
float dome(float r,float d){return sqrt(max(0.,-d*(2.*r+d)));}
void limb(vec2 p,float s,float h){
 if(p.x*s<-.052||p.x*s>.69||(p.y+.16)*h<-.208||abs(p.y+.16)>.818)return;
 bool fore=h>0.;
 float f=slip(s,h),swing=S(.645,.957,f),lift=sin(3.14159*swing);
 float y=(fore?.109:-.422)+s*.037*cos(t-(fore?.72:-2.78));
 vec2 a=vec2(spine(y)+s*(fore?.077:.088),y),b=wrist(s,h,f);
 vec2 ab=b-a;
 float reach=length(ab);
 float halfL=.5*reach+(fore?-.013:.014);
 float elbow=sqrt(max(.0003,sq(fore?.196:.231)-sq(halfL)));
 vec2 e=a+normalize(ab)*halfL+normalize(vec2(ab.y,-ab.x))*s*h*elbow;
 // Two belly profiles curve in opposite directions at the flexor crease.
 vec2 u=axis(e-a,p-a),v=axis(b-e,p-e);
 float A=length(e-a),B=length(b-e),i=sat(u.x/A),j=sat(v.x/B);
 float bi=sin(3.14159*i),bj=sin(3.14159*j);
 u.y+=s*h*.015*bi;v.y-=s*h*.012*bj;
 float ra=mix(fore?.048:.069,.028,S(.13,.98,i))+(fore?.016:.023)*bi*(1.-.56*i);
 float rb=mix(.027,.017,j)+.018*bj*(1.32-j)+.004*bell((j-.92)*16.);
 float da=length(vec2(u.x-A*i,u.y))-ra,db=length(vec2(v.x-B*j,v.y))-rb;
 float d=join(da,db,.029),arm=d;
 float elbowHt=.019+.038*lift+.015*bi;
 float flex=bell((u.x-A+.018+u.y*s*h*.45)*104.)*S(-.012,.02,u.y*s*h);
 float z=-join(-dome(ra,da)-.005*bi*bell((u.y+.014)*77.),-dome(rb,db)-.004*bj*bell((v.y-.012)*110.),.019);
 z+=mix(mix(.044,elbowHt,i),mix(elbowHt,.007+.056*lift,j),S(-.027,.027,da-db))-.004*flex;
 vec2 uv=da<db?u:v+vec2(.45,.0);
 float toe=0.,raise=0.,base=fore?1.06:-.27;
 vec2 w=(p-b)*vec2(s,1.);
 // Footprint stays fixed in pane coordinates while the wrist advances.
 vec2 ghost=w+vec2(.053*lift,.60*swing);
 if(f>.43&&dot(ghost,ghost)<.05){
  vec2 g=rot(-base)*ghost-vec2(.031,0.);
  float a0=atan(g.y,g.x+.0000001),k=clamp(round(a0/.602),-2.,2.);
  g=rot(-.602*k)*g;
  float mark=length(vec2(g.x-clamp(g.x,.051,.123-.011*k*k),g.y));
  printMask=max(printMask,(1.-S(.006,.02,mark))*S(.46,.66,f)*(1.-S(.72,.995,f)));
 }
 if(dot(w,w)<.051){
  w=rot(-base-.31*lift)*w;
  float palm=length((w-vec2(.026,0.))*vec2(.84,1.25))-.031;
  float old=d;
  d=join(d,palm,.017);
  float fingers=1.,tip=0.,dh=0.,cap=0.;
  vec2 fingerUV=vec2(0);
  for(int no=0;no<5;no++){
   float n=float(no),k=n-2.;
   float bend=S(.431+n*.03,.524+n*.03,f)*(1.-S(.892+n*.01,.952+n*.011,f));
   float angle=k*.607+.045*sin(n*4.+s)-.12*lift*k;
   vec2 r=rot(-angle)*(w-vec2(.03,.004*k));
   float len=.138-.012*sq(k-.32)+.009*sin(n*2.6)+.008*(1.-h);
   r.y+=.005*sin(r.x*39.+n*1.3)*S(.015,.075,r.x);
   float l=.49*len,m=l+.21*len*cos(1.23*bend),end=m+.30*len*cos(1.45*min(1.,bend*1.65));
   float v0=sat((r.x-l)/(end-l)),broad=S(.0,.56,v0);
   float rad=.007+.003*bell((r.x-.032)*99.)+.002*bell((r.x-l)*177.)+.009*broad-.004*S(.67,1.,v0);
   float stemD=length(vec2(r.x-clamp(r.x,.0,l),r.y))-min(rad,.01);
   float padD=length(vec2((r.x-mix(l,end,.63))*(.016/(.012+.47*(end-l))),r.y))-.015;
   float fd=join(stemD,padD,.007);
   rad=mix(.009,.015,S(-.004,.005,stemD-padD));
   v0=S(l-.01,end+.008,r.x);
   if(fd<fingers){
    fingers=fd;cap=rad;tip=v0;raise=bend;
    dh=bend*(.009*S(.015,l,r.x)+.026*v0);
    fingerUV=vec2(r.x+.26*(len-end)*v0,r.y);
   }
  }
  float skin=join(palm,fingers,.01);
  float hand=S(-.015,.014,old-skin);
  float digit=S(-.009,.009,palm-fingers);
  d=join(d,fingers,.009);
  float palmZ=.006+.056*lift+mix(.62*dome(.031,palm),.72*dome(cap,fingers)+dh,digit);
  z=mix(z,palmZ,hand);
  if(hand>.5)uv=digit>.5?fingerUV:w;
  toe=tip*digit*hand;
  float ht=.055*lift+dh;
  shadow*=1.-.86*exp(-max(0.,d)/(.005+ht*.31))*(1.-S(.18,.222,length(w)))/(1.+ht*74.);
 }
 shadow*=1.-.56*exp(-max(0.,arm)/.022)/(1.+lift*1.65);
 if(d<ld){ld=d;lh=z;st=uv;pad=toe;peel=raise;fold=flex;load=lift;}
}
vec3 forest(vec2 p){
 float n=noise2(p*3.)+.46*noise2(p*7.)+.13*noise2(p*18.);
 vec3 c=mix(vec3(.003,.012,.019),vec3(.066,.23,.185),sq(sat(n-.27)));
 c+=vec3(.47,.275,.08)*exp(-3.*dot(p+vec2(.7,-.38),p+vec2(.7,-.38)))*sq(n);
 for(int i=0;i<11;i++){
  float j=float(i);
  vec2 a=vec2(hash(vec2(j,2)),hash(vec2(j,6)))*vec2(2.1,1.5)-vec2(1.05,.75);
  float d=length(p-a)/(.033+.114*hash(vec2(j,9)));
  c+=mix(vec3(.05,.17,.21),vec3(.57,.34,.12),S(-.2,.45,-a.x))*(1.-S(.58,1.18,d))*(.46+.16*d);
 }
 return c;
}
vec3 dew(vec3 c,vec2 p,float n){
 vec2 x=p*n/.60,a=floor(x);a.y=mod(a.y,n);
 float seed=hash(a);
 vec2 q=fract(x)-.25-.5*vec2(hash(a+31.),hash(a+12.));
 q.y*=.83;
 float r=.009+.165*sq(sq(seed))*sq(seed),d=length(q)/r;
 vec2 w=rot(-.83)*q/r;
 float glint=exp(-90.*dot(w-vec2(-.43,.53),w-vec2(-.43,.53)));
 return mix(c,c*(.28+1.7*sq(max(0.,-w.y)))+vec3(1.4)*glint+.09*S(.71,1.,d),1.-S(.84,1.12,d));
}
// Nearest two scale centres give a narrow recessed boundary and convex tile.
vec3 scales(vec2 p,out vec2 grad){
 vec2 closest=vec2(0);
 vec2 a=floor(p),w=fract(p);
 float m=4.,r=4.,id=0.;
 for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
  vec2 b=vec2(i,j);
  float seed=hash(a+b);
  vec2 q=w-b-.225-.55*vec2(seed,hash(a+b+47.));
  float d=dot(q,q);
  r=min(r,max(m,d));
  if(d<m){m=d;id=seed;closest=q;}
 }
 float rim=S(.0,.26,r-m);
 grad=closest*(.64+.36*rim);
 return vec3(rim*(.48+.52*exp(-3.*m)),id,rim);
}
vec3 film(vec3 x){return sqrt(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.));}
void finish(vec3 c,vec2 uv){
 c=film(c*(1.19-.69*dot(uv,uv)));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1);
}
void main(){
 ph=fract(uTime/3.);t=T*ph;
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 float zoom=mix(1.51,.644,uOpen);
 vec2 aim=mix(vec2(.012,-.072),vec2(spine(.39),.33),uOpen);
 if(uCamMode==1){zoom=.394;aim=wrist(1.,1.,slip(1.,1.))+vec2(-.032,.078);}
 px=zoom/uResolution.y;
 vec2 p=rot(.86)*uv*zoom+aim,glass=p+vec2(0,ph*.60);
 for(int i=0;i<4;i++)limb(p,i%2==0?1.:-1.,i<2?1.:-1.);
 float y=p.y;
 vec2 q=vec2(p.x-spine(y),y);
 float side=sign(q.x),x=abs(q.x);
 float breath=sin(2.*t+.6);
 float torso=.066+.053*S(-.74,-.408,y)+(.049+.005*breath)*bell((y+.175)*5.1)+.014*bell((y-.092)*22.)-.026*S(.096,.229,y);
 float neck=S(.192,.345,y);
 float r=mix(torso,.153-.089*S(.36,.603,y),neck);
 float d=length(vec2(x,max(0.,y-.551)))-r;
 // Slight obliquity exposes the near cheek, temple and lip.
 float nearSide=S(-.14,.14,q.x);
 vec2 skull=vec2(x,y);
 vec2 socket=rot(-.29)*(skull-vec2(.139-.014*nearSide,.406+.004*side));
 float eye=length(socket*vec2(mix(1.42,1.04,nearSide),.822));
 d=join(d,eye-.04,.019);
 float shape=join(d,ld,.041);
 vec3 bg=vec3(0);
 if(shape>-5.*px){
  vec2 cam=rot(-.86)*p;
  bg=forest(cam*.89)*.44;
  float pane=bell((cam.x+.24*cam.y-.53)*7.)+.31*bell((cam.x+.24*cam.y-.62)*41.);
  bg+=vec3(.016,.029,.036)*pane;
  bg=dew(dew(bg,glass,5.),glass+2.,14.);
  bg+=vec3(.007,.014,.016)*(.5+.5*noise2(cam*8.));
  bg=mix(bg,bg*.66+vec3(.003,.014,.016),printMask);
  bg*=shadow*(1.-.71*exp(-max(0.,d)/.055));
 }
 if(shape>px*4.){finish(bg,uv);return;}
 float brow=bell((x-.091+.31*(y-.41))*37.)*bell((y-.415)*13.);
 float cheek=bell((x-.102)*29.)*bell((y-.332)*24.);
 vec2 earUV=rot(.49)*(skull-vec2(.129-.009*nearSide,.307));
 float ear=length(earUV*vec2(1.37,.76));
 float nost=length((skull-vec2(.055,.549))*vec2(1.,.81));
 float lip=x-r+.005+.014*nearSide+.005*bell((y-.364)*46.)-.019*bell((y-.405)*25.);
 float jaw=S(.313,.345,y)*(1.-S(.527,.56,y))*S(.033,.049,eye)*(.21+.79*nearSide);
 float throat=bell((y-.223)*23.)*S(.041,.11,x);
 float crease=sin(199.*y-60.*x+1.1*sin(74.*x))*throat;
 float shoulder=bell((x-.082)*28.)*bell((y-.102-side*.037*cos(t-.72))*19.);
 float hb=dome(r,d)*mix(.94,.63,neck)+.023;
 hb+=.031*brow+.03*cheek+.028*shoulder+.0024*crease+.003*bell(x*56.)*(1.-neck);
 hb+=.014*bell(x*24.)*bell((y-.483)*19.)-.008*bell(ear*119.)-.004*bell(nost*167.);
 hb+=.012*bell((eye-.04)*69.)-.009*bell((eye-.031)*210.)-.004*jaw*bell(lip*270.);
 hb+=.004*breath*bell((y+.14)*6.);
 float skin=S(-.013,.018,-d);
 float hp=mix(hb,mix(lh,-join(-hb,-lh,.039),skin),1.-S(.0,.026,ld));
 float leg=1.-S(-.035,.013,ld-d);
 pad*=leg;fold*=leg;
 vec2 tex=leg>.5?st:q;
 vec2 tileUV=vec2(q.x*(1.+.19*sq(x/r)),y);
 tileUV.y+=.033*x/r*x+.003*sin(q.x*53.+y*23.);
 tileUV.y=tileUV.y-.34*S(.18,.75,y)*.54;
 tileUV.x*=1.-.33*S(.22,.395,y);
 if(leg>.5)tileUV=st;
 vec2 grad;
 vec3 sc=scales(tileUV*vec2(139.,146.)+.61*noise2(tex*28.),grad);
 float detail=1.-S(.001,.005,px);
 float bump=.00013*hash(floor(tex*640.));
 vec2 dh=vec2(dFdx(hp),dFdy(hp))/px;
 vec2 micro=vec2(dFdx(bump),dFdy(bump))/px;
 if(shape>px){finish(bg,uv);return;}
 vec3 N=normalize(vec3(-dh+detail*(rot(-.86)*grad*.39-micro),1.));
 vec3 L=normalize(vec3(-.78,.62,uLightMode==2?.045:uLightMode==3?-.56:.57));
 float n=noise2(tex*21.)+.37*noise2(tex*59.)+.19*sc.y;
 float fleck=noise2(q*vec2(17.,22.))+.28*noise2(q*64.)+.13*sc.y;
 float band=sin(y*33.+.65*sin(q.x*38.)+.6*sin(x*69.));
 float mark=S(.847,1.014,fleck+.32*band-42.*sq(x-.043)+.125*(sc.y-.5))*S(-.515,-.373,y)*(1.-S(.105,.21,y));
 float line=x-.107+.51*(y-.434)+.006*sin(52.*y);
 mark=max(mark,(1.-S(.009,.021,abs(line)+.012*(n-.81)))*S(.422,.448,y)*(1.-S(.534,.554,y)));
 mark=max(mark,S(.78,.93,fleck)*bell(x*18.)*bell((y-.4)*18.));
 vec3 al=mix(vec3(.005,.128,.103),vec3(.172,.464,.013),sat(.51+.49*(n-.61)-.48*x/r+.17*sin(y*12.)));
 al=mix(al,vec3(.51,.024,.007),mark);
 al=mix(al,vec3(.008,.16,.166),S(.61,.98,x/r)*(1.-neck)*.64);
 al=mix(al,vec3(.33,.44,.235),jaw*S(-.003,.007,lip));
 al=mix(al,mix(vec3(.008,.136,.095),vec3(.11,.316,.017),sat(n-.17)),leg);
 al=mix(al,vec3(.44,.308,.111),pad*.69);
 float mottled=noise2(tex*97.)+.41*sc.x;
 al*=.52+.27*sc.y+.096*sc.z+.085*sc.x+.205*mottled;
 al+=vec3(.064,.054,.013)*S(.89,1.,sc.y)*S(.49,.91,mottled);
 al*=1.-.91*jaw*bell(lip*313.);
 float orbit=bell((eye-.036)*213.);
 al=mix(al,vec3(.25,.33,.062),.35*orbit);
 al*=1.-.62*bell((eye-.031)*281.);
 al+=vec3(.066,.046,.015)*(bell((nost-.007)*355.)+bell((ear-.011)*300.));
 float hole=max(1.-S(.005,.011,ear),1.-S(.003,.007,nost));
 al*=1.-.95*hole;
 float ao=(1.-.55*leg*exp(-max(0.,d)/.054))*(1.-.26*fold);
 ao*=1.-.39*bell((y-.207)*31.)*S(.04,.1,x);
 vec3 key=vec3(1.36,1.13,.78);
 float lambert=max(0.,dot(N,L)+.052);
 vec3 col=al*ao*(vec3(.064,.129,.157)+key*lambert);
 float shine=pow(max(0.,dot(N,normalize(L+vec3(0,0,1)))),33.);
 col+=vec3(.72,.92,1.)*(.055*shine+.014*sq(1.-N.z))*(1.-hole);
 col+=vec3(.039,.11,.12)*sq(max(0.,dot(N,vec3(.88,-.46,-.10))));
 float ribs=sin(st.x*1650.+5700.*sq(st.y));
 col=mix(col,vec3(.43,.224,.091)*(.33+.19*ribs+.27*N.z+.14*mottled),pad*peel);
 if(eye<.038){
  vec2 a=socket*vec2(mix(1.42,1.04,nearSide),.822)/.031;
  float dist=length(a),iris=length(a-vec2(.137,.075));
  float theta=atan(a.y-.075,a.x-.137+.000001);
  float fibres=noise2(vec2(theta*37.,iris*4.))+.35*sin(theta*85.);
  vec3 orb=mix(vec3(.002,.003,.004),vec3(.38,.221,.045)*(.31+.47*fibres),S(.565,.625,iris)*(1.-S(.74,.96,dist)));
  orb*=.38+.66*S(-.8,.57,a.y);
  vec2 sky=rot(-.86+.29*side)*vec2(a.x*side,a.y);
  orb+=vec3(.13,.26,.38)*S(.03,.49,sky.y)*(1.-S(.62,.94,dist))*(.38+.4*noise2(sky*7.));
  orb+=vec3(2.4)*bell((sky.x+.35)*13.)*bell((sky.y-.41)*18.)+vec3(.37)*bell((sky.x+.13)*27.)*bell((sky.y-.44)*29.);
  orb+=vec3(.11,.14,.095)*bell((dist-.88)*22.)*sat(-sky.y);
  col=mix(col,orb,1.-S(.91,1.02,dist));
 }
 finish(mix(bg,col,1.-S(-px,px,shape)),uv);
}
