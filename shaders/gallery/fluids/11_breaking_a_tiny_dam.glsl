#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;

float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float hash(vec2 p){
 vec3 v=fract(p.xyx*vec3(.1031,.103,.0973));
 v+=dot(v,v.yzx+33.33);
 return fract((v.x+v.y)*v.z);
}
float n(vec2 p){
 vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
const mat2 rot=mat2(.8,.6,-.6,.8);
float fb(vec2 p){return .52*n(p)+.27*n(rot*p*2.12)+.14*n(p*4.3)+.07*n(rot*p*9.1);}
vec2 post(int i){
 if(i==0)return vec2(-.38,-.06);
 if(i==1)return vec2(1.68,-1.48);
 if(i==2)return vec2(-2.25,-1.36);
 if(i==3)return vec2(2.03,1.15);
 return vec2(-1.83,2.21);
}
const float R=.35,H=1.36;
float front,travel,level;
vec3 light,sun,sky;
float shadow(vec2 p,float y){
 float sh=1.;
 for(int i=0;i<5;i++){
 vec2 q=post(i)-p;
 float t=clamp(dot(q,light.xz)/dot(light.xz,light.xz),0.,max(0.,H-y)/light.y);
 float d=length(q-light.xz*t)-R;
 sh*=.055+.945*smoothstep(-.02-t*.05,.02+t*.05,d);
 sh*=.35+.65*smoothstep(0.,.38,length(q)-R);
 }
 return sh;
}
vec3 stone(vec2 p){
 vec2 uv=rot*p*vec2(.43,.81);
 uv.x+=floor(uv.y)*.43;
 float f=fb(p*3.),grain=n(p*166.);
 vec2 line=.5-abs(fract(uv+.003*f)-.5);
 float seam=min(line.x,line.y*.55);
 float pits=smoothstep(.68,.92,n(p*49.)*.68+grain*.32);
 float a=.42+.5*f+.38*grain+.13*hash(floor(uv))-.53*pits;
 a*=.34+.66*smoothstep(.0004,.0045,seam+.003*(grain-.5));
 return mix(vec3(.31,.19,.105),vec3(.64,.49,.31),f)*a;
}
// depth, signed inundation, whitewater potential
vec2 obstacle;
vec3 water(vec2 p){
 vec2 flow=p-vec2(0,travel);
 float edge=front-p.y;
 float crest=0.,runup=0.,wake=0.;
 {
 vec2 q=p-obstacle;
 float fade=1.-smoothstep(.77,1.075,length(q));
 float d=length(q)-R;
 float back=max(q.y,0.);
 float delay=exp(-sq(q.x/(R+.09*back))-back*1.25)*smoothstep(-.16,.32,q.y);
 edge-=.92*delay*fade;
 float bow=exp(-max(0.,d)*6.)*(1.-smoothstep(-.32,.21,q.y));
 float wing=abs(q.x)-R-.31*back;
 float trail=exp(-abs(wing)*6.-back*.96)*smoothstep(-.12,.23,q.y);
 runup+=(.32*bow+.159*trail-.16*delay)*fade;
 wake+=(bow+1.45*trail+.63*exp(-max(0.,d)*11.))*fade;
 }
 float chop=n(rot*flow*vec2(3.4,2.1)+n(flow*2.));
 edge+=.64*(n(flow*2.)-.5)+.31*(chop-.5)+.067*(n(flow*14.)-.5);
 crest=exp(-abs(edge-.18)*3.);
 float h=(.29+.15*crest+runup+(.082+.16*crest+.16*wake)*(chop-.5)+.09*(n(flow*2.+7.)-.5));
 return vec3(max(.008,h)*(.68*smoothstep(.09,.43,edge)+.32*smoothstep(0.,.32,edge))*level,edge,crest+wake);
}
vec3 env(vec3 r){
 float streak=smoothstep(.06,.16,r.y)*(1.-smoothstep(.37,.49,r.y));
 return sky*(.48+1.6*max(0.,r.y))+vec3(3.,3.6,4.)*streak*(.15+.85*smoothstep(.05,.1,sin(9.*r.x+2.*r.z)))+sun*pow(sat(dot(r,light)),95.)*4.;
}
void main(){
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 float t=fract(uTime/3.)*3.;
 // Drawdown is shallower and faster than the incoming bore.
 front=-5.6+9.6*smoothstep(0.,1.,t/1.89)-9.6*smoothstep(1.98,3.,t);
 travel=front*.77+.83*smoothstep(1.31,2.6,t);
 level=(1.05-.95*smoothstep(1.9,2.83,t)+.95*smoothstep(2.83,3.,t))*(1.+.44*uOpen);
 light=normalize(uLightMode==2?vec3(-1,.26,-.23):uLightMode==3?vec3(.12,.48,-1):vec3(-.79,.88,-.68));
 sun=uLightMode==3?vec3(1.7,2.,2.35):vec3(1.72,1.32,.87);
 sky=vec3(.39,.63,.86);
 float c=.69,s=sqrt(1.-c*c);
 vec2 axis=vec2(.36,.93295);
 vec3 V=vec3(axis.x*c,s,axis.y*c);
 vec2 p=mat2(axis.y,-axis.x,axis.x,axis.y)*vec2(uv.x,-uv.y/s)*(uCamMode==1?1.82:4.75);
 if(uCamMode==1)p+=vec2(-.42,-.11);
 vec2 ray=V.xz/s;
 float nearest=100.;
 float floorY=0.;vec2 center=vec2(0);
 for(int i=0;i<5;i++){
 vec2 q=p-post(i);
 vec2 projected=q+ray*.33;
 float dist=dot(projected,projected);
 if(dist<nearest){nearest=dist;obstacle=post(i);}
 float b=dot(q,axis),det=R*R-dot(q,q)+b*b;
 float h=min(H,(-b+sqrt(max(0.,det)))*s/c);
 if(det>0.&&h>floorY&&length(q+ray*h)<R+.0001){floorY=h;center=post(i);}
 }
 // No fluid can reach farther than the crest plus the noise envelope.
 float limit=min((front+.51-p.y)/ray.y,(.69+.43*(1.-smoothstep(.62,1.4,nearest)))*level);
 float lo=floorY,hi=limit;
 bool wet=false;
 if(limit>floorY)for(int j=0;j<=16;j++){
 float y=mix(limit,floorY,float(j)/16.);
 if(y<water(p+ray*y).x){lo=y;wet=true;break;}
 hi=y;
 }
 if(wet)for(int j=0;j<5;j++){
 float y=.5*(lo+hi);
 if(y<water(p+ray*y).x)lo=y;else hi=y;
 }
 vec2 q=p+ray*lo;
 float sh=shadow(q,lo);
 vec3 col;
 if(wet){
 vec3 w=water(q);
 vec2 flow=q-vec2(0,travel);
 // Evaluate entrained air in a slanted chart across the near-vertical face.
 flow.y-=lo*.86;
 vec2 turbulence=flow+vec2(.075,-.042)*n(flow*8.)+.17*n(flow*3.);
 float f=fb(turbulence*vec2(11.,7.));
 float bubbles=n(turbulence*104.);
 float foam=smoothstep(.71,1.29,w.z*.98+2.15*(f-.48)+.63*(bubbles-.5)+.28*exp(-lo*19.));
 float bead=length(fract(55.*turbulence)-.5);
 foam*=1.-.58*(1.-smoothstep(.14,.29,bead))*smoothstep(.24,.68,bubbles);
 vec2 slope=vec2(water(q+vec2(.004,0)).x,water(q+vec2(0,.004)).x)-w.xx;
 vec3 N=normalize(vec3(-slope.x,.004,-slope.y)+vec3(f-.5,0.,n(turbulence*24.)-.5)*.0034);
 vec3 r=reflect(-V,N);
 float fres=.052+.948*pow(1.-sat(dot(N,V)),4.);
 vec3 tr=refract(-V,N,.75);
 vec2 base=q+tr.xz*lo/max(.31,-tr.y);
 vec3 trans=exp(-vec3(10.,4.2,2.74)*lo);
 vec3 deep=vec3(.004,.061,.084)*(.48+sh);
 col=mix(deep,stone(base)*vec3(.32,.77,.81)*(.22+sh),trans);
 float reflection=1.;
 for(int i=0;i<5;i++){
 vec2 delta=post(i)-q;
 float len=clamp(dot(delta,r.xz)/max(.001,dot(r.xz,r.xz)),0.,max(0.,H-lo)/max(.05,r.y));
 reflection*=.09+.91*smoothstep(.23,.43,length(delta-r.xz*len));
 }
 col*=.48+.52*reflection;
 col=mix(col,env(r)*(.28+.72*sh)*reflection,fres);
 col+=sun*sh*2.3*pow(sat(dot(light,r)),110.);
 col+=vec3(.015,.081,.098)*w.z*sh;
 
 col=mix(col,(sky*.39+sun*sh*(.17+.6*sat(dot(N,light))))*(.56+.84*bubbles+.5*(f-.5)),foam);
 }else if(lo>0.){
 vec2 d=q-center;
 bool top=lo==H;
 float x=length(d);
 vec2 st=top?q:vec2(atan(d.y,d.x),lo)+center*3.;
 float f=fb(st*vec2(6.,13.));
 
 float groove=top?abs(x-.285):min(abs(lo-1.25),abs(lo-.15));
 float bevel=smoothstep(.327,.35,x);
 vec3 N=top?normalize(vec3(d.x*bevel*4.,1.,d.y*bevel*4.)):normalize(vec3(d.x,.09*sin(groove*145.)*exp(-groove*45.),d.y));
 vec3 r=reflect(-V,N);
 vec3 metal=mix(vec3(.105,.055,.03),vec3(.54,.28,.092),f)*(.55+.7*n(st*185.));
 col=metal*(.17*sky+sun*sat(dot(light,N))*.85+env(r)*.43);
 col+=vec3(1.,.64,.34)*pow(sat(dot(light,r)),36.)*2.;
 if(!top){
 float stripe=dot(normalize(d),vec2(.92,.39));
 col+=vec3(.72,.44,.21)*(.4+f)*(exp(-sq((stripe+.48)*7.))+.48*exp(-sq((stripe-.83)*17.)));
 col+=vec3(.017,.081,.088)*smoothstep(.2,.68,f)*exp(-sq((lo-.49)*4.));
 }else{
 col*=.64+.36*n(vec2(420.*x,0.));
 col+=vec3(.45,.28,.12)*exp(-sq((x-.324)*145.));
 }
 col*= (.3+.7*smoothstep(.002,.012,groove))*(.21+.79*smoothstep(0.,.33,lo));
 }else{
 float foot=max(0.,length(q-obstacle)-R);
 float contact=.36+.64*smoothstep(.0,.095,foot);
 float lip=water(q-vec2(0,.084)).x;
 float damp=smoothstep(1.96,2.35,t)*(1.-smoothstep(2.53,2.99,t));
 col=stone(q)*(.29*sky+sun*.72*sh)*contact*(1.-.56*damp)*exp(-min(.94,lip*14.));
 }
 // Project small ballistic sheets of spray just ahead of the hydraulic jump.
 if(abs(front-p.y)<1.5 && lo<.48 && level>.45){
 for(int k=0;k<4;k++){
 float layer=float(k),age=fract(3.8*t+layer*.25);
 float lift=age*(1.-age)*(.89+.08*layer);
 vec2 cell=(p+ray*lift-vec2(.17*layer+age*(.07*layer-.1),front+.24*age))*vec2(21.,18.);
 vec2 id=floor(cell);
 float seed=hash(id+layer);
 vec2 offset=fract(cell)-.23-.54*vec2(seed,hash(id+8.1));
 float radius=.04+.137*sq(seed);
 float d=length(offset*vec2(1.,.83));
 float weight=(1.-smoothstep(radius*.45,radius+.058,d))*smoothstep(0.,.18,age)*(1.-smoothstep(.65,.98,age));
 weight*=exp(-abs(id.y+1.)*.49)*smoothstep(.54,.81,seed);
 weight*=smoothstep(0.,.08,lift-lo)*(.17+.83*smoothstep(.29,.74,n(id*.24+layer)));
 col=mix(col,sky*.68+sun*sh*(.6+seed),weight);
 }
 }
 col*=.88-.64*dot(uv,uv);
 col=clamp((col*(2.51*col+.03))/(col*(2.43*col+.59)+.14),0.,1.);
 col=pow(col,vec3(.454545));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}
