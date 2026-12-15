#version 300 es
precision highp float;
precision highp int;
// 997 • Dionaea
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 frag;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float hash(vec2 p){
 uvec2 a=uvec2(ivec2(p))*uvec2(1597334677u,3812015801u);
 uint n=a.x^a.y;n^=n>>16;n*=2246822519u;n^=n>>13;
 return float(n)*2.3283064e-10;
}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float field(vec2 p){return noise(p)*.55+noise(p*2.21)*.28+noise(p*4.56)*.17;}
mat2 rot(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
vec3 col,V,L,H,R,U,B,D,N,F;
bool exterior;
float depth,tm,cycle,shut,tap,reach,px;
vec2 uv;
float blur(float z){return px+.013*abs(z-.51);}
float clip01(float t,float d){return smoothstep(-d,d,t);}
vec3 rosette(vec3 bg,vec2 p,float def,float seed){
 // soft secondary traps behind the subject
 float x=p.x;
 if(abs(x)>1.56||abs(p.y)>1.47)return bg;
 float j=.13*x*x+.057*x;
 float f=sqrt(max(0.,1.-x*x));
 float y=p.y-j;
 float a=length(vec2(x,y*1.48));
 float t=atan(y*1.48,x+.00001);
 float root=1.-a;
 float rim=smoothstep(-def,def,root);
 float fire=smoothstep(.035,.34,root)*smoothstep(.01,.3,y);
 vec3 cover=mix(vec3(.082,.139,.009),vec3(.19,.025,.008),fire);
 cover*=.25+1.18*smoothstep(-.33,.85,y)+.37*noise(p*7.);
 cover+=vec3(.09,.074,.008)*bell((root-.06)/.12);
 float lower=clip01(.035+.39*f-y,.087);
 cover=mix(cover,vec3(.109,.176,.015)*(.35+.26*noise(p*6.)+.42*bell((y-.29*f)/.1)),lower);
 float u=t*5.53+seed;
 float spine=bell((fract(u)-.5)/(.068+def))*clip01(.33+.09*sin(u*4.)+root,def)*clip01(-root+.018,def);
 spine+=bell((fract(x*8.+y*2.)-.5)/(.08+def))*clip01(.54*f-y,def)*clip01(y-.31*f,def)*clip01(1.-abs(x),def);
 bg=mix(bg,vec3(.20,.181,.027),sat(spine*.48));
 return mix(bg,cover,rim*.9);
}
vec3 sky(vec2 p){
 vec2 q=rot(.41)*p;
 float b=field(q*2.5),c=field(q*4.+5.);
 vec3 a=mix(vec3(.003,.009,.008),vec3(.052,.106,.051),b*b)*(.35+c);
 for(int i=0;i<6;i++){
 float j=float(i),h=hash(vec2(48,j));
 vec2 s=rot(j*2.4)*(q-vec2(.18,-1.02));
 float v=(s.x-.29*s.y*s.y)/(.11+.17*h);
 a=mix(a,vec3(.046,.10,.012)*(.31+1.05*h+.25*bell(v*7.)),bell(v)*smoothstep(-.15,.5,s.y));
 }
 a=rosette(a,rot(.72)*(p-vec2(-1.03,-.665))*1.81,.067,2.);
 a=rosette(a,rot(-.84)*(p-vec2(1.15,.69))*1.69,.088,3.);
 a=rosette(a,rot(-.2)*(p-vec2(-.82,1.11))*1.58,.125,6.);
 for(int i=0;i<14;i++){
 float j=float(i);vec2 k=vec2(hash(vec2(j,1)),hash(vec2(j,2)))*vec2(3.,2.4)-vec2(1.5,.9);
 float r=.028+.103*hash(vec2(j,3));if(abs(p.x-k.x)>1.4*r)continue;
 a+=vec3(.46,.51,.29)*pow(hash(vec2(j,7)),4.)*(1.-smoothstep(.58,1.38,length(p-k)/r));
 }
 return a*(.38+.53*sat(p.y+.4))+.017*b*vec3(.32,.48,.41);
}
vec2 screen(vec3 p){return vec2(dot(R,p),dot(U,p));}
// Tapered segments with circular section and forward depth
void rod(vec3 a,vec3 b,float r,float e,vec3 ink){
 vec2 v=screen(b-a),p=uv-screen(a);
 float t=sat(dot(v,p)/max(1.e-9,dot(v,v)));
 vec2 w=p-t*v;float rad=mix(r,e,t);
 if(dot(w,w)>sq(rad+px*.55))return;
 float z=sqrt(max(0.,rad*rad-dot(w,w))),d=dot(V,mix(a,b,t))+z;
 if(d<depth)return;
 vec3 n=(w.x*R+w.y*U+z*V)/max(rad,px*.5);
 vec3 c=ink*(.39+1.1*sat(dot(n,L))+.45*t)+(.016+ink*.25)*pow(sat(dot(n,H)),14.);
 float alpha=sat(.5+(rad-length(w))/px);
 col=mix(col,c,alpha);if(alpha>.45)depth=d;
}
float hinge(float x){return .175*x*x+.059*x;}
float skin(float x,float r){return (.43+.41*shut)*r*(r-.785)+(.057-.046*shut)*r*x;}
vec3 leaf(float x,float r){return vec3(x,hinge(x),0)+D*r+N*skin(x,r);}
vec3 local(vec3 q){return leaf(q.x,q.z)+q.y*N;}
float residual(vec3 q){
 q.y-=hinge(q.x);
 return skin(q.x,dot(D,q))-dot(N,q);
}
float widthAt(float x,float s){
 return .785*(1.+.095*x-.044*x*x+.04*s*(1.-shut)+.02*sin(6.*x+s));
}
float spot(vec2 p){
 vec2 c=floor(p);float v=hash(c);
 return v>.925?bell(length(fract(p)-.25-.5*vec2(hash(c+4.),hash(c-2.)))*9.):0.;
}
void blade(float s){
 // Fit the hinged surface along the ray, refine its two candidate roots.
 float c=residual(B),h=residual(B+V),l=residual(B-V);
 float a=.5*(h+l)-c,b=.5*(h-l),disc=b*b-4.*a*c;
 if(disc<=0.)return;
 float q=-.5*(b+(b<0.?-1.:1.)*sqrt(disc));
 for(int i=0;i<2;i++){
 float z=i==0?q/(a+1.e-10):c/q;
 if(abs(z)>2.)continue;
 float k=.43+.41*shut,sk=.057-.046*shut;
 for(int j=0;j<3;j++){
 vec3 Q=B+V*z;float x=Q.x;Q.y-=hinge(x);
 vec3 W=V;W.y-=(.35*x+.059)*V.x;
 float r=dot(D,Q);
 float slope=(k*(2.*r-.785)+sk*x)*dot(D,W)+sk*r*V.x-dot(N,W);
 z-=(skin(x,r)-dot(N,Q))/(slope+1.e-8);
 }
 if(z<=depth||abs(z)>1.8)continue;
 vec3 P=B+z*V;
 float x=P.x;P.y-=hinge(x);
 float r=dot(D,P);
 if(abs(x)>1.04||r<-.009||abs(skin(x,r)-dot(N,P))>.003)continue;
 vec2 p=vec2(x,r);
 float m=length(vec2(x,r/widthAt(x,s)));if(m>1.068)continue;
 float rag=.009*(noise(27.*p)-.5)+.024*(noise(7.*p)-.5);
 float edge=1.-m+rag,dof=blur(z);
 if(edge < -dof)continue;
 vec3 n=N-D*(k*(2.*r-.785)+sk*x);
 n.x-=n.y*(.35*x+.059)+sk*r;
 n=normalize(n);
 bool inner=dot(n,V)>0.;if(s>0.)exterior=!inner;if(!inner)n=-n;
 float focus=bell((z-.46)*2.95);
 float stain=field(p*4.+s*17.),fine=noise(p*119.),cells=noise(p*48.);
 float rim=bell((edge-.047)*24.);
 float u=x/(1.+.66*r)+.014*noise(6.*p)+.0025*cells+.027*r*r;
 float branch=u*9.4;
 float id=floor(branch);
 float v=fract(branch)-.28-.37*hash(vec2(id,s));
 float side=abs(v);
 float veins=bell(side*14.)+.48*bell((side-.58*fract(5.*r+.51*id))*21.)*(1.-smoothstep(.15,.44,side));
 float tissue=field(vec2(43.*u,9.*r));
 float red=inner?smoothstep(.085,.292,edge+.29*(stain-.54)+.097*(tissue-.55))*smoothstep(.012,.16,r+.06*(stain-.5)):0.;
 vec3 al=mix(vec3(.179,.275,.021),vec3(.305,.021,.022),red);
 al=mix(al,vec3(.38,.118,.024),rim*(.21+.43*stain));
 float rib=sin(u*58.+1.7*stain);
 float micro=noise(p*201.);
 float glands=smoothstep(.55,.87,fine)*(.26+.74*focus);
 float dimple=(micro-.5)*focus;
 float fleck=smoothstep(.75,.94,cells)*fine;
 float root=bell((edge-.016)*35.)*(.5+.5*sin(atan(p.y/.785,p.x+.001)*36.5+.87*stain));
 al*=.31+.58*stain+.31*tissue+.23*cells-.29*glands+.19*dimple-.33*fleck;
 al+=vec3(.055,.013,.004)*smoothstep(.55,.8,stain)+vec3(.066,.065,.014)*root;
 al+=vec3(.106,.093,.018)*veins*(1.-.76*red)*(.25+stain);
 al*=1.-.34*bell((edge-.106)*72.)*(.44+.53*stain);
 n=normalize(n+vec3(.107*rib+.068*(cells-.5),0,0)+D*(.32*rim-.25*bell(edge*72.)+.124*(fine-.5)*focus+.15*dimple-.38*root));
 float diffuse=sat(dot(n,L)),trans=sat(-dot(n,L));
 float ao=(.24+.76*smoothstep(0.,.37,r))*(inner?1.-.87*shut:1.);
 if(s>0.&&inner){
 vec2 w=(p-F.xz+vec2(.025,0))/vec2(.24,.108);
 ao*=1.-.88*exp(-dot(w,w));
 w=(p-F.xz-vec2(.089,.049))/vec2(.222,.094);
 ao*=1.-.76*exp(-dot(w,w));
 }
 float caustic=bell((edge-.032)*27.)+.48*bell((edge-.11)*26.);
 float sun=.62+.38*smoothstep(-.74,.47,-.6*x+.8*r+.2*stain);
 vec3 shaded=al*(vec3(.18,.22,.22)+sun*(1.27*diffuse+vec3(1.64,.99,.53)*trans+.52*caustic))*ao;
 float sheen=pow(sat(dot(n,H)),21.);
 float dew=spot(p*24.)*focus*smoothstep(.24,.64,stain);
 vec2 place=p*11.;
 vec2 seed=floor(place);
 float wet=hash(seed+28.);
 if(wet>.948&&focus>.17&&edge>.024){
 vec2 o=(fract(place)-.5)*vec2(5.6,6.8)/(wet-.82)*.18;
 float len=length(o);
 float meniscus=clip01(1.-len,.137);
 shaded*=1.-.49*meniscus;
 shaded+=vec3(.21,.098,.042)*meniscus*sat(o.x+o.y);
 shaded+=vec3(1.,.93,.78)*focus*(1.36*bell(5.*length(o-vec2(-.36,-.34)))+.137*bell((len-.85)*12.)*sat(-o.x));
 }
 shaded+=vec3(1.,.92,.72)*ao*(.085*sheen+.012*rim+(.048*glands+.65*dew)*(.5+sheen));
 shaded+=vec3(.036,.042,.013)*rim*sun;
 if(s<0.&&edge<dof)col=sky(uv);col=mix(col,shaded,clip01(edge,dof));
 depth=z;
 }
}
void fringe(float s){
 for(int i=0;i<18;i++){
 float j=float(i),id=hash(vec2(j,s)),rand=hash(vec2(j,-s+7.));
 float a=.092+(j+.195*s+.38*(id-.5))*.174;
 float x=cos(a),r=widthAt(x,s)*sin(a);
 vec3 o=leaf(x,r),outward=D*sin(a)+vec3(x,(.35*x+.059)*x,0);
 float len=(.301+.154*rand)*(1.-.27*abs(x));
 vec3 tip=o+len*(N*(1.04+.34*(id-.5)-.61*shut)+outward*(.19+.29*rand+.73*shut+(s<0.?.45:0.)))+vec3(.16*(id-.48),0,0);
 vec3 bow=(.102+.088*rand)*outward-(.028+.061*id)*N+vec3(.097*(rand-.5),0,0);
 vec3 start=o-.021*outward;
 vec2 p=uv-screen(start),v=screen(tip-start);
 if(any(greaterThan(abs(p-.5*v),.5*abs(v)+.116)))continue;
 vec2 w=screen(bow);
 // Limit projected curvature where foreshortening folds the tangent back.
 float shrink=min(1.,.86*length(v)/max(.00001,length(w)));
 bow*=shrink;w*=shrink;
 float t=sat(dot(p,v)/max(.000001,dot(v,v)));
 for(int l=0;l<3;l++){
 vec2 tangent=v+w*(1.-2.*t);
 t=sat(t+dot(tangent,p-t*(v+(1.-t)*w))/max(.000001,dot(tangent,tangent)));
 }
 vec2 off=p-t*(v+(1.-t)*w);
 float rad=.00048+(.014+.006*rand)*(1.-t)*(.60+.65*bell(t*6.));
 if(dot(off,off)>sq(rad+.038))continue;
 float h=sqrt(max(0.,rad*rad-dot(off,off)));
 float z=dot(V,mix(start,tip,t)+t*(1.-t)*bow)+h;
 if(z<depth)continue;
 float coc=blur(z)*.75+.0007;
 vec3 normal=(R*off.x+U*off.y+V*h)/max(length(vec3(off,h)),.0001);
 float streak=noise(vec2(3.*off.x/rad,13.*t+j));
 vec3 hue=mix(vec3(.221,.282,.027),vec3(.266,.049,.012),smoothstep(.03,.61,t+id*.33-.11));
 hue*=1.-.84*smoothstep(.46,.98,t);
 vec3 lit=hue*(.48+.72*sat(dot(normal,L))+.27*sat(-dot(normal,L))+.33*streak)+.15*pow(sat(dot(normal,H)),19.);
 float alpha=clip01(rad-length(off),coc)*min(1.,rad/coc*1.75)*smoothstep(.0,.12,t+.014);
 col=mix(col,lit,alpha);
 if(alpha>.45)depth=z;
 }
}
void hair(vec2 p,float lean){
 vec3 a=leaf(p.x,p.y),b=a+N*.061+vec3(lean*.23,0,.004);
 float d=length(uv-screen(a));
 col*=1.-.56*bell(d/.017);
 rod(a,b,.008,.0033,vec3(.065,.017,.004));
 rod(b,a+N*.174+vec3(lean,0,.009),.004,.0006,vec3(.018,.007,.005));
}

vec3 O,X,Y,Z;
const float size=.865;
vec3 body(vec3 p){return O+size*(p.x*X+p.y*Y+p.z*Z);}
void shell(vec3 center,vec3 radius,float angle,int type){
 mat2 m=rot(-angle);
 vec3 q=B-body(center);
 q=vec3(dot(X,q),dot(Y,q),dot(Z,q));
 vec3 v=vec3(dot(V,X),dot(V,Y),dot(V,Z));
 q.xy=m*q.xy;v.xy=m*v.xy;
 q/=radius*size;v/=radius*size;
 float h=dot(q,v),a=dot(v,v),det=h*h-a*(dot(q,q)-1.);
 if(det<=0.)return;
 float z=(sqrt(det)-h)/a;if(z<depth)return;
 depth=z;
 vec3 st=q+z*v,n=st/radius;n.xy=n.xy*m;
 n=normalize(X*n.x+n.y*Y+n.z*Z);
 vec2 p=vec2(st.x,st.y+.44*st.z);
 float grain=noise(54.*p),flaw=noise(14.*p);
 float fiber=noise(vec2(12.,89.)*p);
 n=normalize(n+R*(grain-.5)*.13+U*(flaw-.5)*.12+Y*.1*(fiber-.5));
 float key=sat(dot(n,L)),glint=sat(dot(n,H)),fres=pow(1.-sat(dot(n,V)),3.);
 vec3 al=vec3(.013,.011,.008)*(.6+fiber);
 float polish=.32;
 float fuzz=noise(vec2(67.*p.x+18.*p.y,91.*p.y+11.*p.x)+vec2(st.z,st.z*st.z)*54.);
 float cuticle=smoothstep(.34,.68,fuzz);
 float sockets=smoothstep(.73,.89,noise(p*34.));
 if(type==1||type==2||type==4){
 float seg=st.x*15.8-st.y*1.73-.38*st.z*st.z;
 float band=type==1?1.-.9*smoothstep(.88,.992,sin(seg)):1.-.54*sq(sin(st.z*10.+st.x));
 vec3 enamel=mix(vec3(.003,.036,.047),vec3(.012,.111,.074),sat(n.y+.32));
 enamel=mix(enamel,vec3(.136,.154,.021),sq(sat(.79*n.y-.21*n.x+.06*flaw)));
 al=enamel*band*(.48+.38*grain+.31*cuticle+.16*fiber);
 al*=1.-.61*sockets;
 if(type==1)al*=.74+.22*cos(seg-1.7);
 al+=vec3(.07,.063,.043)*smoothstep(.77,.93,fuzz)*key;
 if(type==2)al*=1.-.82*bell((st.x+.19+.24*st.z*st.z)*20.);
 polish=band*(.62+.52*cuticle)*(1.-.72*sockets);
 }
 if(type==3){
 vec2 om=vec2(atan(st.z,st.x+.00001),asin(clamp(st.y,-1.,1.)))*21.;
 om.x+=.5*mod(floor(om.y),2.);
 al=mix(vec3(.026,.006,.002),vec3(.23,.029,.013),sat(.37-st.y*.65+.21*grain));
 float facet=smoothstep(.17,.54,length(fract(om)-.5));
 al*=.52+.76*facet;
 al+=vec3(.052,.041,.029)*facet*pow(sat(dot(n,normalize(V+R*.61+U*.47))),13.);
 glint=sat(glint+.02*(facet-.5));
 polish=.19+.27*grain;
 }
 float ao=.56+.44*smoothstep(-.85,.19,st.y);
 col=ao*(al*(.21+1.39*key)+vec3(.132,.147,.141)*fres*(.32+.67*key)+
 polish*(vec3(1.,.90,.69)*(1.34*pow(glint,114.)+.195*pow(glint,16.))+
 vec3(.07,.135,.18)*pow(sat(dot(n,normalize(V+R+.35*U))),37.)));
}
float line(vec2 p,vec2 a,vec2 b){
 vec2 d=b-a;return length(p-a-d*sat(dot(p-a,d)/dot(d,d)));
}
void wing(float s){
 vec3 base=body(vec3(.011,.061,s*.074));
 vec3 axis=size*(-.481*X+Z*s*(.109+.024*sin(3.*cycle+s)) +Y*(.078+.022*cos(5.*cycle)-.088*shut));
 vec3 crosswise=size*(Z*s*.084+Y*.018);
 mat2 basis=mat2(screen(axis),screen(crosswise));
 if(abs(determinant(basis))<.00025)return;
 vec2 p=inverse(basis)*(uv-screen(base));
 if(p.x<0.||p.x>1.)return;
 float z=dot(V,base+p.x*axis+p.y*crosswise);
 if(z<depth)return;
 float x=p.x;
 float broad=sqrt(max(0.,4.*x*(1.-x)))*(.31+1.12*x);
 float d=broad-abs(p.y+.19*sin(x*3.14));
 if(d<-.031)return;
 p.y*=.175;
 p.y+=.009*sin(7.*p.x)*sin(11.*p.y);
 float vein=min(line(p,vec2(0),vec2(.90,.131)),line(p,vec2(0),vec2(1.03,.017)));
 vein=min(vein,min(line(p,vec2(.05,0),vec2(.69,-.101)),line(p,vec2(.69,-.101),vec2(.827,.012))));
 vein=min(vein,line(p,vec2(.415,-.059),vec2(.41,.06)));
 vein=min(vein,line(p,vec2(.168,-.024),vec2(.562,-.226)));
 vein=min(vein,line(p,vec2(.21,.031),vec2(.627,.183)));
 vec3 sheen=.5+.5*cos(vec3(2,4,6)+p.y*19.+p.x*8.+s*2.);
 float iridescence=bell(13.*(p.y-.16*x+.109));
 vec3 film=mix(col,vec3(.15,.163,.13)+.143*sheen,.173+.14*iridescence);
 film*=.94+.115*noise(p*161.);film+=vec3(.27,.29,.23)*bell((d-.072)*44.)*.29;
 float aa=max(.0016,px*2.8);
 film=mix(film,vec3(.025,.015,.009),.71*max(1.-smoothstep(.0004,.002+aa,vein),1.-smoothstep(.004,.067,d)));
 col=mix(col,film,smoothstep(-.03,.03,d));
}
vec2 track(float t){
 t=3.*fract(t/3.);
 return vec2(-.168+.135*smoothstep(.04,.65,t)+.048*smoothstep(.8,1.28,t)-.183*smoothstep(2.24,2.96,t),.38+.019*cos(t*4.1887902));
}
void insect(){
 O=local(F);
 vec2 delta=uv-screen(O);
 if(any(greaterThan(abs(delta+vec2(.075,-.049)),vec2(.422,.349))))return;
 float yaw=-.228+.061*sin(cycle*2.);
 X=vec3(cos(yaw),0,0)+D*sin(yaw);
 Z=D*cos(yaw)-vec3(sin(yaw),0,0);Y=N;
 vec3 ink=vec3(.012,.007,.005);
 for(int j=0;j<6;j++){
 float s=j<3?-1.:1.,i=float(j%3)-1.;
 float shift=mod(float(j),2.)*.5;
 float phase=fract(tm*2.+shift);
 float stride=tm-.5*phase;
 float lift=sin(3.14159265*sat(phase/.42));
 vec2 anchor=mix(track(stride-.14),track(stride+.36),smoothstep(.0,.42,phase));
 vec3 start=body(vec3(.055*i,-.059,.037*s));
 vec3 knee=body(vec3(i*.141-.031,-.032+.032*lift,s*(.123-.02*i)));
 vec3 foot=vec3(anchor.x+.206*i-.017+.034*s,.035*lift+.002,anchor.y+s*(.15-.024*i)-.043*i);
 if(j==5){
 foot=vec3(.217+.036*tap-.072*(1.-reach),.004+.071*reach,.48);
 knee=body(vec3(.111,-.046+.045*reach,.157));
 }
 vec3 ankle=local(foot);
 vec3 toe=local(foot+vec3(.039*i-.014,.0,s*.029));
 vec3 heel=mix(knee,ankle,.75)+D*.018*s+N*.011;
 if(depth>-2.&&foot.y<.05){
 vec2 a=screen(ankle-foot.y*N);
 float shade=bell(line(uv,a,screen(toe-foot.y*N))/.009)+.39*bell(line(uv,a,screen(heel-.031*N))/.019);
 col*=1.-.83*sat(shade)*exp(-foot.y*58.);
 }
 rod(start,knee,.010,.006,ink);rod(knee,heel,.005,.0038,ink);rod(heel,ankle,.0039,.0025,ink);
 for(int l=1;l<=5;l++){
 vec3 pt=mix(knee,heel,float(l)*.159);
 rod(pt,pt+X*(i*.011)+D*s*.013-N*.007,.00115,.00007,ink);
 }
 vec3 tarsus=mix(ankle,toe,.51)+N*.003;
 rod(ankle,tarsus,.0037,.0025,ink);rod(tarsus,toe,.0026,.0013,ink);
 rod(toe,toe+X*.006+D*.004*s,.0017,.0006,ink);
 }
 shell(vec3(-.174,-.021,0),vec3(.149,.083,.096),-.115,1);
 shell(vec3(-.084,.021,0),vec3(.068,.059,.078),.16,4);
 shell(vec3(.006,0.,0),vec3(.111,.096,.093),.132,2);
 shell(vec3(.14,-.01,0),vec3(.069,.075,.085),-.21,0);
 shell(vec3(.173,-.031,0),vec3(.041,.049,.047),-.27,0);
 for(int i=0;i<2;i++){
 float s=i==0?-1.:1.;
 shell(vec3(.15,-.004,s*.034),vec3(.053,.065,.055),-.31,3);
 vec3 antenna=body(vec3(.212,.0,s*.021));
 rod(body(vec3(.192,.013,s*.015)),antenna,.007,.0046,ink);
 rod(antenna,body(vec3(.241,.034,s*.063)),.0015,.0002,ink);
 }
 rod(body(vec3(.176,-.053,0)),body(vec3(.19,-.098,0)),.011,.006,ink);
 shell(vec3(.201,-.099,0),vec3(.014,.007,.011),.11,0);
 for(int i=0;i<11;i++){
 float j=float(i),s=hash(vec2(13.,j))-.5;
 vec3 root=body(vec3(.188,-.054+.026*s,s*.076));
 rod(root,root+size*(X*.029-Y*.018+Z*.046*s),.0011,.00012,ink);
 }
 if(abs(delta.y-.037)<.175&&abs(delta.x+.081)<.202)for(int i=0;i<76;i++){
 float j=float(i),k=hash(vec2(j,43.)),a=hash(vec2(j,2.))*6.283;
 vec3 dir=cos(a)*Y+sin(a)*Z;
 vec3 P=body(vec3((k-.5)*.201,0,0))+size*dir*.094*sqrt(1.-sq((k-.5)*1.78));
 if(i>42)P=body(vec3(-.174+(k-.5)*.28,-.021,0))+size*dir*.09*sqrt(1.-sq((k-.5)*1.85));
 rod(P,P+dir*(.009+.019*hash(vec2(j,9.)))-X*.018,.00124,.0001,ink);
 }
 for(int i=0;i<2;i++){
 float s=i==0?-1.:1.;
 shell(vec3(.009,.056,s*.067),vec3(.023,.018,.023),-.18,0);
 wing(s);
 }
}
void main(){
 tm=3.*fract(uTime/3.);cycle=tm*2.0943951;
 const float touchA=.58,touchB=1.22;
 float first=bell((tm-touchA)/.095),second=bell((tm-touchB)/.092);
 tap=first+second;reach=(bell((tm-touchA)/.21)+bell((tm-touchB)/.20))*smoothstep(.0,.12,tm);
 // Sample the decaying first-touch trace at the second contact.
 float memory=exp(-(touchB-touchA)/1.15);
 float fired=step(.42,memory)*step(touchB,tm);
 shut=(1.-uOpen)*fired*smoothstep(touchB+.08,touchB+.32,tm)*(1.-smoothstep(2.13,2.92,tm));
 vec2 route=track(tm);
 F=vec3(route.x,.138-.031*shut+.006*sin(cycle*6.)-.014*tap,route.y);
 V=normalize(vec3(.51,.71,.69));R=normalize(cross(vec3(0,1,0),V));U=cross(V,R);
 L=normalize(uLightMode==2?vec3(.95,.19,.01):uLightMode==3?vec3(-.31,.33,-1.):vec3(-.61,.88,-.36));H=normalize(L+V);
 float span=uCamMode==1?.689:1.716;px=span/uResolution.y;
 uv=rot(.072)*(gl_FragCoord.xy-.5*uResolution)*px+vec2(-.109,.02);
 if(uCamMode==1)uv=uv-vec2(-.109,.02)+screen(vec3(F.x-.045,.07+.31*shut,.38-.45*shut));
 B=uv.x*R+uv.y*U;exterior=false;depth=-5.;
 // Shade the background only where it can contribute.
 col=vec3(.008);
 float side=-1.;float phi=mix(2.25,1.524,shut);
 D=vec3(0,sin(phi),cos(phi));N=-vec3(0,cos(phi),-sin(phi));
 blade(side);
 if(depth< -2.)col=sky(uv);
 // Petiole and midrib
 vec2 pet=rot(-.34)*(uv-screen(vec3(-1.,hinge(-1.),0)));
 if(pet.x<.048&&depth< -2.){
 float v=(pet.y+.61*pet.x*pet.x)/(.064-.42*pet.x);
 vec3 pigment=mix(vec3(.03,.058,.006),vec3(.241,.331,.033),.18+.31*bell(5.*v)+.23*noise(vec2(6.*pet.x,v*14.))+.17*v);
 col=mix(col,pigment,clip01(1.-abs(v),.15));
 }
 float neck=length(pet/vec2(.103,.061));
 col=mix(col,vec3(.081,.126,.017)*(.38+.32*noise(pet*54.)),1.-smoothstep(.41,1.25,neck));
 float u=clamp(uv.x/R.x,-1.,1.);
 for(int i=0;i<2;i++){
 vec2 e=screen(vec3(1.,.35*u+.059,0));
 u=clamp(u+dot(e,uv-screen(vec3(u,hinge(u),0)))/dot(e,e),-1.,1.);
 }
 vec3 hp=vec3(u,hinge(u),0);
 vec2 of=uv-screen(hp);
 float hrad=(.018-.006*u)*(.89+.21*noise(vec2(u*23.,17.)));
 float ds=length(of)/hrad;
 if(ds<1.3){
 float h=sqrt(max(.0,1.-ds*ds));
 float rib=noise(vec2(u*32.,of.y*299.));
 col=mix(col,vec3(.089,.109,.017)*(.23+.23*h+.18*rib),1.-smoothstep(.7,1.28,ds));
 depth=dot(V,hp)+hrad*h*.55;
 }
 for(int i=0;i<2;i++){
 float s=i==0?-1.:1.,a=i==0?mix(2.25,1.524,shut):mix(.015,1.50,shut);
 D=vec3(0,sin(a),cos(a));N=s*vec3(0,cos(a),-sin(a));
 if(i==1)blade(s);fringe(s);
 if(i==1&&exterior)continue;
 hair(vec2(-.52,.252),-.035);hair(vec2(.49,.222),.023);
 hair(i==0?vec2(-.08,.592):vec2(.217,.475),i==0?-.015:.106*tap);
 if(i==1)insect();
 }
 vec3 c=max(col,vec3(.002))*(1.04-.26*dot(uv,uv));
 c=max(c,vec3(.002));
 c=sqrt(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.));
 c+=(hash(gl_FragCoord.xy)-.5)*.006;
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 frag=vec4(c,1.);
}
