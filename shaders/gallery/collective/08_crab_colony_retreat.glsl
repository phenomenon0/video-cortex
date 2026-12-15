#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;

float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
mat2 R(float a){float s=sin(a),c=cos(a);return mat2(c,s,-s,c);}
float hash(vec2 p){
 uvec2 k=uvec2(ivec2(p));
 uint x=k.x*1597334677u+k.y*3812015801u;
 x=(x^(x>>16))*2246822519u;
 return float(x^(x>>13))*2.32830644e-10;
}
float noise2(vec2 p){
 vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
// Value and continuous derivative of a sand octave.
vec3 relief(vec2 p){
 vec2 i=floor(p),r=p-i,f=r*r*(3.-2.*r);
 float a=hash(i),b=hash(i+vec2(1,0)),c=hash(i+vec2(0,1)),d=hash(i+1.);
 return vec3(mix(mix(a,b,f.x),mix(c,d,f.x),f.y),6.*r*(1.-r)*vec2(mix(b-a,d-c,f.y),mix(c-a,d-b,f.x)));
}
vec2 P;
vec3 L,sun,sky,col;
float t,px,grain,bed,midBed;
vec3 lit(vec3 a,vec3 n,float gloss){
 float d=max(0.,dot(n,L));
 float s=max(0.,dot(n,normalize(L+vec3(0,0,1))));
 return a*(sky*(.6+.4*n.z)+sun*d)+gloss*sun*pow(s,37.);
}
// Local projection. Last covered primitive supplies surface material.
vec2 q,projected;
float aa,shadow,mask,shine;
vec3 albedo,normal;
void limb(vec2 a,vec2 b,float r,float endR,float h,vec3 pigment){
 vec2 v=b-a;
 float inv=1./max(.000001,dot(v,v));
 vec2 p=q-a;
 float f=sat(dot(p,v)*inv);
 vec2 delta=p-v*f;
 float radius=mix(r,endR,f)*(.82+.29*(4.*f*(1.-f)));
 float d=length(delta)-radius;
 vec2 s=p+projected*h*(endR<.007?1.-f:1.);
 float k=sat(dot(s,v)*inv);
 shadow=min(shadow,smoothstep(-.028,.021+.169*h,length(s-v*k)-mix(r,endR,k)));
 if(d<aa){
   mask=max(mask,1.-smoothstep(-aa,aa,d));
   vec2 u=delta/radius;
   normal=vec3(u,sqrt(max(0.,1.-dot(u,u))));
   albedo=pigment*(.39+.58*sin(3.14159*f)+.43*smoothstep(.69,.86,f)-.23*smoothstep(.9,.97,f));
   albedo=mix(albedo,vec3(.44,.285,.133),.79*smoothstep(.68,.78,f)*(1.-smoothstep(.81,.89,f)));
   shine=.165;
 }
}
void plate(vec2 center,vec2 size,float angle,float h,vec3 pigment,float gloss){
 mat2 m=R(angle);
 vec2 u=(q-center)*m/size;
 float d=(length(u)-1.)*size.y;
 shadow=min(shadow,smoothstep(-.04,.05+.22*h,(length((q-center+projected*h)*m/size)-1.)*size.y));
 if(d<aa){
  mask=max(mask,1.-smoothstep(-aa,aa,d));
  normal=normalize(vec3(m*(u*size.y/size),sqrt(max(.001,1.-dot(u,u)))));
  albedo=pigment;shine=gloss;
 }
}
void colony(vec2 center,float scale,float angle,float seed){
 vec2 rel=(P-center)/scale;
 if(dot(rel,rel)>8.41)return;
 mat2 m=R(angle);
 vec2 p=rel*m;
 float hand=sin(seed*7.)<-.45?-1.:1.;
 p.x*=hand;
 vec2 hole=p+vec2(1.23,.06);
 float r=length(hole*vec2(1.,1.16))+.19*(bed-.5)+.045*(grain-.5);
 if(r<1.25){
  float slope=exp(-sq((r-.75)*5.));
  float sunward=dot(m*(hole*vec2(hand,1.)),L.xy);
  col*=1.+slope*(.47+1.28*sunward)+.12*(grain-.5);
  float wall=smoothstep(.27,.66,r-.29*sunward);
  col=mix(vec3(.003,.002,.003)+wall*(col+sky*.09)*(.42-.55*sunward),col,smoothstep(.605,.68,r));
 }
 // Discarded feeding pellets, clustered on the raised bank
 if(r>.69 && r<1.63){
  vec2 grid=R(seed)*rel*5.28+vec2(midBed,bed)*vec2(.87,.36);
  vec2 cell=floor(grid);
  float id=hash(cell+seed*93.);
  vec2 v=fract(grid)-.5+.27*(vec2(hash(cell+17.),hash(cell+33.))-.5);
  float radius=.16+.18*id;
  float density=smoothstep(.69,.88,r)*(1.-smoothstep(1.06,1.63,r));
  float cover=density*smoothstep(.47,.72,id+.47*(midBed-.5));
  float edge=px*4./scale;
  col*=1.-.77*cover*(1.-smoothstep(.13,.52,length(v+.17*L.xy)));
  vec2 w=v/radius;
  vec3 pn=normalize(vec3(w,sqrt(max(.001,1.-dot(w,w)))));
  col=mix(col,lit(vec3(.41,.246,.113)*(.64+.58*grain),pn,.085),cover*(1.-smoothstep(radius-edge,radius+edge,length(v))));
 }
 float alarm=1.36+.119*(center.x+.39*center.y)+.065*sin(seed)+.14*sin(.68*center.y+1.36+.119*(center.x+.39*center.y));
 float age=mod(t-alarm+3.,3.);
 // A short sprint, a brace at the rim, then descent. The exit is slower.
 float go=smoothstep(.012,.292,age)*(1.-smoothstep(1.15+seed*.012,1.59+seed*.012,age));
 float dive=smoothstep(.22,.43,age)*(1.-smoothstep(.94+seed*.012,1.28+seed*.012,age));
 if(r>.56 && r<1.16){
   float impact=exp(-sq((age-.31)*10.))+exp(-sq((age-1.21-seed*.012)*9.));
   float scuff=impact*smoothstep(.57,.75,bed*.58+grain*.42)*exp(-sq((r-.81)*6.));
   col=mix(col,lit(vec3(.46,.28,.14),vec3(0,0,1),.2),scuff);
 }
 if(dive>=.999)return;
 float beat=6.2831853*t+seed;
 float tuck=smoothstep(.02,.94,dive);
 float factor=1.-.24*tuck;
 float travel=1.23*go;
 vec2 base=(p+vec2(travel,.06*go))/factor;
 vec2 up=vec2(0,1)*m*vec2(hand,1.);
 float heave=(.18+.017*cos(30.65*travel)+.009*sin(beat*2.))*(1.-tuck);
 vec2 body=up*heave;
 q=base-body;
 if(abs(q.y)>1.86 || abs(q.x)>1.986 || dot(q,q)>4.48)return;

 aa=px*.78/(scale*factor);
 projected=(L.xy*m*vec2(hand,1.)*.84+up*.485)*(1.-.7*tuck);
 shadow=1.;mask=0.;shine=0.;normal=vec3(0,0,1);albedo=vec3(0);
 vec3 rust=vec3(.32,.055,.019),gold=vec3(.76,.28,.054),ivory=vec3(.92,.805,.56);
 vec3 dark=vec3(.018,.013,.01);
 // Local mottling stays fixed to the body during its run.
 vec2 st=q+vec2(seed*3.,seed);
 float fleck=noise2(st*12.)*.63+noise2(st*31.)*.37;
 float pores=noise2(mat2(.8,.6,-.6,.8)*st*72.);
 float wear=noise2(st*vec2(17.,45.)+fleck);
 float stain=smoothstep(.34,.72,fleck+.19*(pores-.5));
 // Alternating tetrapods. On stance the change in local toe x
 // exactly cancels the body's lateral travel until the final fold.
 int start=q.x<0.?0:4;
 if(abs(q.x)>.29){
 for(int i=start;i<start+4;i++){
  float side=i<4?-1.:1.,j=float(i%4);
  if(q.y < min(-1.61+.54*j,-1.44+.36*j) || q.y>max(.04+.26*j,-.47+.54*j)+.16)continue;
  float cycle=fract(travel/.615+.5*mod(j+step(0.,side),2.)+.24);
  float reach=.615*(cycle-.24-smoothstep(.5,1.,cycle));
  float lift=max(0.,-sin(6.283185*cycle))*smoothstep(.0,.14,min(go,1.-go));
  float spread=sin(j*1.1);
  float offset=.09*cos(seed*7.+side*(j+1.)*3.);
  vec2 a=vec2(side*(.39+.08*spread),-.295+.176*j);
  vec2 foot=vec2(side*(1.13+.405*spread+offset)+reach,-1.19+.562*j+.076*sin(seed+j*6.9+side)) - body + up*.125*lift;
  vec2 knee=vec2(side*(.898+.29*spread+offset)+reach*.31,-.677+j*.369+.104*sin(j+seed*side))+up*(.11+.105*lift);
  vec2 ankle=mix(knee,foot,.55)+vec2(side*(.082+.033*spread),.106)+.04*up;
  vec2 wrist=mix(ankle,foot,.55)+vec2(side*.022,.066);
  foot=mix(foot,a*1.32,tuck);
  ankle=mix(ankle,a*1.44,tuck);
  knee=mix(knee,a*1.6,tuck);
  wrist=mix(wrist,a*1.39,tuck);
  vec3 leg=mix(vec3(.116,.036,.017),rust,.28+.67*stain);
  float w=.064+.019*spread;
  limb(a,knee,w,w*.61,.39,leg);
  limb(knee,ankle,w*.7,w*.51,.29,leg*1.38);
  limb(ankle,wrist,w*.54,.022,.156,leg*1.65);
  limb(wrist,foot,.024,.004,.037+.16*lift,mix(gold,dark,.42));
  float contact=exp(-dot(q-foot,q-foot)*164.)*(1.-lift);
  shadow=min(shadow,1.-contact);
  col*=1.-.61*contact*(.67+grain*.43)*(1.-tuck);
  col+=sun*.031*contact*max(0.,grain-.38);
 }
 }
 // Smaller feeding hand scoops from the substrate to the mouth
 if(q.x<.28 && q.x> -1.55 && q.y>-.35){
 float feed=smoothstep(-.72,.83,sin(2.*beat+seed))*(1.-go);
 vec2 elbow=vec2(-.8+.17*tuck,.36+.07*feed);
 vec2 palm=mix(vec2(-.26,.574),vec2(-.76,.84)-body,feed);
 vec2 dir=normalize(mix(vec2(.93,-.31),vec2(.24,.95),feed));
 vec2 crossD=vec2(-dir.y,dir.x);
 limb(vec2(-.39,.12),elbow,.091,.067,.31,rust);
 limb(elbow,palm,.064,.045,.22,mix(rust,gold,.42));
 limb(palm-.04*dir,palm+.09*dir,.066,.055,.2,ivory*.72);
 for(int k=0;k<2;k++){
  float side=float(2*k-1);
  limb(palm+.07*dir+.044*side*crossD,palm+.219*dir+.018*side*crossD,.031,.009,.15,ivory);
 }
 }
 bool male=seed!=2. && seed!=6. && seed!=9. && seed!=11.;
 vec2 elbow=vec2(.942-.19*tuck,.34+.048*cos(seed));
 limb(vec2(.41,.12),elbow,.119,.085,.32,rust);
 // Squared frontal margin, tapered rear and paired branchial lobes.
 if(abs(q.x)<.85 && abs(q.y)<.69){
 vec2 u=vec2(q.x/(.626+.26*q.y), (q.y+.025+.039*cos(q.x*6.5))/.444);
 vec2 u2=u*u;
 float d=dot(u2,u2)+.57*u2.x*u2.y+.17*(fleck-.5)+.046*(pores-.5);
 if(d<1.+aa*10.){
  mask=max(mask,1.-smoothstep(1.-aa*9.,1.+aa*9.,d));
  float furrow=abs(q.x)-.235+.17*q.y+.043*cos(8.*q.y)+.03*(wear-.5);
  float joint=exp(-sq(furrow*32.));
  float brow=q.y-.337+.039*cos(q.x*14.)+.024*(pores-.5);
  float edge=smoothstep(.62,1.,d);
  float vein=noise2(vec2(abs(q.x)*6.,q.y*11.)+seed+fleck);
  float lichen=smoothstep(.5,.642,.47*vein+.33*wear+.2*pores+.094*cos(21.*q.y+2.*fleck));
  vec3 slate=mix(vec3(.014,.018,.016),vec3(.035,.086,.092),stain);
  albedo=mix(slate,mix(vec3(.23,.206,.15),vec3(.54,.58,.49),.5+.47*sin(seed)),lichen);
  albedo*=1.-.66*joint-.28*edge;
  albedo=mix(albedo,vec3(.023,.013,.009),smoothstep(-.034,.017,brow));
  albedo+=vec3(.34,.195,.075)*exp(-sq(87.*(brow+.032)))*wear;
  vec2 tilt=u*(.43+1.77*d);
  tilt.x-=sign(q.x)*furrow*joint*17.;
  tilt.y+=.32*sin(13.*q.y+2.*abs(q.x))+.14*(vein-.5);
  normal=normalize(vec3(tilt,1.));
  shine=.084+.226*wear;
 }
 }
 shadow=min(shadow,smoothstep(.43,.84,length((q+.39*projected)*vec2(.89,1.27))));
 shadow=min(shadow,smoothstep(.12,.957,length((q+body)*vec2(.96,1.3))));
 // Mouthpieces, orbital sockets and mobile stalks
 if(q.y>-.35 && abs(q.x)<1.15){
 for(int j=0;j<2;j++){
  float side=j==0?-1.:1.;
  vec2 socket=vec2(.117*side,.36);
  vec2 eye=socket+mix(vec2(side*(.206+.035*sin(seed)),.381)+up*(.392+.018*cos(beat)),vec2(.34*side,.006),tuck);
  limb(vec2(.056*side,.332),vec2(.084*side,.474),.051,.03,.4,rust);
  limb(vec2(.077*side,.426),vec2(.193*side,.573),.011,.002,.48,ivory);
  limb(socket,eye,.034,.021,.59,vec3(.41,.29,.124));
  plate(eye,vec2(.046,.069),-.23*side,.81,vec3(.003,.005,.004),1.96);
 }
 }
 // Chela, with separately hinged dactyl and fixed, toothed finger.
 if(q.y>-.41 && q.x>-.92 && q.x<1.89){
 float activeWave=(1.-go)*smoothstep(-.68,.87,sin(beat+seed*2.));
 vec2 pivot=vec2(.836-.216*tuck,.642+.092*activeWave-.25*tuck)+up*.087*activeWave;
 if(male){
 float lift=-.104-.247*activeWave+.281*cos(3.*seed)+.31*tuck;
 mat2 arm=R(lift);
 limb(elbow,pivot,.104,.133,.37,rust);
 float size=.889+.102*cos(1.29*seed);
 vec2 c=(q-pivot)*arm/size;
 vec2 sh=(q-pivot+(.30+.145*activeWave)*projected)*arm/size;
 // Project both fingers into the sand separately from the palm.
 float sf=sat((-sh.x-.17)/.95);
 float shEnd=sh.x+clamp(-sh.x,.08,1.12);
 float shD=min(length(vec2(shEnd,sh.y+.14-.125*sf-.15*sf*sf*sf))-.116+.091*sf,
              length(vec2(shEnd,sh.y-.22-.087*sin(sf*3.14)+.084*sf*sf*sf))-.124+.11*sf);
 shD=min(shD,length((sh+vec2(.01,-.04))*vec2(.815,1.))-.315);
 shadow=min(shadow,smoothstep(-.065,.136,shD));
 float x=-c.x;
 float gape=.094+.124*activeWave+.042*cos(seed*3.);
 float f=sat((x-.17)/.95);
 float lower=-.138+.108*f+.157*f*f*f;
 float upper=.212+.075*sin(f*3.14)+gape*f-.15*f*f*f*f;
 float lowerR=.118-.101*f+.012*sin(x*59.)*smoothstep(.25,.4,x)*(1.-f);
 float upperR=.128-.103*f+.023*exp(-sq((f-.37)*17.));
 float d0=length(vec2(x-clamp(x,.11,1.12),c.y-lower))-lowerR;
 float d1=length(vec2(x-clamp(x,.16,1.12),c.y-upper))-upperR;
 float belly=(c.y-.039-.22*x)*(1.+.72*x);
 float d2=length(vec2((x-.014)*.815,belly))-.31+.019*(fleck-.5);
 float d=min(d2,min(d0,d1))+.009*(pores-.5);
 if(d<aa){
  mask=max(mask,1.-smoothstep(-aa,aa,d));
  vec2 slope=vec2(-2.04*(x-.014),belly*3.);
  float finger=d0<d1?(c.y-lower)/lowerR:(c.y-upper)/upperR;
  float blend=smoothstep(.126,.405,x);
  slope=mix(slope,vec2((d0<d1?.24:-.28)*finger,finger),blend);
  float seam=c.x+.237+.4*(c.y-.15)-.92*sq(c.y-.22)+.029*(wear-.5);
  float hinge=exp(-sq(seam*59.))*smoothstep(.11,.23,c.y);
  slope.y+=hinge*.24+.21*sin(22.*belly+3.*x)*(.7-f);
  normal=normalize(vec3(arm*slope,sqrt(max(.012,1.-dot(slope,slope)))));
  float pearl=smoothstep(-.18,.65,x+.44*c.y+.214*(wear-.5)+.15*cos(seed));
  albedo=mix(mix(rust,gold,.38+.31*stain),ivory,pearl);
  albedo*=.74+.26*wear+.24*smoothstep(.75,.84,pores)-.34*hinge;
  albedo*=1.-.41*smoothstep(.89,1.,f);
  albedo+=vec3(.08,.057,.032)*exp(-sq((belly+.087)*50.));
  shine=.23;
 }
 } else {
 vec2 tip=vec2(.6,.61+.17*activeWave);
 limb(elbow,tip,.066,.051,.22,rust);
 limb(tip,tip+vec2(-.2,.033),.071,.018,.17,ivory);
 limb(tip+vec2(0,.085),tip+vec2(-.205,.066),.044,.009,.15,ivory);
 }
 }
 shadow=mix(shadow,1.,smoothstep(1.63,1.85,max(abs(q.y),abs(q.x))));
 float visible=1.-smoothstep(.28,.78,dive)*smoothstep(.54,.65,r);
 col*=mix(1.,.29+.19*tuck,visible*(1.-shadow)*(1.-smoothstep(.68,.998,dive)));
 if(mask>0.){
  normal.xy=m*(normal.xy*vec2(hand,1.));
  float pits=smoothstep(.72,.87,pores);
  normal=normalize(normal+vec3(wear-.5,pores-.5,0)*.26);
  albedo*=1.-.51*pits;
  vec3 c=lit(albedo*(.71+.38*pores),normal,shine);
  c*=.62+.38*smoothstep(.54,.81,length(q*vec2(1,1.55)))+.29*exp(-dot(q,q)*7.);
  col=mix(col,c*(1.-.987*tuck),mask*visible*(1.-smoothstep(.95,.999,dive)));
 }
}
void main(){
 t=3.*fract(uTime/3.);
 float zoom=uCamMode==1?2.5:1.;
 px=12./(uResolution.y*zoom);
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 P=uv*12./zoom+(uCamMode==1?vec2(.54,-.68):vec2(0));
 P.y*=1.14;
 P*=1.+.026*P.y;
 float sweep=P.x+.39*P.y-8.4*(t-1.36)+9.*(1.-smoothstep(.0,.6,t))-11.*smoothstep(2.34,2.97,t)+1.5*sin(P.y*.68+t);
 float light=mix(1.,smoothstep(1.1,3.9,abs(sweep+2.8)),1.-uOpen);
 L=normalize(uLightMode==2?vec3(.94,.31,.19):uLightMode==3?vec3(-.12,.98,.35):vec3(-.74,.52,.62));
 sun=light*(uLightMode==2?vec3(2.4,1.19,.55):vec3(1.48,1.09,.73));
 sky=vec3(.155,.211,.26);
 vec2 b=P*vec2(.72,1.2);
 float broad=noise2(b*.61),mid=noise2(b*2.6);
 midBed=mid;
 bed=noise2(b*8.);
 mat2 twist=mat2(.8,.6,-.6,.8);
 vec3 granular=relief(twist*P*56.);
 float focus=1.-.54*smoothstep(2.,7.,abs(P.y));
 grain=mix(.5,granular.x,focus);
 vec3 coarse=relief(b*21.);
 float height=.42*broad+.21*mid+.16*bed+.12*coarse.x+.09*grain+.14*sin(4.*b.y+1.6*b.x+5.*broad+mid);
 float bank=height+.048*P.x-.026*P.y;
 float wet=1.-smoothstep(.276,.374,bank);
 float wave=noise2(b*vec2(2.8,11.)+.24*vec2(cos(t*6.283185),sin(t*6.283185))+broad);
 float glint=smoothstep(.68,.94,wave+.31*(grain-.5)+.26*(bed-.5));
 vec2 slope=(granular.yz*twist*4.1+coarse.yz*2.4)*focus;
 vec3 n=normalize(vec3(-slope*mix(.083,.012,wet),1.));
 vec3 sand=mix(vec3(.126,.079,.047),vec3(.463,.346,.216),sat(height+grain-.51));
 col=lit(sand*(1.-.57*wet),n,.075)+wet*(vec3(.027,.058,.071)*(.56+.87*wave)+sun*(glint*glint*.89*bed+.14)*pow(max(0.,dot(n,normalize(L+vec3(0,0,2.)))),12.));
 colony(vec2(-6.,5.28),.77,-2.71,1.);
 colony(vec2(-2.97,3.76),.99,2.56,3.);
 colony(vec2(1.76,4.86),.74,-1.8,6.);
 colony(vec2(5.52,3.62),1.08,2.48,4.);
 colony(vec2(-5.27,.14),.92,-1.32,2.);
 colony(vec2(.47,-.44),1.59,3.81,5.);
 colony(vec2(6.44,-1.59),.78,2.19,8.);
 colony(vec2(-6.1,-4.04),.94,2.62,7.);
 colony(vec2(-2.83,-3.59),.84,4.27,9.);
 colony(vec2(1.32,-4.87),.73,1.69,10.);
 colony(vec2(5.01,-4.6),.83,3.87,11.);
 float atmosphere=smoothstep(1.1,8.3,P.y);
 col=mix(col,vec3(.38,.34,.29),.088*atmosphere);
 col*=1.09-1.03*dot(uv,uv);
 col=clamp((col*(2.51*col+.03))/(col*(2.43*col+.59)+.14),0.,1.);
 col=pow(max(col,vec3(.0006)),vec3(.454545));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1);
}
