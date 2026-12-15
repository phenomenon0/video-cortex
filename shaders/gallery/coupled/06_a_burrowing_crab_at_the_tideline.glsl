#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
#define S smoothstep
float sat(float x){return clamp(x,0.,1.);}

float bell(float x){return exp(-x*x);}
float hash(vec2 p){
 uvec2 a=uvec2(ivec2(p)); uint n=a.x*1597334677u+a.y*3812015801u;
 n=(n^(n>>16))*2246822519u;n=(n^(n>>13))*3266489917u;
 return float(n^(n>>16))*2.32830643654e-10;
}
float noise(vec2 p){
 vec2 k=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(k),hash(k+vec2(1,0)),f.x),mix(hash(k+vec2(0,1)),hash(k+1.),f.x),f.y);
}
float fb(vec2 p){return noise(p)*.52+noise(p*2.13)*.28+noise(p*4.51)*.14+.06*noise(p*9.2);}
vec3 V,L,R,U,P,N,Q,B;
float t,push,stroke,surge,depth,shadow,part,hue,along;
vec2 uv;
vec2 project(vec3 p){return vec2(dot(R,p),dot(U,p));}
// Tapered articulated shell sections. Solve the view chord in axial coordinates.
void bone(vec3 a,vec3 b,float r,float w,float kind,float id){
 vec3 axis=b-a;
 vec2 x=project(a),d=project(axis),q=uv-x;
 if(kind!=4.&&kind!=6.&&kind!=1.&&shadow>0.){
 vec2 sa=a.xz-a.y*L.xz/L.y,sb=b.xz-b.y*L.xz/L.y,sd=sb-sa;
 float h=sat(dot(P.xz-sa,sd)/max(.000001,dot(sd,sd)));
 float pen=.03+.19*max(0.,mix(a.y,b.y,h)-P.y);
 shadow=min(shadow,S(-pen,pen,length(P.xz-sa-h*sd)-mix(r,w,h)*1.19));
 }
 float f=sat(dot(q,d)/max(dot(d,d),.000001));
 float m=max(r,w);
 if(dot(q-d*f,q-d*f)>m*m)return;
 float len=length(axis);vec3 T=axis/len;
 vec3 o=R*uv.x+U*uv.y-a;
 float k=dot(T,V),g=dot(o,V);
 float slope=(w-r)/len;
 vec3 v=o-g*V;
 float y=dot(v,T),rr=r+y*slope;
 float A=1.-k*k*(1.+slope*slope),D=k*(y+rr*slope);
 float det=D*D-A*(dot(v,v)-y*y-rr*rr);
 float z=-100.,u=0.;
 if(det>=0.&&A>.00001){
   float l=(D+sqrt(det))/A;
   u=(y+l*k)/len;
   if(u>=0.&&u<=1.)z=l;
 }
 float cap=r*r-dot(q,q);
 if(cap>=0.&&sqrt(cap)>z){z=sqrt(cap);u=0.;}
 cap=w*w-dot(q-d,q-d);
 if(cap>=0.&&len*k+sqrt(cap)>z){z=len*k+sqrt(cap);u=1.;}
 if(z-g<=depth)return;
 vec3 n=v+V*z-T*(len*u);
 depth=z-g;N=normalize(n-T*(slope*mix(r,w,u)*S(0.,.04,min(u,1.-u))));
 part=kind;hue=id;along=u;Q=n+axis*u;
}
void crab(){
 float bob=.048*sin(2.*t+.4)-.16*surge;
 B=vec3(.14*stroke-.09,.82+bob,.26*stroke-.14);
 vec3 p=R*uv.x+U*uv.y-B;
 vec2 hole=(P.xz-B.xz+.64*L.xz/L.y)*vec2(.86,1.);
 shadow=S(.61,1.2,length(hole));
 // Outside the swept silhouette only the cast shadows can contribute.
 if(uv.y>2.17 || (uv.y< -1.46 && P.z>3.46))return;
 // Domed trapezoidal shield
 if(length(project(p))<1.42){
 float z=-dot(p,V)+1.31;
 vec3 q=vec3(0),j=q;
 for(int i=0;i<25;i++){
 q=p+V*z;j=vec3(q.x/(.93+.12*q.z),q.y/.48,q.z/.784);
 float dist=sqrt(length(j*j))-1.;
 if(dist<.002||z<depth)break;
 z-=dist*.47;
 }
 if(z>depth&&length(j*j)<1.008){
 depth=z;part=1.;Q=q;vec3 n=j*j*j/vec3(.93+.12*q.z,.48,.784);
 n.z-=.12*j.x*n.x;N=normalize(n);
 }}
 for(int i=0;i<2;i++){
 float e=i==0?-1.:1.;
 // Bound each leg fan in both the camera and projected sunlight.
 if((e*uv.x>-.37 && uv.y<1.88) ||
    (e*P.x > .22+min(0.,-1.84*e*L.x/L.y) && abs(P.z)<3.35))
 for(int l=0;l<4;l++){
 float a=float(l),ph=2.*t+a*2.8+e*1.1;
 vec3 root=B+vec3(e*.74,-.13,.4-a*.32);
 vec3 knee=B+vec3(e*(1.72+.26*sin(a*1.45)-.12*a+.11*cos(ph)),.35-.105*a+.14*sin(ph),.94-.75*a);
 vec3 foot=vec3(e*(2.63+.36*sin(a*1.6)-.17*a+.125*cos(ph)*max(0.,sin(ph))), .19*max(0.,sin(ph))-.075,1.69-a*1.18+.27*max(0.,sin(ph)));
 vec3 ankle=mix(knee,foot,.63)+vec3(.13*e,.07,-.03);
 vec3 joint=mix(knee,ankle,.46)+vec3(.04*e,.041,0);
 float r=1.-a*.095;
 bone(root,knee,.16*r,.095*r,2.,a);
 bone(knee,joint,.092*r,.129*r,2.,a+.3);
 bone(joint,ankle,.102*r,.063*r,2.,a+.6);
 bone(ankle,foot,.069*r,.009,3.,a);
 }
 if(abs(uv.x)<1.64&&uv.y>-.13){
 vec3 c=B+vec3(.596*e,.22,.704);
 vec3 eye=c+vec3(e*(.075+.04*sin(t+e)),.469-.075*surge,.013);
 bone(c,eye,.081,.068,4.,e);
 vec3 axis=normalize(eye-c);
 vec3 ov=R*uv.x+U*uv.y-eye;
 vec3 dv=V-.38*axis*dot(axis,V);
 ov-=.38*axis*dot(axis,ov);
 float z=-dot(ov,dv)/dot(dv,dv);
 vec3 nearP=ov+dv*z;
 float hit=.012-dot(nearP,nearP);
 if(hit>0.){
 z+=sqrt(hit/dot(dv,dv));
 if(z>depth){
 depth=z;Q=ov+z*dv;N=normalize(Q-.38*axis*dot(axis,Q));part=5.;hue=e;
 }}
 bone(c,c+.39*(eye-c),.117,.075,4.,e);
 bone(B+vec3(e*.21,.175,.775),B+vec3(.92*e,.195,.694),.056,.091,1.,e);
 bone(B+vec3(.11*e,-.19,.752),B+vec3(.19*e,.081,.798),.109,.076,6.,e);
 bone(B+vec3(.23*e,.1,.789),B+vec3(.32*e,.27,.969),.026,.006,6.,e);
 }
 if(abs(uv.x)>2.22 && abs(P.x)>2.06+max(0.,-sign(P.x)*L.x/L.y*1.35))continue;
 float big=i==1?1.:.68;
 float act=i==1?stroke:.5+.5*sin(t*2.);
 vec3 elbow=B+vec3(e*1.31,-.15+.16*cos(t*2.+e),.694);
 vec3 wrist=vec3(e*(.99+.37*act),.68-.238*act+.096*cos(t*2.+e)+.13*surge,1.02+.58*act);
 vec3 palm=wrist+big*vec3(-.39*e,-.046,.155);
 bone(B+vec3(.67*e,-.21,.48),elbow,.16,.155,2.,6.);
 bone(elbow,wrist,.134*big,.205*big,2.,7.);
 bone(wrist,palm,.21*big,.29*big,7.,e);
 vec3 base=palm+big*vec3(-.05*e,-.145,.032);
 vec3 tip=base+big*vec3(-.47*e,-.005,.029);
 bone(base,tip,.134*big,.034*big,8.,e);
 bone(tip,tip+big*vec3(-.053*e,.069,0),.037*big,.012,8.,e);
 if(i==1&&abs(uv.x)<.95&&uv.y<.32){
 for(int j=1;j<=4;j++){
 float f=float(j)*.18;
 vec3 tooth=mix(base,tip,f)+vec3(0,.113-.079*f,.014);
 bone(tooth,tooth+vec3(-.015,.042,.0),.029,.008,8.,e);
 }}
 vec3 mid=palm+big*vec3(-.32*e,.13+.12*(1.-act),.08);
 bone(palm+big*vec3(-.03*e,.115,.042),mid,.117*big,.083*big,8.,e);
 bone(mid,mid+big*vec3(-.192*e,-.203,.0),.085*big,.016,8.,e);
 }
}
vec2 mound;
float ridge(vec2 p){
 vec2 a=(p-mound)*vec2(1.09,1.73);
 float peak=(.14+.47*push)*(1.-(.75-.41*uOpen)*surge)*exp(-dot(a,a));
 return peak-.32*exp(-dot(p,p)*1.67)+.125*bell((length(p)-1.19)*3.1);
}
vec3 sand(vec2 p,float blur){
 // Sample the fine grains in a sloping chart on the mound.
 vec2 grainUV=p-vec2(.19,.86)*max(P.y,0.);
 float f=fb(p*2.),g=noise(grainUV*52.),b=noise(grainUV*123.);
 float grain=mix(g+b-1.,0.,blur);
 float h=ridge(p);
 float heap=S(.055,.39,h);
 blur*=1.-heap;
 float chips=0.;
 if(heap>0.)chips=fb(grainUV*11.)-.5;
 grain+=heap*(chips*1.6+.7*(g+b-1.));
 float fleck=S(.59,.82,noise(grainUV*24.)+.27*grain)*(1.-blur);
 
 vec3 n=normalize(vec3(h-ridge(p+vec2(.022,0)),.022,h-ridge(p+vec2(0,.022)))+vec3(grain,0.,(g-b)*(1.-blur))*(.011+.022*heap));
 float ao=.072+.928*S(.58,1.52,length(p-B.xz));
 ao*=1.-.69*exp(-dot((p-vec2(1.,1.18+.61*stroke))*vec2(1.9,3.),(p-vec2(1.,1.18+.61*stroke))*vec2(1.9,3.)));
 ao*=1.-.26*heap;
 // Crumbled aggregates on the pushed face
 if(heap>0.){
 vec2 k=grainUV*15.+vec2(chips,g*.18);
 float size=.11+.32*hash(floor(k));
 vec2 d=(fract(k)-.5)/size;
 float clod=heap*(1.-S(.68,1.,length(d)));
 n=normalize(n+clod*vec3(d.x,.5,d.y));
 ao*=1.-.44*clod;
 }
 
 vec3 al=mix(vec3(.165,.091,.052),vec3(.78,.54,.304),f);
 al*=max(.07,1.-.56*fleck+grain*.81+.64*(noise(grainUV*16.)-.5)*(1.-blur));
 return al*(vec3(.18,.235,.295)+vec3(1.36,.97,.6)*max(dot(n,L),0.)*shadow)*ao+
 vec3(1.,.83,.54)*pow(max(0.,dot(n,normalize(L+V))),56.)*shadow*(.18+2.*S(.32,.74,grain));
}
vec3 animal(vec3 pos){
 vec2 p=vec2(Q.x+.42*Q.z,Q.y-.91*Q.z)+hue*3.;
 if(part==1.)p=vec2(Q.x+.17*Q.y,Q.z-.65*Q.y);
 p+=.034*vec2(noise(15.*p),noise(p*13.+19.));
 float f=fb(p*9.),b=noise(p*67.),g=noise(p*147.);
 float grain=b+g-1.;
 float spot=S(.45,.66,f+grain*.15+.17*(noise(p*21.)-.5));
 if(part==5.){
 vec3 refl=reflect(-V,N);
 float sky=S(.09,.45,refl.y+.13*grain);
 float spark=pow(sat(dot(normalize(vec3(-.23,.71,.67)+.25*L),N)),205.);
 return vec3(.006,.004,.003)+sky*vec3(.054,.091,.119)+vec3(2.9,2.7,2.6)*spark+vec3(.094,.046,.021)*S(.69,.99,abs(N.x));
 }
 vec3 al=mix(vec3(.69,.335,.092),vec3(.091,.029,.009),spot);
 float gloss=.145;
 if(part==1.){
 float band=abs(Q.y-.11+.037*sin(11.*Q.x)+.012*grain);
 al*=mix(.5,1.17,S(-.2,.27,Q.y))*(1.-.55*bell(75.*band));
 al=mix(al,vec3(.92,.69,.39),.46*S(.29,.54,grain));
 }
 if(part==4.)al=mix(al,vec3(.83,.58,.32),.61);
 
 if(part==2.||part==3.)al*=.54+.52*S(.0,.125,min(along,1.-along))+.34*S(.6,.72,along);
 if(part==4.||part==6.)al*=.75;
 if(part==6.)al+=vec3(.16,.089,.033)*S(.45,.66,b);
 
 if(part>=7.){
 al=mix(al,vec3(.97,.685,.398),.41+.54*along);
 float tubercle=S(.59,.92,noise(p*42.));
 al*=.74+.24*b+.28*grain+.38*tubercle;
 gloss+=.24*tubercle;
 float dirt=(1.-S(.04,.25,pos.y-ridge(pos.xz))) * S(.36,.65,f+.3*grain);
 al=mix(al,vec3(.19,.09,.034),dirt);
 if(part==8.)al*=1.-.47*S(.64,1.,along);
 }
 N=normalize(N+vec3(b-.5,g-.5,grain)*(.32));
 float light=sat(dot(N,L)),rim=pow(1.-sat(dot(V,N)),3.);
 float ao=(.45+.55*S(.0,.45,pos.y))*(.48+.52*S(.72,1.22,length((pos-B)*vec3(1,1.47,1))));
 vec3 H=normalize(L+V);
 float spec=pow(sat(dot(H,N)),73.);
 return ao*(al*(1.+.33*grain)*(vec3(.25,.263,.29)*(.86+.45*N.y)+vec3(1.68,1.13,.64)*light)+vec3(1,.81,.55)*gloss*(spec*3.8+rim*.34)+vec3(.25,.37,.48)*gloss*S(.35,.75,reflect(-V,N).y));
}
vec3 sea(vec2 p,float edge,float blur,vec3 col){
 vec2 q=p-vec2(.12*sin(t),.68*surge);
 float a=fb(q*vec2(2.,6.)),b=fb(q*vec2(8.,16.));
 float foam=S(.32,.65,b+.55*a-.24*abs(edge));
 vec2 k=q*12.+vec2(a,b)*1.6+vec2(1.3*b,-.7*a);
 float r=length(fract(k)-.5)+.26*hash(floor(k))-.13;
 float bubbles=S(.19,.39,r+.15*(noise(k)-.5));
 bubbles=mix(bubbles,.71,S(.45,.72,noise(k*1.72)));
 foam*=mix(.33+.67*bubbles,1.,blur);
 vec3 c=mix(vec3(.008,.068,.082),vec3(.115,.354,.39),a);
 c+=vec3(1.,.83,.6)*S(.61,.84,a+.18*(b-.5))*1.6;
 c=mix(c,vec3(.87,.94,.88)*(.22+1.5*b),foam);
 c*=.39+.61*shadow;
 c*=.21+.79*S(.55,1.75,length(p-B.xz));
 return mix(col,c,S(-.06,.16,edge)*(.48+.52*S(.0,2.,edge)));
}
void main(){
 t=6.2831853*fract(uTime/3.);
 stroke=.5-.5*cos(t*2.-1.85);
 push=S(.07,.48,fract(uTime/3.))*(1.-S(.65,.96,fract(uTime/3.)));
 surge=pow(.5+.5*cos(t-4.96),2.);
 V=normalize(vec3(.34,.45,.827));R=normalize(cross(vec3(0,1,0),V));U=cross(V,R);
 L=normalize(uLightMode==2?vec3(-1,.24,.25):uLightMode==3?vec3(.35,.62,-1):vec3(-.81,.76,-.39));
 vec2 st=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 uv=st*(uCamMode==1?2.04:5.06)+vec2(-.24,uCamMode==1?.785:.51);
 vec3 o=R*uv.x+U*uv.y;
 P=o-V*o.y/V.y;
 mound=vec2(.88,1.46+.74*push+.29*surge);
 // Find the nearest crossing, even where a steep avalanche face hides the hollow.
 if(dot(P.xz,P.xz)<18.){
 if(length((P.xz-mound+vec2(.29,.51))*vec2(.91,1.))<1.94){
 vec3 stepRay=V/V.y;
 float hi=.78,lo=-.34;
 for(int j=1;j<=12;j++){
 float y=.78-.094*float(j);
 if(y<ridge(P.xz+stepRay.xz*y)){lo=y;break;}
 hi=y;
 }
 for(int j=0;j<6;j++){
 float y=.5*(lo+hi);
 if(y<ridge(P.xz+stepRay.xz*y))lo=y;else hi=y;
 }
 P+=stepRay*(.5*(hi+lo));
 float loose=S(.1,.43,P.y);
 if(loose>0.)P+=stepRay*(loose*.026*(fb(P.xz*12.)-.5));
 }else if(dot(P.xz,P.xz)<5.){
 for(int i=0;i<4;i++)P+=V*(ridge(P.xz)-P.y)*1.25;
 }
 }
 depth=dot(P,V);part=0.;hue=0.;along=0.;N=vec3(0,1,0);Q=P;
 crab();
 vec3 pos=o+depth*V;
 float blur=S(1.15,3.95,abs(depth-.65));
 vec3 col=part>0.?animal(pos):sand(P.xz,blur);
 float front=-3.12+6.71*surge-1.8*uOpen;
 // Intersect the swash sheet in world space so submerged appendages
 // share a continuous wave pattern with the water behind them.
 vec2 p=(o-V*o.y/V.y).xz;
 float edge=front-p.y+.31*p.x;
 if(edge> -4.6&&edge<4.){
 edge+=1.28*(fb(p*1.3+sin(t))-.5)+.21*(noise(p*17.+cos(t))-.5);
 }
 if(part==0.){
 float wet=S(-3.9,-.46,edge);
 col*=mix(vec3(1.),vec3(.44,.475,.54),wet);
 col+=shadow*wet*vec3(.105,.15,.18)*S(.91,1.65,length(p-B.xz))*(.24+noise(p*vec2(5.,13.)+3.*noise(p*4.)));
 }
 float surface=-1.;
 if(edge>-.07)surface=.04+.29*S(-.15,2.55,edge)+.061*(noise(p*5.+sin(t))-.5);
 if(edge>-.07 && pos.y<surface+.046){
 float immersed=S(-.045,.028,surface-pos.y);
 vec3 water=sea(p,edge,S(1.15,3.95,abs(dot(P,V)-.65)),col);
 water+=vec3(.24,.27,.26)*bell((pos.y-surface)*19.)*S(.0,.4,edge);
 col=mix(col,water,immersed);
 }
 // Warm specular streaks dissolve into defocused discs across the swash.
 if(edge>.12&&blur>.01&&pos.y<surface){
 vec2 g=uv*vec2(8.,13.)+vec2(sin(t),cos(t))*.51;
 float key=hash(floor(g));
 float disc=1.-S(.25,.39,length(fract(g)-.5));
 col+=vec3(1.6,1.27,.87)*disc*blur*S(.82,.996,key)*S(.19,.68,col.g);
 }
 col*=1.-.79*dot(st,st);
 col=max(col,vec3(.0035));
 col=pow((col*(2.51*col+.03))/(col*(2.43*col+.59)+.14),vec3(.45455));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1);
}
