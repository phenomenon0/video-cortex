#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// Constants & Safe Math Helpers
// ============================================================================

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / max(k, 1e-5), 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

// ============================================================================
// Procedural Noise & Cellular Micro-Bubbles
// ============================================================================

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm4(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise(p);
        p = m * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

float fbm2(vec2 p) {
    float v = 0.5 * vnoise(p);
    p = mat2(0.80, 0.60, -0.60, 0.80) * p * 2.04 + vec2(11.3, 23.7);
    v += 0.25 * vnoise(p);
    return v * 1.3333;
}

// Espresso crema and latte art | food/06
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-food-lib-06-espresso-crema-and-latte-art
// Hoskins hash, Quilez smooth blend and tetrahedral normals,
// Narkowicz filmic fit. See THIRD_PARTY_NOTICES.md.
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float S(float a,float b,float x){return smoothstep(a,b,x);}
// uOpen sets a minimum construction stage. At one it holds the finished pour.
float stage;
vec3 L;
float bowl(float y){
 float h=max(.855-y,0.);
 return 1.02-.65*h*h;
}
float ceramic(vec3 p){
 float r=length(p.xz);
 float wall=length(vec2(r-bowl(p.y)+.045,max(p.y-.855,0.)))-.045;
 float d=smax(wall*.72,.055-p.y,.04);
 d=min(d,length(vec2(max(r-.59,0.),p.y-.108))-.06);
 d=smin(d,length(vec2(r-.58,p.y-.058))-.058,.042);
 // Oval ear swept into the outside of the throwing profile
 vec3 q=p;q.xz=rot2(-.38)*p.xz;
 q.x-=1.02+.31*(p.y-.48);
 q.y-=.48;
 float ear=length(vec2((length(q.xy*vec2(.70,1.))- .271),q.z*.79))-.066;
 ear=max(ear,.71-q.x-1.02);
 return smin(d,max(ear,bowl(p.y)-.048-r),.048);
}
float fluid(vec3 p){
 float r=length(p.xz);
 return max(max(r-.932,.755-p.y),p.y-.804-.019*exp(25.*min(0.,r-.93)));
}
float scene(vec3 p){return min(ceramic(p),fluid(p)*.85);}
vec3 normalAt(vec3 p){
 vec2 k=vec2(.001,-.001);
 return normalize(k.xyy*scene(p+k.xyy)+k.yyx*scene(p+k.yyx)+k.yxy*scene(p+k.yxy)+k.xxx*scene(p+k.xxx));
}
float shadow(vec3 p){
 float t=.018,v=1.;
 for(int i=0;i<38;i++){
  vec3 q=p+t*L;
  if(q.y>1.5)break;
  float h=scene(q);
  v=min(v,3.8*h/t);
  if(v<.005)break;
  t+=max(.009,h);
 }
 return S(0.,1.,v);
}
float windowLight(vec3 r,vec3 l,float blur){
 vec3 x=normalize(cross(l,vec3(0,1,0)));
 vec2 q=abs(vec2(dot(x,r),dot(cross(l,x),r)));
 return S(.2,.6,dot(r,l))*(1.-S(-blur,blur,max(q.x-.31,q.y-.48)))*(.45+.55*S(.013,.013+blur,q.x));
}
vec3 table(vec3 p){
 vec2 a=rot2(.34)*p.xz;
 float grain=a.y+.105*fbm4(a*vec2(1.5,2.1))+.009*fbm2(a*vec2(4,20));
 float wood=fbm4(vec2(a.x*1.4,grain*19.));
 float pores=vnoise(vec2(a.x*21.,grain*166.));
 vec3 c=mix(vec3(.025,.013,.009),vec3(.095,.048,.024),wood*wood*1.35);
 c*=.65+.5*pores+.24*vnoise(vec2(a.x*3.,grain*122.));
 float ao=S(.52,1.33,length(p.xz));
 return (c+vec3(.011,.014,.017))*(.11+.19*ao+shadow(p)*(.78-.19*p.x))*mix(.25,1.,ao);
}
vec3 glaze(vec3 p,vec3 n,vec3 v){
 float r=length(p.xz);
 vec2 uv=p.xz+p.y*vec2(.43,.87);
 float cloud=fbm4(uv*7.);
 float speck=S(.83,.98,min(vnoise(uv*91.),vnoise(p.xy*76.+p.z*39.)+.18));
 float inside=max(1.-S(.96,.975,r),S(.875,.884,p.y))*S(.78,.826,p.y);
 vec3 c=mix(vec3(.012,.049,.049),vec3(.066,.194,.181),cloud);
 c=mix(c,vec3(.84,.777,.668),inside);
 c=mix(c,vec3(.29,.123,.041),bell((p.y-.887+.002*cloud)/.004)*S(.976,1.,r));
 c*=1.-.65*speck;
 float ao=1.;
 for(int i=1;i<=4;i++){
  float d=.055*float(i);
  ao-=.19*max(0.,1.-scene(p+n*d)/d);
 }
 float sh=shadow(p+.005*n);
 vec3 R=reflect(-v,n);
 float F=.04+.57*pow(max(0.,1.-dot(n,v)),5.);
 vec3 env=vec3(.08,.1,.12)*S(-.4,.45,R.y)+vec3(.12,.056,.023)*max(0.,-R.y);
 env+=windowLight(R,L,.055)*vec3(10.,9.,7.7)*sh;
 env+=windowLight(R,normalize(vec3(.97,.4,-.22)),.09)*vec3(2.6,3.,3.4);
 return (c*(vec3(.39,.43,.46)+.17*max(0.,dot(n,normalize(vec3(.97,.4,-.22))))+max(0.,dot(L,n))*sh*1.13+vec3(.17,.08,.035)*max(0.,-n.y))+env*F)*ao;
}
// Successive lobes push the preceding pour into a thinning crescent.
float pour(vec2 p){
 float pull=S(.67,.99,stage);
 float spread=S(.0,.81,stage);
 float size=.05+.95*sqrt(spread);
 p=(p-vec2(0,.06*(1.-size)))/size;
 p.x+=.019*sin(6.*p.y+.45)+.01*sin(13.*p.y)*S(-.1,.6,p.y);
 p.y=p.y*1.09-.046;
 p.y+=.028*sin(8.*p.x+3.*p.y)+.023*sin(11.*p.x-5.*p.y);
 p.y+=.054*bell((abs(p.x)-.52)/.12);
 p.y+=pull*(.14*exp(-abs(p.x)*19.)+.063*bell(p.x/.16));
 float m=0.;
  // The active milk pool occupies the gap above the last fold.
  float activePour=(1.-S(.55,.79,stage))*S(0.,.09,stage);
  float pool=length((p-vec2(.0,stage*.78-.12))*vec2(.89,1.));
  float radius=.34-.24*stage;
  m=max(m,activePour*(1.-S(radius-.04,radius+.02,pool)));

 for(int i=0;i<7;i++){
  float t=float(i)/6.;
  float f=S(t*.56,t*.56+.175,stage);
  float width=(.754-.492*t+.02*sin(t*11.));
  vec2 q=p-vec2(.015*sin(9.*t),-.095+.52*t);
  q.y-=.24*sq(q.x);
  q.y+=.031*sin(11.*q.x+1.7*float(i))*abs(q.x);
  q.y+=.08*bell(q.x/.24)*(1.-t);
  q.y-=.035*bell(q.x/.07)*(1.-t);
  q.y+=.10*(1.-f);
  float d=length(q*vec2(.86,1.));
  float outer=d-.86*width;
  float inner=length((q-vec2(-.018*sin(t*9.),.123-.064*t+.017*sin(16.*t)))*vec2(.86,1.))-.86*width+.012;

  float band=i==6?outer:smax(outer,-inner,.023);
  float wake=(.31+.145*sin(q.x*14.+t*6.))*bell((band-.018)/.006)
            +.17*bell((band-.035)/.007);
  m=max(m,wake*f);
  m=max(m,(1.-S(-.014,.011,band))*f);
 }
 float stem=abs(p.x)-.022*S(-.82,.05,p.y);
 return max(m,(1.-S(-.006,.006,stem))*S(-.835,-.78,p.y)*(1.-S(.13,.29,p.y))*pull);
}
vec3 bubbles(vec3 c,vec2 p,float freq,float density,float px){
 vec2 a=p*freq;
 vec2 id=floor(a);
 vec2 seed=hash22(id);
 float rad=.058+.24*sq(hash12(id+4.2));
 vec2 q=fract(a)-.5-(seed-.5)*(.84-2.*rad);
 float d=length(q);
 float aa=min(px*freq,.12);
 float b=S(1.-density,1.12-density,hash12(id-8.))*(1.-S(rad-aa,rad+aa,d))*min(1.,rad/aa);
 float shine=bell(length(q-rad*L.xz*.56)/(.28*rad+aa*.54));
 return mix(c,c*(.58-.46*S(.48*rad,.93*rad,d))+.065*bell((d-rad)/(.13*rad+aa)) +shine*.39,b);
}
vec3 coffee(vec3 pos,vec3 n,vec3 v,float px){
 vec2 uv=pos.xz/.93;
 float r=length(uv);
 vec2 p=rot2(.17)*vec2(uv.x,-uv.y);
 vec2 eddy=vec2(fbm4(3.*p+5.),fbm4(4.*p-8.))-.47;
 vec2 q=p+.095*eddy+.008*(fbm2(p*47.)-.5);
 float m=pour(q);
 float transport=stage*(1.-r*r);
 vec2 swirl=rot2(1.92*r+.87*eddy.x-.29*transport)*p*(1.-.22*transport);
 float veins=fbm4(swirl*4.+eddy*2.);
 float fine=fbm4(swirl*12.+veins*4.);
 float roast=S(.14,.84,veins*.6+fine*.4+.11*(1.-r));
 vec3 c=mix(vec3(.074,.015,.003),vec3(.59,.204,.043),roast*roast);
 c*=1.-.55*S(.83,1.,r);
 c=mix(c,vec3(.91,.826,.687)*(.71+.31*fine+.08*veins),m*m*(2.-m));
 float grain=(vnoise(uv*365.)-.5)*min(1.,.003/px);
 c+=vec3(.011,.006,.002)*bell((r-.94)/.018);
 c*=1.+grain*(.33-.115*m);
 c=bubbles(c,uv,13.,.039+.53*S(.85,1.,r),px);
 c=bubbles(c,uv,39.,.24+.65*S(.88,1.,r)-.17*m,px);
 float sh=shadow(pos+.004*n);
 // A broad satin lobe broken by surface microstructure and the raised meniscus.
 vec3 R=reflect(-v,n);
 float finish=bell(length(R-normalize(vec3(-.26,1.,-.73)))/.32);
 float wet=windowLight(R,L,.16);
 return c*(.25+.92*sh*max(.18,dot(n,L))+.16*(1.-r))+
 (.003+.024*finish*(1.-m*.65)*sh+.085*wet*sh+.018*bell(length(R-L)/.74))*(1.+grain*.44);
}
vec3 render(vec2 uv){
 float a=6.2831853*fract(uTime/3.);
 stage=max(clamp(uOpen,0.,1.),min(1.,(.5-.5*cos(a))/.89));
 float pitch=.91-.125*cos(a);
 float yaw=.15*sin(a);
 vec3 target=vec3(.178,.58,0);
 bool closeup=uCamMode==1;
 if(closeup)target=vec3(-.32,.805,.28);
 vec3 v=vec3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch));
 vec3 x=vec3(cos(yaw),0,-sin(yaw));
 vec3 ro=target+5.*v;
 float lens=closeup?.176:.488;
 vec3 rd=normalize(-v+lens*(uv.x*x+uv.y*cross(v,x)));
 L=normalize(uLightMode==2?vec3(-1,.26,.12):uLightMode==3?vec3(.21,.61,-1):vec3(-.84,1.,-.53));
 float t=(.91-ro.y)/rd.y;
 float floorT=-ro.y/rd.y;
 for(int i=0;i<110;i++){
  vec3 p=ro+rd*t;
  float d=scene(p);
  if(t>=floorT)break;
  if(d<.00015){
   vec3 n=normalAt(p);
   if(fluid(p)*.85<ceramic(p))return coffee(p,n,-rd,t*lens/uResolution.y);
   return glaze(p,n,-rd);
  }
  t+=d*.94;
 }
 return table(ro+rd*floorT);
}
void main(){
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec2 dx=vec2(.22,.27)/uResolution.y;
 vec3 c=.5*(render(uv+dx)+render(uv-dx))*(.95-.38*dot(uv,uv));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
 fragColor=vec4(pow(c,vec3(1./2.2)),1.);
}
