#version 300 es
// 922 · Living Growth · From beneath the crown
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;

float h(float x){return fract(sin(x*32.618+4.73)*1563.46);}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
 float n=i.x+157.*i.y;
 return mix(mix(h(n),h(n+1.),f.x),mix(h(n+157.),h(n+158.),f.x),f.y);
}
vec2 perp(vec2 d){return vec2(-d.y,d.x);}
float sq(vec2 v){return dot(v,v);}
float T,g,px;
vec2 p,sun;
vec3 col;
float coverage,under,depth,overlap;
void cover(float a){
 under=max(under,coverage);
 overlap+=coverage*a;
 coverage=a;
}
vec4 surface;
vec3 material;

vec3 sky(){
 vec2 q=p+.01*vec2(sin(T),cos(T));
 float d=length(q);
 float n=noise(q*5.)*.57+noise(q*13.)*.28+noise(q*34.)*.15;
 float mask=smoothstep(.43,.74,n+.53*d-.15);
 vec3 c=mix(vec3(.24,.53,.73),vec3(.73,1.,.95),n);
 c=mix(c,mix(vec3(.001,.013,.016),vec3(.043,.11,.039),n*n),mask);
 for(int i=0;i<4;i++){
  q=mat2(.8,.6,-.6,.8)*q;
  vec2 a=q*(3.+float(i)*2.6)+float(i)*57.;
  float id=dot(floor(a),vec2(1.,71.));
  vec2 r=fract(a)-.32-.36*vec2(h(id),h(id+5.));
  c+=vec3(.84,1.,.61)*mask*(1.-smoothstep(.11,.32,length(r)))*smoothstep(.6,1.,h(id+7.))*.27;
 }
 return c;
}
float bend(float t,float s){return t*(1.-t)*(.24*sin(s)+.075*sin(13.*t+s)+.024*sin(31.*t+s));}
vec2 pointOn(vec2 a,vec2 v,float t,float s){return a+v*t+perp(v)*bend(t,s);}
void wood(vec2 a,vec2 v,float s,float rad){
 vec2 r=p-a;
 float t=clamp(dot(r,v)/dot(v,v),0.,1.);
 float w=rad*(1.-.82*t);
 vec2 z=p-pointOn(a,v,t,s);
 float dist=length(z);
 if(dist>w+px)return;
 cover(1.-smoothstep(w-px,w+px,dist));
 surface=vec4(t,dot(z,normalize(perp(v)))/w,s,-1.);
 material=vec3(rad,0.,0.);
}
void shoot(vec2 a,vec2 v,float s,float age){
 float len=length(v);
 vec2 d=v/len;
 vec2 q=vec2(dot(p-a,d),dot(p-a,perp(d)));
 // Distance to the axial interval, expanded by curvature and blade reach.
 float vigor=h(s+7.);
 float reach=.223*(.85+.41*vigor)+.085*len;
 vec2 off=vec2(q.x-clamp(q.x,0.,len),q.y);
 if(dot(off,off)>reach*reach)return;
 wood(a,v,s,.009);
 for(int j=0;j<12;j++){
  float id=s*13.+float(j);
  float t=.14+.076*float(j)+.035*h(id);
  float l=((.088+.11*h(id+12.))*(.85+.41*vigor))*(1.13-.35*t)*smoothstep(-.15,.2,age-t*.63);
  vec2 delta=vec2(q.x-t*len,max(0.,abs(q.y)-.085*len));
  if(dot(delta,delta)>1.06*l*l)continue;
  vec2 r=p-pointOn(a,v,t,s);
  if(sq(r)>1.06*l*l||l<.002)continue;
  float angle=(.54+1.17*h(id+2.)+.12*sin(T*2.+s+t*4.))*(j%2==0?1.:-1.);
  vec2 axis=d*cos(angle)+perp(d)*sin(angle);
  float x=dot(r,axis)/l;
  if(x<0.||x>1.)continue;
  float y=dot(r,perp(axis))/l-.45*(h(id+4.)-.5)*x*x+.026*sin(6.*x+id)*x;
  float k=.066+.25*h(id+3.)+.019*sin(T*2.+id);
  float b=max(0.,(x-.1)*(1.-x));
  float w=max(max(.00165/l,.013)*(1.-x),k*sqrt(b)*2.3*(1.47-x)*(.934+.066*fract(x*(18.+6.*h(id))+y)+.044*sin(11.*x+id)*sign(y)));
  if(abs(y)>w+px/l)continue;
  cover(1.-smoothstep(-px,px,(abs(y)-w)*l));
  surface=vec4(x,y/k,id,w/k);
  material=vec3(l,k,t);depth=vigor;
 }
}
void crown(vec2 a,vec2 end,float s,float power){
 vec2 v=end-a;
 float f=smoothstep(.02,.94,g+.12*(power-.6));
 v+=normalize(v)*power*f*.31+perp(v)*.022*sin(T+s);
 float t=dot(p-a,v)/dot(v,v);
 vec2 foot=p-a-v*clamp(t,.22,1.);
 if(dot(foot,foot)>1.02)return;
 wood(a,v,s,.054);
 for(int i=0;i<7;i++){
  float id=s*9.+float(i);
  float u=.22+float(i)*.126+.02*h(id);
  vec2 base=pointOn(a,v,u,s);
  float len=(.25+.28*h(id+3.))*(1.15-.49*u)+u*f*power*.145;
  float bound=len*1.085+.285;
  if(sq(base-p)>bound*bound)continue;
  float angle=(.42+.87*h(id+1.))*(i%2==0?1.:-1.);
  if(i==6)angle=.06;
  vec2 dir=normalize(v*cos(angle)+perp(v)*sin(angle));
  vec2 goal=vec2(.04,.065)-base;
  dir=normalize(dir+.33*f*goal/max(.12,length(goal))+.04*perp(dir)*sin(T+id));
  // Approaching the occupied center redirects weaker leaders sideways.
  vec2 rival=vec2(.025,.055)+normalize(a)*(-.36+.31*f);
  vec2 away=base+dir*len-rival;
  float crowd=f*(1.-smoothstep(.04,.32,length(away)));
  dir=normalize(dir+crowd*(1.22-power)*perp(dir)*tanh(dot(away,perp(dir))*18.));
  len*=1.-crowd*(1.-power)*.58;
  shoot(base,dir*len,id,1.-u*.6+.42*f);
 }
}
vec3 shade(){
 float x=surface.x,y=surface.y,id=surface.z,w=surface.w;
 float dist=length(p-sun);
 float spot=exp(-dist*2.2);
 float shade=.22+.78*smoothstep(.3,.72,noise(p*6.)*.68+.32*noise(p*17.)+.26-.41*length(p));
 if(w<0.){
  vec2 grain=vec2(x*57.+id,y*15.);
  float n=noise(grain*.43);
  n=.39*n+.61*noise(grain+vec2(0.,n*3.));
  n*=.57+.8*noise(grain*vec2(1.6,2.7));
  return vec3(.039,.017,.007)*(.17+n)*(1.+3.*y*y)*(.35+shade)+vec3(.12,.056,.013)*spot*abs(y);
 }
 float a=abs(y),k=material.y;
 // Curving secondaries, finer cross veins and mesophyll variation.
 float side=x-(.18+.11*h(id))*a-.074*a*a+.043*sign(y);
 side+=.009*sin(20.*x+id)*a;
 float vein=abs(fract(side*9.)-.5);
 float rib=exp(-vein*22.)*(1.-a*.66)+exp(-a*46.);
 vec2 uv=vec2(x*36.+id,y*11.);
 float n=noise(uv);
 float cells=noise(uv*2.8+n);
 rib+=.34*exp(-15.*abs(fract(23.*a+side*12.+n)-.5))*vein*2.;
 float rust=smoothstep(.69,.91,.57*n+.43*cells)*smoothstep(.34,.95,a);
 float m=.47*h(id+7.)+.53*depth;
 vec3 c=mix(vec3(.002,.023,.015),vec3(.34,.49,.023),m*m);
 c=mix(c,vec3(.69,.36,.032),smoothstep(.89,1.,m)*material.z);
 float light=(.65+.32*sign(y)*sin(id)+.28*n+.19*cells+.12*cos(side*56.))*(.47+.65*x);
 c=mix(c,vec3(.27,.075,.006),rust);
 c*=light*(.09+shade*shade*1.6+spot*1.7)/(1.+overlap*1.8)*(1.+rib*.74);
 c+=vec3(.85,.89,.25)*smoothstep(.9,1.,a/max(.01,w))*(.015+spot*.43);
 return c;
}
void main(){
 T=6.2831853*fract(uTime/3.);
 g=(.5-.5*cos(T))*(1.-uOpen);
 float zoom=uCamMode==1?2.5:1.;
 px=1./(uResolution.y*zoom);
 p=(gl_FragCoord.xy*2.-uResolution)/uResolution.y/zoom;
 if(uCamMode==1)p+=vec2(-.395,.075);
 sun=uLightMode==2?vec2(-1.,.24):uLightMode==3?vec2(.03,.04):vec2(.21,.32);
 coverage=0.;under=0.;overlap=0.;
 surface=vec4(0.);material=vec3(0.);
 crown(vec2(-1.53,.73),vec2(-.64,.3),4.,.74);
 crown(vec2(.54,-1.3),vec2(.32,-.58),8.,.59);
 crown(vec2(-.26,1.33),vec2(-.12,.71),12.,.63);
 crown(vec2(1.56,.99),vec2(.75,.49),3.,.91);
 crown(vec2(-1.6,-.13),vec2(-.74,-.12),6.,.92);
 crown(vec2(1.55,-.6),vec2(.72,-.16),11.,.84);
 crown(vec2(-.98,-1.17),vec2(-.43,-.52),17.,.96);
 crown(vec2(.95,1.18),vec2(.53,.76),21.,.52);
 col=coverage>=1.||under>=1.?vec3(0.):sky();
 if(coverage>0.)col=mix(mix(col,vec3(.014,.041,.013),under),shade(),coverage);
 else if(under>0.)col=mix(col,vec3(.014,.041,.013),under);
 float r=length(p-sun);
 col*=1.17-.52*length(p);
 float shaft=noise(vec2((p.x-.62*p.y)*11.+.26*sin(T),.72*p.y));
 col+=vec3(.12,.109,.055)*shaft*shaft*exp(-2.6*r);
 if(uLightMode==2)col*=vec3(1.3,.76,.43);
 if(uLightMode!=1)col+=vec3(1.,.73,.35)*(uLightMode==3?1.7:1.)*(.38*exp(-6.*r)+2.*exp(-21.*r));
 col+=vec3(.007,.012,.015);
 col=clamp((col*(2.51*col+.03))/(col*(2.43*col+.59)+.14),0.,1.);
 col=pow(col,vec3(.454545));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}
