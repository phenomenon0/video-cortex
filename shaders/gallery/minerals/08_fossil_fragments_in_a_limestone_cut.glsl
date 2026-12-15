#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-minerals-lib-08-fossil-fragments-in-a-limestone-cut
// Fossil fragments in a limestone cut
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;

const float TAU = 6.28318530718;
mat2 rot(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }
// randCell uses the two multiply/xorshift rounds of Austin Appleby’s public-domain
// fmix32 from MurmurHash3: https://github.com/aappleby/smhasher/blob/master/src/MurmurHash3.cpp
float randCell(vec2 id) {
    uvec2 k=uvec2(ivec2(floor(id)));
    uint b=(k.x*1664525u+1013904223u) ^ (k.y*747796405u);
    b=(b^(b>>16u))*2246822519u;
    b=(b^(b>>13u))*3266489917u;
    return float(b>>8u)*(1./16777216.);
}
float field(vec2 p) {
    vec2 k=floor(p), s=fract(p);
    s=s*s*(3.-2.*s);
    return mix(mix(randCell(k),randCell(k+vec2(1,0)),s.x),
               mix(randCell(k+vec2(0,1)),randCell(k+1.),s.x),s.y);
}
float stone(vec2 p) {
    mat2 octave=mat2(1.82,1.07,-1.07,1.82);
    float v=.55*field(p);
    p=octave*p+8.3; v+=.26*field(p);
    p=octave*p+5.7; v+=.13*field(p);
    return v+.06*field(octave*p);
}
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
float px;
float sq(float x){return x*x;}
float fill(float d,float w){return 1.-smoothstep(-w,w,d);}
float outline(vec2 p){
 return max(max(abs(p.x)-1.055,abs(p.y)-.713),
 max(max(p.x+.74*p.y-1.232,-p.x-.59*p.y-1.267),max(.58*p.x-p.y-1.18,p.y-.4*p.x-1.042)));
}
float broken(vec3 p){
 vec2 q=p.xy+vec2(.67,-.82)*p.z;
 vec2 f=vec2(p.x+.82*p.y,p.z);
 return outline(p.xy)+.123*(stone(q*7.)-.5)+.046*(stone(f*vec2(17.,25.))-.5)+.019*(stone(f*56.)-.5)
 +.012*(field(q*174.)-.5)+.55*max(0.,abs(p.z-.137)-.094);
}
vec3 normal(vec3 p){
 vec2 e=vec2(.0023,0.);
 return normalize(vec3(broken(p+e.xyy)-broken(p-e.xyy),broken(p+e.yxy)-broken(p-e.yxy),broken(p+e.yyx)-broken(p-e.yyx))+vec3(0.,0.,1.e-7));
}
float spar(vec2 p){
 vec2 k=floor(p); float best=4.,c=0.;
 for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
  vec2 id=k+vec2(i,j),v=p-id-.08-.84*vec2(randCell(id),randCell(id+27.));
  float d=dot(v,v);
  if(d<best){best=d;c=randCell(id-7.);}
 }
 return c;
}
vec3 debris(vec2 p,float scale,vec3 mud,float density,float grit){
 vec2 q=p*scale;
 for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
  vec2 id=floor(q)+vec2(i,j);
  float seed=randCell(id+23.),kind=randCell(id+7.);
  float r=.065+.351*sq(randCell(id+98.));
  float slice=randCell(id-61.);
  vec2 v=(q-id-vec2(randCell(id+5.),randCell(id+71.)))/r;
  if(dot(v,v)>1.65) continue;
  v=rot(seed*TAU+2.*slice)*v;
  v.y+=.095*(field(v*4.+seed)-.5);
  float w=px*scale/r*.75;
  float wear=stone(v*6.+seed*23.)-.5;
  float d,t=0.;
  if(kind<.37){
   vec2 s=v*vec2(1.,1.03+.94*seed);
   float a=atan(s.y,s.x+1.e-8),h=length(s);
   float l=.094+.118*slice+(.009+.084*seed)*cos(5.*a)+.043*seed;
   d=max(h-1.-.057*cos(5.*a+.24),l-h);
   t=.18*cos(37.*a+wear*1.6)*smoothstep(.57,.96,h)*fill(w-.09,.05)
    -.33*exp(-abs(h-l)*13.)+.12*cos(h*24.+wear);
  }else if(kind<.61){
   v.x+=.13*v.y;
   d=max(abs(v.x)-.9+.17*sq(v.y),abs(v.y)-.46-.18*seed+.121*sq(v.x));
   d=max(d,.058+.035*sq(v.x)-abs(v.y+.092*v.x));
   t=.13*cos(v.x*49.+wear*3.)*smoothstep(.2,.47,abs(v.y))*fill(w-.08,.05);
  }else{
   float h=length(v-vec2(0.,1.12)) - 1.25;
   d=max(abs(h)-(.045+.19*seed)*(1.-.68*sq(v.x)),abs(v.x)-.95);
   t=.21*cos(76.*h+wear)*fill(w-.06,.04);
  }
  if(slice<.72)d=max(d,v.x+.41*v.y+.19-1.56*slice+.22*wear);
  if(slice<.4)d=max(d,-v.y-.59+.35*v.x);
  if(kind>.4 && kind<.61)d=max(d,.31*v.x-v.y-.42-.24*seed);
  d+=wear*.147+.066*grit;
  vec3 shell=mix(vec3(.28,.18,.096),vec3(.67,.57,.411),slice)*max(.18,.48+.62*seed+wear*.87+t+.35*grit-.43*exp(-abs(d)*15.));
  mud=mix(mud,shell,fill(d,w)*density);
 }
 return mud;
}
// Logarithmic whorls. Septa bow toward the aperture and terminate on both walls.
vec3 section(vec2 p,float grit){
 float bed=stone(p*vec2(2.1,5.7));
 float s=stone(p*21.);
 vec3 mud=mix(vec3(.031,.034,.036),vec3(.075,.058,.042),smoothstep(.12,.86,bed+.29*(s-.5)))*(.34+.53*bed+.68*s+.56*grit);
 mud=debris(p-6.,64.,mud,.23,grit);
 mud=debris(p+4.,31.,mud,.47,grit);
 mud=debris(p+3.,12.,mud,.64,grit);
 mud=debris(p+vec2(.36,.17),4.6,mud,.43+.57*smoothstep(.26,.64,bed),grit);
 vec2 q=rot(-.53)*(p-vec2(-.251,.085))*vec2(1.,1.09);
 q+=.014*(vec2(stone(p*25.),stone(p*19.+37.))-.5);
 float a=atan(q.y,q.x+1.e-8)/TAU;
 float r=max(.001,length(q));
 float turn=log(r/.394)/.674-a;
 float u=fract(turn),v=a+floor(turn)+1.;
 float h=1.-u;
 float stepNo=v*15.+.39*h*(1.-h)*4.+.050*sin(h*10.+v*7.)+.012*grit+.08*(s-.5)+.14*sin(v*12.);
 float wall=min(h,u)*r*.674;
 float sept=abs(fract(stepNo+.5)-.5)*r*.39;
 float d=min(wall-(.009+.018*s)*r-.0008,sept-.010*r-.00054);
 float crystal=spar(p*141.+s*.54);
 vec3 cement=mix(vec3(.052,.028,.016),vec3(.38,.267,.161),clamp(.48+.42*sin(floor(stepNo)*46.)+.56*(s-.5),.0,1.));
 cement*=.58+.65*crystal+.34*grit;
 cement+=vec3(.18,.115,.052)*exp(-abs(d-.004)*215.);
 cement=mix(cement,vec3(.043,.035,.029)*(.58+s),smoothstep(.49,.63,stone(p*7.)+.23*v));
 cement*=.51+.49*smoothstep(.0,.015,d);
 vec3 shell=mix(cement,vec3(.67,.534,.34)*(.19+.86*s+.34*grit+.46*crystal),fill(d,px*.67));
 float cut=max((v-.005)*r, q.x+.4*q.y-.228+.058*(s-.52));
 mud=mix(mud,shell,fill(cut,px));
 float fissure=abs(p.x+.38*p.y+.108+.055*(stone(p*12.)-.5)+.009*(field(p*148.)-.5));
 mud*=1.-.61*fill(fissure-.00093,px)*smoothstep(.28,.57,stone(p*5.));
 float seam=abs(p.y+.31*p.x+.429+.09*(stone(p*6.)-.5)+.02*(s-.5));
 return mix(mud,vec3(.42,.334,.23)*(.4+crystal),fill(seam-.0018,px)*smoothstep(.27,.63,bed));
}
// Narkowicz filmic curve
vec3 film(vec3 x){return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.454545));}
vec3 render(vec2 uv){

 vec3 eye=normalize(vec3(-.18,-.79,1.));
 vec3 right=normalize(cross(vec3(0,0,1),eye)),up=cross(eye,right);
 vec3 pos=right*uv.x+up*uv.y+vec3(0,0,.137);
 if(uCamMode==1)pos+=vec3(-.224,.066,.137);
 vec3 ray=eye/eye.z;
 vec3 p=pos+ray*(.274-pos.z);
 float phase=TAU*fract(uTime/3.);
 vec3 lamp=vec3(1.71*cos(phase),1.64+.43*sin(phase),2.15);
 if(uLightMode==2)lamp=vec3(-2.8,1.,.78);
 if(uLightMode==3)lamp=vec3(.55,3.5,1.31);
 float edge=broken(p);
 bool top=edge<=0.;
 if(!top){
  if(outline(p.xy)<.36){
   float t=0.;
   for(int i=0;i<82;i++){
    float dt=max(.0011,.36*edge);
    t+=dt;
    if(t>.274)break;
    edge=broken(p-ray*t);
    if(edge<0.){
     float lo=t-dt;
     for(int k=0;k<5;k++){float mid=.5*(lo+t);if(broken(p-ray*mid)<0.) t=mid;else lo=mid;}
     break;
    }
   }
   if(t<=.274 && edge<0.)p-=ray*t;else p-=ray*.274;
  }else p-=ray*.274;
 }
 vec3 L=normalize(lamp-p);
 if(p.z<.00001){
  float gap=outline(p.xy);
  float shadow=1.;
  for(int i=1;i<=9;i++){
   float z=.274*float(i)/9.;
   float d=outline(p.xy+z*L.xy/L.z);
   shadow=min(shadow,smoothstep(-.68*z-.018,.68*z+.018,d));
  }
  float light=(.17+.83*shadow)*(.35+.65*smoothstep(-.03,.15,gap));
  return vec3(.039,.045,.049)*light*(.51+.69*field(p.xy*2.)+.19*field(p.xy*210.))*exp(-.39*dot(uv,uv));
 }
 vec2 q=vec2(p.x-.87*p.y,p.z);
 float grit=field(p.xy*382.)-.5;
 float chip=top?fill(-edge-.014-.053*(stone(p.xy*15.)-.5),.006):1.;
 vec3 n=vec3(0,0,1);
 vec3 c=section(top?p.xy:q+2.,grit);
 if(chip>0.){
  vec3 face=normal(p);
  if(top)face=normalize(face+vec3(0.,0.,1.35));
  n=normalize(mix(n,face,chip));
  float patina=stone(q*27.);
  c=mix(c,vec3(.169,.145,.12)*(.10+1.37*patina+.73*(field(q*318.)-.5))+.39*c,chip);
 }
 float diffuse=max(dot(n,L),0.);
 float spec=exp(-sq((reflect(-eye,n).x-L.x)/.136)-sq((reflect(-eye,n).y-L.y)/.34));
 float shine=mix(.068,.012,chip)*spec*(.88+.29*grit);
 return (c*(.20+1.07*diffuse+.27*max(0.,dot(n,normalize(vec3(-1.,-2.,.14)))))+shine)*(.46+.54*smoothstep(0.,.16,p.z));
}
void main(){
 px=max(2.67/uResolution.x,2.0025/uResolution.y)*(uCamMode==1?.4:1.);
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)*px;
 vec2 d=vec2(.24,-.19)*px;
 vec3 c=film(.5*(render(uv+d)+render(uv-d)));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
