#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-21-horsetail-whorled-joints
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic tonemapping curve adapted from Krzysztof Narkowicz (CC0 / MIT).
// SDF primitives (capsule, cylinder), smooth min/max, tetrahedral normals, and
// clearance-to-travel soft shadows adapted from Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;
uniform vec2  uResolution;
uniform float uTime;
uniform float uOpen;
uniform int   uLightMode;
uniform int   uCamMode;
out vec4 fragColor;
const float TAU = 6.28318530718;
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
// Field horsetail in a wet thicket. Orthographic camera, +Z toward eye.
float phase,px,op;
vec3 L;
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float spine(float y){
 float h=y+1.25;
 return -.235*y+.029*h*h*(sin(phase-.84*y)+.22*sin(2.*phase-y));
}
float node(int i){return i==0?-.71:i==1?0.:i==2?.607+.19*op:1.09+.19*op;}
float radius(float y){return .057-.009*y;}
vec3 bank(vec2 p){
 float f=noise2(p*2.7)+.6*noise2(p*6.3)+.24*noise2(p*16.);
 float light=sat(.53-p.x*.6+p.y*.28);
 vec3 c=mix(vec3(.006,.019,.02),vec3(.093,.128,.07),sq(sat(f*.76))*light);
 for(int i=0;i<64;i++){
  float id=float(i);
  vec2 a=vec2(hash11(id+44.),hash11(id+83.))*2.6-1.3;
  float r=.013+.086*hash11(id+5.);
  c+=vec3(.23,.21,.105)*light*light*hash11(id+2.)*(1.-smoothstep(.48,1.32,length(p-a)/r));
 }
 for(int i=0;i<13;i++){
  float id=float(i)+24.;
  float d=p.x-(hash11(id)*2.8-1.4)+p.y*(hash11(id+32.)-.54)+.03*sin(p.y*2.+id+phase);
  c=mix(c,vec3(.036,.085,.035)*(.5+hash11(id+3.)),.52*exp(-sq(d/.057)));
 }
 // Defocused neighboring stems, emerging from below the frame
 for(int k=0;k<3;k++){
  float j=float(k);
  float x=p.x-(k==0?-.63:k==1?.67:-.99)+(.16-.12*j)*p.y+.032*sin(phase-p.y+j);
  float y=p.y+.28*j;
  float blur=.029+.014*j;
  c=mix(c,vec3(.022,.058,.023)+.012*sin(59.*x),.86*(1.-smoothstep(.005,.043+blur,abs(x))));
  for(int h=0;h<3;h++){
   float q=y+.72-.57*float(h);
   for(int b=0;b<7;b++){
    float a=6.28*(float(b)+.34*float(h)+.23*j)/7.;
    float t=clamp(q*1.55,0.,1.);
    vec2 v=vec2(cos(a)*.73,.41+.25*t+.14*sin(a*3.));
    float s=sat(dot(vec2(x,q),v)/dot(v,v));
    float d=length(vec2(x,q)-s*v);
    c=mix(c,vec3(.072,.139,.027)*(.45+.44*sin(a)),.39*exp(-sq(d/blur))*(1.-s*.74));
   }
  }
 }
 return c;
}
// Signed section through the fluted culm, sheath and nodal diaphragm.
float culm(vec3 p,out vec4 m){
 float y=p.y;
 vec2 q=p.xz-vec2(spine(y),0);
 float r=length(q),a=atan(q.y,q.x+1.e-8);
 float dy=y-node(0),id=0.;
 for(int i=1;i<4;i++)if(abs(y-node(i)-.05)<abs(dy-.05)){dy=y-node(i);id=float(i);}
 float R=radius(y);
 float sector=a*14./TAU+.5*(id-1.+smoothstep(-.008,.012,dy))+.043*sin(14.*y);
 float rib=cos(TAU*sector);
 float socket=op*smoothstep(.075,.09,y)*(1.-smoothstep(.102+.19*op,.112+.19*op,y));
 float skin=r-R*(1.+.045*rib-.12*socket-.065*exp(-sq((dy+.022)/.019)));
 sector+=.5*(1.-smoothstep(-.008,.012,dy));
 float seed=hash11(mod(floor(sector+.5),14.)+id*31.);
 float tooth=(dy-.079)/(.05+.055*seed);
 float side=fract(sector+.5)-.5;
 float edge=abs(side+.073*sin(dy*83.+seed*9.)*sat(tooth))*2.+max(0.,tooth)*1.02;
 float shell=r-R*(1.06+.13*smoothstep(0.,.08,dy)+.047*rib+.24*sq(sat(tooth))*seed);
 float leaf=max(max(shell,-shell-mix(.012,.00052,smoothstep(-.34,.98,tooth))),max(-dy-.003,(edge-1.)*.014));
 leaf=min(leaf,max(length(vec2(r-R*.933,dy+.003))-.014,-.013));
 float d=min(leaf,skin);
 m=vec4(leaf<skin?1.:socket*3.,rib,tooth,edge);
 if(op>.001){
  float cavity=.47*R-r;
  float da=(fract(sector)-.5)*TAU/14.;
  float canal=.088*R-length(vec2(r-.694*R,da*r));
  float hollow=min(max(cavity,canal),abs(dy)-.009);
  float cut=min(.067+.29*op-abs(y-.085),q.y-R*(1.47-1.68*op));
  if(max(cut,hollow)>d)m.x=cut>hollow?4.:5.;
  d=max(d,max(cut,hollow));
 }
 return d;
}
float field(vec3 p){vec4 m;return culm(p,m);}
vec3 stemColor(vec3 p,vec4 m){
 vec2 k=vec2(1,-1);
 float e=.00032;
 vec3 n=normalize(k.xyy*field(p+k.xyy*e)+k.yyx*field(p+k.yyx*e)+k.yxy*field(p+k.yxy*e)+k.xxx*field(p+k.xxx*e));
 vec2 uv=vec2(atan(p.z,p.x-spine(p.y)+1.e-8),p.y);
 float fibre=noise2(uv*vec2(76.,38.)),grain=noise2(uv*vec2(140.,540.));
 float ridge=sat(.46+.45*m.y+.24*(fibre-.5));
 vec3 al=mix(vec3(.023,.074,.02),vec3(.133,.246,.051),ridge);
 if(m.x==1.){
  float dry=smoothstep(-.39,.24,m.z+fibre*.25);
  al=mix(al*.68,vec3(.036,.013,.006)*(.4+fibre),dry);
  al=mix(al,vec3(.45,.32,.16),smoothstep(.81,1.,m.w+.14*grain-.047*fibre)*dry);
 }
 if(m.x>2.)al=m.x>4.5?vec3(.055,.054,.012):vec3(.53,.57,.24);
 float sh=1.;
 for(int i=1;i<=14;i++){
  float t=.002*float(i*i);
  sh=min(sh,sat(10.*field(p+n*.001+L*t)/t));
 }
 float spec=pow(max(0.,dot(n,normalize(L+vec3(0,0,1)))),28.);
 float y=p.y-node(0);
 for(int j=1;j<4;j++)if(abs(p.y-node(j))<abs(y))y=p.y-node(j);
 float crown=1.-.39*exp(-sq((y-.006)/.057));
 // Contact darkening on the nodal ring beneath each branch socket.
 if(abs(y)<.063){
  int k=0;
  for(int i=1;i<4;i++)if(abs(p.y-node(i))<.063)k=i;
  float contact=1.;
  for(int b=0;b<11;b++){
   float id=float(k*17+b)+5.;
   float a=TAU*(float(b)+.32*float(k)+.15*hash11(id))/11.;
   vec3 root=vec3(spine(node(k)-.009),node(k)-.009,0.);
   vec3 dir=vec3(cos(a),0,sin(a));
   if(k==1 && op>.001 && dir.z>1.47-1.68*op)continue;
   float ang=.19+.34*hash11(id+25.)+.065*float(k);
   vec3 u=dir*cos(ang)+vec3(0,sin(ang),0);
   vec3 delta=p-root-.62*radius(root.y)*dir;
   contact=min(contact,length(delta-u*max(0.,dot(delta,u))));
  }
  crown*=.38+.62*smoothstep(.007,.024,contact);
 }
 float fleck=smoothstep(.65,.9,grain)*ridge;
 al*=.73+.28*noise2(uv*vec2(13.,27.))+.31*fleck;
 return crown*(.72+.34*fibre+.24*grain)*(al*(vec3(.37,.41,.43)+sh*2.7*max(0.,dot(n,L)))+.19*spec*sh+al*.33*sq(1.-sat(n.z)));
}
void whorl(vec2 p,int i,inout float depth,inout vec3 col){
 float y=node(i)-.009;
 if(p.y<y-.27 || p.y>y+1.24)return;
 vec3 root=vec3(spine(y),y,0.);
 float R=radius(y);
 for(int b=0;b<11;b++){
  float id=float(i*17+b)+5.;
  float a=TAU*(float(b)+.32*float(i)+.15*hash11(id))/11.;
  vec3 dir=vec3(cos(a),0,sin(a));
  // Remove the viewer-facing laterals with the dissected half of the node.
  if(i==1 && op>.001 && dir.z>1.47-1.68*op)continue;
  float len=(.832+.31*hash11(id+83.))*(1.-.087*float(i));
  float angle=.19+.34*hash11(id+25.)+.065*float(i);
  float bend=.29+.59*hash11(id+75.);
  float lean=(spine(y+.01)-spine(y-.01))*50.;
  mat2 turn=mat2(1.,-lean,lean,1.)*inversesqrt(1.+lean*lean);
  vec3 start=root+dir*.62*R;
  vec3 prev=start;
  float best=10.,s=0.,side=0.,z=0.;
  vec3 axis=dir;
  for(int j=1;j<=9;j++){
   float t=float(j)/9.;
   float wave=sin(phase-y-.98*t+.24*cos(a));
   float ang=angle+.5*t*bend+.079*t*wave*cos(a);
   vec3 pt=start+len*t*(1.-sq(t*bend)/24.)*(dir*cos(ang)+vec3(0,sin(ang),0));
   pt.xy=start.xy+turn*(pt.xy-start.xy);
   pt.x+=len*t*t*(.06*wave+.15*(hash11(id+17.)-.5));
   vec3 v=pt-prev;
   float h=sat(dot(p-prev.xy,v.xy)/max(dot(v.xy,v.xy),1.e-9));
   vec2 off=p-prev.xy-h*v.xy;
   float d=dot(off,off);
   if(d<best){
    best=d;axis=normalize(v);side=dot(off,normalize(vec2(-v.y,v.x)));
    z=prev.z+h*v.z;s=(float(j-1)+h)/9.;
   }
   prev=pt;
  }
  float joint=fract(s*(4.4+hash11(id))+.11+.058*sin(s*15.+id)+.018*cos(4.*asin(clamp(side/.011,-1.,1.))+a));
  float band=smoothstep(.85,.98,joint)*(1.-smoothstep(.978,1.,joint));
  float r=(.009+.0025*hash11(id+21.))*(1.-.64*s)*(1.+.14*band)*(1.-.91*smoothstep(.91,1.,s));
  float blur=.55*px+.007*sq(z)*(.57+float(uCamMode));
  float cov=(1.-smoothstep(r-blur,r+blur,sqrt(best)))*min(1.,r/blur);
  if(cov<=0.)continue;
  float u=clamp(side/r,-1.,1.);
  vec3 perp=normalize(vec3(-axis.y,axis.x,0.));
  vec3 n=u*perp+sqrt(max(0.,1.-u*u))*cross(axis,perp);
  z+=r*sqrt(max(0.,1.-u*u))/max(.24,length(axis.xy));
  if(s<.0001)continue;
  if(i==1 && op>.001 && abs(p.y-.085)<.067+.29*op && z>radius(p.y)*(1.47-1.68*op) && abs(p.x-spine(p.y))<radius(p.y))continue;
  if(z<depth)continue;
  depth=z;
  float ribs=.5+.5*cos(4.*asin(u)+a);
  vec3 al=mix(vec3(.016,.081,.015),vec3(.185,.308,.034),.43*ribs+.5*s+.16*hash11(id+65.));
  float flake=noise2(vec2(u*7.+id,s*287.));
  float fibre=noise2(vec2(u*16.+id,s*59.));
  al*=.69+.35*flake+.25*fibre;
  al=mix(al,vec3(.051,.023,.007)*(.4+fibre),band);
  al=mix(al,vec3(.43,.43,.11),.41*exp(-sq((joint-.033)/.043)));
  float ao=.16+.84*smoothstep(.017,.145,s);
  float shade=smoothstep(.043,.089,length(vec2(p.x-spine(p.y),z)+L.xz*max(0.,-dot(vec2(p.x-spine(p.y),z),L.xz)/dot(L.xz,L.xz))));
  // Diffuse gap light from the canopy.
  float sun=sat(.22+.86*dot(n,L));
  vec3 c=al*(vec3(.29,.36,.34)+shade*(sun*2.56+.25+.45*sq(1.-n.z)))*ao;
  c+=.097*(.6+flake)*ao*shade*pow(max(0.,dot(n,normalize(L+vec3(0,0,1)))),24.);
  float dapple=noise2(vec2(s*4.+id,1.));
  c*=.61+.65*dapple;
  c+=vec3(.34,.21,.052)*ao*shade*sq(sat(-L.z))*sat(1.-.7*n.z);
  col=mix(col,c,cov);
 }
}
vec3 samplePlant(vec2 pos){
 phase=TAU*fract(uTime/3.);
 op=sat(uOpen);
 float zoom=uCamMode==1?.49:1.87;
 px=zoom/uResolution.y;
 vec2 uv=(pos-.5*uResolution)/uResolution.y;
 vec2 p=uv*zoom+(uCamMode==1?vec2(spine(.06),.061+.07*op):vec2(-.15,.011));
 L=normalize(uLightMode==3?vec3(-.22,.36,-1):uLightMode==2?vec3(1,.13,.025):vec3(-.78,.58,-.08));
 vec3 c=bank(p*.86);
 float depth=-3.;
 if(abs(p.x-spine(p.y))<.106){
  float z=.11;
  vec4 m;
  for(int i=0;i<115;i++){
   float d=culm(vec3(p,z),m);
   if(d<.00009){depth=z;c=stemColor(vec3(p,z),m);break;}
   z-=.55*d;
   if(z<-.11)break;
  }
 }
 for(int i=0;i<4;i++)whorl(p,i,depth,c);
 c=pow(acesToneMap(c*(1.15-.49*dot(uv,uv))),vec3(.45455));
 if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
 return c;
}
void main(){
 vec2 p=gl_FragCoord.xy;
 vec3 col=samplePlant(p+vec2(-.3,-.19));
 col+=samplePlant(p+vec2(.29,-.22));
 col+=samplePlant(p+vec2(.025,.34));
 fragColor=vec4(col/3.,1.);
}
