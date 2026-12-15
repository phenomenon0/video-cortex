#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
uniform vec3 uTouch,uPrior;
out vec4 fragColor;

vec3 dice(vec2 v){
 uvec2 k=uvec2(ivec2(v));
 uint h=k.x*1597334677u+k.y*3812015801u+12347u;
 uvec3 a=(h^(h>>16))*uvec3(2246822519u,3266489917u,747796405u);
 return vec3(a^(a>>15))*(1./4294967296.);
}
float n(vec2 p){
 vec2 i=floor(p),f=p-i;f=f*f*(3.-2.*f);
 return mix(mix(dice(i).x,dice(i+vec2(1,0)).x,f.x),
 mix(dice(i+vec2(0,1)).x,dice(i+1.).x,f.x),f.y)-.5;
}
float joinD(float a,float b,float k){
 float h=max(k-abs(a-b),0.);
 return min(a,b)-h*h*(.25/k);
}
float oval(vec2 p,float x,float y,float w,float h,float lean){
 p-=vec2(x,y);p.x+=p.y*lean;
 return (length(p/vec2(w,h))-1.)*min(w,h);
}
// Medial edge on +x, from calcaneus to hallux. Roll transfers load forward.
vec4 sole(vec2 p,float roll,float warp){
 
 float heel=oval(p,-.1,-8.45,3.03,3.95,-.05);
 float arch=oval(p,-2.05,-2.2,1.79,6.55,.112);
 float ball=oval(p,-.29,4.53,4.83,3.19,-.23);
 float pad=oval(p,2.48,5.4,2.21,2.92,.05);
 float d=joinD(joinD(heel,arch,1.79),joinD(ball,pad,1.3),1.55);
 float toes=oval(p,3.44,10.44,1.43,1.84,-.09);
 toes=joinD(toes,oval(p,.54,10.76,.94,1.36,-.05),.73);
 toes=joinD(toes,oval(p,-1.62,10.05,.845,1.24,-.11),.73);
 toes=joinD(toes,oval(p,-3.53,8.98,.74,1.04,-.22),.73);
 toes=joinD(toes,oval(p,-5.07,7.55,.68,.92,-.27),.73);
 float load=smoothstep(-.22,.16,roll-.036*p.y);
 float rim=min(d,toes);
 // Recover the smooth contact normal before flaring the individual tufts.
 float rounded=joinD(d,toes,.88);
 vec2 slope=vec2(dFdx(rounded),dFdy(rounded));
 rim+=warp;
 float depth=(1.-smoothstep(-1.1,.65,rim))*(.58+.36*(1.-smoothstep(-2.8,.1,d))+.13*(1.-smoothstep(-1.,.2,toes)));
 float lip=exp(-rim*rim*2.);
 return load*vec4(depth,lip,slope*(1.09-.29*rim)*lip);
}
vec2 world(vec2 uv){
 vec2 p=(uv-.5)*vec2(51.,47.);
 return uCamMode==1?p*.4+vec2(-8.,2.):p/(1.-.008*p.y);
}
// A layer of swept wool staples
vec2 wool(vec2 p,vec2 lay,float pix){
 vec2 g=floor(p-.5);
 float sum=0.,tips=0.;
 for(int j=0;j<=1;j++)for(int i=0;i<=1;i++){
  vec2 id=g+vec2(i,j);
  vec3 r=dice(id);
  vec2 q=p-id-.235-.53*r.xy;
  vec2 axis=lay+1.13*(r.yz-.5);
  axis*=inversesqrt(.07+dot(axis,axis));
  float t=dot(q,axis),b=dot(q,vec2(-axis.y,axis.x))+1.07*(r.x-.5)*t*t;
  float along=max(0.,1.-1.91*dot(q,q));
  b+=.037*(along-.5);
  float a=along*(1.-smoothstep(.01,.12+pix,abs(b)));
  sum+=a*(.35+r.z);tips+=a*max(0.,t+.22)*r.x;
 }
 return vec2(sum,tips);
}
vec3 film(vec3 x){return clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.);}
void main(){
 vec2 uv=gl_FragCoord.xy/uResolution,p=world(uv);
 float px=length(dFdx(p));
 float clock=fract(uTime/3.),a=6.2831853*(clock-.4);
 float sweep=sin(a);
 float m=n(p*.134),s=n(p*.51),tuft=n(p*2.84),fuzz=n(p*7.2);
 vec2 q=p;
 float warp=.24*s+.48*tuft+.33*fuzz;
 vec2 l=mat2(.999,-.038,.038,.999)*(q+vec2(8.,4.55));
 vec2 r=mat2(.912,.41,-.41,.912)*(q-vec2(10.2,10.4));
 r.x=-r.x;
 float t=fract(clock+.045);
 // Non-overlapping zones let both steps share one contact evaluation.
 bool right=p.x>0.;
 float drive=mix(-.7,1.,smoothstep(.02,.42,t));
 float weight=right?1.-smoothstep(.64,1.,t):.9-.09*cos(a+1.3);
 vec4 printD=sole(right?r:l,right?drive:1.,warp)*weight;
 vec2 lay=vec2(.54+.37*m,-.43+.64*s)+.32*vec2(tuft,fuzz);
 vec2 comb=right?vec2(-.88,.22):vec2(-.45,.7)+vec2(.074*l.x,.16*sin(l.y));
 lay=mix(lay,comb,printD.x);
 if(uTouch.z>0.){
  vec2 end=world(uTouch.xy),start=uPrior.z>0.?world(uPrior.xy):end;
  vec2 v=end-start;
  vec2 delta=p-start-v*clamp(dot(p-start,v)/max(dot(v,v),.0001),0.,1.);
  float brush=(1.-smoothstep(.7,3.6,length(delta)))*(1.-smoothstep(.22,2.7,uTouch.z));
  lay=mix(lay,(v+.4*delta)/sqrt(.1+dot(v,v)+.16*dot(delta,delta)),brush);
  printD=mix(printD,vec4(.66,.05,-.66*dFdx(brush),-.66*dFdy(brush)),brush);
 }
 float depth=printD.x;
 float h=.095*s+.039*tuft+.009*fuzz;
 vec2 grad=(printD.zw+vec2(dFdx(h),dFdy(h)))/px;
 vec3 N=normalize(vec3(-grad,1.));
 bool back=uLightMode==3,low=uLightMode==2;
 vec2 dir=back?vec2(.2,1.):vec2(-.95,.37+.68*sweep);
 if(uOpen>.5)dir=-dir;
 vec3 L=normalize(vec3(dir,low?.1:.34));
 float nd=dot(N,L);
 float sheen=dot(lay,L.xy);
 vec2 wool1=wool(p*1.74+vec2(s,m)*.62,lay,px*.73);
 vec2 wool2=wool(mat2(.8,.6,-.6,.8)*p*3.67+vec2(tuft,s)*.21,mat2(.8,.6,-.6,.8)*lay,px*1.78);
 float pile=.64+.57*wool1.x+.5*wool2.x+.4*tuft+.26*fuzz;
 float beam=p.x-.69*p.y+9.*sweep+1.;
 float sun=.04+.96*exp(-.007*beam*beam);
 sun*=.69+.31*smoothstep(-12.,-4.,p.y-.42*p.x);
 float occl=1.-.50*depth-.08*printD.y;
 sun*=1.-.45*smoothstep(7.,12.,beam);
 sun*=1.-.47*exp(-.11*(beam+9.)*(beam+9.));
 float key=(.14+1.6*max(0.,nd))*exp2(-1.35*sheen)*sun;
 vec3 dye=vec3(.058,.195,.225)*(1.+m*.24+s*.26);
 vec3 c=dye*(vec3(.38,.55,.76)*(.35+.17*N.z)+key*vec3(3.58,1.12,.47));
 c+=vec3(1.,.7,.38)*key*(.05+.53*wool1.y+.41*wool2.y);
 c*=pile*occl*(1.-1.27*dot(uv-.5,uv-.5));
 c=pow(film(max(vec3(.002),c)),vec3(.4545));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
