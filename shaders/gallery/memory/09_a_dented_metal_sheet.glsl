#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
uniform vec3 uTouch,uPrior;
out vec4 fragColor;

float hash(vec2 p){
 uvec2 a=uvec2(ivec2(p));
 uint h=a.x*1597334677u+a.y*3812015801u;
 h=(h^(h>>16))*2246822519u;
 return float(h^(h>>13))*(1./4294967296.);
}
float grain(vec2 p,float freq,float rows){
 p*=vec2(freq,rows);
 vec2 i=floor(p), f=p-i;
 f=f*f*(3.-2.*f);
 float x=i.x,y=i.x+1.;
 if(y>=freq)y=0.;
 return mix(mix(hash(vec2(x,i.y)),hash(vec2(y,i.y)),f.x),
 mix(hash(vec2(x,i.y+1.)),hash(vec2(y,i.y+1.)),f.x),f.y)-.5;
}
vec2 response(float age,float force){
 // Compression above yield stays in the sheet. The recoverable part rings down.
 float load=smoothstep(0.,.18,age)*force;
 float release=max(age-.21,0.);
 float plastic=max(load-mix(.32,.92,uOpen),0.);
 float elastic=(load-plastic)*exp(-12.*release)*cos(24.*release);
 return vec2(plastic+elastic,.24*elastic);
}
float press(vec2 d,float r,float age,float force,float twist){
 vec2 weights=response(age,force);
 if(age<=0.||dot(d,d)>4.*r*r)return 0.;
 vec2 q=d/r;
 q+=twist*vec2(q.y*.23,q.x*q.x*.25);
 float b=dot(q,q);
 vec2 k=vec2(q.x+.49*q.y*twist,q.y-.38*q.x);
 float fold=sqrt(k.x*k.x+.003)+.74*sqrt(k.y*k.y+.006);
 float a=.68*b+.25*fold*fold;
 float seam=k.x+.33*k.y+.15;
 float rib=exp(-4.*sqrt(seam*seam+.001))*.095+exp(-7.*sqrt(k.y*k.y+.001))*.1;
 a+=rib*smoothstep(.04,.53,b);
 float buckle=(.06+.034*q.x*twist)*exp(-6.*(a-1.03)*(a-1.03));
 float shape=-exp(-2.3*a)+buckle;
 return r*.39*(weights.x*shape-weights.y*exp(-.84*a))*(1.-smoothstep(2.,4.,dot(d,d)/(r*r)));
}
vec2 plane(vec2 uv){
 vec2 p=(uv-.5)*uResolution/uResolution.y;
 p.y*=1.25;
 return mat2(.975,-.222,.222,.975)*p*(uCamMode==1?.4:1.);
}
float field(vec2 p,float t){
 float h=0.;
 if(uTouch.z>0.){
   vec2 a=plane(uTouch.xy),b=plane(uPrior.xy);
   float gap=length(a-b);
   float separate=smoothstep(.04,.4,gap)*step(.00001,uPrior.z);
   if(uPrior.z>0.){
     a=mix(a,b,.25*(1.-separate)*(1.-smoothstep(.0,.09,uTouch.z)));
     h=press(p-b,.26,uPrior.z+.11,separate*1.05,-.68);
   }
   return h+press(p-a,.32,uTouch.z+.115,1.18,.81);
 }
 // Only the incoming length and its predecessor can overlap the view.
 for(int i=0;i<=1;i++){
   float age=t+float(i)*3.;
   h+=press(p-vec2(.354-.6*age,.235),.272,age,1.07,-.86);
   h+=press(p-vec2(.91-.6*age,-.085),.39,age-.94,1.25,.92);
   h+=press(p-vec2(1.54-.6*age,.29),.213,age-2.,.9,.6);
   h+=press(p-vec2(1.69-.6*age,-.36),.246,age-2.34,1.,-1.);
 }
 return h;
}
float bell(float v){return exp(-v*v);}
vec3 studio(vec3 r,vec2 p){
 vec2 a=r.xy+p*.54;
 float x=a.x+.34*a.y,y=a.y-.25*a.x;
 vec3 c=vec3(.018,.027,.044);
 c+=vec3(.43,.65,.89)*bell((x+.42)*3.6);
 c+=vec3(1.,.88,.7)*1.8*bell((x+.52)*13.)*smoothstep(-.5,.48,y);
 c+=vec3(1.,.38,.11)*.87*bell((y-.04)*9.)*smoothstep(-.55,.35,x);
 c+=vec3(.55,.76,1.)*.62*bell((y-.91)*7.);
 c+=vec3(1.,.87,.69)*2.*bell((x-.77)*10.);
 return c;
}
void main(){
 float t=uTouch.z>0.?0.:3.*fract(uTime/3.);
 vec2 p=plane(gl_FragCoord.xy/uResolution);
 if(uCamMode==1&&uTouch.z==0.)p+=vec2(.22,-.06);
 vec2 v=vec2(.104,.46);
 vec2 base=p;
 // Iterative oblique projection, then recover the slope in material coordinates.
 for(int i=0;i<2;i++)p=base-v*field(p,t);
 float h=field(p,t);
 vec2 dx=dFdx(p),dy=dFdy(p);
 vec2 g=(dFdx(h)*dy.yx-dFdy(h)*dx.yx)*vec2(1.,-1.)/max(1.e-12,dx.x*dy.y-dx.y*dy.x);
 vec2 s=vec2(fract(p.x/1.8+t/3.),p.y);
 float stain=grain(s,9.,7.);
 float brush=grain(s,14.,840.)+.55*grain(s,52.,1770.);
 float grit=grain(s,1600.,970.);
 g+=vec2(grain(s,6.,5.),grain(s,8.,3.))*.197+vec2(grit*.025,brush*.032);
 // Fine rolled striations and sparse scuffs through the oxide.
 float oxide=grain(s,46.,28.)+.55*grain(s,113.,77.);
 float scratch=smoothstep(.31,.48,grain(vec2(fract(s.x+.35*s.y),s.y),11.,415.));
 float pits=smoothstep(.31,.46,grit+.14*oxide);
 g+=vec2(oxide*.021, .066*scratch+grain(s,29.,18.)*.024);
 vec3 n=normalize(vec3(-g,1.));
 vec3 r=reflect(normalize(vec3(v,-1.)),n);
 if(uLightMode==2)r.xy=vec2(-r.y,r.x)*.85;
 if(uLightMode==3)r.y=1.42-r.y;
 vec3 c=studio(r,p)*(1.05+.37*stain+.28*brush+.23*grit+.24*oxide-.38*pits)*exp(10.*min(h,0.))*(.99-.45*smoothstep(.2,.85,length(g)));
 c+=vec3(.78,.83,.91)*(.009+.052*scratch+.045*pits)*smoothstep(-.14,.02,h);
 c*=1.-.52*dot(p,p);
 c=max(c,vec3(.006));
 // Narkowicz ACES fit
 c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
 c=pow(c,vec3(.45455));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
