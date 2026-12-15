#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float T=6.2831853;
float sq(float x){return x*x;}
float g(float x){return exp(-x*x);}
float fifth(float x){return x*x*x*x*x;}
vec2 orbit(float t){return (.34+uOpen*.65)*vec2(cos(t),.68*sin(t));}
vec3 cold,warm;
float tick,phase;
// Reconstruct the short wave history in parallel, one lane per bounce.
vec3 age, ox, oz, envelope, decay;
vec2 pos;
float depression;
vec3 bath(vec2 p){
 vec3 dx=p.x-ox,dz=p.y-oz;
 vec3 invR=inversesqrt(dx*dx+dz*dz+.028);
 vec3 r=1./invR;
 vec3 x=r-3.05*age;
 vec3 attenuation=1./(1.+.36*r);
 vec3 a=envelope*exp(decay*x*x)*attenuation;
 vec3 b=(6.8+.39*x)*x+age*5.;
 vec3 h=a*sin(b);
 vec3 slope=(a*cos(b)*(6.8+.78*x)+(2.*x*decay-.36*attenuation)*h)*invR;
 vec2 d=p-pos;
 float dip=depression*exp(-dot(d,d)*4.3);
 return vec3(dot(h,vec3(1.))+dip,vec2(dot(slope,dx),dot(slope,dz))-8.6*dip*d);
}
float pool(float x,float y){return exp(-x*x-y*y);}
vec3 studio(vec3 d,float blur){
 float x=d.x+.52*(d.y-.38);
 float y=d.y+.17*d.x;
 if(uLightMode==2)y+=.23;
 if(uLightMode==3)y-=.15;
 float s=.021+blur;
 float l=pool((y-.43)/s,(x+.32)*3.)*.021/s;
 float r=pool((d.y-.31-.38*d.x)/(.034+blur),(d.x-.37)*4.);
 vec3 c=cold*(.016+.28*g((y-.49)*6.)+8.8*l)+warm*((5.*.034/(.034+blur))*r+.008);
 c+=cold*3.*pool((d.x+.72)*8.,(d.y-.48)*2.);
 c+=warm*4.*pool((d.x-.77)*15.,(d.y-.5)*3.);
 float key=.012+blur;
 float z=(d.y-.57+.28*d.x);
 c+=warm*(.176/key)*pool(z/key,(d.x-.12)*7.);
 c+=cold*6.*pool((d.x+.39)*19.,(d.y-.25)*9.);
 c+=vec3(13.)*pool((d.x+.43)*16.,(d.y-.73)*21.);
 return c;
}
vec3 bead(vec3 ray,vec3 c,vec3 axes,float blur){
 vec3 p=c/axes,d=ray/axes;
 float b=dot(d,p),a=dot(d,d),k=b*b-a*(dot(p,p)-1.);
 if(k<0.||b>0.)return vec3(-1);
 vec3 n=normalize((p+d*((-b-sqrt(k))/a))/axes);
 vec3 ref=reflect(ray,n);
 vec3 tr=refract(ray,n,.722);
 vec3 exitN=normalize(n-2.*dot(tr,n)*tr);
 vec3 outRay=refract(tr,-exitN,1.385);
 float f=.026+.974*fifth(1.+dot(ray,n));
 vec3 lens=studio(outRay,.02+blur)*(.16+.46*smoothstep(-.2,.5,outRay.y));
 if(outRay.y<-.03 && ray.y<0.){
  vec2 pt=pos-outRay.xz*(.4+2.7*tick*(1.-tick))/min(-.24,outRay.y);
  float focus=smoothstep(.25,.74,-outRay.y);
  vec2 grad=bath(pt).yz*focus;
  vec3 bend=reflect(outRay,normalize(vec3(-grad.x,1.,-grad.y)));
  lens=mix(lens,.031*cold+.28*studio(bend,.027+.07*(1.-focus)),smoothstep(.05,.44,-outRay.y));
 }
 lens+=warm*.9*pool((outRay.y+.82)*23.,outRay.x*4.);
 return mix(lens,studio(ref,blur)*5.8,f)+cold*.008;
}
void main(){
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 phase=T*(fract(uTime/3.)+1./12.);
 tick=fract(phase*3./T);
 cold=vec3(.19,.65,1.); warm=vec3(1.,.39,.093);
 if(uLightMode==2){cold=vec3(.18,.29,.46);warm=vec3(1.,.63,.29);}
 if(uLightMode==3){cold=vec3(.85,.89,1.);warm=vec3(.35,.69,.94);}
 float lift=4.*tick*(1.-tick)*(1.-g(min(tick,1.-tick)*18.));
 float squash=.22*g(min(tick,1.-tick)*13.)-.09*sin(T*tick*3.)*exp(-tick*2.);
 float radial=inversesqrt(1.-squash);
 vec3 axes=.39*vec3(radial,1.-squash,radial);
 pos=orbit(phase);
 age=tick+vec3(0.,1.,2.);
 vec3 t=phase-age*(T/3.);
 ox=(.34+uOpen*.65)*cos(t);
 oz=(.34+uOpen*.65)*.68*sin(t);
 envelope=.045*smoothstep(0.,.21,age)*(1.-smoothstep(2.1,3.,age));
 vec3 width=.71+age*1.13;
 decay=-1./(width*width);
 depression=-.148*g(min(tick,1.-tick)*7.);
 vec3 center=vec3(pos.x,axes.y+1.29*lift+bath(pos).x,pos.y);
 vec3 ray=vec3(0,-.4,-.91651514);
 vec3 up=vec3(0,-ray.z,ray.y);
 vec2 q=uv*4.34+vec2(0,.65);
 if(uCamMode==1)q=uv*1.78+vec2(center.x,dot(center,up)-.24);
 vec3 start=vec3(q.x,0,0)+q.y*up-ray*6.;
 vec3 p=start-ray*(start.y/ray.y);
 vec3 hit=vec3(-1.);
 vec2 local=(q-vec2(center.x,dot(center,up)))/vec2(axes.x,length(axes.yz*up.yz));
 if(dot(local,local)<1.)hit=bead(ray,start-center,axes,0.);
 vec3 color;
 if(hit.x>=0.)color=hit;
 else{
  vec3 v=bath(p.xz);
  p+=ray*v.x/ray.y;
  v=bath(p.xz);
  float blur=.0045*sq(p.z);
  vec2 micro=sin(41.*p.xz+17.*p.zx+phase*3.+2.*sin(6.*p.zx-phase));
  vec2 slope=v.yz+.0016*micro+.017*sin(p.xz*3.+p.zx*1.8+phase)
    +.006*sin(p.xz*9.1-p.zx*6.2+phase*2.+sin(p.zx*4.+phase));
  slope*=1./(1.+blur*2.);
  vec3 n=normalize(vec3(-slope.x,1.,-slope.y));
  vec3 rr=reflect(ray,n);
  vec3 env=studio(rr,blur);
  vec3 mirror=vec3(-1.);
  if(rr.y>0. && p.z>center.z-axes.z)mirror=bead(rr,p-center,axes,blur);
  if(mirror.x>=0.){
   vec3 delta=(p-center)/axes;
   float rim=length(cross(delta,normalize(rr/axes)));
   env=mix(env,mirror,1.-smoothstep(.99-min(.96,blur*14.),1.,rim));
  }
  float shadow=exp(-dot(p.xz-pos,p.xz-pos)*2.);
  color=(cold*.012+vec3(.001,.004,.006))*(1.-.86*shadow)+env*(.04+.96*fifth(1.+dot(ray,n)));
 }
 vec3 x=color*(1.12-1.2*dot(uv,uv));
 x=clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.);
 x=pow(x,vec3(.45455));
 // Fine sensor texture in display space.
 uvec2 seed=uvec2(gl_FragCoord.xy);
 uint noise=(seed.x*1720413743u)^(seed.y*277803737u);
 noise=(noise^(noise>>16))*2246822519u;
 x+=.012*(float(noise>>16)/65535.-.5);
 if(uLightMode==1)x=vec3(dot(x,vec3(.2126,.7152,.0722)));
 fragColor=vec4(x,1.);
}
