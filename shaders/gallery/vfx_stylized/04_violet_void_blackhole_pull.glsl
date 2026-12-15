#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Violet void blackhole pull | original study and Seedream look reference:
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx-stylized-lib-04-violet-void-blackhole-pull
// David Hoskins hash, Krzysztof Narkowicz ACES fit (THIRD_PARTY_NOTICES.md).
const float T=6.283185307;
float t,op,px;
const vec3 ink=vec3(.002,.001,.005), pink=vec3(1.,.023,.34), blue=vec3(.19,.023,1.);
vec2 dir(float a){return vec2(cos(a),sin(a));}
float sq(float x){return x*x;}
float hash(vec2 p){
 vec3 q=fract(p.xyx*.1031); q+=dot(q,q.yzx+33.33);
 return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float field(vec2 q){return .58*noise2(q)+.29*noise2(q*2.13+3.)+.13*noise2(q*4.4);}
float edge(float x,float w){return smoothstep(-w,w,x);}
vec3 floorColor(vec2 p){
 float r=length(p),a=atan(p.y,p.x+1e-7);
 vec2 q=mat2(.92,.392,-.392,.92)*p*.82+.5;
 vec2 d=.5-abs(fract(q)-.5);
 float g=min(d.x,d.y);
 float stone=field(p*6.)+.3*noise2(p*78.);
 vec3 c=vec3(.012,.015,.028)*(.48+.56*stone+.5*hash(floor(q)));
 vec2 light=uLightMode==2?vec2(-2.5,.5):uLightMode==3?vec2(.35,2.8):vec2(1.,1.);
 c+=(uLightMode==2?vec3(.16,.022,.06):uLightMode==3?vec3(.045,.082,.22):vec3(.011,.008,.03))*exp(-.52*dot(p-light,p-light))*stone;
 float beam=exp(-sq((r-1.25)/1.1))*(.7+.22*cos(4.*a-t+2.*r)+.18*stone);
 c+=vec3(.064,.004,.16)*beam;
 float rim=abs(r-3.22);
 c=mix(c,vec3(.24,.012,.043),.7*edge(.043-rim,px)*edge(abs(sin(12.*a))-.11,.04));
 g=min(g,abs(rim-.082));
 c*=.16+.84*edge(g-.011,px);
 c+=vec3(.02,.015,.033)*edge(g-.014,px)*edge(.022-g,px)*stone;
 return c*(.32+.68*smoothstep(.35,1.36,r))*exp(-.065*r*r);
}
// A trailing front breaks into filaments as its orbital rate increases.
vec3 disc(vec3 c,vec2 p){
 float r=max(.001,length(p)),a=atan(p.y,p.x+1e-7);
 float l=log(r),s=a+2.78*l-.25*t;
 vec2 uv=dir(a+3.65*l-t)*(2.6+r);
 float n=field(uv+field(uv*.85)*.82)-.5;
 float curl=sin(4.*s+.62*n)+.46*sin(7.*a+22.*l-2.*t+.6)+.23*sin(15.*a+51.*l-4.*t+4.*n);
 float heat=1.52-r+.32*curl+.36*n;
 float aa=px*(1.6+2.1/r);
 c+=blue*.115*exp(-sq((r-1.27)/.65));
 vec3 m=mix(ink,vec3(.062,.005,.19),edge(heat+.23,aa));
 m=mix(m,blue*.64,edge(heat-.02,aa));
 m=mix(m,vec3(.62,.027,.74),edge(heat-.32,aa));
 m=mix(m,vec3(1.43,.09,.53),edge(heat-.64,aa));
 m+=pink*.45*exp(-sq((heat-.22)/.12));
 c=mix(c,m,edge(heat+.29,aa));
 // Four broad tapered strokes with split trailing tips and a white cutting edge.
 float w=(r-.68)/1.53;
 float belly=max(0.,4.*w*(1.-w));
 float phase=4.*(a+1.95*l)-t+.22*sin(3.*a-t)+.14*n;
 float b=abs(mod(phase+T*.5,T)-T*.5);
 float blade=((.96+.18*sin(a+t))*belly-b)*r*.113;
 float gate=smoothstep(0.,.14,belly);
 c=mix(c,ink,gate*edge(blade+.023,px*1.7));
 vec3 silk=mix(vec3(.43,.09,1.),vec3(1.86,1.29,2.3),edge(sin(phase)+.22,.034));
 silk+=vec3(1.6,.78,1.3)*exp(-sq(blade/.019));
 c=mix(c,silk,gate*edge(blade,px*1.6));
 float fork=abs(b-1.32*belly-.22)*r*.113;
 c+=vec3(.9,.15,.81)*gate*edge(.009*belly-fork,px*1.4);
 // The compressed inner folds are visible only where the stroke recedes.
 float folds=sin(9.*a+37.*l-3.*t+3.*n);
 float stripe=edge(folds-.72,aa*3.)*smoothstep(.12,.7,heat)*edge(-blade-.03,px);
 c=mix(c,vec3(.31,.007,.45),stripe*.78);
 float arc=abs(sin(3.*a+9.4*l-t+1.65*n));
 c+=vec3(1.45,.33,.99)*edge(.061-arc,aa*1.22)*smoothstep(-.22,.25,heat);
 // Trailing sparks live in logarithmic spiral coordinates. Wrap the angle
 // over exactly 24 cells and fade the radial ends before recycling.
 vec2 grid=vec2((a+2.35*l)*24./T,5.*l+t/T*5.);
 vec2 id=floor(grid);id.x=mod(id.x,24.);id.y=mod(id.y,5.);
 float seed=hash(id+13.);
 vec2 delta=fract(grid)-.5;
 delta.x+=.48*seed-.24;
 float dust=length(delta*vec2(3.8,1.));
 float opacity=smoothstep(.48,.87,r)*(1.-smoothstep(1.9,2.52,r))*smoothstep(.34,.77,seed);
 c+=vec3(1.6,.58,1.42)*opacity*edge(.21*seed-dust,min(.15,px*12./r));
 return c;
}
// Clip against all eight planes of a spinning elongated octahedron.
void gem(inout vec3 col,inout float depth,vec3 o,vec3 ray,float i,float scale){
 float life=fract(t/T+i/12.);
 float r=(2.49-2.11*pow(life,1.42))*scale;
 float a=mod(i,3.)*T/3.+.37+2.35*log(2.49*scale/r);
 vec2 v=dir(a);
 float red=mod(i,2.);
 float size=mix(.306,.163,red)*(.8+.32*hash(vec2(i,4.)))*smoothstep(0.,.14,life)*(1.-smoothstep(.67,.935,life));
 vec3 center=vec3(v*r,(.315+.103*sin(2.*a+i*1.7))*(1.-smoothstep(.64,.955,life)));
 vec3 q=o-center;
 vec3 off=q-ray*dot(q,ray);
 if(size<.001 || length(off)>size+.05)return;
 vec3 x=normalize(vec3(-v+.42*vec2(-v.y,v.x),-.17));
 vec3 y=normalize(cross(vec3(0,0,1),x));
 y=y*cos(t+i)+cross(x,y)*sin(t+i);
 mat3 basis=mat3(x,y,cross(x,y));
 vec3 radii=size*vec3(1.,.4,.34);
 float outer=-100.,exitT=100.,lo=-100.,hi=100.;vec3 normal=vec3(0);
 for(int j=0;j<8;j++){
  vec3 n=basis*((2.*vec3(j&1,(j>>1)&1,j>>2)-1.)/radii);
  float den=dot(ray,n),h=(1.-dot(q,n))/(abs(den)<1e-6?1e-6:den);
  float shell=min(.009,size*.09)*length(n)/max(abs(den),1.e-6);
  if(den<0.)outer=max(outer,h-shell);else exitT=min(exitT,h+shell);
  if(den<0.){if(h>lo){lo=h;normal=normalize(n);}}else hi=min(hi,h);
 }
 if(outer>=depth || exitT<outer)return;
 float margin=(hi-lo)*.25;
 if(margin<0.){col=ink;depth=outer;return;}
 vec3 key=normalize(uLightMode==2?vec3(-1,.3,.1):uLightMode==3?vec3(.2,1,.5):vec3(-.5,-.4,1));
 float f=dot(normal,key),bounce=dot(normal,-normalize(center));
 vec3 base=mix(vec3(.125,.011,.66),vec3(.92,.002,.025),red);
 vec3 gemColor=base*(.038+.23*edge(f+.18,.035)+.84*edge(f-.53,.05));
 gemColor+=mix(pink,vec3(1.,.045,.01),red)*max(0.,bounce)*.44+vec3(.53,.29,.62)*smoothstep(.78,1.,f);
 gemColor+=mix(vec3(.48,.27,.88),vec3(.75,.12,.08),red)*exp(-margin*180.);
 col=mix(col,mix(ink,gemColor,edge(margin-.002,px)),edge(margin+.006,px));
 depth=lo;
}
vec3 render(vec2 pos){
 float scale=1.+.17*op;
 float el=uCamMode==1?.43:uCamMode==2?.91:.77;
 float az=uCamMode==1?.67:uCamMode==2?-.58:0.;
 vec3 right=vec3(dir(az),0),ray=vec3(dir(az+T*.25)*cos(el),-sin(el));
 vec3 o=right*pos.x+cross(right,ray)*pos.y-ray*7.;
 float d=-o.z/ray.z;
 vec2 p=(o+ray*d).xy;
 vec3 c=disc(floorColor(p-ray.xy*1.18/ray.z),p/scale);
 float radius=.518+.042*op+.012*sin(t);
 float h=length(pos)-radius;
 float a=atan(pos.y,pos.x+1e-7);
 float hot=.68+.32*cos(3.*a-t+6.*h);
 vec3 glow=pink*(.5+hot)*exp(-abs(h)*12.)+vec3(2.6,1.,2.2)*exp(-abs(h)*95.);
 c=mix(ink+blue*.04*exp(min(0.,h)*75.),c,edge(h,px))+glow*smoothstep(-.043,.0,h)*(uLightMode==1?.25:1.);
 float depth=h<0.?7.-sqrt(max(0.,sq(radius)-dot(pos,pos))):d;
 for(int i=0;i<12;i++)gem(c,depth,o,ray,float(i),scale);
 c=max(c,vec3(0.));
 c=sqrt(clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,.96));
 if(uLightMode==1)c=vec3(dot(c,vec3(.213,.715,.072)));
 return max(c,vec3(.021));
}
void main(){
 t=T*fract(uTime/3.);op=clamp(uOpen,0.,1.);
 vec2 res=max(uResolution,vec2(1));
 px=max(5.45/res.x,4.35/res.y)*(uCamMode==1?.62:uCamMode==2?.71:1.)*(1.+.11*op);
 vec2 p=(gl_FragCoord.xy-res*.5)*px;
 vec2 jitter=vec2(.24,-.19)*px;
 fragColor=vec4(.5*(render(p+jitter)+render(p-jitter)),1.);
}
