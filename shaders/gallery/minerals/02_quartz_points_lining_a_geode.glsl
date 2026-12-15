#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-minerals-lib-02-quartz-points-lining-a-geode
// Quartz points lining a geode
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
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
float pixel() { return 2./min(uResolution.x,uResolution.y); }
uniform int uLightMode,uCamMode;
uniform float uOpen;
// ACES fit by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
vec3 film(vec3 x){return sqrt(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.));}
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
vec3 L;
float rim(vec2 p){
 vec2 q=p/vec2(1.14,.755);
 float a=atan(q.y,q.x+1.e-7);
 return length(q)-.855-.084*cos(3.*a-.6)-.052*sin(4.*a+.1)-.027*cos(7.*a)-.016*sin(10.*a+.7);
}
struct Point{vec3 root,axis,U,V;float w,h,seed;};
Point growth(vec2 id,float scale,float e,vec2 p){
 float a=randCell(id+11.),b=randCell(id+52.),s=randCell(id-14.);
 vec2 inward=-p*vec2(.79,1.54);
 float wall=smoothstep(-.65,.0,e);
 vec3 A=normalize(vec3(inward*(.43+wall)+.64*(vec2(randCell(id-1.),randCell(id+6.))-.5),1.-.65*wall));
 vec3 T=normalize(cross(A,vec3(0,1,0))),B=cross(A,T);
 float phi=TAU*s;
 float w=scale*(.29+.42*a);
 float z=-.39*(1.-exp(4.9*min(0.,e))) - .56*w;
 return Point(vec3(p,z),A,T*cos(phi)+B*sin(phi),B*cos(phi)-T*sin(phi),w,w*(1.95+1.51*b),s);
}
// Plane distances in the crystal's own orthonormal frame.
void plane(vec3 o,vec3 d,vec3 n,float k,inout float lo,inout float hi,inout vec3 entry,inout vec3 leave){
 float a=dot(d,n),t=(k-dot(o,n))/(abs(a)<1.e-7?1.e-7:a);
 if(a<0.){if(t>lo){lo=t;entry=n;}}
 else if(t<hi){hi=t;leave=n;}
}
float trace(Point c,vec3 o,vec3 d,out float hi,out vec3 en,out vec3 ex){
 float lo=-100.;hi=100.;en=ex=c.axis;
 plane(o,d,-c.axis,0.,lo,hi,en,ex);
 vec3 side=c.U;
 for(int i=0;i<6;i++){
  float k=(i%2==0?.0:.145)*c.w;
  plane(o,d,side,c.w,lo,hi,en,ex);
  plane(o,d,side+.91*c.axis,.91*c.h+k,lo,hi,en,ex);
  side=.5*side+.8660254*cross(c.axis,side);
 }
 en=normalize(en);ex=normalize(ex);
 return lo;
}
void layer(vec2 p,float scale,inout float z,inout vec3 N,inout Point win){
 vec2 base=floor(p/scale);
 for(int i=-3;i<=3;i++)for(int j=-3;j<=3;j++){
  vec2 id=base+vec2(i,j);
  vec2 r=(id+.10+.80*vec2(randCell(id),randCell(id+3.)))*scale;
  if(length(p-r)>2.78*scale)continue;
  float e=rim(r)+.111;
  if(e>-.20*scale)continue;
  Point c=growth(id,scale,e,r);
  if(c.root.z+c.h+.3*c.w<z)continue;
  vec3 en,ex;float farT;
  float t=trace(c,vec3(p,0)-c.root,vec3(0,0,-1),farT,en,ex);
  if(t<farT&&-t>z){z=-t;N=en;win=c;}
 }
}
float occlusion(vec3 P,float scale){
 float v=1.;
 vec2 base=floor(P.xy/scale);
 for(int i=-3;i<=3;i++)for(int j=-3;j<=3;j++){
  vec2 id=base+vec2(i,j);
  vec2 r=(id+.10+.80*vec2(randCell(id),randCell(id+3.)))*scale;
  float e=rim(r)+.111;
  if(e>-.20*scale)continue;
  Point c=growth(id,scale,e,r);
  vec3 a=c.root-P;
  if(length(a)<.001||length(a+c.axis*dot(-a,c.axis))<1.16*c.w&&dot(-a,c.axis)<c.h+.2*c.w&&dot(-a,c.axis)>-.0001)continue;
  vec3 b=c.axis-L*dot(c.axis,L);
  vec3 q=a+c.axis*clamp(-dot(a,b)/max(.001,dot(b,b)),.2*c.w,c.h-.55*c.w);
  float t=dot(q,L);
  float d=length(q-L*t);
  v*=1.-.74*smoothstep(0.,c.w,t)*(1.-smoothstep(.52*c.w,c.w*1.35+max(0.,t)*.22,d))*(1.-smoothstep(2.*scale,3.*scale,length(a.xy)));
 }
 return v;
}
vec3 sky(vec3 R,vec3 P){
 vec3 V=normalize(L-.42*P);
 vec3 side=normalize(cross(V,vec3(0,0,1)));
 vec2 uv=vec2(dot(R,side),dot(R,cross(side,V)));
 float strip=exp(-sq(uv.x/.15)-sq(uv.y/.59))*smoothstep(.25,.75,dot(R,V));
 float fill=exp(-sq((R.y+.34)/.16))*smoothstep(.2,.85,R.x);
 return vec3(1.,.91,.84)*strip*32.+vec3(.58,.78,1.)*fill*6.+vec3(.35,.4,.58)*(.24+.37*R.z+.25*R.z*R.z);
}
vec3 crystal(Point c,vec3 P,vec3 N,float vis){
 vec3 Q=P-c.root;
 float h=dot(Q,c.axis)/c.h;
 vec3 D=refract(vec3(0,0,-1),N,1./1.545);
 vec3 en,E;float t;
 trace(c,Q,D,t,en,E);
 t=max(0.,t);
 vec3 I=Q+D*t;
 vec3 R=reflect(D,E);
 float f=smoothstep(.70,.79,dot(E,D));
 vec3 ret=sky(R,P)*(.2+.8*vis);
 vec2 uv=(Q.xy+.6*Q.z+c.seed)/c.w;
 float veil=stone((I.xy+I.z*.7)*31.+c.seed);
 float zone=smoothstep(.15,.95,h+.23*(veil-.5));
 float fog=stone(uv*2.6);
 // Growth zones run parallel to the terminating rhombohedra.
 vec2 local=vec2(dot(Q,c.U),dot(Q,c.V))/c.w;

 float ridge=10.;
 vec3 side=c.U;
 for(int j=0;j<6;j++){
  float x=dot(Q,side);
  float d=c.w-x;
  float k=.91*(c.h-dot(Q,c.axis))-x+(j%2==0?0.:.145*c.w);
  if(dot(side,N)<.999)ridge=min(ridge,d);
  if(dot(normalize(side+.91*c.axis),N)<.999)ridge=min(ridge,k*.74);
  side=.5*side+.8660254*cross(c.axis,side);
 }
 float edge=exp(-max(0.,ridge)/.00096);
 // Partially healed fractures on oblique planes inside each prism.
 float flash=0.,milk=0.;
 for(int j=0;j<3;j++){
  float b=float(j)+c.seed;
  if(fract(7.73*b)>.43)continue;
  vec3 m=normalize(vec3(sin(21.*b),cos(37.*b),.47));
  float den=dot(D,m);
  if(abs(den)<.0001)continue;
  float dist=dot(c.axis*c.h*(.35+.205*float(j))-Q,m)/den;
  if(dist>0.&&dist<t){
   vec3 A=(Q+dist*D)/c.w;
   vec2 v=vec2(dot(A,c.axis),dot(A,c.U)+.45*dot(A,c.V));
   vec2 u=rot(13.*b)*v*vec2(1.,1.42)+b*37.;
   float crack=stone(u*2.3);
   float rough=field(u*11.);
   float island=smoothstep(.43,.69,crack+.12*(rough-.5));
   milk+=island*(.054+.17*rough);
   flash+=exp(-abs(crack-.57)*65.)*(.08+rough)*(.25+.75*abs(dot(m,L)));
  }
 }
 float line=field(vec2(h*c.h*460.+.85*fog,c.seed*82.+local.x));
 float strain=stone(uv*8.);
 float frost=smoothstep(.43,.82,strain+.36*(fog-.5));
 float cloud=.062*frost+.29*milk+.16*(1.-zone);
 vec3 dye=exp(-vec3(.89,1.58,.52)*(.42+1.04*zone)*(.5+.74*c.seed)*(.36+.70*t/c.w));
 dye=mix(dye,vec3(.83,.76,.9),sat(cloud));
 float key=max(0.,dot(N,L));
 float depth=.51+.49*smoothstep(-.39,.03,P.z);
 vec3 bed=mix(vec3(.36,.29,.44),vec3(.84,.77,.72),veil);
 vec3 body=bed*(.21+.79*vis)*(.23+.89*key)*(.36+fog*.88);
 body+=(1.-f)*ret*.62;
 body+=vec3(.74,.66,.88)*(.026+.086*veil+.14*milk+.084*flash);
 vec3 C=body*dye*depth;
 C*=.86+.21*strain+.14*(line-.5);
 C+=vec3(.79,.74,.95)*depth*(.24+.76*vis)*(.16*edge*(.27+key)+.052*flash);
 vec3 refl=reflect(vec3(0,0,-1),N);
 C+=sky(refl,P)*(.83+.21*line-.26*frost)*(.045+.6*pow(1.-sat(N.z),5.))*(.17+.83*vis)*depth;
 return C;
}
vec3 study(vec2 p){
 float e=rim(p);
 float g=stone(p*48.);
 float lip=e+.014*(g-.5)+.018*(stone(p*12.)-.5);
 vec2 shift=vec2(.106,.24);
 float rear=rim(p+shift)+.041;
 float sh=rim(p+shift+.086*L.xy);
 vec3 floorC=vec3(.031,.039,.047)*(.79+.32*stone(p*3.)+.09*g)*(.16+.84*smoothstep(-.05,.22,sh));
 if(lip>0.){
  float wall=lip;
  for(int j=1;j<=10;j++){
    float f=float(j)*.1;
    wall=min(wall,rim(p+shift*f)+.042*f*f);
  }
  if(wall+.036*(g-.5)>0.&&lip>.006)return floorC;
  float a=stone(p*17.+.86*g);
  float rough=stone(p*118.);
  vec2 d=vec2(.0025,0.);
  vec2 normal=vec2(stone((p-d)*48.)-stone((p+d)*48.),stone((p-d.yx)*48.)-stone((p+d.yx)*48.));
  vec3 face=normalize(vec3(p*vec2(.74,1.5)+normal*3.,.16+rough-.5));
  float side=.14+.42*sat(dot(face,L))+.25*sat(-p.x);
  return mix(vec3(.087,.078,.082),vec3(.38,.218,.097),smoothstep(.42,.93,a))*side*(.19+2.55*rough*rough)*(.62+.75*field(p*280.))*(.44+.56*smoothstep(-.04,.13,-rear));
 }
 float r=-lip;
 float band=r+.021*(stone(p*16.)-.5)+.007*(stone(p*132.)-.5);
 float fine=field(vec2(band*360.,stone(p*9.)*3.));
 vec3 agate=mix(vec3(.19,.114,.065),vec3(.73,.64,.49),smoothstep(.022,.042,band));
 agate=mix(agate,vec3(.23,.21,.24),smoothstep(.046,.068,band));
 agate=mix(agate,vec3(.81,.75,.74),smoothstep(.07,.104,band));
 agate*=(.34+.34*g+.36*fine)*(.64+.48*L.z)*(.69+.61*stone(p*6.));
 if(r<.085)return agate;
 float z=-3.;vec3 N=vec3(0,0,1);Point c;
 layer(p,.114,z,N,c);
 layer(p,.039,z,N,c);
 float bed=-.39*(1.-exp(4.9*min(0.,.111+e)));
 if(z<bed+.085)layer(p,.016,z,N,c);
 vec3 col=vec3(.082,.056,.095)*(.25+g)*(.5+field(p*312.));
 if(z> -2.){
  vec3 P=vec3(p,z);
  float embed=smoothstep(-.025,.011,z-bed+.015*(g-.5))*smoothstep(.01,.24,dot(P-c.root,c.axis)/c.h);
  col=mix(col,crystal(c,P,N,occlusion(P,.114)),embed);
 }
 return mix(agate,col,smoothstep(.085,.135,r+.032*(g-.5)));
}
void main(){
 float a=TAU*fract(uTime/3.);
 L=normalize(vec3(-.46+.98*sin(a),.69+.28*cos(a),.76+.22*cos(a)));
 if(uLightMode==2)L=normalize(vec3(-1.,.21,.14));
 if(uLightMode==3)L=normalize(vec3(.34,1.,-.35));
 vec2 p=(2.*gl_FragCoord.xy-uResolution)/min(uResolution.x,uResolution.y);
 vec3 col=vec3(0);
 for(int i=0;i<2;i++){
  vec2 q=rot(-.23)*(p+vec2(.27,-.18)*pixel()*(2.*float(i)-1.)-vec2(.007,.148));
  if(uCamMode==1)q=q*.39+vec2(.26,-.21);
  col+=film(study(q))*.5;
 }
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}
