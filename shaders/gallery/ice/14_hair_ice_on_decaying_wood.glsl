#version 300 es
// Hair ice on decaying wood: projected damp bark-free decaying broadleaf branch on a
// mossy forest floor extruding parted, curving, silky combed locks of fine
// parallel hair-ice filaments (ice segregation stabilized by Exidiopsis effusa),
// with peeled mossy bark remnants, dark wet wood-ray grain, Kajiya-Kay
// anisotropic silk sheen, and cool misty woodland translucency.
// Standard uniforms: uResolution, uTime, uOpen, uLightMode, uCamMode.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;
// David Hoskins hash without sine and Krzysztof Narkowicz ACES fit.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ice-lib-14-hair-ice-on-decaying-wood
float h(vec2 p){
 vec3 q=fract(p.xyx*.1031); q+=dot(q,q.yzx+33.33); return fract((q.x+q.y)*q.z);
}
float n(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(h(i),h(i+vec2(1,0)),f.x),mix(h(i+vec2(0,1)),h(i+1.),f.x),f.y);
}
float f(vec2 p){return n(p)*.5+n(p*2.13+12.)*.27+n(p*4.31)*.15+n(p*8.9)*.08;}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float px,light;
vec3 col;
vec3 forest(vec2 p){
 vec2 q=p+f(p*3.)*.11;
 float a=f(q*3.),b=f(q*6.+22.);
 vec3 c=mix(vec3(.011,.019,.018),vec3(.155,.196,.154),a*a*b*2.);
 c=mix(c,vec3(.15,.058,.015),smoothstep(.51,.86,b)*(1.-smoothstep(-.38,.25,p.y)));
 for(int i=0;i<38;i++){
 float k=float(i);
 vec2 v=vec2(h(vec2(k,4)),h(vec2(k,5)))*vec2(1.8,1.3)-vec2(.9,.65);
 float r=.019+.06*h(vec2(k,9));
 c+=vec3(.78,.91,.92)*(.01+.12*sq(h(vec2(k,6))))*(1.-smoothstep(.53,1.39,length(v-p)/r));
 }
 return c*.47;
}
float center(float x){return -.265+.027*sin(x*6.+.8)+.036*x;}
float radius(float x){return .155-.03*x+.015*sin(11.*x);}
float grain(vec2 p){
 p.y+=.013*(f(p*vec2(7,14))-.5)+.004*(n(p*60.)-.5);
 float g=f(p*vec2(14,140));
 float split=smoothstep(.59,.79,f(p*vec2(6,56)+5.));
 return .44*g+.22*n(p*vec2(42,460))+.34*f(p*vec2(8,31))-.32*split;
}
void branch(vec2 p){
 float x=p.x,r=radius(x),y=p.y-center(x);
 float s=y/r;
 float edge=r-abs(y)+.027*(f(vec2(x*38.,sign(y)))-.5);
 float a=asin(clamp(s,-.999,.999));
 vec2 q=vec2(x,.16*a);
 float rot=f(q*vec2(32.,67.)+f(q*45.)*1.4);
 float pits=f(q*vec2(145.,241.)+rot*2.);
 q.y+=.012*(rot-.5)+.004*(pits-.5);
 float g=grain(q),b=f(q*vec2(8.,25.)+63.);
 float bark=smoothstep(.42,.52,b+.28*smoothstep(.34,.6,abs(x))-.37*smoothstep(-.1,.7,s));
 bark*=smoothstep(.31,.44,abs(x))+(1.-smoothstep(.31,.44,abs(x)))*(1.-smoothstep(.02,.17,s)); float moss=smoothstep(.5,.74,f(q*30.+7.))*bark;
 vec3 c=mix(vec3(.17,.076,.04),vec3(.06,.031,.021),bark);
 c=mix(c,vec3(.113,.14,.041),moss);
 vec2 slope=vec2(grain(q+vec2(.001,0)),grain(q+vec2(0,.001)))-g;
 vec3 N=normalize(vec3(-4.*slope.x,s-3.*slope.y,cos(a)+3.*s*slope.y));
 vec3 L=normalize(vec3(light,.74,.43));
 float occ=1.-.9*bell((x+.06)/.36)*smoothstep(.05,.59,s);
 occ*=.27+1.35*smoothstep(.19,.82,rot)*(.13+1.64*pits);
 N=normalize(N+vec3(pits-.5,rot-.5,0.)*1.6);
 float wet=pow(max(0.,dot(N,normalize(L+vec3(0,0,1)))),35.);
 c=(c*(.14+max(0.,dot(N,L)))*(.07+4.*sq(max(g,0.)))+wet*vec3(.28,.34,.38)*(.2+g))*occ;
 col=mix(col,c,smoothstep(-px,px,edge));
}
// Invert concentric growth arcs, with separate length, packing and scattering per wood ray.
void sheet(vec2 p,float id,float x,float y,float R,float w,float sweep,float side){
 float surface=center(p.x)+radius(p.x);
 float lift=p.y-surface;
 // Let the paths leave the uneven cambium, gradually freeing them of its slope.
 float height=mix(lift,p.y-center(x)-radius(x),smoothstep(.0,.24,lift));
 vec2 d=vec2(side*(p.x-x)-R,height+y+.015*(n(vec2(p.x*82.,id))-.5)*(1.-smoothstep(-y,.002,lift)));
 d.x+=.014*sin(14.*d.y+id)*smoothstep(0.,.19,d.y);
 d.y*=1.+.17*sin(id*4.2);
 if(d.y<=0.)return; float t=atan(d.y,-d.x+1e-7);
 if(t<0.||t>3.1)return;
 float r=length(d);
 float u=r-R+(.011*sin(3.*t+id)+.002*sin(8.*t+id*7.)+.0007*sin(16.*t+id))*smoothstep(.0,.76,t);
 u+=.012*(n(vec2(t*2.6+id,r*21.))-.5)*smoothstep(0.,1.,t);
 if(abs(u)>w*1.21)return;
 float seed=id*47.;
 float z=u/w;
 float tuft=n(vec2(u*58.,seed));
 float mass=n(vec2(u*139.,seed));
 float ray=n(vec2(u*430.,seed));
 float hair=n(vec2(u*1110.,seed));
 float end=min(3.03,sweep*(.65+.24*tuft+.13*mass+.13*ray+.16*hair-.28*z*z)*(1.+.2*clamp(uOpen,0.,1.)));
 end=min(end,3.10-asin(clamp((y+.047)/max(r,.001),0.,.98)));
 float dens=smoothstep(.001,.024+.085*mass,t)*(1.-smoothstep(end-.05,end+.012,t))*(1.-smoothstep(.67,1.15,abs(z)));
 float a=dens*(.09+.24*ray+.61*hair)*(.41+.73*mass)*(.6+.52*tuft);
 vec3 T=normalize(vec3(side*sin(t),cos(t),.25*z));
 float shine=dot(T,normalize(vec3(light,.53,1.)));
 float spec=bell(shine*7.)+.47*bell(shine*2.9);
 float frost=.18+.27*tuft+.32*mass+.52*hair+.24*ray;
 frost*=.78+.24*n(vec2(u*39.,t*1.8+id))+.15*sin(3.*t+id+z);
 vec3 c=vec3(.49,.65,.81)*(.52+.39*sin(t)+.18*z)*frost*frost+
 vec3(1.,.97,.87)*spec*(.21+hair)*frost;
 c*=.10+.79*smoothstep(0.,.69,t);
 c*=.63+.45*smoothstep(-.95,.53,z)+.21*tuft;
 if(uLightMode==3)c*=.65+1.65*smoothstep(.3,1.,t/end);
 col=mix(col,c,min(a,.985));
}
void lock(vec2 p,float id,float x,float y,float R,float w,float sweep,float side){
 sheet(p,id+8.4,x,y,R,w*1.12,sweep*.86,side);
 sheet(p,id+4.1,x+.013,y+.013,R*.91,w*.91,sweep*1.03,side);
 sheet(p,id,x,y+.026,R,w,sweep,side);
}
vec3 sampleScene(vec2 offset){
 px=(uCamMode==1?.43:1.)/min(uResolution.y,uResolution.x*.75);
 vec2 uv=(gl_FragCoord.xy+offset-.5*uResolution)*px;
 vec2 p=mat2(.982,-.189,.189,.982)*uv+(uCamMode==1?vec2(-.14,-.078):vec2(0));
 light=-.42+.86*cos(6.2831853*fract(uTime/3.));
 if(uLightMode==2)light=1.92+.36*light;
 if(uLightMode==3)light=-1.63+.42*light;
 col=forest(p);
 branch(p);
 lock(p,1.,-.236,.022,.269,.103,2.58,1.);
 lock(p,2.,.224,.023,.153,.059,2.15,1.);
 lock(p,3.,-.314,.021,.128,.056,2.21,-1.);
 lock(p,4.,.037,.04,.186,.063,2.04,1.);
 lock(p,5.,-.171,.055,.235,.106,2.54,1.);
 lock(p,6.,.217,.063,.099,.043,1.73,-1.);
 lock(p,7.,-.122,.086,.134,.056,2.27,1.);
 return col;
}
void main(){
 vec3 linear=.25*(sampleScene(vec2(-.375,.125))+sampleScene(vec2(.375,-.125))+
                  sampleScene(vec2(.125,.375))+sampleScene(vec2(-.125,-.375)));
 vec3 c=max(linear,vec3(0))+.003;
 c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(pow(clamp(c,0.,1.),vec3(.454545)),1.);
}
