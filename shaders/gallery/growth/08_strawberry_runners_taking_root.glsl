#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
#define S smoothstep
float sat(float a){return clamp(a,0.,1.);}
float sq(float a){return a*a;}
float hash(vec2 x){
 uvec2 p=uvec2(ivec2(x));uint v=p.x*1597334677u+p.y*3812015801u;
 v=(v^(v>>16))*2246822519u;v=(v^(v>>13))*3266489917u;
 return float(v^(v>>16))*2.3283064e-10;
}
float n(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fb(vec2 p){return .53*n(p)+.27*n(p*2.17)+.14*n(p*4.6)+.06*n(p*10.4);}
vec2 p;vec3 c,L;float px,t,light;
void paint(vec3 a,float d,float w){c=mix(c,a,1.-S(-w,w,d));}
vec2 dir(float a){return vec2(sin(a),cos(a));}
vec2 perp(vec2 a){return vec2(a.y,-a.x);}
vec3 dew(vec3 leafCol,vec2 v,float aa);
void leaf(vec2 base,float angle,float size,float width,float id,float lit){
 vec2 q=(p-base)/size;
 if(dot(q,q)>1.24)return;
 vec2 ax=dir(angle);
 float v=dot(q,ax),x=dot(q,perp(ax)),aa=px/size;
 if(v<-.03||v>1.03||abs(x)>width+.16)return;
 float bend=.085*sin(id*25.)*v*(1.-v)*4.;
 x-=bend;
 float s=sign(x),y=sat(v);
 float profile=sqrt(max(.0,4.*y*(1.-y)))*(.81+.31*y);
 float u=abs(x)/width;
 float phase=(y-.31*u+.078*u*u+.065*y*y)*(7.6+sin(id*13.))+id+s*.067+.055*sin(y*19.+id);
 phase+=.038*n(q*16.);
 float tooth=fract(phase);
 float d=(u-profile*(.888+.158*sqrt(tooth))+ .012*(n(q*38.)-.5))*width;
 d=max(d,max(-v,v-1.));
 if(d>aa)return;
 float f=fract(phase+.5)-.5;
 float rib=exp(-abs(f)*32.)*sat(1.-u*.64);
 float mid=exp(-abs(x)*105.);
 float cells=n(vec2(x*43.,phase*2.5));
 float tissue=fb(q*27.+id),pores=n(q*177.);
 float h=.16*sin(6.28*f)+.23*(cells-.5)+.18*(pores-.5);
 vec3 N=normalize(vec3(perp(ax)*(s*(.54*u-.33+h)+.31*sin(id*9.))+ax*(.8*v-.27-h),.72));
 float sun=sat(dot(N,L));
 float tr=.32+sun*.83+.103*sq(cos(f*3.14));
 float net=abs(fract(5.*f+u*8.+cells*.55)-.5);
 float sideRib=exp(-net*21.)*exp(-abs(f)*4.);
 tr*=.77+.45*n(q*4.+id)+.1*sideRib;
 if(uLightMode==3)tr+=.53*sat(-dot(N,L))+.21*v;
 vec3 col=mix(vec3(.003,.044,.017),vec3(.174,.396,.024),sat(.18+ .54*tissue+.24*sin(id*7.)+.21*v));
 col*=tr*(.63+.7*tissue+.29*(pores-.5));
 col+=vec3(.36,.41,.065)*(rib*.31+mid*.63+.46*exp(180.*min(d,0.)));
 col+=vec3(.53,.72,.79)*.16*pow(max(0.,dot(N,normalize(L+vec3(0,0,1)))),24.)*pores;
 if(size>.16 && sin(id*24.)<.47){
 vec2 bead=vec2(x-.11*cos(4.*id),v-.48-.21*sin(13.*id));
 col=dew(col,bead/.044,aa/.044);
 if(cos(id*9.)<.15)col=dew(col,(bead+vec2(.069,.054*sin(id*9.)))/.017,aa/.017);
 }
 paint(col*lit*(.36+.64*S(.0,.43,v))*light,d,aa);
}
void tube(vec2 a,vec2 b,float rise,float r,float end,float red,float lit){
 if(p.y<min(a.y,b.y)-abs(rise)-.08||p.y>max(a.y,b.y)+abs(rise)+.08)return;
 vec2 ab=b-a;float len=length(ab);vec2 ax=ab/len,side=perp(ax)*-1.;
 float x=dot(p-a,ax)/len,y=dot(p-a,side);
 float m=4.*rise*(1.-2.*x)/len;
 float z=(y-4.*rise*x*(1.-x))*inversesqrt(1.+m*m);
 float R=r*(1.-.23*x+.35*S(.91,1.,x));
 if(x<-.02||x>end+.025||abs(z)>R+.034)return;
 float d=max(abs(z)-R,max(-x,x-end)*len);
 float h=clamp(z/R,-1.,1.);
 vec3 norm=vec3(normalize(side-ax*m)*h,sqrt(max(0.,1.-h*h)));
 float aL=sat(dot(norm,L));
 vec3 col=mix(vec3(.17,.28,.034),mix(vec3(.32,.019,.009),vec3(.44,.123,.023),.46+.45*sin(15.*x+rise*45.)),red);
 col*=.21+aL+.43*h*h;
 col+=vec3(1.,.65,.28)*(.53*pow(max(h,0.),5.)+.27*pow(max(dot(norm,normalize(L+vec3(0,0,1))),0.),19.));
 col*=.7+.36*n(vec2(x*43.,h*5.))+.22*n(vec2(x*93.,h*13.));
 col*=.56+.44*S(0.,.18,min(x,1.-x));
 float k=(x*len+abs(z)*.56)*82.,seed=hash(vec2(floor(k),sign(z)));
 k=fract(k)+.43*(seed-.5);
 float hair=(1.-S(.0,.045+px*78.,abs(k-.5)))*(1.-S(.0,.003+.017*seed,d))*seed*seed*.56;
 if(x>0.&&x<end)c+=vec3(.74,.55,.27)*hair*lit;
 paint(col*lit*light,d,px);
}
void fan(vec2 root,float a,float height,float size,float id,float l){
 if(length(p-root)>height+size*1.13+.04)return;
 vec2 b=root+dir(a)*height;
 tube(root,b,(.16*sin(id*4.))*height,.013*sqrt(size*2.),1.,.2,l);
 if(length(p-b)>size*1.12)return;
 leaf(b,a-1.12+.24*sin(id*3.),size*(.77+.15*cos(id)),.297+.061*sin(id*19.),id,l*.89);
 leaf(b,a+1.13+.16*sin(id*11.),size*.81,.23+.087*cos(id*9.),id+.27,l*.78);
 leaf(b,a+.22*cos(7.*id),size,.335+.073*sin(id*2.),id+.7,l);
}
float floorY(float x){return -.48+.072*sin(4.*x)+.08*(n(vec2(x*7.,8.))-.5);}
void rosette(vec2 a,float g,float id){
 if(g<.002)return;
 vec2 local=p-a;
 if(dot(local,local)>sq(1.46*g+.025))return;
 float w=.06*sin(t+id);
 if(id<6.)fan(a,(id<2.?-.42:-.23)+w,(id<2.?.72:.46)*g,.316*g,id,.52);
 fan(a,(id<2.?.69:id<6.?.86:.47)+w,(.47+.09*sin(id))*g,.29*g,id+1.,.69);
 fan(a,(id<2.?.23:id<6.?.09:-.34)+w+.18*(1.-g),(.74+.09*cos(id))*g,.52*g,id+2.,1.13);
 for(int i=0;i<5;i++){
 float j=float(i);leaf(a,-1.27+.63*j,.193*g*(1.+.38*sin(j*8.+id)),.12,j+id,.48);
 }
}
void runner(vec2 a,vec2 b,float g,float arch,float r){
 tube(a,b,arch,r,g,1.,1.);
 vec2 tip=mix(a,b,g)+normalize(vec2(a.y-b.y,b.x-a.x))*4.*arch*g*(1.-g);
 leaf(tip,.85,.102*S(0.,.12,g),.21,.2,.91);
 leaf(tip,1.52,.072*S(0.,.12,g),.26,.8,.65);
 for(int i=0;i<5;i++){
 float j=float(i)-2.;
 vec2 end=tip+vec2(.052*j,-.14-.055*cos(j*4.))*S(.77,1.,g);
 if(g>.78 && abs(p.x-tip.x)<.14 && p.y<tip.y){
 vec2 off=p-tip;
 float f=-off.y/max(.001,tip.y-end.y);
 float dx=off.x-f*(end.x-tip.x)-.011*sin(f*9.+j)*f;
 if(f>0.&&f<1.){
 float root=abs(dx)-.006*(1.-f);
 float branch=abs(dx-.018*sin(j+3.)*fract(4.*f+j*.37));
 root=min(root,branch-.0013*(1.-f));
 paint(vec3(.65,.4,.16)*(.98-.43*f),root,px);
 }
 }
 }
}
// Broken, oblique aggregates catching a narrow slice of sun.
void clods(float scale,float soil,float ao,float blur){
 vec2 uv=(p+vec2(.14*p.y,0.))*vec2(scale,scale*1.24);
 uv+=vec2(1.91,-1.57)*n(uv*.42)+vec2(.63,.75)*n(uv*.94);
 vec2 i=floor(uv);
 float seed=hash(i);
 if(seed<.34)return;
 vec2 v=(fract(uv)-.5)+vec2(seed-.5,hash(i+47.)-.5)*.25;
 v.y+=.41*(seed-.5)*v.x;
 float radius=.14+.194*hash(i-82.);
 float d=length(v)-radius;
 if(d>.091+blur)return;
 float grit=n(uv*7.);
 d+=.106*(grit-.52);
 float edge=px*scale+blur;
 float nl=sat(dot(v,vec2(-.38,1.))/radius+.13+grit*.43);
 float oc=(1.-ao*.91)*(.15+.85*S(-.46,.02,soil));
 vec3 hue=mix(vec3(.088,.037,.015),vec3(.37,.19,.073),seed*seed);
 vec3 col=hue*oc*(.112+nl*nl)*(.32+.97*grit);
 paint(col,d,edge);
}
// Reflected canopy and a lower caustic on beads retained by the cuticle.
vec3 dew(vec3 leafCol,vec2 v,float aa){
 float r=length(v);
 if(r>1.46)return leafCol;
 vec3 drop=leafCol*(.48+.38*r+.52*S(.21,1.,-v.y));
 drop+=vec3(.73,.88,.84)*(.25*pow(sat(r),6.)+.73*exp(-32.*dot(v-vec2(-.32,.46),v-vec2(-.32,.46))));
 drop+=vec3(.69,.79,.23)*.58*exp(-24.*dot(v-vec2(.21,-.61),v-vec2(.21,-.61)));
 return mix(drop,leafCol*(1.-.45*S(-.4,.4,-v.y)*(1.-S(1.,1.46,r))),S(1.-aa,1.+aa,r));
}
void main(){
 t=6.2831853*fract(uTime/3.);
 float zoom=uCamMode==1?2.48:1.;
 px=1.65/uResolution.y/zoom;
 p=(2.*gl_FragCoord.xy-uResolution)/uResolution.y/zoom+(zoom>1.?vec2(.106,-.192-.18*uOpen):vec2(0));
 L=normalize(uLightMode==2?vec3(1.,.23,.09):uLightMode==3?vec3(-.24,.94,-.53):vec3(-.56,.78,.44));
 light=uLightMode==3?1.48:1.;
 vec2 q=p+vec2(.013*cos(t),0);
 float forest=fb(q*2.8)+.44*n(q*8.)+.18*n(q*17.);
 float beam=exp(-sq((p.x-.64*p.y-.18)*1.46));
 c=mix(vec3(.004,.014,.017),vec3(.054,.102,.078),sq(forest)*(.19+1.37*beam));
 for(int i=0;i<12;i++){
 float j=float(i);vec2 site=vec2(hash(vec2(j,1)),hash(vec2(j,9)))*vec2(3.,1.6)-vec2(1.5,.42);
 float r=.023+.118*hash(vec2(j,6));
 vec2 delta=q-site;
 if(dot(delta,delta)>1.45*r*r)continue;
 float d=length(delta)/r;
 c+=vec3(.65,.51,.21)*beam*sq(hash(vec2(j,3)))*(.05+.24*forest)*(1.-S(.62,1.2,d));
 }
 c+=vec3(.54,.33,.094)*beam*beam*S(.03,1.2,p.y)*(.34+.64*n(q*4.));
 c*=light*(.27+.73*S(-.69,.27,p.y));
 float grow=.5-.5*cos(t+.39);
 vec2 A=vec2(-1.,floorY(-1.)),B=vec2(.13,floorY(.13)-.018),C=vec2(.977,floorY(.977)-.014);
 float g=S(.0,.39,grow),h=S(.56,.91,grow);
 float soil=p.y-floorY(p.x);
 if(soil<.19){
 float f=fb(p*21.),gr=fb(p*94.);
 float sh=exp(-10.*abs(p.x-A.x))+g*exp(-14.*abs(p.x-B.x))+h*exp(-14.*abs(p.x-C.x));
 float top=S(-.41,.03,soil);
 vec3 dirt=mix(vec3(.008,.004,.003),vec3(.24,.113,.043),pow(f*gr*2.,3.))*(.16+top)*(.97-.82*sh);
 dirt+=vec3(.14,.22,.018)*S(.54,.69,f)*top*gr;
 paint(dirt,soil-.15*(f-.5)-.055*(gr-.5),px);
 }
 rosette(A,1.01,1.);
 
 rosette(B,.94*S(.39,.79,grow),4.);
 runner(A,B,.14+.86*g,.43,.019);
 if(h>.001)runner(B,C,h,.268,.014);
 rosette(C,.56*S(.91,1.,grow),7.);
 float ao=exp(-length((p-A)*vec2(7.,13.)))+g*exp(-length((p-B)*vec2(8.,14.)))+h*exp(-length((p-C)*vec2(10.,17.)));
 c*=1.-.84*ao;
 float front=soil+.006+.29*uOpen;
 if(front<.09){
 float f=fb(p*33.),gr=.63*n(p*112.)+.37*n(p*264.);
 vec3 dirt=vec3(.31,.16,.068)*pow(2.*gr*f,3.)*(.09+.49*S(-.34,.0,front))*(1.-.81*ao);
 paint(dirt,front-.128*(f-.5)-.048*(gr-.5),px);
 }
 if(front<.018){
 float bed=front-.037*(n(p*23.)-.5);
 if(bed<.0){
 clods(17.,bed,ao,.028+.19*S(.14,.42,-bed));
 clods(38.,bed,ao,.016+.27*S(.14,.42,-bed));
 }
 }
 c*=1.25-.31*dot(p,p);
 c=max(c,vec3(.003));
 c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
 c=sqrt(c);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
