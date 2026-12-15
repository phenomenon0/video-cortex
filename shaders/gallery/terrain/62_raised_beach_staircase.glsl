#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-62-raised-beach-staircase
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Polynomial smooth minimum adapted from Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Postglacial raised beaches on a bare sub-arctic headland (inspired by Jura / Varanger / Svalbard).
// An asymmetric glaciated rocky promontory stepped by four isostatically uplifted wave-cut benches
// at discrete paleo sea levels, each crowned by organic multi-scale strandline cobble storm ridges
// and backed by craggy fractured paleo-cliff risers with talus aprons, transitioning above the
// marine limit into frost-shattered bedrock tors and below into a wet shingle foreshore and
// active foaming swash zone in a seamless 3.0-second loop.
// World coordinates in metres; +Y up. See terrain/README.md.

uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = present sea level; > 0.5 = Bench 2 paleo-transgression sea level (+8.4 m)
uniform int uLightMode;   // 0 = Hero/uLight, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero coastal panorama, 1 = Close-up swash & lower strandline cobble ridges
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse (upper marine-limit shoulder looking seaward)
uniform int uLight;       // 0 = Default sun, 1 = High sun, 2 = Grazing sun (when uLightMode == 0)
uniform int uDebug;       // 0 = Beauty, 1 = Paleo sea-level epochs & strandlines, 2 = Landform/clast process map
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary traversal for intersection checks
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR  = 1550.0;
const float HAZE = 950.0;

// Discrete postglacial paleo sea levels (metres above present MSL)
const float BENCH1_Y = 3.8;
const float BENCH2_Y = 8.4;
const float BENCH3_Y = 13.6;
const float BENCH4_Y = 19.4;

// Camera presets (world metres, +Y up)
const vec3 EYE     = vec3(13., 38., -51.);
const vec3 LOOK    = vec3(-13., 11., 28.);
const vec3 CLOSE   = vec3(-1.6, 1.46, -18.);
const vec3 CLOOK   = vec3(-5.5, -.57, -10.);
const vec3 REVERSE = vec3(-32.0, 44.5, 76.0);
const vec3 RLOOK   = vec3(14.0, 4.5, -24.0);

// Sun directions (low crisp high-latitude cross-light to carve every cobble ridge & fractured cliff riser)
const vec3 SUN_HERO    = vec3(0.72, 0.48, 0.67);
const vec3 SUN_HIGH    = vec3(0.36, 0.85, 0.38);
const vec3 SUN_GRAZING = vec3(0.92, 0.135, 0.37);
const vec3 SUN_BACKLIT = vec3(-0.30, 0.21, 0.93);

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

float smin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - 0.25 * h * h * k;
}

float smax(float a, float b, float k) {
  return -smin(-a, -b, k);
}

// Hash without Sine (David Hoskins, MIT)
float hash(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}

vec2 hash2(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.xx + a.yz) * a.zy);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

const mat2 R2 = mat2(0.8, 0.6, -0.6, 0.8);
const mat2 R3 = mat2(0.5403, 0.8415, -0.8415, 0.5403);

float fbm(vec2 p) {
  float s = 0.54 * vnoise(p);
  p = R2 * p * 2.03 + vec2(17.1, -9.4);
  s += 0.27 * vnoise(p);
  p = R2 * p * 2.05 + vec2(-11.3, 14.7);
  s += 0.13 * vnoise(p);
  p = R2 * p * 2.02 + vec2(5.9, -13.2);
  s += 0.06 * vnoise(p);
  return s;
}

float fbm2(vec2 p) {
  return 0.66 * vnoise(p) + 0.34 * vnoise(R2 * p * 2.07 + vec2(13.2, -7.8));
}
float animPhase() {
  return fract(uTime / 3.0) * TAU;
}

float seaDatum() {
  return uOpen > 0.5 ? BENCH2_Y : 0.0;
}

// Primary land surface attributes shared by shading and teaching modes.
struct StairData {
  float h;
  float benchIdx;     // 0 = active shore/seabed, 1..4 = paleo benches, 5 = above marine limit
  float cliffMask;    // 1 on steep fractured wave-cut paleo-cliff risers
  float talusMask;    // 1 on frost-shattered angular scree fans at riser bases
  float ridgeCrest;   // 1 on concentric strandline cobble ridge crests
  float notchLine;    // 1 along exact paleo-shoreline cliff-foot notch
  float dCoast;
  float isDistant;
  float isSkerry;
};
float jag(vec2 p){
 vec2 i=floor(p), f=fract(p);
 return mix(hash(i),hash(i+1.),min(f.x,f.y))+max(f.x-f.y,0.)*(hash(i+vec2(1,0))-hash(i))+max(f.y-f.x,0.)*(hash(i+vec2(0,1))-hash(i));
}
float lobe(float z,float w){return exp(-sq(z/w));}
// Overlapping clasts embedded in the sediment surface.
vec2 drift(vec2 p){
 return vec2(vnoise(.77*p+31.),vnoise(.84*R2*p+19.))-.5;
}
vec2 shingle(vec2 q){
 vec2 id=floor(q),v=fract(q);
 vec2 best=vec2(0);
 for(int j=0;j<2;j++)for(int i=0;i<2;i++){
  vec2 k=vec2(i,j);
  vec2 r=hash2(id+k);
  vec2 a=v-k-.81*(r-.5);
  vec2 axis=normalize(r-.5+vec2(.00001,0.));
  a=mat2(axis.x,axis.y,-axis.y,axis.x)*a;
  a.y*=1.06+.84*r.x;
  float size=.136+.322*hash(id+k+9.);
  a*=1.+.09*abs(a.yx)*3.;
  float bevel=max(abs(a.x+.18*a.y),abs(a.y-.29*a.x));
  float y=size*(.65+.47*r.x)*(sqrt(max(0.,1.-mix(dot(a,a),bevel*bevel,.88*r.y)/(size*size)))-.27);
  y=smin(y,size*(.46+.38*r.y)+.23*a.y-.14*a.x,.075);
  if(y>best.x)best=vec2(y,r.y);
 }
 return best;
}
StairData evalStaircase(vec2 p,bool detail){
 float z=p.y;
 float spur=33.*lobe(z-54.,26.)-9.*lobe(z-6.,22.)+8.*lobe(z+39.,17.);
 float d=spur-p.x-.014*sq(max(z-87.,0.))+8.*(fbm2(p*.035)-.5);
 float n=jag(R2*p*.28)-.5, f=jag(p*1.12)-.5;
 float fault=4.4*(jag(p*.097)-.5)+1.55*n+.54*f;
 float gully=lobe(z-23.+.45*p.x+3.*n,4.+.065*max(d,0.));
 d-=gully*(3.+.118*max(d,0.));
 float breakage=band(.26,.69,fbm2(p*.115+28.));
 float split=abs(jag(R3*p*vec2(.18,.61))-.48);
 float crack=(1.-band(.01,.124,split))*(.34+.66*breakage);
 float h=clamp(.168*d,-14.,1.58);
 float cliff=0.,ridge=0.,idx=0.,tal=0.,notch=0.;
 for(int i=0;i<5;i++){
  float a=float(i);
  float b=d-(11.7+14.6*a)+fault*(1.+.17*a)+8.*(vnoise(vec2(z*.048,a*5.3))-.5);
  float slide=lobe(z-12.-a*10.,8.)+.6*lobe(z+10.+2.*a,5.);
  b+=slide*(a-2.)*1.9+(jag(p*.39+a*8.)-.5)*1.28;
  b+=breakage*(1.57*n+.46*f)-.19*crack;
  float w=1.64+2.86*vnoise(vec2(7.+a,z*.053))+2.88*slide;
  float k=band(-w,w,b);
  k=mix(k, .38*band(-w,-.36*w,b)+.62*band(-.1*w,w,b),.73*breakage);
  float fall=lobe(b+.8*w,1.1+.7*w);
  h+=k*(i==0?2.22:i==1?4.6:i==2?5.2:i==3?5.8:6.3);
  float r=lobe(b-4.6-1.7*n,1.38+.3*a)*(1.-.9*slide);
  h+=  .52*r+(.25+1.75*gully+.83*slide+.82*n+.21*f)*fall;
  ridge+=r;cliff+=4.*k*(1.-k);tal+=fall;notch+=lobe(b+w,.28);
  idx+=step(0.,b);
 }
 h+=(.32*n+.105*f)*(1.+sat(cliff+tal)*1.35)-.13*crack*sat(cliff+.56*tal)+band(73.,98.,d)*(13.*fbm(p*.043)+5.*n+5.*lobe(z-57.,12.));
 float sk=5.-length((R2*(p-vec2(29.,29.)))*vec2(.47,.87))+fault;
 float reef=sk*.88-3.*lobe(p.x-28.,1.86)+1.85*n+1.18*f-.9*crack;
 float rock=band(h-.3,h+.3,reef);
 h=max(reef,h);
 float cluster=band(.45,.69,fbm2(p*.34));
 float fan=band(.3,.71,fbm2(p*.17+9.));
 float blocks=shingle(R3*p*.68+.42*drift(p*.61)+vec2(.55*n,.2*f)).x;
 float slab=blocks*(.05+1.94*fan*(.12+.35*cluster+tal+.52*rock))*(1.-.7*sat(cliff));
 float cobble=shingle(R2*p*1.52+.64*drift(p)+vec2(n,f*.28)).x*(.155+.41*cluster+.33*tal*fan+.25*ridge*cluster)*(1.-.86*sat(cliff))
    +.016*(jag(R3*p*8.)-.5);
 // Coarse stones displace the finer shingle underneath them.
 float gravel=d<15.?max(.15*shingle(R3*p*7.6).x,.062*shingle(R2*p*15.3).x)*(1.-band(10.,15.,d)):0.;
 h+=max(slab,max(cobble,gravel));
 return StairData(h,idx,max(rock,cliff),tal,ridge,notch,d,0.,rock);
}
float terrainHeight(vec2 p) {
  return evalStaircase(p, false).h;
}

float terrainHeightHi(vec2 p) {
  return evalStaircase(p, true).h;
}

// Refracted swell + surging active swash sheet (seamless 3.0s loop)
float waterLevel(vec2 p,out float a,out float b){
 a=.48*p.x-.15*p.y+animPhase()+.6*sin(p.y*.19)+1.3*fbm2(p*.115);
 b=sin(a);
 return seaDatum()+.247*b+.048*b*b+.058*sin(p.x*.84+.34*p.y+2.*animPhase())+.019*sin(1.86*p.x-.72*p.y+3.*animPhase()+2.*vnoise(p*.24));
}
float waterHeight(vec2 p){float a,b;return waterLevel(p,a,b);}
vec3 skyColor(vec3 rd, vec3 sunDir, vec3 sunCol) {
  float y = max(0.001, rd.y);
  float s = max(dot(rd, sunDir), 0.0);
  float ph = animPhase();

  vec3 zenith  = vec3(0.026, 0.143, 0.284);
  vec3 horizon = mix(vec3(0.58, 0.70, 0.80), vec3(0.95, 0.80, 0.60), pow(s, 2.6));
  if (uLightMode == 2) {
    zenith  = vec3(0.065, 0.15, 0.34);
    horizon = mix(vec3(0.50, 0.58, 0.68), vec3(1.04, 0.68, 0.36), pow(s, 2.1));
  } else if (uLightMode == 3) {
    zenith  = vec3(0.08, 0.17, 0.36);
    horizon = mix(vec3(0.52, 0.63, 0.74), vec3(1.12, 0.76, 0.44), pow(s, 1.9));
  }
  vec3 col = mix(horizon, zenith, pow(sat(2.1*y), 0.51));
  col += sunCol * 0.20 * pow(s, 7.0) * (1.0 - 0.55 * sat(y));

  vec2 q = rd.xz / (y + 0.14);
  q = R3 * q * vec2(1.5, 1.28) + vec2(8.0, 13.0);

  // Two overlapping windows of wind transport, fading before each reset.
  float u=ph/TAU,v=fract(u+.5);
  vec2 wind=vec2(.18,-.04);
  float scud=mix(fbm(q*2.3-wind*(u-.5)),fbm(q*2.3-wind*(v-.5)),.5+.5*cos(ph));
  float cl=.49*fbm(q*vec2(.53,1.1))+.31*scud+.2*fbm(q*6.1);
  float clMask = band(0.41, 0.595, cl) * band(0.005, 0.085, y);
  float clLit = band(0.63, 0.89, 1.19-cl + 0.09 * pow(s, 2.0));
  vec3 cShadow = mix(vec3(0.185, 0.249, 0.326), vec3(0.58, 0.54, 0.54), pow(s, 2.4));
  vec3 cBright = mix(vec3(0.96, 0.98, 1.02), sunCol * 0.74, 0.34 + 0.36 * pow(s, 2.0));
  col = mix(col, mix(cShadow, cBright, clLit), clMask * 0.85);

  col += sunCol * (0.26 * pow(s, 24.0) + 0.62 * band(0.9985, 0.9999, s));
  return col;
}

// ACES fitted filmic tonemap (Stephen Hill, Baking Lab, MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(0.59719, 0.07600, 0.02840,
                       0.35458, 0.90834, 0.13383,
                       0.04823, 0.01566, 0.83777);
  const mat3 m2 = mat3(1.60475, -0.10208, -0.00327,
                      -0.53108,  1.10813, -0.07276,
                      -0.07367, -0.00605,  1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}
void evalMaterial(vec3 p,vec3 N,StairData st,float px,float waterY,out vec3 base,out float wet,out vec3 microN){
 vec2 q=p.xz;
 float rock=sat(max(st.cliffMask,.23*(1.-band(.57,.89,N.y)))+band(21.,26.,p.y));
 float m=fbm(q*.22+p.y*.38);
 base=mix(vec3(.38,.336,.28),vec3(.136,.119,.105),rock)*(.5+m);
 vec2 stone=shingle(R2*q*1.52+.64*drift(q)+vec2(jag(R2*q*.28)-.5,(jag(q*1.12)-.5)*.28));
 vec2 grit=shingle(R3*q*7.6);
 float fine=mix(fbm2(q*47.),.5,band(.02,.085,px));
 float gravel=mix(.61,.89*grit.y+.5,band(0.,.13,grit.x));
 vec2 block=shingle(R3*q*.68+.42*drift(q*.61)+vec2(.55*(jag(R2*q*.28)-.5),.2*(jag(q*1.12)-.5)));
 float slab=block.x;
 float fan=band(.3,.71,fbm2(q*.17+9.));
 float cluster=band(.45,.69,fbm2(q*.34));
 float bHeight=slab*(.05+1.94*fan*(.12+.35*cluster+st.talusMask+.52*st.isSkerry))*(1.-.7*sat(st.cliffMask));
 float cHeight=stone.x*(.155+.41*cluster+.33*st.talusMask*fan+.25*st.ridgeCrest*cluster)*(1.-.86*sat(st.cliffMask))+.016*(jag(R3*q*8.)-.5);
 float gHeight=.15*grit.x;
 float leader=mix(stone.y,block.y,step(cHeight,bHeight));
 float relief=max(bHeight,cHeight);
 float seed=mix(grit.y,leader,step(gHeight,relief));
 gravel=mix(gravel,.77,band(.04,.18,slab));
 base*=mix(.84,mix(gravel, .37+1.12*stone.y,band(0.,.14,stone.x)),1.-band(.025,.093,px))*(.73+.54*fine);
 base*=.78+.35*m;
 float surface=band(.004,.024,max(relief,gHeight));
 vec3 mineral=mix(vec3(.049,.055,.062),vec3(.265,.234,.189),band(.17,.77,seed));
 mineral=mix(mineral,vec3(.39,.366,.33),band(.82,.93,seed));
 float vein=abs(fract(dot(q,vec2(3.4,2.6))+seed*15.+.145*fbm(q*26.))-.5);
 mineral+=.18*(1.-band(.004,.027,vein))*band(.49,.7,m);
 base=mix(base,mineral*(.82+.32*fine+.39*(fbm(q*134.)-.5)*(1.-band(.004,.012,px))),surface*(1.-band(.026,.091,px)));
 base*=mix(.71,1.,max(surface,band(.0,.11,grit.x)))*(1.+.36*band(.022,.12,px));
 // Dipping bedding and steep cross-joints, sampled on the exposed face.
 vec2 uv=vec2(dot(q,vec2(.48,.87)),p.y-.175*p.z+.11*p.x);
 uv+=.054*vec2(jag(uv*4.),jag(uv.yx*5.));
 vec2 crossBed=vec2(dot(q,vec2(-.87,.48)),uv.y);
 float bed=uv.y+.26*fbm(uv*.8)+.084*jag(uv*3.);
 float layer=fbm(vec2(uv.x*2.3,bed*5.));
 float seam=abs(jag(vec2(uv.x*.86+.31*bed,bed*.31))-.5);
 float exposure=fbm(crossBed*vec2(2.6,4.3)+.13*uv);
 layer=.56*layer+.44*exposure;
 float iron=band(.42,.72,.57*fbm(uv*.32+2.)+.43*fbm(crossBed*.55)+.21*(layer-.5));
 vec3 slate=mix(vec3(.075,.077,.081),vec3(.194,.122,.082),iron);
 slate*=(.38+1.19*layer)*(.52+.55*band(.01,.073,seam))*(.41+1.19*fbm2(uv*9.));
 slate*=.55+.88*fbm2(crossBed*10.2+q*.65);
 base=mix(base,slate,rock);
 float age=band(2.9,9.,p.y);
 float cover=band(.25,.56,fbm(q*.22)+.32*(m-.5)+.12*(fine-.5));
 float heath=age*band(.48,.92,N.y)*cover*(1.-st.ridgeCrest*.77);
 base=mix(base,mix(vec3( .088,.096,.028),vec3(.39,.205,.041),band(.32,.69,m))*(.39+1.06*fine),heath);
 base=mix(base,vec3(.24,.124,.052),rock*band(.63,.78,fbm(uv*1.21))*band(.9,2.,p.y)*(1.-band(5.,7.,p.y)));
 wet=1.-band(.08,1.33,p.y-seaDatum());
 base*=1.-.43*wet;
 microN=normalize(N+rock*vec3(layer-.5,jag(uv*4.)-.5,seam-.2)*.99+vec3(jag(q*23.)-.5,0.,fine-.5)*(.49*(1.-band(.017,.088,px))));
}
// uDebug == 1: Paleo Sea-Level Epochs & Concentric Strandline Chronosequence
vec3 debugPalette1(vec3 p, vec3 N, StairData st, float waterY, float depth) {
  vec3 c;
  if (depth > 0.02) {
    c = mix(vec3(0.14, 0.66, 0.78), vec3(0.06, 0.20, 0.44), band(0.0, 5.5, depth));
  } else if (st.benchIdx < 0.5) {
    c = vec3(0.28, 0.74, 0.76);
  } else if (st.benchIdx < 1.5) {
    c = vec3(0.22, 0.70, 0.52);
  } else if (st.benchIdx < 2.5) {
    c = vec3(0.46, 0.78, 0.30);
  } else if (st.benchIdx < 3.5) {
    c = vec3(0.86, 0.68, 0.22);
  } else if (st.benchIdx < 4.5) {
    c = vec3(0.88, 0.42, 0.24);
  } else {
    c = vec3(0.46, 0.48, 0.56);
  }
  float shade = 0.44 + 0.56 * sat(dot(N, normalize(vec3(0.65, 0.62, 0.44))));
  if (depth <= 0.02) c *= shade;
  c = mix(c, vec3(0.98, 0.92, 0.40), st.ridgeCrest * 0.56 * (1.0 - band(0.0, 0.08, depth)));
  c = mix(c, vec3(0.96, 0.98, 1.0), st.notchLine * 0.80 * (1.0 - band(0.0, 0.08, depth)));
  float shoreLine = exp(-sq((st.h - waterY) / 0.22));
  c = mix(c, vec3(0.96, 1.0, 1.0), shoreLine * 0.90);
  return c;
}

// uDebug == 2: Landform Process & Representation Diagnostic
vec3 debugPalette2(vec3 p, vec3 N, StairData st, float depth, float t) {
  float slopeSteep = 1.0 - band(0.68, 0.92, N.y);
  float rChan = sat(st.cliffMask * 0.85 + slopeSteep * 0.75);
  float gChan = sat((1.0 - rChan) * (0.35 + 0.65 * st.ridgeCrest)) * (1.0 - band(0.0, 0.08, depth));
  float bChan = sat(depth / 4.5 + 0.35 * band(0.0, 0.15, depth));
  vec3 c = vec3(0.14 + 0.78 * rChan, 0.14 + 0.76 * gChan, 0.14 + 0.80 * bChan);
  // Highlight frost-shattered scree talus aprons in warm ochre-orange
  c = mix(c, vec3(0.86, 0.58, 0.22), st.talusMask * 0.55 * (1.0 - band(0.0, 0.08, depth)));
  float shade = 0.52 + 0.48 * sat(dot(N, normalize(vec3(0.55, 0.74, 0.38))));
  if (depth <= 0.02) c *= shade;
  float elevLine = 1.0 - band(0.04, 0.14, abs(fract(st.h / 5.0 + 0.5) - 0.5) * 5.0);
  float gridX = 1.0 - band(0.12, 0.32, abs(fract(p.x / 20.0 + 0.5) - 0.5) * 20.0);
  float gridZ = 1.0 - band(0.12, 0.32, abs(fract(p.z / 20.0 + 0.5) - 0.5) * 20.0);
  float grid = max(gridX, gridZ) * (1.0 - band(160.0, 480.0, t));
  c = mix(c, vec3(0.95, 0.96, 0.98), max(elevLine * 0.55 * (1.0 - band(0.0, 0.08, depth)), grid * 0.25));
  return c;
}

// Remote fjord shores projected at three distances.
vec3 sound(vec3 eye,vec3 rd,vec3 sky){
 vec3 c=sky;
 float a=atan(rd.x,rd.z+.000001);
 if(rd.y<0.){
   float t=(eye.y-seaDatum())/max(.0001,-rd.y);
   float wind=fbm2((eye.xz+rd.xz*t)*vec2(.094,.085));
   c=mix(vec3(.135,.218,.263)*(.71+.55*wind+.19*fbm2((eye.xz+rd.xz*t)*vec2(.086,.67))),sky,band(225.,1850.,t)*.84);
 }
 for(int i=0;i<3;i++){
   float k=float(i),D=2500.-930.*k;
   vec2 q=vec2(sin(a)*5.+eye.x/D*5.,4.72+k*12.+(1.-cos(a))*3.);
   float mass=fbm(q)+.16*jag(q*6.)+.05*jag(q*19.);
   float angle=sin(a);
   float h=(.128-.034*k)*mass-.024-.035*lobe(angle+.03,.18)+.027*k*band(.07,.49,angle);
   if(i==0)h+=.036*lobe(angle+.37,.151)+.027*lobe(angle-.17,.05);
   if(i==1)h+=.035*lobe(angle-.11,.104)-.051*lobe(angle+.29,.27);
   if(i==2)h+=.024*lobe(angle-.24,.08)-.038+.013*(jag(q*3.5)-.5);
   h+=.006*(jag(q*37.)-.5);
   float y=rd.y+(eye.y-seaDatum())/D;
   vec3 crag=mix(vec3(.105,.166,.21),vec3(.48,.59,.69),.81-.301*k);
   float couloir=fbm(q*vec2(14.,3.)+y*39.);
   crag*=.71+.26*fbm(q*vec2(13.,2.)+y*21.)+.22*couloir+.13*fbm(q*vec2(41.,5.)+vec2(y*44.,y*83.));
   crag=mix(crag,vec3(.71,.77,.8),.67*band(.061,.109,y+.08*(couloir-.5))*band(.32,.65,couloir));
   c=mix(c,crag,band(-.002,.001,y)*(1.-band(h-.002,h+.001,y)));
 }
 return c;
}
void main() {
  vec3 eye = EYE, look = LOOK;
  int viewSel = uView;
  if (viewSel == 0 && uCamMode == 1) viewSel = 1;
  if (viewSel == 1) {
    eye = CLOSE;
    look = CLOOK;
  } else if (viewSel == 2) {
    eye = REVERSE;
    look = RLOOK;
  }
  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  }

  if(uOpen>.5 && viewSel==1 && length(uEye-uTarget)<.001){eye=vec3(-12.,11.,-20.);look=vec3(-23.,8.4,-4.);}
  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(fwd, abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0)));
  vec3 up = cross(right, fwd);
  eye += uSlide * right;
  if (length(uEye - uTarget) <= 0.001) {
    float floorY = max(terrainHeight(eye.xz), waterHeight(eye.xz)) + 0.85;
    eye.y = max(eye.y, floorY);
  }

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / uResolution.y;
  vec3 rd = normalize(fwd + 0.52 * (uv.x * right + uv.y * up));

  vec3 sunDir = normalize(SUN_HERO);
  vec3 sunCol = vec3(2.25, 1.98, 1.62);
  vec3 skyAmb = vec3(0.29, 0.395, 0.545);
  if (uLightMode == 0) {
    if (uLight == 1) {
      sunDir = normalize(SUN_HIGH);
      sunCol = vec3(2.15, 2.08, 1.96);
      skyAmb = vec3(0.30, 0.44, 0.60);
    } else if (uLight == 2) {
      sunDir = normalize(SUN_GRAZING);
      sunCol = vec3(2.55, 1.70, 1.04);
      skyAmb = vec3(0.22, 0.32, 0.48);
    }
  } else if (uLightMode == 1) {
    sunDir = normalize(vec3(0.74, 0.38, 0.55));
    sunCol = vec3(2.05);
    skyAmb = vec3(0.36);
  } else if (uLightMode == 2) {
    sunDir = normalize(SUN_GRAZING);
    sunCol = vec3(2.65, 1.64, 0.95);
    skyAmb = vec3(0.22, 0.31, 0.47);
  } else if (uLightMode == 3) {
    sunDir = normalize(SUN_BACKLIT);
    sunCol = vec3(2.55, 1.82, 1.15);
    skyAmb = vec3(0.24, 0.34, 0.50);
  }

  float ceiling = 48.0;
  float t = 0.0, tPrev = 0.0;
  bool hit = false;
  if (eye.y > ceiling) {
    if (rd.y < -1e-4) t = (ceiling - eye.y) / rd.y;
    else t = FAR + 1.0;
  }

  int maxSteps = uReference ? 500 : 390;
  float stepScale = uReference ? 0.16 : 0.28;
  for (int i = 0; i < 500; i++) {
    if (i >= maxSteps || t > 260.) break;
    vec3 p = eye + t * rd;
    if (p.y > ceiling + 0.5 && rd.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float surfY = terrainHeight(p.xz);
    if(p.y<seaDatum()+.38)surfY=max(surfY,waterHeight(p.xz));
    else surfY=max(surfY,seaDatum()+.19);
    float gap = p.y - surfY;
    if (gap <= 0.00075 * (1.0 + 0.085 * t)) {
      hit = true;
      break;
    }
    tPrev = t;
    float dtMin = (uReference ? 0.002 : 0.0025) + t * (uReference ? 0.00092 : 0.0012);
    float dt = max(dtMin, min(gap * stepScale, 12.0));
    t += dt;
  }

  vec3 col = skyColor(rd, sunDir, sunCol);

  if (hit) {
    float lo = tPrev, hi = t;
    for (int i = 0; i < 6; i++) {
      float m = 0.5 * (lo + hi);
      vec3 pm = eye + m * rd;
      if (pm.y > max(terrainHeight(pm.xz), waterHeight(pm.xz))) lo = m;
      else hi = m;
    }
    t = hi;
    vec3 p = eye + t * rd;
    vec2 q = p.xz;
    float footprint = max(0.0005, t / uResolution.y);

    StairData st = evalStaircase(q, true);
    float swashPhase = 0.0, swashPulse = 0.0;
    float wY = waterLevel(q, swashPhase, swashPulse);
    float depth = max(0.0, wY - st.h);

    float eps = max(0.0015, footprint * 0.86);
    float hx = terrainHeightHi(q + vec2(eps, 0.0)) - terrainHeightHi(q - vec2(eps, 0.0));
    float hz = terrainHeightHi(q + vec2(0.0, eps)) - terrainHeightHi(q - vec2(0.0, eps));
    vec3 N = normalize(vec3(-hx, 2.0 * eps, -hz));

    if (uDebug == 1) {
      col = debugPalette1(p, N, st, wY, depth);
    } else if (uDebug == 2) {
      col = debugPalette2(p, N, st, depth, t);
    } else {
      float vis = 1.0;
      float reach = max(0.009, footprint * 1.3);
      for (int i = 0; i < 36; i++) {
        vec3 sp = p + N*min(.027,footprint*.45)+sunDir * reach;
        if (sp.y > ceiling) break;
        float g = sp.y - terrainHeight(sp.xz);
        vis = min(vis, sat(0.5 + g / (0.042 + reach * 0.092)));
        if (vis < 0.005) { vis = 0.0; break; }
        reach += clamp(g * 0.55, 0.016 + reach * 0.19, 5.5 + reach * 0.22);
      }

      vec3 albedo, microN;
      float wet = 0.0;
      evalMaterial(vec3(q.x, st.h, q.y), N, st, footprint, wY, albedo, wet, microN);

      float ndl = max(dot(microN, sunDir), 0.0);
      float hemi = 0.44 + 0.56 * microN.y;
      float ao = 1.0 - 0.18 * st.notchLine - 0.16 * st.cliffMask * (1.0 - microN.y);
      vec3 bounce = vec3(0.14, 0.16, 0.19) * sat(-microN.y * 0.5 + 0.5) * 0.34;
      vec3 illum = (skyAmb * hemi + bounce) * ao + sunCol * ndl * vis;
      col = albedo * illum;

      vec3 H = normalize(sunDir - rd);
      float specPow = mix(18.0, 96.0, wet);
      float specGain = mix(0.016, 0.135, wet);
      col += sunCol * pow(max(dot(microN, H), 0.0), specPow) * specGain * vis;
      if (wet > 0.05) {
        float fresWet = 0.03 + 0.35 * pow(1.0 - sat(dot(-rd, microN)), 4.0) * wet;
        col = mix(col, skyColor(reflect(rd, microN), sunDir, sunCol) * 0.68, fresWet * 0.42);
      }

      if (depth > 0.001) {
        float ph = animPhase();
        // Multi-scale glancing-angle wind-chop & swell normals (zero horizontal grating in mid-sound!)
        float ampNear = 1.0 - band(0.043, 0.24, footprint);
        float ampWind = 1.0 - band(0.24, 1.8, footprint);
        vec2 wuv = q * 0.48;
        vec2 capGrad = vec2(
          vnoise(wuv * 3.1 + vec2(sin(ph), cos(ph)) * 0.45) - vnoise(wuv * 3.1 + vec2(0.18, 0.0) + vec2(sin(ph), cos(ph)) * 0.45),
          vnoise(wuv * 3.4 + vec2(cos(ph), -sin(ph)) * 0.45) - vnoise(wuv * 3.4 + vec2(0.0, 0.18) + vec2(cos(ph), -sin(ph)) * 0.45)
        );
        vec2 windUV = R2 * q * 0.14 + vec2(0.35 * sin(ph), -0.25 * cos(ph));
        vec2 windGrad = vec2(
          fbm2(windUV + vec2(0.15, 0.0)) - fbm2(windUV),
          fbm2(windUV + vec2(0.0, 0.15)) - fbm2(windUV)
        );
        // Damp wave slope cleanly right at the thin film edge so water-to-wet-cobble contact has zero normal pop
        float depthCalm = band(0.0, 0.28, depth);
        float swellTilt = -0.102 * cos(swashPhase) * ampNear * depthCalm;
        vec3 wn = normalize(vec3(swellTilt + (0.32 * capGrad.x * ampNear + 0.29 * windGrad.x * ampWind) * depthCalm,
                                 1.0,
                                 0.028 * cos(swashPhase) * ampNear * depthCalm + (0.32 * capGrad.y * ampNear + 0.29 * windGrad.y * ampWind) * depthCalm));

        // Physical shallow transmission over continuous wet cobbles (no abrupt jump at depth = 0!)
        vec2 ripple=q*vec2(2.19,4.8);
        float windSea=sin(dot(q,vec2(1.86,-.72))+3.*ph+2.*vnoise(q*.24)+1.57);
        float cap=fbm2(ripple+vec2(sin(ph),cos(ph))*.34)-.5;
        wn=normalize(wn+vec3(-.035*windSea+.21*cap,0.,.014*windSea-.31*cap)*depthCalm*(1.-band(.08,.25,footprint)));
        vec3 refr = refract(rd, wn, 1.0 / 1.333);
        float pathLen = depth / max(0.35, -refr.y);
        vec3 tr = exp(-pathLen * vec3(0.58, 0.22, 0.17));
        vec3 waterBody = mix(vec3(0.021, 0.257, 0.213), vec3(0.008, 0.064, 0.094), band(0.9, 7.0, pathLen));
        float sss = pow(sat(dot(rd, sunDir)), 3.0) * (0.35 + 0.65 * vis);
        waterBody += vec3(0.03, 0.16, 0.15) * sss * (1.0 - band(1.5, 8.0, depth));

        // At depth -> 0, refracted wet bed matches dry-side wet substrate (col) continuously!
        vec3 underCol = mix(col, vec3(.056,.104,.096), band(0.0, 0.22, depth)) * tr + waterBody * (1.0 - tr);
        vec3 reflDir = reflect(rd, wn);
        vec3 reflSky = mix(skyColor(reflDir, sunDir, sunCol),vec3(.305,.466,.59),band(.035,.19,footprint)*.84);
        float windStreak = 0.78 + 0.22 * fbm2(q * vec2(0.022, 0.065) + vec2(0.2 * sin(ph), 0.0));
        // Ramp Fresnel reflection smoothly across shallow film depth & glancing view angle (eliminates hard waterline cut!)
        float filmRamp = band(0.0, max(0.22, footprint * 0.90), depth);
        float fres = (0.052 + 0.58 * pow(1.0 - sat(dot(-rd, wn)), 4.6)) * windStreak * filmRamp;
        vec3 waterCol = mix(underCol, reflSky * (0.66 + 0.34 * vis), fres);
        waterCol += sunCol * pow(max(dot(reflDir, sunDir), 0.0), 260.0) * vis * 0.92 * filmRamp;

        // Shoaling fronts and bubble streaks follow crest phase and local depth.
        vec2 foamQ=q+vec2(-1.02*cos(swashPhase),.14*sin(swashPhase));
        float foamWeb=fbm(foamQ*vec2(1.6,1.05));
        float bubbles=mix(fbm(foamQ*vec2(22.,31.)),.5,band(.016,.05,footprint));
        foamWeb+=.63*(bubbles-.5);
        float lace=abs(fbm2(foamQ*4.2)-.5);
        float breaking=band(.05,.89,swashPulse+.64*(foamWeb-.5));
        float tongues=1.-band(.26,1.61,depth+.48*(foamWeb-.5));
        float breaker=band(.37,.63,foamWeb+.33*breaking-.09*depth+.08);
        float foamMask=tongues*breaker*(.32+.65*breaking)*(.39+.63*band(.02,.15,lace+.24*(bubbles-.5)))*(.47+.91*bubbles)*
          band(.01,.145,depth)*(1.-band(.17,.48,footprint));
        float runup=band(.005,.076,depth)*(1.-band(.07,.24,depth))*(.36+.47*foamWeb);
        float crest=band(.74,1.06,swashPulse+.36*(foamWeb-.5))*band(.21,.8,depth)*(1.-band(.9,2.6,depth));
        foamMask=sat(foamMask+(.52*runup+.68*crest)*band(.26,.63,foamWeb+.28*(bubbles-.5)));
        vec3 foamCol = vec3(0.86, 0.90, 0.93) * (skyAmb * 0.68 + sunCol * 0.40 * vis);
        waterCol = mix(waterCol, foamCol, foamMask);

        // Wavelength- & footprint-aware shallow edge coverage (eliminates razor-sharp land/water seams!)
        float edgeCoverage = band(0.0, max(0.043, footprint * 0.48), depth);
        col = mix(col, waterCol, edgeCoverage);
      }

      // Layered cool maritime atmospheric depth
      float haze = 1.0 - exp(-t / HAZE);
      float lowMist = (1.0 - band(-1.0, 18.0, p.y)) * (1.0 - exp(-t / 520.0)) * 0.22;
      vec3 fogCol = mix(vec3(.28,.39,.51),vec3(.69,.63,.55),pow(sat(dot(rd,sunDir)),4.));
      col = mix(col, fogCol, sat(haze + lowMist));
    }
    if(t>145. && uDebug==0) col=mix(col,sound(eye,rd,skyColor(rd,sunDir,sunCol)),band(145.,245.,t));
  } else if(uDebug==0) col=sound(eye,rd,col);

  if (uDebug == 0) {
    col = aces(col * 1.08);
  }
  col = pow(max(col, 0.0), vec3(1.0 / 2.2));

  if (uLightMode == 1) {
    float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));
    col = vec3(lum);
  }

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
