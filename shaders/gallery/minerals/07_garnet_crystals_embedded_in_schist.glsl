#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-minerals-lib-07-garnet-crystals-embedded-in-schist
// Garnet crystals embedded in schist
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
uniform int uCamMode,uLightMode;
uniform float uOpen;
const vec3 gems[9]=vec3[9](
 vec3(-.29,.105,.265),vec3(.592,.17,.171),vec3(.31,-.423,.119),
 vec3(-.92,-.245,.095),vec3(.89,.07,.054),vec3(-.12,.56,.063),
 vec3(.081,-.063,.046),vec3(-.84,.52,.103),vec3(.59,-.28,.061));
float sq(float x){return x*x;}
// Material coordinates. Shorten the cross-foliation coordinate in the
// pressure shadows to bend the laminae around each rigid grain.
vec2 strata(vec2 p){
 float y=p.y+.096*sin(3.9*p.x+2.*p.y)+.08*(stone(p*3.7)-.5);
 for(int i=0;i<9;i++){
   vec2 d=p-gems[i].xy;
   vec2 q=d*vec2(.64,1.)/gems[i].z;
   y-=1.17*d.y/(.87+dot(q,q));
 }
 return vec2(p.x,y);
}
float relief(vec2 p){
 vec2 s=strata(p);
 float rim=0.;
 for(int i=0;i<9;i++){
   float r=gems[i].z;
   float x=length(p-gems[i].xy)/r;
   rim=max(rim,min(.068,.41*r)*smoothstep(.46,.97,x)*(1.-smoothstep(1.12,1.68,x)));
 }
 if(rim>0.) rim*=smoothstep(.25,.77,.6*stone(p*16.)+.4*stone(s*vec2(24,85)));
 float ridge=stone(s*vec2(3.,16.));
 float seam=field(s*vec2(8.,46.)+.58*ridge);
 return rim+.085*(ridge-.5)+.025*(seam-.5)+.041*(stone(6.*p)-.5)
       +.012*smoothstep(.44,.6,seam)+.01*(field(s*vec2(36,126))-.5);
}
// Two nearest scattered sites give a mica platelet ID and broken boundary.
vec3 plate(vec2 p){
 vec2 k=floor(p),f=p-k;
 float a=8.,b=8.;vec2 id=vec2(0);
 for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
  vec2 u=vec2(i,j),v=k+u;
  vec2 r=vec2(randCell(v),randCell(v+67.));
  vec2 q=u+.11+.78*r-f;
  float d=dot(q,q);
  if(d<a){b=a;a=d;id=r;}else b=min(b,d);
 }
 return vec3(id,sqrt(b)-sqrt(a));
}
vec3 lightDir;
vec3 schist(vec2 p,float z){
 vec2 s=strata(p);
 float e=.003;
 vec2 dx=vec2(e,0);
 vec2 g=vec2(relief(p+dx)-relief(p-dx),relief(p+dx.yx)-relief(p-dx.yx))/(2.*e);
 float vein=stone(s*vec2(3.,16.));
 float grit=field(264.*p);
 float milk=smoothstep(.55,.73,vein+.26*(stone(44.*p)-.5));
 vec3 leaf=plate(s*vec2(50.,141.)+.53*stone(p*50.));
 vec3 shard=plate(rot(.39)*p*vec2(114.,207.));
 vec2 tilt=(leaf.xy-.5)*1.3+(shard.xy-.5)*.72;
 vec3 n=normalize(vec3(-g*.73+tilt,1));
 float shadow=1.,ao=1.;
 for(int i=1;i<=6;i++){
   float t=.005*float(i*i);
   float h=relief(p+lightDir.xy*t)-z;
   shadow=min(shadow,smoothstep(-.27,.43,lightDir.z-(h-.002)/t));
   ao-=.066*clamp(h/t,0.,1.);
 }
 float voids=.46+.54*smoothstep(.23,.6,vein);
 float cut=.55+.45*smoothstep(.0,.115,leaf.z);
 float silver=smoothstep(.24,.74,leaf.y+.28*(grit-.5));
 vec3 tint=mix(vec3(.028,.024,.022),vec3(.106,.117,.128),silver);
 tint=mix(tint,vec3(.265,.235,.19),milk);
 vec3 h=normalize(lightDir+vec3(0,0,1));
 float shine=pow(max(0.,dot(h,n)),62.)*(.25+1.01*silver);
 float key=max(dot(lightDir,n),0.);
 return cut*voids*ao*(.41+1.05*grit)*(.34+1.01*stone(p*3.5))*(tint*(vec3(.25,.28,.34)+key*shadow*1.22)+shine*shadow);
}
void clipPlane(vec2 xy,vec3 n,float offset,inout float top,inout float bottom,inout vec3 face,inout float second){
 float room=offset-dot(xy,n.xy);
 if(abs(n.z)<.00001){if(room<0.)bottom=10000.;}
 else if(n.z>0.){
   float z=room/n.z;
   if(z<top){second=top;top=z;face=n;}else second=min(second,z);
 }else bottom=max(bottom,room/n.z);
}
vec3 crystal(vec2 p,vec3 face,float depth,float ridge,float above,float r){
 vec2 t=p+face.xy*.004;
 float pits=stone(164.*t),dust=field(435.*p);
 vec3 frost=plate(rot(.67)*t*vec2(6,10)+.052*stone(t*71.));
 float fissure=exp(-frost.z*33.)*smoothstep(.31,.73,stone(p*14.));
 float chip=smoothstep(.56,.83,pits+.2*fissure);
 float edge=exp(-ridge/(.002+.003*chip));
 vec3 n=normalize(face+vec3(field(t*72.)-.5,dust-.5,0)*(.068+.62*chip+.27*edge));
 vec3 ray=refract(vec3(0,0,-1),n,1./1.80);
 float cloud=stone((p+depth*.28*ray.xy)*26.);
 float key=max(0.,dot(n,lightDir));
 vec3 wine=vec3(.305,.014,.011)*exp(-vec3(4.43,12.,15.)*depth);
 vec3 c=wine*(.163+1.49*key)*(.31+1.41*cloud)+vec3(.012,.0011,.0024);
 c+=vec3(.158,.025,.009)*fissure*(.22+dust);
 vec3 ref=reflect(vec3(0,0,-1),n);
 float gleam=max(0.,dot(ref,lightDir));
 float fres=.081+.919*pow(clamp(1.-n.z,0.,1.),5.);
 c+=fres*(1.91*pow(gleam,17.)+.14*pow(gleam,3.)+vec3(.21,.26,.34)*smoothstep(.62,.97,ref.x));
 c+=vec3(.084,.059,.042)*(edge+.25*chip)*(.13+1.36*dust)*(.12+key);
 float accretion=smoothstep(.48,.79,.66*stone(p*12.)+.34*stone(p*82.));
 c*=.99-.67*accretion;
 c+=vec3(.18,.126,.074)*accretion*chip;
 return c*(.27+.73*smoothstep(.0,min(.034,.28*r),above));
}
vec3 study(vec2 p){
 float z=relief(p);
 vec3 host=schist(p,z);
 float visibility=1.,contact=1.;
 for(int i=0;i<9;i++){
   vec2 rel=p-gems[i].xy;float r=gems[i].z;
   if(length(rel)>5.*r+.09)continue;
   float bury=i==0?.41:(i==1?.38:.43+.33*randCell(vec2(i,31)));
   float base=relief(gems[i].xy)-r*bury;
   vec3 v=vec3(rel,z-base);
   float b=1.19+float(i)*2.27;
   vec3 ax=normalize(vec3(cos(b),sin(b),.33+.66*fract(.58*float(i)+.22)));
   vec3 ay=normalize(cross(vec3(-.32,.57,.78),ax));
   float spin=i==0?1.27:.67+float(i)*1.67;
   ay=ay*cos(spin)+cross(ax,ay)*sin(spin);
   mat3 basis=mat3(ax,ay,cross(ax,ay));
   // Convex support bound for the 12 {110} and 24 {211} planes.
   // March the same facets toward the moving extended light.
   vec3 local=v*basis,dir=lightDir*basis;
   float dist=.001;
   for(int k=0;k<14;k++){
     vec3 q=abs(local+dist*dir);
     float sum=q.x+q.y+q.z;
     float side=(sum-min(q.x,min(q.y,q.z)))*.70710678-r;
     float truncation=(sum+max(q.x,max(q.y,q.z)))*.40824829-1.132*r;
     float gap=max(side,truncation);
     if(k==0)contact=min(contact,smoothstep(.0,.35*r,gap));
     visibility=min(visibility,smoothstep(-.09,.31,gap/dist));
     if(gap<.0001 || dist>5.*r+.09)break;
     dist+=gap;
   }
   if(length(rel)>1.42*r)continue;
   float hi=4.,lo=-4.,second=4.;vec3 face=ax;
   for(int j=0;j<3;j++)for(int h=0;h<4;h++){
     vec3 plane=normalize(basis[j]*(h<2?1.:-1.)+basis[(j+1)%3]*(h%2==0?1.:-1.));
     clipPlane(rel,plane,r,hi,lo,face,second);
   }
   for(int j=0;j<3;j++)for(int h=0;h<8;h++){
     vec3 w=vec3(h%2==0?1.:-1.,(h/2)%2==0?1.:-1.,h<4?1.:-1.);
     w[j]*=2.;
     clipPlane(rel,normalize(basis*w),r*1.132,hi,lo,face,second);
   }
   float above=hi+base-z;
   if(hi>=lo && above>0.)return crystal(p,face,hi-lo,second-hi,above,r);
 }
 return host*(.27+.73*contact)*(.25+.75*visibility);
}
void main(){
 float a=TAU*fract(uTime/3.);
 lightDir=normalize(vec3(1.06*sin(a)-.03,.18+.70*cos(a),.67+.19*cos(a)));
 if(uLightMode==2)lightDir=normalize(vec3(-1.,.16,.23));
 if(uLightMode==3)lightDir=normalize(vec3(.23,1.,.32));
 float scale=(uCamMode==1?.399:.91)*2./min(uResolution.x,uResolution.y);
 vec2 p=rot(-.29)*(gl_FragCoord.xy-.5*uResolution)*scale;
 if(uCamMode==1)p+=gems[0].xy;
 vec2 d=vec2(.18,-.27)*scale;
 vec3 c=.5*(study(p+d)+study(p-d));
 c*=1.18*exp(-.37*dot(p,p));
 // Narkowicz ACES approximation.
 c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
