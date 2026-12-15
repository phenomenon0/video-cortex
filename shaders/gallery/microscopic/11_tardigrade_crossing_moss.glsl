#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float TAU=6.283185307;
float sat(float a){return clamp(a,0.,1.);}
float sq(float a){return a*a;}
float hash(vec2 p){
 vec3 q=fract(p.xyx*vec3(.1031,.103,.0973));
 q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);
}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fb(vec2 p){return .52*noise(p)+.28*noise(p*2.13)+.14*noise(p*4.71)+.06*noise(p*9.8);}
float join(float a,float b,float k){return min(a,b)-.25*k*sq(max(0.,1.-abs(a-b)/k));}
float cap(vec3 p,vec3 a,vec3 b,float r,float s){
 vec3 v=b-a;float t=sat(dot(p-a,v)/dot(v,v));return length(p-a-v*t)-mix(r,s,t);
}
float ph,T,travel;
vec3 head;
float base(float x){return -.059*x*x;}
float stem(vec3 p){return length(vec2(p.y-base(p.x)+.74,p.z))-.74;}
vec3 hip[8],joint[8],foot[8];
float grip[8],swing[8];
float compression(vec3 p){
 float pressure=0.;
 for(int i=0;i<8;i++){
 vec2 q=(p.xz-foot[i].xz)*vec2(4.55,6.1);
 pressure+=grip[i]*sq(max(0.,1.-dot(q,q)));
 }
 return pressure;
}
float surface(float x,float z){return base(x)+sqrt(max(.001,.5476-z*z))-.74;}
float wave(float x){return 2.*T-2.28*x;}
vec3 spine(float x){
 float w=wave(x);
 return vec3(x,base(x)+.627+.035*sin(w-.8)-.027*x*x,.046*sin(w+.83));
}
void pose(){
 ph=fract(uTime/3.);T=TAU*ph;travel=1.08*ph;
 head=spine(1.67)+vec3(.032*sin(2.*T),-.047+.061*sin(T),.095+.045*sin(T+.3));
 for(int i=0;i<8;i++){
 int j=i/2;float side=i%2==0?1.:-1.,k=float(j);
 float a=fract(2.*ph-.316*k+.233*side+.021*sin(T+.84*k+side)+.15);
 float duty=j==0?.746:.638+.019*k;
 float f=sat((a-duty)/(1.-duty));
 float h=sq(sin(3.14159*f));
 float load=smoothstep(.0,.095,a)*(1.-smoothstep(duty-.08,duty,a));
 grip[i]=load;swing[i]=h;
 float x=j==0?-1.46:-1.58+k*.89;
 float reach=j==0?-.442:.064+.054*k;
 float xf=x+reach+.54*(.5*duty-a+smoothstep(0.,1.,f));
 float z=(j==0?.334:.411)+.047*sin(k*4.+side)+.068*h;
 foot[i]=vec3(xf,surface(xf,z)+.09+.213*h-.048*load,z*side);
 hip[i]=spine(x)+vec3(.037*sin(wave(x)), -.106-.037*load,.266*side);
 joint[i]=mix(hip[i],foot[i],.49)+vec3(j==0?-.093:-.068+.065*sin(TAU*a),.014+.048*h,(.117+.043*load)*side);
 }
}
vec3 snout(vec3 p){
 vec3 q=p-head;q.xz=mat2(.914,-.405,.405,.914)*q.xz;
 q.xy=mat2(.965,.262,-.262,.965)*q.xy;q.x-=.411+.061*uOpen;return q;
}
vec2 animal(vec3 p){
 float x=clamp(p.x,-1.473,1.238);
 vec3 local=p-spine(x);
 float w=wave(x);
 float radius=.512-.046*x*x+.012*sin(w+.62);
 float u=p.x-.041*sin(w)+.13*local.y-.25*local.z*local.y+.033*sin(local.y*9.+x*3.);
 float band=abs(fract((u+.32)/.89)-.5)*.89;
 radius-=.036*(1.-smoothstep(.0,.137,band))+.012*(1.-smoothstep(.0,.046,abs(band-.122)))+.027*(1.-smoothstep(.0,.29,band));
 radius+=.0031*sin(46.*u+2.3*sin(13.*local.y+local.z*5.)+1.8*sin(23.*u+8.*local.y))+.003*sin(29.*local.y+7.*x);
 local.y*=.972;local.x*=.91;
 float d=(length(local)-radius)*.79;
 float id=0.;
 if(p.x>1.02){
 vec3 q=snout(p);float r=length(q.yz);
 float angle=atan(q.y,q.z+.000001);
 float flute=cos(10.*angle);
 float m=length(vec2(q.x,r-.092))-.039-.006*flute;
 m=join(m,length(vec2(q.x+.067,r-.129))-.031,.027);
 d=join(d,length((p-head)*vec3(.83,1.,1.))-.355+.042*(p.x-head.x)+.002*sin(52.*q.x+1.8*flute),.122);
 d=join(d,m,.065);
 d=max(d,-length(vec2(max(-q.x-.094,0.),r))+.044+.032*uOpen);
 if(q.x>-.09&&r<.214)id=1.;
 }
 for(int i=0;i<8;i++){
 if(abs(p.x-hip[i].x)>(i<2?.94:.63)+d||abs(p.z-hip[i].z)>.48+d||p.y>hip[i].y+.33+d)continue;
 vec3 b=joint[i],c=foot[i];
 float load=grip[i];
 float l=join(cap(p,hip[i],b,.221,.163+.017*load),cap(p,b,c,.145,.074),.05);
 vec3 ankle=p-c;
 l=join(l,length(ankle*vec3(.9,1.+.17*load,1.))-.094,.022);
 l+=.0031*sin(73.*ankle.y+13.*ankle.z+14.*ankle.x+1.9*sin(17.*ankle.x+13.*ankle.y))*(.24+.76*smoothstep(.01,.18,abs(ankle.y-.16)));
 d=join(d,l,.11);
 if(dot(ankle,ankle)>sq(max(0.,.29+d)))continue;
 for(int j=0;j<2;j++){
 float side=sign(c.z),offset=j==0?-.051:.054;
 float dir=i<2?-1.:1.;
 vec3 a=c+vec3(.029*dir,-.012,side*offset);
 float flex=swing[i];
 vec3 tip=a+vec3(dir*(.092+.022*float(j)+.016*flex),.014+.028*flex,.43*side*offset);
 vec3 end=tip+vec3(dir*(.012-.063*load),0.,-.018*side);
 end.y=surface(end.x,end.z)-.027+.248*flex+.024*(1.-load);
 // Rounded, recurved primary branch and shorter secondary tine.
 vec3 bend=mix(tip,end,.47)+vec3(.022*dir,0,0);
 vec3 root=mix(a,tip,.59)+vec3(0,.012,0);
 vec3 arc=mix(tip,bend,.37)+vec3(.006*dir,.01,0);
 tip=mix(tip,root,.21)+vec3(.0,.009,.0);
 float nail=min(min(cap(p,a,root,.029,.021),cap(p,root,tip,.021,.017)),min(cap(p,tip,arc,.017,.015),min(cap(p,arc,bend,.015,.011),cap(p,bend,end,.011,.001))));
 vec3 fork=mix(a,tip,.55);
 nail=min(nail,cap(p,fork,mix(a,end,.78)+vec3(-.031*dir,-.028,-.029*side),.014,.002));
 if(nail<d){id=3.;d=nail;}
 }
 }
 return vec2(d,id);
}
vec3 normalAt(vec3 p){
 const vec2 k=vec2(1,-1);float e=.0013;
 return normalize(k.xyy*animal(p+k.xyy*e).x+k.yyx*animal(p+k.yyx*e).x+k.yxy*animal(p+k.yxy*e).x+k.xxx*animal(p+k.xxx*e).x);
}
vec3 sky(vec2 uv){
 vec2 q=uv+vec2(.05*cos(T),.023*sin(T));
 float b=fb(q*2.7+2.);
 vec3 c=mix(vec3(.005,.026,.038),vec3(.22,.51,.26),smoothstep(.29,.87,b+.26*q.y-.14*q.x));
 for(int i=0;i<4;i++){
 vec2 v=q*(3.+float(i)*3.)+float(i)*19.;
 vec2 g=floor(v);float h=hash(g);
 float d=length(fract(v)-.5+.31*(vec2(hash(g+3.),hash(g+8.))-.5));
 c+=vec3(.85,1.,.56)*(.19*smoothstep(.73,1.,h))*(1.-smoothstep(.09,.35,d));
 }
 return c*.41;
}
vec3 lightDir(){return normalize(uLightMode==2?vec3(1,.23,.03):uLightMode==3?vec3(.3,.5,-1):vec3(.37,1,.32));}
vec3 skin(vec3 p,vec3 n,vec3 v,float id){
 vec3 L=lightDir();
 vec3 local=p-spine(p.x);vec2 uv=vec2(p.x+.11*local.z,local.y-.4*local.z);
 vec3 q=snout(p);
 uv-=vec2(.047*sin(T*2.-1.94*p.x-3.7),.035*sin(T*2.-1.94*p.x-3.7));
 float f=fb(uv*4.);
 vec2 cell=uv*83.+3.*f;
 float pore=1.-smoothstep(.03,.26,length(fract(cell)-.5));
 pore*=smoothstep(.36,.85,hash(floor(cell)));
 
 float gro=sin(59.*(uv.x-.28*p.z+.17*uv.y)+7.*f+1.3*sin(uv.y*10.));
 float ring=sin(72.*(length(q.yz)+.26*q.x)+2.*f);
 float fold=mix(gro,ring,smoothstep(1.25,1.74,p.x));
 
 float fine=noise(uv*152.);
 float a=sin(107.*uv.x+11.*f+2.*sin(uv.y*19.));
 vec3 N=normalize(n+.064*fold*vec3(1,.4,.1)+.18*vec3(fine-.5,noise(uv*137.)-.5,0)+.051*vec3(a,0,0));
 float occ=sat(.45+animal(p+n*.19).x*2.9)*(.37+.63*smoothstep(0.,.45,stem(p)));
 float sh=.35+.65*sat(animal(p+.32*L+n*.035).x*4.);
 float rim=pow(1.-sat(dot(N,v)),3.);
 vec3 al=mix(vec3(.235,.233,.188),vec3(.84,.77,.62),sat(f+.08));
 float gut=(1.-smoothstep(.07,.35,abs(local.y+.025+.046*sin(p.x*4.))))*(1.-smoothstep(1.1,1.65,abs(p.x)));
 al=mix(al,vec3(.168,.091,.038)*(.52+f),gut*sat(dot(N,v))*(.28+.64*f));
 al*=1.-.94*(1.-smoothstep(.013,.043,length((p-head).xy+vec2(.074,-.083))));
 float corpuscles=smoothstep(.53,.83,noise(uv*66.+1.73*f));
 al*=.92+.26*corpuscles;
 al*=.86+.18*fine+.036*a+.042*fold-.17*pore;
 al*=mix(vec3(1.),vec3(.72,.38,.26),smoothstep(-.155,.035,q.x));
 if(id==2.)al=vec3(.019,.009,.005);
 if(id==3.)al=vec3(.58,.458,.27);
 float nl=dot(N,L);
 vec3 c=al*(vec3(.078,.109,.137)+vec3(1.18,1.,.81)*sq(sat(.36+.66*nl))*sh)*occ;
 c+=vec3(.17,.32,.43)*sq(sat(dot(N,normalize(vec3(-1,.8,-.6)))))*occ;
 c+=vec3(1,.58,.28)*rim*(.34+1.5*sat(dot(-v,L)))*occ;
 c+=vec3(1.,.95,.82)*pow(sat(dot(N,normalize(L+v))),94.)*(.09+.26*f)*sh;
 float edge=pow(1.-sat(dot(n,v)),1.7);
 // Narrow reflected strip from the water film over the cuticle.
 float film=dot(normalize(mix(n,N,.67)),normalize(L+v));
 c+=vec3(.81,.92,1.)*smoothstep(.985,.9997,film)*(.05+.17*fine)*sh;
 c+=vec3(.15,.22,.24)*edge*sat(n.y+.1)*occ;
 c+=vec3(.46,.36,.21)*edge*sat(n.y+.27)*(.7+fine)*occ;
 c+=vec3(.17,.28,.31)*pow(sat(dot(N,normalize(vec3(-.72,.56,.56)))),18.)*occ*(.55+fine);
 return c;
}
// Imbricate phyllids. Periodic indexing along the tracking path,
// independently varied ranks around the circumference.
vec3 scales(vec2 q,vec3 c,vec3 n){
 for(int i=0;i<5;i++){
 float j=float(i),a=.54-.305*j;
 float pitch=2.+mod(j,3.);
 float x=(q.x+travel)*pitch/1.08+.32*j;
 float k=floor(x);
 for(int b=0;b<=2;b++){
 float h=hash(vec2(mod(k+float(b),pitch),j+8.));
 float u=(float(b)-fract(x)+.19+.23*h)*.74;
 float y=(q.y-a)*1.9-u*(.33+.58*h)+.24*u*u;
 float w=(.154+.17*h)*max(0.,1.-sq(2.*u-1.))*(1.13-.62*u);
 if(abs(y)<w){
 float r=abs(y)/w;
 float f=fb(vec2(13.*u-6.*abs(y),58.*y)+h*29.);
 float vein=exp(-140.*abs(y));
 float edge=smoothstep(.87,1.,r);
 vec3 al=mix(vec3(.003,.022,.016),vec3(.234,.42,.059),sat(.5*u+.67*f+.16*h-.29));
 float fold=.5+.43*sat(1.-r)+.18*(2.*smoothstep(-.032,.032,y)-1.);
 c=al*fold*(.29+sat(n.y+.34))*(.41+.73*u)+vec3(.24,.32,.07)*(.23*vein+.24*edge)*u;
 }
 }
 }
 return c;
}
float bark(vec2 uv){
 float a=fb(uv*vec2(3.,9.));
 return .52*a+.48*fb(uv*vec2(11.,34.)+2.*a);
}
vec3 moss(vec3 p,vec3 v){
 vec3 n=normalize(vec3(.118*p.x*(p.y-base(p.x)+.74),p.y-base(p.x)+.74,p.z));
 vec2 q=vec2(p.x,atan(n.y,n.z));
 float a=mix(bark(q+vec2(travel,0)),bark(q+vec2(travel-1.08,0)),smoothstep(0.,1.,ph));
 float oc=smoothstep(-.03,.39,animal(p+n*.055).x);
 oc*=.39+.61*smoothstep(.0,.38,animal(p+lightDir()*.40).x);
 oc*=1.-.79*sat(compression(p));
 vec3 al=mix(vec3(.007,.027,.017),vec3(.29,.38,.055),smoothstep(.3,.85,a));
 vec3 c=al*(.156+1.21*sat(dot(n,lightDir())+.13));
 vec2 warp=vec2(.18,.49)*(a-.5);
 vec3 leaves=scales(q+warp,c,n);
 c=mix(c,leaves,smoothstep(.28,.61,a)*.81)*(.14+.86*oc);
 // Condensation on the flanks. Wrap the droplet sites with the stride.
 for(int layer=0;layer<2;layer++){
 float t=ph-float(layer);
 float strength=1.-smoothstep(.08,.92,abs(t));
 vec2 grid=vec2((q.x+1.08*t)*4.3,q.y*3.25);
 grid.y+=.53*sin(floor(grid.x)*1.43);
 vec2 site=floor(grid);
 float seed=hash(vec2(site.x,site.y+46.));
 vec2 delta=fract(grid)-.5+vec2(seed-.5,hash(vec2(seed,1.))-.5)*.37;
 float size=(.027+.177*sq(seed))*strength+.00001;
 float r=length(delta)/size;
 if(r<1.23 && site.y<2. && seed>.28){
 vec2 xy=delta/size;
 float drop=1.-smoothstep(.9,1.,r);
 float glint=exp(-54.*dot(xy-vec2(.27,.47),xy-vec2(.27,.47)));
 float lens=exp(-6.*dot(xy+vec2(.19,.58),xy+vec2(.19,.58)));
 c*=1.-.53*(1.-smoothstep(.96,1.23,r));
 c+=drop*(vec3(.11,.21,.076)*lens+vec3(1.65,1.9,1.63)*glint+vec3(.064,.108,.093)*pow(r,6.))*oc;
 }
 }
 float grain=noise(q*vec2(77.,95.));
 return c*(.73+.54*grain)+vec3(.14,.19,.04)*pow(1.-sat(dot(n,v)),3.)*oc;
}
void main(){
 pose();
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec2 s=mat2(.978,-.208,.208,.978)*uv;
 vec3 v=normalize(vec3(.405,.043,1.)),right=normalize(cross(vec3(0,1,0),v));
 vec3 o=(uCamMode==1?vec3(1.33,.32,.16):vec3(-.103,.207,0))+(right*s.x+cross(v,right)*s.y)*(uCamMode==1?1.50:3.79)+v*3.;
 float t=max(0.,(o.z-.764)/v.z);vec3 p;vec2 d;bool hit=false;
 for(int i=0;i<110;i++){
 p=o-t*v;
 float m=stem(p);if(m<.035&&p.y>base(p.x)-.48)m+=.022*compression(p);
 d=vec2(max(max(abs(p.x)-2.43,abs(p.z)-.745),max(p.y-1.235,-p.y-.527)),0.);
 if(d.x<.032)d=animal(p);if(m<d.x)d=vec2(m,4.);
 if(d.x<.00064){hit=true;break;}
 t+=(d.y==4.?.845:.735)*d.x;if(p.z<-.79)break;
 }
 vec3 c=sky(uv);
 if(hit)c=d.y==4.?moss(p,v):skin(p,normalAt(p),v,d.y);
 c*=1.-.63*dot(uv,uv);
 c=clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
 c=sqrt(c)+.012*(hash(gl_FragCoord.xy)-.5);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1);
}
