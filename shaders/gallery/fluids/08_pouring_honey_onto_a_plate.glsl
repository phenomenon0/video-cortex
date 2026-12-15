#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float T=6.2831853;
float phase,rot,wide;
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float hash(vec2 p){
 uvec2 q=uvec2(ivec2(p))*uvec2(1597334677u,3812015801u);
 uint a=(q.x^q.y)*2246822519u;
 return float((a^(a>>15))*3266489917u)*2.3283064e-10;
}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float joinD(float a,float b,float k){
 return min(a,b)-.25/k*sq(max(k-abs(a-b),0.));
}
// A polar history of the last turns, settling and spreading with age.
float field(vec3 p){
 float r=length(p.xz);
 vec2 v=p.xz/max(r,.0001);
 float edge=1.26+.05*v.x+.035*v.y+.06*v.x*v.y+.025*v.x*(4.*v.x*v.x-3.);
 float d=length(vec2(max(r-edge,0.),(p.y-.014+.075*sq(r/edge))*.90))-.14;
 float h=max(p.y-.84,0.)+sq(clamp(p.y-.68,0.,.16))/.32;
 float a=rot+1.17*h/(.27+h);
 vec2 feed=vec2(cos(a),sin(a))*wide*(1.+6.*h)*exp(-6.*h)+vec2(-.105,.045)*h;
 float f=length(vec3(p.xz-feed,min(0.,p.y-.77)))-(.104+.039*exp(-6.*h)+.004*sin(11.*h+phase*8.));
 if(p.y>1.06)return min(f,p.y-.94);
 d=joinD(d,f,.099);
 float age=fract((rot-atan(p.z,p.x==0.?.000001:p.x))/T);
 vec4 t=age+vec4(0,1,2,3);
 if(age>.73)t.w=age-1.;
 vec4 R=wide+.04*(sin(phase-2.094395*t)-sin(phase))+(.125+.074*v.x*v.y+.024*t)*t+.065*sin(t*3.+v.y)*clamp(t,0.,1.);
 vec4 y=.76+(-.22-.006*t+.024*v.x)*t;
 vec4 x=r-R,z=(p.y-y)*(1.+.14*t);
 vec4 dist=sqrt(x*x+z*z)-(.145+.018*t);
 dist.w+=sq(max(-t.w,0.))*10.+max(t.w-3.1,0.)*.77;
 vec4 k=.058+.026*t;
 d=joinD(d,dist.x,k.x+.041*(1.-sat(age*4.)));
 d=joinD(d,dist.y,k.y);
 d=joinD(d,dist.z,k.z);
 d=joinD(d,dist.w,k.w+.041*(1.-sat(t.w*4.)));
 return d;
}
vec3 normalAt(vec3 p){
 vec2 k=vec2(1,-1);
 float e=.001;
 return normalize(k.xyy*field(p+k.xyy*e)+k.yyx*field(p+k.yyx*e)+k.yxy*field(p+k.yxy*e)+k.xxx*field(p+k.xxx*e));
}
float boxLight(float x,float w,float b){return 1.-smoothstep(w,w+b,abs(x));}
vec3 glaze(vec2 p){
 float r=length(p);
 vec2 v=p/max(r,.001);
 float q=r-(.05*v.x+.035*v.y+.06*v.x*v.y+.025*v.x*(4.*v.x*v.x-3.));
 float n=noise(p*7.)*.22+noise(p*42.)*.15+noise(p*190.)*.12;
 n-=.46*smoothstep(.84,.98,noise(p*71.))*exp(-sq((p.y-.5)*.84));
 float rim=exp(-sq((r-3.45)*6.));
 float glint=exp(-sq((r-3.51)*27.));
 float l=.16+.84*exp(-sq((p.x+1.8)*.7)-sq((p.y+2.)*.47));
 vec3 c=vec3(.072,.155,.175)*l*(.72+n+rim*1.9)+glint*.062;
 c*=1.-.66*smoothstep(3.6,3.96,r);
 c*=.22+.78*smoothstep(1.24,1.73,q);
 float scatter=sat(.59*p.y+.48*p.x+.22);
 c+=vec3(.87,.25,.008)*scatter*(.22*exp(-sq((q-1.42)*10.))+
  exp(-sq((q-1.421-.023*v.x)*39.))*(.12+.84*sq(sin(8.*v.x+3.*v.y))));
 c+=vec3(.10,.032,.006)*exp(-sq((q-1.61)*5.))*smoothstep(.3,1.,p.y);
 return c;
}
// Internal air inclusions with crescent highlights and a dark lens.
vec3 inclusions(vec3 c,vec2 q,float strength){
 vec2 cell=floor(q);
 float seed=hash(cell);
 vec2 u=fract(q)-.16-.68*vec2(hash(cell+17.),hash(cell-8.));
 float size=.021+.113*seed*seed*seed;
 float m=length(u)/size;
 float lens=(1.-smoothstep(.75,1.23,m))*strength;
 c*=1.-lens*.76;
 return c+vec3(1.,.76,.35)*lens*(.55*exp(-sq((m-.84)*6.))+2.*exp(-dot(u/size+vec2(.25,-.46),u/size+vec2(.25,-.46))*21.));
}
vec3 amber(vec3 p,vec3 n,vec3 ray){
 vec3 v=reflect(ray,n);
 float nd=sat(dot(-ray,n)),r=length(p.xz);
 float fres=.04+.96*pow(1.-nd,5.);
 float back=float(uLightMode==3),side=float(uLightMode==2);
 vec3 b=refract(ray,n,.672);
 vec2 floorP=p.xz+b.xz*p.y/max(.24,-b.y);
 float rf=length(floorP);
 float path=.18+.83*min(.85,p.y)+.31*nd+.16*exp(-sq((r-.53)*4.));
 vec3 tr=exp(-vec3(.52,1.93,7.9)*path);
 float s=dot(n,normalize(vec3(-.7,.6,-.4)));
 float focus=.036+.39*sq(.5+.5*s)+.46*back+.11*sq(1.-nd);
 focus*=.24+.8*smoothstep(-.4,.45,n.y);
 focus+=1.5*exp(-sq((v.y+.42)*8.))+.56*exp(-sq((v.x-.35)*13.));
 focus+=1.15*exp(-sq((rf-1.17)*10.))+.53*exp(-sq((rf-.83)*14.));
 focus*=.28+.72*smoothstep(-.35,.13,n.y);
 vec3 c=tr*vec3(1.,.8,.17)*focus;
 c+=vec3(.7,.21,.008)*(.17+.85*back)*exp(-sq((v.y-.15)*3.))*smoothstep(.45,.86,p.y);
 // Light concentrated at the exit interface and in thin sections of the pour.
 float neck=smoothstep(.72,1.05,p.y);
 float gold=exp(-sq((nd-.67)*5.))+1.4*exp(-sq((v.y+.72)*6.));
 c+=vec3(1.,.39,.012)*gold*(.12+.38*neck+.38*back);
 c*=.65+.55*smoothstep(.13,.56,abs(v.x+.11))+.21*neck;
 c*=1.-.68*side*smoothstep(-.5,.7,n.x);
 vec2 uv=vec2(p.x,p.y*.918-p.z*.39)+.036*b.xy;
 c=inclusions(c,uv*8.4,.62*(1.-neck));
 c=inclusions(c,uv*18.3,.27*(1.-neck));
 c=inclusions(c,vec2(uv.x*14.,fract(uv.y*.5+phase/T)*20.),neck*.65);
 c*=.47+.53*smoothstep(.52,1.16,r)+.53*smoothstep(.32,.65,p.y);
 float k=boxLight(v.x+.76-side*.18,.042,.023)*smoothstep(-.2,.4,v.y);
 k+=boxLight(v.y-.46,.015,.02)*smoothstep(.38,.82,v.x);
 k+=boxLight(v.x-.89,.023,.018)*smoothstep(-.5,.1,v.y);
 k+=1.5*boxLight(v.z+.91,.015,.016)*smoothstep(.12,.41,v.x)*smoothstep(.08,.25,v.y);
 k+=.6*boxLight(v.x+.36,.018,.012)*smoothstep(-.57,-.28,v.y)*smoothstep(.21,.65,v.z);
 c+=vec3(1.,.94,.84)*min(.46,fres)*(.033+21.*k+.14*max(0.,v.y));
 return c;
}
void main(){
 phase=T*fract(uTime/3.);
 rot=3.*phase-1.08+.22*sin(phase*2.);
 wide=.255+.04*sin(phase)+.085*uOpen;
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 float el=.39,co=sqrt(1.-el*el);
 vec3 ray=vec3(0,-el,-co);
 vec3 o=vec3(0,uCamMode==1?.63:.64,0)+vec3(uv.x,uv.y*co,-uv.y*el)*(uCamMode==1?1.04:2.66);
 // Clip camera rays to the region occupied by the pool and coils.
 float bound=sqrt(max(0.,2.44-o.x*o.x));
 float t=(bound-o.z)/ray.z;
 if(o.y>1.44)t=max(t,(.55-o.z)/ray.z);
 if(abs(o.x)>.57)t=max(t,(1.01-o.y)/ray.y);
 if(abs(o.x)>1.1)t=max(t,(.43-o.y)/ray.y);
 float end=-o.y/ray.y;
 bool hit=false;
 vec3 p;
 for(int j=0;j<222;j++){
   if(t>end||o.z+t*ray.z< -bound)break;
   p=o+t*ray;
   float d=field(p);
   if(d<.00066){hit=true;break;}
   t+=d*(p.y>.63?.53:.71);
 }
 vec3 c=hit?amber(p,normalAt(p),ray):glaze((o+end*ray).xz);
 c*=.94-.62*dot(uv,uv);
 c=clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
 c=pow(c,vec3(.4545));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1);
}
