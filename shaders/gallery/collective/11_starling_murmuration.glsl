#version 300 es
// 916  /  Starling murmuration  /  Collective Intelligence
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float TAU=6.283185307;
float sat(float x){return clamp(x,0.,1.);}
vec3 rand3(vec2 p){
 uvec3 v=uvec3(ivec3(p.xyx))*uvec3(3241619,2950751,956789);
 v+=v.yzx*1597334677u+v.zxy*3812015801u;
 v=(v^(v>>16))*2246822519u;
 return vec3(v^(v>>13))*(1./4294967296.);
}
float noise2(vec2 p){
 vec2 i=floor(p),a=p-i;a=a*a*(3.-2.*a);
 // Four lattice corners in parallel.
 uint x=uint(int(i.x))*1597334677u,y=uint(int(i.y))*3812015801u;
 uvec4 v=(x+y)+uvec4(0u,1597334677u,3812015801u,1114383182u);
 v=(v^(v>>16))*2246822519u;
 vec4 h=vec4(v^(v>>13))*(1./4294967296.);
 vec2 g=mix(h.xz,h.yw,a.x);
 return mix(g.x,g.y,a.y);
}
float fb(vec2 p){
 float f=0.,a=.5;
 for(int i=0;i<7;i++){
 f+=a*noise2(p);p=mat2(1.82,1.01,-1.01,1.82)*p+3.9;a*=.53;
 }return f;
}
vec3 sunset(vec2 p,float t,float px){
 vec2 sun=vec2(.344,-.19);
 float r=length(p-sun);
 float y=p.y+.28;
 vec3 top=vec3(.065,.133,.24),gold=vec3(1.65,.54,.185);
 if(uLightMode==2){top=vec3(.04,.057,.14);gold=vec3(2.,.255,.06);sun.x=-.46;r=length(p-sun);}
 if(uLightMode==3){sun=vec2(.12,.045);r=length(p-sun);gold*=1.8;}
 vec3 c=mix(gold,top,smoothstep(-.13,.69,y))+.32*vec3(1.,.53,.3)*exp(-3.*r);
 vec2 q=p*vec2(3.,11.)+vec2(.018*sin(t),.008*cos(t));
 float veil=noise2(q*.42)+.4*noise2(q*.85);
 float f=fb(q+veil*.75);
 float cirrus=fb(q*vec2(1.15,4.2)+veil*2.);
 c*=1.+.34*(cirrus-.52);
 c+=vec3(.46,.152,.05)*smoothstep(.46,.87,cirrus)*exp(-3.6*r);
 c=mix(c,vec3(.115,.105,.16),smoothstep(.39,.84,f)*.68);
 c+=vec3(1.,.58,.25)*(.29*exp(-10.*r)+.8*exp(-39.*r)+3.*(1.-smoothstep(.024-px,.024+px,r)));
 if(p.y<-.19){
 for(int i=0;i<5;i++){
 float z=float(i);
 float h=-.32-.046*z+.12*(fb(vec2(p.x*(3.+z),37.+13.*z))-.5)+.049*sin(p.x*(4.7+.85*z)+z*3.);
 h+=.0018*z*noise2(vec2(p.x*513.,z*17.));
 vec3 ridge=mix(vec3(.22,.11,.114),vec3(.008,.012,.028),smoothstep(-1.,4.,z));
 ridge*=.84+.23*noise2(vec2(p.x*12.+p.y*9.,p.y*32.)+z);
 ridge+=vec3(.52,.205,.08)*exp(-4.*r-.62*z+min(1.,(h-p.y)*14.));
 c=mix(c,ridge,smoothstep(-px,px,h-p.y));
 }}
 return c;
}
float flock(vec2 p,float t,float px){
 if(p.y<-.307 || p.y>.475)return 1.;
 float trans=1.,mass=0.;
 // Undo two horizontal shears and the traveling vertical deflection
 // to recover the material coordinates of each flight layer.
 float front=1.74+.83*sin(t)+1.28*uOpen;
 for(int i=0;i<15;i++){
 float k=float(i),z=(k-7.)/7.;
 float cell=.006+.00063*k+.024*max(0.,z*z*z*z*z);
 float phase=t-.72*z;
 float shear=.58*cos(t+.44*z);
 float x=p.x-.028*cos(phase)-.085*z-shear*(p.y-.065);
 float w=6.1*x-t+.58+z*front+.41*sin(4.*z-phase);
 float bend=11.*x+phase+2.5*z;
 float mid=.071+.119*sin(w)+.046*sin(bend)+.065*z*cos(phase)+.063*x+.018*sin(16.*x+4.*z-t);
 float y=p.y-mid;
 if(abs(y)>.203||abs(x)>.595)continue;
 float a=x-.22*y*sin(phase);
 float width=.074+.033*cos(9.*a+z*2.)+.018*sin(15.*a+4.*z)+.025*max(z,0.);
 if(abs(a)>.65||abs(y)>width+.067)continue;
 // Unresolved, distant birds deepen the optical thickness at the bank.
 float turn=.5+.5*cos(w-.75*z-.43);
 float core=sat(1.-4.8*a*a-y*y/(width*width));
 mass+=core*(.18+turn*turn*turn);
 float angle=k*2.4;
 vec2 d=vec2(cos(angle),sin(angle));
 mat2 basis=mat2(d,vec2(-d.y,d.x));
 // Small, advected crosscurrents break up lines in the sparse margins.
 vec2 drift=.0038*sin(vec2(55.*y+21.*a,63.*a-14.*y)+vec2(phase+k,k-t));
 vec2 uv=basis*(vec2(a,y)+drift)/cell;
 vec2 id=floor(uv);
 vec3 h=rand3(id+k*217.+71.);
 vec2 v=(uv-id-.5-(h.xy-.5)*.62)*basis;
 vec2 loc=vec2(a,y)-v*cell;
 float edge=1.-(loc.x*loc.x*4.52+loc.y*loc.y/(width*width))-.64*max(0.,z*z*z);
 float size=sat(.91+edge*2.25-h.z*1.32);
 if(size<.01||dot(v,v)>.095)continue;
 // Limit shear on projected wing spans and soften the cell boundary.
 float fade=1.-smoothstep(.029,.091,dot(v,v));
 v.x+=.22*v.y*sin(phase);
 v.y+=.73*v.x*(.726*cos(w)+.506*cos(bend)+.063+.288*cos(16.*x+4.*z-t));
 v.x+=.73*shear*v.y;
 float beat=sin(t*(21.+floor(h.y*4.))+h.x*TAU);
 float slope=-.64*cos(w)+.29*cos(bend)+.51*(h.y-.5);
 vec2 u=normalize(vec2(1.,slope));
 vec2 b=vec2(dot(v,u),dot(v,vec2(-u.y,u.x)));
 float s=.292*size;
 b/=s;
 // Flex the wrist independently of the primaries during recovery.
 float l=abs(b.y+.18*beat*b.x-.19*beat*(1.-turn));
 l/=.34+.57*turn+.17*beat;
 float wrist=max(0.,l-.39);
 float sweep=.21*l-1.22*wrist*wrist-.32*beat*l;
 float wing=max(l-1.,abs(b.x-sweep)-.208-.104*l+.32*l*l);
 float trunk=length((b-vec2(.033,0))*vec2(.41,1.))-.164;
 float tail=max(abs(b.x+.398)-.194,abs(b.y)-.064+.082*b.x);
 float bill=max(abs(b.x-.42)-.128,abs(b.y-.014)+.48*(b.x-.55));
 float body=min(min(trunk,tail),bill);
 float aa=px/cell/s;
 float cover=sat(.5-min(body,wing)/aa)*min(1.,.55/aa);
 trans*=1.-cover*fade*(.885+.074*z);
 }
 return trans*exp(-.115*mass);
}
// Project a shoulder, carpal joint and hand onto the image plane.
// The two wings share elevation but have opposite lateral components.
float airfoil(vec2 b,float side,float bank,float stroke,float lag,float yaw){
 float flap=.91*stroke,hand=flap-.58*lag;
 float armY=sin(flap+side*bank);
 float tipY=sin(hand+side*bank);
 vec2 wrist=vec2(.115+.12*lag+yaw*side,.067*side+.378*armY);
 vec2 tip=wrist+vec2(-.284+.164*lag+yaw*side,.565*tipY);
 vec2 base=vec2(.018,.056*side);
 vec2 arm=wrist-base;
 float f=sat(dot(b-base,arm)/max(.001,dot(arm,arm)));
 float d=length(b-base-f*arm)-mix(.175,.132,f)*(.52+.48*abs(armY));
 vec2 blade=tip-wrist;
 float g=sat(dot(b-wrist,blade)/max(.001,dot(blade,blade)));
 float chord=(1.-g*g)*(.078+.071*abs(tipY))*(1.-.044*cos(g*32.));
 return min(d,length(b-wrist-g*blade)-chord);
}
// Near stragglers wheel along the forward edge of the formation.
float closeFlight(vec2 p,float t,float px){
 vec2 center=vec2(.074+.158*sin(t+.28),.123+.088*cos(t-.55));
 vec2 v=p-center;
 float tilt=.24*cos(t+.54);
 v.y-=tilt*v.x;
 if(abs(v.y)>.158||abs(v.x)>.416)return 1.;
 float cell=.071;
 vec2 q=v/cell;
 vec2 start=floor(q-.5);
 float light=1.;
 for(int i=0;i<4;i++){
  vec2 id=start+vec2(i&1,i>>1);
  vec3 h=rand3(id+912.);
  float delay=.42*h.y+id.x*.21;
  vec2 wobble=vec2(.011*sin(t+delay),.009*cos(t*2.+delay));
  vec2 site=(id+.5+(h.xy-.5)*.81)*cell;
  float radius=dot(site*vec2(2.95,9.),site*vec2(2.95,9.));
  vec2 b=v-site-wobble;
  b.y+=tilt*b.x;
  float span=.021*(.6+.4*h.z)*sat(1.66-radius-.46*h.x);
  if(span<.002||dot(b,b)>1.44*span*span)continue;
  vec2 speed=vec2(.158*cos(t+.28)+.011*cos(t+delay),
    -.088*sin(t-.55)-.24*sin(t+.54)*(site.x+wobble.x)-.018*sin(2.*t+delay)+tilt*.011*cos(t+delay));
  vec2 u=speed*inversesqrt(.000001+dot(speed,speed));
  b=vec2(dot(b,u),dot(b,vec2(-u.y,u.x)))/span;
  float bank=.93+.59*cos(2.*t-delay-.58)+.13*(h.z-.5);
  float cycle=(20.+floor(h.x*5.))*t+TAU*h.z;
  float lag=cos(cycle),stroke=sin(cycle);
  float yaw=.14*sin(t+delay);
  float d=min(airfoil(b,1.,bank,stroke,lag,yaw),airfoil(b,-1.,bank,stroke,lag,yaw));
  float chest=length((b-vec2(.004,.0))*vec2(.477,1.))-.143;
  float head=length(b-vec2(.288,.014))-.093;
  float beak=max(abs(b.x-.417)-.095,abs(b.y-.019)+.215*(b.x-.512));
  float tail=max(abs(b.x+.371)-.144,abs(b.y+.054*b.x*lag)-.049+.104*b.x);
  float sd=min(d,min(min(chest,head),min(beak,tail)));
  float aa=px/span;
  float edge=sat(.5-sd/aa);
  float sheen=.016*sat(stroke+.18)*sat(1.-abs(b.y)*1.3);
  light*=1.-edge*(.961+.033*sat(-sd*17.)-sheen);
 }
 return light;
}
void main(){
 float t=TAU*(fract(uTime/3.)-.4);
 float scale=uCamMode==1?.4:1.;
 vec2 p=(gl_FragCoord.xy-.5*uResolution)/uResolution.y*scale;
 if(uCamMode==1)p+=vec2(.105,.18);
 float px=scale/uResolution.y;
 vec3 col=sunset(p,t,px);
 float tr=flock(p,t,px);
 col=mix(vec3(.005,.006,.012),col,tr*tr);
 col=mix(vec3(.003,.004,.008),col,closeFlight(p,t,px));
 col=col*(2.51*col+.03)/(col*(2.43*col+.59)+.14);
 col=sqrt(col)*(.996-.19*dot(p,p));
 col+=(rand3(gl_FragCoord.xy).y-.5)*.013;
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}
