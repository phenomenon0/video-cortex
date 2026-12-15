#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float TAU=6.28318530718;
float t,px;
vec3 L;
mat2 rot(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
float sq(float a){return a*a;}
float sat(float a){return clamp(a,0.,1.);}
float bell(float a){return exp(-a*a);}
float hash(vec3 p){
 uvec3 q=uvec3(ivec3(p+512.));
 uint h=q.x*1597334677u+q.y*3812015801u+q.z*2798796415u;
 h=(h^(h>>16))*2246822519u;
 return float(h^(h>>13))/4294967296.;
}
// Interpolate independent bytes from a single lattice hash.
vec3 pigment(vec3 p){
 uvec3 q=uvec3(p);
 uint h=q.x*1597334677u+q.y*3812015801u+q.z*2798796415u;
 h=(h^(h>>16))*2246822519u;
 return vec3((uvec3(h)>>uvec3(8,16,24)) & 255u)/255.;
}
vec3 field(vec3 p){
 vec3 i=floor(p)+512.,f=fract(p); f=f*f*(3.-2.*f);
 vec3 x=vec3(1,0,0),y=x.zxy,z=x.yzx;
 return mix(mix(mix(pigment(i),pigment(i+x),f.x),mix(pigment(i+y),pigment(i+x+y),f.x),f.y),
 mix(mix(pigment(i+z),pigment(i+z+x),f.x),mix(pigment(i+z+y),pigment(i+z+x+y),f.x),f.y),f.z);
}
float noise(vec3 p){return field(p).z;}
vec3 water(vec2 p){
 vec2 v=p+.05*vec2(cos(t),sin(t));
 float h=noise(vec3(v*1.7,7))+.4*noise(vec3(v*4.,1));
 vec3 col=vec3(.002,.007,.013)+vec3(.018,.104,.119)*h*exp(-.78*dot(v+vec2(.92,-.68),v+vec2(.92,-.68)));
 for(int i=0;i<2;i++){
  vec2 q=v-(i==0?vec2(1.54,-.94):vec2(-1.62,.89));
  float d=length(q)-(i==0?.71:.49);
  col+=vec3(.085,.173,.045)*(.5+noise(vec3(q*12.,7)))*(.33*bell(d*11.)+.16*bell(d*4.)+.13*sat(-6.*d));
 }
 for(int i=0;i<4;i++){
  float k=float(i);
  vec2 q=p*(2.7+k*k*.89)+.2*vec2(cos(t+k),sin(t-k));
  vec3 id=vec3(floor(q),k+19.);
  float intensity=hash(id+6.);
  if(intensity<.43)continue;
  vec2 z=fract(q)-.5+.26*vec2(2.*hash(id)-1.,2.*hash(id+33.)-1.);
  float r=length(z)/(.028+.16*sq(hash(id+22.)));
  col+=mix(vec3(.04,.13,.14),vec3(.19,.21,.062),hash(id+55.))*sq(sq(intensity))*sq(intensity)*intensity*(.65*bell(r*1.3)+.2*bell((r-.8)*4.));
 }
 return col;
}
// Nearby indices of the spherical golden-angle spiral via a local Fibonacci basis.
vec3 cells(vec3 n,float count,out vec3 offset){
 offset=vec3(0);
 float rho=sqrt(max(.00001,1.-n.z*n.z));
 float k=max(2.,floor(log(2.236068*count*rho*rho/TAU)/.96242365));
 float f=pow(1.618034,k);
 vec2 F=floor(vec2(f,f*1.618034)/2.236068+.5);
 vec2 a=TAU*fract((F+1.)*.61803398875)-TAU*.61803398875;
 mat2 B=mat2(a.x,2.*F.x/count,a.y,2.*F.y/count);
 vec2 base=floor(inverse(B)*vec2(atan(n.y,n.x),1.-n.z-1./count));
 float d=100.,s=100.,seed=0.;
 for(int j=0;j<4;j++){
  float index=clamp(dot(base+vec2(j&1,j>>1),F),0.,count-1.);
  float z=1.-2.*(index+.5)/count;
  float ang=TAU*fract(index*.61803398875);
  vec3 delta=n-vec3(sqrt(max(0.,1.-z*z))*vec2(cos(ang),sin(ang)),z);
  float r=dot(delta,delta);
  if(r<d){s=d;d=r;seed=index;offset=delta*sqrt(count/(4.*TAU));}else s=min(s,r);
 }
 return vec3(sqrt(vec2(d,s)*count/(4.*TAU)),hash(vec3(seed,3,6)));
}
vec3 daughter(vec3 n,vec3 local,float seed,float depth){
 vec3 spores=field(local*11.);
 float tex=spores.z+.48*noise(local*23.)+.3*noise(local*55.);
 vec3 delta;
 vec3 c=cells(normalize(local+.043*(spores-.5)),530.+seed*11.,delta);
 float r=c.x/(.71+.48*c.z);
 float lum=sat(.45+.54*dot(n,L));
 float edge=bell(n.z*3.);
 float bead=bell(3.5*r);
 float body=bell((r-.075)*5.);
 vec3 green=mix(vec3(.002,.074,.012),vec3(.29,.70,.016),sat(.66*c.z+.52*tex-.28));
 vec3 col=green*(.19+body*.94+.45*bead)*(.13+1.93*lum*lum)*(.08+.98*tex);
 col+=vec3(.8,.95,.42)*bell((r-.087)*29.)*lum*sq(c.z);
 col+=vec3(.34,.82,.22)*(edge*.57+bell((n.z-.22)*12.)*.5)*(.09+lum)*tex;
 // Subsurface amber at the light-facing edge and cool scatter behind it.
 float transmission=sat(dot(n.xy,L.xy)*.85+.36);
 col*=.64+.45*spores.x+.3*lum;
 col+=vec3(.91,.69,.072)*sq(transmission)*bell((n.z-.35)*5.)*(.24+.78*spores.y);
 col+=vec3(.11,.45,.31)*sq(1.-transmission)*bell((n.z-.16)*9.)*tex;
 col+=vec3(.65,.91,.53)*bell(length(n.xy-L.xy*.63)*7.)*(.12+sq(spores.y));
 return mix(vec3(.002,.052,.044),col,.68+.46*depth);
}
vec3 study(vec2 p){
 float r=length(p);
 vec3 col=water(p);
 float side=sat(.48+.54*dot(p,L.xy));
 col+=vec3(.073,.20,.13)*bell((r-1.)*24.)*(.12+side*side);
 if(r>1.){
  if(r<1.09){
   float a=atan(p.y,p.x);
   float h=(r-1.)*15.;
   float f=130.*(a-t)+1.6*sin(a*39.+h*4.-t*8.)+3.*noise(vec3(p*74.,1));
   float strand=bell(sin(f)*4.);
   col+=vec3(.12,.24,.14)*strand*bell(h*1.65)*(.17+side)*noise(vec3(p*93.,1));
  }
  return col;
 }
 float z=sqrt(max(0.,1.-r*r));
 float angle=t-TAU*.4;
 mat3 M=mat3(1);
 // Rotate about a fixed oblique axis by conjugating the view-plane roll.
 M[0].xz=rot(-.86)*M[0].xz;
 M[2].xz=rot(-.86)*M[2].xz;
 for(int i=0;i<3;i++){
  M[i].xy=rot(angle)*M[i].xy;
  M[i].xz=rot(.86)*M[i].xz;
 }
 vec3 n=vec3(p,z),front=n*M,back=vec3(p,-z)*M;
 vec3 delta;
 vec3 haze=field(back*22.);
 col=col*vec3(.68,.93,.74)+vec3(.003,.019,.014)*(.6+noise(back*5.));
 col+=vec3(.038,.074,.011)*sq(haze.y)*(.2+side)*(.3+haze.x);
 const vec4 buds[8]=vec4[8](vec4(-.36,.23,.45,.249),vec4(.28,.39,-.33,.197),
 vec4(.44,-.19,.43,.228),vec4(-.18,-.42,-.32,.247),vec4(-.63,-.22,.09,.132),
 vec4(-.12,.66,.11,.122),vec4(.04,-.065,-.64,.143),vec4(.25,-.62,.03,.104));
 float closest=-2.;
 vec3 normal=vec3(0);
 float seed=0.,halo=0.;
 // Depth resolve before evaluating the high frequency surface.
 for(int i=0;i<8;i++){
  vec4 bud=buds[i];
  vec3 center=M*bud.xyz;
  vec2 uv=(p-center.xy)/bud.w;
  float d2=dot(uv,uv);
  if(d2>2.9)continue;
  halo+=bell((sqrt(d2)-.91)*3.8);
  if(d2<1.&&center.z>closest){
   closest=center.z;
   seed=float(i);
   normal=vec3(uv,sqrt(1.-d2));
  }
 }
 col+=vec3(.023,.077,.004)*halo;
 if(closest> -1.){
  vec3 local=normal*M;
  local.yz=rot(t+seed)*local.yz;
  col=daughter(normal,local,seed,closest);
 }
 front.yz=rot(.94)*front.yz;
 vec3 warp=field(front*13.)-.5;
 float grain=noise(front*156.);
 float g=warp.z+.5+.46*noise(front*57.)+.21*grain;
 vec3 a=cells(normalize(front+.029*warp),1840.,delta);
 float rad=length(delta*vec3(1.25,.88,1.05))/(.65+.39*a.z+.14*g);
 float light=sat(.52+.56*dot(n,L));
 float rim=bell(z*3.7);
 float alpha=1.-.91*uOpen;
 float bridge=bell((a.y-a.x)*47.);
 col+=alpha*vec3(.025,.069,.045)*(.21+light)*g*(.088+rim*1.9+.51*bridge);
 float key=.12+light*light*1.27;
 // Cup chloroplast, eyespot, clear vacuole and a lateral glint.
 float glint=bell(length(delta-vec3(.053,-.067,.013))*21.);
 float core=bell(length(delta+vec3(.023,.009,0))*25.);
 float polarity=sat(.5+delta.y*5.+delta.x*3.);

 vec3 cell=mix(vec3(.004,.082,.008),vec3(.165,.48,.016),a.z)*key*(.15+.81*g);
 cell*=(.76+.6*polarity)*(1.-.88*core)*(.27+grain*1.32);
 cell+=vec3(.69,.92,.29)*bell((rad-.113)*51.)*key*g*(.08+.4*polarity)+glint*key;
 cell+=vec3(1.25,.115,.009)*bell(length(delta-vec3(.057,.038,.0))*26.);
 float blur=min(px*4.,.018)+.023*z;
 col=mix(col,cell,alpha*(1.-smoothstep(.083,.171+blur,rad))*(1.-.36*z*z));
 col+=alpha*vec3(.065,.17,.021)*bell(rad*6.8)*light;
 col+=vec3(.27,.59,.46)*(rim*.39+bell((z-.13)*23.)*.72)*(.095+side*side*1.6)*g;
 float arc=bell((z-.28-.024*warp.x)*12.)*bell((p.x+.58)*5.)*sat(p.y*4.);
 col+=vec3(.38,.73,.78)*arc*(.35+grain);
 col+=vec3(.93,1.,.76)*bell((z-.235)*48.)*sq(side)*g*.56;
 return col;
}
void main(){
 t=TAU*fract(uTime/3.);
 L=normalize(uLightMode==2?vec3(.95,.34,.02):uLightMode==3?vec3(.15,.49,-1.):vec3(-.84,.79,.48));
 px=(uCamMode==1?.94:2.36)/uResolution.y;
 vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
 p+=uCamMode==1?vec2(-.31,.23):vec2(-.052*cos(t),.046*sin(t));
 vec3 c=study(p);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722))*.76);
 c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
 fragColor=vec4(sqrt(clamp(c,0.,1.)),1);
}
