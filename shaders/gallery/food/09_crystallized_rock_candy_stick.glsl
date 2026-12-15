#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-food-lib-09-crystallized-rock-candy-stick
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Rock candy | original study 34ee446, food/lib/09_crystallized_rock_candy_stick
// Hoskins noise hash and Narkowicz filmic fit: see THIRD_PARTY_NOTICES.md.
// Seed generator uses PCG RXS-M-XS (O'Neill, Jarzynski & Olano).
float rnd(int i){
 uint a=uint(i)*747796405u+2891336453u;
 uint b=((a>>((a>>28u)+4u))^a)*277803737u;
 return float(((b>>22u)^b)&65535u)/65536.;
}
float hash(vec2 p){
 vec3 q=fract(p.xyx*.1031);q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);
}
float noise2d(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
vec3 light;
float g;
struct Grain{vec3 c;mat3 m;vec3 s;};
Grain seed(int i){
 // A pair of broad, opposite terminal grains shares the weight with the rim.
 if(i>=104){
  float signZ=i==104?-1.:1.;
  vec3 axis=vec3(0,-cos(.49),signZ*sin(.49));
  return Grain(vec3(2.08,0,0)+axis*(.028+.1925*g),
   mat3(vec3(1,0,0),axis,vec3(0,-sin(.49),-signZ*cos(.49))),g*vec3(.115,.1925,.1104));
 }
 int k=i*12;
 float x=.96+1.66*(float(i)+.8*(rnd(k)-.5))/104.;
 float a=2.399963*float(i)+1.65*rnd(k+1);
 float e=(.38+.62*min(1.,min((x-.94)*1.04,(2.72-x)*5.)))*g;
 float l=(.16+.21*rnd(k+2))*e,w=(.058+.073*rnd(k+3))*e;
 vec3 y=vec3(0,cos(a),sin(a)),Y=normalize(y+vec3(.85*(rnd(k+4)-.5),0,0));
 vec3 X=cross(Y,vec3(0,-y.z,y.y)),Z=cross(X,Y);
 float b=rnd(k+5)*3.;
 return Grain(vec3(x,0,0)+y*.028+Y*l*.5,mat3(X*cos(b)+Z*sin(b),Y,Z*cos(b)-X*sin(b)),vec3(w,l*.5,w*(.66+.6*rnd(k+6))));
}
// Intersect both sides of a pair of parallel lattice planes.
void slab(vec3 o,vec3 v,vec3 n,float h,inout vec4 a,inout vec4 b){
 float f=dot(n,v);n*=f<0.?-1.:1.;
 float t=dot(n,o),r=1./max(abs(f),1e-8);
 if((-h-t)*r>a.w)a=vec4(-n,(-h-t)*r);
 if((h-t)*r<b.w)b=vec4(n,(h-t)*r);
}
void cut(vec3 o,vec3 v,out vec4 a,out vec4 b){
 a=vec4(0,0,0,-100.);b=vec4(0,0,0,100.);
 slab(o,v,vec3(1,.18,0),1.,a,b);
 slab(o,v,vec3(0,1,0),1.,a,b);
 slab(o,v,vec3(0,0,1),1.,a,b);
 slab(o,v,vec3(.76,0,.83),1.22,a,b);
 slab(o,v,vec3(-.65,0,.8),1.19,a,b);
 slab(o,v,vec3(.63,.88,.26),1.18,a,b);
 slab(o,v,vec3(-.36,.85,-.6),1.22,a,b);
}
vec3 sky(vec3 d){
 float spot=max(0.,dot(d,light));
 return vec3(.019,.024,.035)+vec3(9.,8.2,7.6)*pow(spot,24.)
 +vec3(1.7,2.,2.6)*exp(-sq((d.x+.72)/.105)-sq((d.y-.39)/.5))
 +vec3(1.2,1.,.8)*exp(-sq((d.y-.14)/.085))+.055*max(d.y,0.)+vec3(4.,5.,6.)*exp(-sq((d.z-.4)/.12)-sq((d.y-.68)/.46));
}
// Distances to the nearest two cleavage planes. The runner-up controls
// the polished lip and the narrow scattering band around each face.
void border(vec3 p,vec3 n,float h,inout float first,inout float second){
 float t=h-abs(dot(p,n));
 second=min(second,max(first,t));first=min(first,t);
}
float lip(vec3 q){
 float x=5.,y=5.;
 border(q,vec3(1,.18,0),1.,x,y);
 border(q,vec3(0,1,0),1.,x,y);
 border(q,vec3(0,0,1),1.,x,y);
 border(q,vec3(.76,0,.83),1.22,x,y);
 border(q,vec3(-.65,0,.8),1.19,x,y);
 border(q,vec3(.63,.88,.26),1.18,x,y);
 border(q,vec3(-.36,.85,-.6),1.22,x,y);
 return max(0.,y);
}
vec3 sugar(Grain a,vec3 p,vec3 v,vec3 n){
 vec3 q=(p-a.c)*a.m/a.s;
 vec2 uv=q.xz+q.y*vec2(.58,.86)+a.c.xy*36.;
 float edge=lip(q);
 float mist=noise2d(uv*7.)*.56+noise2d(uv*21.)*.29+noise2d(uv*55.)*.15;
 float stair=noise2d(vec2(edge*95.,uv.x*5.));
 float frost=smoothstep(.5,.88,mist)*(.3+.7*noise2d(uv*94.));
 vec3 ns=normalize(n+.039*(stair-.5)*a.m[0]+.052*(mist-.5)*a.m[2]);
 vec3 r=reflect(v,ns);
 float line=exp(-edge*72.);
 float glint=line*(.045+2.7*pow(max(0.,dot(r,light)),4.)+.46*mist*mist);
 float cavities=smoothstep(.74,.985,noise2d(uv*48.))*smoothstep(.48,.67,mist);
 float f=.045+.955*pow(sat(1.+dot(n,v)),5.);
 vec3 ray=refract(v,n,1./1.54);
 float path=0.,trapped=0.;
 vec3 env=vec3(0);float flux=1.;
 for(int i=0;i<4;i++){
  vec4 lo,hi;
  vec3 dv=ray*a.m/a.s;
  cut(q,dv,lo,hi);
  path+=max(0.,hi.w);
  trapped+=flux*exp(-lip(q+hi.w*dv)*30.)*.44;
  q+=hi.w*dv;
  vec3 face=normalize(a.m*(hi.xyz/a.s));
  vec3 outRay=refract(ray,-face,1.54);
  ray=reflect(ray,face);
  float escape=smoothstep(.756,.824,dot(-ray,face));
  env+=flux*escape*sky(outRay);
  flux*=1.-escape;
  if(flux<.01)break;
 }
 env+=flux*sky(ray)*.58;
 float depth=length(p.yz);
 float occ=smoothstep(.06,.32*g,depth);
 vec3 beer=exp(-vec3(1.24,4.4,10.2)*(path+.14*(1.-occ)));
 vec3 body=beer*(env+trapped+.035)+vec3(.42,.125,.017)*(.052+.41*max(0.,dot(n,light)));
 body*=.69+.54*mist+.22*(stair-.5);
 body+=vec3(1.,.72,.43)*(.31*frost+.55*cavities);
 return (mix(body,sky(r)*2.6,f)+glint)*(.14+.86*occ);
}
vec3 render(vec2 uv){
 float phase=6.2831853*fract(uTime/3.);
 float slope=0.;
 // Lower supporting plane from the extreme vertex relative to the handle rim.
 slope=max(slope,-(.019294680-g*.391655249)/(2.08-g*.069));
 vec3 up=normalize(vec3(slope,1,0)),along=vec3(up.y,-up.x,0);
 float yaw=.59+.17*sin(phase),el=.59+.12*cos(phase);
 vec3 side=cos(yaw)*along+vec3(0,0,sin(yaw));
 vec3 front=cross(side,up);
 vec3 eye=front*cos(el)+up*sin(el),top=cross(eye,side);
 bool macro=uCamMode==1;
 vec3 o=(macro?vec3(1.87,.035,0):vec3(1.39,.035,0))+eye*5.+(side*uv.x+top*uv.y)*(macro?.81:2.18);
 vec3 v=-eye;
 float t=-(dot(o,up)+.044*up.y)/dot(v,up);
 vec3 floorP=o+v*t;
 vec2 st=vec2(dot(floorP,along),floorP.z);
 vec3 n=up;
 int id=-2;
 float b=dot(o.yz,v.yz),a=dot(v.yz,v.yz),disc=b*b-a*(dot(o.yz,o.yz)-sq(.044));
 if(disc>0.){
  float nearT=(-b-sqrt(disc))/a,farT=(-b+sqrt(disc))/a;
  float cap=-o.x/v.x;
  float h=max(cap,nearT);
  if(h<min(t,farT)&&o.x+h*v.x<2.62){
   t=h;id=-1;n=h==cap?vec3(-1,0,0):normalize(vec3(0,o.yz+v.yz*h));
  }
 }
 float shade=0.,ao=0.;
 for(int i=0;i<106;i++){
  Grain c=seed(i);
  vec3 delta=c.c-floorP;
  float ht=dot(delta,up),rad=(c.s.x+c.s.y)*.54;
  vec3 shadow=delta-light*ht/dot(light,up);
  shade+=exp(-dot(shadow,shadow)/sq(rad+.21*ht))*.19;
  ao+=exp(-dot(delta,delta)/sq(rad*1.55))*.54;
  vec3 rel=o-c.c;
  vec3 perp=rel-v*dot(v,rel);
  if(dot(perp,perp)>1.42*dot(c.s,c.s))continue;
  vec4 lo,hi;
  cut(rel*c.m/c.s,v*c.m/c.s,lo,hi);
  if(lo.w<min(t,hi.w)){
   t=lo.w;id=i;n=normalize(c.m*(lo.xyz/c.s));
  }
 }
 vec3 p=o+t*v;
 if(id>=0)return sugar(seed(id),p,v,n);
 if(id==-1){
  float grain=.46*noise2d(p.xy*vec2(7,450)+p.z*220.)+.28*noise2d(p.xz*vec2(23,370))+.26*noise2d(p.xy*vec2(115,770));
  return vec3(.73,.44,.21)*(.18+.8*max(0.,dot(n,light)))*(.64+.6*grain)*(.3+.7*smoothstep(-.06,.21,.95-p.x));
 }
 vec2 shift=vec2(dot(light,along),light.z)/dot(light,up);
 vec2 axis=vec2(1,0)-shift*slope;
 float x=clamp(dot(st+.044*shift,axis)/dot(axis,axis),0.,2.62);
 float h=.044+x*slope;
 vec2 d=st-vec2(x,0);
 float wood=length(d+h*shift);
 float shadow=1.-.82*exp(-sq(wood/(.048+.3*h)))*(.044/(.035+.2*h));
 shadow*=1.-.7*exp(-dot(d,d)/sq(.052+.4*h)-8.*(h-.044));
 float grain=noise2d(st*380.)*.13+noise2d(st*39.)*.07+noise2d(st*4.)*.15;
 vec3 base=vec3(.072,.107,.155)*(.73+grain)*exp(-.23*dot(st-vec2(1.8,-.45),st-vec2(1.8,-.45)));
 vec2 pool=(st-vec2(1.97,.025))/vec2(.45,.32);
 float dist=length(pool)+.24*noise2d(st*5.)+.032*noise2d(st*13.);
 vec2 grad=pool*vec2(.5,1.);
 vec3 normal=normalize(up+(.6*along*grad.x+vec3(0,0,.63*grad.y))*exp(-sq((dist-.975)/.049)));
 vec3 refl=sky(reflect(v,normal));
 // Thin syrup film. Resolve the inverted silhouette in its curved margin.
 vec3 wet=base*vec3(.65,.51,.38);
 vec3 mirror=reflect(v,normal);
 if(dist<1.01){
  float nearest=3.;
  for(int i=0;i<106;i++){
   Grain c=seed(i);
   vec3 rel=floorP-c.c;
   if(dot(rel,rel)>1.8)continue;
   vec4 lo,hi;
   cut(rel*c.m/c.s,mirror*c.m/c.s,lo,hi);
   if(lo.w>0. && lo.w<min(hi.w,nearest)){
    nearest=lo.w;
    vec3 face=normalize(c.m*(lo.xyz/c.s));
    refl=vec3(.76,.29,.064)*(.23+max(0.,dot(face,light)))+.48*sky(reflect(mirror,face));
   }
  }
 }
 float film=1.-smoothstep(.99,1.01,dist);
 vec3 gloss=film*(.036+.27*pow(sat(1.+dot(v,normal)),5.))*refl;
 gloss+=film*vec3(.21,.14,.079)*exp(-sq((dist-.955)/.021))*sat(.26+dot(normal,light));
 base=mix(base,wet,1.-smoothstep(.99,1.01,dist));
 return gloss+base*exp(-ao)*shadow*(.22+.78*exp(-shade))+vec3(.052,.025,.006)*shade*exp(-shade*.82)*(.89+.21*noise2d(st*18.));
}
void main(){
 g=.76+.24*smoothstep(0.,1.,uOpen);
 light=normalize(uLightMode==2?vec3(.91,.24,.23):uLightMode==3?vec3(.16,.52,-.91):vec3(-.19,.96,-.49));
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/max(1.,uResolution.y);
 vec2 px=1./max(uResolution.y,1.)*vec2(.24,.18);
 vec3 c=.5*(render(uv+px)+render(uv-px));
 c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),.001,.967),vec3(.454545));
 if(uLightMode==1)c=vec3(dot(c,vec3(.213,.715,.072)));
 fragColor=vec4(c,1);
}
