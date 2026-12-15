#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;

// Nocturne, 975. World Y up, origin at the foot of the glass.
const float pitch=.328, cs=.94467772, base=1.79, H=2.30, top=base+H;
const vec3 eyeRay=vec3(0,-pitch,-cs);
const vec3 amber=vec3(1.,.632,.337), sky=vec3(.70,.88,1.);
float px, power, shift;
mat2 strain;
float sq(float x){return x*x;}
float g(float x){return exp2(-x*x);}
float band(float x,float a,float b){return 1.-smoothstep(a,a+b,abs(x));}
float hash(vec2 uv){
 uvec2 n=uvec2(ivec2(uv));
 uint a=n.x*1597334677u+n.y*3812015801u;
 a=(a^(a>>16))*2246822519u;
 return float(a^(a>>13))*2.32830644e-10;
}
float noise(vec2 x){
 vec2 p=floor(x),a=x-p;
 a=a*a*(3.-2.*a);
 return mix(mix(hash(p),hash(p+vec2(1,0)),a.x),mix(hash(p+vec2(0,1)),hash(p+1.),a.x),a.y);
}
float fres(float mu){
 float a=clamp(1.-mu,0.,1.);
 return .044+.956*a*a*a*a*a;
}
// The rear wall, shade of the window casing, and daylight from a tall casement.
vec3 plaster(vec2 p,float blur){
 float x=p.x+.038*p.y;
 float a=smoothstep(-2.2,-.4,x-.34*p.y+.58);
 vec3 c=mix(vec3(.24,.195,.149),vec3(.045,.032,.022),a);
 c*=.48+.52*smoothstep(-.9,3.9,p.y);
 float stripe=x+.15*p.y;
 c+=vec3(.77,.82,.85)*.13*g((x+.49-.31*p.y)*1.68)*g((p.y-.19)*.61);
 c+=amber*.075*g((stripe+.89)*1.3);
 c*=1.-.5*smoothstep(1.40-blur,1.56+blur,x);
 c+=amber*.034*g((x-1.58)*6.)+.012*sky*g((x-2.78)*4.);
 c*=1.-.69*band(x+2.19,.125,blur+.07);
 float daylight=1.-smoothstep(-2.82-blur,-2.30+blur,x);
 float mullion=.85*band(x+3.15,.056,.13+blur)+.55*band(p.y-.59,.064,.17+blur);
 c+=sky*daylight*(.19+.43*smoothstep(-1.41,1.75,p.y))*(1.-.65*mullion);
 c*=.95+.05*sin(5.6*x+1.08*p.y);
 if(uLightMode==3)c+=sky*.89*g((x+.27)*.82);
 return c;
}
vec3 room(vec3 p,vec3 d){
 // Finite rectangular windows in the side walls of the room
 vec3 c=vec3(.012,.011,.011)+.028*sky*smoothstep(-.08,.94,d.y);
 float t=(5.-sign(d.x)*p.x)/max(.015,abs(d.x));
 vec2 q=p.zy+d.zy*t;
 float right=step(0.,d.x);
 float x=q.x+(right>.5?-1.55:1.34)+shift;
 float w=mix(1.82,1.03,right);
 float v=band(q.y-3.55,3.16,.14);
 float frame=(1.-.93*band(x+.22,.105,.074))*(1.-.95*band(q.y-4.83,.075,.055));
 float lattice=.76+.24*sin(.62*q.y+1.6*q.x)+.036*sin(4.*q.y+3.1*q.x);
 float box=band(x,w,.092)*v*lattice;
 float sheen=band(x,w+.19,.047)*band(q.y-3.55,3.36,.05);
 c+=mix(sky*power,amber*3.8,right)*(.047*sheen+box*frame*(.35+.72*smoothstep(.1,5.,q.y)));
 c+=amber*.27*band(q.x-2.1,1.7,.1)*v*(1.-right);
 if(d.z<-.09){
  vec2 uv=p.xy+d.xy*((-7.-p.z)/d.z);
  c=mix(c,plaster(uv,.045),1.-smoothstep(4.94,5.01,abs(uv.x)));
 }
 if(d.y<-.04){
  vec2 floorP=p.xz-d.xz*p.y/d.y;
  float floorMask=smoothstep(-4.05,-3.66,floorP.y)*(1.-smoothstep(4.9,5.,abs(floorP.x)));
  c=mix(c,amber*.022+sky*.14*g((floorP.x+2.9)*.74),floorMask);
 }
 c+=amber*1.06*band(q.x+5.51,.32,.081)*band(q.y-2.24,1.88,.15)*right;
 c+=sky*.21*g((d.z-.8)*6.)*g((d.y-.26)*3.);
 return c;
}
// Figured walnut. Long pores run nearly parallel to the front edge.
vec3 desk(vec2 uv){
 float r=length(uv);
 vec2 p=mat2(.982,.189,-.189,.982)*uv;
 float n=noise(p*vec2(.8,2.5));
 p.y+=.087*n+.023*noise(p*vec2(1.3,8.))+.036*sin(2.*p.x+p.y);
 float grain=.47*noise(p*vec2(2.,36.))+.34*noise(p*vec2(9.,123.))+.19*noise(p*vec2(29.,225.));
 float pore=smoothstep(.66,.95,noise(p*vec2(16.,98.)));
 float focus=1.-smoothstep(.86,3.94,abs(uv.y));
 grain=mix(.48,grain,.22+.78*focus);
 pore*=focus;
 float light=g((uv.x+2.35+.44*uv.y)*.72);
 vec3 c=vec3(.065,.032,.018)*(.32+n)*(.34+1.13*grain)*(1.-.64*pore);
 c+=sky*(.008+.17*light)*(.42+.68*grain);
 c+=amber*.093*g((uv.x-2.1)*1.3)*(.6+grain);
 c*=.54+.46*smoothstep(-3.5,1.5,uv.y);
 // transmitted shadow, focused light and the underside's annular contact
 c*=1.-.52*g((uv.y-.26*uv.x)*1.45)*g((uv.x-.53)*.72);
 c*=.47+.53*smoothstep(.73,.94,r);
 c*=1.-.75*g((r-.773)*33.);
 float arc=length((uv-vec2(.46,.075))*vec2(.75,1.2));
 c+=amber*(.42*g((arc-.70)*32.)+.13*g((arc-.67)*9.))*g((uv.y-.14)*3.)*smoothstep(.7,1.02,uv.x)*grain;
 c+=sky*.14*g((r-.846)*62.)*g((uv.x+.56)*5.)*grain;
 // Diffuse mirror of the stem
 c+=sky*.047*g((uv.x+.025)*22.)*smoothstep(.77,1.,uv.y)*g((uv.y-.72)*.68);
 return c;
}
vec3 support(vec2 p,vec3 c){
 float y=p.y/cs;
 float r=.051+.186*exp2(min(0.,(y-base+.031)*23.))+.135*exp2(min(0.,(.128-y)*19.));
 float u=p.x/r;
 if(abs(p.x)<r+px&&y>.008&&y<base+.081){
  float a=clamp(u,-1.,1.);
  vec3 n=normalize(vec3(a,clamp((.051-r)*15.*sign(y-.8),-1.,1.),sqrt(max(0.,1.-a*a))));
  vec3 pos=vec3(p.x,y,r*n.z);
  vec3 rd=refract(eyeRay,n,.66);
  vec3 back=normalize(vec3(a+rd.x*1.8,n.y,-sqrt(max(.001,1.-sq(a+rd.x*1.8)))));
  vec3 outRay=refract(rd,-back,1.515);
  float f=fres(abs(dot(n,eyeRay)));
  vec3 st=room(pos,outRay)*(.89-f)+room(pos,reflect(eyeRay,n))*f;
  st+=sky*(.42*g((a+.64)*14.)+.098*g((a-.13)*18.))+amber*.24*g((a-.79)*13.);
  float join=.106-.057*sqrt(max(0.,1.-a*a));
  float fillet=smoothstep(join-.039,join+.041,y);
  st+=sky*.29*g((y-join-.037)*57.)*g((a+.63)*3.);
  c=mix(c,st,band(p.x,r-px*.47,px)*fillet);
 }
 return c;
}
vec3 foot(vec2 p,vec3 c){
 vec2 uv=vec2(p.x,(.048*cs-p.y)/pitch);
 float r=length(uv);
 if(r>.86)return c;
 vec2 radial=uv/max(.00001,r);
 float slope=.069+.44*g(r*4.)+.055*g((r-.532)*7.)+.89*smoothstep(.739,.818,r);
 vec3 n=normalize(vec3(slope*radial.x,1.,slope*radial.y));
 vec3 pos=vec3(uv.x,.048,uv.y);
 vec3 ray=refract(eyeRay,n,.66);
 float f=fres(max(0.,-dot(eyeRay,n)));
 vec3 reflected=room(pos,reflect(eyeRay,n));
 vec3 glass=desk(uv+ray.xz*(.06+.07*g(r*3.)))*(.82-.57*f)+reflected*f;
 float az=radial.x;
 vec3 edge=mix(sky,amber,smoothstep(-.4,.71,az));
 float shine=.12+.84*g((az+.78)*5.)+.35*g((az-.86)*7.);
 glass+=edge*shine*(.44*g((r-.766)*95.)+.24*g((r-.21)*46.)+.17*g((r-.113)*67.));
 glass+=edge*(.52*g((r-.728)*146.)+.31*g((r-.812)*89.))*(.19+.84*sq(az));
 glass+=sky*.39*g((r-.193)*63.)*g((az+.73)*6.);
 glass+=sky*.12*g((r-.52)*6.)*g((az+.74)*6.);
 float aa=px*length(radial*vec2(1.,1./pitch));
 c=mix(c,glass,band(r,.81-aa*.5,aa+.00001));
 return c;
}
// F = horizontal quadratic form - cubic radius squared.
// The inside is an inset with additional glass in the heel.
float profile(float y){return y*(2.38+y*(-1.55+.278*y));}
float slope(float y){return 2.38+y*(-3.10+.834*y);}
vec3 grad(vec3 p,float inside){
 float y=p.y-base;
 vec2 k=strain*p.xz;
 vec2 h=2.*(p.xz+k*y);
 return vec3(h.x,dot(k,p.xz)-slope(y)-inside*.135*sq(1.-y/H),h.y);
}
// Expand the ray polynomial about the closest point. Factor its cubic
// remainder into a pair of corrected quadratic roots.
vec2 roots(vec3 p,vec3 v,float inside,out float disc){
 float y=p.y-base;
 vec2 k=strain*p.xz,l=strain*v.xz;
 float A=dot(p.xz,p.xz+y*k)-profile(y)+inside*(.034+.1035*sq(1.-y/H)*(1.-y/H));
 float B=dot(grad(p,inside),v);
 float C=dot(v.xz,v.xz+y*l)+2.*v.y*dot(k,v.xz)+sq(v.y)*(1.55-.834*y+inside*.135/H*(1.-y/H));
 float D=v.y*(dot(v.xz,l)-sq(v.y)*(.278+inside*.045/(H*H)));
 float mid=-B/max(.14,C+sqrt(max(.0,C*C-3.*B*D)));
 float a=A+mid*(B+mid*(C+mid*D));
 float b=max(.18,C+3.*D*mid);
 disc=-a;
 vec2 m=vec2(-1,1)*sqrt(max(0.,-a));
 vec2 z=m*inversesqrt(b);
 z=m*inversesqrt(max(vec2(.12),b+D*z));
 z=m*inversesqrt(max(vec2(.12),b+D*z));
 return mid+z;
}
vec3 pane(vec3 p,vec3 n,vec3 v,float inside,out vec3 trans,out vec3 next){
 float mu=clamp(-dot(n,v),0.,1.);
 vec3 rd=refract(v,n,.658);
 float y=1.-(p.y-base)/H;
 float depth=(.034+.1035*y*y*y)/max(.6,length(grad(p,inside)));
 vec3 exitP=p+rd*(depth/max(.5,-dot(rd,n)));
 vec3 endN=normalize(grad(exitP,1.-inside))*(1.-2.*inside);
 next=refract(rd,endN,1.52);
 float f=fres(mu);
 if(dot(next,next)<.2){next=v;f=.99;}
 trans=vec3(.976,.993,.991)*sq(1.-f);
 // Very shallow tooling striae distort the reflected casement.
 vec2 wave=.00082*sin(39.*p.xy+13.*p.z)+.00035*sin(83.*p.yx+11.*p.z);
 vec3 key=room(p,reflect(v,normalize(n+vec3(wave,0))));
 vec3 ghost=room(p,reflect(v,endN));
 return f*(key+sq(1.-f)*ghost);
}
vec3 bowl(vec2 uv,vec3 bg){
 vec3 origin=vec3(uv.x,uv.y/cs,0);
 float disc,inner;
 vec2 t=roots(origin,eyeRay,0.,disc);
 vec2 inn=roots(origin,eyeRay,1.,inner);
 vec3 nearP=origin+eyeRay*t.x;
 vec3 farP=origin+eyeRay*inn.y;
 float aa=px*2.1;
 vec3 c=bg;
 if(disc>-aa&&farP.y<top+.04){
  vec3 ray=eyeRay,through=vec3(1.),reflection=vec3(0);
  if(nearP.y<=top){
   reflection=pane(nearP,normalize(grad(nearP,0.)),eyeRay,0.,through,ray);
   vec3 start=nearP-ray*(nearP.z/min(-.15,ray.z));
   float d2;
   float rear=roots(start,ray,1.,d2).y;
   farP=start+ray*rear;
  }
  vec3 rearT,rearRay;
  vec3 rearLight=pane(farP,-normalize(grad(farP,1.)),ray,1.,rearT,rearRay);
  vec3 transmitted=rearLight+rearT*room(farP,rearRay);
  vec3 heavy=vec3(.016,.018,.019)+.13*reflection;
  float height=uv.y-1.637-.399*sq(uv.x);
  // A fan of light where the convex bottom thickens into the stem
  float wedge=uv.x/(.075+1.63*max(height,0.));
  vec3 pool=mix(sky,amber,smoothstep(-.04,.21,uv.x));
  heavy+=pool*(.024+.21*g((abs(wedge)-.71)*5.)+.47*g((abs(wedge)-1.44)*6.))*g(height*7.);
  heavy+=pool*(.22*g((inner+.043)*114.)+.06*g((inner+.084)*143.))*(.13+g((uv.x+.21)*5.)+.75*g((uv.x-.28)*7.));
  float solid=1.-smoothstep(-aa,aa,inner);
  float contact=length(vec2(uv.x,(uv.y-1.708)*2.76));
  float bead=.41*g((contact-.133)*68.)+.145*g((contact-.198)*52.);
  heavy+=pool*bead*(.15+.83*g((uv.x+.068)*26.)+.34*g((uv.x-.088)*31.));
  vec3 lit=reflection+through*transmitted;
  lit=mix(lit,reflection*.54+heavy,solid*.85);
  lit+=pool*bead*.24;
  c=mix(bg,lit,smoothstep(-aa,aa,disc)*step(farP.y,top+.006));
 }
 // Rounded mouth, measured perpendicular to the projected intersection.
 vec2 k=vec2(uv.x,(top*cs-uv.y)/pitch);
 vec2 h=k+H*(strain*k);
 vec2 normal=h*vec2(1.,-1./pitch);
 float distanceToLip=(dot(k,h)-profile(H)+.017)*.5/max(.01,length(normal));
 if(abs(distanceToLip)<.04){
  float w=.012;
  float x=distanceToLip/w;
  vec2 a=normalize(normal);
  vec3 N=vec3(a.x,a.y*cs,-a.y*pitch);
  vec3 pos=vec3(k.x,top,k.y);
  vec3 rim=vec3(0);
  for(int i=-3;i<=3;i++){
   float z=clamp(x+float(i)*px/(7.*w),-.99,.99);
   vec3 n=N*z-eyeRay*sqrt(1.-z*z);
   rim+=room(pos,reflect(eyeRay,n))*(.07+.42*sq(z))/7.;
  }
  float width=sqrt(.032+.19*sq(px/w));
  rim+=mix(sky,amber,smoothstep(-.7,.6,a.x))*(.028+.47*g((x+.62)/width)*.18/width+.18*g((x-.72)/width)*.18/width);
  float gleam=g((a.x+.59)*19.)+.64*g((a.x-.71)*24.)+.33*g((a.x-.09)*25.);
  rim+=vec3(.92,.94,1.)*gleam*(.54+1.33*g(x*2.));
  c=mix(c,rim,band(distanceToLip,max(0.,w-.5*px),px));
  c+=.116*gleam*g(distanceToLip*63.);
 }
 return c;
}
void main(){
 float phase=6.28318530718*fract(uTime/3.);
 float amp=.192*(.88+.12*cos(3.*phase))*(1.-.87*uOpen)/H;
 float a=cos(2.*phase)*amp,b=sin(2.*phase)*amp;
 strain=mat2(a,b,b,-a);
 power=uLightMode==2?16.:8.;
 shift=uLightMode==2?1.92:0.;
 px=(uCamMode==1?1.91:5.12)/uResolution.y;
 vec2 p=(gl_FragCoord.xy-.5*uResolution)*px+(uCamMode==1?vec2(.03,3.33):vec2(0,1.93));
 vec3 c=plaster(vec2(p.x,(p.y-7.*pitch)/cs),.21);
 c*=.969+.037*noise(p*4.1)+.024*noise(p*10.7);
 if(p.y<1.72){
  vec2 q=vec2(p.x,-p.y/pitch);
  c=mix(c,desk(q),1.-smoothstep(1.01,1.49,p.y-.055*p.x));
  if(abs(p.x)<.89&&p.y<.36)c=foot(p,c);
 }
 if(abs(p.x)<.25&&p.y>.007&&p.y<1.78){
  vec2 dx=vec2(px*.31,0);
  c=.5*(support(p-dx,c)+support(p+dx,c));
 }
 if(p.y>1.54&&abs(p.x)<1.18&&p.y<4.23){
   if(abs(p.x)<.36&&p.y>2.14&&p.y<3.47)c=bowl(p,c);
   else{
    vec2 off=px*vec2(.257,.183);
    c=.5*(bowl(p+off,c)+bowl(p-off,c));
   }
 }
 c*=1.-.29*dot(p-vec2(0,2),p-vec2(0,2))*.12;
 c=max(c,vec3(.0018));
 c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
 c=pow(clamp(c,0.,1.),vec3(.454545))+(hash(gl_FragCoord.xy)-.5)*.013;
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
