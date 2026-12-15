#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ceramics-lib-08-dichroic-kiln-fused-glass
// Dichroic kiln-fused glass: 3D stepped kiln-fused optical glass art block and
// prism grounded on a studio bench with soft fire-slumped corners; embedded
// multi-layer thin-film interference planes produce vivid complementary color
// shifts between reflected wavelengths (magenta-gold-cyan) and transmitted
// complementary caustics cast onto the studio bench below.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;

const float PI  = 3.14159265;
const float TAU = 6.28318530;
const float FAR = 18.0;
const float IOR_GLASS = 1.52;
const float IOR_FILM  = 2.28; // TiO2/SiO2 high-index dichroic stack

// -----------------------------------------------------------------------------
// Math & NaN-safe helpers
// -----------------------------------------------------------------------------
float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }

vec3 safeNorm(vec3 v) {
    float l2 = dot(v, v);
    return l2 > 1e-12 ? v * inversesqrt(l2) : vec3(0.0, 1.0, 0.0);
}

float safePow(float x, float e) {
    return pow(max(x, 1e-6), e);
}

float safeAtan(float y, float x) {
    return (abs(x) + abs(y) > 1e-6) ? atan(y, x) : 0.0;
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / max(k, 1e-5), 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float hash21(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float hash31(vec3 p) {
    vec3 q = fract(p * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

// -----------------------------------------------------------------------------
// 3D Stepped Kiln-Fused Dichroic Glass Art Block / Prism SDF
// Strictly Lipschitz-clean rounded-box & prism stack with fire-slumped fillets.
// -----------------------------------------------------------------------------
float map(vec3 p) {
    vec3 q = p;
    q.xz = rot2(0.24) * q.xz;

    // Tier 1: Broad fire-slumped optical crystal base plinth
    float dTier1 = sdRoundBox(q - vec3(0.0, 0.115, 0.0), vec3(0.55, 0.120, 0.37), 0.036);

    // Tier 2: Offset architectural stepped middle slab fused onto base
    vec3 p2 = q - vec3(0.06, 0.275, -0.02);
    p2.xz = rot2(-0.07) * p2.xz;
    float dTier2 = sdRoundBox(p2, vec3(0.37, 0.155, 0.27), 0.032);

    // Tier 3: Crown optical prism with angled fire-polished top bevel
    vec3 p3 = q - vec3(-0.04, 0.445, -0.01);
    p3.xz = rot2(0.05) * p3.xz;
    float dCrownBox = sdRoundBox(p3, vec3(0.226, 0.235, 0.185), 0.027);
    vec3 prismN = safeNorm(vec3(0.47, 0.89, 0.15));
    float dPrismCut = dot(p3 - vec3(0.0, 0.135, 0.0), prismN);
    float dTier3 = smax(dCrownBox, dPrismCut, 0.034);

    // Smooth kiln-fused transitions between stepped layers
    float d = smin(dTier1, dTier2, 0.034);
    d = smin(d, dTier3, 0.030);

    // Subtle fire-polished thermal meniscus pillowing on upper horizontal faces
    float pillow = 0.0022 * sin(q.x * 7.0 + 0.6) * cos(q.z * 7.8 - 0.3) * smoothstep(0.08, 0.22, q.y);
    d += pillow;

    // Clean flat ground base resting stably on studio bench y = 0.0
    d = smax(d, -p.y + 0.000, 0.004);
    return d;
}

// -----------------------------------------------------------------------------

// Hash adapted from David Hoskins, distance helpers after Inigo Quilez, ACES fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
float stopbandR(float opd, float lambda) {
    float s = sin(PI * opd / lambda);
    float s2 = s * s;
    return s2 * s2; // sharp stopband peak with deep zero between orders
}

void airyDichroic(float cosThetaGlass, float thicknessNm, out vec3 reflRGB, out vec3 transRGB) {
    float cG = clamp(abs(cosThetaGlass), 0.05, 1.0);
    float sinG2 = max(0.0, 1.0 - cG * cG);
    float ratio = IOR_GLASS / IOR_FILM;
    float cosFilm = sqrt(max(1e-4, 1.0 - ratio * ratio * sinG2));

    // Optical path difference in nanometers (tuned for 1st/2nd-order vivid chromaticity)
    float opd = 2.0 * IOR_FILM * thicknessNm * cosFilm;

    // 6-band visible spectrum evaluation (650, 600, 555, 515, 475, 435 nm)
    float r0 = stopbandR(opd, 650.0);
    float r1 = stopbandR(opd, 600.0);
    float r2 = stopbandR(opd, 555.0);
    float r3 = stopbandR(opd, 515.0);
    float r4 = stopbandR(opd, 475.0);
    float r5 = stopbandR(opd, 435.0);

    // Normalized RGB projection (column sums == 1.0 so R + T == 1.0 identically)
    float R = 0.56 * r0 + 0.44 * r1;
    float G = 0.20 * r1 + 0.50 * r2 + 0.30 * r3;
    float B = 0.12 * r3 + 0.46 * r4 + 0.42 * r5;

    reflRGB  = clamp(vec3(R, G, B), 0.0, 1.0);
    transRGB = clamp(vec3(1.0) - reflRGB, 0.0, 1.0);

    if (uLightMode == 1) {
        float lumR = dot(reflRGB, vec3(0.299, 0.587, 0.114));
        reflRGB  = vec3(lumR);
        transRGB = vec3(1.0 - lumR);
    }
}


vec3 acesFilm(vec3 x) {
    x = x / (1.0 + x * 0.08);
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}

// -----------------------------------------------------------------------------

float pixel;
vec2 local(vec3 p){return rot2(.24)*p.xz;}
float edge(vec2 p,vec2 size,float r){
 vec2 d=abs(p)-size+r;
 return length(max(d,0.))+min(max(d.x,d.y),0.)-r;
}
vec3 normalAt(vec3 p){
 vec2 k=vec2(1,-1);
 float e=.00035;
 return normalize(k.xyy*map(p+k.xyy*e)+k.yyx*map(p+k.yyx*e)+k.yxy*map(p+k.yxy*e)+k.xxx*map(p+k.xxx*e));
}
float card(vec3 d,vec3 axis,vec2 size,float blur){
 vec3 a=normalize(axis),x=normalize(cross(a,vec3(0,1,0)));
 vec2 q=vec2(dot(d,x),dot(d,cross(x,a)))/max(.001,dot(d,a));
 return (1.-smoothstep(-blur,blur,edge(q,size,.02)))*step(.01,dot(d,a));
}
vec3 key(){return normalize(uLightMode==3?vec3(.12,1,-1.7):uLightMode==2?vec3(-2.,.7,-.3):vec3(-.93,1.,-.34));}
vec3 sky(vec3 r,vec3 p,float blur){
 vec3 d=normalize(r+.38*(p-vec3(0,.3,0)));
 vec3 c=vec3(.009,.014,.023)+vec3(.11,.15,.19)*sq(max(d.y,0.));
 c+=vec3(6.,5.7,5.3)*card(d,key(),vec2(.34,.145),blur);
 c+=vec3(3.,4.,5.)*card(d,vec3(1,.32,-.24),vec2(.086,.86),blur);
 c+=vec3(2.8,3.,3.2)*card(d,vec3(-1,.13,.65),vec2(.13,.68),blur);
 c+=vec3(1.3,1.5,1.9)*card(d,vec3(.3,.24,-1),vec2(.74,.06),blur);
 c+=vec3(4.2,4.5,4.8)*card(d,vec3(-.29,.89,.28),vec2(.68,.056),blur);
 return c;
}
// Inclined sheets, in increasing height order. Each has a clear perimeter.
vec3 plane(int i){
 return i==0?vec3(.062,-.047,.116):i==1?vec3(-.17,.06,.332):vec3(-.47,-.125,.489);
}
float outline(vec2 q,int i){
 if(i==0)return edge(q,vec2(.501,.317),.054);
 if(i==1)return edge(rot2(-.07)*(q-vec2(.06,-.02)),vec2(.324,.224),.045);
 return edge(rot2(.05)*(q+vec2(.04,.01)),vec2(.187,.148),.031);
}
vec3 coating(vec2 q,int i,float cosG,bool diffuse){
 float flow=vnoise2(q*6.+float(i)*2.3);
 float stria=vnoise2(q*vec2(18,47)+flow*3.);
 float fine=vnoise2(q*169.);
 // Differential stretch during firing breaks the thin coating into islands.
 float strain=diffuse?0.:smoothstep(.42,.8,stria*.65+flow*.35);
 vec2 cell=q*vec2(104.,137.)+vec2(flow,stria)*3.5;
 float near=8.,second=8.,flake=0.;
 if(strain>.0)for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
  vec2 id=floor(cell)+vec2(x,y);
  vec2 delta=id+.17+.66*vec2(hash21(id+3.),hash21(id+7.))-cell;
  float dist=dot(delta,delta);
  if(dist<near){second=near;near=dist;flake=hash21(id+51.);}
  else second=min(second,dist);
 }
 float gap=(1.-smoothstep(.0,.055+pixel*24.,second-near))*smoothstep(.29,.75,stria);
 float thickness=(flake-.5)*(4.+12.*stria)*strain+(i==0?271.:i==1?322.:237.)+q.x*127.+q.y*89.+(flow-.5)*24.+(stria-.5)*6.+(fine-.5)*3.+210.*sat(uOpen);
 vec3 r,t;
 airyDichroic(cosG,thickness,r,t);
 return smoothstep(vec3(.024),vec3(.90),r)*(1.-gap*.45*strain);
}
// Trapped gas at the interface, integrated at the projected pixel footprint.
vec2 seed(vec2 q){
 vec2 g=q*20.,id=floor(g);
 float h=hash21(id+43.);
 vec2 v=fract(g)-.25-.5*vec2(hash21(id),hash21(id+12.));
 float radius=.022+.087*sq(hash21(id+7.));
 float w=min(.07,19.*pixel);
 float m=step(.72,h)*(1.-smoothstep(radius-w,radius+w,length(v)));
 vec2 a=v/radius;
 return vec2(m,m*(.01+1.8*exp(-12.*dot(a+vec2(.36,.37),a+vec2(.36,.37)))+.23*smoothstep(.66,.94,length(a))));
}
vec3 bench(vec2 x){
 vec2 q=rot2(.24)*x;
 float contact=edge(q,vec2(.525,.345),.025);
 vec3 l=key();
 vec2 slope=-local(l)/l.y;
 float shade=1.;
 vec3 caustic=vec3(0);
 for(int i=0;i<3;i++){
  vec3 a=plane(i);
  float y=(a.z+dot(a.xy,q))/max(.4,1.+dot(slope,a.xy));
  vec2 uv=q-slope*y;
  float d=outline(uv,i);
  float w=.023+.058*y;
  float m=1.-smoothstep(-w,w,d);
  shade*=1.-.62*(1.-smoothstep(-w,w,d-.038));
  vec3 tr=1.-coating(uv,i,.87,true);
  float focus=exp(-sq((d+.016)/w));
  caustic+=tr*(.05*m+.15*focus)*(.32+.95*vnoise2(uv*12.));
 }
 float grain=.67+.24*vnoise2(x*43.)+.22*vnoise2(x*225.)+.15*hash21(floor(x*690.));
 vec2 center=x+vec2(.55,.46);
 vec3 base=vec3(.049,.059,.073)*(.19+1.25*exp(-1.27*dot(center,center)));
 return grain*(base*(.19+.81*shade)+caustic)*(.12+.88*smoothstep(-.01,.105,contact))+.002;
}
float trace(vec3 p,vec3 d,float end,float side){
 float t=.0;
 for(int j=0;j<88;j++){
  float h=side*map(p+t*d);
  if(h<.00009)return t;
  t+=h*.92;
  if(t>end)break;
 }
 return -1.;
}
float fresnel(float c){return .043+.957*pow(sat(1.-c),5.);}
vec3 glass(vec3 p,vec3 d){
 vec3 n=normalAt(p);
 float f=fresnel(-dot(n,d));
 vec3 color=f*sky(reflect(d,n),p,.023);
 vec3 weight=vec3(1.-f);
 d=refract(d,n,1./IOR_GLASS);
 p-=n*.00062;
 for(int bounce=0;bounce<5;bounce++){
  float len=trace(p,d,1.7,-1.);
  if(len<0.)break;
  vec2 q=local(p),v=local(d);
  // Sort by ray distance, including near-horizontal internal reflections.
  vec3 times=vec3(2.);
  for(int j=0;j<3;j++){
   vec3 sheet=plane(j);
   float dy=d.y-dot(sheet.xy,v);
   if(abs(dy)>.00001){
    float hit=(sheet.z+dot(sheet.xy,q)-p.y)/dy;
    if(hit>0. && hit<len)times[j]=hit;
   }
  }
  for(int j=0;j<3;j++){
   int i=times.x<times.y?0:1;
   if(times.z<times[i])i=2;
   float t=times[i];
   if(t>=len)break;
   times[i]=2.;
   vec3 a=plane(i);
   vec2 uv=q+v*t;
   float mask=1.-smoothstep(-pixel,pixel,outline(uv,i));
   if(mask<=0.)continue;
   vec2 slope=rot2(-.24)*(a.xy+.038*(vec2(vnoise2(uv*16.),vnoise2(uv*16.+11.))-.5));
   vec3 fn=normalize(vec3(-slope.x,1,-slope.y));
   vec3 r=coating(uv,i,abs(dot(fn,d)),false)*mask;
   vec3 h=reflect(d,fn);
   vec3 light=sky(h,p+d*t,.12)*.22+vec3(.095+.32*sq(max(0.,h.y)));
   vec2 b=seed(uv+float(i)*.371)*mask;
   color+=weight*exp(-vec3(.66,.24,.29)*t)*(r*light*(1.-b.x)+b.y);
   weight*=(1.-r)*(1.-b.x);
  }
  weight*=exp(-vec3(.66,.24,.29)*len);
  p+=len*d;
  n=normalAt(p);
  vec3 ray=refract(d,-n,IOR_GLASS);
  if(dot(ray,ray)>.1){
   vec3 bg=ray.y<-.001?bench(p.xz-ray.xz*p.y/ray.y):sky(ray,p,.05);
   float fr=fresnel(dot(n,ray));
   color+=weight*bg*(1.-fr);
   weight*=fr;
   if(max(weight.x,max(weight.y,weight.z))<.055)break;
  }
  d=reflect(d,n);
  p-=n*.00062;
 }
 return color+weight*vec3(.019,.03,.045);
}
vec3 shot(vec2 off){
 float phase=TAU*fract(uTime/3.)-2.513274;
 float az=.855+.38*sin(phase),el=.485+.105*cos(phase);
 vec3 eye=vec3(sin(az)*cos(el),sin(el),cos(az)*cos(el));
 vec3 target=uCamMode==1?vec3(.198,.36,.092):vec3(.012,.238,.0);
 vec3 ro=target+3.45*eye;
 vec3 right=vec3(cos(az),0,-sin(az));
 vec2 uv=(gl_FragCoord.xy+off-.5*uResolution)*pixel;
 vec3 rd=normalize(right*uv.x+cross(eye,right)*uv.y-3.45*eye);
 float end=-ro.y/rd.y;
 float t=trace(ro,rd,end,1.);
 vec3 c=t<0.?bench(ro.xz+rd.xz*end):glass(ro+rd*t,rd);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 return pow(acesFilm(c*.88),vec3(1./2.2));
}
void main(){
 pixel=(uCamMode==1?.5:1.36)/max(1.,min(uResolution.y,.75*uResolution.x));
 fragColor=vec4(.5*(shot(vec2(-.24,.17))+shot(vec2(.24,-.17))),1.);
}
