#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-18-sulfide-vents
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Deep-sea hydrothermal black-smoker chimneys on pillow basalt under ROV floodlamps.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform int uView, uLight, uDebug;
uniform float uSlide;    // lateral camera translation in metres
uniform bool uReference; // finer primary traversal for intersection checks
uniform vec3 uEye, uTarget;
out vec4 fragColor;

float sat(float x) { return clamp(x, 0., 1.); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }
float hash(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}
float n(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + 1.), f.x),
             f.y);
}
const mat2 R = mat2(.8, .6, -.6, .8);
float fb(vec2 p) {
  return .54 * n(p) + .27 * n(R * p * 2.03 + 17.) + .13 * n(p * 4.19 - 8.) + .06 * n(R * p * 8.37);
}
float ridge(vec2 p) { return 1. - abs(2. * fb(p) - 1.); }

const float UNIT = 2.0, FAR = 66.0, SLOPE = 7.0, HAZE = 24.0;
const vec3 EYE = vec3(-4.8, 4.8659048, -6.4);
const vec3 LOOK = vec3(0.2, 3.2017798, 1.2);
const vec3 CLOSE = vec3(-2.9, 3.5605185, -4.1);
const vec3 CLOOK = vec3(0.0, 2.7545671, 0.0);
const vec3 REVERSE = vec3(6.0, 5.4255805, 9.6);
const vec3 RLOOK = vec3(-0.2, 5.8901906, 0.6);
const vec3 SUN = vec3(-0.62, 0.62, -0.49);

vec3 aces(vec3 x) {
  const mat3 m1 = mat3(.59719, .07600, .02840, .35458, .90834, .13383, .04823, .01566, .83777);
  const mat3 m2 = mat3(1.60475, -.10208, -.00327, -.53108, 1.10813, -.07276, -.07367, -.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + .0245786) - .000090537;
  vec3 b = v * (.983729 * v + .4329510) + .238081;
  return clamp(m2 * (a / b), 0., 1.);
}
uniform float uTime;
uniform int uCamMode,uLightMode;
float noise3(vec3 p){
 vec3 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 vec2 a=i.xz+i.y*vec2(37,17),b=a+vec2(37,17);
 return mix(mix(mix(hash(a),hash(a+vec2(1,0)),f.x),mix(hash(a+vec2(0,1)),hash(a+1.),f.x),f.z),
 mix(mix(hash(b),hash(b+vec2(1,0)),f.x),mix(hash(b+vec2(0,1)),hash(b+1.),f.x),f.z),f.y);
}
float joinRock(float a,float b,float k){
 return min(a,b)-.25*k*sq(max(0.,1.-abs(a-b)/k));
}
float stack(vec3 p,vec2 top,float h,float r,vec2 lean){
 float y=h-p.y+.104*(noise3(p*vec3(6.,.9,6.))-.5);
 vec2 q=p.xz-top+lean*max(0.,y);
 float s=length(q);
 if(s>r+.6+max(0.,y)*(.051+.022*y))return max(-y,s-r-.1-max(0.,y)*(.051+.022*y));
 float lobe=noise3(vec3(q*6.+top, p.y*1.14));
 float wall=s-r-(.051+.022*y)*max(0.,y)-.125*(lobe-.5)*smoothstep(.04,.64,y);
 return max(max(wall,-y),min(r*.48-s,.65-y));
}
float bed(vec2 p){ return .14+.7*fb(p*.29)+.18*fb(p*1.3)+.55*exp(-.2*dot(p,p))
 +1.78*smoothstep(2.,8.,p.x)*ridge(p*.44)+2.8*smoothstep(6.,15.,p.y)*fb(p*.23);}
float pillows(vec3 p){
 vec2 q=R*p.xz*vec2(.88,1.32);
 float run=n(q*.52);
 q+=vec2(.27,.42)*n(q*1.36)+vec2(.93,-.43)*run;
 float fractures=noise3(p*5.4);
 float crack=1.-smoothstep(.0,.085,abs(noise3(p*2.7+.35*fractures)-.47));
 float d=2.;
 for(int j=-1;j<2;j++)for(int i=-1;i<2;i++){
  vec2 id=floor(q)+vec2(i,j);
  float k=hash(id);
  vec2 a=id+.5+.46*(vec2(hash(id+26.),hash(id-31.))-.5);
  vec2 x=transpose(R)*(a/vec2(.88,1.32));
  float r=.19+.64*k;
  vec2 delta=q-a;
  delta.x+=delta.y*(hash(id-16.)-.5)*.68;
  float pool=smoothstep(.27,.71,run);
  float depth=p.y-.35-.43*exp(-.2*dot(x,x))-.22*pool;
  float ell=length(vec3(delta*vec2(1.08,.92),depth*mix(1.12,1.96,k)));
  float shear=dot(delta,vec2(.54,-.38))+depth*1.3;
  d=min(d,max(ell-r,shear-r*.85)-.12*pool);
 }
 return d+.13*(fractures-.5)+.07*crack*smoothstep(.22,.61,run)+.037*(noise3(p*19.)-.5);
}
// Slumped fragments along the apron, in small pockets between lava lobes.
float talus(vec3 p){
 vec2 q=R*p.xz*4.2;
 float d=1.;
 for(int j=0;j<2;j++)for(int i=0;i<2;i++){
  vec2 id=floor(q-.5)+vec2(i,j);
  float k=hash(id+37.)*smoothstep(.32,.71,n(id*.28));
  vec2 a=id+.5+.74*(vec2(hash(id+15.),hash(id-63.))-.5);
  vec2 x=transpose(R)*a/4.2;
  float h=.53+.46*exp(-.2*dot(x,x))+.107*hash(id+78.);
  vec3 b=vec3(q.x-a.x,(p.y-h)*4.2,q.y-a.y);
  float turn=6.28*hash(id+4.);
  b.xz=mat2(cos(turn),sin(turn),-sin(turn),cos(turn))*b.xz;
  b.y+=dot(b.xz,vec2(hash(id+7.)-.5,hash(id+32.)-.5));
  b.y=max(b.y,.31*b.y);
  b.x+=.48*b.y;
  b.z*=1.1+.83*hash(id-5.);
  b.y*=.88+hash(id+49.);
  float r=.013+.46*k;
  if(k<.24)continue;
  float facet=max(max(abs(b.x),abs(b.z)),abs(b.y));
  d=min(d,max(max(facet,length(b)*.82),dot(b,vec3(-.86,.49,.59)))-r);
 }
 return d/4.2;
}
// Laterally spreading crust where seepage ponds beneath ledges.
float ledge(vec3 p,vec3 center,vec2 radius,float depth){
 vec3 q=p-center;
 q.y+=.044*(noise3(p*3.7)-.5)+.05*q.x;
 float l=length(q.xz/radius);
 return max((l-1.)*min(radius.x,radius.y),max(q.y,-q.y-depth*(1.24-.96*l)))-.016;
}
// Vestimentiferan tubes rooted in the apron. Fan coordinates expand away from the seep.
float colony(vec3 p,vec2 center,vec2 extent,out float tissue){
 float y=p.y-.61;
 vec2 q=p.xz-center;
 q.x-=.081*y*y*sign(center.x)+.024*sin(3.*y+center.x)+.074*y*sin(q.y*5.+q.x*2.);
 q+=.034*vec2(sin(5.*y+4.*q.x+3.*q.y),cos(4.*y+3.*q.y));
 q.y+=.16*y;
 q/=1.+.62*max(y,0.);
 q*=14.;
 float d=1.;tissue=0.;
 for(int j=0;j<2;j++)for(int i=0;i<2;i++){
  vec2 id=floor(q-.5)+vec2(i,j);
  float k=hash(id+center*15.);
  vec2 root=id+.5+.55*(vec2(hash(id-9.),hash(id+12.))-.5);
  float edge=length(root/(14.*extent));
  float patchiness=n(id*.26+center);
  edge+=.27*(.54-patchiness);
  float h=(center.x<0.?.9:1.)*(.63+.83*k)*(.65+.51*patchiness)*(1.-smoothstep(.26,1.06,edge)*.52);
  if(edge>1.||k<.39-.27*patchiness)continue;
  vec2 r=q-root-.195*sin(y*vec2(5.,4.)+id);
  float a=.009+.007*k;
  float g=(y-h)/(.125*k);
  float dist=max(length(r)*(.071+.035*y)-a*(.83+.30*exp(-sq((g+.47)*3.))-.64*smoothstep(-.4,0.,g))+.0004*sin(y*183.),y-h);
  if(dist<d){d=dist;tissue=2.+max(-2.,g)-(hash(id+37.)<.24?1.2:0.);}
 }
 return d;
}
float field(vec3 p,out float mineral){
 float floorD=p.y-bed(p.xz);
 if(floorD<1.)floorD=min(floorD,pillows(p));
 if(p.y<1.72 && length(p.xz)<4.4)floorD=min(floorD,max(talus(p),length(p.xz)-3.28+.63*n(p.xz)));
 vec3 unwarped=p;
 if(p.y<5.15){
  vec3 w=p*vec3(4.7,7.,4.7);
  p+=.069*(vec3(noise3(w),noise3(w+17.),noise3(w-32.))-.5);
  p+=.023*(vec3(noise3(p*15.),noise3(p*16.+9.),noise3(p*14.+12.))-.5);
 }
 float d=max(length(p.xz)-2.6,p.y-5.1);
 if(d<.55){
 d=stack(p,vec2(0),4.8,.22,vec2(-.05,.04));
 d=joinRock(d,stack(p,vec2(-.76,.14),3.47,.12,vec2(-.16,.06)),.23);
 d=joinRock(d,stack(p,vec2(.91,-.22),3.04,.32,vec2(.17,-.13)),.34);
 d=joinRock(d,stack(p,vec2(-.52,-.39),3.18,.125,vec2(-.05,-.02)),.115);
 d=joinRock(d,stack(p,vec2(.41,-.26),4.22,.102,vec2(.06,-.08)),.08);
 d=joinRock(d,stack(p,vec2(1.28,.08),3.68,.102,vec2(.21,.1)),.15);
 d=joinRock(d,stack(p,vec2(.74,-.73),2.35,.14,vec2(.14,-.28)),.13);
 d=joinRock(d,ledge(p,vec3(.23,3.61,-.21),vec2(.52,.35),.23),.068);
 d=joinRock(d,ledge(p,vec3(-.19,3.76,-.16),vec2(.32,.26),.16),.052);
 d=joinRock(d,ledge(p,vec3(.91,2.74,-.21),vec2(.66,.46),.42),.13);
 d=joinRock(d,ledge(p,vec3(1.05,2.51,-.18),vec2(.75,.53),.31),.08);
 d=joinRock(d,ledge(p,vec3(-.35,2.08,-.41),vec2(.66,.57),.42),.19);
 }
 d=min(d,stack(p,vec2(6.55,5.9),4.24,.19,vec2(.16,-.04)));
 if(length(p.xz-vec2(6.4,5.9))<4.){
  d=joinRock(d,stack(p,vec2(6.26,5.98),3.8,.23,vec2(-.03,.11)),.19);
  d=joinRock(d,stack(p,vec2(6.95,5.73),2.55,.44,vec2(.17,-.1)),.24);
  d=joinRock(d,stack(p,vec2(5.14,6.15),2.49,.31,vec2(-.21,.23)),.26);
 }
 d=min(d,max(length((p.xz-vec2(-7.7,6.6))*vec2(.35,.63))-1.27,p.y-2.1-1.12*fb(p.xz*.72)+.16*p.z+.31*(p.x+5.)-.55));
 if(d<.48){
  float shell=noise3(p*vec3(3.,8.,3.)+noise3(p*2.)*.58);
  float flange=smoothstep(.37,.79,shell)*smoothstep(.28,.68,noise3(p*2.3));
  float buds=noise3(p*vec3(23.,31.,23.));
  d-=.041*flange+.017*smoothstep(.38,.8,buds)*smoothstep(.31,.67,shell);
 }
 mineral=smoothstep(-.19,.19,floorD-d);
 p=unwarped;
 float solid=joinRock(floorD,d,.32);
 if(p.y<2.55 && p.z<.75 && p.z> -2.85 && abs(p.x)<3.65){
  float g;
  float tube=colony(p,vec2(1.55,-.99),vec2(.62,.32),g);
  if(tube<solid){solid=tube;mineral=10.+g;}
  tube=colony(p,vec2(-1.11,-.88),vec2(.23,.29),g);
  if(tube<solid){solid=tube;mineral=10.+g;}
 }
 return solid;
}
float scene(vec3 p){float m;return field(p,m);}
vec3 norm(vec3 p,float e){
 const vec2 k=vec2(1,-1);
 return normalize(k.xyy*scene(p+k.xyy*e)+k.yyx*scene(p+k.yyx*e)+k.yxy*scene(p+k.yxy*e)+k.xxx*scene(p+k.xxx*e));
}
// Two advected volumes trade weight with zero velocity of the blend at wrap.
float jet(vec3 p,float t){
 p.y-=t*1.93;
 float a=noise3(p*4.95);
 float b=noise3(p*10.9+a*2.6);
 return .49*a+.33*b+.18*noise3(p*24.+b*2.);
}
vec3 plume(vec3 c,vec3 eye,vec3 v,vec3 src,float stop,float phase,float size){
 vec3 o=eye-src;
 vec2 flow=vec2(.34,.06);
 vec2 k=v.xz-v.y*flow;
 float mid=-dot(o.xz-o.y*flow,k)/max(.01,dot(k,k));
 float h=o.y+v.y*mid;
 float span=min(6.,(.37+1.08*max(0.,h))/max(.48,length(k)));
 float start=max(.0,mid-span),end=min(stop,mid+span);
 if(end<=start||max(o.y+v.y*start,o.y+v.y*end)<-.12)return c;
 float tr=1.;vec3 fog=vec3(0);
 float ds=(end-start)/96.;
 for(int i=0;i<96;i++){
  vec3 p=o+v*(start+(float(i)+.5)*ds);
  float y=p.y;
  if(y<-.12)continue;
  float w=size*(.067+.34*max(0.,y));
  vec2 q=p.xz-flow*max(y,0.);
  float wave=6.2831853*phase-3.3*log(1.+y)+src.x;
  q+=w*.21*vec2(sin(wave),cos(2.*wave))*smoothstep(.0,.65,y);
  float r=length(q)/w;
  if(r>2.45)continue;
  vec3 coord=vec3(p.x-flow.x*y,y,p.z-flow.y*y)*size+src;
  float a=mix(jet(coord,phase),jet(coord,phase-1.),smoothstep(0.,1.,phase));
  float core=1.-smoothstep(.1,1.32,r);
  a=.5+(a-.5)*1.65;
  float edge=smoothstep(.02,.39,y);
  float rho=smoothstep(.38,.69,mix(.50,a,.19+.81*edge)+.36*core-.193*r)*min(52.,5./w);
  float ex=exp(-rho*ds);
  vec3 tint=mix(vec3(.005,.009,.014),vec3(.21,.29,.33),
     smoothstep(.29,1.61,r)*(.13+.87*sat(.45-q.x/w))*(.25+.75*a)*(.32+.68*edge));
  fog+=tr*tint*(1.-ex);tr*=ex;
  if(tr<.02)break;
 }
 return mix(c,fog+tr*c,1.-.81*smoothstep(6.,14.,mid));
}
vec3 render(vec2 fc){
 vec3 eye=vec3(-.56,4.07,-6.43),look=vec3(.87,3.19,0.);
 if(uView==1||uCamMode==1){eye=vec3(-.64,5.42,-2.28);look=vec3(-.18,4.34,0);}
 if(uView==2){eye=vec3(7.9,5.72,5.2);look=vec3(0,3,0);}
 if(length(uEye-uTarget)>.001){eye=uEye;look=uTarget;}
 vec3 f=normalize(look-eye),right=normalize(cross(abs(f.y)>.999?vec3(0,0,1):vec3(0,1,0),f)),up=cross(f,right);
 eye+=right*uSlide;
 vec2 uv=(fc-.5*uResolution)/uResolution.y;
 vec3 v=normalize(f+uv.x*right+uv.y*up);
 vec3 lamp=eye+up*2.4-right*3.35+f*min(3.1,.46*length(look-eye));
 if(uLight==1)lamp=eye+up*4.;
 if(uLight==2||uLightMode==2)lamp=look+right*5.+up*1.;
 if(uLightMode==3)lamp=look+f*3.+up*4.;
 float t=0.,last=0.;int steps=0;bool hit=false;
 for(int i=0;i<360;i++){
  vec3 a=eye+t*v;steps=i;
  if(t>30.||(a.y>6.&&v.y>0.))break;
  float d=scene(a);
  if(a.y<2.36&&abs(a.x)<3.2&&abs(a.z)<2.65)d*=.74;
  if(a.y>2.48&&a.y<4.&&length(a.xz)<4.2) d=min(d,a.y-2.38);
  if(d<.00045*max(1.,t)){hit=true;break;}
  last=t;t+=d*(uReference?.28:.46);
 }
 vec3 water=vec3(.014,.116,.174)*(.13+.87*exp(-dot(uv+vec2(.19,-.21),uv+vec2(.19,-.21))*3.8));
 vec3 c=water;
 if(hit){
  if(scene(eye+t*v)<0.)for(int i=0;i<5;i++){float m=.5*(last+t);if(scene(eye+m*v)>0.)last=m;else t=m;}
  vec3 p=eye+t*v;
  float px=t/uResolution.y;
  vec3 N=norm(p,p.y<2.3&&abs(p.x)<3.?max(.0013,px*.28):max(.003,px*.85));
  float ore;field(p,ore);float worm=ore;ore=min(1.,ore);
  float a=noise3(p*5.),b=noise3(p*23.);
  float older=1.-smoothstep(2.2,4.8,p.y+.45*a);
  float weep=noise3(p*vec3(9.,1.6,9.)+a*.8);
  float oxide=ore*smoothstep(.41,.82,.32*a+.42*weep+.26*older);
  vec3 rock=mix(vec3(.049,.061,.068),vec3(.37,.126,.038),oxide);
  float bore=length(p.xz)-.105;
  float crown=smoothstep(4.35,4.82,p.y+.2*(weep-.5)+.06*b)*(1.-smoothstep(.24,.48,length(p.xz)));
  rock=mix(rock,vec3(.013,.016,.022),crown*(1.-smoothstep(.0,.04,bore)));
  // Fine broken sulphide crystals, suppressed below a projected pixel.
  vec3 micro=p*237.+b;
  float resolve=1.-smoothstep(.0025,.0072,px);
  vec3 facets=vec3(noise3(micro),noise3(micro+19.),noise3(micro-47.))-.5;
  float pits=smoothstep(.13,.41,facets.x)*resolve*ore;
  rock*=1.-.58*pits;
  float fleck=noise3(p*92.+b);
  float veins=abs(noise3(p*vec3(9.,37.,9.)+a*2.)-.5);
  float fresh=ore*smoothstep(.31,.66,weep)*smoothstep(.35,.65,b)*smoothstep(.32,.68,a)*(1.-smoothstep(.02,.15,veins));
  rock=mix(rock,vec3(.62,.42,.16),fresh*.32);

  float crystals=noise3(p*48.)*.58+.42*b;
  float rind=ore*smoothstep(.46,.79,.29*crystals+.17*weep+.29*N.y+.42*crown)*smoothstep(-.01,.061,bore);
  rock=mix(rock,vec3(.69,.64,.5),rind*(1.-.3*pits));
  float silt=smoothstep(.43,.89,N.y)*smoothstep(.38,.72,fb(p.xz*1.4))*(1.-ore);
  rock=mix(rock,vec3(.26,.23,.18),silt*.47);
  rock*=(.45+1.02*crystals)*mix(.6+.8*fleck,1.,smoothstep(.007,.018,px));
  if(worm>2.)rock=mix(vec3(.64,.56,.44)*smoothstep(.54,1.48,p.y),vec3(.68,.026,.018),smoothstep(10.92,11.16,worm));
  vec3 grit=vec3(noise3(p*61.),noise3(p*59.+7.),noise3(p*64.+18.))-.5;
  vec3 baseN=N;
  N=normalize(N+facets*resolve*.48*ore+grit*.46*(1.-smoothstep(.008,.028,px)));
  vec3 L=normalize(lamp-p);
  float vis=1.,s=.03;
  for(int j=0;j<32;j++){
   float d=scene(p+baseN*.014+s*L);
   vis=min(vis,sat(6.*d/s));s+=max(.016,.62*d);
   if(vis<.01||s>length(lamp-p))break;
  }
  float ao=.18+.82*sat(scene(p+baseN*.32)/.32);
  float pores=sat(scene(p+N*.045)/.045);
  rock*=.53+.54*pores;
  vec3 light=(.46+.74*exp(-.14*dot(p-look,p-look)))*vec3(6.25,5.54,4.62)*vis/(1.+.029*dot(lamp-p,lamp-p));
  vec3 surf=rock*(vec3(.14,.24,.32)*ao+light*sat(dot(L,N)))+light*(.032+.14*fresh)*pow(sat(dot(N,normalize(L-v))),29.);
  if(worm>2.)surf+=rock*.22;
  vec3 fill=normalize(right*.91+up*.7-.26*f);
  surf+=rock*vec3(.62,.94,1.31)*ao*sat(dot(fill,N))*exp(-.084*dot(p-look,p-look));
  float outer=smoothstep(4.,8.,length(p.xz));
  surf+=outer*rock*vec3(.24,.57,.81)*ao*sat(dot(N,vec3(-.62,.71,-.31)));
  c=mix(water,surf,exp(-t*vec3(.145,.099,.093)));
  if(uDebug==1)return N*.5+.5;
  if(uDebug==2)return vec3(float(steps)/360.,0,t/FAR);
 }else if(uDebug!=0)return vec3(0);
 float phase=fract(uTime/3.);
 float stop=hit?t:24.;
 vec3 mainVent=vec3(0,4.8,0),farVent=vec3(6.55,4.24,5.9);
 if(dot(v,farVent-mainVent)>0.){
  c=plume(c,eye,v,farVent,stop,fract(phase+.42),.72);
  c=plume(c,eye,v,mainVent,stop,phase,1.);
 }else{
  c=plume(c,eye,v,mainVent,stop,phase,1.);
  c=plume(c,eye,v,farVent,stop,fract(phase+.42),.72);
 }
 // Slow eddies in the floodlight. Fixed depth planes in world space.
 for(int j=0;j<21;j++){
  float z=floor(eye.z*2.)+sign(v.z)*(float(j)+.5);
  float s=(z*.5-eye.z)/(abs(v.z)<.001?.001:v.z);
  if(s<.78||s>=stop)continue;
  vec2 a=(eye+s*v).xy*2.35;
  vec2 id=floor(a)+z*vec2(12.,31.);
  float k=hash(id);
  if(k<.71)continue;
  float w=6.2831853*(phase+hash(id+9.));
  vec2 delta=fract(a)-.5-.54*(vec2(hash(id+6.),hash(id+26.))-.5)-vec2(.104*sin(w),.071*cos(w));
  float r=.003+.009*hash(id+35.);
  float area=sq(r)+sq(1.85*s/uResolution.y)+sq(.014/max(1.,s*s));
  c+=vec3(.18,.26,.28)*exp(-dot(delta,delta)/area-.14*s)*sq(r)/area;
 }
 c=aces(c);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 return pow(max(c,0.),vec3(1./2.2));
}
void main(){
 vec2 d=vec2(.245,-.186);
 vec3 a=render(gl_FragCoord.xy+d);
 vec3 b=render(gl_FragCoord.xy-d);
 fragColor=vec4(.5*(a+b),1);
}
