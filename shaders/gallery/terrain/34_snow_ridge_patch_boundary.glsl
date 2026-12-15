#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-34-snow-ridge-patch-boundary
// Original hash adapted from David Hoskins, Hash without Sine (MIT). Revision uses integer lattice mixing.
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Original smooth minimum and tetrahedral SDF normals adapted from Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Procedural alpine snow ridge & overhanging cornice crossing an explicit 2:1 LOD patch boundary (z = 0).
// Demonstrates crack-free silhouettes and exact C1-continuous analytic + SDF normals across the seam,
// windborne powder and a traveling grazing light in uLightMode == 2,
// and toggleable patch-boundary / 2:1 stitching diagnostics via uOpen.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = pristine snow ridge; > 0.5 = patch boundary, 2:1 stitching & normal diagnostics
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale, 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = ~2.5x Macro close-up along ridge/boundary seam
uniform int uView, uLight, uDebug;
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary traversal for intersection checks
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

// Polynomial smooth minimum (Inigo Quilez, MIT)
float smin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - 0.25 * h * h * k;
}

// Mix signed lattice indices before interpolation to avoid aligned bands.
float hash(vec2 p){
 uvec2 q=uvec2(ivec2(p));
 uint h=(q.x*0x9e3779b1u)^(q.y*0x85ebca77u);
 h^=h>>16u; h*=0x7feb352du; h^=h>>15u; h*=0x846ca68bu; h^=h>>16u;
 return float(h>>8u)/16777216.;
}

// Quintic C2 value noise (scalar fast path for raymarch/shadow queries)
float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  float a = hash(i);
  float b = hash(i + vec2(1.0, 0.0));
  float c = hash(i + vec2(0.0, 1.0));
  float d = hash(i + vec2(1.0, 1.0));
  return a + (b - a) * u.x + (c - a) * u.y + (a - b - c + d) * u.x * u.y;
}

// Quintic C2 value noise with exact analytic derivatives: (value, d/dx, d/dy)
vec3 noised(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  vec2 du = 30.0 * f * f * (f * (f - 2.0) + 1.0);
  float a = hash(i);
  float b = hash(i + vec2(1.0, 0.0));
  float c = hash(i + vec2(0.0, 1.0));
  float d = hash(i + vec2(1.0, 1.0));
  float k1 = b - a;
  float k2 = c - a;
  float k3 = a - b - c + d;
  return vec3(
    a + k1 * u.x + k2 * u.y + k3 * u.x * u.y,
    du.x * (k1 + k3 * u.y),
    du.y * (k2 + k3 * u.x)
  );
}

const mat2 R = mat2(0.8, 0.6, -0.6, 0.8);
const mat2 R2 = mat2(1.624, 1.218, -1.218, 1.624);

float fbm4(vec2 p) {
  float acc = 0.0;
  float amp = 0.52;
  vec2 q = p;
  for (int i = 0; i < 4; i++) {
    acc += amp * vnoise(q);
    q = R2 * q + vec2(17.1, -8.3);
    amp *= 0.5;
  }
  return acc;
}

float fbm3(vec2 p) {
  float v0 = vnoise(p);
  float v1 = vnoise(R * p * 2.05 + vec2(11.2, -4.7));
  float v2 = vnoise(p * 4.13 - vec2(4.7, 9.1));
  return 0.58 * v0 + 0.28 * v1 + 0.14 * v2;
}


float spine(float z){
 return -14.*band(13.,42.,z)+4.7*sin(.106*z+.18)+1.7*sin(.213*z-.61)+.65*vnoise(vec2(.41*z,3.8));
}
float crest(float z){
 return 50.+3.1*exp(-sq((z-30.)/2.95))+.09*z-25.*band(35.,91.,z)+7.25*exp(-sq((z-29.)/7.))+band(9.,24.,z)*(fbm3(vec2(z*.38,3.))-.42)*2.9+2.4*sin(.145*z+1.)+3.*exp(-sq((z-46.)/10.))+1.4*vnoise(vec2(z*.22,2.6));
}
float clearance(vec3 p){
 float z=p.z+.18*p.x*band(5.,28.,abs(p.x));
 float d=p.x-spine(z), y=p.y-crest(z);
 float b=band(1.,12.,d);
 float field=y+sqrt(.8+d*d)*(.45+.39*b);
 float rib=fbm3(vec2(p.z*.194+p.x*.091+.73*vnoise(p.xz*.31),p.x*.116));
 field-=(.38+b)*(rib-.5)*3.;
 float wind=vnoise(vec2(p.x*.35,p.z*.41));
 vec2 u=vec2(p.x*.47,p.z*1.28+.31*p.x+wind*1.25);
 float drift=fbm3(u);
 float scallop=band(.39,.72,drift);
 float outcrop=band(3.,10.,d)*band(.38,.7,rib);
 field+=outcrop*.24*(sqrt(.0003+sq(fbm3(vec2(p.z+.69*p.x,p.x-.58*p.z)*2.5)-.47))-.15);
 field-=.23*(scallop-.5)*(.3+wind)+outcrop*(1.7+1.25*fbm3(p.xz*1.2));
 // Intersecting joint systems split the exposed lee spurs.
 float bed=fbm3(vec2(.54*p.z+.28*p.x,-1.15*p.x-.56*p.z));
 float joint=fbm3(vec2(1.17*p.z+.44*p.x,.76*p.x-.22*p.z));
 float ledge=band(1.4,6.4,d)*(.22+1.42*band(.31,.72,rib));
 field-=ledge*(.44*band(.35,.63,bed)+1.04*joint-.7);
 float flay=fbm3(vec2(.81*p.x-.21*z,2.8*z+.93*p.x+2.3*wind));
 float crust=(band(.36,.61,flay)-.45)*(.013+.054*band(.38,.63,wind));
 float damage=band(.43,.69,fbm3(vec2(z*.48,8.7)));
 float reach=2.06+.72*exp(-sq((z+.8)/2.2))+1.98*vnoise(vec2(p.z*.21,5.4))-.93*damage+.61*(fbm3(vec2(z*1.9,7.8))-.5);
 float front=-smin(reach-d+.26*(y+.65)+.17*(bed-.5),d+2.25,.68);
 float top=1.8*band(10.,24.,z)+y+.13-.045*d+.038*d*d+.47*band(.3,2.5,-d)+.22*(drift-.5)+.19*damage;
 float bottom=-y-1.57+.18*d+.13*damage;
 float lip=-smin(smin(-top,-bottom,.29),-front,.255);
  float scour=fbm3(vec2(p.z*.93+.31*d,5.*(y+.12*d)+damage));
 lip+=.052*damage*band(.39,.64,scour);
 return smin(field,lip,.39)-.009*drift-crust*exp(-sq((d-.6)/3.8)-sq(z/14.))-(.011+.015*damage)*fbm3(vec2(d+.67*y,p.z*.86+.6*y)*2.1);
}
vec3 normalAt(vec3 p,float e){
 vec3 k=vec3(e,0,0);
 return normalize(vec3(clearance(p+k)-clearance(p-k),clearance(p+k.yxz)-clearance(p-k.yxz),clearance(p+k.zyx)-clearance(p-k.zyx)));
}

// Analytic seam diagnostic. Each jet stores value, dx, dy, dz.
// Differentiate the same implicit union on both sides, without a cell-sized stencil.
vec4 scalar(float a){return vec4(a,0,0,0);}
vec4 prod(vec4 a,vec4 b){return vec4(a.x*b.x,a.x*b.yzw+b.x*a.yzw);}

vec4 root(vec4 a){float r=sqrt(a.x);return vec4(r,.5*a.yzw/max(r,1e-7));}
vec4 ramp(float a,float b,vec4 u){
 float t=sat((u.x-a)/(b-a));
 return vec4(t*t*(3.-2.*t),u.yzw*6.*t*(1.-t)/(b-a));
}
vec4 wave(vec4 u){return vec4(sin(u.x),cos(u.x)*u.yzw);}
vec4 bell(vec4 u){return exp(-sq(u.x))*vec4(1.,-2.*u.x*u.yzw);}
vec4 noiseJet(vec4 a,vec4 b){
 vec3 n=noised(vec2(a.x,b.x));
 return vec4(n.x,n.y*a.yzw+n.z*b.yzw);
}
vec4 layers(vec4 a,vec4 b){
 return .58*noiseJet(a,b)+.28*noiseJet(2.05*(.8*a-.6*b)+scalar(11.2),2.05*(.6*a+.8*b)-scalar(4.7))
       +.14*noiseJet(4.13*a-scalar(4.7),4.13*b-scalar(9.1));
}
vec4 roundedMax(vec4 a,vec4 b,float k){
 float w=sat(.5+.5*(b.x-a.x)/k);
 return mix(a,b,w)+scalar(k*w*(1.-w));
}
vec4 surfaceJet(vec3 p){
 vec4 X=vec4(p.x,1,0,0),Y=vec4(p.y,0,1,0),Z=vec4(p.z,0,0,1);
 vec4 z=Z+.18*prod(X,ramp(5.,28.,X*sign(X.x)));
 vec4 d=X+14.*ramp(13.,42.,z)-4.7*wave(.106*z+scalar(.18))-1.7*wave(.213*z-scalar(.61))-.65*noiseJet(.41*z,scalar(3.8));
 vec4 y=Y-scalar(50.)-3.1*bell((z-scalar(30.))/2.95)-.09*z+25.*ramp(35.,91.,z)-7.25*bell((z-scalar(29.))/7.)
        -2.9*prod(ramp(9.,24.,z),layers(z*.38,scalar(3.))-scalar(.42))
        -2.4*wave(.145*z+scalar(1.))-3.*bell((z-scalar(46.))/10.)-1.4*noiseJet(.22*z,scalar(2.6));
 vec4 b=ramp(1.,12.,d);
 vec4 field=y+prod(root(scalar(.8)+prod(d,d)),scalar(.45)+.39*b);
 vec4 rib=layers(.194*Z+.091*X+.73*noiseJet(.31*X,.31*Z),.116*X);
 field-=3.*prod(scalar(.38)+b,rib-scalar(.5));
 vec4 wind=noiseJet(.35*X,.41*Z);
 vec4 drift=layers(.47*X,1.28*Z+.31*X+1.25*wind);
 vec4 outcrop=prod(ramp(3.,10.,d),ramp(.38,.7,rib));
 vec4 cut=layers((Z+.69*X)*2.5,(X-.58*Z)*2.5)-scalar(.47);
 field+=.24*prod(outcrop,root(scalar(.0003)+prod(cut,cut))-scalar(.15));
 field-=.23*prod(ramp(.39,.72,drift)-scalar(.5),scalar(.3)+wind)+prod(outcrop,scalar(1.7)+1.25*layers(X*1.2,Z*1.2));
 vec4 bed=layers(.54*Z+.28*X,-1.15*X-.56*Z);
 vec4 joint=layers(1.17*Z+.44*X,.76*X-.22*Z);
 vec4 ledge=prod(ramp(1.4,6.4,d),scalar(.22)+1.42*ramp(.31,.72,rib));
 field-=prod(ledge,.44*ramp(.35,.63,bed)+1.04*joint-scalar(.7));
 vec4 flay=layers(.81*X-.21*z,2.8*z+.93*X+2.3*wind);
 vec4 crust=prod(ramp(.36,.61,flay)-scalar(.45),scalar(.013)+.054*ramp(.38,.63,wind));
 vec4 damage=ramp(.43,.69,layers(z*.48,scalar(8.7)));
 vec4 reach=scalar(2.06)+.72*bell((z+scalar(.8))/2.2)+1.98*noiseJet(.21*Z,scalar(5.4))-.93*damage+.61*(layers(z*1.9,scalar(7.8))-scalar(.5));
 vec4 front=roundedMax(d-reach-.26*(y+scalar(.65))-.17*(bed-scalar(.5)),-d-scalar(2.25),.68);
 vec4 top=1.8*ramp(10.,24.,z)+y+scalar(.13)-.045*d+.038*prod(d,d)+.47*ramp(.3,2.5,-d)+.22*(drift-scalar(.5))+.19*damage;
 vec4 bottom=-y-scalar(1.57)+.18*d+.13*damage;
 vec4 lip=roundedMax(roundedMax(top,bottom,.29),front,.255);
  vec4 scour=layers(.93*Z+.31*d,5.*(y+.12*d)+damage);
 lip+=.052*prod(damage,ramp(.39,.64,scour));
 float w=sat(.5+.5*(field.x-lip.x)/.39);
 return mix(field,lip,w)-scalar(.39*w*(1.-w))-.009*drift-prod(crust,prod(bell((d-scalar(.6))/3.8),bell(z/14.)))
       -prod(scalar(.011)+.015*damage,layers((d+.67*y)*2.1,(.86*Z+.6*y)*2.1));
}

// 2:1 balanced quadtree patch & edge-stitching overlay (uOpen > 0.5)
vec4 patchOverlay(vec2 q, float px, vec3 p) {
  float lineW = max(0.045, 1.55 * px);

  // Primary LOD transition boundary at z = 0.0 (Fine LOD z < 0 | Coarse LOD z > 0)
  float seamDist = abs(q.y);
  float seamCore = 1.0 - smoothstep(lineW * 0.85, lineW * 2.15, seamDist);
  float seamGlow = exp(-sq(seamDist / max(0.28, 3.2 * px))) * 0.52;

  // 2:1 balanced quadtree patch macro-grid: 12m patches on fine side (z < 0), 24m on coarse side (z > 0)
  float patchSize = (q.y < 0.0) ? 12.0 : 24.0;
  vec2 gp = abs(fract(q / patchSize + 0.5) - 0.5) * patchSize;
  float patchDist = min(gp.x, gp.y);
  float patchFade = 1.0 - band(40.0, 160.0, length(q));
  float patchLine = (1.0 - smoothstep(lineW * 0.70, lineW * 1.70, patchDist)) * patchFade;

  // Underlying vertex mesh wireframe: 1.5m quads (z < 0) -> 2:1 stitching strip [-1.5, 0] -> 3.0m quads (z > 0)
  float fineCell = 1.5;
  float coarseCell = 3.0;
  float meshW = max(0.028, 1.25 * px);

  float meshDist;
  if (q.y >= 0.0) {
    vec2 gc = abs(fract(q / coarseCell + 0.5) - 0.5) * coarseCell;
    meshDist = min(gc.x, gc.y);
  } else if (q.y <= -fineCell) {
    vec2 gf = abs(fract(q / fineCell + 0.5) - 0.5) * fineCell;
    meshDist = min(gf.x, gf.y);
  } else {
    float fx = fract(q.x / coarseCell);
    float fz = -q.y / fineCell;
    float dX = min(fx, 1.0 - fx) * coarseCell;
    float dZ = min(fz, 1.0 - fz) * fineCell;
    float dDiag = abs(fz - (1.0 - abs(2.0 * fx - 1.0))) * (fineCell * 0.7071);
    meshDist = min(min(dX, dZ), dDiag);
  }
  float meshFade = 1.0 - band(16.0, 68.0, length(q));
  float meshLine = (1.0 - smoothstep(meshW * 0.55, meshW * 1.45, meshDist)) * 0.55 * meshFade;

  // Continuous iso-elevation contours crossing z = 0 to prove unbroken slope & height
  float elevRing = abs(fract(p.y * 0.25 + 0.5) - 0.5) * 4.0;
  float elevLine = (1.0 - smoothstep(meshW * 0.6, meshW * 1.5, elevRing)) * exp(-sq(q.y / 9.0)) * 0.40;

  vec3 fineTint = vec3(0.10, 0.46, 0.82);
  vec3 coarseTint = vec3(0.86, 0.46, 0.12);
  vec3 zoneTint = (q.y < 0.0) ? fineTint : coarseTint;
  vec3 wireCol = (q.y < 0.0) ? vec3(0.10, 0.32, 0.58) : vec3(0.55, 0.28, 0.08);

  vec3 col = zoneTint * 0.48;
  float alpha = 0.12 * meshFade;

  col = mix(col, wireCol, meshLine);
  alpha = max(alpha, meshLine * 0.78);

  col = mix(col, vec3(0.88, 0.68, 0.14), elevLine);
  alpha = max(alpha, elevLine * 0.85);

  col = mix(col, vec3(0.95, 0.48, 0.08), patchLine);
  alpha = max(alpha, patchLine * 0.90);

  vec3 seamCol = vec3(0.012, 0.64, 1.36);
  col = mix(col, seamCol, sat(seamCore + seamGlow));
  alpha = max(alpha, sat(seamCore * 0.98 + seamGlow));

  return vec4(col, sat(alpha));
}


// Glacial arêtes split by hanging basins, units in km.
float rock(vec2 p){
 vec2 a=p+vec2(.12,.08)*(fbm3(p*3.)-.5);
 float peak=.661-length((a-vec2(1.54,3.83))*vec2(.94,.85));
 peak=max(peak,.439-length((a-vec2(1.16,3.95))*vec2(1.45,.78)));
 peak=max(peak,.35-length(a-vec2(2.81,3.62)));
 peak=max(peak,.33-length(a-vec2(-1.94,3.23)));
 peak=max(peak,.082-.22*exp(-sq((a.x-.42)/.61))-abs(a.y-3.66)*.64);
 float r=0.;
 vec2 b=R*a*vec2(2.45,1.65);
 float amp=.32+.22*band(.24,1.42,abs(a.x));
 for(int i=0;i<6;i++){
  float f=abs(vnoise(b)-.51);
  r+=amp*(.2-f);
  amp*=.49;b=R2*b+13.2;
 }
 return peak+r-.21;
}
vec3 distant(vec3 v,float phase,vec3 sun){
 vec3 c=mix(vec3(1.48,1.04,.73),vec3(.061,.178,.35),band(-.122,.282,v.y));
 vec2 air=v.xz/(.16+max(0.,v.y));
 air=R*air*vec2(1.56,2.36);
 vec2 track=air-vec2(.08*phase,0);
 vec2 warp=vec2(fbm3(air),1.57*fbm3(air*.69));
 float cirrus=mix(fbm4(track+warp),fbm4(track+warp+vec2(.08,0)),band(.15,.85,phase));
 c=mix(c,vec3(1.5,1.1,.87),.17*band(.47,.76,cirrus)*band(.02,.16,v.y));
 float forward=pow(sat(dot(v,sun)),18.);
 c+=vec3(1.3,.86,.49)*forward;
 float t=1.65;
 vec2 dir=vec2(v.x,abs(v.z));
 if(v.z<0.)dir=mat2(.96,.28,-.28,.96)*dir;
 for(int i=0;i<95;i++){
  vec2 q=dir*t;
  float a=rock(q);
  float h=t*v.y-a;
  if(h<.003){
   float e=max(.0065,1.4*t/uResolution.y);
   vec3 n=normalize(vec3(a-rock(q+vec2(e,0)),e,a-rock(q+vec2(0,e))));
   float l=sat(dot(n,normalize(vec3(sun.x,sun.y+.13,sun.z))));
   float snow=band(.44,.78,n.y+.1*a);
   vec3 mountain=(vec3(.11,.18,.35)+l*vec3(1.22,.95,.67))*(.2+.8*snow);
   c=mix(mountain,vec3(.435,.574,.79)+vec3(.36,.26,.18)*forward,min(.88,sat(.48-.21*a+.22*band(3.,5.,t)+.127*(1.-band(-.65,.11,v.x))+.17*forward)));
   break;
  }
  t+=max(.004,h*.28);
  if(t>5.7)break;
 }
 return c;
}
// Two overlapping parcels of windborne snow, carried downwind at 5 m/s.
float gust(vec2 q,float phase){
 vec2 adv=vec2(4.8,0);
 float a=fbm4(q-phase*adv);
 float b=fbm4(q+(1.-phase)*adv);
 return mix(a,b,band(.18,.82,phase));
}
float spray(vec3 ro,vec3 rd,float endT,float phase){
 float sum=0.;
 // Integrate only the portion of the view ray in the release zone.
 float rz=abs(rd.z)<.0001?(rd.z<0.?-.0001:.0001):rd.z;
 vec2 ends=(vec2(-11.,7.)-ro.z)/rz;
 float start=max(0.,min(ends.x,ends.y));
 float stop=min(endT,max(ends.x,ends.y));
 if(start>=stop)return 0.;
 float stepT=(stop-start)/184.;
 for(int i=0;i<184;i++){
  float t=start+(float(i)+.5)*stepT;
  float z=ro.z+t*rd.z;
  float segment=stepT/.32;
  vec3 p=ro+t*rd;
  float d=p.x-spine(z);
  if(d<0.||d>21.)continue;
  float y=p.y-crest(z)-.205*d+.01*d*d+.21;
  float h=.185+.077*d;
  if(abs(y)>3.*h)continue;
  float source=exp(-sq((z+1.5)*.36))+.105*exp(-sq((z+7.2)*.82));
  vec2 uv=vec2(p.x*.32+z*.077,y*1.82+z*.09);
  float g=.72*gust(uv+fbm3(uv*.73)*.65,phase)+.28*gust(uv*vec2(1.,1.83)+11.39,phase);
  sum+=segment*source*exp(-sq(y/h))*band(.39,.59,g)*band(.2,3.,d)*(1.-band(4.,21.,d));
 }
 return 1.-exp(-sum*.073);
}

// ACES fitted transform (Stephen Hill / Baking Lab, MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
  const mat3 m2 = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

void main() {
  int camMode = (uCamMode != 0) ? uCamMode : uView;
  int lightMode = (uLightMode != 0) ? uLightMode : uLight;
  float openDiag = smoothstep(0.15, 0.50, max(uOpen, (uDebug == 1) ? 1.0 : 0.0));
  bool neutral = (lightMode == 1);


 float phase=fract(uTime/3.);
 vec3 eye=vec3(3.65,56.1,-19.8),look=vec3(.9,52.1,2.);
 if(camMode==1){eye=vec3(1.92,53.75,-6.65);look=vec3(1.98,52.57,0.);}
 if(camMode==2){eye=vec3(24.,60.,40.);look=vec3(-1.,50.,-2.);}

  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  }

  vec3 f = normalize(look - eye);
  vec3 right = normalize(cross(abs(f.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), f));
  vec3 up = cross(f, right);
  eye += uSlide * right;

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / max(1.0, uResolution.y);
  vec3 v = normalize(f + 0.50 * (uv.x * right + uv.y * up));


 vec3 sun=normalize(vec3(-.95,.176,.154));
 if(lightMode==2)sun=normalize(vec3(-.92,.15,-.3+.31*sin(TAU*phase)));
 if(lightMode==3)sun=normalize(vec3(-.25,.23,.96));
 float t=0.,lo=0.;
 bool hit=false;
 for(int i=0;i<1300;i++){
  vec3 p=eye+t*v;
  if(t>145.) break;
  float h=clearance(p);
  if(h<max(.002,t*.00028)){hit=true;break;}
  lo=t;t+=max(.00036+t*.0001,h*(uReference?.077:.165));
 }
 vec3 c=vec3(0);
 if(!hit){
  vec3 delta=(right+.49*up)*.25/uResolution.y;
  c=.5*(distant(normalize(v+delta),phase,sun)+distant(normalize(v-delta),phase,sun));
 }
 if(hit){
  for(int i=0;i<5;i++){
   float m=(lo+t)*.5;
   if(clearance(eye+m*v)<max(.002,m*.00028))t=m;else lo=m;
  }
  vec3 p=eye+t*v;
  float px=t/uResolution.y;
  vec3 n=normalAt(p,.012+px*.5);
  vec3 geo=n;
  vec3 q=p; mat3 turn=mat3(1.);
  float grain=0.;
  vec3 g=vec3(0);
  float hz=3.8;
  for(int i=0;i<4;i++){
   float filterW=1.-band(.23,1.,px*hz);
   mat3 basis=mat3(.36,.48,-.8,-.8,.60,0.,.48,.64,.60);
   vec3 w=basis*q*hz;
   vec3 cell=floor(w), f=fract(w);
   vec3 a=noised(w.xy+cell.z*vec2(37.,19.));
   vec3 b=noised(w.xy+(cell.z+1.)*vec2(37.,19.));
   float u=f.z*f.z*(3.-2.*f.z);
   grain+=filterW*(mix(a.x,b.x,u)-.5);
   g+=filterW*(vec3(mix(a.yz,b.yz,u),6.*(b.x-a.x)*f.z*(1.-f.z))*basis*turn);turn=basis*turn;
   q=basis*q+11.3;
   hz*=2.35;
  }
  n=normalize(n-.034*(g-n*dot(g,n)));
  // Oblique bedding exposed across scarps; wind crust on the open slope.
  float wall=band(.32,.93,1.-geo.y)*band(1.8,5.,p.x-spine(p.z));
  vec2 strata=vec2(dot(p,vec3(.62,.19,1.)),dot(p,vec3(-.52,1.48,.27)));
  vec3 split=noised(R*strata*2.3+1.65*fbm3(p.zy*1.9));
  vec3 chip=noised((R*strata)*8.9);
  vec3 cleft=vec3(.62,.19,1.)*split.y+vec3(-.52,1.48,.27)*split.z;
  n=normalize(n-wall*(.29*cleft+.16*vec3(chip.y,chip.z,chip.y-chip.z)+.088*g)*(1.-band(.038,.13,px)));
  float sh=1.,s=.032;
  for(int i=0;i<54;i++){
   float h=clearance(p+.026*geo+s*sun);
   sh=min(sh,10.*h/s);
   if(sh<max(.002,t*.00028)||s>25.)break;
   s+=max(.035,.42*h);
  }
  c=vec3(.146,.273,.461)*(.64+.36*n.y+.15*n.z)+vec3(3.18,2.13,1.27)*sat(dot(n,sun))*sat(sh);
  float lee=p.x-spine(p.z);
  float slopeN=normalAt(p,.22).y;
 float rockMask=band(3.5,6.,lee)*(1.-band(.39,.78,mix(slopeN,n.y,.31)+.18*(fbm3(p.xz*2.)-.5)));
  rockMask*=.76+.24*band(.32,.65,split.x);
  c*=1.+wall*(.26*(split.x-.5)+.19*(chip.x-.5));
  float ao=0.;
  for(int i=0;i<4;i++){
   float h=.16*exp2(float(i)*1.5);
   ao+=sat(1.-clearance(p+n*h)/h);
  }
  float jointField=fbm3((R*p.zy)*1.94);
  float shelter=0.;
  for(int i=0;i<4;i++){
    float r=.24*exp2(float(i));
    shelter+=sat(1.-clearance(p+geo*.08+vec3(-.26,.94,.14)*r)/r);
  }
  c*=exp(-.107*shelter-.245*ao+.043*grain)*mix(vec3(1.),vec3(.32,.28,.25)*(.38+1.35*fbm3(vec2(.81*p.z+.74*p.x,p.y-.42*p.z)*4.8+2.3*jointField)),rockMask);
  float rim=pow(sat(dot(v,sun)),6.)*exp(-sq((lee-2.35)*.63))*sat(1.-abs(dot(v,geo)));
  c+=vec3(.36,.65,.82)*rim*(1.-rockMask);
  c=mix(c,vec3(.55,.69,.86),.78*band(21.,142.,t));
  // Fade the local metre-scale model into the remote kilometre-scale massif.
  if(t>89.)c=mix(c,distant(v,phase,sun),band(89.,144.,t));
  if(openDiag>0.){vec4 o=patchOverlay(p.xz,px,p);c=mix(c,o.rgb,sat(o.a*1.42)*openDiag);}
  if(uDebug==2)c=normalize(surfaceJet(p).yzw)*.5+.5;
 }else if(uDebug==2)c=vec3(0);
 if(uDebug!=2 && openDiag<1.)c=mix(c,vec3(1.78,1.66,1.54),spray(eye,v,hit?t:145.,phase)*(1.-openDiag));
 if(uDebug!=2)c=aces(c);
 c=pow(max(c,vec3(0)),vec3(1./2.2));
 if(neutral)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
