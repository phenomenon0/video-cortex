#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-65-star-dune-slipfaces
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Polynomial smooth minimum/maximum adapted from Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Vegetation-free star dune formed by three intersecting wind regimes:
// three nonidentical sinuous radiating arms meeting at a towering pyramidal
// crest junction, avalanche-groomed lee slipfaces at ~33 deg angle of repose,
// and locally oriented bifurcating aeolian ripples on windward slopes and aprons.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero at t = 1.2)
uniform float uOpen;      // 0.0 = default; > 0.5 = elevation contour & slipface brink overlay
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale, 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Close-up along crest brink & ripples
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse
uniform int uLight;       // 0 = Default sun, 1 = High daylight, 2 = Low grazing sun
uniform int uDebug;       // 0 = Beauty, 1 = Repose/slipface & ripple orientation, 2 = Arm/landform & contours
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary traversal & extended near ripple geometry
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

// Hash without Sine (David Hoskins, MIT)
float hash(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}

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

const mat2 ROT = mat2(0.8, 0.6, -0.6, 0.8);

float fbm3(vec2 p) {
  float v0 = vnoise(p);
  float v1 = vnoise(ROT * p * 2.04 + vec2(11.4, -5.2));
  float v2 = vnoise(p * 4.11 - vec2(6.3, 9.7));
  return 0.56 * v0 + 0.29 * v1 + 0.15 * v2;
}

// Smooth maximum (Inigo Quilez polynomial smin negated, MIT)
float smax(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k;
  return max(a, b) + 0.25 * h * h * k;
}

// Smooth positive ramp ~max(0, x) with corner radius eps
float posSmooth(float x, float eps) {
  return 0.5 * (sqrt(x * x + eps * eps) + x);
}

// World scale constants
const float FAR    = 2400.0;
const float SLOPE  = 1.65;
const float HAZE   = 1180.0;
const float PEAK_H = 58.0;

// Star dune central pyramidal crest junction
const vec2 SUMMIT = vec2(0.0, 10.0);

// Three constant intersecting seasonal wind regime unit vectors (plus interdune trade wind)
// Evaluated in constant-direction local frames and blended by arm weights to avoid phase-stretch whorls.
const vec2 W_ARM0 = vec2(.197,-.980);
const vec2 W_ARM1 = vec2(.629,.778);
const vec2 W_ARM2 = vec2( -0.89,  -0.456);
const vec2 W_ERG  = vec2( 0.85, -0.527); // Interdune corridor background trade wind

// Ridge coordinates: local axial fall and curvature determine the transverse
// gradient needed to stay near repose on the lee side.
vec4 arm(vec2 p,float a,float len,float amp,float freq,float hook,float signLee,float saddle){
 vec2 axis=vec2(cos(a),sin(a)),d=p-SUMMIT;
 float u=dot(d,axis), v=dot(d,vec2(-axis.y,axis.x));
 float x=max(u,0.), r=x/len;
 float bend=amp*sin(x*freq)+hook*r*r;
 float cut=(vnoise(vec2(.091*x,a*17.))-.5)*0.84+.15*(vnoise(vec2(.33*x,a))-.5);
 bend+=cut*smoothstep(2.,18.,x);
 float z=signLee*(v-bend);
 // Resolve the target gradient into along-crest and transverse
 // components. Relax the transverse slope near the runout.
 float stoss=posSmooth(-z,.22);
 float h=58.-58.*r+saddle*sin(x*.053);
 float height=h-length(vec2(stoss*(.198+.00112*min(stoss,120.)),.649*max(-u,0.)));
 if(z> -1.5){
   float db=amp*freq*cos(x*freq)+2.*hook*r/len;
   float dh=-58./len+saddle*.053*cos(x*.053);
   float g=1.+db*db;
   float descent=(sqrt(max(.001,.649*.649*g-dh*dh))-dh*db*signLee)/g;
   float run=posSmooth(z,.22);
   float drop=run*mix(.974*descent,.477,smoothstep(1.,41.,run));
   height=mix(height,h-length(vec2(drop,.649*max(-u,0.)))-.198*stoss,band(-1.5,-.25,z));
 }
 height=-smax(-height,-58.+.505*length(d)-.332*posSmooth(u,4.),9.);
 // Superimposed migrating bedforms only on open fetch
 float fetch=band(2.,14.,-z)*band(6.,53.,x)*band(0.,11.,height);
 if(fetch>0.){
   vec2 bed=vec2(x*.055,v*.026);
   float wind=vnoise(bed*.65+a);
   float front=.145*v+.043*x+3.1*wind+.48*sin(.128*x)+1.02*vnoise(bed*1.36);
   float bank=1.-sqrt(.001+sq(sin(front+.26*sin(2.*front+.62))));
   float field=band(.34,.78,vnoise(bed*.84+2.5));
   float tongue=band(.17,.75,fbm3(bed*1.3-5.));
   float offshoot=front*2.94+3.1*fbm3(bed*2.7)+.3*sin(.75*v+.41*x);
   float skin=fbm3(vec2(.061*x,v*.026)+17.);
   float sector=band(.41,.71,skin)*band(.19,.66,vnoise(bed*1.92));
   float ribbon=.68*v+.165*x+6.3*wind+4.*skin+3.*vnoise(bed*2.4)+1.13*fbm3(bed*5.5);
   height+=fetch*sector*(.022+.039*wind)*(.52-sqrt(.005+sq(sin(ribbon+.25*sin(2.*ribbon+.7)))));
   height+=fetch*tongue*.055*(.53-abs(sin(offshoot)));
   float younger=band(.36,.69,fbm3(bed*1.39-4.))*(1.-field*.74)*mix(.19,1.,band(.8,1.4,a)*(1.-band(1.6,2.5,a)));
   float line=.35*v+.13*x+4.*wind+1.76*vnoise(bed*2.3)+.43*vnoise(bed*4.9);
   height+=fetch*younger*.086*(.6-abs(sin(line+.25*sin(2.*line))));
   bank*=field;
   height+=fetch*(.11+.27*band(.22,.82,wind))*(bank-.25*field);
 }
 float debris=fbm3(vec2(x*.128+.019*z,z*.028));
 float lobes=band(.42,.78,debris)*band(.2,5.,z)*(1.-band(8.,39.,z+10.*debris));
 height+=.23*lobes*smoothstep(3.,19.,x);
 return vec4(height,z,exp(-sq(z/.98))*smoothstep(-1.,4.,u),r);
}

// Secondary surrounding erg dune chains receding into kilometer-scale atmospheric depth
float ergField(vec2 p) {
  float r = length(p - SUMMIT);
  float mask=smoothstep(129.,300.,r);
  if (mask <= 0.0001) return 0.0;

  vec2 q=ROT*p;
  float warp=89.*(fbm3(q*.0037)-.5)+36.*(vnoise(q*.011)-.5);
  float district=vnoise(q*.0028);
  float a=q.x*.023+q.y*.013+warp*.026+3.4*district;
  float b=q.y*.021-q.x*.014+warp*.012-4.*vnoise(ROT*q*.004);
  float h=10.+19.*district+3.*sin(b*.58);
  float spur=band(.34,.85,vnoise(q*.0057-2.));
  a+=1.1*(fbm3(q*.008)-.5);
  b+=.95*(fbm3(ROT*q*.013)-.5);
  float ridge=1.-abs(sin(.5*a+.16*sin(a+.84)+.23*spur*sin(b)));
  float second=1.-abs(sin(.5*b-.24*sin(b)));
  float sand=smax(h*ridge,(24.-h*.46)*second,12.);
  float shoulder=7.-.15*abs(p.y+337.+.32*p.x+42.*sin(.019*p.x)+warp*.42)-.0014*sq(p.x-31.);
  float row=band(.22,.68,vnoise(.0038*p+3.));
  float child=(9.+7.*spur)*(1.-abs(sin(1.24*b+.44*a+warp*.034)));
  return mask*(smax(sand*(.44+.49*row),shoulder,7.)+child*(1.-row)*.54+
    (42.+49.*spur)*smoothstep(420.,1100.,r)*fbm3(p*.0025));
}

float interduneBase(vec2 p) {
  vec2 q = mat2(0.86, -0.51, 0.51, 0.86) * p;
  float zibar = 1.15 * sin(q.x * 0.034 + 1.5 * fbm3(q * 0.013))
              + 1.3 * fbm3(p * 0.019 + vec2(3.7, -1.9));
  float swale = -1.8 * exp(-sq((p.y + 44.0) / 38.0)) * exp(-sq((p.x - 18.0) / 82.0));
  // Interdune sand sheets gather behind low secondary transverse brinks.
  vec2 uv=vec2(.49*p.x+.87*p.y,.87*p.x-.49*p.y);
  float district=fbm3(uv*.009+4.);
  float packet=band(.27,.7,district)*band(100.,204.,length(p-SUMMIT));
  if(packet>0.){
    vec2 cell=uv*vec2(.014,.034);
    float warp=fbm3(cell);
    float reach=band(.22,.81,vnoise(cell*.8));
    float run=.126*uv.y+.022*uv.x+3.4*warp+district*4.;
    float tongue=1.-sqrt(.0005+sq(sin(run+.29*sin(2.*run+.6))));
    float eddy=run*2.35+fbm3(cell*2.1)*4.+uv.x*.059;
    zibar+=packet*(reach*1.07*tongue+.49*(1.-reach)*(1.-abs(sin(eddy))));
  }
  return zibar + swale;
}

struct DuneInfo {
  float hBase;
  float starH;
  float slipMask;
  float brinkMask;
  float junctionMask;
  vec3 armWeights;
  float starBlend;
  vec2 rippleDir;
  float avalancheChute;
};

// Three nonidentical sinuous radiating arms meeting at the central pyramidal crest junction:
// Each season has a separate axis, asymmetry and horn curvature.
float evalStarRaw(vec2 p, out vec4 a0, out vec4 a1, out vec4 a2) {
  a0=arm(p,3.34,181.,-11.,.032,22.,1.,.8);
  a1=arm(p,-.68,212.,10.,.035,-19.,1.,1.25);
  a2=arm(p,1.47,225.,-24.,.035,-3.,1.,-2.4);
  // Smooth concave inter-arm amphitheater basins (wide k in troughs, crisp peak at summit)
  float rSum = length(p - SUMMIT);
  float kBasin = mix(.9, 10.0, smoothstep(5.0, 62.0, rSum));
  return smax(smax(a0.x, a1.x, kBasin), a2.x, kBasin);
}

float heightMacro(vec2 p) {
  // Beyond all horn tips the smooth union with sand has zero weight.
  if(dot(p-SUMMIT,p-SUMMIT)>380.*380.)return interduneBase(p)+ergField(p);
  vec4 a0, a1, a2;
  float star = evalStarRaw(p, a0, a1, a2);
  float brinkAny = max(a0.z, max(a1.z, a2.z));
  float undul = 0.22 * (fbm3(p * 0.040) - 0.5) * (1.0 - 0.92 * brinkAny) * smoothstep(3.0, 16.0, star);
  return interduneBase(p) + smax(star + undul, ergField(p), 9.0);
}

// Single constant-direction bifurcating aeolian ripple field (value and dominant wind gradient)
// Returns vec3(height, dh/dx, dh/dz)
vec3 rippleFieldConst(vec2 p, vec2 windDir, float wl) {
  vec2 perp = vec2(-windDir.y, windDir.x);
  float u = dot(p, windDir) / wl;
  float v = dot(p, perp) / (wl * 5.8);
  vec2 st=vec2(u,v);
  float sector=fbm3(st*vec2(.165,.87)+3.4);
  float drift=2.87*fbm3(st*vec2(.096,.68))+ .14*vnoise(st*vec2(.46,1.42));
  float theta=TAU*(u+drift+.27*vnoise(st*vec2(.24,1.6)));
  float fork=theta+TAU*(.283*u-.86*v+sector*1.32);
  float merge=band(.37,.62,sector);
  float h=mix(sin(theta),sin(fork),merge);
  float slopeScale=mix(cos(theta),1.154*cos(fork),merge)*TAU/wl;
  slopeScale*=1.+.45*h;
  h+=.225*(h*h-.5);
  float supply=.12+1.04*band(.23,.68,fbm3(st*vec2(.17,.53)-16.));
  supply*=.49+.63*band(.07,.47,abs(sector-.49)+.22*sector);
  h*=supply;
  slopeScale*=supply;
  return vec3(h, slopeScale * windDir.x, slopeScale * windDir.y);
}

// Evaluate blended locally oriented ripples across all three wind regimes + interdune trade wind
// Blends scalar heights & gradients AFTER computing each constant-direction regime -> zero phase whorls!
vec3 blendedRipples(vec2 p, DuneInfo info, float wlScale) {
  float wlDune = 0.169 * wlScale;
  float wlErg  = 0.52 * wlScale;
  vec3 r0 = rippleFieldConst(p, W_ARM0, wlDune);
  vec3 r1 = rippleFieldConst(p, W_ARM1, wlDune * 1.08);
  vec3 r2 = rippleFieldConst(p, W_ARM2, wlDune * 0.96);
  vec3 rE = rippleFieldConst(p, W_ERG,  wlErg);
  vec3 rStar = info.armWeights.x * r0 + info.armWeights.y * r1 + info.armWeights.z * r2;
  return mix(rE, rStar, info.starBlend);
}

DuneInfo queryDune(vec2 p) {
  DuneInfo info;
  vec4 a0, a1, a2;
  float star = evalStarRaw(p, a0, a1, a2);

  float mH = max(a0.x, max(a1.x, a2.x));
  vec3 w = exp((vec3(a0.x, a1.x, a2.x) - mH) * 1.1);
  w /= max(w.x + w.y + w.z, 1e-5);
  info.armWeights = w;

  // Crisp lee slipface mask starting cleanly right across the razor brink (erases transverse wind ripples immediately!)
  float lee0 = smoothstep(0.01, 0.32, a0.y) * smoothstep(3.0, 11.0, a0.x);
  float lee1 = smoothstep(0.01, 0.32, a1.y) * smoothstep(3.0, 11.0, a1.x);
  float lee2 = smoothstep(0.01, 0.32, a2.y) * smoothstep(3.0, 11.0, a2.x);
  float slip = dot(w, vec3(lee0, lee1, lee2));
  info.slipMask = sat(slip * smoothstep(2.8, 10.5, star));

  info.brinkMask = sat(dot(w, vec3(a0.z, a1.z, a2.z)));
  float rSum = length(p - SUMMIT);
  info.junctionMask = exp(-sq(rSum / 14.0)) * smoothstep(32.0, 52.0, star);
  info.starH = star;
  info.starBlend = smoothstep(1.5, 9.5, star);

  vec2 localW = w.x * W_ARM0 + w.y * W_ARM1 + w.z * W_ARM2;
  info.rippleDir = normalize(mix(W_ERG, normalize(localW + vec2(1e-5)), info.starBlend));

  float ch0 = fbm3(vec2(dot(p - SUMMIT, vec2(cos(3.34), sin(3.34))) * 0.20, a0.y * 0.04));
  float ch1 = fbm3(vec2(dot(p - SUMMIT, vec2(cos(-.68), sin(-.68))) * 0.20, a1.y * 0.04));
  float ch2 = fbm3(vec2(dot(p - SUMMIT, vec2(cos( 1.47), sin( 1.47))) * 0.20, a2.y * 0.04));
  info.avalancheChute = dot(w, vec3(ch0, ch1, ch2));

  float brinkAny = max(a0.z, max(a1.z, a2.z));
  float undul = 0.22 * (fbm3(p * 0.040) - 0.5) * (1.0 - 0.92 * brinkAny) * smoothstep(3.0, 16.0, star);
  info.hBase = interduneBase(p) + smax(star + undul, ergField(p), 9.0);
  return info;
}

// Near-field geometric ripple displacement (strictly band-limited, zero phase whorls)
float heightDetail(vec2 p, float dist, float maxRippleDist) {
  float h = heightMacro(p);
  if (dist > maxRippleDist) return h;
  float fade = (1.0 - smoothstep(maxRippleDist * 0.30, maxRippleDist, dist))*(1.-band(.018,.07,dist/uResolution.y));
  DuneInfo d = queryDune(p);
  float rip = blendedRipples(p, d, 1.0).x;
  float amp = mix(0.014, 0.0071, d.starBlend) * (1.0 - d.slipMask) * fade;
  return h + amp * rip;
}

// Procedural arid sky with delicate high-altitude cirrus drifting on 3.0s loop
vec3 skyColor(vec3 v, vec3 sun, float animAngle, bool neutral, float sunDiskScale) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith = vec3(.021,.11,.32);
  vec3 midSky = vec3(.105,.32,.64);
  vec3 horizon = mix(vec3(1.04, 0.86, 0.66), vec3(0.98, 0.74, 0.46), pow(s, 3.0));
  vec3 c = mix(horizon, midSky, pow(sat(y), 0.34));
  c = mix(c, zenith, pow(sat(y), 0.88));

  c += vec3(0.55, 0.32, 0.12) * pow(s, 5.0) * (1.0 - 0.55 * sat(y));

  vec2 q = v.xz / (y + 0.075);
  q = ROT * q * vec2(1.22, 3.18) + vec2(31.0, -12.0);
  // Steady drift with a smooth turnover of the high cloud field.
  float cycle=animAngle/TAU;
  vec2 drift=vec2(.083,.022);
  vec2 now=q-drift*cycle;
  float blend=band(.0,1.,cycle);
  float wisp1=mix(fbm3(now*.62),fbm3((now+drift)*.62),blend);
  float wisp2=mix(fbm3(now*1.85+vec2(4.2,-3.1)),fbm3((now+drift)*1.85+vec2(4.2,-3.1)),blend);
  float cirrus = band(0.53, 0.77, 0.68 * wisp1 + 0.32 * wisp2)
               * band(0.02, 0.22, y) * (1.0 - band(0.56, 0.95, y));
  vec3 cirrusCol = mix(vec3(0.84, 0.78, 0.70), vec3(1.16, 0.96, 0.76), 0.45 + 0.55 * pow(s, 2.0));
  c = mix(c, cirrusCol, cirrus * (neutral ? 0.20 : 0.27));

  float aureole = pow(s, 28.0) * 0.38 * sunDiskScale;
  float disc = band(0.9995, 0.99993, s) * 1.35 * sunDiskScale;
  c += vec3(0.95, 0.68, 0.38) * aureole + vec3(1.80, 1.40, 0.98) * disc;
  return c;
}

// A crosswind entrains fines over the north arm. The parcel coordinate
// advances by 21 metres per cycle. Sample the cross-section in ridge space.
float streamers(vec3 ro,vec3 rd,float endT,float ph){
  vec2 axis=vec2(cos(1.47),sin(1.47));
  vec2 side=vec2(-axis.y,axis.x);
  vec2 rel=ro.xz-SUMMIT;
  float u0=dot(rel,axis),du=dot(rd.xz,axis);
  float v0=dot(rel,side),dv=dot(rd.xz,side);
  vec2 range=vec2(0.,endT);
  vec2 a=(vec2(-1.,166.)-u0)/(abs(du)<1e-5?1e-5:du);
  vec2 b=(vec2(-30.,61.)-v0)/(abs(dv)<1e-5?1e-5:dv);
  range.x=max(range.x,max(min(a.x,a.y),min(b.x,b.y)));
  range.y=min(range.y,min(max(a.x,a.y),max(b.x,b.y)));
  if(range.y<=range.x)return 0.;
  float dt=(range.y-range.x)/96.,tau=0.;
  for(int i=0;i<96;++i){
    float t=range.x+(float(i)+.5)*dt;
    float x=u0+du*t;
    float curve=-24.*sin(.035*x)-3.*sq(x/225.)
      +((vnoise(vec2(.091*x,1.47*17.))-.5)*0.84+.15*(vnoise(vec2(.33*x,1.47))-.5))*smoothstep(2.,18.,x);
    float z=v0+dv*t-curve;
    if(z< -3. || z>31.)continue;
    float crest=58.-58.*x/225.-2.4*sin(.053*x);
    vec2 q=SUMMIT+axis*x+side*curve;
    float y=ro.y+rd.y*t-crest-interduneBase(q);
    if(abs(y)>13.)continue;
    float phase=z*TAU/21.-ph+.038*x;
    float source=fbm3(vec2(x*.122,4.+.057*z));
    float billow=fbm3(vec2(x*.42+.86*sin(phase),y*.73+1.3*cos(phase)));
    float thread=vnoise(vec2(.73*x+.44*cos(2.*phase),y*1.3+sin(phase)));
    phase+=.67*billow;
    float noise=fbm3(vec2(.097*x,.39*y)+vec2(1.8*sin(phase),cos(phase)));
    float gust=.5+.5*sin(phase+.077*x+4.*noise+0.83*sin(phase*2.+x*.21));
    float width=(1.38+.116*max(z,0.))*(.64+.74*billow);
    float lift=.4+.19*z-.012*z*z+2.4*(noise-.5);
    float density=exp(-sq((y-lift)/(.69*width)))*band(-2.8,.9,z)*(1.-band(3.,30.,z));
    density*=band(1.,7.,x)*(1.-band(86.,153.,x));
    tau+=density*(.13+.87*gust)*(.24+1.28*band(.28,.74,source))*(.21+.72*billow+.58*thread)*dt;
  }
  return 1.-exp(-.142*tau);
}

// ACES fitted transform (Stephen Hill, Baking Lab, MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
  const mat3 m2 = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

vec3 shade(vec2 pixel) {
  float phase = fract(uTime / 3.0);
  float animAngle = TAU * phase;

  int camMode = (uView != 0) ? uView : ((uCamMode == 1) ? 1 : 0);
  int lightMode = (uLightMode != 0) ? uLightMode : ((uLight == 2) ? 2 : (uLight == 1 ? 4 : 0));
  bool neutral = (lightMode == 1);

  // Elevated view down the curved near arm.
  vec3 eye = vec3(-98., 225., 189.);
  vec3 look = vec3(-9., 17., 15.);
  if (camMode == 1) {
    // Just above the active brink.
    vec2 bp = vec2(31., 59.);
    float bh = heightMacro(bp);
    eye = vec3(31., bh + 1.09, 59.);
    look = vec3(6., bh + 4., 14.);
  } else if (camMode == 2) {
    // Reverse: south-southeast elevated vista looking back across the sunlit Arm 0/Arm 1 basin & erg horizon
    eye = vec3(92.0, 52.0, -138.0);
    look = vec3(-8.0, 24.0, 10.0);
  }
  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  } else {
    eye.y = max(eye.y, heightMacro(eye.xz) + 1.02);
  }

  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), fwd));
  vec3 up = cross(fwd, right);
  eye += uSlide * right;

  vec2 uv = (2.0 * pixel - uResolution) / max(1.0, uResolution.y);
  vec3 v = normalize(fwd + (camMode==0?.485:.44) * (uv.x * right + uv.y * up));

  vec3 sun;
  if (lightMode == 1) {
    sun = normalize(vec3(.96,.32,.26));
  } else if (lightMode == 2) {
    // Ultra-low grazing golden cross-sun raking sharply across ripples & slipface ridges
    sun = normalize(vec3(-0.88, 0.14, -0.45));
  } else if (lightMode == 3) {
    // Dramatic backlit sun behind the central crest junction from the hero camera perspective
    sun = normalize(vec3(0.35, 0.12, -0.94));
  } else if (lightMode == 4) {
    // uLight == 1 alternate high desert sun
    sun = normalize(vec3(-0.32, 0.88, 0.35));
  } else {
    // Hero golden late-afternoon cross-sun (~13 deg elevation): blazing sunlit gentle (~12.5 deg) rippled stoss
    // contrasted sharply across the knife-edge brink against deeply shadowed steep (~33.4 deg) smooth slipfaces!
    sun = normalize(vec3(.767, .343, .642));
  }

  float maxRippleDist = uReference ? 64.0 : 32.0;
  float t = 0.0, lo = 0.0, gap = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 122.0;
  float rise = v.y;
  float above = eye.y - ceiling;
  if (above > 0.0) {
    t = rise < 0.0 ? above / -rise : FAR + 1.0;
  }

  int maxSteps = uReference ? 3200 : 1800;
  float stepMul = uReference ? 0.56 : 0.96;
  for (int i = 0; i < 3200; i++) {
    steps = i;
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.05 && rise >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float h = (t < maxRippleDist) ? heightDetail(p.xz, t, maxRippleDist) : heightMacro(p.xz);
    gap = p.y - h;
    if (gap <= 0.0) {
      hit = true;
      break;
    }
    lo = t;
    float minS = max(0.008, t * (uReference ? 0.0009 : 0.0018));
    float bound = gap / (0.11 + max(0.0, -v.y) + (uReference ? SLOPE * 1.45 : SLOPE) * length(v.xz));
    t += max(minS, min(bound * stepMul, FAR * 0.015));
  }

  vec3 sunCol = neutral        ? vec3(1.62)
              : lightMode == 2 ? vec3(2.68, 1.48, 0.74)
              : lightMode == 3 ? vec3(2.45, 1.62, 0.90)
              : lightMode == 4 ? vec3(1.72, 1.62, 1.42)
                               : vec3(3.3, 1.68, .85);
  vec3 skyAmb = neutral        ? vec3(0.30)
              : lightMode == 2 ? vec3(0.18, 0.27, 0.48)
              : lightMode == 3 ? vec3(0.22, 0.34, 0.56)
                               : vec3(.113,.245,.59);
  vec3 bounceCol = neutral ? vec3(0.20) : vec3(0.54, 0.29, 0.13);

  float sunDiskScale = neutral ? 0.15 : (lightMode == 3 ? 0.52 : 0.85);
  vec3 color = skyColor(v, sun, animAngle, neutral, sunDiskScale);
  float primaryT = FAR;

  if (hit) {
    for (int i = 0; i < 7; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * v;
      float hm = (m < maxRippleDist) ? heightDetail(pm.xz, m, maxRippleDist) : heightMacro(pm.xz);
      if (pm.y > hm) lo = m;
      else t = m;
    }
    primaryT = t;
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float footprint = max(0.0002, t / max(1.0, uResolution.y));

    DuneInfo info = queryDune(q);

    float e = max(0.020, footprint * (uReference ? 0.65 : 1.05));
    vec2 dx = vec2(e, 0.0);
    float hx = heightMacro(q + dx) - heightMacro(q - dx);
    float hz = heightMacro(q + dx.yx) - heightMacro(q - dx.yx);
    vec3 macroN = normalize(vec3(-hx, 2.0 * e, -hz));

    // Projected ground-plane pixel footprint (Nyquist-clean at grazing angles)
    float cosInc = max(0.16, abs(dot(v, macroN)));
    float groundPx = footprint / cosInc;

    float slopeTan = length(macroN.xz) / max(macroN.y, 1e-4);
    float slopeDeg = atan(slopeTan) * (180.0 / PI);

    // Phase-continuous locally oriented ripples (fine wind ripples + medium megaripples)
    // Present on windward stoss slopes & interdune floor; cleanly erased on smooth lee slipfaces at repose!
    float wlBase = mix(0.52, 0.169, info.starBlend);
    float ripFade  = (1.0 - band(0.10, 0.34, groundPx / wlBase)) * (1.0 - info.slipMask);
    float ripMFade = (1.-band(60.,130.,t))* (1.0 - band(0.09, 0.34, groundPx / (wlBase * 3.2))) * (1.0 - info.slipMask);

    vec3 ripFine = (ripFade  > 0.001) ? blendedRipples(q, info, 1.0) : vec3(0.0);
    vec3 ripMed  = (ripMFade > 0.001) ? blendedRipples(q, info, 3.2) : vec3(0.0);

    // Subtle downslope grainflow avalanche striations & slump lobes on smooth lee slipfaces
    float slipFade = (1.0 - band(0.05, 0.42, groundPx)) * info.slipMask;
    vec2 downSlope = normalize(macroN.xz + vec2(1e-5));
    vec2 crossSlope = vec2(-downSlope.y, downSlope.x);
    float striaU = dot(q,vec2(.1,.995)) * 1.35;
    float striaV = dot(q,vec2(-.995,.1)) * .11;
    float stria = fbm3(vec2(striaU, striaV)) - fbm3(vec2(striaU + 0.16, striaV));

    vec3 normal = normalize(macroN
      - vec3(ripFine.y, 0.0, ripFine.z) * (0.0075 * ripFade)
      - vec3(ripMed.y,  0.0, ripMed.z)  * (0.0015 * ripMFade)
      + vec3(crossSlope.x, 0.0, crossSlope.y) * (0.068 * stria * slipFade));

    // Material palette: rich Namib/Saharan iron-oxide-coated quartz sand with sorting contrast
    float broadVar = fbm3(ROT*q * vec2(.016,.042) + vec2(4.1, -2.7));
    float grainVar = fbm3(q * 0.36);
    // Wind sorting at the scale of sand sheets and coarse ripple trains.
    vec2 fetchFrame=vec2(dot(q,W_ARM2),dot(q,vec2(.456,-.89)));
    float scour=fbm3(fetchFrame*vec2(.21,.049)+broadVar*2.);
    float train=fbm3(fetchFrame*vec2(.91,.22)+scour*1.7);
    grainVar+=(scour-.5)*3.4+(train-.5)*4.*(1.-band(.2,1.,groundPx));
    float microGrain = .5+(vnoise(q * 152.)-.5)*(1.-band(.002,.009,footprint))
      +.44*(vnoise(ROT*q*31.)-.5)*(1.-band(.012,.036,footprint));

    vec3 lagSand   = vec3(.45,.243,.15);
    vec3 stossSand = vec3(.73,.318,.117);
    vec3 crestSand = vec3(.93,.58,.294);
    vec3 slipSand  = vec3(0.66, 0.29, 0.135);

    vec3 albedo = mix(lagSand, stossSand, info.starBlend * (0.72 + 0.28 * broadVar));
    albedo = mix(albedo, crestSand, smoothstep(20.0, 52.0, info.starH) * 0.48);
    albedo = mix(albedo, slipSand, info.slipMask * (0.33 + 0.86 * info.avalancheChute));

    float heavy=band(.30,.74,fbm3(ROT*q*1.8))*(1.-band(.014,.08,groundPx));
    albedo*=1.-.41*heavy*band(.0,.7,-ripFine.x);
    albedo *= 0.95 + 0.046 * grainVar + 0.12 * ripFine.x * ripFade + 0.025 * ripMed.x * ripMFade + 0.22 * (microGrain - 0.5);

    // Soft terrain self-shadowing (prompt.md H.4)
    float vis = 1.0;
    float reach = 0.25;
    vec3 shOrig = p + macroN * 0.08;
    float shK = (lightMode == 2) ? 32.0 : 41.0;
    for (int i = 0; i < 157; i++) {
      vec3 a = shOrig + sun * reach;
      float g = a.y - heightMacro(a.xz);
      if (g <= 0.0) {
        vis = 0.0;
        break;
      }
      vis = min(vis, shK * g / reach);
      if (vis < 0.004 || reach > 430.0) break;
      reach += clamp(g * 0.55, 0.10 + 0.013 * reach, 1.2 + 0.09 * reach);
    }
    vis = sat(vis);


    float nd = max(dot(normal, sun), 0.0);
    float nv = max(dot(normal, -v), 0.0);
    float backScatter = 0.86 + 0.14 * sat(1.0 - nv);
    float directGate = band(0.0, 0.08, max(dot(macroN, sun), 0.0));
    float shadowTerm = vis * directGate;

    float bowl=0.;
    for(int k=0;k<4;k++){
      vec2 dir=vec2(cos(float(k)*PI*.5),sin(float(k)*PI*.5));
      bowl+=max(0.,heightMacro(q+dir*21.)-p.y+dot(macroN.xz,dir)*21./macroN.y);
    }
    float ao = (.65+.35*band(-3.,43.,p.y))*exp(-.032*bowl);
    vec3 illum = skyAmb * (0.40 + 0.60 * normal.y) * ao
               + bounceCol * (0.28 - 0.21 * normal.y + .25*max(normal.z,0.)+.21*max(normal.x,0.)) * (0.51 + 0.49 * vis)
               + sunCol * nd * vis * backScatter;
    color = albedo * illum;

    // Fine silica grain specular sheen & backlit crest rim
    vec3 hv = normalize(sun - v);
    float nh = max(dot(normal, hv), 0.0);
    float broadSpec = pow(nh, 18.0) * .041 * shadowTerm;
    float glint = pow(nh, 92.0) * band(0.68, 0.90, vnoise(q * 19.0))
                * (1.0 - band(0.012, 0.09, groundPx)) * .043 * shadowTerm;
    float rimLight = pow(max(1.0 - nv, 0.0), 3.0) * pow(max(dot(v, sun), 0.0), 3.0)
                   * info.brinkMask * (lightMode == 3 ? 0.36 : 0.14);
    color += sunCol * (broadSpec + glint) + vec3(0.95, 0.68, 0.36) * rimLight;

    if (uOpen > 0.5 && uDebug == 0) {
      float cont = 1.0 - smoothstep(0.0, max(0.08, groundPx * 1.1), abs(fract(p.y * 0.2) - 0.5) * 5.0);
      vec3 ov = mix(vec3(0.95, 0.88, 0.72), vec3(1.0, 0.35, 0.15), info.slipMask);
      color = mix(color, ov * (0.65 + 0.35 * nd), 0.45 * max(cont, info.brinkMask * 0.65));
    }

    // Warm Saharan dust aerial perspective
    float haze = 1.0 - exp(-pow(t / HAZE,1.77)*(.88+.22*exp(-max(p.y,0.)*.055)));
    vec3 dustCol = mix(vec3(0.56, 0.57, 0.66), skyColor(vec3(v.x, 0.028, v.z), sun, animAngle, neutral, 0.2) * 0.92, 0.24);
    color = mix(color, dustCol, haze);

    // Diagnostic Mode 1 (Mechanism-specific):
    // Lee slipfaces at angle of repose (~30-35 deg) in vivid crimson-orange,
    // razor crest brinks in bright white, windward slopes encoded by local wind-regime azimuth
    // modulated by actual locally oriented ripple crests!
    if (uDebug == 1) {
      float reposeBand = smoothstep(26.0, 32.5, slopeDeg) * info.slipMask;
      vec3 regCol = info.armWeights.x * vec3(0.14, 0.72, 0.88)   // Regime 0: cyan-blue
                  + info.armWeights.y * vec3(0.18, 0.82, 0.46)   // Regime 1: emerald-teal
                  + info.armWeights.z * vec3(0.92, 0.76, 0.18);  // Regime 2: warm gold
      regCol = mix(vec3(0.58, 0.66, 0.48), regCol, info.starBlend);
      vec3 rDiag = blendedRipples(q, info, 2.6);
      float ripTick = .86+.14*(2.*smoothstep(-.2,.5,rDiag.x)-1.)*(1.-info.slipMask)*(1.-band(.1,.38,groundPx/(2.6*wlBase)));
      vec3 slipCol = mix(vec3(0.94, 0.36, 0.08), vec3(1.0, 0.12, 0.04), reposeBand);
      vec3 diag = mix(regCol * ripTick, slipCol, info.slipMask);
      diag = mix(diag, vec3(0.98, 0.98, 0.96), info.brinkMask * 0.88);
      color = diag * (0.67 + 0.33 * sat(dot(macroN, normalize(vec3(-0.65, 0.68, -0.35)))));
    }

    // Diagnostic Mode 2 (Placement / Landform / Arm Segmentation):
    // Arm 0 (amber), Arm 1 (emerald), Arm 2 (cobalt), central pyramidal crest junction (magenta),
    // interdune erg floor (warm slate), overlaid with crisp 5 m elevation contours.
    if (uDebug == 2) {
      vec3 armCol = info.armWeights.x * vec3(0.95, 0.58, 0.14)
                  + info.armWeights.y * vec3(0.18, 0.76, 0.44)
                  + info.armWeights.z * vec3(0.22, 0.48, 0.92);
      vec3 baseSeg = mix(vec3(0.32, 0.35, 0.40), armCol, info.starBlend);
      baseSeg = mix(baseSeg, vec3(0.96, 0.25, 0.78), info.junctionMask * 0.88);
      float cont = 1.0 - smoothstep(0.0, max(0.08, groundPx * 1.1), abs(fract(p.y * 0.2) - 0.5) * 5.0);
      baseSeg = mix(baseSeg, vec3(0.98), cont * 0.72);
      color = baseSeg * (0.50 + 0.50 * sat(dot(macroN, normalize(vec3(-0.65, 0.68, -0.35)))));
    }
  } else if (uDebug == 1) {
    color = vec3(0.10, 0.12, 0.16);
  } else if (uDebug == 2) {
    color = vec3(float(steps) / float(maxSteps), 0.12, 0.22);
  }

  if (uDebug == 0 && !neutral) {
    float veil=streamers(eye,v,primaryT,animAngle);
    color=mix(color,vec3(1.51,.87,.52)*(.72+.28*max(dot(sun,v),0.)),veil);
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
  vec3 sum=vec3(0.);
  for(int j=0;j<2;j++){
    vec2 offset=vec2(.24,-.245)*(j==0?-1.:1.);
    sum+=shade(gl_FragCoord.xy+offset);
  }
  fragColor=vec4(sum*.5,1.);
}
