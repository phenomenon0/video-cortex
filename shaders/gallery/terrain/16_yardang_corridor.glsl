#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-16-yardang-corridor
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Wind-sculpted yardang corridors in lacustrine claystone with rippled sand lanes.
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

uniform float uTime,uOpen;
uniform int uCamMode,uLightMode,uLoop;
const float FAR=320.;
float phase;
float joinD(float a,float b,float k){return min(a,b)-.25*k*sq(max(1.-abs(a-b)/k,0.));}
// A rounded stoss face and long diminishing lee slope in metres, wind toward +Z.
float hull(vec3 p,vec2 head,float w,float l,float h,float yaw){
 vec2 q=p.xz-head;
 q.x+=q.y*yaw;
 float s=sat(q.y/l);
 float width=w*(1.-.77*s);
 float side=mix(length(vec2(q.x,min(q.y,0.))),max(max(abs(q.x),-q.y),.74*abs(q.x)-.71*q.y),.32)-width;
 side=max(side,q.y-l);
 float roof=p.y-h*(1.-s*(.68+.32*s));
 side+=.266*p.y-.54*exp(-max(p.y,0.)*1.5);
 return -joinD(-side,-roof,min(w*.3,.71));
}
float layer(vec3 p){return p.y+.036*p.x-.012*p.z+.23*n(p.xz*.19);}
float lag(vec2 q){return band(.3,.68,fb(q*vec2(.48,.17)+9.));}
float ripple(vec2 q){
 vec2 r=q+vec2(.6,.28)*n(q*.86);
 float a=21.*q.y+7.*fb(r*vec2(.62,.35))+2.3*n(q*1.35);
 float supply=band(.2,.73,fb(q*vec2(.56,.87)));
 return mix(sin(a),sin(28.*q.y+4.*n(r*.83)+.9*q.x),supply)*(.31+.63*supply);
}
float ground(vec2 q){
 return .46*n(q*vec2(.32,.12))+.16*n(q*.71)+.008*ripple(q)*(1.-lag(q))+.026*n(q*3.5);
}
float beds(vec3 p){
 float y=layer(p);
 return .62*n(vec2(y*1.13,4.2))+.25*n(vec2(y*3.4,p.z*.08))+.13*n(vec2(y*10.,9.));
}
float grit(vec3 p);
float rock(vec3 p){
 vec3 b=p;
 b.z+=.34*n(vec2(p.x*.8,p.y*.39))+.57*n(p.xz*.39);
 b.x+=.42*n(vec2(p.z*.58,p.y*.3));
 b.x+=.51*(n(p.xz*.19)-.5);
 // A failed shoulder beside the main remnant. A resistant lens protects
 // the sunward edge above a sandblasted recess.
 vec3 prow=b;
 // Crest bevel and windward collapse
 prow.y+=.74*band(.6,3.5,-p.z)+.48*band(-3.,1.4,p.x)
        -.68*band(-2.8,.8,p.z)*(1.-band(.8,4.2,p.z))*band(4.2,6.7,p.y);
 prow.x+=.63*band(1.5,3.9,p.y)*band(-2.8,-1.4,p.z)*(1.-band(-1.4,.2,p.z));
 prow.y+=.43*max(0.,-b.x-3.)+.62*band(2.,7.,p.z);
 prow.x-=.29*band(3.7,4.1,p.y)*(1.-band(4.1,5.6,p.y));
 float d=hull(prow,vec2(-3,0),4.9,35.,8.3,-.038);
 d=joinD(d,hull(b,vec2(-6.6,-2.2),2.7,14.,3.85,-.075),.48);
 d=joinD(d,hull(b,vec2(-.3,-3.),1.85,8.,2.28,.13),.31);
 vec3 spur=b;
 spur.y+=.42*max(0.,p.x-13.)+.84*band(4.,7.,p.z)*(1.-band(7.,11.,p.z));
 spur.x+=.74*band(7.,12.,p.z);
 d=min(d,hull(spur,vec2(13.1,6),2.6,25.,3.46,.026));
 d=min(d,hull(b,vec2(15.15,9),1.67,14.,1.85,.097));
 d=min(d,hull(b,vec2(10.3,9),1.49,12.,1.53,-.14));
 d=min(d,hull(b,vec2(-15,-11),4.,32.,6.,.0));
 d=min(d,hull(b,vec2(19,-17),4.5,20.,4.,.0));
 vec2 grid=b.xz;
 grid.x+=4.6*(n(p.xz*.033)-.5);
 float row=floor((grid.x+8.)/16.);
 float pitch=36.+17.*hash(vec2(row,6.));
 float offset=27.*hash(vec2(row,19.));
 float z=floor((grid.y+offset)/pitch);
 vec2 id=vec2(row,z);
 float age=n(id*vec2(.61,.72)+3.);
 float a=hash(id+31.);
 float w=2.2+2.48*a;
 float l=(pitch-14.)*(.58+.42*hash(id+8.));
 vec2 c=vec2(row*16.+2.2*(hash(id-12.)-.5),z*pitch-offset+7.5+3.*hash(id+4.));
 float survival=band(.22,.69,age*.54+.46*hash(id));
 float h=(1.1+survival*(w*1.91))*(.68+.32*hash(id+5.));
 vec3 rem=vec3(grid.x,b.y,grid.y);
 rem.y+= .68*n(p.xz*.42)+1.25*band(.62,.94,n(p.xz*.21));
 float province=band(.19,.69,n(c*.021+17.));
 rem.y+=1.21*band(.3,.76,n(p.xz*.144+7.));
 float farD=hull(rem,c,w*(.63+.43*province),l,h*(.47+.74*province),.117*(hash(id-6.)-.5));
 if(a>.56)farD=min(farD,hull(rem,c+vec2(-3.28,4.),w*.43,l*.65,h*province*.68,-.07));
 if(abs(row)>1.||c.y>39.||c.y< -34.)d=min(d,farD);
 float bnd=beds(p);
 // Broad oblique joints, abrasion polish at saltation height.
 float joint=p.z+.39*p.x-.18*p.y+.18*n(p.xz*.72);
 float rift=1.-band(.0,.62,abs(joint-2.7));
 float rib=abs(n(vec2(joint*.47,p.y*.17))-.49);
 float smoothZone=band(.6,3.,p.y);
 float grain=n(vec2(p.x+p.z,p.y*2.8)*2.);
 float bed=layer(p);
 float parting=abs(n(vec2(bed*1.53,joint*.15))-.5);
 float breakage=band(.19,.76,n(p.xz*.38+.23*p.y));
 float block=abs(grit(p*vec3(1.18,2.5,.87))-.5);
 float scarp=band(.32,.65,n(vec2(joint*.32,p.y*.38)));
 d+=.31*scarp+.24*block+.135*(1.-band(5.4,7.2,p.y))*breakage*(1.-band(.015,.31,parting))
    +.085*(grit(p*vec3(4.,8.,4.))-.5);
 return d+.32*(.48-bnd)+(.24+.76*smoothZone)*(.47*rib+.052*(grain-.5))
   +.73*rift*band(2.,7.,p.y)+.62*exp(-sq((p.y-1.38)*1.27));
}
// Embedded angular fragments of caprock; small cells supply deflation lag.
float chips(vec2 q,float scale,float cover){
 vec2 uv=R*q/scale+.23*vec2(n(q*1.4),n(q*1.3+4.));
 vec2 id=floor(uv);
 float a=hash(id+5.7);
 vec2 v=fract(uv)-.5+.31*(vec2(hash(id+3.),hash(id-8.))-.5);
 float r=.264*sq(a)*band(.2,.7,cover+.17*n(q)-.04);
 float angle=hash(id+117.)*6.283+1.1*n(q*.84);
 v=mat2(cos(angle),sin(angle),-sin(angle),cos(angle))*v;
 v.y*=1.+1.24*hash(id-3.);
 float f=max(max(abs(v.x+.24*v.y),abs(v.y)*1.21),abs(v.x*.65-v.y));
 float fracture=hash(id+42.);
 f+=.028*(n(q*25.)-.5);
 return scale*max(0.,min(r*(.21+.39*fracture)+(.49-fracture)*v.x+.33*v.y-.37*abs(v.x-.24*v.y),(.91+.48*fracture)*(r-f)));
}
float floorD(vec3 p){
 vec2 q=p.xz;
 float edge=length(vec2(q.x+3.,min(q.y,0.)))-4.9+.11*max(0.,q.y);
  float fan=band(.22,.81,n(q*.32))*(1.-band(1.,6.,abs(q.y-2.)));
  float debris=(.42+fan*.89+.23*fb(q*2.))*max(0.,1.-max(0.,edge+1.12)/(2.17+fan*1.67))*(1.-band(4.,13.,q.y))*band(-4.,-1.,edge);
  float d=p.y-ground(q)-debris;
 if(d<.48){
  float apron=(1.-band(.6,2.5,abs(edge)))*(1.-band(5.,15.,q.y));
  float spurLag=1.-band(.2,2.4,abs(length(q-vec2(13.1,6.))-2.6));
  float cover=.72*spurLag+1.23*apron+lag(q)+.26*band(.5,.84,n(q*1.65))-.12;
  d-=chips(q,.106,cover+.15)+chips(q,.22,cover+.14)+chips(q,.65,cover-.14)+chips(q,1.04,cover-.31)+chips(q,1.65,cover-.45)*apron;
 }
 return d;
}
float mapD(vec3 p){return min(floorD(p),rock(p));}
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(.59719, .07600, .02840, .35458, .90834, .13383, .04823, .01566, .83777);
  const mat3 m2 = mat3(1.60475, -.10208, -.00327, -.53108, 1.10813, -.07276, -.07367, -.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + .0245786) - .000090537;
  vec3 b = v * (.983729 * v + .4329510) + .238081;
  return clamp(m2 * (a / b), 0., 1.);
}
vec3 air=vec3(1.15,.898,.639);
vec3 sky(vec3 v){
 vec3 c=mix(air,vec3(.068,.208,.355),band(-.005,.31,v.y));
 vec2 u=v.xz/max(.04,v.y);
 vec2 q=u*vec2(1.5,4.);
 q.y+=2.*fb(u*1.5);
 vec2 drift=vec2(.015,.148);
 float w=band(.0,1.,phase);
 float wisps=mix(fb(q-phase*drift),fb(q+(1.-phase)*drift),w)+.17*mix(fb((q-phase*drift)*4.),fb((q+(1.-phase)*drift)*4.),w);
 c=mix(c,vec3(.92,.86,.8),.25*band(.56,.87,wisps)*band(.065,.20,v.y));
 // Disjoint escarpments beyond the deflation basin.
 vec2 a=v.xz*vec2(3.1,3.4);
 for(int i=0;i<3;i++){
   float k=float(i);
   vec2 r=a*(1.+k*.65)+k*43.;
   float edge=.017-.016*k+(.123-.019*k)*sq(fb(r))+.012*ridge(r*4.)+.005*fb(r*28.);
   c=mix(c,mix(vec3(.75,.61,.52),vec3(.25,.27,.368),k*.34),(.72+.22*fb(r*5.+v.y*48.))*(1.-band(edge-.002,edge+.002,v.y)));
 }
 return c;
}
vec3 normalAt(vec3 p,float e){
 vec2 k=vec2(1,-1);
 return normalize(k.xyy*mapD(p+k.xyy*e)+k.yyx*mapD(p+k.yyx*e)+k.yxy*mapD(p+k.yxy*e)+k.xxx*mapD(p+k.xxx*e));
}
float visibility(vec3 p,vec3 sun){
 float t=.005,res=1.;
 for(int i=0;i<68;i++){
  float d=mapD(p+t*sun);res=min(res,27.*d/t);
  if(d<.001||t>48.)break;
  t+=max(.008,d*(t<.6?.31:.55));
 }
 return sat(res);
}
float grit(vec3 p){
 float k=floor(p.z);
 vec2 stagger=vec2(17.,23.);
 return mix(n(p.xy+k*stagger),n(p.xy+(k+1.)*stagger),band(0.,1.,fract(p.z)));
}
vec3 surface(vec3 p,vec3 N,float px,vec3 sun){
 vec3 clay=mix(vec3(.245,.095,.052),vec3(.59,.37,.221),beds(p));
 float pavement=lag(p.xz);
 vec3 sand=mix(vec3(.66,.475,.302),vec3(.17,.105,.067),pavement);
 float gravel=band(.0007,.008,p.y-ground(p.xz)-floorD(p));
 sand=mix(sand,mix(vec3(.126,.074,.053),clay*.74,band(.1,.47,p.y-ground(p.xz)))*(.68+.83*grit(p*7.)),gravel);
 sand*=1.+.32*(n(p.xz*24.)-.5)*(1.-band(.015,.06,px));
 float stone=1.-band(.008,.1,rock(p));
 float hard=band(.45,.72,beds(p));
 float crust=band(.19,.78,N.y)*band(1.4,4.,p.y);
 clay*=mix(vec3(.91,.85,.79),vec3(1.1,1.16,1.24),hard)*(1.-.38*crust);
 vec3 col=mix(sand,clay,stone);
 col*=mix(.48,1.,band(.0,.62,max(rock(p),p.y-ground(p.xz))));
 // Contact attenuation at grain and fragment scale
 float vis=visibility(p+N*max(.004,px*.41),sun);
 float fine=1.-band(.006,.031,px);
 float mid=1.-band(.03,.16,px);
 vec3 world=p;
 // Exposed bed edges flake into small shelves and short cracks
 vec3 s=vec3(p.x,layer(p),p.z);
 float pits=grit(s*vec3(12.,30.,12.));
 float cut=abs(grit(s*vec3(4.,12.,4.))-.5);
 float seam=band(.25,.75,grit(s*1.65))*(1.-band(.02,.14,cut))*band(.33,.78,pits);
 col*=1.-mid*stone*(.38*seam+.19*(1.-hard)*band(.54,.81,pits));
 p=mat3(.8,.6,0.,-.48,.64,.6,.36,-.48,.8)*p;
 float chipsMask=grit(p*3.7);
 float etch=grit(p*vec3(8.,26.,7.));
 float rough=grit(p*96.);
 col*=1.+stone*( .27*(chipsMask-.5)+mid*.41*(etch-.5))+fine*.32*(rough-.5);
 vec3 bump=vec3(grit(p*17.),grit(p*19.+34.),grit(p*21.-8.))-.5;
 bump+=.83*(vec3(grit(p*77.),grit(p*83.),grit(p*87.))-.5)*fine;
 N=normalize(N+vec3(0.,(pits-.5)*.82*stone*mid,0.)+bump*mid*mix(.14,.32,stone));
 float ao=clamp(.42+.58*mapD(world+N*1.1)/1.1,.3,1.);
 ao*=mix(.51,1.,band(.0,.064,mapD(world+N*.072)));
 vec3 ambient=mix(vec3(.33,.255,.21),vec3(.18,.319,.62),N.y*.5+.5);
 return col*(ambient*ao+vec3(2.65,1.78,1.09)*max(0.,dot(N,sun))*vis);
}
// Advect a periodic train of saltation clouds through the shot.
// The two longitudinal samples have complementary, smooth endpoint weights.
float advect(vec2 q,float period){
 float z=fract(q.y/period-phase);
 return mix(n(vec2(q.x,z*period)),n(vec2(q.x,(z-1.)*period)),band(.0,1.,z));
}
float transport(vec3 eye,vec3 v,float farT){
 float t0=0.,t1=min(farT,85.);
 if(v.y<-.0001)t0=max(0.,(eye.y-2.35)/-v.y);
 else if(eye.y>2.35)return 0.;
 if(t0>=t1)return 0.;
 float sum=0.,stepT=(t1-t0)/32.;
 for(int i=0;i<32;i++){
   vec3 p=eye+v*(t0+(float(i)+.5)*stepT);
   float h=max(0.,p.y-ground(p.xz));
   vec2 q=p.xz;
   q.x+=.37*n(q*.41)+.67*h;
   float plume=advect(q*vec2(.91,.144),3.27);
   float filament=advect(q*vec2(3.,.68)+17.,15.45);
   float lift=band(.29,.87,plume*.74+filament*.38);
   sum+=lift*lift*(1.-.81*lag(p.xz))*exp(-h*(4.15-2.47*lift))*(1.-band(1.2,2.25,p.y));
 }
 return 1.-exp(-.236*sum*stepT);
}
vec3 render(vec2 pixel){
 phase=fract(uTime/3.);
 vec3 eye=vec3(19,8.1,-14),look=vec3(0,3.45,9);
 if(uView==1||uCamMode==1){eye=vec3(7,1.08,-4);look=vec3(2,1.46,3);}
 if(uView==2){eye=vec3(-21,14,34);look=vec3(1,2,6);}
  if (length(uEye - uTarget) > .001) {
    eye = uEye;
    look = uTarget;
  }
  vec3 f = normalize(look - eye),
       right = normalize(cross(abs(f.y) > .999 ? vec3(0, 0, 1) : vec3(0, 1, 0), f)),
       up = cross(f, right);
  eye += uSlide * right;
  vec2 uv = (2. * pixel - uResolution) / uResolution.y;
  vec3 v = normalize(f + .50 * (uv.x * right + uv.y * up));
 vec3 sun=normalize(uLight==1?vec3(.32,.94,-.34):uLight==2||uLightMode==2?vec3(.82,.18,.42):uLightMode==3?vec3(-.35,.37,1):vec3(.81,.37,.58));
 float t=0.,prev=0.,eps=.001;
 int steps=0;
 bool hit=false;
 for(int i=0;i<900;i++){
   steps=i;
   vec3 p=eye+v*t;
   if(t>FAR||(p.y>13.&&v.y>=0.))break;
   float d=mapD(p);
   eps=max(.00055,.27*t/uResolution.y);
   if(d<eps){
     hit=true;
     for(int j=0;j<6;j++){
       float m=(prev+t)*.5;
       if(mapD(eye+v*m)<eps)t=m;else prev=m;
     }
     break;
   }
   prev=t;
   t+=min(1.74,d*(uReference?.15:(p.y<1.&&t<24.?.208:.39)));
 }
 vec3 color=mix(sky(v),air,1.-band(-.027,.049,v.y));
 if(hit){
  vec3 p=eye+v*t;
  float px=t/uResolution.y;
  vec3 N=normalAt(p,max(.003,px*.67));
  color=surface(p,N,px,sun);
  color=mix(color,mix(vec3(.48,.491,.59),air,band(35.,174.,t)),1.-exp(-max(t-10.,0.)*.0074));

  if(uDebug==1)color=N*.5+.5;
 }
 if(uDebug==2)color=vec3(float(steps)/900.,0.,min(t/FAR,1.));
 if(uDebug==0)color=aces(mix(color,vec3(1.42,.86,.43),transport(eye,v,hit?t:FAR)));
 if(uLightMode==1)color=vec3(dot(color,vec3(.2126,.7152,.0722)));
 return color;
}
void main(){
 vec2 delta=vec2(.21,.27);
 vec3 c=.5*(render(gl_FragCoord.xy-delta)+render(gl_FragCoord.xy+delta));
 fragColor=vec4(pow(max(c,0.),vec3(1./2.2)),1.);
}
