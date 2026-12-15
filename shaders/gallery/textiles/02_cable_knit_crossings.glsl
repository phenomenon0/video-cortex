#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-textiles-lib-02-cable-knit-crossings
// Aran cable | two two-wale stockinette panels cross above a purl ground.
// WebGL2: draw a fullscreen triangle. Set uResolution to the viewport in pixels.
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;
const float TAU=6.28318531;
vec2 screen(){return (gl_FragCoord.xy-.5*uResolution)/max(1.,min(uResolution.x,uResolution.y));}
float rnd(vec2 id){
    uvec2 p=uvec2(ivec2(floor(id)));
    uint v=p.x*1597334677u ^ p.y*3812015801u ^ 1013904223u;
    v=(v^(v>>16u))*2246822519u;
    return float(v^(v>>13u))*(1./4294967296.);
}
float noiseAt(vec2 p){
    vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    return mix(mix(rnd(i),rnd(i+vec2(1,0)),f.x),mix(rnd(i+vec2(0,1)),rnd(i+1.),f.x),f.y);
}
float fb(vec2 p){
    mat2 m=mat2(1.74,1.01,-1.01,1.74);
    return .55*noiseAt(p)+.27*noiseAt(m*p+11.)+.13*noiseAt(m*m*p-7.)+.05*noiseAt(m*m*m*p+29.);
}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
uniform float uTime;
uniform int uLightMode;
uniform int uCamMode;
uniform float uOpen;
float sq(float x){return x*x;}
vec2 p;
float z=-5.,arc,aa,peak=-5.,castZ=-5.,cloth;
vec3 N,T,L;
vec3 origin,v1,v2,v3;
float param,rad;
// Recover continuous yarn coordinates from the frontmost span.
void refine(){
 float x=param;
 for(int i=0;i<4;i++){
  vec3 C=origin+x*(v1+x*(v2+x*v3));
  vec3 V=v1+x*(2.*v2+3.*x*v3);
  vec3 D=vec3(p,z)-C;
  float stepSize=clamp(dot(D,V)/max(.036,dot(V,V)-dot(D,2.*v2+6.*x*v3)),-.2,.2);
  x=clamp(x+stepSize,-.15,1.15);
 }
 vec3 V=v1+x*(2.*v2+3.*x*v3);
 arc+=(x-param)*length(V)/rad;
 T=normalize(V);
 N=normalize(vec3(p,z)-origin-x*(v1+x*(v2+x*v3)));
}
const vec3 path[12]=vec3[12](
vec3(-.5,-.57,-.21),vec3(-.231,-.516,-.219),vec3(-.153,-.301,.123),
vec3(-.21,-.02,.233),vec3(-.333,.268,.168),vec3(-.297,.503,-.211),
vec3(0,.575,-.216),vec3(.297,.503,-.211),vec3(.333,.268,.168),
vec3(.21,-.02,.233),vec3(.153,-.301,.123),vec3(.231,-.516,-.219));
vec3 knot(int k,vec2 id,float lane){
 vec3 a=path[(k+12)%12];a.x+=floor(float(k)/12.)+id.x;
 a.y+=id.y*.74;
 float h=noiseAt(vec2(a.x*1.4+lane*9.,a.y*1.3))-.5;
 a.xy+=vec2(.105*h,.084*(noiseAt(a.xy*1.54+17.)-.5));
 a.z+=.086*h;
 if(lane==0.){
  float rib=smoothstep(3.28,3.78,abs(a.x))*(1.-smoothstep(5.22,5.76,abs(a.x)));
  return a*vec3(.93,.88,mix(-.86,1.,rib))-vec3(0,0,.485-.25*rib+.49*(1.-smoothstep(.82,2.54,abs(a.x)))*smoothstep(.25,.88,abs(cos(a.y*TAU/11.84))));
 }
 float t=a.y*TAU/11.84,s=sin(t);
 float bend=tanh(1.72*s);
 float slope=lane*1.12*(1.-bend*bend)*cos(t);
 // Turn outer sinker arcs inward behind the edge wale.
 float tucked=a.x-.19*sign(a.x)*pow(max(0.,(abs(a.x)-.73)/.27),1.6);
 float dx=tucked*inversesqrt(1.+slope*slope);
 // Evaluate lift after rotating the courses. The outer returns stay
 // on their own side of the crossing until the panels have separated.
 float w=cos((a.y-dx*slope*.8)*TAU/11.84);
 float lift=smoothstep(.16,.70,abs(w));
 a.z+=.20+.447*tanh(4.5*lane*w)*lift
    -.48*smoothstep(.76,1.16,abs(a.x))*(1.-lift)+.058*(1.-a.x*a.x);
 a.x=dx+lane*1.23*bend;
 a.y-=dx*slope*.8;
 return a;
}
float flyZ=-6., opacity=0., lint=0., runner=-6.;
// Staple ends bow out of the yarn between adjacent spline knots.
void fuzz(vec3 b,vec3 c,float r,float seed){
 vec2 axis=c.xy-b.xy;
 vec2 q=p-b.xy;
 float t=dot(q,axis)/max(.00001,dot(axis,axis));
 if(t<-.33||t>1.33)return;
 float side=dot(q,vec2(-axis.y,axis.x))/max(.0001,length(axis));
 for(int j=0;j<8;j++){
  float m=seed+float(j);
  float f=rnd(vec2(m,3)),g=rnd(vec2(m,8)),h=rnd(vec2(m,13));
  float u=t+.61*(rnd(vec2(m,5))-.5);
  if(u<=0.||u>=1.)continue;
  float off=(f-.5)*1.87+(.5-g)*1.18*(u-.5);
  off+=sin(u*3.14159)*((h-.5)*1.07+.08*sin(u*8.+f*6.));
  float width=max(aa*1.12,.0045);
  float alpha=(1.-smoothstep(0.,width,abs(side-r*off)))*min(.7,.0037/width)*smoothstep(0.,.15,min(u,1.-u));
  float ht=mix(b.z,c.z,u)+r*(.61+.69*sin(u*3.14159)-.44*abs(off));
  if(alpha>0. && ht>flyZ){flyZ=ht;opacity=alpha;lint=g;}
 }
}
void stitch(vec2 id,float lane){
 float r=(lane==0.?.172:.191)*( .96+.08*rnd(id+lane*43.));
 vec3 a=knot(-1,id,lane),b=knot(0,id,lane),c=knot(1,id,lane);
 float run=id.x*3.76+id.y*1.45;
 float high=-6.,old=z;
 for(int k=0;k<12;k++){
  if(length(p-.5*(b.xy+c.xy))<.58)fuzz(b,c,r,1000.*rnd(id+lane*9.)+float(k)*13.);
  vec3 d=knot(k+2,id,lane);
  vec3 prev=b,t0=.5*(c-a),t1=.5*(d-b);
  for(int h=1;h<=3;h++){
   float f=float(h)/3.;
   vec3 now=b+f*(t0+f*(3.*(c-b)-2.*t0-t1+f*(2.*(b-c)+t0+t1)));
   vec3 v=now-prev;float len=length(v);
   float inv=1./max(1e-9,dot(v.xy,v.xy));
   vec2 q=p-prev.xy;
   float u=dot(q,v.xy)*inv;
   float dist=length(q-v.xy*clamp(u,0.,1.));
   peak=max(peak,mix(prev.z,now.z,clamp(u,0.,1.))+r-dist*.86);
   vec2 w=q+.29*L.xy;
   castZ=max(castZ,mix(prev.z,now.z,clamp(dot(w,v.xy)*inv,0.,1.))+r-1.35*length(w-v.xy*clamp(dot(w,v.xy)*inv,0.,1.)));
   if(dist<r){
    vec2 side=q-u*v.xy;
    float t=clamp(u+v.z*sqrt(max(0.,r*r-dot(side,side))*inv)/len,0.,1.);
    vec3 m=prev+t*v;
    vec2 diff=p-m.xy;float depth=sqrt(max(0.,r*r-dot(diff,diff)));
    high=max(high,m.z+depth);
    if(m.z+depth>z){
     z=m.z+depth; arc=(run+t*len)/r;
     param=(float(h-1)+t)/3.;
     origin=b;v1=t0;v2=3.*(c-b)-2.*t0-t1;v3=2.*(b-c)+t0+t1;
     rad=r;cloth=abs(lane);
    }
   }
   run+=len;prev=now;
  }
  if(k==5||k==11){
   runner=max(runner,min(old,high));old=z;
   high=-6.;
  }
  a=b;b=c;c=d;
 }
}
void main(){
 vec2 uv=screen();float span=uCamMode==1?3.65:9.6;
 aa=span/uResolution.y;
 p=rot(.235)*uv*span+vec2(.01,.39);
 p+=.012*vec2(fb(p*21.)-.5,fb(p*22.+2.)-.5);
 p.x+=.135*sin(.82*p.y+.27*p.x)+.05*sin(1.12*p.x);
 p.y+=.15*cos(.94*p.x-.17*p.y);
 float phase=TAU*fract(uTime/3.);
 L=normalize(vec3(-.9*cos(phase-2.5),.55,.72+.31*sin(phase-2.5)));
 if(uLightMode==2)L=normalize(vec3(-1,.25,.13));
 if(uLightMode==3)L=normalize(vec3(.3,1,-.36));
 vec2 cell=floor(p/vec2(.93,.6512)+.5);
 for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++)stitch(cell+vec2(i,j),0.);
 if(abs(p.x)<2.94)for(int j=-2;j<=2;j++)for(int g=0;g<2;g++)for(int i=0;i<2;i++)
 stitch(vec2(float(i)-.5,floor(p.y/.74+.5)+float(j)),float(g*2-1));
 vec3 col=vec3(.022,.014,.008);
 if(z>-4.){
  refine();
  vec3 B=normalize(vec3(-T.y,T.x,0));
  float ang=asin(clamp(dot(B,N),-.999,.999));
  float variation=fb(vec2(arc*.82,ang*1.8))-.5;
  float twist=2.09*arc+3.*ang+variation*.62;
  float ply=cos(twist);
  float channel=smoothstep(.54,1.,-ply);
  vec3 around=cross(N,T);
  vec2 fibre=vec2(arc,ang+.39*arc+.098*sin(twist)+.027*sin(3.*arc)+variation*.081);
  float tuft=fb(fibre*vec2(2.,14.))-.5;
  float thin=noiseAt(fibre*vec2(6.,49.))-.5;
  float blend=1.-smoothstep(.011,.026,aa);
  float fleck=.65*tuft+.46*thin*blend+.32*(noiseAt(p*76.)-.5);
  fleck+=.34*(noiseAt(vec2(arc*3.,ang*27.+13.*arc))-.5);
  fleck+=.43*(noiseAt(fibre*vec2(21.,84.))-.5)*blend;
  vec3 n=normalize(N+(.39*sin(twist)*(1.-.68*ply)+.15*fleck)*(around+.72*T));
  float oc=(.137+.863*exp(-2.52*max(0.,peak-z)))*(.48+.52*smoothstep(0.,.28,z-runner));
  float sh=smoothstep(-.22,.24,z-castZ);
  vec3 dye=mix(vec3(.525,.416,.317),vec3(.663,.557,.436),cloth);
  float sheen=exp(-sq(dot(normalize(T-.43*around),normalize(L+vec3(0,0,1)))*3.1));
  float fold=.5+.5*cos(1.28*p.x-.23*p.y+.43*sin(p.y*.87));
  float lamp=1.02-.46*smoothstep(.16,.86,length(uv))+.17*(fold-.5);
  vec3 ambient=vec3(.91,.975,1.09)*(.125+.145*n.z);
  float scatter=sq(1.-clamp(N.z,0.,1.))*(.14+.24*sheen);
  float wrapped=max(.0,(dot(n,L)+.21)/1.21);
  vec3 key=vec3(1.03,1.,.935)*(.88+.28*sheen)*wrapped*sh;
  if(uLightMode==3){
   float through=exp(-1.85*max(0.,N.z))*(.27+.73*smoothstep(.0,1.,z-runner));
   scatter+=.66*through*(.46+.54*max(dot(L,n),0.));
   key+=vec3(1.,.75,.48)*.145*max(0.,n.y);
  }
  col=lamp*dye*(ambient+key+scatter)*oc*(.95-.23*channel+.67*fleck+.085*variation);
 }
 if(flyZ>z)col=mix(col,vec3(.72,.61,.49)*(.38+.41*lint+.22*L.z)*exp(-1.7*max(0.,peak-flyZ)),opacity*.34);
 if(uLightMode==1)col=vec3(dot(col,vec3(.299,.587,.114)));
 // ACES fit by Krzysztof Narkowicz.
 vec3 x=max(col*.69,.002);
 fragColor=vec4(pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),.001,1.),vec3(.454545)),1);
}
