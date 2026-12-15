#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-optics-lib-07-calcite-double-imaging
// Calcite double imaging
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;
uniform int uLightMode,uCamMode;
uniform float uOpen,uLoop;
// David Hoskins hash without sine and Narkowicz ACES fit, see THIRD_PARTY_NOTICES.md
float hash(vec2 p){
 vec3 a=fract(p.xyx*.1031);a+=dot(a,a.yzx+33.33);return fract((a.x+a.y)*a.z);
}
float noise2(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float sq(float x){return x*x;}
mat2 spin(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
const vec3 X=vec3(.96588,0,.259),Y=vec3(.1987,-.9452,.259),Z=vec3(0,0,1);
const vec3 B=vec3(.795,.513,.348);
const vec3 axis=vec3(.5459,-.4436,.7108);
mat2 rot;
float pixel;
vec3 sun;
vec3 local(vec3 p){return vec3(rot*p.xy,p.z-B.z);}
vec3 world(vec3 p){return vec3(p.xy*rot,p.z);}
vec3 coords(vec3 p){return vec3(dot(p,X),dot(p,Y),p.z);}
struct Hit{float lo,hi;vec3 a,b;};
void slab(inout Hit h,vec3 p,vec3 d,vec3 n,float r){
 float k=dot(n,d); k=abs(k)<1e-7?1e-7:k;
 float m=-dot(p,n)/k,w=r/abs(k);
 if(m-w>h.lo){h.lo=m-w;h.a=-sign(k)*n;}
 if(m+w<h.hi){h.hi=m+w;h.b=sign(k)*n;}
}
Hit hull(vec3 p,vec3 d,bool fine){
 Hit h=Hit(-100.,100.,Z,Z);
 slab(h,p,d,X,B.x);slab(h,p,d,Y,B.y);slab(h,p,d,Z,B.z);
 if(fine && h.hi>=h.lo){
 slab(h,p,d,X+Y,B.x+B.y-.009);slab(h,p,d,X-Y,B.x+B.y-.005);
 slab(h,p,d,X+Z,B.x+B.z-.006);slab(h,p,d,X-Z,B.x+B.z-.009);
 slab(h,p,d,Y+Z,B.y+B.z-.008);slab(h,p,d,Y-Z,B.y+B.z-.005);
 slab(h,p,d,X-Y+Z,B.x+B.y+B.z-.057);
 slab(h,p,d,X+Y-Z,B.x+B.y+B.z-.032);
 }
 return h;
}
float ink(float d){return 1.-smoothstep(-pixel*.65,pixel*.65,d);}
float tick(float x,float s){return abs(x-s*floor(x/s+.5));}
vec3 chart(vec2 q){
 float grain=noise2(q*440.)-.5;
 vec3 stock=vec3(.83,.746,.56)*(1.+.18*grain+.048*(noise2(q*vec2(90,600))-.5));
 vec3 black=vec3(.008,.016,.022),red=vec3(.58,.059,.019);
 float r=length(q),a=atan(q.y,q.x+1.e-7);
 float grid=min(tick(q.x,.1),tick(q.y,.1));
 stock*=1.-.104*ink(grid-.0008)*smoothstep(.28,.33,r);
 float target=min(r-.022,abs(r-.139)-.012);
 target=min(target,max(abs(r-.201)-.033,min(abs(q.x),abs(q.y))-.004));
 float line=max(max(abs(q.y)-.005,.278-r),abs(q.x)-1.205);
 float len=.036+.035*ink(tick(q.x,.25)-.012)+.037*ink(tick(q.x,.5)-.012);
 float scale=max(max(tick(q.x,.05)-.003,abs(q.y)-len),abs(q.x)-1.205);
 target=min(target,min(line,max(.287-r,scale)));
 float arc=tick(a,6.2831853/72.)*r;
 target=min(target,max(arc-.002,max(.223-r,r-.25)));
 target=min(target,abs(r-.256)-.002);
 stock=mix(stock,black,ink(target+.0013*grain));
 float ring=min(abs(r-.183)-.0045,abs(r-.859)-.002);
 vec2 side=vec2(abs(q.x)-1.365,q.y);
 ring=min(ring,min(abs(length(side)-.074)-.006,length(side)-.023));
 ring=min(ring,max(abs(q.x)-1.45,abs(abs(q.y)-1.082)-.002));
 return mix(stock,red,ink(ring));
}
vec3 paper(vec3 p){
 vec2 q=spin(.12)*(p.xy-vec2(.065,.051));
 float border=max(abs(q.x)-1.55,abs(q.y)-1.153);
 vec3 c=chart(q);
 if(border>0.)c=vec3(.027,.061,.071)*(.67+.37*noise2(p.xy*9.)+.18*noise2(p.xy*280.))*(1.-.6*exp(-border*49.));
 vec3 v=local(p),l=vec3(rot*sun.xy,sun.z);
 // Separating axes of the base swept along the projected light.
 vec2 start=coords(v).xy,delta=.696*coords(l).xy/l.z;
 vec2 center=start+.5*delta,wall=abs(center)-B.xy-.5*abs(delta);
 vec2 perp=vec2(-delta.y,delta.x)/max(length(delta),.00001);
 float bound=max(max(wall.x,wall.y),abs(dot(center,perp))-dot(B.xy,abs(perp)));
 float blur=.024+.146*clamp(dot(-start,delta)/max(dot(delta,delta),.001),0.,1.);
 float shade=1.-smoothstep(-blur,blur,bound);
 vec3 base=abs(coords(v))-B;
 float edge=max(base.x,base.y);
 float ao=exp(-abs(edge)*38.);
 vec3 t=coords(v+.696*l/l.z);float shadowEdge=max(abs(t.x)-B.x,abs(t.y)-B.y);
 float glow=exp(-sq((shadowEdge+.042)/.058));
 float light=.94-.46*shade-.38*ao+.25*glow;
 return c*max(.08,light)*(.56+.63*exp(-.63*dot(p.xy+.45,p.xy+.45)));
}
vec3 env(vec3 p,vec3 d){
 if(d.z<-.001)return mix(vec3(.036,.055,.085),paper(p-d*p.z/d.z),smoothstep(.001,.22,-d.z));
 vec2 q=d.xy+p.xy*.43;
 q+=uLightMode==2?vec2(.34,-.48):uLightMode==3?vec2(-.31,.09):vec2(0.);
 float key=1.-smoothstep(.0,.09,abs(q.x+.64+.37*q.y)-.052);
 float fill=exp(-sq((q.x-.72)/.122));
 return vec3(.036,.055,.085)+vec3(1.35,1.63,1.95)*key+vec3(2.2,1.97,1.6)*fill+vec3(2.)*exp(-sq((q.y+.78)/.038));
}
// Intersect partial cleavage sheets with the ray segment, in lattice coordinates.
// Adjacent fracture fronts share relief, terminating in stepped, narrowing fingers.
float feathers(vec3 a,vec3 b){
 vec3 A=coords(a),D=coords(b)-A;
 float f=0.;
 for(int i=0;i<10;i++){
  float j=float(i);
  float z=.302-.036*j-.068*hash(vec2(j,8));
  float t=(z-A.z)/(abs(D.z)<.00001?.00001:D.z);
  if(t<=0.||t>=1.)continue;
  vec2 q=A.xy+D.xy*t;
  if(i>=6)q=vec2(-q.x,-q.y+.17);
  float rim=.735-q.x+.26*q.y+(i>=6?.062:0.);
  if(rim>.32 || q.y>.25)continue;
  float v=q.y-.42*q.x+.018*noise2(q*9.);
  float relief=noise2(vec2(v*17.,2.7))+.38*noise2(vec2(v*63.,4.))+.19*noise2(q*147.);
  float front=rim+.081*relief+.052*hash(vec2(j,28))+.17*abs(v+.46)-.21;
  float veins=noise2(vec2(q.x*12.,v*206.+j));
  float mask=1.-smoothstep(-.05,.003,front);
  f+=(.18*exp(-abs(front)*374.)+mask*(.009+.105*pow(veins,4.)))*smoothstep(.0,.12,.25-q.y);
 }
 return f;
}
// Wave surface k.Mk = 1. Tangential wave vector is conserved at each interface.
vec3 flow(vec3 k,float e){return k*e+axis*dot(axis,k)*(.36378-e);}
vec3 path(vec3 p,vec3 d,vec3 n,float e){
 vec3 k=d-n*dot(d,n);
 float a=dot(n,flow(n,e)),b=dot(n,flow(k,e));
 k-=n*((b+sqrt(max(0.,b*b+a*(1.-dot(k,flow(k,e))))))/a);
 float dist=0.,frost=0.;
 vec3 col=vec3(0.);float throughput=1.;
 for(int i=0;i<6;i++){
  vec3 v=normalize(flow(k,e));
  Hit h=hull(p,v,true);
  float s=max(0.,h.hi);
  if(i<2)frost+=feathers(p,p+s*v);
  p+=s*v;dist+=s;
  vec3 m=normalize(h.b);
  vec3 kt=k-m*dot(m,k);
  float exitCos=1.-dot(kt,kt);
  if(exitCos>0.){
   vec3 outRay=world(kt+m*sqrt(exitCos));
   float F=.05+.95*pow(max(0.,1.-sqrt(exitCos)),5.);
   col+=throughput*(1.-F)*env(world(p)+Z*B.z,outRay)*exp(-vec3(.31,.152,.117)*dist);
   throughput*=F;
   if(throughput<.065)break;
  }
  k-=m*(2.*dot(m,flow(k,e))/dot(m,flow(m,e)));
 }
 return mix(col+throughput*vec3(.064,.107,.13),vec3(1.38,1.58,1.72),1.-exp(-frost));
}
vec3 render(vec2 off){
 vec3 eye=vec3(-.85,-2.7,5.89),at=vec3(0,0,.33);
 vec3 f=normalize(at-eye),r=normalize(cross(f,Z)),u=cross(r,f);
 vec2 uv=(gl_FragCoord.xy+off-.5*uResolution)*pixel;
 vec3 d=normalize(f*length(at-eye)+r*uv.x+u*uv.y);
 vec3 o=local(eye),v=vec3(rot*d.xy,d.z);
 Hit h=hull(o,v,true);
 if(h.lo>h.hi)return paper(eye-d*eye.z/d.z);
 vec3 p=o+v*h.lo,n=normalize(h.a);
 vec3 col=.5*(path(p,v,n,.36378)+path(p,v,n,.45286));
 float fres=.058+.942*pow(clamp(1.+dot(v,n),0.,1.),5.);
 vec3 refl=env(world(p)+Z*B.z,world(reflect(v,n)));
 vec3 gap=B-abs(coords(p));
 float edge=min(max(gap.x,gap.y),min(max(gap.x,gap.z),max(gap.y,gap.z)));
 vec2 uvFace=coords(p).xy+vec2(.41,1.34)*p.z;
 float pits=noise2(uvFace*187.);
 float region=noise2(uvFace*27.);
 float wear=exp(-max(0.,edge)*83.)*smoothstep(.35,.82,region+.35*pits);
 float spall=noise2(uvFace*vec2(84.,17.));
 float scratch=noise2(uvFace*vec2(9.,385.));
 refl*=.84+.21*scratch+.11*pits+.12*spall;
 col*=1.-.36*exp(-max(edge,0.)*61.);
 return mix(col,refl,fres)+vec3(.86,.94,1.)*(wear*(.03+.45*sq(pits))+.033*pow(scratch,7.)*region);
}
void main(){
 float t=6.28318530718*fract(uTime/3.);
 rot=spin(.17+.40*sin(t-.85));
 sun=normalize(uLightMode==2?vec3(-1.,.32,.45):uLightMode==3?vec3(.25,1.,.9):vec3(-.62,.55,1.));
 pixel=(uCamMode==1?.91:2.51)/max(1.,min(uResolution.y,.75*uResolution.x));
 vec3 x=.42*(render(vec2(-.24,.18))+render(vec2(.24,-.18)));
 vec3 c=pow(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.),vec3(.454545));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
