#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-19-rift-front
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Normal-fault footwall triangular facets incised by canyons above coalescing alluvial fans.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform int uView, uLight, uDebug;
uniform float uSlide;    // lateral camera translation in metres
uniform bool uReference; // finer primary traversal for intersection checks
uniform vec3 uEye, uTarget;
uniform int uCamMode, uLightMode;
uniform float uTime;
out vec4 fragColor;
float phase;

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

const float UNIT = 42.0, FAR = 2600.0, SLOPE = 4.8, HAZE = 995.0;
const vec3 EYE = vec3(-128., 38., -108.);
const vec3 LOOK = vec3(16., 38., 12.);
const vec3 CLOSE = vec3(-54., 11., -53.);
const vec3 CLOOK = vec3(14., 33., 9.);
const vec3 REVERSE = vec3(-115.0, 72.0, 148.0);
const vec3 RLOOK = vec3(18.0, 22.0, -24.0);
// Raking late-afternoon Basin & Range sun sculpting the triangular fault facets
const vec3 SUN = vec3(-0.46, 0.235, 0.89);


float front(float z){
 return .04*z+7.*band(-36.,15.,z)-12.*band(83.,115.,z)+9.*sin(.018*z);
}
// Distributaries diverge across the fan, with abandoned bars between.
vec2 washes(vec2 p,vec3 d){
 float r=max(0.,-d.x);
 float catchment=n(vec2((p.y-d.y)*.018,5.));
 // Channel migration and avulsion around gravel bars.
 float bend=fb(vec2(.063*r,catchment*32.))-.5;
 float off=d.y+r*(.37*bend+.38*(catchment-.55))+
           (.8+.06*r)*(fb(p*vec2(.22,.14))-.5);
 float w=1.92+.063*r*(.46+1.15*n(p*.078));
 float mainChannel=abs(off+.077*r+1.8*n(.145*p));
 float splitAt=12.+32.*catchment;
 float fork=abs(off-(.21+.31*catchment)*(r-splitAt)-.091*r*bend);
 float branch=fork/(w*.68)+.13+.52*n(p*.072)+1.4*(1.-band(splitAt,splitAt+15.,r));
 float cut=min(mainChannel/w,branch);
 return vec2(exp(-cut*cut),1.-band(.75,2.8,cut))*(1.-band(-1.,19.,d.x))*(1.-band(42.,66.,abs(d.y)));
}
// Signed distance along the fault to the nearest drainage axis.
vec3 drainage(vec2 p,out vec2 wash){
 float x=p.x-front(p.y);
 float z=p.y+max(x,0.)*(.46*n(p*.009)-.24)+4.*(n(p*.057)-.5);
 float a=floor(z/104.); wash=vec2(0.);
 vec2 d=vec2(999.,0.); float sediment=0.;
 for(int i=-1;i<=1;i++){
  float id=a+float(i), k=hash(vec2(id,12));
  float y=z-(id+.14+.72*k)*104.;
  float r=max(0.,-x);
  float lobes=length(vec2(r,(y+r*(k-.45)*.5)*1.05));
  lobes=sqrt(lobes*lobes+110.)-9.;
  sediment=max(sediment,(7.+5.*k)*sq(max(0.,1.-lobes/(140.+55.*k))));
  if(abs(y)<66.)wash=max(wash,washes(p,vec3(x,y,0.)));
  if(abs(y)<abs(d.x))d=vec2(y,k);
 }
 return vec3(x,d.x,sediment);
}
float bedding(vec2 p,float h){
 return h+.135*p.y-.19*p.x+3.*n(p*.05);
}
// Broken blocks with bevelled corners, buried below the fan surface.
float clast(vec2 p){
 vec2 i=floor(p), q=fract(p)-.5;
 float k=hash(i+67.);
 float j=hash(i+9.);
 q+=.27*(vec2(hash(i),hash(i-5.))-.5);
 float a=5.*j+.7*n(p*.17);
 q=mat2(cos(a),sin(a),-sin(a),cos(a))*q;
 float chip=n(p*13.+3.);
 float size=hash(i-2.);
 float radius=.112+.191*size;
 q.y*=1.02+.84*hash(i+5.);
 // Concave breaks on the exposed rim and two nonparallel fracture planes.
 float edge=max(max(abs(q.x),abs(q.y)),.76*(abs(q.x)+abs(q.y)));
 edge+=.034*(chip-.42)+.033*max(0.,n(p*6.)-.43);
 float bevel=radius-edge;
 float slab=.041+.081*size*size+.04*(n(8.*p)-.5);
 slab+=.022*(chip-.5)+dot(q,vec2(j-.43,k-.73))*.48;
 slab=min(slab,.076+.13*j-.53*q.x+.26*q.y);
 return max(0.,min(slab,(.59+.96*j)*bevel))*band(.36,.8,k);
}
float debris(vec2 p){
 float group=band(.29,.60,fb(p*.058));
 vec2 q=p+3.7*vec2(n(p*.082),n(R*p*.086));
 return group*(7.2*clast(R*q*.193)*band(.32,.67,n(q*.096))+2.4*clast(q*.54))+.81*clast(R*p*1.42)*(.72+.82*group)+.25*clast(p*3.24+13.);
}
float lag(vec2 p,float x,float water){
 return debris(p)*(.44+.67*band(-73.,-15.,x))*(1.-water*.89)*(1.-band(-9.,12.,x));
}
float height(vec2 p){
 vec2 wash; vec3 d=drainage(p,wash);
 float x=d.x, y=abs(d.y), r=max(0.,-x);

 float fan=d.z*(1.-.109*wash.x)+.21*fb(R*p*.63)+.42*fb(p*.17+1.7*n(p*.065));
 float h=max(x,0.);
 float crest=28.+41.*n(p*.009)+19.*ridge(p*.024)+62.*exp(-sq((p.y-22.)/55.));
 float cut=fb(p*vec2(.036,.109)+n(p*.065));
 float flank=fb(vec2(.029*p.x,.047*p.y)+.61*cut);
 // Side gullies converge down dip. Joint spacing varies between fault blocks.
 float block=n(vec2(.012*p.y,4.2));
 vec2 fold=vec2(.021*p.x,.038*p.y+.016*p.x*(block-.51)+.45*flank);
 float incision=abs(fb(fold)-.51);
 float chute=exp(-(8.+10.*block)*incision)*(.4+1.14*n(.027*p));
 float slide=exp(-sq((p.y-105.+.42*h)/35.));
 float toe=max(0.,x+24.+28.*(flank-.55)+10.*(n(p*.086)-.5)-9.*chute)*.52*band(2.,32.,y);
 float facet=(h+band(0.,24.,h)*(10.*cut-5.))*(1.02+.36*n(p*.013));
 float spur=band(6.,32.,h)*(fb(p*.033+19.)-.54);
 float gorge=.23*h+(1.02+.62*n(p*.015))*max(0.,y-4.-5.*flank)+10.+32.*spur;
 facet+=band(0.,26.,h)*(22.*(flank-.48)-9.*chute);
 gorge+=band(0.,35.,h)*(23.*(cut-.5)-8.*chute);
 // Resistant core behind the fractured face of the near spur.
 float core=exp(-sq((p.y-21.+.09*h)/29.));
 gorge+=band(18.,72.,h)*13.*core;
 facet+=band(7.,61.,h)*14.*core;
 float breach=24.*exp(-sq((p.y-147.+.28*h)/32.));
 facet-=(breach+slide*31.)*band(3.,41.,h);
 crest-=slide*23.;
 toe+=slide*6.*band(-60.,-9.,x);
 float relief=band(0.,46.,h)*(10.*ridge(p*.044)+2.*n(p*.24)-6.);
 float rock=min(crest,min(gorge,facet))+relief;
 float bench=bedding(p,rock);
 float fracture=abs(n(R*p*.21)-.43)+.43*abs(n(p*.51)-.58);
 rock+=band(2.,14.,h)*(2.8*band(.42,.57,n(vec2(bench*.18,9.)))+3.2*fracture+.84*n(p*1.2)+.38*n(R*p*2.5)-2.1);
 float apron= min(toe,crest*.55)*(1.-.21*cut)+band(-16.,12.,x)*(6.*fb(p*.135)-2.8);
 float rubble=lag(p,x,wash.y);
 return max(fan,max(apron,rock))+rubble+.23*fb(p*.4)+.067*fb(p*2.6)
       + band(360.,660.,abs(p.y))*92.*fb(p*.005);
}
vec3 material(vec3 p,vec3 N,float px){
 vec2 wash; vec3 d=drainage(p.xz,wash);
 float bed=fb(vec2(bedding(p.xz,p.y)*.18,p.z*.024));
 vec3 stone=mix(vec3(.097,.053,.046),vec3(.58,.295,.146),bed);
 vec3 dust=mix(vec3(.23,.14,.095),vec3(.6,.435,.26),fb(p.xz*.078));

 float mature=band(.32,.69,fb(p.xz*.035+17.)+.15*fb(p.xz*.63));
 dust=mix(dust,vec3(.115,.088,.069),mature*.75);
 dust=mix(dust,vec3(.73,.529,.337),.75*wash.x+.21*wash.y);
 vec2 plane=vec2(dot(p.xz,vec2(.78,-.63)),p.y+.47*p.x+.24*p.z);
 float mottling=.48*fb(p.xz*.67+p.y*vec2(.21,.38))+.52*fb(plane*1.23);
 float chips=fb(plane*3.8);
 float joint=fb(vec2(p.z*.09+bedding(p.xz,p.y)*.48,p.x*.16));
 stone=mix(stone,vec3(.096,.075,.068),.68*band(.47,.71,joint));
 float seam=fb(vec2(.31*bedding(p.xz,p.y)+.3*mottling,.049*p.z+.033*p.x));
 float varnish=band(.46,.65,seam+.14*(chips-.5));
 stone=mix(stone,vec3(.092,.067,.062),.46*varnish);
 stone*=.47+1.06*chips;
 float grit=fb(p.xz*4.6+p.y*.97);
 dust*=.48+.66*fb(p.xz*3.)+.39*grit;
 stone*=.57+.86*grit;
 dust=mix(dust,stone*(.27+.86*chips),band(.003,.049,lag(p.xz,d.x,wash.y)));
 dust*=.63+.69*mottling;
 stone*=.52+.9*mottling;
 return mix(dust,stone,max(band(8.,23.,d.x+15.*(mottling-.5)),1.-band(.54,.83,N.y)));
}

// Two advected parcels crossfade at zero opacity on reset.
float drift(vec2 q,vec2 wind){
 float a=phase/6.2831853,b=fract(a+.5);
 return mix(fb(q-wind*b+vec2(3.74,8.32)),fb(q-wind*a),sq(sin(phase*.5)));
}
vec3 dustAir(vec3 eye,vec3 v,float t,vec3 col){
 if(v.y>=0. && eye.y>=26.)return col;
 float start=max(0.,(eye.y-26.)/max(.0001,-v.y));
 float end=min(t,v.y>0.?(26.-eye.y)/max(.0001,v.y):(eye.y+1.)/max(.0001,-v.y));
 float span=max(0.,end-start);
 float tau=0.;
 for(int i=0;i<18;i++){
  vec3 p=eye+v*(start+span*(float(i)+.5)/18.);
  float x=p.x-front(p.z);
  float base=2.+9.*band(-132.,0.,x);
  float veil=exp(-sq((p.y-base-2.)/4.3))*(1.-band(-32.,0.,x));
  float gust=drift(p.xz*vec2(.063,.024)+p.y*.14,vec2(-.22,.82));
  tau+=veil*band(.46,.78,gust)*band(.28,.65,n(p.xz*.018));
 }
 return mix(col,vec3(.82,.456,.22),1.-exp(-tau*span*.00161));
}
vec3 sky(vec3 v, vec3 sun) {
  float y = max(.001, v.y);
  float s = max(dot(v, sun), 0.);
  vec3 zenith = vec3(.015,.108,.239);
  vec3 horizon = vec3(1.58,.839,.458);
  vec3 c = mix(horizon, zenith, 1.-exp(-6.3*y));
  c += vec3(.48, .31, .14) * pow(s, 6.) * (1. - .55 * sat(y));
  vec2 q = v.xz / (y + .055);
  q = R * q * vec2(1.46, 1.15) + vec2(53.5, 12.1);
  float vaporField = .68 * drift(q * .76,vec2(-.126,.209)) + .22 * drift(q * 3.1,vec2(-.514,.853)) + .10 * drift(q * 11.,vec2(-1.824,3.025));
  // A persistent high deck carries slowly shearing, advected edges.
  float cloud=.62*vaporField+.28*fb(q*.76-vec2(-.05,.09))+.10*drift(q*6.,vec2(-.995,1.65));
  float vapor = band(.559, .74, cloud) * band(.01, .16, y);
  vec3 cCol = mix(vec3(.34, .34, .43), vec3(1.36, .823, .54), band(.46, .68, cloud));
  c = mix(c, cCol, vapor * .69);
  return c + vec3(.52, .35, .16) * pow(s, 28.) + vec3(3.0, 2.4, 1.7) * band(.9996, .99995, s);
}

vec3 aces(vec3 x) {
  const mat3 m1 = mat3(.59719, .07600, .02840, .35458, .90834, .13383, .04823, .01566, .83777);
  const mat3 m2 = mat3(1.60475, -.10208, -.00327, -.53108, 1.10813, -.07276, -.07367, -.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + .0245786) - .000090537;
  vec3 b = v * (.983729 * v + .4329510) + .238081;
  return clamp(m2 * (a / b), 0., 1.);
}

vec3 sampleTerrain(vec2 coord) {
  phase=6.2831853*fract(uTime/3.);
  int light=uLightMode==0?uLight:uLightMode==2?3:uLightMode==3?2:1;
  vec3 eye = EYE, look = LOOK;
  if (uView == 1 || uCamMode==1) {
    eye = CLOSE;
    look = CLOOK;
  }
  if (uView == 2) {
    eye = REVERSE;
    look = RLOOK;
  }
  if (length(uEye - uTarget) > .001) {
    eye = uEye;
    look = uTarget;
  }
  vec3 f = normalize(look - eye),
       right = normalize(cross(abs(f.y) > .999 ? vec3(0, 0, 1) : vec3(0, 1, 0), f)),
       up = cross(f, right);
  eye += uSlide * right;
  vec2 uv = (2. * coord - uResolution) / uResolution.y;
  vec3 v = normalize(f + .50 * (uv.x * right + uv.y * up));
  vec3 sun = normalize(light == 1 ? vec3(.32, .94, -.34) : light == 2 ? vec3(.82, .18, .42) : light==3?vec3(-.46,.16,-.87): SUN);

  float t = 0., lo = 0., gap = 0.;
  bool hit = false;
  int steps = 0;
  float grade = 0.0, ceiling = 265.0;
  float rise = v.y - grade * v.z;
  float above = eye.y - grade * eye.z - ceiling;
  if (above > 0.)
    t = rise < 0. ? above / -rise : FAR + 1.;
  for (int i = 0; i < 2200; i++) {
    steps = i;
    if (t > FAR)
      break;
    vec3 p = eye + t * v;
    if (p.y - grade * p.z > ceiling + .01 && rise >= 0.) {
      t = FAR + 1.;
      break;
    }
    gap = p.y - height(p.xz);
    if (gap <= 0.) {
      hit = true;
      break;
    }
    lo = t;
    t += max((uReference ? .45 : 1.) *
                 max(UNIT * .0015, t * (i < (uReference ? 920 : 460) ? .00081 : .004)),
             min(gap / (.18 + max(0., -v.y) + (uReference ? SLOPE * 1.85 : SLOPE) * length(v.xz)),
                 FAR * .012));
    if (!uReference && i == 1499)
      break;
  }

  vec3 sunCol = light == 1 ? vec3(1.52, 1.48, 1.38) : vec3(2.98, 1.92, 1.19);
  vec3 skyAmb = vec3(.19,.333,.64);
  vec3 bounceCol = vec3(.20,.15,.12);

  vec3 color = sky(v, sun);
  if (hit) {
    for (int i = 0; i < 7; i++) {
      float m = (t + lo) * .5;
      vec3 p = eye + m * v;
      if (p.y > height(p.xz))
        lo = m;
      else
        t = m;
    }
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float ground = height(q);
    float footprint = max(.0001, t / uResolution.y);
    float e = max(UNIT * .00048, footprint * .93);
    vec2 dx = vec2(e, 0.);
    float hx = height(q + dx) - height(q - dx), hz = height(q + dx.yx) - height(q - dx.yx);
    vec3 normal = normalize(vec3(-hx, 2. * e, -hz));
    vec3 albedo = material(vec3(q.x, ground, q.y), normal, footprint);

    float grain = fb(q / (UNIT * .027));
    float bumpScale = UNIT * .025;
    vec2 b = q / bumpScale + vec2(p.y / bumpScale * .65, 0.);
    float fade = 1. - band(.12, .8, footprint / bumpScale);
    normal = normalize(
        normal +
        fade * .72 * vec3(n(b + .1) - n(b - .1), 0., n(b + vec2(.1, -.1)) - n(b - vec2(.1, -.1))));
    albedo *= .88 + .20 * grain + .12 * (n(b * 6.) - .5) * (1. - band(.03, .18, footprint / bumpScale));

    float vis = 1.;
    float reach = max(.052,footprint*.79);
    for (int i = 0; i < 116; i++) {
      vec3 a = p + sun * reach;
      float g = a.y - height(a.xz);
      vis = min(vis, sat(.5 + g / (0.06 + reach * .075)));
      if (vis < .001)
        break;
      reach += clamp(g * .35, reach * .049 + UNIT * .003, reach * .16 + UNIT * .021);
    }
    float nd = max(dot(normal, sun), 0.);
    vec3 illum = skyAmb * (.33 + .67 * normal.y) +
                 bounceCol * (.55 - .45 * normal.y) * (.55 + .45 * vis) + sunCol * nd * vis;
    float radius=max(.84,footprint*3.);
    vec2 o=vec2(radius,0.);
    float bowl=(height(q+o)+height(q-o)+height(q+o.yx)+height(q-o.yx)-4.*ground)/radius;
    float ao=1.-.43*band(-.2,1.75,bowl*normal.y);
    o*=8.;
    float recess=(height(q+o)+height(q-o)+height(q+o.yx)+height(q-o.yx)-4.*ground)/(8.*radius);
    ao*=1.-.37*band(.0,1.4,recess*normal.y);
    color = albedo * illum*ao;

    float haze = 1. - exp(-t / HAZE*(.52+1.44*band(165.,755.,t)));
    vec3 fogCol = mix(vec3(.205,.309,.517), sky(vec3(v.x, .03, v.z), sun) * .89, .135);
    color = mix(dustAir(eye,v,t,color), fogCol, haze);

    if (uDebug == 1)
      color = normal * .5 + .5;
    if (uDebug == 2)
      color = vec3(float(steps) / (uReference ? 2200. : 1500.), 0., t / FAR);
  } else if (uDebug == 2)
    color = t < FAR ? vec3(1, 0, 1) : vec3(0);

  if (uDebug == 0)
    color = aces(color * 1.12);
  if(uLightMode==1)color=vec3(dot(color,vec3(.2126,.7152,.0722)));
  return pow(max(color,0.),vec3(1./2.2));
}
void main(){
 vec2 offset=vec2(.255,-.19);
 vec3 a=sampleTerrain(gl_FragCoord.xy-offset);
 vec3 b=sampleTerrain(gl_FragCoord.xy+offset);
 fragColor=vec4(.5*(a+b),1.);
}
