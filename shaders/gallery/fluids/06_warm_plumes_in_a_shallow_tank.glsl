#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;

const float TAU=6.283185307;
float sq(float x){return x*x;}
float G(float x){return exp2(-x*x);}
float hash(vec2 p){
 vec3 q=fract(p.xyx*vec3(.1031,.1030,.0973));
 q+=dot(q,q.yzx+33.33);
 return fract((q.x+q.y)*q.z);
}
float n(vec2 p){
 vec2 i=floor(p),f=p-i;
 f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y)-.5;
}
float phase;
float source(float t){return (1.-.89*uOpen)*(.361*sin(TAU*t-1.95)+.045*sin(2.*TAU*t));}
vec2 roll(vec2 p,vec2 c,float r,float a){
 vec2 d=p-c;
 float t=a*exp2(-dot(d,d)/(r*r));
 return c+mat2(cos(t),sin(t),-sin(t),cos(t))*d;
}
vec3 plume(vec2 p,float birth,float seed,float depth){
 float age=fract(phase-birth);
 float h=age*(1.07+.12*sin(seed)+.087*depth)-.018;
 h-=.78*max(h-.736,0.);
 float w=.022+(.085+.023*cos(seed))*sqrt(age);
 float x=source(birth)+age*.17*sin(seed+1.);
 float turn=cos(seed*3.);
 float trail=clamp((h-p.y)*1.1,0.,age);
 float axis=mix(x,source(birth+trail*.59),smoothstep(.0,.41,h-p.y)*.72);
 vec2 q=(p-vec2(axis,h))/w;
 // Cull cold tails before the four inverse vortex maps.
 if(abs(q.x)>4.8 || q.y>3.6 || q.y< -10.)return vec3(0);
 float strength=smoothstep(0.,.074,age)*(1.-smoothstep(.62,1.,age));
 float side=sin(seed)+.48*depth;
 q.x+=depth*(.32+.19*sin(2.*q.y+seed));
 q.y+=.25*turn*q.x;
 q+=.24*vec2(n(q*1.7+seed),n(q*1.8-seed));
 q.x+=.24*sin(q.y*1.84+seed+age*4.);
 q=roll(q,vec2(1.24,-.66),.62,4.+side);
 q=roll(q,vec2(-1.13,-.7),.57,-4.+side);
 q=roll(q,vec2(.73,.03),.93,4.9+1.6*side+age*3.+turn);
 q=roll(q,vec2(-.69,.11),.91,-4.8+1.4*side-age*3.-turn);
 float spine=q.x+.19*sin(3.*q.y+seed);
 float d=spine/(.225+.38*G(q.y*.68)+.08*sin(4.*q.y+seed));
 if(abs(d)>5. || q.y>2. || q.y< -8.)return vec3(0);
 float a=G(max(0.,q.y)*1.8)*G((q.y+1.)*.32);
 float layer=n(vec2(d*3.,q.y*.72+seed));
 float body=G(d)*(.64+layer*.64)+.17*G((abs(d)-1.02)*4.)+.07*G((abs(d)-1.42)*7.);
 float fine=n(vec2(d*13.,q.y*2.+seed));
 float mass=strength*a*(body*(1.+.69*fine)+.107*G(d*.59));
 return vec3(mass,mass*age,mass*(layer+.26*depth));
}
vec3 aces(vec3 x){return clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.);}
void main(){
 phase=fract(uTime/3.);
 float t=TAU*phase;
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec2 p=uv+vec2(0,.435);
 if(uCamMode==1)p=uv*.41+vec2(source(phase-.4),.43);
 float X=p.x,Y=p.y;
 float s=source(phase);
 float ripple=.0025*sin(X*27.+t)+.0015*sin(X*54.-t)+.001*n(p*122.);
 float top=.877+ripple;
 float air=max(Y-top,0.),floorD=max(-Y,0.);
 p.y-=2.75*air+air*.42*sin(X*190.+t);
 p.y+=2.5*floorD;
 p.x+=air*14.*ripple+floorD*.08*n(p*vec2(40,640));
 // Circular offset keeps small scales continuous at the wrap.
 vec2 flow=vec2(p.x*8.+sin(t),p.y*8.+cos(t));
 vec2 warp=vec2(n(flow),n(flow+54.));
 flow=flow*2.25+warp;
 warp+=.47*vec2(n(flow),n(flow-22.));
 flow=flow*2.3;
 warp+=.18*vec2(n(flow),n(flow+15.));
 flow=flow*2.1+warp;
 warp+=.09*vec2(n(flow),n(flow+28.));
 vec2 q=p+warp*(.024+.084*p.y);
 vec3 m=vec3(0);
 for(int i=0;i<7;i++){
  float k=float(i);
  for(int j=0;j<5;j++){
   float depth=float(j)*.5-1.;
   vec3 dyeSlice=plume(q,(k+.16*sin(k*4.))/7.,k*13.73+2.,depth);
   m+=dyeSlice*(.17+.29*G(4.*depth));
  }
 }
 float heat=G((p.x-s)*14.);
 // Advect residual heat off the moving contact strip.
 float hotX=source(phase-p.y*.79);
 float foot=G((q.x-hotX)*18.)*exp2(-p.y*27.);
 m*=smoothstep(-.008,.024+.24*m.y/(m.x+.001),p.y);
 float density=m.x+foot;
 float old=m.y/(.0001+m.x);
 vec3 bg=vec3(.003,.012,.024)+vec3(.012,.093,.124)*sq(p.y+.14)*G((X+.21)*1.66);
 float beam=n(vec2(17.*X-3.*p.y,p.y*.63));
 bg*=1.+.28*beam;
 vec3 dye=mix(vec3(2.6,.84,.125),vec3(.78,.06,.045),smoothstep(.05,.78,old));
 
 if(uLightMode==2)dye*=.38+1.52*smoothstep(-.4,.37,X);
 if(uLightMode==3){bg*=4.;dye*=.37;}
 float tr=exp2(-density*2.3);
 vec3 c=bg*tr+dye*(1.-tr)*(.14+1.36*tr)*exp2(2.7*m.z/(.23+m.x));
 float lamp=uLightMode==1?.22:1.;
 c+=vec3(1.,.28,.053)*foot*lamp;
 // Suspended scatterers cross a narrow lateral light sheet.
 vec2 cell=(p+vec2(.006*sin(t+Y*14.),.012*cos(t+X*19.)))*36.;
 vec2 id=floor(cell);
 float r=hash(id);
 vec2 delta=fract(cell)-.18-.64*vec2(hash(id+25.),hash(id-33.));
 float fleck=exp2(-dot(delta,delta)*(130.+620.*r))*smoothstep(.67,1.,r);
 c+=fleck*(vec3(.048,.12,.14)*(.46+p.y)+vec3(.56,.21,.06)*density);
 
 c*=exp2(-air*95.-floorD*83.);
 float caustic=n(vec2(X*43.,Y*460.)+ripple*86.);
 c+=vec3(.09,.3,.34)*(.64+caustic)*G((Y-top+.009)*110.);
 c+=vec3(.035,.08,.095)*(.65+caustic)*G((Y+.016)*99.);
 c+=vec3(.9,.26,.04)*(.6+caustic)*heat*G((Y+.017)*65.);
 c+=vec3(.07,.31,.38)*(.52+.45*sin(X*12.))*G((Y-top)*590.);
 c+=vec3(.035,.08,.1)*G(Y*700.);
 float bar=1.-smoothstep(.049,.056,abs(X-s));
 float contact=bar*(1.-smoothstep(.004,.006,abs(Y+.002)));
 c=mix(c,vec3(.088,.028,.012),contact*.86);
 c+=lamp*vec3(2.8,1.08,.31)*(G((Y-.002)*580.)*bar+.32*G(Y*91.)*heat);
 c+=vec3(.22,.11,.047)*G((Y+.008)*800.)*bar;
 c+=vec3(.003,.005,.008);
 c=sqrt(aces(c));
 c+=.009*(hash(gl_FragCoord.xy)-.5);
 if(uLightMode==1)c=vec3(dot(c,vec3(.28,.6,.12)));
 fragColor=vec4(c,1.);
}
