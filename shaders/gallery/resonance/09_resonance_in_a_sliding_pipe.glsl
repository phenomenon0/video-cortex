#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float T=6.28318530718;

float g(float x){return exp(-x*x);}
// Dave Hoskins hash without sine, adapted
float hash(vec2 p){
 vec3 a=fract(p.xyx*vec3(.1031,.103,.0973));
 a+=dot(a,a.yzx+33.33);
 return fract((a.x+a.y)*a.z);
}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
vec2 p;
float pix,lit,back,t,b,grain;
vec3 c;
float depth=-10.;
const vec3 ice=vec3(.19,.73,1.),gold=vec3(1.,.44,.13);
const float tilt=.34;
void part(float lo,float hi,float r,float mat){
 if(abs(p.y)>r)return;
 float z=sqrt(r*r-p.y*p.y);
 float x=p.x-tilt*z;
 if(x>hi||x+2.*tilt*z<lo)return;
 float front=min(z,(p.x-lo)/tilt);
 if(front<=depth)return;
 float y=p.y/r;
 vec3 tint=mat==1.?vec3(1.,.51,.19):mat==2.?vec3(.58,.69,.77):vec3(.055,.048,.042);
 if(x<lo){
  vec2 q=vec2((p.x-lo)/tilt,p.y)/r;
  float d=length(q);
  if(lo>1.6&&d<.23)return;
  depth=front;
  float a=atan(q.y,q.x+.00001);
  float s=sin(2.*a+.6+lit);
  float brush=noise(vec2(d*210.,a*3.));
  float groove=g((d-.82)*85.)+.85*g((d-.94)*120.);
  c=tint*(.14+.46*(1.+s)*(.42+.32*brush)+.8*g((d-.97)*78.)+.72*g((d-.77)*95.)+.29*g((d-.89)*110.))*(1.-.88*groove);
  if(d<.75){
   c=vec3(.051,.042,.036)*(.65+.48*s+.46*brush);
   c+=ice*(.38+.42*back)*g((d-.72)*10.)*(1.-q.x)*(.45+.42*brush);
   c+=gold*(.18+.16*s)*g((d-.432)*110.);
   if(d<.42&&lo<1.6)c=tint*(.13+.19*(1.+s)+.36*brush)*smoothstep(.35,.41,d)+ice*(.14+.19*brush)*g(d*3.);
  }
  if(lo>1.6&&d<.42){
   c=tint*(.08+.45*(1.+s)+.29*brush)*smoothstep(.23,.30,d);
   c+=vec3(.39,.33,.23)*g((d-.274)*97.);
  }
  // Recessed slotted fasteners in the diaphragm retainer.
  float sector=floor(a*6./T+.5);
  float phi=sector*T/6.;
  vec2 offset=q-.577*vec2(cos(phi),sin(phi));
  float radius=length(offset);
  if(radius<.085){
   float angle=sector*4.2;
   float slot=dot(offset,vec2(cos(angle),sin(angle)));
   c*=smoothstep(.066,.085,radius);
   c+=vec3(.78,.75,.66)*(.32+.19*sin(offset.y*42.)+.32*brush)*smoothstep(.006,.014,abs(slot))*(1.-smoothstep(.044,.055,radius));
   c+=gold*g((radius-.078)*210.)*(.35+offset.y*4.);
  }
  c+=ice*(.14+.5*back)*g((d-.88)*15.)*(1.-q.x);
  c*=.87+.26*grain;
  return;
 }
 depth=front;
 float edge=min(x-lo,hi-x);
 float a=asin(y);
 vec2 uv=vec2(x-lo,a*r);
 float pat=noise(uv*21.)+.45*noise(uv*89.);
 float lathe=noise(uv*vec2(650.,8.));
 float h=a+.035*(lathe-.5)+.019*(pat-.7)+.29*exp(-edge*180.);
 float k=h-.57-.37*lit;
 float ref=.08+.4*g(k*3.)+2.4*g(k*18.)+.62*g((k-.11)*48.)+.36*g((h+.83)*8.)+1.4*g((h+1.3)*13.);
 if(lo< -2.||lo>1.6){
  vec2 cut=uv*vec2(125.,108.);
  float facet=sin(cut.x+cut.y)+sin(cut.x-cut.y);
  ref*=1.+smoothstep(.06,.08,edge)*(.32*facet-.16);
 }
 if(r==.122)ref*=.22+.78*smoothstep(0.,.24,min(x-b-.32,1.63-x));
 c=tint*ref*(.56+.36*pat+.32*lathe)*(1.-.52*back);
 c+=ice*(.13+back)*g((h-1.13)*6.);
 c*=1.-.75*exp(-edge*220.);
 c+=tint*(.06+ref)*g((edge-.006)*320.);
}
void main(){
 t=T*fract(uTime/3.);
 b=.16+1.12*(uOpen==0.?.5-.5*cos(t):clamp((uOpen-.01)/.99,0.,1.));
 lit=float(uLightMode==2);back=float(uLightMode==3);
 vec2 screen=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 pix=(uCamMode==1?1.04:2.60)/uResolution.y;
 p=mat2(.926,.3775,-.3775,.926)*screen*(pix*uResolution.y);
 if(uCamMode==1)p+=vec2(b-.255,.055);
 grain=hash(gl_FragCoord.xy);
 c=vec3(.009,.016,.022)+vec3(.026,.077,.09)*g((p.y-.55)*1.55)*(.3+noise(screen*5.)+back);
 for(int i=0;i<21;i++){
  float j=float(i);
  vec2 q=screen-vec2(hash(vec2(j,3.))*1.5-.75,hash(vec2(j,6.))-.5);
  float d=length(q)/(.007+.059*hash(vec2(j,11.)));
  c+=gold*(.02+.14*hash(vec2(j,4.)))*(1.-smoothstep(.65,1.2,d)+.24*g(d*.44));
 }
 float y=p.y;
 if(abs(y)<.47){
  float z=sqrt(.47*.47-y*y);
  float x=p.x-tilt*z;
  c*=.13;
  c+=ice*(.021+.095*g((abs(y)-.395)*52.));
  // Internal reflections at the sliding seal and glass wall.
  c+=gold*(.18*g((p.x-b-.095+tilt*z)*17.)+.25*g((p.x-b-.095-tilt*z)*12.));
  c+=ice*.08*g((abs(y)-.416)*125.);
  part(b,3.,.122,2.);
  part(b+.21,b+.313,.204,1.);
  part(b+.12,b+.255,.35,2.);
  part(b,b+.21,.433,1.);
  part(b+.055,b+.102,.439,0.);
  part(b+.137,b+.166,.439,0.);
  // Rigid ends. Nearest cavity mode with a damped, phase-lagged drive.
  // Half wavelength fixed by the drive and sound speed.
  if(abs(y)<.41 && p.x<b+.14 && p.x> -1.62){
   float L=b+1.48;
   float order=L/.442175;
   float n=floor(order+.5);
   float detune=(order-n)*7.;
   float gain=1./(1.+detune*detune);
   gain*=1.-smoothstep(.38,.5,abs(order-n));
   float drive=gain*(cos(5.*t)+detune*sin(5.*t));
   float k=.5*T*n/L;
   vec3 field=vec3(0.);
   // Depth samples through a softly illuminated volume of suspended tracers, back to front.
   for(int i=0;i<7;i++){
    float f=float(i);
    float slice=(f-3.)*.079;
    float radial=y*y+slice*slice;
    if(radial>.16)continue;
    float axial=p.x-tilt*slice;
    if(axial>b||axial< -1.48)continue;
    float q=axial+1.48;
    // Invert x=X-A sin(kX)/k for the advected material coordinate.
    float A=.65*drive;
    float X=k*q;
    float m=X+A*sin(X);
    m-=(m-A*sin(m)-X)/(1.-A*cos(m));
    m-=(m-A*sin(m)-X)/(1.-A*cos(m));
    float pressure=cos(m);
    float compression=1./(1.-A*pressure);
    float sheet=abs(fract(m/k*14.)-.5);
    float band=g(sheet/(.052+pix*9.*compression));
    float scatter=hash(floor(vec2(m/k*253.,y*208.))+f*31.);
    float speck=smoothstep(.93,1.,scatter);
    float hot=mix(.42,pressure*pressure,gain);
    float radiance=(.008+.113*band+.42*speck)*compression*(.017+gain*(.12+1.52*hot*hot));
    float light=(1.-smoothstep(.053,.16,radial))*(f==3.?2.4:.74);
    vec3 hue=mix(vec3(.105,.44,1.),vec3(.37,1.,.79),smoothstep(-.38,.48,A*pressure));
    field+=hue*radiance*light;
   }
   float peak=cos(k*(p.x+1.48));
   field+=ice*.13*gain*g(y*4.2)*peak*peak*smoothstep(0.,.1,b-p.x);
   c+=field*(uLightMode==1?.27:1.);
  }
  float a=asin(y/.47);
  float v=a+.003*noise(vec2(x*6.,a*57.));
  float smudge=noise(vec2(x*14.,a*8.))*noise(vec2(x*92.,a*33.));
  c+=vec3(.72,.84,1.)*(.026*smudge+.22*g((v-.69)*22.)*smudge+.2*g((v+1.32)*8.)*smudge);
  c+=gold*.26*g((x-b-.108)*14.)*g((abs(v)-1.24)*10.);
  float k=v-.88-.22*lit;
  c+=vec3(.71,.88,1.)*(.058*g(k*5.)+.61*g(k*76.)+.19*g((k+.09)*134.)+.47*g((v+1.05)*65.)+.42*g((abs(v)-1.37)*26.))*(.6+.4*sin(x*2.+.5)+back);
 }
 part(-3.,-1.46,.535,1.);
 part(-1.62,-1.55,.55,2.);
 part(-1.49,-1.43,.507,1.);
 part(1.63,3.,.538,1.);
 part(1.68,1.74,.552,2.);
 c=max(c,vec3(.006));
 c*=1.-.62*dot(screen,screen);
 // Narkowicz ACES approximation
 c=clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
 c=sqrt(c)+.023*(grain-.5);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
