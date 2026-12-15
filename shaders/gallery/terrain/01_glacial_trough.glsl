#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-01-glacial-trough
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Glacial abrasion and plucking: a hanging notch interrupts the east wall of the main trough.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform int uView, uLight, uDebug;
uniform float uSlide;    // lateral camera translation in metres
uniform bool uReference; // finer primary traversal for intersection checks
uniform vec3 uEye, uTarget;
out vec4 fragColor;

float sat(float x) { return clamp(x, 0., 1.); }
float sq(float a) { return a * a; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

float hash(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}
float n(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x),
             mix(hash(i + vec2(0, 1)), hash(i + 1.), f.x), f.y);
}
const mat2 R = mat2(.8, .6, -.6, .8);
float fb(vec2 p) {
  return .54 * n(p) + .27 * n(R * p * 2.03 + 17.) + .13 * n(p * 4.19 - 8.) +
         .06 * n(R * p * 8.37);
}
float fb3(vec2 p) {
  return .58 * n(p) + .28 * n(R * p * 2.05 + 13.) + .14 * n(p * 4.13 - 7.);
}
float ridge(vec2 p) { return 1. - abs(2. * fb(p) - 1.); }

vec2 site;
vec3 cells(vec2 p) {
  vec2 b = floor(p);
  float a = 8., c = 9., k = 0.;
  for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
      vec2 id = b + vec2(i, j);
      float h = hash(id);
      vec2 v = id + .12 + .76 * vec2(h, hash(id + 37.)) - p;
      float d = dot(v, v);
      if (d < a) {
        c = a;
        a = d;
        k = h; site=p+v;
      } else
        c = min(c, d);
    }
  return vec3(sqrt(a), sqrt(c) - sqrt(a), k);
}

const float UNIT=125.,FAR=7200.,SLOPE=5.6;
const vec3 EYE=vec3(-79,116,-525),LOOK=vec3(44,167,1070);
const vec3 CLOSE=vec3(-114,46,-252),CLOOK=vec3(-34,2,56);
const vec3 REVERSE=vec3(227,220,1260),RLOOK=vec3(-61,19,-250);

float axis(vec2 p){return 104.*sin(p.y*.002)+48.*sin(.004*p.y+.5);}
float streamX(float z){
 return axis(vec2(0,z))+38.*sin(.012*z+.5)+15.*sin(.024*z+.8);
}
vec2 branches(vec2 p){
 float z=p.y;
 float x=p.x-streamX(z)-9.*(fb(p*.047)-.5);
 float fork=42.*band(-.36,.97,sin(z*.018+.8))+22.*exp(-sq((z+190.)/49.));
 float w=14.+4.*sin(.028*z)+8.*(n(p*.012)-.28);
 return vec2((x+.36*fork)/w,(x-.78*fork)/(.54*w));
}
float channel(vec2 p,float x){
 vec2 b=abs(branches(p));
 return min(b.x,b.y);
}
float clast(vec2 q){
 vec3 c=cells(q/4.6+.12*vec2(n(q*1.3),n(q*.9+57.)));
 return band(.49,.99,c.z)*max(0.,min(.74,1.23-sq(c.x*(3.8+1.8*n(q*.27))))+.42*(n(q*2.)-.5));
}
float trees(vec2 p,float x,float d){
 return band(1.65,3.8,d)*(1.-band(145.,237.,x))*band(.39,.63,fb(p*.012+2.)+.1*(n(p*.097)-.5)+.10*band(60.,160.,x));
}
// Angular folds in the bedrock, cut through by the trunk and tributary glaciers.
float iceDepth;
float highland(vec2 p,float x){
 iceDepth=0.;
 float end=band(1320.,2330.,p.y);
 vec2 q=p+145.*vec2(n(p*.003)-.5,n(p*.004+7.)-.5);
 float west=1.-step(0.,p.x);
 float spur=west*(93.*sin(.006*q.y+1.4)+66.*sin(.013*q.y-1.2))+
 (1.-west)*(113.*sin(.005*q.y-.8)+55.*cos(.009*q.y));
 float toe=x-162.+spur*.68+85.*(n(q*.005)-.5);
 float cut=band(-30.,640.,toe);
 float peak=max(0.,1480.-length((q-vec2(15,2850))*vec2(1.18,.85)));
 float rock=0.,amp=310.;
 vec2 r=R*q*.0022;
 for(int i=0;i<7;i++){
   float a=abs(n(r)-.51);
   rock+=amp*(.25-a);
   r=R*r*2.12+13.7;
   amp*=.527;
 }
 float rib=abs(fb(vec2(q.y*.006+q.x*.001,q.x*.002)+2.)-.48);
 // Flank divides with separate blunt noses. Strip away the rock beyond each crest.
 float range=1.-band(420.,840.,toe);
 float wall=band(-38.,430.,toe)*(295.+405.*n(q*.0018)+rock*1.7)*range;
 wall+=band(0.,205.,toe)*range*(445.*(rib-.11)+115.*(fb(q*.009)-.46));
 float rav=abs(fb(vec2(q.x*.0017,q.y*.009+q.x*.001))-.51);
 wall-=band(45.,198.,toe)*range*111.*exp(-rav*12.);
 float runout=fb(R*p*vec2(.006,.018)+fb(p*.008));
 float fan=max(0.,toe+36.+93.*(runout-.5))*(.42+.15*n(p*.009))*range;
 wall=max(wall,fan);
 wall+=band(22.,164.,wall)*(16.*(fb(p*.037)-.5)+37.*(abs(fb(p*vec2(.014,.026))-.46)-.115));
 float side=126.+.21*max(p.x,0.)+.0021*sq(q.y-405.-.29*q.x)+.45*rock;
 wall=mix(wall,min(wall,side),band(160.,310.,p.x));
 float outer=band(660.,1160.,x+134.*(fb(q*.005)-.5))*(510.+1.8*rock+620.*n(q*.0013));
 wall=max(wall,outer);
 float massif=max(350.+cut*320.,peak)+1.42*rock+195.*(abs(fb(q*vec2(.008,.0018))-.49)-.12);
 float bowl=length((q-vec2(110,1980))*vec2(1.,.74));
 float basin=170.+.57*(p.y-1510.)+.00039*bowl*bowl+.88*rock;
 massif=mix(min(massif,basin),massif,band(240.,560.,bowl));
 float farRidge=band(2940.,4010.,p.y)*(1110.+rock*1.42+465.*n(p*.0015));
 float bed=mix(wall,massif,end);
 // Firn survives in converging gullies above the cirque lip.
 // Leave the lower, recently deglaciated bed exposed.
 float hollow=band(12.,96.,massif-basin);
 float chute=band(.12,.38,abs(fb(q*vec2(.009,.0026))-.47));
 iceDepth=band(480.,755.,bed)*(1.-band(870.,1190.,bed))*hollow*(1.-chute)*22.;
 return max(farRidge,bed+iceDepth);
}
float surface(vec2 p){
 float lat=p.x-axis(p),x=abs(lat);
 float h=highland(p,x);
 // Broken talus thickens below the plucked wall, outside the active wash.
 float debris=band(9.,33.,h)*(1.-band(95.,195.,h));
 if(debris>.001){
   h+=debris*(13.5*(fb(p*.079)-.5)+2.1*(fb(p*.32)-.5)+2.7*max(0.,n(p*.69)-.62));
 }
 float floorH=4.+5.*(fb(p*.026)-.5)+.85*(fb(p*.47)-.5);
 float scrub=band(.47,.69,fb(p*.081));
 floorH+=scrub*(.36+1.28*n(p*.85));
 if(x<316. && p.y<1450.){
   float d=channel(p,lat);
   // Let the outwash cut across the inner edge of the moraine.
   h*=mix(band(1.,2.6,d),1.,band(1330.,1445.,p.y));
   float bank=mix(.94*(d-1.)+.22*(n(p*.64)-.5),floorH,band(1.06,2.1+2.*n(p*.042),d));
   if(d<2.5)bank+=clast(p)*(1.-band(1.7,2.5,d))*band(.26,.85,d)*(1.07+1.35*n(p*.071));
   floorH=mix(max(0.,bank),floorH,band(1330.,1445.,p.y));
 }
 return .012*p.y+floorH+h;
}
float height(vec2 p){return surface(p);}

// Query a horizontal slice through whorls of foliage. Keep the trunk below the live crown.
vec4 foliage;
float field(vec3 p){
 float terrain=height(p.xz),g=p.y-terrain;
 foliage=vec4(0.);
 if(g>25.||g<=0.||p.y>125.||p.z>1445.)return g;
 vec2 q=p.xz;
 if(abs(q.x-axis(q))>245.)return g;
 // Two reversible shears carry the entire root lattice and its habitat test.
 vec2 grove=R*q;
 grove.x+=6.*sin(.064*grove.y)+3.*sin(.139*grove.y);
 grove.y+=7.*sin(.057*grove.x)+2.*sin(.18*grove.x);
 vec3 c=cells(grove/5.32);
 vec2 root=site*5.32;
 root.y-=7.*sin(.057*root.x)+2.*sin(.18*root.x);
 root.x-=6.*sin(.064*root.y)+3.*sin(.139*root.y);
 root=transpose(R)*root;
 c.x=length(q-root)/5.7;
 float x=abs(root.x-axis(root)),d=channel(root,root.x-axis(root));
 float stand=trees(root,x,d)*(1.-band(1320.,1445.,root.y));
 stand*=band(.16,.43,n(root*.061+14.)+.2*c.z);
 if(stand<.075 || c.x>.53)return min(g,5.);
 float base=height(root);
 float grade=base-.012*root.y;
 stand*=1.-band(23.,85.,grade);
 if(grade>9. && stand>.045){
   float slope=abs(height(root+vec2(2.5,.5))-base);
   stand*=1.-band(.96,2.2,slope);
 }
 if(stand<.075)return min(g,5.);
 float H=(.36+.64*stand)*(6.+12.*c.z);
 float elevation=p.y-base;
 float level=elevation/max(H,.01);
 if(level>1.)return min(g,max(.5,elevation-H));
 float branch=n(vec2(q.x*2.+q.y*.91,p.y*2.4)+c.z*157.);
 float tuft=fb(vec2(q.y*2.-q.x*1.79,p.y*2.51)+c.z*37.);
 float radius=(.13+.047*c.z)*H*pow(sat(1.-level),.69)*band(.08,.31,level)*(.36+.72*branch+.57*tuft);
 radius=max(radius,.11*(1.-.65*level));
 float gap=c.x*5.7-radius;
 if(gap<0. && g>.01)foliage=vec4(max(.005,level),branch,tuft,c.z);
 return min(g,gap*3.3);
}
uniform float uTime, uOpen;
vec3 sky(vec3 v, vec3 sun) {
  float y = max(.001, v.y);
  float s = max(dot(v, sun), 0.);
  // Crisp high-altitude alpine sky: deep cobalt zenith to pale glacial-blue horizon
  vec3 zenith = vec3(.012, .082, .245);
  vec3 horizon = vec3(.52, .72, .87);
  vec3 c = mix(horizon, zenith, pow(sat(y), .35));
  c += vec3(.38, .28, .15) * pow(s, 7.) * (1. - .5 * sat(y));
  // High alpine lenticular / cumulus cloud bank catching warm morning light
  vec2 q = v.xz / (y + .06);
  q = R * q * vec2(1.95, 3.35) + vec2(4., 9.);
  float wind=fract(uTime/3.);
  vec2 trail=vec2(.074,-.021);
  vec2 a=q-wind*trail,b=q-fract(wind+.5)*trail;
  float cloud=mix(.53*fb(b*.78)+.31*fb(b*2.6+3.)+.16*fb(b*9.5+3.7),
                  .53*fb(a*.78)+.31*fb(a*2.6+3.)+.16*fb(a*9.5),.5-.5*cos(6.2831853*wind));
  float vapor = band(.45, .63, cloud) * band(.01, .16, y);
  vec3 cDark = mix(vec3(.48, .56, .68), vec3(.72, .72, .72), pow(s, 3.));
  vec3 cLit = vec3(1.18, 1.10, .98);
  c = mix(c, mix(cDark, cLit, band(.48, .70, cloud) * (.55 + .45 * pow(s, 2.))), vapor * .90);
  c += vec3(.55, .40, .20) * pow(s, 28.) + vec3(2.8, 2.4, 1.8) * band(.9997, .99996, s);
  return c;
}

vec3 aces(vec3 x) {
  const mat3 m1 = mat3(.59719, .07600, .02840, .35458, .90834, .13383, .04823, .01566, .83777);
  const mat3 m2 = mat3(1.60475, -.10208, -.00327, -.53108, 1.10813, -.07276, -.07367, -.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + .0245786) - .000090537;
  vec3 b = v * (.983729 * v + .4329510) + .238081;
  return clamp(m2 * (a / b), 0., 1.);
}

uniform int uCamMode,uLightMode;
void main() {
  vec3 eye = EYE, look = LOOK;
  if (uView == 1) {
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
  } else {
    eye.y = max(eye.y, height(eye.xz) + 8.);
  }
  if(uCamMode==1 && uView==0 && length(uEye-uTarget)<.001)look=vec3(-86,1,-150);
  vec3 f = normalize(look - eye),
       right = normalize(cross(abs(f.y) > .999 ? vec3(0, 0, 1) : vec3(0, 1, 0), f)),
       up = cross(f, right);
  eye += uSlide * right;
  vec2 uv = (2. * gl_FragCoord.xy - uResolution) / uResolution.y;
  vec3 v = normalize(f + (uCamMode==1?.206:.50) * (uv.x * right + uv.y * up));

  float angle=-.66;
  vec3 sun=normalize(vec3(sin(angle),.883,-.49));
  if(uLight==1 || uLightMode==1) sun=normalize(vec3(.32,.94,-.34));
  if(uLight==2 || uLightMode==2) sun=normalize(vec3(.86,.16,.35));
  if(uLightMode==3) sun=normalize(vec3(-.24,.38,1.));
  float t = 0., lo = 0., gap = 0.;
  bool hit = false;
  int steps = 0;
  float grade = .012, ceiling = 3200.;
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
    gap = field(p);
    if (gap <= 0.) {
      hit = true;
      break;
    }
    lo = t;
    t += max((uReference ? .45 : 1.) *
                 max(UNIT * .0015, t * (i < (uReference ? 920 : 460) ? .00079 : .003)),
             min(gap / (.18 + max(0., -v.y) + (uReference ? SLOPE * 1.85 : SLOPE) * length(v.xz)),
                 FAR * .012));
    if (!uReference && i == 899)
      break;
  }

  vec3 color = sky(v, sun);
  if (hit) {
    for (int i = 0; i < 10; i++) {
      float m = (t + lo) * .5;
      vec3 p = eye + m * v;
      if (field(p)>0.)
        lo = m;
      else
        t = m;
    }
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float depthCheck=field(p); vec4 tree=foliage;
    float ground = height(q); float thickness=iceDepth;
    float footprint = max(.0001, t * (uCamMode==1?.412:1.) / uResolution.y);
    float e = max(UNIT * .0012, footprint * .72);
    vec2 dx = vec2(e, 0.);
    float hx = height(q + dx) - height(q - dx), hz = height(q + dx.yx) - height(q - dx.yx);
    vec3 normal = normalize(vec3(-hx, 2. * e, -hz));
    float x=abs(q.x-axis(q)),d=channel(q,q.x-axis(q));
    float stand=(1.-band(23.,105.,highland(q,x)))*trees(q,x,d)*(1.-band(1320.,1445.,p.z));
    // Fault blocks and shallow dipping beds in two vertical projections.
    vec2 face=vec2(p.z+.39*p.x,p.y+.23*p.z-.16*p.x);
    vec2 crossFace=vec2(p.x-.27*p.z,p.y-.27*p.x);
    float projection=abs(normal.x)/(abs(normal.x)+abs(normal.z)+.001);
    face+=8.*vec2(fb(face*.035),fb(face*.024+41.));
    crossFace+=10.*vec2(fb(crossFace*.045),fb(crossFace*.029+8.));
    float strata=mix(fb(R*crossFace*vec2(.093,.22)),fb(R*face*vec2(.11,.19)),projection);
    float breaks=mix(fb(crossFace*vec2(.23,.039)),fb(face*vec2(.18,.029)),projection);
    vec2 st=vec2(p.x-.81*p.z,p.y+.41*p.x+.18*p.z);
    st+=vec2(23.*fb(q*.017),37.*fb(q*.012+7.));
    float joints=fb(st*vec2(.095,.071)+fb(q*.018)*2.);
    float grain=fb(st*.44);
    float ao=1.;
    for(int i=0;i<3;i++){
      vec2 a=vec2(3.*pow(5.,float(i)),0.);
      float valley=height(q+a)+height(q-a)+height(q+a.yx)+height(q-a.yx)-4.*ground;
      ao*=1.-.39*sat(valley/(4.*a.x));
    }
    vec3 rock=mix(vec3(.068,.065,.059),vec3(.198,.18,.159),band(.19,.81,.54*breaks+.46*n(q*.016)));
    // Fine joints in the steep face projections, attenuated beyond a pixel.
    float resolution=1.-band(.38,2.45,footprint);
    float chips=mix(fb(crossFace*.91),fb(face*1.07),projection);
    float flake=band(.02,.11,abs(chips+.34*strata-.65));
    rock*=(.32+.55*strata+.37*grain+.32*joints)*mix(1.,.28+chips+.42*flake,resolution);
    rock*=.77+.41*fb((face+crossFace)*.018);
    strata+=resolution*.57*(chips-.5);
    rock*=.65+.35*band(.005,.064,abs(breaks+.23*strata-.57));
    float meadow=(1.-band(75.,203.,p.y)) * band(.63,.9,normal.y);
    vec3 grass=mix(vec3(.051,.094,.022),vec3(.245,.205,.056),band(.26,.76,fb(q*.042)*.7+.30*fb(q*.38)));
    grass*=.30+.85*fb(q*.69)+.50*fb(q*2.8);
    grass=mix(grass,vec3(.048,.072,.017),band(.46,.71,fb(q*.081)));
    vec3 albedo=mix(rock,grass,meadow);
    albedo*=1.-.5*stand;
    // Accumulation follows broad grade and aspect, with wind stripping on convex ribs.
    vec2 u=vec2(24.,0.);
    vec3 broad=normalize(vec3(height(q-u)-height(q+u),48.,height(q-u.yx)-height(q+u.yx)));
    float shelter=.72*broad.y+.28*normal.y+.14*broad.x+.46*(.91-ao);
    float snow=band(.585,.70,shelter+.224*band(610.,1100.,p.y)+.15*(joints-.5))*band(470.,680.,p.y+120.*(fb(q*.013)-.5));
    albedo=mix(albedo,vec3(.52,.62,.74),snow);
    float offset=q.x-95.-82.*sin(q.y*.006);

    float ice=band(3.,13.,thickness)*band(.47,.77,shelter+.13*(grain-.5));
    float split=abs(fb(vec2(offset*.022,q.y*.061+.00015*offset*offset))-.51);
    float crack=(1.-band(.008,.057,split))*band(.37,.68,n(q*.014));
    albedo=mix(albedo,mix(vec3(.22,.34,.43),vec3(.63,.75,.88),band(550.,890.,p.y+80.*grain))*(1.-.60*crack),ice);
    float flatBed=1.-band(1.,6.,p.y-.012*p.z);
    albedo=mix(albedo,vec3(.187,.176,.158)*(.08+1.16*fb(q*.79)+.52*fb(q*3.4))*(.55+.56*band(.07,.57,ground-.012*q.y)),flatBed*(1.-band(1.06,1.5+1.1*fb(q*.095),d)));
    if(d<2.35 && p.y<32.){
      float stone=band(.08,.27,clast(q));
      albedo=mix(albedo,vec3(.107,.096,.084)*(.25+1.13*fb(q*2.)),stone);
    }
    float leaves=step(.001,tree.x);
    vec2 fissure=st+fb(st*.12)*3.;
    vec3 bump=vec3(n(fissure*.71),n(fissure*.53+4.),n(fissure*1.3))-.5;
    normal=normalize(normal+bump*(.29+.41*leaves)*(1.-.85*snow)+vec3(0.,strata-.5,breaks-.5)*.74*(1.-max(snow,meadow)));
    float vis=1.,reach=.65;
    for(int i=0;i<78;i++){
      vec3 a=p+sun*reach;
      float g=reach<24.?field(a):a.y-height(a.xz);
      vis=min(vis,sat(.5+(g+.18)/(.62+.072*reach)));
      if(vis<.001 || reach>3500.)break;
      reach+=.21+.103*reach;
    }
    vec3 direct=vec3(3.3,2.41,1.62)*vis;
    vec3 skyLight=vec3(.227,.355,.55)*(.52+.48*normal.y);
    float clouds=fb((q+sun.xz*(1700.-p.y)/sun.y)*.00082);
    direct*=.46+.54*band(.21,.66,clouds+.21*band(400.,950.,p.y));
    color=albedo*(skyLight*ao+direct*mix(max(0.,dot(normal,sun)),.42+.2*normal.y,.64*leaves));
    if(leaves>.5){
      vec3 needle=mix(vec3(.011,.037,.029),vec3(.071,.084,.024),sat(tree.w*.46+.85*fb(q*.067)-.22));
      float tips=band(.17,.84,.44*tree.y+.56*tree.z);
      color=needle*(.39+.79*tree.x)*(.35+1.08*tips)*(vec3(.27,.45,.61)+direct*(.22+.6*tips));
      if(tree.x<.14)color=vec3(.053,.029,.011)*(.27+.31*direct);
    }
    float water=(1.-leaves)*(1.-band(1320.,1445.,q.y))*(1.-band(.008,.095,ground-.012*q.y));
    if(water>0.){
      vec2 b=branches(q);
      float fork=42.*band(-.36,.97,sin(q.y*.018+.8))+22.*exp(-sq((q.y+190.)/49.));
      float bend=q.x-streamX(q.y)-fork*mix(-.36,.78,band(-.3,.3,abs(b.x)-abs(b.y)));
      float riffle=band(.48,.81,n(q*.054)+.18*d);
      float a=fract(uTime/3.),bTime=fract(a+.5);
      vec2 flow=vec2(bend,q.y);
      vec2 scale=vec2(.52,.89);
      float speed=7.2-2.2*sat(d);
      vec2 f0=(flow+vec2(0.,speed*a))*scale;
      vec2 f1=(flow+vec2(0.,speed*bTime))*scale+vec2(17.53,-28.4);
      float weight=.5-.5*cos(6.2831853*a);
      float wave=mix(fb(f1),fb(f0),weight);
      float chop=mix(mix(n(f1*1.8+25.),n(f0*1.8+25.),weight),wave,band(.22,1.,footprint));
      vec3 wn=normalize(vec3((wave-.5)*.38,1.,-.012+(chop-.5)*(.18+.47*riffle)));
      vec3 refl=reflect(v,wn);
      float fres=.048+.79*pow(1.-sat(dot(-v,wn)),4.);
      float shallow=band(.35,1.1,d+.42*(fb(q*.13)-.5)+.31*riffle);
      vec3 river=mix(vec3(.014,.094,.101),vec3(.156,.24,.175),shallow)*(.45+.19*direct)*(.63+.79*wave);
      float opening=band(.13,.37,refl.y-abs(refl.x)*.51);
      vec3 reflection=mix(vec3(.039,.069,.075),sky(refl,sun)*.83,opening);
      float wake=clast(q+vec2(0.,1.25));
      float foam=band(.565,.79,wave+.15*(chop-.5)+.31*wake)*max(wake,riffle);
      foam*=1.-.81*band(.28,1.18,footprint);
      color=mix(color,mix(mix(river,reflection,fres),vec3(.64,.71,.73),foam),water);
    }
    float haze=1.-exp(-t*(.000059+.00028*exp(-max(p.y,0.)/225.)+.000053*band(3100.,4700.,t)));
    color=mix(color,vec3(.34,.506,.73),haze);
    if (uDebug == 1)
      color = normal * .5 + .5;
    if (uDebug == 2)
      color = vec3(float(steps) / (uReference ? 2200. : 900.), 0., t / FAR);
  } else if (uDebug == 2)
    color = t < FAR ? vec3(1, 0, 1) : vec3(0);

  if (uDebug == 0)
    color = aces(color * 1.12);
  if(uLightMode==1)color=vec3(dot(color,vec3(.2126,.7152,.0722)));
  fragColor = vec4(pow(max(color, 0.), vec3(1. / 2.2)), 1.);
}
