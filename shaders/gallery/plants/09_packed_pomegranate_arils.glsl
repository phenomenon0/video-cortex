#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-09-packed-pomegranate-arils
// A broken fruit under a circling studio window. Dimensions in fruit radii.
precision highp float;
precision highp int;
uniform float uTime;
uniform int uCamMode,uLightMode;
uniform vec2 uResolution;
out vec4 fragColor;

float pixel(){ return 2.0 / min(uResolution.x, uResolution.y); }
vec2 screen(){ return (gl_FragCoord.xy - 0.5*uResolution)*pixel(); }
float sat(float x){ return clamp(x,0.0,1.0); }
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
    vec2 i=floor(p), f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fbm(vec2 p){
    return .56*noise2(p)+.28*noise2(p*2.07+11.)+.16*noise2(p*4.13-5.);
}
mat2 turn(float a){ float c=cos(a),s=sin(a); return mat2(c,s,-s,c); }
vec3 L,V,H;
float px;
float sq(float x){return x*x;}
float mask(float d){return smoothstep(-px,px,d);}
float gauss(vec2 v){return exp(-dot(v,v));}
// Signed clearance with a blended inward gradient at three-way contacts.
vec3 joinWall(vec3 a,vec3 b,float k){
 float f=sat(.5+.5*(b.x-a.x)/k);
 return mix(b,a,f)-vec3(k*f*(1.-f),0,0);
}
vec2 site(vec2 id){
 return id+.5+.68*(vec2(hash(id+12.),hash(id-31.))-.5);
}
vec3 juice(vec2 v,vec3 wall,float a,float b,float shade,vec2 p){
 float h=sat(wall.x/.38);
 float gap=-.008+.026*sq(b)+.046*smoothstep(.53,.79,length(v));
 vec2 axis=vec2(cos(13.*b),sin(13.*b));
 vec2 t=vec2(dot(v,axis),dot(v,vec2(-axis.y,axis.x)));
 float streak=fbm(t*vec2(5,22)+a*12.);
 vec2 bend=vec2(noise2(p*53.),noise2(p*41.+7.))-.5;
 vec3 n=normalize(vec3(.78*v-wall.yz*sq(1.-h)*1.42+.22*bend+.047*(vec2(noise2(p*167.),noise2(p*174.))-.5)+.19*axis,.28+.69*sqrt(h)));
 float nl=sat(dot(n,L)), nv=sat(dot(n,V));
 float ao=.047+.953*smoothstep(-.058,.112,wall.x-gap);
 vec2 core=(t-vec2(.06,.04)+.07*bend)*vec2(3.55,8.5);
 float pip=gauss(core)*(.1+1.1*b*b)*(.36+1.22*streak);
 float caustic=gauss((v+.28*L.xy)*3.6);
 vec3 pigment=mix(vec3(.086,.0004,.008),vec3(.76,.009,.038),a*a);
 vec3 c=pigment*(.17+.78*nl+.24*caustic)*(.62+.75*streak);
 c+=vec3(.55,.135,.089)*pip+vec3(.34,.009,.011)*caustic*(.18+a);
 c+=vec3(.27,.009,.016)*pow(1.-nv,2.);
 if(uLightMode==3)c+=vec3(.78,.053,.021)*(.4+caustic);
 // Narrow focus of transmitted light on the far wall.
 c+=vec3(.47,.027,.015)*exp(-sq((wall.x-.122)*16.))*sat(-dot(normalize(v+.00001),L.xy))*(.2+.8*a);
 vec3 r=reflect(-V,n);
 float wet=pow(sat(dot(n,H)),46.)*.16+1.5*gauss((r.xy-L.xy)*vec2(7.,16.))*smoothstep(-.2,.2,r.z);
 wet+=.54*gauss((r.xy-L.xy+vec2(.03,.19))*vec2(8.,26.))*smoothstep(-.1,.15,r.z);
 wet+=.19*pow(sat(dot(r,normalize(vec3(.75,.42,.23)))),46.);
 return (c+vec3(1.,.91,.81)*wet)*shade*ao+vec3(.012,.0004,.001);
}
float rim(vec2 q){
 float a=atan(q.y,q.x+.00001);
 return 1.+.016*sin(5.*a+.5)+.012*cos(3.*a)+.01*(noise2(q*14.)-.5);
}
vec3 fruit(vec2 q,float edge){
 vec2 g=q*7.35+vec2(.27*sin(6.*q.y+q.x),.31*cos(5.*q.x-2.*q.y));
 vec2 base=floor(g),id=base;
 float d=8.;
 for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
  vec2 k=base+vec2(i,j),v=g-site(k);
  if(dot(v,v)<d){d=dot(v,v);id=k;}
 }
 vec2 s=site(id),v=g-s;
 vec3 wall=vec3(.732+.067*hash(id+3.)-length(v),-v/max(.001,length(v)));
 for(int i=-2;i<=2;i++)for(int j=-2;j<=2;j++){
  if(i==0&&j==0)continue;
  vec2 delta=site(id+vec2(i,j))-s;
  vec2 dir=normalize(delta);
  wall=joinWall(wall,vec3(dot(.5*delta-v,dir),-dir),.162);
 }
 float a=hash(id+3.),b=hash(id-9.);
 float sponge=fbm(q*110.),grain=noise2(q*295.);
 float torn=fbm(q*22.)-.5;
 vec2 u=q+vec2(.034,-.048)+.14*vec2(sin(4.*q.y),cos(5.*q.x))*.4;
 float radius=length(u);
 float ang=atan(u.y,u.x+.00001)+.15*sin(6.*radius)+.13*sin(4.*u.x+u.y);
 float seam=abs(sin(3.*ang+.34*sin(2.*ang+1.)+.29*sin(3.*ang-.5)))*.333*radius;
 seam+=.028*(noise2(u*10.)-.5);
 float tissue=min(min(seam-.014-.045*sq(1.-radius),radius-.105),edge-.094-.06*(noise2(q*7.)-.5));
 tissue+=.044*torn+.014*(sponge-.5);
 // Bulging shoulders displace the inner lip. A recessed wall slopes
 // from the torn cut down to the aril bed.
 float lip=tissue+.033*smoothstep(.0,.31,wall.x)*(.52+.6*a)-.006;
 float facing=sat(.5+dot(v,L.xy)*.88);

 // A lower layer shows through the interstices.
 vec2 low=g*.94+vec2(3.31,-2.19);
 vec2 f=fract(low)-.5;
 float depth=3.;
 for(int k=-1;k<=1;k++)for(int j=-1;j<=1;j++){
  vec2 dv=low-site(floor(low)+vec2(k,j));
  if(dot(dv,dv)<depth){depth=dot(dv,dv);f=dv;}
 }
 vec3 under=juice(f,vec3(.55-length(f),-normalize(f+.0001)),.47,.32,.32,q);
 float bed=smoothstep(-.048,.057,wall.x);
 wall.x=min(wall.x,.04+lip*6.);

 vec3 cells=juice(v,wall,a,b,.19+.81*smoothstep(.0,.043,lip),q);
 cells=mix(under*(.38+.62*smoothstep(.0,.06,lip)),cells,bed);
 float pore=smoothstep(.57,.79,sponge+.14*(grain-.5));
 float relief=(.33+.71*sponge+.35*grain+.43*torn)*(1.-.48*pore);
 relief*=1.-(.70-.28*facing)*smoothstep(-.033,.002,lip);
 relief+=.25*exp(-sq((lip+.023)*104.))*facing;
 vec3 ivory=mix(vec3(.94,.64,.36),vec3(.75,.27,.16),sat(.48+10.*tissue+2.6*torn));
 vec3 pith=ivory*relief*(.49+.56*sat(L.z+dot(q,L.xy)*.49))*(1.-.44*smoothstep(-.018,.004,lip));
 pith=mix(vec3(.28,.009,.006)*relief*(.52+.4*grain),pith,smoothstep(.012,.024,edge+.009*torn));
 return mix(pith,cells,mask(lip));
}
vec3 loose(vec3 col,vec2 p,vec2 center,float angle,float size,float a){
 vec2 x=(p-center)/size;
 mat2 m=turn(angle);
 vec2 t=m*x;
 t.x/=.74+.13*clamp(t.y,-1.,1.);
 float d=length(t)*(.94+.06*dot(t*t,t*t));
 col*=1.-.81*gauss((x+.47*L.xy+vec2(0,.19))*.85)-.19*gauss(x*.53);
 vec3 seed=juice(transpose(m)*t*.52,vec3(.55*(1.-d)+.058,-normalize(x+1.e-7)),a,.72,1.,p);
 return mix(col,seed,mask((1.-d)*size));
}
// Narkowicz filmic fit
vec3 film(vec3 x){return pow(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.),vec3(.454545));}
void main(){
 float phase=6.2831853*fract(uTime/3.);
 float zoom=uCamMode==1?.43:1.18;
 px=pixel()*zoom*.66;
 vec2 p=screen()*zoom+(uCamMode==1?vec2(-.23,.29):vec2(0));
 L=normalize(vec3(-.72+.76*cos(phase),.56+.68*sin(phase),.94));
 if(uLightMode==2)L=normalize(vec3(-1.,.16+.25*sin(phase),.23+.11*cos(phase)));
 if(uLightMode==3)L=normalize(vec3(.24+.54*cos(phase),1.,-.28+.14*sin(phase)));
 V=vec3(0,0,1);H=normalize(V+L);
 vec2 ground=p*vec2(1.,1.26);
 float rock=fbm(ground*6.)+.39*fbm(ground*63.)+.24*noise2(ground*281.);
 vec3 col=vec3(.034,.039,.044)*(.23+rock)*(1.-.16*dot(p,p));
 vec2 c=p-vec2(-.05,.15);
 vec2 sh=(c+vec2(0,.47)+.38*L.xy)*vec2(.93,1.38);
 col*=1.-.86*exp(-sq(dot(sh,sh)));
 col*=1.-.93*gauss((c+vec2(0,.57))*vec2(1.5,3.));
 vec2 q=c/vec2(1.,.813);
 float edge=rim(q)-length(q);
 float shell=rim(c)-length(c);
 float z=sqrt(max(0.,shell*(2.-shell)));
 vec3 n=normalize(vec3(c,z));
 float peel=fbm(n.xy*12.+z*3.);
 float pores=noise2(c*234.+z*50.);
 vec3 skin=mix(vec3(.24,.003,.011),vec3(.91,.15,.027),sq(peel));
 skin*=(.21+.95*sat(dot(n,L))+.22*sat(-n.x))*(.46+.76*peel+.26*pores)*(.33+.67*z);
 skin*=.70+.51*noise2(c*104.+z*16.)+.58*smoothstep(.78,.98,pores);
 skin+=vec3(.044,.034,.033)*pow(sat(dot(n,normalize(vec3(-.65,-.4,.72)))),10.)*(.3+pores);
 skin+=.13*pow(sat(dot(n,H)),23.)*(.3+pores);
 col=mix(col,skin,mask(min(shell,-c.y)));
 if(edge>-px)col=mix(col,fruit(q,edge),mask(edge));
 col=loose(col,p,vec2(.72,-.79),-.49,.092,.76);
 col=loose(col,p,vec2(.91,-.705),.64,.083,.53);
 col=loose(col,p,vec2(-1.01,-.52),1.09,.079,.87);
 col=film(max(col,vec3(.0016)));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}
