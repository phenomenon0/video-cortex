#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-55-limestone-pavement-grikes
// Credits:
// Hash without Sine adapted from David Hoskins (MIT, https://www.shadertoy.com/view/4djSRW).
// Polynomial smin/smax and tetrahedral SDF normals adapted from Inigo Quilez (MIT, https://iquilezles.org/).
// ACES fitted RRT/ODT transform by Stephen Hill, Baking Lab (MIT, https://github.com/TheRealMJP/BakingLab).
// Conjugate solution-widened limestone joint network with en-echelon bridges, 3D stratified grike slot SDF,
// rillenkarren fluting, Malham-style karst scar cliff & scree apron, and joint-connectivity diagnostics are original derivations.
precision highp float;
precision highp int;

// Limestone pavement: solution-widened conjugate joint networks separating pale tabular clints,
// deep real 3D grikes with stratified vertical walls, fluted exposed rillenkarren ridges,
// a curving Malham-Cove / Burren stratified limestone scar cliff with scree apron, and upland karst fells.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless atmospheric loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = dry weathered pale limestone; > 0.5 = rain-slicked limestone & wet grikes
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Macro close-up looking into deep grikes & fluted clints
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse view back across jointed pavement plateau
uniform int uLight;       // 0 = Default sun, 1 = High clear sun, 2 = Low raking alternate sun
uniform int uDebug;       // 0 = Beauty, 1 = Joint connectivity hierarchy + stratification bands, 2 = Karst landform/representation map
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary traversal & near-field fluting/grike precision
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR  = 580.0;
const float HAZE = 191.0;

// Curated survey cameras (world metres, +Y up)
const vec3 EYE     = vec3( -3.4,  1.69, -15.5);
const vec3 LOOK    = vec3( -10.2, -4.8,   28.0);
const vec3 CLOSE   = vec3( -1.72,  1.47,  -13.6);
const vec3 CLOOK   = vec3( -1.58, -1.98,  -9.8);

const vec3 RLOOK   = vec3( -4.5,  1.8,  -12.0);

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
  p = R2 * p * 2.04 + vec2(13.1, -8.4);
  s += 0.28 * vnoise(p);
  p = R2 * p * 2.07 + vec2(-5.7, 12.2);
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

float ridge(vec2 p) {
  float s = 2.0 * fbm3(p) - 1.0;
  return 1.0 - sqrt(s * s + 0.004);
}

float strataHeight(vec3 p) {
  float gentleDip = 0.026 * p.x + 0.016 * p.z;
  float warp = 0.44 * sin(p.x * 0.022 + 0.5) * cos(p.z * 0.020 - 0.4);
  return p.y - gentleDip + warp;
}

struct KarstInfo {
  float matType;    // 0 top, 1 wall, 2 floor, 3 scar / scree / moorland, 4 turf
  float dMaster;
  float dCross;
  float dSpur;
  float junction;
  float fluteCrest;
  float strataZ;
  float grikeDepth;
  float scarMask;
  float screeMask;
  float moorMask;
  vec2  clintId;
};

float soilField(vec3 p){vec2 x=p.xz; float r=length(x);
  float base=.018*x.y+.026*x.x+.54*fbm3(.18*x)+.21*fbm3(x*.62);
  float drift=fbm3(x*.16+1.7);
  float margin=max(band(14.,23.,r),band(-6.,14.,x.y+7.*sin(x.x*.36)+13.*(drift-.45)));
  margin=max(margin,band(-9.,-1.,x.y)*band(.43,.61,drift));
  float pocket=fbm3(x*.48+3.)+.16*fbm3(x*3.7);
  float fill=max(margin,band(.36,.86,pocket));
  float soil=p.y-base+.38-(.435+.26*margin)*fill+1.28*(1.-band(.39,.58,pocket))*(1.-margin)-.085*fbm3(x*6.)-.026*fbm3(x*27.);
return soil;}
float mapDist(vec3 p);
// Intersect a sequence of vertical sections of the turf. Each root is fixed
// in soil coordinates. Wind bends only the upper portion of each blade.
vec4 sward(vec3 p,vec3 rd,float phase,float pixel){
 vec4 cover=vec4(0.);
 float dir=rd.z<0.?-1.:1.;
 float plane=floor(p.z*dir*71.)/71.;
 for(int k=0;k<26;k++,plane-=1./71.){
   float ds=(p.z-dir*plane)/(dir*max(abs(rd.z),.15));
   vec3 b=p-rd*ds;
   float h=soilField(b);
   if(h<-.025||h>.19)continue;
   float gust=sin(phase*TAU-2.8*b.x+1.4*b.z);
   float windBend=h*h*(1.2+1.04*gust);
   float lane=(b.x-windBend)*82.;
   float growth=band(.27,.71,fbm3(b.xz*2.7));
   for(int m=-2;m<=2;m++){
     vec2 id=vec2(floor(lane)+float(m),floor(plane*71.+.5));
     float v=hash12(id);
     float tall=(.024+.123*v)*growth;
     if(h>tall+.026||tall<.003)continue;
     float root=id.x+.15+.7*hash12(id+32.);
     vec3 origin=vec3(root/82.,b.y,b.z);
     float rise=soilField(origin);
     float f=rise/tall;
     if(f>=1.||f<0.)continue;
     float dx=b.x*82.-root-rise*(37.*(hash12(id+12.)-.5)+rise*82.*(1.2+1.04*gust));
     float thick=.145*(1.-f*.86);
     float width=max(.105,pixel*61.);
     if(abs(dx)>thick+width)continue;
     origin.y+=.004-rise;
     if(mapDist(origin)<-.002)continue;
     float a=band(-width,width,thick-abs(dx))*min(1.,.188/width);
     vec3 blade=mix(vec3(.05,.096,.013),vec3(.48,.39,.114),hash12(id+4.)*v)*(.34+1.12*f);
     cover=mix(cover,vec4(blade,1.),a);
   }
 }
 return cover;
}

float mapScene(vec3 p, bool needMeta, out KarstInfo info) {
  info.matType = 3.0;
  info.dMaster = 9.0;
  info.dCross = 9.0;
  info.dSpur = 9.0;
  info.junction = 0.0;
  info.fluteCrest = 0.5;
  info.strataZ = strataHeight(p);
  info.grikeDepth = 0.0;
  info.scarMask = 0.0;
  info.screeMask = 0.0;
  info.moorMask = 0.0;
  info.clintId = vec2(0.0);

  vec2 x=p.xz;
  float r=length(x);
  float base=.018*x.y+.026*x.x+.54*fbm3(.18*x)+.21*fbm3(x*.62);
  float sz=info.strataZ;
  if(r>26. || x.y>17.){
    float hills=band(59.,155.,r)*(3.+21.*fbm4(x*.006)+1.4*ridge(x*.018))
      *(1.-.72*exp(-sq((x.x+.32*x.y)/43.))) + band(171.,325.,r)*(6.+34.*fbm4(x*.006));
    hills+=band(33.,92.,r)*(1.15*ridge(x*.053)+.24*fbm3(x*.35));
    float a=x.x-.36*x.y;
    float front=40.-.49*x.x-5.*exp(-sq((x.x-3.)/5.))+24.*band(0.,34.,-x.x)+3.*ridge(vec2(a*.051,1.))+2.4*ridge(vec2(a*.19,2.))+6.8*exp(-sq((x.x-10.)/4.));
    float sc=x.y-front;
    float splitCrown=fbm3(vec2(a*.123,7.));
    float crown=1.-2.1*band(.46,.72,splitCrown)+(10.+3.*fbm3(x*.09))*band(-16.,12.,x.x)+2.45*band(-6.,.2,x.x)*(1.-band(6.,10.,x.x))-3.6*band(9.,18.,x.x);
    float split=fbm3(vec2(a*.14,3.));
    float part=min(abs(sz-6.8)+.68*split,abs(sz-10.9)*1.8+1.9*(1.-split));
    float notch=band(.57,.81,fbm3(vec2(a*.45+split*1.2,sz*.16)));
    sc-=1.7*band(.39,.76,split)*band(9.,14.,sz)+notch*1.2+.94*band(6.7,7.,sz)*band(.28,.69,fbm3(x*.09));
    float bed=sz+.108*x.x+.34*ridge(x*.31);
    float bench=band(7.2,7.58,bed)*(.42+2.9*band(.32,.73,split))+band(10.4,10.85,bed)*1.83*band(.27,.76,splitCrown);
    sc-=bench+.62*exp(-sq((bed-9.)/.23))*band(.35,.65,split)+.8*band(4.,6.,sz);
    float cliff=smax(p.y-crown,-sc+.85*exp(-part*3.)+1.1*fbm3(vec2(a,sz)*.87)+.37*ridge(vec2(a,sz*1.76)*1.83),.38);
    cliff=max(cliff,1.25*(-x.x-8.)+p.y-3.3*ridge(x*.15));
    float talus=band(-18.,4.,x.y-front)*(2.+2.8*fbm3(x*.15)+.59*ridge(x*.78));
    float land=p.y-base-hills-talus-.12*fbm3(x*.84);
    info.scarMask=cliff<land?1.:0.;
    info.screeMask=band(1.,4.,talus);
    info.moorMask=1.-info.scarMask;
    return min(land*.98,cliff*.57);
  }
  vec2 q=vec2(dot(x,vec2(.94,-.342)),dot(x,vec2(.52,.854)));
  q+=vec2(.55*fbm3(x*.31),.68*fbm3(x*.25+5.))+.11*fbm3(x*2.9);
  float fault=band(-2.,1.5,q.y+.42*q.x+6.);
  float u=q.x/1.97+.26*sin(q.x*.68)+fault*(.57+.14*q.x)+.35*(fbm3(x*.21)-.5);
  float shear=band(-.9,1.4,x.y+10.9-.61*x.x+fbm3(x*.63));
  u+=.29*shear+.12*(1.-shear)*sin(1.42*q.x+.33*q.y);
  float id=floor(u);
  float v=q.y/(1.28+1.6*hash11(id+4.))+hash11(id+15.)+.14*sin(q.y*1.3+id)+.36*fbm3(x*.42)+.16*q.x*(hash11(id+7.)-.5);
  v+=.15*(1.-shear)*(q.x-.5)+.21*band(.46,.73,fbm3(x*.27+17.));
  float A=abs(fract(u+.5)-.5)*1.65;
  float B=abs(fract(v+.5)-.5)*1.94;
  vec2 cell=vec2(id,floor(v));
  float seed=hash12(cell+3.);
  float branch=hash12(cell+11.);
  float C=abs(fract(v)-.27-.35*branch+(branch>.48?.63:-.42)*(fract(u)-.5))*1.35+step(seed,.29+.44*shear)*4.;
  float flow=fbm3(x*.89);
  float damage=band(.35,.74,fbm3(x*.67+7.))*(1.-shear);
  float joint=smin(smin(A-.017-.17*flow-.12*band(.54,.74,fbm3(x*.36)),B-.012-.075*flow-.087*damage,.14),C-.016-.033*damage,.085);
  // Intermittent flutes feeding the nearest joint, and solution pans
  float edge=1.-band(.0,.55,joint);
  float flute=mix(abs(fbm3(q.yx*vec2(7.,1.7))-.52),
                  abs(fbm3(q*vec2(7.,1.7))-.52),band(-.12,.12,A-B));
  float cut=edge*(1.-band(.0,.115,flute))*band(.24,.64,flow);
  float pan=band(.58,.78,fbm3(x*2.7+.19*fbm3(x*12.)));
  float pits=band(.70,.88,vnoise(x*32.+fbm3(x*9.)))*band(.51,.73,flow);
  float top=base-.011*pits+.27*seed-.115*damage-.081*band(.42,.7,fbm3(x*1.47))*edge+.27*band(.45,.82,fbm3(x*.27+4.))*band(-12.,-6.,x.y)+.032*fbm3(x*5.)-.018*cut-.079*pan+.008*fbm3(x*24.);
  info.fluteCrest=1.-max(cut,pan);
  float dep=max(0.,top-p.y);
  float side=.014*(fbm3(vec2(q.x-q.y,p.y)*22.)-.5)-joint+.068*exp(-dep*8.)+.025*cut*exp(-dep*9.)+.025*pan-.025*dep+.038*(fbm3(vec2(q.x+q.y,p.y)*6.)-.5);
  side+=.036*exp(-sq((sz-.14+.032*fbm3(x*4.))/.031))+.042*band(.57,.8,fbm3(vec2(q.x+q.y,sz*1.8)*3.));
  float slab=smax(p.y-top,side,.014+.037*flow);
  float bottom=p.y-base+1.5-.4*flow;
  // Humus and turf accumulate in protected, infilled slots and on bench margins.
  float soil=soilField(p);
  bottom=min(bottom,soil);
  if(needMeta){
    info.dMaster=A;info.dCross=B;info.dSpur=C;
    info.junction=1.-band(.13,.45,max(A,B));
    info.grikeDepth=dep;info.clintId=cell;
    info.matType=bottom<slab?(soil<=bottom?4.:2.):(dep>.08?1.:0.);
  }
  return min(bottom,slab);
}
float chalk(vec3 p,vec3 n){
 vec3 w=n*n;
 return dot(w,vec3(fbm3(p.yz),fbm3(p.zx),fbm3(p.xy)));
}
float mapDist(vec3 p) {
  KarstInfo dummy;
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

// ============================================================================
// Seamless 3.0s Crisp Yorkshire Dales / Burren Atlantic Sky with Sculpted Cumulus
// ============================================================================
// Advect two cloud fields through overlapping windows with zero velocity of blend at the seam.
float wind(vec2 q,float t,vec2 speed){
 return mix(fbm4(q-speed*t),fbm4(q+speed*(1.-t)),band(0.,1.,t));
}
vec3 skyColor(vec3 v, vec3 sun, float phase, bool neutral) {
  float y = max(0.002, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith  = vec3(0.012, 0.098, 0.212);
  vec3 horizon = mix(vec3(0.58, 0.70, 0.80), vec3(0.92, 0.80, 0.64), pow(max(s, 1e-6), 2.8));
  vec3 col = mix(horizon, zenith, pow(max(sat(y), 1e-6), 0.45));
  col += vec3(0.36, 0.25, 0.13) * pow(max(s, 1e-6), 6.5) * (1.0 - 0.55 * sat(y));

  // Rich luminous Atlantic cumulus clouds framed visibly across the upper sky!
  vec2 q = v.xz/(y+.11)*vec2(1.18,1.66)+vec2(2.1,-1.6);
  float cloud=.62*wind(q,phase,vec2(.48,.03))+.26*wind(q*3.,phase,vec2(1.44,.09))+.12*wind(q*10.,phase,vec2(4.8,.3));
  float vapor=band(.335,.545,cloud+.065*v.x)*band(.005,.14,y);
  float rim=wind(q+vec2(-.16,.08),phase,vec2(.48,.03));
  vec3 cDark = mix(vec3(0.115, 0.16, 0.227), vec3(0.58, 0.59, 0.62), pow(max(s, 1e-6), 2.5));
  vec3 cLit  = vec3(2.1, 2., 1.87);
  float litMask = band(.32,.74,cloud-.81*rim+.38-.24*v.x)*.8;
  col = mix(col, mix(cDark, cLit, litMask), vapor * 0.98);

  float sunGain = neutral ? 0.18 : 1.0;
  col += sunGain * (vec3(0.42, 0.30, 0.15) * pow(max(s, 1e-6), 24.0)
                  + vec3(1.22, 1.06, 0.82) * band(0.9993, 0.99992, s));
  return col;
}

float cloudDapple(vec2 xz, float phase) {
  vec2 q=xz*.041+vec2(.81,2.56);
  float cloud=wind(q,phase,vec2(1.12,.07));
  return mix(1.37,.26,band(.41,.68,cloud));
}

vec3 strataPalette(float sz) {
  float bandIdx = floor(sz * 1.45);
  float h = hash11(bandIdx * 17.3 + 5.1);
  vec3 a = vec3(0.46, 0.48, 0.52);
  vec3 b = vec3(0.30, 0.28, 0.26);
  vec3 c = vec3(1.0, 1.0, 1.0);
  vec3 d = vec3(0.08, 0.34, 0.62);
  return a + b * cos(TAU * (c * h + d));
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

void main() {
  float phase = fract(uTime / 3.0);


  vec3 eye = EYE, look = LOOK;
  if (uView == 1 || (uView == 0 && uCamMode == 1)) {
    eye = CLOSE;
    look = CLOOK;
  } else if (uView == 2) {
    eye = vec3(-3.,3.,4.);
    look = RLOOK;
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
  float fovScale = (uCamMode == 1 && uView == 0) ? 0.46 : 0.56;
  vec3 rd = normalize(fwd + fovScale * (uv.x * right + uv.y * up));

  int lightMode = uLightMode;
  bool neutral = (lightMode == 1);
  vec3 sun;
  if (lightMode == 2) {
    sun = normalize(vec3(0.92, 0.18, -0.34));
  } else if (lightMode == 3) {
    sun = normalize(vec3(0.22, 0.25, 0.94));
  } else if (lightMode == 1) {
    sun = normalize(vec3(-0.70, 0.50, -0.50));
  } else {
    if (uLight == 1)      sun = normalize(vec3(-0.32, 0.84, -0.44));
    else if (uLight == 2) sun = normalize(vec3(0.90, 0.20, -0.38));
    else                  sun = normalize(vec3(-0.82, 0.36, -0.44));
  }

  float t = 0.0;
  float lo = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 90.0;
  if (eye.y > ceiling && rd.y >= 0.0) {
    t = FAR + 1.0;
  } else if (eye.y > ceiling && rd.y < 0.0) {
    t = (ceiling - eye.y) / rd.y;
  }

  int maxSteps = uReference ? 320 : 286;
  float stepMul = uReference ? 0.44 : 0.52;

  for (int i = 0; i < 320; i++) {
    steps = i;
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * rd;
    if (p.y > ceiling + 0.2 && rd.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float d = mapDist(p);
    float hitEps = max(0.00055, t * (uReference ? 0.00012 : 0.00037));
    if (d <= hitEps) {
      if (d < 0.0) {
        float a = lo, b = t;
        for (int k = 0; k < 5; k++) {
          float m = 0.5 * (a + b);
          if (mapDist(eye + m * rd) > 0.0) a = m;
          else b = m;
        }
        t = b;
      } else {
        t += d;
      }
      hit = true;
      break;
    }
    lo = t;
    float minStep = mix(.35,4.0,band(10.,26.,t)) * hitEps;
    t += max(minStep, min(max(d * stepMul,t>29.?d*.83:0.), max(0.28, t * 0.082)));
  }

  vec3 color = skyColor(rd, sun, phase, neutral);

  if (hit) {
    vec3 p = eye + t * rd;
    float footprint = max(0.0003, t / max(1.0, uResolution.y));
    KarstInfo info;
    mapScene(p, true, info);

    float normEps = max(0.00085, footprint * (uReference ? 0.58 : 0.95));
    vec3 N = calcNormal(p, normEps*(1.+5.*band(64.,186.,t)));

    // Multi-scale Nyquist-filtered karst limestone & distant upland fell micro-normals
    float fade1 = 1.0 - band(0.05, 0.38, footprint);
    float fade2 = 1.0 - band(0.012, 0.12, footprint);
    vec2 gPos = p.xz * 4.2 + vec2(p.y * 2.2, -p.y * 1.4);
    float g0 = fbm3(gPos);
    float gx = fbm3(gPos + vec2(0.06, 0.0)) - g0;
    float gz = fbm3(gPos + vec2(0.0, 0.06)) - g0;
    float pitScale = (info.matType < 0.5) ? 0.18 : (info.matType < 1.5 ? 0.28 : 0.34);
    N = normalize(N + vec3(gx, 0.0, gz) * pitScale * fade1);

    // Subtle macro rock/heather/scree normal breakup on distant fells (eliminates airbrushed plastic hill look!)
    if (info.matType > 2.5) {
      vec2 fp = p.xz * 0.16;
      float f0 = fbm3(fp);
      float fx = fbm3(fp + vec2(0.15, 0.0)) - f0;
      float fz = fbm3(fp + vec2(0.0, 0.15)) - f0;
      float fellBump = band(0.02, 0.45, info.moorMask + info.screeMask) * (1.0 - band(0.4, 2.2, footprint));
      N = normalize(N + vec3(fx, 0.0, fz) * 0.65 * fellBump);
    }

    float sz = info.strataZ;
    float fineG = chalk(p*14.,N);
    float tooth = mix(.5,chalk(p*156.,N),1.-band(.002,.015,footprint));
    float rind = chalk(p*3.5+fineG*.32,N)*.61 + fineG*.23+tooth*.16;
    float flake=chalk(p*427.,N);
    if(info.matType<1.5){
      float etch=band(.33,.61,rind)*(1.-band(.001,.004,footprint));
      N=normalize(N+vec3(flake-.5,0.,tooth-.5)*etch*.39);
    }
    float clintVar = hash12(info.clintId + vec2(8.3, 21.7));
    float clintCool = hash12(info.clintId + vec2(-14.2, 5.9));

    // 1) Bare weathered pale silver-ivory & blue-grey Carboniferous limestone clints
    vec3 coolLimestone = vec3(0.42, 0.45, 0.46);
    vec3 warmLimestone = vec3(0.59, 0.595, 0.585);
    vec3 paleLimestone = mix(coolLimestone, warmLimestone, clintVar * 0.48 + 0.52 * fbm3(p.xz * 0.40));
    vec3 runnelTint = mix(vec3(0.27, 0.29, 0.30), vec3(0.32, 0.32, 0.30), clintCool);
    vec3 clintCol = mix(runnelTint, paleLimestone, 0.20 + 0.80 * info.fluteCrest);
    float vein = 1.0 - band(0.0, 0.055, abs(fbm3(p.xz * 1.35 + vec2(4.2, -7.1)) - 0.52));
    clintCol = mix(clintCol, vec3(0.76, 0.75, 0.70), vein * 0.30 * fade1);
    float lichen = band(0.60, 0.84, fbm3(p.xz * 1.15 - vec2(5.1, 2.8))) * band(0.75, 0.96, N.y);
    clintCol = mix(clintCol, vec3(0.40, 0.39, 0.25), lichen * 0.32);
    float rimDamp = 1.0 - band(0.04, 0.32, min(info.dMaster, info.dCross));
    clintCol *= mix(1.0, 0.80, rimDamp * 0.52);

    // 2) Vertical stratified grike wall
    float bedTone = 0.5 + 0.5 * sin(sz * 6.8);
    float parting = exp(-sq((mod(sz + 0.3, 0.88) - 0.44) / 0.085));
    vec3 wallCol = mix(vec3(0.24, 0.26, 0.27), vec3(0.46, 0.46, 0.42), bedTone);
    wallCol = mix(wallCol, vec3(0.11, 0.12, 0.12), parting * 0.68);
    wallCol *= mix(0.95, 0.52, band(0.32, 1.5, info.grikeDepth));

    // 3) Deep real grike floor: dark moist calcareous humus + rooted crevice emerald moss tufts
    float mossPatch = band(0.28, 0.68, fbm3(p.xz * 2.8 + vec2(1.9, -4.2)));
    vec3 humusCol = mix(vec3(0.068, 0.064, 0.056), vec3(0.14, 0.13, 0.11), fineG);
    vec3 creviceMoss = mix(vec3(0.052, 0.148, 0.040), vec3(0.115, 0.225, 0.062), fbm3(p.xz * 6.5));
    vec3 floorCol = mix(humusCol, creviceMoss, mossPatch * 0.78);

    // 4) Malham-style curved stratified limestone scar cliff: irregular massive weathered grey limestone units
    // separated by 3 natural recessed bedding partings + bold dark vertical rainwater curtains (ZERO mechanical zebra stripes!)
    float cliffUnit = fbm4(vec2(p.x * 0.065 + p.z * 0.045, sz * 0.22));
    float bedSeam = exp(-sq((sz - 6.8) / 0.38)) + exp(-sq((sz - 12.6) / 0.42)) + exp(-sq((sz - 18.2) / 0.38));
    vec3 scarRock = mix(vec3(0.32, 0.34, 0.34), vec3(0.58, 0.555, 0.52), band(0.24, 0.76, cliffUnit));
    scarRock = mix(scarRock, vec3(0.14, 0.15, 0.16), sat(bedSeam) * 0.31);
    // Authentic Malham Cove irregular dark rainwater/algae seepage curtains & fractured vertical joint shadows
    float cliffStreak = band(0.34, 0.72, fbm4(vec2(p.x * 0.18 + p.z * 0.14, p.y * 0.032)));
    float cliffWeather = fbm4(vec2(p.x * 0.14 - p.z * 0.08, p.y * 0.16));
    float cliffFract = 1.0 - band(0.0, 0.14, abs(fbm3(vec2(p.x * 0.16 + p.z * 0.12, p.y * 0.04)) - 0.50));
    scarRock *= (0.76 + 0.34 * cliffWeather);
    scarRock *= 1.0 - 0.46 * cliffStreak * (1.0 - band(0.45, 0.82, N.y));
    scarRock *= 1.0 - 0.28 * cliffFract * info.scarMask;

    scarRock*=.42+.63*chalk(p*1.55,N)+.44*(chalk(p*4.,N)-.5);
    scarRock*=1.-.43*band(.55,.74,fbm3(vec2(p.x*.9-p.z*.48,p.y*.13)));
    // Angular grey-buff limestone scree apron banking against the cliff foot
    float screeGrain = fbm4(p.xz * 0.85 + vec2(2.1, -3.7));
    vec3 screeCol = mix(vec3(0.28, 0.29, 0.28), vec3(0.54, 0.53, 0.49), screeGrain);

    // Richly textured Yorkshire Dales / Burren upland fells (emerald pasture, dark olive-russet heather, peat & limestone crags!)
    float fellMacroTex = fbm4(p.xz * 0.025 + vec2(3.1, -1.9));
    float fellMidTex   = fbm3(p.xz * 0.11 - vec2(5.4, 2.7));
    float fellMicroTex = fbm3(p.xz * 0.38 + vec2(1.2, -6.3));
    vec3 fellGrass   = vec3(0.105, 0.175, 0.058);
    vec3 fellOlive   = vec3(0.195, 0.215, 0.082);
    vec3 fellHeather = vec3(0.165, 0.118, 0.085); // rich dark purple-brown heather & peat moorland
    vec3 fellBracken = vec3(0.26, 0.18, 0.088);
    vec3 uplandTurf = mix(fellGrass, fellOlive, band(0.24, 0.62, fellMacroTex));
    uplandTurf = mix(uplandTurf, fellHeather, band(0.52, 0.82, fellMidTex) * 0.72);
    uplandTurf = mix(uplandTurf, fellBracken, band(0.64, 0.88, fellMacroTex * 0.5 + fellMicroTex * 0.5) * 0.45);
    uplandTurf *= 0.82 + 0.36 * fellMicroTex;

    // Discontinuous grey limestone crag outcrops breaking through steeper upland fell shoulders!
    float steepRock = 1.0 - band(0.35, 0.64, N.y);
    float cragPatch = band(0.42, 0.72, fbm3(p.xz * 0.036 + vec2(-3.1, 4.7)));
    vec3 distRock = mix(vec3(0.32, 0.34, 0.34), vec3(0.55, 0.54, 0.50), fellMicroTex);
    vec3 fellSurface = mix(uplandTurf, distRock, sat(steepRock * (0.45 + 0.55 * cragPatch)));

    fellSurface*=.39+.75*fellMicroTex+.32*(chalk(p*1.42,N)-.5)*(1.-band(62.,130.,t));
    fellSurface=mix(fellSurface,screeCol*.77,info.screeMask*band(.59,.79,screeGrain+fellMicroTex*.24));
    // Combine scar cliff, angular scree apron, grassy upper scar crown, and distant textured fells
    float scarTopGrass = band(0.72, 0.90, N.y) * (1.0 - info.scarMask) * band(28.0, 52.0, length(p.xz));
    vec3 farCol = scarRock;
    farCol = mix(farCol, fellSurface, sat(max(info.moorMask, scarTopGrass * 0.88) * (1.0 - info.scarMask * 0.92)));

    wallCol=mix(clintCol,wallCol,band(.025,.28,info.grikeDepth));
    clintCol=wallCol;
    vec3 albedo = (info.matType < 0.5) ? clintCol
                : (info.matType < 1.5) ? wallCol
                : (info.matType < 2.5) ? floorCol
                                       : farCol;
    if(info.matType>3.5){
       float straw=band(.37,.72,fineG*.48+tooth*.22+fbm3(p.xz*1.6)*.3);
       albedo=mix(vec3(.039,.063,.014),vec3(.19,.177,.051),straw)*(.73+.48*tooth);
    }
    if(info.matType<1.5){
      float crust=band(.574,.63,rind)*band(.28,.73,fbm3(p.xz*.97));
      albedo=mix(albedo,vec3(.25,.231,.117),crust*.85);
      albedo*=.84+.44*(fineG-.5)+.67*(tooth-.5)-.20*(1.-band(.32,.43,rind));
    }

    float wet = sat(uOpen)*(info.matType<1.5?1.:(info.matType==3.?mix(.05,.36,info.scarMask):.11));
    albedo *= mix(1.0, 0.64, wet * (0.60 + 0.40 * band(0.3, 0.9, N.y)));

    // Consistent soft raymarched shadows (prompt.md H.4)
    float vis = 1.0;
    float shT = 0.035;
    vec3 shOrigin = p + N * 0.025;
    float shK = (lightMode == 2) ? 11.0 : 8.5;
    for (int i = 0; i < 44; i++) {
      float h = mapDist(shOrigin + sun * shT);
      if (h <= 0.002) {
        vis = 0.0;
        break;
      }
      vis = min(vis, shK * h / shT);
      if (vis < 0.005 || shT > 65.0) break;
      shT += clamp(h * 0.50, 0.028 + 0.020 * shT, 0.52 + 0.18 * shT);
    }
    vis = sat(vis);
    vis *= 1.0 - band(0.38, 1.05, info.grikeDepth) * (1.0 - band(0.45, 0.80, sun.y));

    // 4-tap consistent SDF cavity AO
    float ao = 0.0;
    float aoScale = 1.0;
    for (int i = 1; i <= 4; i++) {
      float da = 0.11 * float(i) * float(i);
      ao += (da - mapDist(p + N * da)) * aoScale;
      aoScale *= 0.54;
    }
    ao = max(sat(1.0 - ao * 0.78), 0.27);

    float dapple = (lightMode == 1) ? 1.0 : cloudDapple(p.xz, phase);
    float nd = max(dot(N, sun), 0.0);
    vec3 sunCol = neutral          ? vec3(1.52)
                : (lightMode == 2) ? vec3(2.45, 1.56, 0.92)
                : (lightMode == 3) ? vec3(2.20, 1.58, 1.02)
                : (uLight == 1)    ? vec3(1.78, 1.74, 1.66)
                                   : vec3(2.42, 1.77, 1.09);
    vec3 skyAmb = neutral ? vec3(0.36) : vec3(0.213, 0.303, 0.423);
    vec3 bounceCol = neutral ? vec3(0.20) : vec3(0.22, 0.211, 0.195);

    vec3 illum = skyAmb * (0.40 + 0.60 * N.y) * ao
               + bounceCol * (0.55 - 0.45 * N.y) * (0.45 + 0.55 * ao)
               + sunCol * nd * vis * dapple;

    vec3 H = normalize(sun - rd);
    float rough = mix(mix(0.56, 0.85, band(0.5, 2.0, info.matType)), 0.18, wet);
    float specPow = mix(58.0, 12.0, rough);
    float fres = 0.04 + 0.96 * pow(max(1.0 - max(dot(N, -rd), 0.0), 1e-6), 5.0);
    float specGate = vis * ao * (1.0 - band(0.20, 0.70, info.grikeDepth));
    float spec = pow(max(dot(N, H), 0.0), specPow) * specGate * nd * dapple * mix(0.10, 0.72, wet)*(1.-.74*band(12.,75.,t));
    vec3 envSpec = skyColor(reflect(rd, N), sun, phase, neutral) * fres * ao * ao * (1.0 - band(0.25, 0.75, info.grikeDepth)) * mix(0.035, 0.38, wet)*(1.-.88*band(12.,75.,t));

    color = albedo * illum + sunCol * spec + envSpec;

    if(t<15. && abs(rd.z)>.15 && info.matType!=3. && soilField(p)<.56){
       vec4 grass=sward(p,rd,phase,footprint);
       vec3 light=skyAmb*.72+sunCol*vis*dapple*.46;
       color+= (grass.rgb*light-color*grass.a)*(1.-band(8.,15.,t));
    }
    float haze = 1.0 - exp(-pow(t / HAZE,1.28));
    vec3 fogCol = mix(vec3(0.32, 0.47, 0.65), skyColor(vec3(rd.x, 0.04, rd.z), sun, phase, neutral) * 0.92, 0.32);
    color = mix(color, fogCol, haze);

    // Diagnostics
    if (uDebug == 1) {
      float shade = 0.50 + 0.50 * sat(0.35 + 0.65 * dot(N, sun));
      vec3 baseVis = strataPalette(sz);
      float bedLine = 1.0 - band(0.0, 0.09, abs(fract(sz * 1.45) - 0.5));
      baseVis = mix(baseVis, vec3(0.98, 0.98, 1.0), bedLine * 0.42);

      float mMask = 1.0 - band(0.08, 0.30, info.dMaster);
      float cMask = 1.0 - band(0.06, 0.22, info.dCross);
      float sMask = 1.0 - band(0.03, 0.14, info.dSpur);
      vec3 netVis = baseVis;
      netVis = mix(netVis, vec3(0.92, 0.24, 0.78), sMask * 0.78);
      netVis = mix(netVis, vec3(0.98, 0.74, 0.18), cMask * 0.85);
      netVis = mix(netVis, vec3(0.10, 0.88, 0.96), mMask * 0.90);
      netVis = mix(netVis, vec3(1.00, 0.98, 0.68), info.junction * 0.88);
      color = netVis * shade;
    } else if (uDebug == 2) {
      vec3 clintC = mix(vec3(0.36, 0.68, 0.92), vec3(0.92, 0.97, 1.0), info.fluteCrest * 0.65);
      vec3 wallC  = vec3(0.24, 0.20, 0.74);
      vec3 floorC = vec3(0.16, 0.76, 0.42);
      vec3 scarC  = mix(vec3(0.86, 0.56, 0.22), vec3(0.76, 0.34, 0.46), info.screeMask * 0.75);
      scarC = mix(scarC, vec3(0.28, 0.58, 0.38), info.moorMask * 0.75);
      vec3 zone = (info.matType < 0.5) ? clintC
                : (info.matType < 1.5) ? wallC
                : (info.matType < 2.5) ? floorC
                                       : scarC;
      float contour = 1.0 - band(0.0, 0.08, abs(fract(p.y * 1.0) - 0.5));
      if(info.matType>3.5)zone=floorC;
      float shade = 0.45 + 0.55 * sat(dot(N, normalize(vec3(-0.6, 0.7, -0.4))) * 0.5 + 0.5);
      color = mix(zone * shade, vec3(0.98, 0.98, 1.0), contour * 0.32);
    }
  } else if (uDebug == 1 || uDebug == 2) {
    color = vec3(0.08, 0.10, 0.14);
  }

  if (uDebug == 0) {
    color = aces(color * 1.02);
  }

  vec3 outCol = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (neutral) {
    float l = dot(outCol, vec3(0.2126, 0.7152, 0.0722));
    outCol = vec3(l);
  }
  fragColor = vec4(outCol, 1.0);
}
