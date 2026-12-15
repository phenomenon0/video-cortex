#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-59-drumlin-esker-crosscut
// Credits:
// Hash functions adapted from David Hoskins, Hash without Sine (MIT), https://www.shadertoy.com/view/4djSRW
// ACES fitted transform by Stephen Hill, Baking Lab (MIT), https://github.com/TheRealMJP/BakingLab/blob/master/BakingLab/ACES.hlsl
// Polynomial smooth minimum adapted from Inigo Quilez (MIT), https://iquilezles.org/articles/smin/
// Geomorphological formulation (elongated stoss-lee drumlin swarm, discordant sharp-crested
// ice-contact esker with downslope gravel rills, lateral braided spill fans, kettle meltwater
// ponds, and original DDA-traversed rooted boreal stands) is original.
// Revision: oblique ice-field survey, asymmetric collapse scar, embedded gravel,
// terrain-attached canopy envelopes and cyclic wind over the kettle.
precision highp float;
precision highp int;

// Sinuous ice-contact esker cutting obliquely across streamlined glacial drumlins.
// Exposes distinct sharp-crested gravel spine, beaded nodes, lateral braided spill fans,
// kettle meltwater ponds, rooted boreal spruce/birch vegetation, and ice-flow vs meltwater axes.
// World coordinates in metres; +Y up.
uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = natural landscape; > 0.5 = subtle ice-flow & meltwater axis overlay
uniform int uLightMode;   // 0 = Hero, 1 = Strict Neutral Grayscale, 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Close-up on esker crest, spill fan & drumlin contact
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse
uniform int uLight;       // 0 = Default hero sun, 1 = High daylight, 2 = Grazing, 3 = Backlit
uniform int uDebug;       // 0 = Beauty, 1 = Ice-flow vs meltwater axes, 2 = Landform/placement/representation
uniform float uSlide;     // lateral camera translation in metres
uniform int uReference;   // 0 = Real-time traversal, 1 = Higher precision traversal & micro-detail
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR     = 2950.0;


const float WATER_Y = 2.45;

// Pleistocene ice-sheet flow axis (~42 deg east of +Z)
const vec2 ICE_DIR  = vec2(0.669131, 0.743145);
const vec2 ICE_PERP = vec2(-0.743145, 0.669131);

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

// Polynomial smooth minimum (Inigo Quilez, MIT)
float smin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - 0.25 * h * h * k;
}

// Hash without Sine (David Hoskins, MIT)
float hash12(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}

vec2 hash22(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.xx + a.yz) * a.zy);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x),
             mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), f.x), f.y);
}

const mat2 R = mat2(0.8, 0.6, -0.6, 0.8);

float fbm4(vec2 p) {
  float s = 0.52 * vnoise(p);
  p = R * p * 2.03 + vec2(17.1, -8.3);
  s += 0.26 * vnoise(p);
  p = R * p * 2.04 + vec2(-11.4, 9.2);
  s += 0.14 * vnoise(p);
  p = R * p * 2.02 + vec2(5.7, 13.6);
  s += 0.08 * vnoise(p);
  return s;
}

float fbm3(vec2 p) {
  float s = 0.58 * vnoise(p);
  p = R * p * 2.05 + vec2(11.3, -4.9);
  s += 0.28 * vnoise(p);
  p = R * p * 2.03 + vec2(-7.2, 8.1);
  s += 0.14 * vnoise(p);
  return s;
}



struct EskerCoord {
  float n;       // signed perpendicular distance to gravel crest (m)
  float s;       // along-esker projection parameter (m)
  vec2  tang;    // unit meltwater flow tangent
  float width;   // local asymmetric half-width of gravel spine (m)
  float bead;    // beaded subglacial fan node factor [0, 1]
  float asym;    // signed asymmetry factor (-1 steeper ice-contact face, +1 broader apron flank)
};

struct TerrainSample {
  float h;
  float drumlinH;
  float eskerH;
  float eskerMask;
  float apronMask;
  float crestMask;
  float fanMask;
  float fanProx;
  float fanRills;
  float stossMask;
  float clastHeight;
  float eskerRill;
  EskerCoord ec;
};

vec3 aces(vec3 x) {
  const mat3 m1 = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
  const mat3 m2 = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

// Streamlined till. The offset maximum makes the down-ice tail longer.
float hill(vec2 p,vec2 c,float w,float l,float h,float yaw){
 vec2 d=p-c;
 float u=dot(d,ICE_DIR)/l;
 float v=(dot(d,ICE_PERP)+yaw*l*u)/(w*clamp(1.-.26*u,.56,1.1));
 u*=u<0.?1.85:.77;
 return h*exp(-u*u-v*v);
}
float axis(float z){
 return 15.*exp(-sq((z+68.)/29.))-9.*exp(-sq((z+112.)/31.))-.29*z+28.*sin(.016*z+.28)+7.*sin(.041*z-.85);
}
TerrainSample land(vec2 p){
 TerrainSample ts;
 float z=p.y;
 float n=p.x-axis(z)-3.*(fbm3(p*.053)-.5);
 float bead=vnoise(vec2(z*.022,13.));
 float slump=exp(-sq((z+77.)/14.));
 float w=16.+8.*bead+slump*(6.+.32*min(43.,n))*band(-20.,9.,n);
 float b=exp(-sq(n/max(8.,w)));
 vec2 q=p+7.*(vec2(vnoise(p*.014),vnoise(p*.013+13.))-.5);
 float d=hill(q,vec2(-69,-38),30.,142.,21.,-.067);
 d=max(d,hill(q,vec2(87,-102),27.,93.,14.,.04));
 d=max(d,hill(q,vec2(-35,55),23.,134.,18.,.014));
 d=max(d,hill(q,vec2(100,64),32.,146.,21.,-.051));
 d=max(d,hill(q,vec2(-140,61),39.,151.,20.,.08));
 d=max(d,hill(q,vec2(-50,209),33.,132.,19.,.04));
 vec2 ic=vec2(dot(q,ICE_DIR),dot(q,ICE_PERP));
 float bg=band(120.,320.,length(p));
 float plain=fbm3(ic*vec2(.006,.022)+17.);
 d=-smin(-d,-25.*bg*band(.33,.91,plain),2.6);
 // Parallel, subdued till flutes survive above the saturated swales.
 float flute=fbm3(ic*vec2(.029,.19)+plain*1.3);
 d+=band(2.,12.,d)*(flute-.5)*1.45;
 float base=3.3+5.*(fbm3(p*.014)-.5)+1.3*(vnoise(p*.073)-.5);
 base-=9.*exp(-sq((p.x-60.)/63.)-sq((z+13.)/59.))+4.*exp(-sq((p.x+65.)/44.)-sq((z-122.)/49.));
 // Kettle collapse, residual till islands and low benches
 base+= (fbm4(R*p*.081)-.5)*3.2 + 6.3*exp(-sq((p.x-76.)/17.)-sq((z+46.)/26.))
       +4.*exp(-sq((p.x-42.)/10.)-sq((z+41.)/14.))
       -4.*exp(-sq((p.x-39.)/15.)-sq((z+53.)/15.));
 float spread=max(4.,.54*n+4.);
 float angle=(z+19.-.2*n)/spread;
 float channel=fbm3(vec2(angle*5.+vnoise(p*.12)*1.5,n*.079));
 float rillA=angle-.34+.14*sin(n*.24)+.14*(channel-.5);
 float rillB=angle+.12+.16*sin(.19*n+.32)+.22*(channel-.5);
 float braid=exp(-sq(rillA/.116))+.76*exp(-sq(rillB/.091));
 float fan=exp(-sq((n-21.)/26.)-sq(angle))*band(0.,14.,n);
 float scour=min(braid,1.)*band(9.,18.,n);
 ts.fanRills=channel-.46*scour;
 float runoff=fbm3(vec2(z*.095+.015*n,n*.047));
 float wash=band(.44,.8,fbm3(vec2(z*.184+runoff*1.34,abs(n)*.064)))*band(.3,.65,runoff);
 ts.eskerRill=wash;
 float pinch=exp(-sq((z-46.)/24.))+.69*exp(-sq((z+54.)/11.));
 float spine=(1.-.32*slump)*b*(10.+4.*bead-2.*exp(-sq((z+16.)/6.)))+3.*exp(-sq(n/6.))-b*band(2.,13.,abs(n))*3.55*wash;
 spine*=1.-.52*pinch;
 spine+=slump*exp(-sq((n-26.)/16.))*(2.4+2.*(runoff-.5));
 // Partly embedded clasts on the outwash lobe and eroded banks
 float clasts=0.;
 float gravel=band(.07,.55,max(b,fan));
 if(gravel>.001){
  float lag=band(.395,.746,fbm3(R*p*.153)+.38*scour+.27*wash+.094*fan-.078*exp(-sq(n/5.)));
  vec2 cell=R*p*.88+.56*vec2(vnoise(p*.43),vnoise(p*.49+7.));
  for(int i=0;i<4;i++){
   vec2 id=floor(cell-.5)+vec2(i%2,i/2);
   vec2 r=hash22(id+21.);
   vec2 f=cell-id-.5-.77*(r-.5);
   float size=(.053+.36*sq(hash12(id-11.)))*(.10+.93*lag);
   if(size<.003)continue;
   f+=.055*(vec2(vnoise(p*6.),vnoise(p*4.+11.))-.5);
   f.y+=f.x*(.87*(r.x-.5)+.28*wash);
   f.x*=.87+.79*r.y;
   clasts=max(clasts,size*(.61+.55*r.x)*pow(max(0.,1.-dot(f,f)/sq(size)),.59));
  }
 }
 ts.clastHeight=clasts;
 ts.h=gravel*(clasts+.036*(fbm3(p*3.8)-.5))+.235*(fbm3(p*.44)-.5)+base+d+spine*(1.-.48*band(1.,17.,d))+fan*(5.65+1.67*channel-1.55*scour);
 // Colonisation on silty shelves, absent on the actively scoured fan
 float wet=(1.-band(.22,1.36,abs(ts.h-2.86)))*(1.-gravel);
 float heath=band(.42,.67,flute*.52+.48*runoff)*(1.-band(.09,.43,gravel));
 ts.apronMask=max(wet*band(.32,.57,fbm3(p*.23)),heath*.61);
 ts.h+=ts.apronMask*(.17+.65*band(.32,.8,fbm3(p*1.77)));
 ts.drumlinH=d;ts.eskerH=spine;ts.eskerMask=b*(1.-.71*pinch);ts.fanMask=fan;ts.fanProx=exp(-abs(n)/22.);
 ts.stossMask=band(7.,18.,d);ts.crestMask=exp(-sq(n/4.));
 ts.ec.n=n;ts.ec.s=z;
 return ts;
}
// Habitat envelope, rooted above the capillary fringe
vec2 canopy(vec2 p,TerrainSample g){
 float lee=vnoise(R*p*.012+7.);
 float colony=fbm3(p*.026+8.)+.23*(lee-.52)+.09*(vnoise(p*.095)-.5);
 float stand=band(.359,.628,colony)*band(3.3,5.55,g.h)*(1.-band(.06,.42,max(g.eskerMask,g.fanMask)))*(1.-band(10.,22.,g.h));
 float shelter=fbm3(p*.048+19.);
 vec2 site=R*p*.408+.84*(vec2(vnoise(p*.085),vnoise(p*.073+11.))-.5);
 float top=0.,species=0.;
 if(stand>.001){
  float twig=fbm3(p*1.65);
  float bough=vnoise(R*p*2.65);
  site+=.19*(vec2(vnoise(p*.86),vnoise(p*1.24+7.))-.5);
  for(int i=0;i<4;i++){
   vec2 id=floor(site-.5)+vec2(i%2,i/2);
   vec2 seed=hash22(id+15.);
   float age=hash12(id-16.);
   float seedling=hash12(id+37.);
   if(seedling<.065+.44*band(.42,.71,vnoise(id*.117)))continue;
   vec2 delta=site-id-.5-.82*(seed-.5);
   float birch=band(.42,.69,vnoise(id*.27+9.)+.18*(age-.5)+.23*(.5-lee));
   float radius=.397+.091*age+.068*birch;
   delta.x+=delta.y*(seedling-.5)*.63;
   delta.y*=.86+.33*seed.x;
   float r=length(delta)/radius;
   r+=min(.29,r)*(.91-twig-bough*.82);
   float crown=max(0.,1.-r);
   crown=mix(crown*(1.+.36*r),sqrt(crown),birch);
   float tier=4.+5.*seed.y;
   float stepCrown=(floor(crown*tier)+band(.28,.86,fract(crown*tier)))/tier;
   crown=mix(crown,stepCrown,.74);
   crown*=.52+.54*twig+.39*bough;
   crown*=.65+.44*seedling;
   float h=(3.1+5.7*age-2.1*birch)*crown*(.42+.44*lee+.32*shelter);
   if(h>top){species=birch;top=h;}
  }
 }
 return vec2(stand*top,stand*(1.+species));
}
float height(vec2 p){
 TerrainSample g=land(p);
 return g.h+canopy(p,g).x;
}
vec3 render(vec2 pixel){
 int camMode=uCamMode==0?uView:uCamMode;
 bool neutral=uLightMode==1;
 float ph=TAU*fract(uTime/3.);
 vec3 eye=vec3(157,118,-120),look=vec3(-12,4,8);
 if(camMode==1){eye=vec3(66,27,-42);look=vec3(15,6,-12);}
 if(camMode==2){eye=vec3(-55,105,235);look=vec3(-6,8,42);}
  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  }

  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), fwd));
  vec3 up = cross(fwd, right);
  eye += uSlide * right;

  vec2 uv = (2.0 * pixel - uResolution) / max(1.0, uResolution.y);
  vec3 rd = normalize(fwd + 0.50 * (uv.x * right + uv.y * up));
 int light=uLightMode==0?uLight:uLightMode;
 vec3 sun=normalize(light==3?vec3(.3,.28,1):light==2?vec3(-1,.17,.14):light==1?vec3(-.6,.84,-.4):vec3(.07,.38,1.));
 vec3 air=mix(vec3(.404,.55,.74),vec3(1.03,.86,.69),pow(max(dot(rd,sun),0.),4.));
 vec2 deck=rd.xz/max(.055,rd.y+.146);
 float flight=fract(uTime/3.);
 float flight2=fract(flight+.5);
 deck=deck*vec2(.49,1.31)+17.;
 float vapour=mix(fbm4(deck-.24*flight),fbm4(deck-.24*flight2),.5+.5*cos(ph));
 air+=vec3(.38,.32,.235)*(vapour-.44)*band(-.13,.035,rd.y);
 vec3 color=air;
 int steps=0,maxSteps=640;
 float t=0.,last=0.;
 color+=vec3(.12,.09,.05)*band(0.,.21,rd.y);
 for(int i=0;i<640;i++){
   vec3 x=eye+t*rd;
   TerrainSample floorHit=land(x.xz);
   float gap=x.y-max(floorHit.h+canopy(x.xz,floorHit).x,WATER_Y);
   if(gap<.006){steps=i+1;break;}
   last=t;t+=max(max(.032,.00063*t),max((gap-9.)*.55,gap*(uReference==1?.105:.155)));
   if(t>FAR)break;
 }
 if(t<FAR && steps>0){
   for(int i=0;i<7;i++){
     float m=.5*(t+last);vec3 x=eye+m*rd;
     if(x.y<max(height(x.xz),WATER_Y))t=m;else last=m;
   }
   vec3 P=eye+rd*t;
   vec2 q=P.xz,ic=vec2(dot(q,ICE_DIR),dot(q,ICE_PERP));
   TerrainSample ts=land(q);
   float rFar=length(q),depth=WATER_Y-ts.h;
   float px=t/uResolution.y,e=max(.042,px*.84);
   vec2 a=vec2(e,0);
   vec3 N=normalize(vec3(height(q-a)-height(q+a),2.*e,height(q-a.yx)-height(q+a.yx)));
   float grit=mix(fbm3(q*1.42),.5,band(.14,.7,px));
   float mats=mix(fbm4(q*.29+4.),.5,band(.5,1.6,px));
   float cover=.68*fbm4(q*.053)+.32*fbm3(ic*vec2(.028,.158))+.56*(mats-.5)+.29*(grit-.5);
   vec3 alb=mix(vec3(.042,.081,.037),vec3(.285,.126,.033),band(.21,.75,cover));
   float chute=mix(.5+.68*(fbm4(vec2(ts.ec.n*.14,q.y*.34+1.7*mats))-.5)-ts.eskerRill*.34,ts.fanRills,ts.fanMask);

   // Exposed gravel persists on steep faces, while stable shelves revegetate.
   float exposure=band(.82,.995,N.y);
   float mineral=.12*(1.-exposure)-.07*exposure+.08*N.x;
   float rock=band(.33,.94,mineral*ts.eskerMask+max(ts.eskerMask*(.65+.68*fbm3(q*.064)),ts.fanMask*1.3)+.92*(mats-.5)+.71*(chute-.5));
   alb=mix(mix(vec3(.075,.082,.039),vec3(.31,.208,.077),band(.36,.69,mats)),alb,band(2.45,4.8,ts.h+mats));
   alb=mix(alb,mix(vec3(.152,.109,.074),vec3(.433,.366,.278),sat(1.42*chute+.82*grit- .69)),rock);
   alb=mix(alb,mix(vec3(.042,.048,.018),vec3(.248,.152,.035),band(.28,.72,grit)),sat(ts.apronMask*1.5));
   vec2 trees=canopy(q,ts);
   alb=mix(alb,mix(vec3(.032,.066,.042),vec3(.272,.104,.022),band(1.,2.,trees.y)),max(min(1.,trees.y)*.72,band(.05,.42,trees.x)));
   // Project foliage onto inclined planes so steep crowns retain branch scale.
   float leaf=band(.14,1.12,trees.x);
   float spray=fbm3(1.59*q+vec2(1.23,-.81)*P.y);
   alb*=1.+leaf*(1.-band(.15,.62,px))*(spray-.5)*1.34;
   float damp=1.-band(2.6,6.8,ts.h+1.8*(mats-.5));
   alb*=mix(vec3(1.),vec3(.74,.87,.79),damp);
   alb*=.74+.52*grit;
   // Wind bends outer sprays while trunks and the bulk silhouette stay fixed.
   float wave=ph-dot(q,vec2(.27,.48));
   vec2 tips=q+vec2(.064,.132)*band(.5,6.,trees.x)*(sin(wave)+.3*sin(2.*wave+.86));
   alb*=1.+band(.05,.55,trees.x)*(.85*(vnoise(tips*2.37)-.5)*(1.-band(.16,.54,px))+.13);
   // Coarse granitic lag is cooler than the finer oxidised outwash.
   float cobble=band(.022,.109,ts.clastHeight)*rock*(1.-band(.10,.38,px));
   alb=mix(alb,mix(vec3(.056,.059,.058),vec3(.48,.425,.355),sat(1.45*grit-.28)),cobble);
   float chip=vnoise(q*5.8);
   float fine=(1.-band(.055,.32,px));
   alb*=1.+fine*((chip-.5)*.91+.66*(vnoise(q*10.)-.5));
   alb*=1.+rock*.68*(fbm3(q*2.8)-.5)*(1.-band(.1,.3,px));
   float cavity=height(q+a)+height(q-a)+height(q+a.yx)+height(q-a.yx)-4.*P.y;
   alb*=1.-.25*band(.0,1.1,cavity/e);
   float vis=1.;
   int samples=depth>0.?144:62;
   for(int i=0;i<144;i++){
    if(i>=samples)break;
    float s=i<12?.23*exp(.209*float(i)):2.66+float(i-12)*(depth>0.?.235:.68);
    vis=min(vis,band(-.14,.075,(P.y+sun.y*s-height(q+sun.xz*s)+.08)/s));
   }
   alb*=mix(.51,1.,band(0.,.50,ts.h-WATER_Y));
   // Skylight in hollows and broad, broken high cloud cover.
   float skyView=.66+.34*N.y;
   float cloudLight=.41+.83*band(.29,.68,fbm3(q*.0063+vec2(18.8,-7.1)));
   vec3 bounce=vec3(.062,.041,.019)*(1.-N.y);
   float direct=max(dot(N,sun),0.);
   direct=mix(direct,.21+.35*direct,leaf*band(.12,.63,px));
   color=alb*(vec3(.26,.371,.508)*(skyView+.24*leaf)+bounce+vec3(3.37,2.67,2.04)*cloudLight*vis*direct);
   if(depth>0.){
    // Interference of wind wave trains. Advect the roughness envelope
    // twice with raised-cosine weights to hide the periodic reset.
    float cycle=fract(uTime/3.);
    float c2=fract(cycle+.5);
    vec2 gustPos=R*q*vec2(.091,.275);
    float breeze=mix(fbm3(gustPos-vec2(-.09,1.88)*cycle),fbm3(gustPos-vec2(-.09,1.88)*c2),.5+.5*cos(ph));
    breeze=band(.284,.74,breeze);
    // Cross-wind capillaries and short fetch waves, filtered by footprint
    float chop=1.-band(.095,.44,px);
    vec2 patchUV=R*q*vec2(2.83,1.57)+2.*vec2(mats,cover);
    vec2 drift=vec2(-.56,2.93);
    vec2 slope=mix(vec2(fbm3(patchUV-drift*cycle),fbm3(R*(patchUV-drift*cycle)+12.)),
                   vec2(fbm3(patchUV-drift*c2),fbm3(R*(patchUV-drift*c2)+12.)),.5+.5*cos(ph))-.5;
    slope*=vec2(.147,.252)*(.68+.44*chop);
    slope*=(.66+.82*breeze)*band(.0,.63,depth);
    vec3 reflection=reflect(rd,normalize(vec3(slope.x,1.,slope.y)));
    float fres=.045+.89*pow(1.-sat(reflection.y),4.);
    vec3 bed=mix(vec3(.063,.077,.044),vec3(.006,.048,.054),band(.0,1.5,depth));
    float shore=exp(-depth*1.7);
    // Test the rising reflection against the opposite bank. Blur the
    // horizon over the angular spread of the wave normals.
    float bank=0.;
    for(int j=1;j<=19;j++){
     float reach=.42*float(j*j);
     float rim=height(q+reflection.xz*reach)-WATER_Y;
     bank=max(bank,band(-.18,.23,rim/reach-reflection.y));
    }
    vec3 sky=mix(air*(.88+.6*breeze),vec3(.041,.054,.038),max(.75*shore,bank));
    color=mix(bed*(.58+.42*vis),sky,sat(fres+.078*breeze*band(.02,.92,depth)));
    float streak=pow(sat(dot(reflection,normalize(vec3(-.51,.43,.7)))),58.);
    color+=vec3(.127,.114,.092)*streak*(1.-bank)*band(.1,1.,depth);
    color*=.74+.26*band(.0,.19,depth);
   }
   float mist=pow(t/825.,2.04)*(1.+.38*exp(-max(P.y,0.)*.125));
   color=mix(color,air,1.-exp(-mist));
    // Subtle uOpen geomorphic axis overlay
    float openAmt = band(0.2, 0.6, uOpen);
    if (openAmt > 0.001 && uDebug == 0) {
      float iceStripes = 1.0 - band(0.0, 0.10, abs(fract(ic.y / 16.0) - 0.5));
      float eskLine = exp(-sq(ts.ec.n / 1.4));
      float elevLine = 1.0 - band(0.0, 0.07, abs(fract(ts.h / 5.0) - 0.5));
      vec3 ov = mix(color, vec3(0.20, 0.72, 0.95), iceStripes * band(2.0, 9.0, ts.drumlinH) * 0.38 * openAmt);
      ov = mix(ov, vec3(0.98, 0.54, 0.12), eskLine * 0.72 * openAmt);
      ov = mix(ov, vec3(0.92, 0.92, 0.94), elevLine * 0.18 * openAmt);
      color = ov;
    }

    float haze = 1.0 - exp(-t / 4800.);
    float sunS = max(dot(rd, sun), 0.0);
    vec3 fogCol = mix(neutral ? vec3(0.56) : vec3(0.38, 0.50, 0.68),
                      neutral ? vec3(0.68) : vec3(0.86, 0.72, 0.54), pow(max(sunS, 1e-6), 3.0) * 0.55);
    color = mix(color, fogCol, haze * 0.82);

    // --- Diagnostic Modes ---
    if (uDebug == 1) {
      float shade = 0.42 + 0.58 * sat(dot(N, sun) * 0.75 + 0.25);
      float iceLines = 1.0 - band(0.0, 0.08, abs(fract(ic.y / 14.0) - 0.5));
      float eskLines = 1.0 - band(0.0, 0.09, abs(fract(ts.ec.n / 4.5) - 0.5));
      float crossTicks = (1.0 - band(0.0, 0.08, abs(fract(ts.ec.s / 24.0) - 0.5))) * ts.eskerMask;

      vec3 iceCol = mix(vec3(0.10, 0.26, 0.52), vec3(0.18, 0.78, 0.92), sat(ts.drumlinH / 16.0));
      iceCol = mix(iceCol, vec3(0.55, 0.92, 1.0), ts.stossMask * 0.45 + iceLines * 0.45);
      if (rFar > 460.0) iceCol = vec3(0.26, 0.30, 0.38);
      if (depth > 0.0) iceCol = vec3(0.06, 0.14, 0.32);

      vec3 fanDiag = mix(vec3(0.92, 0.76, 0.18), vec3(0.98, 0.46, 0.08), ts.fanProx);
      vec3 eskDiag = mix(vec3(0.92, 0.34, 0.08), vec3(1.00, 0.88, 0.35), ts.crestMask);
      eskDiag = mix(eskDiag, vec3(1.0, 0.98, 0.92), crossTicks * 0.65 + eskLines * 0.35);

      vec3 dCol = mix(iceCol, fanDiag, band(0.12, 0.45, ts.fanMask));
      dCol = mix(dCol, eskDiag, band(0.12, 0.42, ts.eskerMask));
      color = dCol * shade;
    } else if (uDebug == 2) {
      float shade = 0.45 + 0.55 * sat(dot(N, sun) * 0.7 + 0.3);
      vec3 cls = vec3(0.24, 0.48, 0.34);
      if (ts.drumlinH > 3.5) cls = mix(vec3(0.28, 0.56, 0.36), vec3(0.45, 0.72, 0.44), sat((ts.drumlinH - 3.5) / 13.0));
      if (ts.fanMask > 0.18) cls = vec3(0.88, 0.68, 0.22);
      if (ts.eskerMask > 0.18) cls = vec3(0.88, 0.28, 0.18);
      if (rFar > 500.0) cls = vec3(0.42, 0.44, 0.52);
      if (depth > 0.0) cls = vec3(0.14, 0.44, 0.82);
      float distRing = 1.0 - band(0.0, 0.04, abs(fract(t / 50.0) - 0.5));
      float stepHeat = sat(float(steps) / float(maxSteps));
      cls = mix(cls, vec3(0.95, 0.95, 0.98), distRing * 0.32);
      cls = mix(cls, vec3(0.96, 0.18, 0.78), band(0.55, 0.95, stepHeat) * 0.5);
      color = cls * shade;
    }
  } else if (uDebug == 1) {
    color = vec3(0.16, 0.22, 0.30);
  } else if (uDebug == 2) {
    color = vec3(0.12, 0.16, 0.22);
  }

  if (uDebug == 0) {
    color = aces(color * 1.04);
  }

  vec3 outCol = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (neutral) {
    float l = dot(outCol, vec3(0.2126, 0.7152, 0.0722));
    outCol = vec3(l);
  }
  return outCol;
}

void main(){
 vec2 p=gl_FragCoord.xy;
 fragColor=vec4(.5*(render(p+vec2(.23,.275))+render(p-vec2(.23,.275))),1.);
}
