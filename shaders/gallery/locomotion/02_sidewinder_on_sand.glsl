#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float TAU=6.2831853, W=5.7;
const vec2 travel=vec2(1.425,-5.5);
float phase;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float bell(float x){return exp2(-x*x);}
float hash(vec2 p){
 uvec2 v=uvec2(ivec2(p));
 uint h=v.x*1597334677u+v.y*3812015801u;
 h=(h^(h>>16))*2246822519u; h=(h^(h>>13))*3266489917u;
 return float(h^(h>>16))*2.3283064e-10;
}
float noise2(vec2 p){
 vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float dune(vec2 p,float n){
 vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
 float a=mod(i.x,n),b=mod(i.x+1.,n);
 return mix(mix(hash(vec2(a,i.y)),hash(vec2(b,i.y)),f.x),mix(hash(vec2(a,i.y+1.)),hash(vec2(b,i.y+1.)),f.x),f.y);
}
vec2 rot(vec2 p){return mat2(.966,-.259,.259,.966)*p;}
vec2 project(vec3 p){return vec2(p.x,p.y*.76+p.z*.65);}
float widthAt(float s){
 float b=.256-.101*bell((s-.85)*1.85)-.12*smoothstep(6.,9.15,s)-.065*smoothstep(8.5,9.1,s);
 b+=.012*sin(1.4*s);
 b=mix(.166+.17*smoothstep(-.08,.46,s)-.167*smoothstep(.46,.79,s),b,smoothstep(.62,.94,s));
 if(s<.13)b*=sqrt(max(0.,1.-sq((s-.13)/.13)));
 if(s>9.08)b=(.076+.012*cos(76.*(s-9.12)))*(1.-.7*smoothstep(9.25,9.52,s));
 return b;
}
vec3 spine(float s){
 float t=fract(s/W-phase+.5)-.5;
 float d=abs(t),m=min(d,.5-d);
 float u=max(0.,m-.085)/.165;
 float y=sign(t)*5.5*(m-.0825*u*u);
 float dx=1.425*(m-.25*u*u*(1.35-.35*u));
 // reverse longitudinal correction after each bend
 dx*=sign(t)*sign(.25-d);
 float z=.87*widthAt(clamp(s,.19,9.08))+(.39+.23*uOpen)*smoothstep(.125,.414,.5-d)+.13*smoothstep(8.5,9.3,s);
 return vec3(rot(vec2(4.74-s+dx,y)),z);
}
vec3 aces(vec3 x){return clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.);}
void main(){
 phase=fract(fract(uTime/3.)+.892);
 vec3 L=normalize(uLightMode==2?vec3(1.,.24,.24):uLightMode==3?vec3(.15,1.,.39):vec3(-.52,.85,.48));
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec2 p=uv*8.32;
 if(uCamMode==1)p=uv*2.68+project(spine(.35)) -vec2(.54,0.);
 vec2 ground=p/vec2(1.,.76);
 vec2 V=rot(travel);
 vec2 g=vec2(dot(ground,V),dot(ground,vec2(-V.y,V.x)))/dot(V,V)+vec2(phase,0.);
 float large=dune(g*3.,3.),mid=dune(g*13.,13.),fine=dune(g*75.,75.);
 float ripple=TAU*(g.x*4.+g.y*1.85+large*.67+.054*mid);
 float h=.029*sin(ripple)+.008*sin(2.*ripple+.6)+.19*large+.016*mid+.003*fine;
 // Past stamps lie on the continuation of the no-slip part of each wave.
 vec2 local=vec2(dot(ground,rot(vec2(1,0))),dot(ground,rot(vec2(0,1))));
 float along=4.74-local.x;
 float line=along+.77727*local.y;
 float crossTrack=W*(fract(line/W-phase)-.5)*.79+.042*(fine-.5);
 float trail=smoothstep(-.51,-.24,local.y)*(1.-smoothstep(8.3,9.62,line-1.03636*local.y))*smoothstep(-.34,.22,line-1.03636*local.y);
 float furrow=abs(crossTrack);
 float bank=furrow-(.19+.075*mid-.083*smoothstep(6.,9.,line-1.03636*local.y));
 h+=trail*(.012*bell(bank*13.)-.028*bell(furrow*6.))*(.22+.94*mid+.34*fine);
 // Wind-sorted chips of basalt and quartz, with localized lee shadows.
 vec2 tile=g*31.,id=floor(tile);
 id.x=mod(id.x,31.);
 float rare=hash(id+97.);
 vec2 chip=fract(tile)-.5+.31*(vec2(hash(id+13.),hash(id-12.))-.5);
 vec2 peb=vec2(V.x*chip.x-V.y*chip.y,V.y*chip.x+V.x*chip.y)/length(V);
 float size=.045+.18*hash(id-87.);
 float rr=length(peb*vec2(.9,1.23))/size+.32*(fine-.5);
 float stone=smoothstep(.87,.99,rare)*smoothstep(.28,.75,mid)*.68;
 h+=stone*.092*size*max(0.,1.-rr*rr);
 float px=(uCamMode==1?2.68:8.32)/uResolution.y;
 vec3 sandN=normalize(vec3(-dFdx(h),-.76*dFdy(h),px));
 float focus=1.-smoothstep(1.,4.5,abs(p.y+1.15));
 float grain=dune(g*390.,390.)-.5;
 float grit=dune(g*198.,198.);
 float rock=smoothstep(.72,.96,dune(g*42.,42.)+.12*(fine-.5));
 float dust=dune(g*850.,850.)-.5;
 float best=100.,shadow=100.,ao=100.,s=0.,press=0.;
 vec2 delta=vec2(0),tangent=vec2(1,0);
 // Bound the sweep in the unrotated frame, including the projected penumbra.
 float reach=dot(L.xy,rot(vec2(1,0)))/L.z;
 int lo=max(0,int(floor((along-1.62-max(0.,reach)*1.42)/.119)));
 int hi=min(80,int(ceil((along+1.62-min(0.,reach)*1.42)/.119)));
 if(local.y>2.4 || local.y< -4.8)hi=0;
 vec3 a=spine(float(lo)*.119);
 float ra=widthAt(float(lo)*.119);
 for(int i=lo+1;i<=hi;i++){
  float end=float(i)*.119;
  vec3 b=spine(end);
  float rb=widthAt(end);
  vec2 v=project(b-a),q=p-project(a);
  float f=sat(dot(q,v)/dot(v,v)); vec2 e=q-v*f;
  float dd=dot(e,e);
  if(dd<best){best=dd;s=end-.119*(1.-f);delta=e;tangent=v;}
  vec2 w=b.xy-a.xy,r=ground-a.xy;
  float k=sat(dot(r,w)/dot(w,w));
  float z=mix(a.z,b.z,k),rad=mix(ra,rb,k);
  float dist=length(r-w*k);
  ao=min(ao,length(vec2(dist,z))-rad);
  press=max(press,(1.-smoothstep(.02,.15,z-.9*rad))*bell((dist-rad)*21.));
  vec2 l=L.xy/L.z;
  r+=a.z*l; w-=(b.z-a.z)*l;
  k=sat(dot(r,w)/max(.00001,dot(w,w)));
  vec2 miss=r-w*k;
  float sh=(sqrt(max(0.,dot(miss,miss)-sq(dot(miss,L.xy))))-mix(ra,rb,k))/(.032+.13*mix(a.z,b.z,k));
  shadow=min(shadow,sh);
  a=b;ra=rb;
 }
 float vis=smoothstep(-1.,1.,shadow+.28*grain);
 vec3 sky=vec3(.126,.145,.185),sun=vec3(1.44,.97,.52);
 float diffuse=max(.0,dot(sandN,L)+focus*(.135*grain+.105*dust+.12*(grit-.5)));
 vec3 sand=mix(vec3(.51,.295,.151),vec3(.91,.66,.40),.55*mid+.45*large);
 sand*=1.+(.28*(fine-.5)+focus*(.25*grain+.21*dust+.29*(grit-.5)))-.23*rock;
 sand*=1.-stone*(.36*bell(length(peb+.86*size*L.xy)/size)+(.69-.57*hash(id-72.))*(1.-smoothstep(.71,1.19,rr)));
 sand*=1.-.81*exp(-max(0.,ao)*5.)+.23*press;
 vec3 col=sand*(sky+sun*vis*diffuse);
 // Refine the axial coordinate across segment joins for continuous scale rows.
 if(best<.145 && s>.01 && s<9.5){
  vec2 dir=project(spine(s+.018)-spine(s-.018));
  s=clamp(s+.036*dot(p-project(spine(s)),dir)/max(.00001,dot(dir,dir)),0.,9.52);
  delta=p-project(spine(s));best=dot(delta,delta);tangent=dir;
 }
 float radius=widthAt(s);
 float side=sign(dot(delta,vec2(tangent.y,-tangent.x)));
 float x=side*sqrt(best)/max(.001,radius);
 if(radius>0. && sqrt(best)<radius+px){
  vec2 T=normalize(project(spine(s+.014)-spine(s-.014)));
  vec2 B=vec2(T.y,-T.x);
  float depth=sqrt(max(0.,1.-x*x));
  float ang=asin(clamp(x,-1.,1.))-.71*B.y;
  vec2 st=vec2(s*19.,ang*4.75);
  st+=.32*vec2(noise2(st*.63),noise2(st*.52+9.));
  vec2 cell=floor(st);st.x+=.5*mod(cell.y,2.);
  cell=floor(st);
  vec2 sc=fract(st)-.5;
  float seed=hash(cell),mottle=noise2(vec2(s*8.,ang*2.));
  float a=abs(ang);
  float band=s*3.84+.17*sin(7.*s)+.32*mottle+.17*noise2(st*.39);
  float blotch=abs(fract(band)-.5)*1.75+.67*a+.44*seed-.48*mottle;
  float ink=1.-smoothstep(.59,.75,blotch);
  ink=max(ink,smoothstep(.56,.73,mottle+.23*seed)*smoothstep(.59,1.1,a));
  vec3 skin=mix(vec3(.86,.65,.406),vec3(.22,.102,.046),ink);
  skin*=1.-.64*bell((blotch-.61)*10.)+.28*bell((blotch-.8)*10.);
  skin=mix(skin,vec3(.88,.69,.45),smoothstep(1.42,1.92,a));
  if(s>8.5)skin=mix(skin,vec3(.055,.025,.014),smoothstep(.1,.35,cos(s*38.)));
  if(s>9.08)skin=vec3(.47,.275,.105)*(.7+.35*cos(76.*(s-9.12)));
  float eye=0.,glint=0.,brow=0.;
  if(s<.88){
   float bar=abs(abs(ang)-.87-.94*(s-.29));
   skin=mix(vec3(.72,.46,.25),vec3(.115,.052,.023),smoothstep(.22,.33,s)*(1.-smoothstep(.1,.22,bar))*(1.-smoothstep(.56,.8,s)));
   skin*=1.-.8*bell((abs(ang)-1.67+.23*s)*36.)*(1.-smoothstep(.44,.67,s));
   vec2 E=vec2(s-.278,(abs(ang)-.88)*.24);
   eye=length(E);
   skin*=1.-.5*bell((a-.37)*7.)*smoothstep(.27,.58,s);
   skin*=1.-.8*bell(length(vec2(s-.085,(a-.65)*.21))*68.);
   skin*=1.+.45*bell((a-1.49+.25*s)*15.);
   brow=bell((E.y+.058)*35.)*bell((E.x+.01)*17.);
   skin*=1.-.61*brow;
   skin*=1.-.86*bell(eye*14.);
   if(eye<.047)skin=vec3(.57,.308,.075)*smoothstep(.004,.012,abs(E.x))*(1.-smoothstep(.036,.047,eye));
   glint=bell(length(E+vec2(.012,.013))*137.);
   skin*=1.-.98*bell(length(E+vec2(.117,-.038))*44.);
  }
  float keel=bell(sc.y*8.)*bell(sc.x*2.);
  float lip=smoothstep(.31,.49,abs(sc.x+.52*sc.y*sc.y));
  skin*=1.-.32*lip;
  skin*=.58+.59*seed+.36*mottle;
  skin*=.72+.28*smoothstep(.0,.15,.5-abs(sc.y)-.28*sc.x*sc.x)+.15*keel;
  vec3 N=normalize(vec3(B*x,depth)+vec3(T*(.49*sc.x)+B*(.38*sc.y+2.*keel*sc.y),0.));
  vec3 light=vec3(L.x,.76*L.y+.65*L.z,-.65*L.y+.76*L.z);
  float nl=max(0.,dot(N,light));
  float spec=pow(max(0.,dot(N,normalize(light+vec3(0,0,1)))),34.);
  vec3 body=skin*(sky*1.21+sun*nl+vec3(.125,.062,.028)*(1.-depth))+sun*spec*.21+glint;
  body+=brow*vec3(.29,.17,.07);
  col=mix(col,body,smoothstep(-.55,.55,(radius-sqrt(best))/px));
 }
 // Raised supraocular scales with a tapering tip, dark undercut and sunward ridge.
 if(dot(p-project(spine(.28)),p-project(spine(.28)))<.24){
  vec2 ax=normalize(project(spine(.34)-spine(.22)));
  vec2 by=vec2(ax.y,-ax.x);
  for(int j=-1;j<=1;j+=2){
   float sideH=float(j);
   float a0=sideH*.59+.71*by.y;
   if(abs(a0)>1.7)continue;
   vec2 base=project(spine(.28))+by*sin(a0)*widthAt(.28);
   vec2 dir=vec2(.0,.063)+ax*.04+by*sideH*.035;
   vec2 q=p-base;
   float t=clamp(dot(q,dir)/dot(dir,dir),0.,1.);
   float d=length(q-dir*t)-(.035-.03*t);
   float edge=smoothstep(-px*.65,px*.65,-d);
   float ridge=dot(q-dir*t,normalize(vec2(-dir.y,dir.x)))/(.037-.03*t);
   vec3 horn=vec3(.52,.31,.15)*(.35+.74*t+.28*clamp(ridge,-1.,1.)+.25*bell(8.*ridge)+.13*noise2(q*144.));
   col=mix(col,horn,edge);
  }
 }
 col*=1.-.91*dot(uv,uv);
 col*=mix(.5,1.18,smoothstep(-.25,.3,uv.x-.65*uv.y+.31*large));
 col=pow(aces(max(vec3(.0003),col)*1.04),vec3(.45455));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}
