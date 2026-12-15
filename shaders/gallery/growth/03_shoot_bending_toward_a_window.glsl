#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
float px,g,light,dir,H;
vec2 top;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float mask(float d){return 1.-smoothstep(-px,px,d);}
float hash(vec2 p){
 vec3 a=fract(p.xyx*vec3(.1031,.1030,.0973));
 a+=dot(a,a.yzx+33.33);return fract((a.x+a.y)*a.z);
}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fb(vec2 p){return .5*noise(p)+.28*noise(p*2.13)+.15*noise(p*4.8)+.07*noise(p*11.3);}
vec3 glass(vec2 p){
 float x=p.x+.046*p.y;
 float pane=smoothstep(-.32,.03,x)*(1.-.89*exp(-sq((x-.26)/.069)))*(1.-.7*exp(-sq((p.y-.08)/.055)));
 float n=fb(p*4.+4.);
 float sun=exp(-4.6*length(p-vec2(light,.4)));
 vec3 c=mix(vec3(.004,.013,.017),vec3(.071,.15,.127),pane*n*(1.3+p.y));
 c+=vec3(1.,.63,.24)*sun*(.12+pane*(n+.3));
 // Jittered aperture images, supported entirely within each cell.
 for(int i=0;i<3;i++){
  vec2 q=p*(5.1+float(i)*2.83)+float(i)*31.37;
  vec2 id=floor(q);
  float seed=hash(id);
  float r=.075+.298*seed;
  vec2 off=(vec2(hash(id+7.),hash(id-3.))-.5)*(.98-2.6*r);
  float d=length(fract(q)-.5-off)/r;
  c+=vec3(1.,.83,.48)*(.013+sun*.41)*(.26+pane)*sq(hash(id+2.))*(1.-smoothstep(.48,1.29,d));
 }
 return c*(uLightMode==2?.43:uLightMode==3?1.8:1.);
}
// Primitive of the growth slope. Each height is laid down once.
float axis(float h){
 // Normalized light travel at deposition is (h-.32)/.267.
 // Integrate the affine curvature response twice for the auto sweep.
 float t=max(h-.32,0.);
 return -.107-.37*h+.54*h*h+(dir+(uOpen==0.?4.8*t:0.))*t*t;
}
void stalk(inout vec3 c,vec2 p){
 float h=p.y+.36;
 if(h>H+.016)return;
 float r=.018-.011*h+.002*exp(-sq((h-H)/.025));
 float t=max(h-.32,0.);
 float s=-.37+1.08*h+(2.*dir+(uOpen==0.?14.4*t:0.))*t;
 float x=(p.x-axis(h))*inversesqrt(1.+s*s)/r;
 float d=(abs(x)-1.)*r;
 if(h>H-.044 && dot(p-top,vec2(s,1.))>0.)d=length(p-top)-.0135;
 if(d>.014)return;
 // Tapered epidermal hairs along the flanks.
 if(d>0. && h<H-.019){
  float l=(h+.33*d)*141.;
  float a=hash(vec2(floor(l),sign(x)));
  float f=d/(.001+.012*a*a);
  float hair=abs(fract(l)-.31-.32*a-(.41*a-.24)*f);
  c+=vec3(.93,.76,.32)*max(0.,1.-f)*a*smoothstep(0.,.8,h+.15)*(1.-smoothstep(.0,.04+px*133.,hair))*.24;
 }
 if(d>px)return;
 float n=fb(vec2(x*11.,h*42.));
 float u=x*tanh(6.*(light-top.x));
 float a=sat(.46+.5*u+.39*(n-.5));
 vec3 m=mix(vec3(.011,.033,.009),vec3(.44,.58,.076),a*a);
 m+=vec3(1.,.76,.19)*exp(-sq((u-.88)/.15))*.78;
 m=mix(vec3(.16,.043,.014)*(n+.26),m,smoothstep(.01,.21,h));
 c=mix(c,m*(.18+.82*smoothstep(.01,.11,h))*(1.-.58*exp(-sq((H-h)/.037))),mask(d));
}
// Window reflection, dark meniscus and opposite internal caustic.
void dew(inout vec3 c,vec2 q,float r){
 if(max(abs(q.x),abs(q.y))>1.65*r)return;
 vec2 z=q/r;
 float a=length(z);
 c*=1.-.55*exp(-3.*dot(z+vec2(.29,.54),z+vec2(.29,.54)));
 vec3 m=c*(.21+.39*max(0.,-z.y));
 m+=vec3(.88,1.,.39)*exp(-11.*sq(a-.69))*sat(-z.y-.46*z.x);
 m+=vec3(.36,.41,.29)*exp(-sq((a-.94)*16.));
 m+=vec3(3.,2.9,2.32)*exp(-49.*dot(z-vec2(.7*light,.48),z-vec2(.7*light,.48)));
 c=mix(c,m,mask((a-1.)*r));
}
void blade(inout vec3 c,vec2 p,float side,float len,float rise,float arch,float width){
 vec2 q=p-top;
 float t=q.x*side/len;
 if(t>1.||t<-.008/len)return;
 if(t<0.){
  float cap=length(q)-.006;
  c=mix(c,vec3(.095,.154,.019)*(.8+q.y*53.),mask(cap));
  return;
 }
 float y=q.y-rise*t-arch*t*(1.-t);
 float unfold=smoothstep(.105,.38,t);
 float w=.006*(1.-unfold)+unfold*width*pow(max(.00001,sin(3.14159*t)),.74)*(.46+1.05*t);
 if(abs(y)>w*1.58+.005)return;
 float v=y/max(.0001,w);
 float curl=sin(8.*t+side*1.6);
 v*=1.+.29*curl*sign(v);
 y=v*w;
 float fleck=fb(vec2(t*31.,v*6.));
 float d=abs(y)-w*(1.+.055*(fleck-.5)+.034*sin(t*24.+side));
 if(d>px)return;
 float b=abs(v);
 float k=t*(7.6+.6*side)-b*(1.14+.63*t)+.23*v+.18*sin(12.*t+side)+.17*fleck;
 float capillary=abs(fract(v*11.+.5*sin(k*4.)+fleck*1.4)-.5);
 float vein=abs(fract(k)-.5);
 float secondary=exp(-sq(vein/.047))*(1.-smoothstep(.54,1.,b));
 float mainRib=exp(-sq(y/(.0028-.002*t)));
 float n=fb(vec2(t*6.,v*2.)+side);
 float pores=noise(vec2(t*265.,v*49.));
 float a=.024+.38*n+.31*fleck+.16*v+.075*sin(6.28*k)+.21*t+.155*pores+.13*curl;
 a+=.09*exp(-sq(capillary/.107))+.08*exp(-sq((vein-.12)/.08));
 vec3 m=mix(vec3(.009,.051,.006),vec3(.35,.58,.015),sat(a*a));
 m+=vec3(.46,.39,.061)*(mainRib*.74+.54*secondary*unfold+.92*exp(min(0.,d*680.)));
 m*= (.43+.57*smoothstep(.0,.26,t))*(side>0.?1.17+.31*light:.72-.36*light);
 m=mix(vec3(.095,.154,.019)*(.8+y*53.),m,smoothstep(0.,.046,t));
 if(uLightMode==2)m*=.42+1.2*b;
 if(uLightMode==3)m*=1.55;
 if(side>0. && len>.1){
  dew(m,vec2((t-.575)*len,y+.019),.012);
  dew(m,vec2((t-.649)*len,y+.023),.0043);
  dew(m,vec2((t-.808)*len,y-.011),.006);
 }
 c=mix(c,m,mask(d));
}
void earth(inout vec3 c,vec2 p){
 if(p.y>-.22)return;
 float crust=fb(p*14.);
 float grit=fb(p*192.);
 vec3 sum=vec3(0.);
 float tr=1.;
 for(int i=3;i>=0;i--){
  float j=float(i);
  float rim=fb(vec2(p.x*14.,31.*j));
  float d=p.y+.281+.037*j-.114*(rim-.5)-.009*(noise(vec2(p.x*141.,j))-.5);
  if(d>.011)continue;
  float sc=24.+6.*j;
  vec2 q=p*sc+31.*j;
  float best=10.,seed=0.;
  vec2 uv=vec2(0.);
  for(int x=-1;x<=1;x++)for(int y=-1;y<=1;y++){
   vec2 id=floor(q)+vec2(x,y);
   float a=hash(id);
   vec2 f=q-id-.2-.6*vec2(a,hash(id+11.));
   float z=length(f)-.29*a;
   if(z<best){best=z;seed=a;uv=f;}
  }
  d+=.011*(best-.29)+.006*(grit-.5);
  float a=sat(.35+uv.y+uv.x*.38+.85*(grit-.5));
  vec3 m=vec3(.18,.082,.038)*(.16+seed*seed)*a*a*(.22+grit)*1.75*(.3+crust)*exp(-max(0.,best-.19)*9.);
  m+=vec3(.004,.003,.003);
  float alpha=smoothstep(-.002,.002,-d);
  sum+=tr*alpha*m;
  tr*=1.-alpha;
  if(tr<.001)break;
 }
 c=sum+c*tr;
}
vec3 aces(vec3 x){return clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.);}
void main(){
 float phase=fract(uTime/3.);
 g=.5-.5*cos(6.2831853*phase);
 H=.32+.267*g;
 light=uOpen==0.?mix(-.43,.52,g):mix(-.52,.52,(uOpen-.01)/.99);
 dir=uOpen==0.?.68:1.55*light/.52;
 top=vec2(axis(H),H-.36);
 float zoom=uCamMode==1?2.5:1.;
 vec2 p=(gl_FragCoord.xy-.5*uResolution)/uResolution.y/zoom;
 if(uCamMode==1)p+=top+vec2(.092,.051);
 px=.72/uResolution.y/zoom;
 vec3 c=p.y<-.36?vec3(.006):glass(p);
 earth(c,p);
 
 blade(c,p,-1.,.164+.153*g,.145-.199*g,.39,.065);
 blade(c,p,1.,.048,.118,.036,.023);
 stalk(c,p);
 blade(c,p,1.,.19+.17*g,.187-.086*g,.24,.079);
 if(p.y<-.27)c*=1.-.76*exp(-sq((p.x+.11)/.056)-sq((p.y+.355)/.029));
 if(p.y<-.3)c=mix(c,vec3(.006,.004,.003)+vec3(.043,.019,.006)*fb(p*69.),smoothstep(-.385,-.32,-.72-p.y+.07*(noise(p*26.)-.5)));
 c*=1.-.47*dot(p,p);
 c=pow(aces(max(c,vec3(.002))),vec3(.45455));
 c+=(hash(gl_FragCoord.xy)-.5)*.016;
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
