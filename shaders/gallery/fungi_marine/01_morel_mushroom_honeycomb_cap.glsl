#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Morchella esculenta | botanical study, longitudinal section via uOpen
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fungi-marine-lib-01-morel-mushroom-honeycomb-cap
// Hoskins hashes, Quilez distance blending / tetrahedral normals and
// Narkowicz ACES fit as in original study. See THIRD_PARTY_NOTICES.md.
float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float noise3D(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);

    float nxy0 = mix(nx00, nx10, f.y);
    float nxy1 = mix(nx01, nx11, f.y);

    return mix(nxy0, nxy1, f.z);
}

float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float sm(float a,float b,float w){return min(a,b)-.25*w*sq(max(0.,1.-abs(a-b)/w));}
float grain(vec3 p){return noise3D(p)-.5;}
float plane;
vec3 local(vec3 p){
 p.x-=.06*sin(p.y*3.)+.18*smoothstep(1.35,2.5,p.y);
 p.z-=.045*sin(p.y*4.);
 return p;
}
// Project growing folds onto the ovate mantle. Site distances stay ordered
// even where two secondary walls meet.
float ribs(vec3 v){
 vec3 x=v*vec3(3.88,3.5,3.88);
 x+=.18*sin(x.yzx*2.1+x.zxy)+.085*sin(x.zxy*4.7-x.yzx*2.5)+.049*sin(x.yzx*11.+x*3.)+.02*sin(x.zxy*21.+x.yzx*8.);
 vec3 a=floor(x),b=x-a;
 float f=5.,s=5.;
 for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++)for(int k=-1;k<=1;k++){
  vec3 g=vec3(i,j,k);
  vec3 r=g+.09+.82*hash33(a+g+17.)-b;
  float d=dot(r,r);
  s=min(s,max(f,d));f=min(f,d);
 }
 return .085*(sqrt(s)-sqrt(f));
}
// Components: signed field, cap share, depth below folded crest, lining.
vec4 specimen(vec3 p){
 vec3 q=local(p);
 float y=q.y,r=length(q.xz);
 float z=y-1.58;
 float w=.573-.142*z;
 vec3 e=vec3(q.x/w,z/.86,q.z/(.93*w));
 float l=length(e);
 float cap=(l-1.)*.51;
 float stem=1.,inner=1.,depth=0.;
 if(y<1.24){
  float a=atan(q.z,q.x+.000001);
  float flute=.018*sin(5.*a+2.*y)+.013*cos(8.*a-y)+.009*sin(13.*a+4.*y);
  float radius=.248+.078*exp(-sq((y-.055)*4.1))+.035*smoothstep(.51,.98,y);
  stem=r-radius-flute-.044*grain(q*vec3(13,4,13))-.011*grain(q*vec3(39,8,39));
  stem=-sm(-stem,y,.046);
  stem=max(stem,y-1.13);
  inner=max(r-radius+.084-.6*flute,max(.036-y,y-1.12));
 }
 if(cap<.135){
  vec3 v=e/max(.01,l);
  cap-=.076*grain(v*2.9)+.03*grain(v*8.4)+.012*grain(v*23.);
  inner=sm(inner,cap+.147,.076);
  float h=smoothstep(.72,.96,y);
  depth=-cap;
  if(cap>-.13 && cap<.067){
   // Uneven expansion of the fertile surface raises transverse saddles.
   float fold=grain(v*6.8);
   float furrow=abs(grain(v*vec3(8,16,8)));
   float floorDepth=.081+.036*fold-.015*(1.-smoothstep(.0,.14,furrow));
   float edge=ribs(v);
   float wall=edge-.010-.006*grain(v*14.)+.118*cap;
   float crest=-sm(-wall,-cap,.017);
   cap=mix(cap,sm(crest,cap+floorDepth,.041),h);
  }else if(cap<=-.13) cap+=.092*h;
 }
 float d=sm(stem,cap,.052);
 if(uOpen>0.)d=max(d,max(-inner,p.z-plane));
 return vec4(d,smoothstep(-.025,.025,stem-cap),depth,inner);
}
float field(vec3 p){return specimen(p).x;}
float skin(vec3 p){
 vec3 q=local(p);
 float scurf=smoothstep(.47,.83,noise3D(q*111.));
 return field(p)-.0011*scurf-.0015*grain(q*52.)-.00072*grain(q*221.);
}
vec3 normalAt(vec3 p){
 vec2 k=vec2(1,-1);
 float h=uCamMode==1?.00088:.00165;
 return normalize(k.xyy*skin(p+k.xyy*h)+k.yyx*skin(p+k.yyx*h)+k.yxy*skin(p+k.yxy*h)+k.xxx*skin(p+k.xxx*h));
}
float shadow(vec3 p,vec3 L,float softness){
 float t=.009,s=1.;
 for(int i=0;i<58;i++){
  float d=field(p+t*L);
  s=min(s,softness*d/t);
  if(s<.005||t>3.)break;
  t+=max(.006,.67*d);
 }
 return smoothstep(0.,1.,s);
}
vec3 shade(vec3 p,vec3 V,vec3 L){
 vec4 m=specimen(p);
 vec3 q=local(p),n=normalAt(p);
 float cloud=grain(q*7.)+.45*grain(q*21.);
 float dust=grain(q*94.)+.58*grain(q*215.);
 float brown=smoothstep(.002,.062,m.z+.013*cloud+.01*dust);
 float pit=smoothstep(.031,.094,m.z);
 vec3 buff=mix(vec3(.64,.369,.142),vec3(.28,.103,.032),brown);
 buff=mix(buff,vec3(.205,.085,.031),pit)*(.96+.42*cloud+.26*dust);
 float stain=exp(-q.y*6.)*(.83+1.3*cloud+1.2*dust);
 vec3 ivory=mix(vec3(.8,.705,.52),vec3(.28,.133,.038),sat(stain));
 ivory*=1.+.17*grain(q*vec3(45,10,45))+.22*dust;
 vec3 albedo=mix(ivory,buff,m.y);
 bool cut=uOpen>0. && p.z>plane-.00085;
 bool lining=uOpen>0. && m.w<.0015;
 if(cut||lining){
  albedo=(cut?vec3(.84,.717,.52):vec3(.58,.443,.293))*(1.+.18*dust+.18*cloud);
  if(cut)albedo*=mix(vec3(1.),vec3(.72,.5,.34),m.y*(1.-smoothstep(.0,.047,m.z)));
  pit=0.;
 }
 if(uLightMode==1)albedo=vec3(.53);
 float occ=0.;
 for(int i=1;i<=5;i++){
  float t=.011*float(i*i);
  occ+=sat(1.-field(p+n*t)/t);
 }
 float ao=exp(-.32*occ)*(1.-.24*pit*m.y)*smoothstep(-.012,.074,p.y);
 float sh=shadow(p+.004*n,L,7.);
 vec3 R=normalize(vec3(.85,.52,-.62));
 float rim=shadow(p+.006*n,R,7.)*sat(dot(n,R));
 float key=sat(.18+.82*dot(n,L))*sh;
 float gloss=pow(sat(dot(n,normalize(L+V))),23.)*sh;
 float thin=sat(field(p+.065*L)*17.);
 vec3 ambient=mix(vec3(.19,.124,.077),vec3(.29,.324,.37),n.y*.5+.5);
 vec3 light=ambient*ao+1.47*key*vec3(1.,.904,.754)+.85*rim*vec3(.88,.95,1.);
 light+=vec3(.41,.218,.09)*thin*(1.-key)*ao;
 light+=vec3(.109,.085,.064)*m.y*pit;
 return albedo*light+vec3(.085*gloss+.052*rim)*ao;
}
vec3 render(vec2 uv){
 float a=6.2831853*fract(uTime/3.);
 float az=.14+.51*sin(a),el=.116+.069*cos(a);
 bool macro=uCamMode==1;
 vec3 target=macro?vec3(.05,1.59,.15):vec3(.037,1.18,0.);
 vec3 eye=vec3(sin(az)*cos(el),sin(el),cos(az)*cos(el));
 vec3 right=vec3(cos(az),0,-sin(az));
 vec3 ro=target+eye*(macro?3.55:6.3);
 vec3 rd=normalize(uv.x*right+uv.y*cross(eye,right)-eye*(macro?2.84:2.19));
 vec3 L=normalize(vec3(-.67,.82,.62));
 if(uLightMode==2)L=normalize(vec3(-1.,.18,.23));
 if(uLightMode==3)L=normalize(vec3(-.33,.54,-.97));
 plane=mix(.87,0.,smoothstep(0.,1.,uOpen));
 float floorT=rd.y<0.?-ro.y/rd.y:100.;
 float center=dot(vec3(0,1.22,0)-ro,rd);
 float t=center-1.49,prev=t;
 for(int i=0;i<430;i++){
  if(t>min(floorT,center+1.5))break;
  vec3 p=ro+rd*t;
  float bound=max(length(p.xz)-.81,abs(p.y-1.24)-1.34);
  float d=bound>.04?bound:field(p);
  if(d<.00039){
   if(d<0.){
    for(int j=0;j<6;j++){
     float mid=.5*(prev+t);
     if(field(ro+rd*mid)<0.)t=mid;else prev=mid;
    }
   }
   return shade(ro+rd*t,-rd,L);
  }
  prev=t;
  t+=d*(bound>.04?.93:d>.11?.68:.36);
 }
 vec3 sky=vec3(.038,.057,.055)*(.42+.87*exp(-3.*dot(uv+vec2(.24,0),uv+vec2(.24,0))));
 if(floorT>15.)return sky;
 vec3 g=ro+rd*floorT;
 float dist=length(g.xz);
 float sh=shadow(g,L,3.4);
 float contact=smoothstep(.25,.9,dist);
 float grainy=grain(g*4.)+.4*grain(g*25.)+.28*grain(g*112.);
 vec3 slate=vec3(.098,.113,.105)*(1.+.28*grainy)*(.17+.83*sh)*(.16+.84*contact);
 return mix(slate,sky,smoothstep(.75,4.5,dist));
}
void main(){
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec2 aa=vec2(.26,.19)/uResolution.y;
 vec3 x=.5*(render(uv+aa)+render(uv-aa));
 x=max(x,vec3(.003));
 x=pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.454545));
 if(uLightMode==1)x=vec3(dot(x,vec3(.299,.587,.114)));
 fragColor=vec4(x,1);
}
