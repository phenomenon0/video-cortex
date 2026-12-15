#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-54-sandstone-fin-windows
// Credits:
// Hash without Sine adapted from David Hoskins (MIT, https://www.shadertoy.com/view/4djSRW).
// Polynomial smin/smax and tetrahedral SDF normals adapted from Inigo Quilez (MIT, https://iquilezles.org/).
// ACES fitted RRT/ODT transform by Stephen Hill, Baking Lab (MIT, https://github.com/TheRealMJP/BakingLab).
// Sandstone fin maze SDF, inclined resistant bedding relief, through-going arch window CSG,
// dual-sided SDF thickness probe, angular desert talus, and diagnostics are original derivations.
precision highp float;
precision highp int;

// Bare sandstone fin maze: parallel tectonic-joint fins, inclined resistant sandstone beds,
// breached fins with true 3D through-going arch windows, thickness-sensitive shading,
// and dual-sided silhouettes.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless atmospheric loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = dry desert sandstone; > 0.5 = post-storm damp sandstone sheen
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Macro close-up of breached arch window & inclined beds
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse (opposite-side silhouettes through windows)
uniform int uLight;       // 0 = Default sun, 1 = High midday sun, 2 = Low raking alternate sun
uniform int uDebug;       // 0 = Beauty, 1 = Local fin thickness + inclined beds + arch rims, 2 = Dual-sided face/landform map
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary traversal & near-field bedding precision
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR  = 660.0;
const float HAZE = 890.0;

// Fin coordinate basis: parallel tectonic joints striking WSW-ENE (~16 deg off X), stacked along ~Z
const float FIN_ANG = 0.28;
const vec2 FIN_ALONG = vec2( cos(FIN_ANG),  sin(FIN_ANG));
const vec2 FIN_PERP  = vec2(-sin(FIN_ANG),  cos(FIN_ANG));
const float FIN_SPACING = 18.;

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

// Polynomial smooth min/max (Inigo Quilez, MIT)
float smin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - 0.25 * h * h * k;
}

float smax(float a, float b, float k) {
  return -smin(-a, -b, k);
}

// Hash without Sine (David Hoskins, MIT)
float hash12(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}

vec2 hash22(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.xx + p3.yz) * p3.zy);
}

float hash11(float p) {
  p = fract(p * 0.1031);
  p *= p + 33.33;
  p *= p + p;
  return fract(p);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  vec2 u = f * f * (3.0 - 2.0 * f);
  float a = hash12(i);
  float b = hash12(i + vec2(1.0, 0.0));
  float c = hash12(i + vec2(0.0, 1.0));
  float d = hash12(i + vec2(1.0, 1.0));
  return a + (b - a) * u.x + (c - a) * u.y + (a - b - c + d) * u.x * u.y;
}

const mat2 R2 = mat2(0.8, 0.6, -0.6, 0.8);

float fbm3(vec2 p) {
  float s = 0.56 * vnoise(p);
  p = R2 * p * 2.04 + vec2(11.3, -7.8);
  s += 0.28 * vnoise(p);
  p = R2 * p * 2.06 + vec2(-6.1, 13.2);
  s += 0.16 * vnoise(p);
  return s;
}

float fbm4(vec2 p) {
  float s = 0.52 * vnoise(p);
  p = R2 * p * 2.03 + vec2(17.1, -8.3);
  s += 0.26 * vnoise(p);
  p = R2 * p * 2.06 + vec2(-6.4, 14.9);
  s += 0.14 * vnoise(p);
  p = R2 * p * 2.04 + vec2(9.2, -12.7);
  s += 0.08 * vnoise(p);
  return s;
}

float finWarpU(float v) {
  return 1.55 * sin(v * 0.036 + 0.4) + 0.65 * cos(v * 0.078 - 1.1);
}

vec2 toFinUV(vec2 xz) {
  float v = dot(xz, FIN_ALONG);
  float u = dot(xz, FIN_PERP) + finWarpU(v);
  return vec2(u, v);
}

vec3 finToWorld(float u, float v, float y) {
  float uRaw = u - finWarpU(v);
  vec2 xz = uRaw * FIN_PERP + v * FIN_ALONG;
  return vec3(xz.x, y, xz.y);
}

float strataCoord(vec3 p){
 return p.y-.195*p.x-.09*p.z+.45*sin(.17*p.x+.055*p.z);
}
float block(vec3 p,vec3 b,float r){
 vec3 d=abs(p)-b+r;
 return length(max(d,0.))+min(0.,max(d.x,max(d.y,d.z)))-r;
}
// Broken slabs bedded into the sand. Each clast stays within its cell.
float scree(vec2 uv,float y,float size,float seed){
 // Sheared joint debris fans with local transport directions.
 vec2 local=uv+vec2(.63*sin(.91*uv.y+.41*uv.x),.44*sin(.74*uv.x-.29*uv.y))*(1.-band(1.2,3.2,size));
 vec2 a=local/size+seed;
 a+=vec2(.36*sin(1.32*a.y),.31*sin(a.x*1.57+.5*a.y))*(1.-.72*band(.4,2.,size));
 vec2 cell=floor(a);
 vec2 rnd=hash22(cell+seed);
 float radius=.039+.323*rnd.x*rnd.x;
 vec2 offset=(hash22(cell-17.6)-.5)*(.89-2.*radius);
 vec2 f=fract(a)-.5-offset;
 vec2 origin=(cell+.5+offset-seed)*size;
 float family=vnoise(origin*.19);
 family+=.26*(vnoise(origin*.67)-.5);
 float wash=abs(origin.x-.4*origin.y+1.65*sin(origin.y*.56)-3.);
 family-=.43*(1.-band(.4,2.2,wash));
 float spread=band(.46,.76,family+.22*(1.-band(1.,9.,abs(origin.y))));
 float lobe=fbm3(.34*origin+seed);
 radius*=spread*(.45+.55*band(.27,.57,lobe));
 if(size>2.)radius*=.98;
 else radius*=.5+.5*band(.23,.52,vnoise(origin*.54));
 if(radius<.038)return size*.5+max(y,0.);
 float ang=4.8*rnd.y+3.8*family+1.28*lobe;
 vec2 dir=vec2(cos(ang),sin(ang));
 vec3 p=vec3(dot(f,dir),y/size-.17*radius,dot(f,vec2(-dir.y,dir.x)));
 p.y+=p.x*(rnd.y-.5)*.79;
 float d=block(p,radius*vec3(.91,.13+.41*rnd.y,.27+.41*rnd.x),radius*(.064+.084*rnd.x));
 d=max(d,dot(p,vec3(-.53,.66,.48))-radius*.59);
 d=max(d,dot(p,vec3(.63,.59,-.51))-radius*(.36+.37*rnd.x));
 if(size>1. && d<.16)
   d+=.027*(vnoise(uv*6.27+y*3.)-.5)+.058*(vnoise(uv*1.44-y*.82)-.5);
 return d*size;
}
struct HitMeta{float matType,finId,sideSign,thickEst,archRim,strataZ,slabMask;};
float mapScene(vec3 p,bool needMeta,out HitMeta m){
 vec2 uv=toFinUV(p.xz);
 float u=uv.x,x=uv.y,y=p.y,b=strataCoord(p);
 float h=y>6.?2.9:.28+1.14*fbm3(p.xz*.09)+1.73*exp(-sq(u/5.));
 // Apron grading down from the buttress into the wash.
 h+=1.65*band(8.,14.,x)*(1.-band(4.,15.,abs(u)));
 if(y<5.8){
   float wash=u+.52*x+12.4+1.2*sin(.59*x);
   h+=.44*fbm3(p.xz*.43)-.41*exp(-sq(wash/1.8));
   h+=1.43*exp(-sq((x+10.)/5.)-sq((u+4.2)/3.9));
 }
 float ground=y-h;
 float k=clamp(floor((u+9.)/FIN_SPACING),-1.,2.);
 float z=u-FIN_SPACING*k;
 float d=abs(z)-6.,rim=50.;
 if(k!=0.)d=max(d,(k<0.?30.:33.)-abs(x)-.15*abs(y));
 if(d<3.1){
  vec2 q=vec2(x+.31*z,b);
  float erode=1.6*(vnoise(q*.26)-.5)+.34*(fbm3(q*.89)-.5);
  float beds=.63*(vnoise(vec2(b*.66,x*.08))-.5);
  float fissure=abs(x+.12*y-12.2+.21*erode);
  float w=z+erode+beds-.37*band(.0,.92,fissure)*band(8.,12.,x);
  w+=.43*exp(-sq((b-6.7)/.43))*band(-5.,7.,x);
  // Sacrificial joint faces and an exfoliating lip at the left abutment.
  float fault=x+.24*y+.23*erode+6.3;
  float stepFace=band(-.15,.13,fault);
  w+=1.13*band(7.,11.,y)*(1.-stepFace)*band(-11.,-6.,fault);
  w-=.61*exp(-abs(fault)*2.7)*band(7.,11.,y);
  w+=.44*band(12.08,12.73,b+.43*erode)*(1.-band(13.1,14.3,b))*band(3.,10.,abs(x));
  float X=x+.13*y+.4*erode;
  if(k==0.){
   d=block(vec3(x,y-6.98-.15*x+.52*sin(.43*x+.3),w),vec3(18.,10.,2.25),2.);
   d=smin(d,block(vec3(X-14.,y-7.4-.21*x,w-.6),vec3(5.25,12.5,3.3),2.2),1.6);
   d=smin(d,block(vec3(X+11.,y-7.,w+.55),vec3(5.,12.5,3.7),2.3),2.);
   vec2 a=vec2((x+1.3-.26*z-.13*(y-8.))*.72,y-8.5-.08*x);
   rim=smax(length(a)-5.,4.05-b,.94);
   rim=min(rim,length(vec2(x-11.38-.49*z+.1*y,(b-10.7)*.76))-2.12);
   d=smax(d,-rim,.72);
   d=smax(d,min(.17-abs(fault),y-12.1+.21*z),.14);
   d=smax(d,y-21.45+.15*max(x-11.,-3.)+.62*erode+1.96*band(13.3,14.35,X),1.03);
   d=smax(d,y-18.7+.64*min(x+9.,2.)+.45*erode-8.*band(-6.,-3.,x),.72);
  }else{
   float side=k<0.?35.:k==1.?43.:55.;
   d=block(vec3(abs(X)-side-11.,y-5.,w),vec3(11.,8.+4.*sin(.17*x+k),3.5),2.4);
  }
  float cut=min(abs(X-14.7+.06*y),abs(X+9.3-.21*y));
  d=smax(d,min(.47-cut,y-15.4+.46*erode),.35);
  // Bed partings deepen on exposed buttresses, lens out across the bridge.
  float seam=abs(b-8.24+.18*erode+.16*sin(.79*x+.71*z));
  float split=abs(b-14.71-.43*erode+.23*sin(.35*x));
  d+=.135*exp(-4.*seam)+.19*exp(-3.7*split);
  float spall=fbm3(vec2(x-.61*z,b+.72*z)*1.15);
  float decay=.21+.67*band(.36,.67,spall)*band(.03,.31,beds+.14);
  d+=.081*band(.41,.69,spall)+.114*decay*(fbm3(vec2(x+.91*z,1.7*b-.59*z)*2.7)-.5);
  d+=.61*erode-.64*beds+.037*decay*(fbm3(vec2(x+z*.53,b*1.6)*2.1)-.5);
 }
 float debris=ground-1.45;
 if(ground<1.85){
   debris=scree(R2*p.xz,ground,3.25,7.);
   if(ground<1.18)debris=min(debris,scree(p.xz,ground,1.94,73.));
   if(ground<.64)debris=min(debris,scree(vec2(dot(p.xz,vec2(.93,.368)),dot(p.xz,vec2(-.368,.93))),ground,.87,34.));
   if(ground<.17 && abs(uv.x)<36.)debris=min(debris,scree(R2*p.xz,ground,.31,47.));
 }
 if(needMeta)m=HitMeta(d<ground?0.:1.,k,sign(z),5.,1.-band(0.,2.,rim),b,debris<ground?1.:0.);
 // Bound approach to adjacent joint planes even when the current fin ends.
 if(abs(z)<=9. && abs(u)<27.)d=min(d,13.-abs(z));
 return min(debris,smin(ground,d,.18));
}
float mapDist(vec3 p) {
  HitMeta dummy;
  return mapScene(p, false, dummy);
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez, MIT; prompt.md H.2)
vec3 calcNormal(vec3 p, float eps) {
  const vec2 k = vec2(1.0, -1.0);
  return normalize(
    k.xyy * mapDist(p + k.xyy * eps) +
    k.yyx * mapDist(p + k.yyx * eps) +
    k.yxy * mapDist(p + k.yxy * eps) +
    k.xxx * mapDist(p + k.xxx * eps)
  );
}

// Direct 3D SDF thickness probe along inward normal -N (metres)
float probeWallThickness(vec3 p, vec3 N, float structuralEst) {
  float solidAccum = 0.0;
  const float depths[4] = float[4](0.50, 1.30, 2.50, 4.10);
  const float weights[4] = float[4](0.75, 1.00, 1.35, 1.80);
  for (int i = 0; i < 4; i++) {
    float dIn = mapDist(p - N * depths[i]);
    float occ = 1.0 - band(-0.12, 0.28, dIn);
    solidAccum += occ * weights[i];
  }
  return mix(structuralEst, solidAccum, 0.62);
}

// ============================================================================
// Seamless 3.0s High-Desert Sky
// ============================================================================
// Two overlapping advected cloud fields. Both velocity and opacity match at wrap.
float cirrus(vec2 p,float phase){
 vec2 wind=vec2(.54,-.085);
 vec2 q=p-phase*wind;
 float a=fbm4(q+.74*fbm3(q*.59));
 float b=fbm4(q+wind+.74*fbm3((q+wind)*.59));
 return mix(a,b,band(.0,1.,phase));
}
vec3 skyColor(vec3 v,vec3 sun,float phase,bool neutral){
 float y=max(.001,v.y);
 float glow=pow(max(.0,dot(v,sun)),7.);
 vec3 sky=mix(vec3(1.64,1.24,.89),vec3(.036,.143,.263),1.-exp(-6.6*y));
 sky+=glow*vec3(1.1,.68,.38);
 vec2 q=v.xz/(y+.12);
 q=q*vec2(3.7,2.9)+vec2(6.4,3.7);
 float layer=cirrus(q,phase);
 float wisps=cirrus(2.34*q+5.1,phase);
 float fray=cirrus(6.13*q+18.4,phase);
 float opacity=band(.487,.71,layer*.59+wisps*.29+fray*.12)*band(.056,.27,y);
 return mix(sky,vec3(1.95,1.53,1.19)*(.48+.56*wisps+.42*fray),opacity*.65);
}
float cloudDapple(vec2 xz,float phase){
 return .72+.28*band(.34,.63,cirrus(xz*.071+11.,phase));
}
vec3 thicknessPalette(float thMetres) {
  float t = sat((thMetres - 0.35) / 4.4);
  vec3 thinC = vec3(0.98, 0.92, 0.42);
  vec3 midC  = vec3(0.92, 0.38, 0.24);
  vec3 deepC = vec3(0.20, 0.18, 0.40);
  return (t < 0.45) ? mix(thinC, midC, t / 0.45) : mix(midC, deepC, (t - 0.45) / 0.55);
}

// ACES fitted transform (Stephen Hill, Baking Lab, MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(
    0.59719, 0.07600, 0.02840,
    0.35458, 0.90834, 0.13383,
    0.04823, 0.01566, 0.83777
  );
  const mat3 m2 = mat3(
     1.60475, -0.10208, -0.00327,
    -0.53108,  1.10813, -0.07276,
    -0.07367, -0.00605,  1.07602
  );
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

// Far escarpments sampled where the ray crosses successive basin planes.
vec3 basin(vec3 eye,vec3 rd,vec3 sun,vec3 c,out float zone){
 zone=0.;
 if(rd.y>.24)return c;
 for(int j=3;j>=1;j--){
  float id=float(j),range=id==1.?128.:id==2.?330.:810.;
  float t=(range-sign(rd.z)*eye.z)/max(abs(rd.z),.05);
  vec3 p=eye+t*rd;
  float x=p.x/range+(rd.z<0.?2.43:0.);
  if(rd.z<0.)x+=id*.41;
  float n=fbm4(vec2(x*3.6,18.1*id));
  float scarp=band(.51,.55,n);
  float h=.012+.072*n+.06*scarp+.022*band(.61,.63,n)+.024*(id-2.);
  if(j==1){
   float tip=abs(x-.117);
   float shelf=band(.23,.45,x);
   h=.007+.025*n+.013*band(.42,.63,n)+.029*shelf;
   h+=.077*(1.-band(.011,.028,tip+.008*vnoise(vec2(x*95.,7.))));
   h+=.021*(1.-band(.004,.011,abs(x-.111)));
   h+=.042*(1.-band(.065,.137,abs(x-.54)))*band(.4,.62,n);
   h+=.049*band(.52,.57,n)*(1.-band(.05,.18,x));
  }
  h+=.009*fbm3(vec2(x*60.,id));
  float y=p.y/range;
  if(rd.z<0.) h*=.6+.42*band(.44,.92,n);
  if(j==2) h+=.029*fbm4(vec2(17.*x,14.))-.041*exp(-sq((x-.21)/.21));
  if(j==1)h+=.046*exp(-sq((x-.129)/.066))+.008*fbm4(vec2(167.*x,8.));
  if(j==2)h+=.064*band(.17,.37,x)-.051*band(.43,.49,x);
  if(j==3)h+=.049*fbm4(vec2(25.*x,14.));
  float mask=1.-band(h-.0017,h+.0017,y);
  float rough=fbm3(vec2(86.*x+1.31*y,54.*y));
  float light=.31+.69*band(.37,.63,rough);
  light*=.46+.54*band(.18,.8,fbm3(vec2(160.*x+1.3*rough,27.*y)));
  vec3 rock=mix(vec3(.62,.29,.165),vec3(.21,.078,.065),band(.003,.054,y)*light);
  rock=mix(rock,vec3(.36,.143,.083),1.-band(-.055,.025,y));
  rock*=.56+.76*rough+.27*vnoise(vec2(x*12.,y*214.+.61*rough));
  vec3 air=mix(vec3(.248,.31,.461),vec3(.95,.76,.62),band(.15,.35,y));
  c=mix(c,mix(rock,air,1.-exp(-range/396.)),mask);
  zone=max(mask,zone);
 }
 return c;
}

void main() {
  float phase = fract(uTime / 3.0);


  vec3 eye, look;
  if (uView == 1 || (uView == 0 && uCamMode == 1)) {
    // Macro close-up: framing the grand fractured arch window, inclined resistant beds & bright desert sky through window!
    eye  = finToWorld(-14.6, -1.4,  6.5);
    look = finToWorld(  4.5,  7.2,  11.9);
  } else if (uView == 2) {
    // Reverse: opposite side canyon looking BACK through Hero Fin 0's sunlit arch windows toward foreground fin -1 & sky!
    eye  = finToWorld( 19.2,  4.8,  8.6);
    look = finToWorld( -6.0, -1.6,  9.4);
  } else {
    eye  = finToWorld(-24., -9.,  3.35);
    look = finToWorld(  2.,  1.5, 10.88);
  }
  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  }

  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), fwd));
  vec3 up = cross(fwd, right);
  eye += uSlide * right;

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / max(1.0, uResolution.y);
  float fovScale = (uCamMode == 1 && uView == 0) ? 0.48 : 0.57;
  vec3 rd = normalize(fwd + fovScale * (uv.x * right + uv.y * up));

  int lightMode = uLightMode;
  bool neutral = (lightMode == 1);
  vec3 sun;
  if (lightMode == 2) {
    sun = normalize(vec3(0.93, 0.17, -0.32));
  } else if (lightMode == 3) {
    sun = normalize(vec3(0.20, 0.24, 0.95));
  } else if (lightMode == 1) {
    sun = normalize(vec3(-0.72, 0.50, -0.48));
  } else {
    if (uLight == 1)      sun = normalize(vec3( 0.24, 0.88, -0.41));
    else if (uLight == 2) sun = normalize(vec3( 0.91, 0.19,  0.37));
    else sun=normalize(vec3(-.92,.53,-.73));
  }
  float t = 0.0;
  float lo = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 84.0;
  if (eye.y > ceiling && rd.y >= 0.0) {
    t = FAR + 1.0;
  } else if (eye.y > ceiling && rd.y < 0.0) {
    t = (ceiling - eye.y) / rd.y;
  }

  int maxSteps = uReference ? 320 : 260;
  float stepMul = uReference ? 0.35 : 0.49;

  for (int i = 0; i < 320; i++) {
    steps = i;
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * rd;
    if(abs(p.z)>105.)break;
    if (p.y > 26. && rd.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float d = mapDist(p);
    float hitEps = max(0.0015, t * (uReference ? 0.00018 : 0.00036));
    if (d <= hitEps || (i==maxSteps-1 && d<.044)) {
      if (d < 0.0) {
        float a = lo, b = t;
        for (int k = 0; k < 5; k++) {
          float m = 0.5 * (a + b);
          if (mapDist(eye + m * rd) > 0.0) a = m;
          else b = m;
        }
        t = b;
      } else {
        t += d*.48;
      }
      hit = true;
      break;
    }
    lo = t;
    float minStep = 0.35 * hitEps;
    t += max(minStep, d * stepMul);
  }

  vec3 color = skyColor(rd, sun, phase, neutral);

  if (hit) {
    vec3 p = eye + t * rd;
    float footprint = max(0.0003, t / max(1.0, uResolution.y));
    HitMeta meta;
    mapScene(p, true, meta);

    float normEps = max(.004, footprint * (uReference ? .59 : .88));
    vec3 N = calcNormal(p, normEps);
    vec3 geom=N;

    float localThick = (meta.matType < 0.5)
                     ? probeWallThickness(p, N, meta.thickEst)
                     : 8.0;
    float thinness = sat(1.0 - (localThick - 0.50) / 3.3);


    float fade2 = 1.0 - band(0.012, 0.14, footprint);
    float bz = meta.strataZ;
    vec2 uvRock=toFinUV(p.xz);
    float x=uvRock.y,z=uvRock.x;
    vec2 stone=vec2(.87*x+.55*z,bz+.17*z);
    float field=fbm4(stone*.39);
    float fleck=fbm3(vec2(x-.66*z,p.y+.39*z)*9.);
    vec3 grain=vec3(x,bz,z)*23.;
    vec3 weights=geom*geom;
    float pores=dot(weights,vec3(vnoise(grain.yz),vnoise(grain.zx),vnoise(grain.xy)));
    // Mineral grains and wind pits, filtered in world units.
    vec3 g=p*11.3;
    vec3 tw=abs(geom);
    tw/=max(.001,tw.x+tw.y+tw.z);
    float mottling=dot(tw,vec3(fbm3(g.yz),fbm3(g.zx),fbm3(g.xy)));
    float crust=band(.46,.68,field+.28*(mottling-.5))*band(.12,.61,abs(geom.y)+.29*field);
    float pits=band(.52,.84,pores)*band(.34,.7,field)*(1.-band(.012,.049,footprint));
    float lift=fbm3(vec2(stone.x*.32,bz*2.8+.7*field));
    float stratum=fbm3(vec2(.065*x,bz*.48+.12*field));
    float scour=band(.38,.75,stratum+.15*(field-.5));
    float run=fbm4(vec2(x*.96+.32*z+.14*field,p.y*.094));
    float varnish=band(.46,.71,run+.18*(fleck-.5))*band(.22,.55,field)*(1.-abs(N.y))*(1.-meta.archRim*.62);
    float lam=fbm3(vec2(x*.74+.27*z,12.*(bz+.21*field+.09*x)));
    float chalk=band(.53,.8,lift+.3*(field-.5))*scour;
    vec3 albedo=mix(vec3(.304,.091,.048),vec3(.51,.199,.103),scour);
    albedo=mix(albedo,vec3(.76,.39,.19),chalk*.68+band(.61,.95,N.y)*.21);
    albedo=mix(albedo,vec3(.096,.043,.037),varnish*.82);
    albedo*=.79+.42*field+.61*(fleck-.5)*fade2+.48*(lam-.5)*fade2;
    if(meta.matType>.5){
      float sand=fbm4(p.xz*.22);
      albedo=mix(vec3(.245,.092,.055),vec3(.68,.354,.171),sand);
      albedo=mix(albedo,vec3(.248,.092,.053)*(.02+field+.55*lift+.71*fleck+.19*pores),meta.slabMask);
      albedo*=.83+.32*mix(fbm3(p.xz*8.),fleck,meta.slabMask)*fade2;
      float grit=mix(vnoise(p.xz*36.),pores,meta.slabMask);
      albedo*=1.+.15*(grit-.5)*(1.-band(.009,.032,footprint));
      albedo*=1.-.38*exp(-sq(z/5.8));
    }
    if(meta.matType<.5){
      float chip=band(.57,.79,mottling)*crust;
      albedo*=1.+fade2*(.76*(mottling-.5)+.38*(pores-.5)-.38*chip);
      albedo=mix(albedo,vec3(.102,.048,.038),.28*band(.43,.7,run)*band(.56,.8,field));
    }
    albedo*=1.-.15*pits;
    vec2 micro=vec2(fleck-.5,lam-.5)+vec2( .08,-.12)*pits;
    if(meta.slabMask>.5)micro*=2.4;
    else if(meta.matType<.5)micro+=vec2(mottling-pores,mottling+pores-1.)*(.23+.39*crust);
    N=normalize(N+vec3(micro.x,micro.y,-micro.x*.6)*fade2*(meta.matType>.5?.12:.34));
    float wet = sat(uOpen);
    albedo *= mix(1.0, 0.66, wet);

    // Soft raymarched shadows passing straight through the arch windows! (prompt.md H.4)
    float vis = 1.0;
    float shT = 0.046;
    vec3 shOrigin = p + geom * max(.013,footprint*.64);
    float shK = (lightMode == 2) ? 16.0 : 28.;
    for (int i = 0; i < 46; i++) {
      float h = mapDist(shOrigin + sun * shT);
      if (h <= 0.002) {
        vis = 0.0;
        break;
      }
      vis = min(vis, shK * h / shT);
      if (vis < 0.005 || shT > 70.0 || shOrigin.y+sun.y*shT>25.) break;
      shT += clamp(h * 0.6, 0.014 + 0.013 * shT, 0.92 + 0.15 * shT);
    }
    vis = sat(vis);

    // 3-tap consistent SDF cavity AO
    float ao = 0.0;
    float aoScale = 1.0;
    for (int i = 1; i <= 3; i++) {
      float da = 0.24 * float(i) * float(i);
      ao += (da - mapDist(p + N * da)) * aoScale;
      aoScale *= 0.50;
    }
    ao = sat(1.0 - ao * 0.40-.43*sat(1.-mapDist(p+N*.093)/.093));

    float dapple = (lightMode == 1) ? 1.0 : cloudDapple(p.xz-p.y*sun.xz/sun.y, phase);
    float nd = max(dot(N, sun), 0.0);
    vec3 sunCol = neutral          ? vec3(1.68)
                : (lightMode == 2) ? vec3(2.80, 1.52, 0.74)
                : (lightMode == 3) ? vec3(2.60, 1.50, 0.82)
                : (uLight == 1)    ? vec3(1.98, 1.88, 1.72)
                                   : vec3(2.53, 1.96, 1.45);
    vec3 skyAmb = neutral ? vec3(0.34) : vec3(0.25, 0.36, 0.62);
    vec3 bounceCol = neutral ? vec3(0.24) : vec3(0.403, 0.222, 0.166);

    // Short contact rays across the tangent plane pick up wall-foot and chip contacts.
    if(meta.matType>.5 || p.y<5.){
      vec3 tangent=normalize(cross(geom,abs(geom.y)>.89?vec3(1,0,0):vec3(0,1,0)));
      vec3 bit=cross(geom,tangent);
      vec3 probe=p+.068*geom;
      float gap=min(min(mapDist(probe+.126*tangent),mapDist(probe-.126*tangent)),min(mapDist(probe+.126*bit),mapDist(probe-.126*bit)));
      float contact=band(-.046,.051,gap);
      ao*=.63+.37*contact;
      vis*=.79+.21*contact;
    }
    vec3 illum = skyAmb * (0.52 + 0.44 * N.y) * ao
               + bounceCol * (0.58 - 0.42 * N.y) * (0.50 + 0.50 * ao)
               + sunCol * nd * vis * dapple;

    // Thickness-sensitive warm rim/edge radiance on thin breached arch spans & blade crests
    float backAlign = pow(max(sat(dot(rd, sun) * 0.55 + 0.45), 1e-6), 2.2);
    float viewRim = pow(max(1.0 - max(dot(N, -rd), 0.0), 1e-6), 2.3);
    float wrapSun = sat(dot(N, sun) * 0.45 + 0.55);
    float thinGlow = thinness * (0.35 + 0.65 * meta.archRim)
                   * (0.45 * viewRim + 0.55 * backAlign * wrapSun)
                   * (lightMode == 3 ? 0.46 : 0.08);
    vec3 thinScatterCol = neutral ? vec3(0.32) : vec3(0.96, 0.39, 0.14);

    vec3 H = normalize(sun - rd);
    float specPow = mix(18.0, 44.0, wet);
    float spec = pow(max(dot(N, H), 0.0), specPow) * vis * nd * dapple * mix(0.012, 0.36, wet);

    color = albedo * illum + thinScatterCol * thinGlow * (0.35 + 0.65 * dapple) + sunCol * spec;

    float haze = 1.0 - exp(-t / HAZE);
    vec3 fogCol = mix(vec3(0.72, 0.56, 0.46), skyColor(vec3(rd.x, 0.04, rd.z), sun, phase, neutral) * 0.90, 0.55);
    color = mix(color, fogCol, haze);
    if(t>47. && (meta.matType>.5 || abs(meta.finId)>0.5)){
      float zone;
      color=mix(color,basin(eye,rd,sun,skyColor(rd,sun,phase,neutral),zone),band(47.,74.,t)*(meta.matType>.5?1.:0.));
    }

    // Diagnostics
    if (uDebug == 1) {
      float shade = 0.50 + 0.50 * sat(0.35 + 0.65 * dot(N, sun));
      vec3 thCol = thicknessPalette(localThick);
      if (meta.matType > 0.5) {
        thCol = mix(vec3(0.24, 0.28, 0.34), vec3(0.16, 0.22, 0.32), band(0.5, 1.5, meta.matType));
      }
      float bedLine = 1.0 - band(0.0, 0.10, abs(fract(bz * 0.45) - 0.5));
      thCol = mix(thCol, vec3(0.98, 0.98, 1.0), bedLine * 0.38 * (meta.matType < 0.5 ? 1.0 : 0.15));
      thCol = mix(thCol, vec3(0.15, 0.95, 0.98), meta.archRim * 0.55 * (meta.matType < 0.5 ? 1.0 : 0.0));
      color = thCol * shade;
    } else if (uDebug == 2) {
      vec3 posSide = vec3(0.92, 0.44, 0.20);
      vec3 negSide = vec3(0.18, 0.62, 0.88);
      vec3 soffitC = vec3(0.98, 0.86, 0.24);
      vec3 floorC  = vec3(0.24, 0.58, 0.50);
      vec3 mesaC   = vec3(0.46, 0.34, 0.72);
      vec3 zone = (meta.sideSign > 0.0) ? posSide : negSide;
      zone *= 0.84 + 0.26 * mod(abs(meta.finId), 2.0);
      zone = mix(zone, soffitC, band(0.45, 0.85, meta.archRim));
      if (meta.matType > 0.5 && meta.matType < 1.5) zone = floorC;
      else if (meta.matType >= 1.5) zone = mesaC;
      float contour = 1.0 - band(0.0, 0.07, abs(fract(p.y * 0.4) - 0.5));
      float shade = 0.45 + 0.55 * sat(dot(N, normalize(vec3(-0.6, 0.7, 0.4))) * 0.5 + 0.5);
      color = mix(zone * shade, vec3(0.96, 0.98, 1.0), contour * 0.30);
    }
  } else {
    float zone;
    color=basin(eye,rd,sun,color,zone);
    if(uDebug!=0)color=mix(vec3(.07,.09,.13),uDebug==2?vec3(.46,.34,.72):vec3(.16,.22,.32),zone);
  }

  if (uDebug == 0) {
    color = aces(color * 1.04);
  }

  vec3 outCol = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (neutral) {
    float l = dot(outCol, vec3(0.2126, 0.7152, 0.0722));
    outCol = vec3(l);
  }
  fragColor = vec4(outCol, 1.0);
}
