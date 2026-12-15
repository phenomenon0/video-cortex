#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
#define S smoothstep
// All transport uses the same three-second pulse.
float t,f,px,flow,beat;
float sq(float x){return x*x;}
float g(float x){return exp(-x*x);}
float h(vec2 p){
 vec3 a=fract(p.xyx*vec3(.1031,.1030,.0973));
 a+=dot(a,a.yzx+33.33);return fract((a.x+a.y)*a.z);
}
float n(vec2 p){
 vec2 i=floor(p),a=p-i;a=a*a*(3.-2.*a);
 return mix(mix(h(i),h(i+vec2(1,0)),a.x),mix(h(i+vec2(0,1)),h(i+1.),a.x),a.y);
}
float fb(vec2 p){
 mat2 m=mat2(1.75,1.23,-1.23,1.75);
 return .54*n(p)+.27*n(m*p)+.13*n(m*m*p)+.06*n(m*m*m*p);
}
float band(float d,float w){return 1.-S(w-px*.6,w+px*.6,abs(d));}
float sun(vec2 p){
 vec2 a=p*vec2(.011,.022)+vec2(cos(t),sin(t))*.43;
 a+=vec2(n(a*.8),n(a+4.))*1.35;
 float b=n(a)+.32*n(a*2.2+sin(t));
 return .52+.7*b+1.6*g((b-.71)*13.);
}
vec3 water(vec2 p){
 float y=p.y+460.,x=p.x;
 vec2 q=p*.004+vec2(.13*sin(t),0);
 float haze=fb(q),shaft=fb(vec2((x+y*.48)*.011,y*.0008)+.09*cos(t));
 float lit=sq(.15+y*.0011)*(.3+haze)*(.28+shaft*shaft*2.);
 vec3 c=vec3(.005,.026,.032)+vec3(.035,.19,.197)*lit;
 float z=510.-p.y;
 vec2 surf=vec2(x*3.,3600.)/max(z,40.);
 if(p.y>144.){
 float ripple=fb(surf+vec2(sin(t)*.21,cos(t)*.44));
 c+=vec3(.68,1.,.79)*S(190.,472.,p.y+92.*(haze-.5))*sq(S(.22,.79,ripple))*1.37;
 }
 c+=vec3(.33,.43,.24)*g((x+310.+z*.48)*.0024)*exp(-z*.006)*(.23+shaft);
 if(p.y> -84.)return c;
 float bed=S(84.,385.,-p.y+76.*(haze-.5));
 c=mix(c,vec3(.005,.018,.018)+vec3(.08,.095,.066)*haze*haze,bed);
 float shafts=sun(p);
 for(int i=0;i<3;i++){
  float k=float(i),size=115.+84.*k;
  if(p.y> -84.-34.*k)break;
  vec2 a=vec2(x/size+k*8.,(p.y+220.+114.*k)/size);
  float rock=-4.,tone=0.;
  for(int j=-1;j<=1;j++){
   float id=floor(a.x)+float(j);
   float r=h(vec2(id,k+1.37));
   vec2 b=(a-vec2(id+.24+.53*r,.43*h(vec2(k,id+9.))))/vec2(.36+.46*h(vec2(id,8.)),.25+.35*r);
   float d=1.-sq(b.x)-sq(max(0.,b.y));
   float weight=S(-.48,.48,d-rock);
   tone=mix(tone,max(0.,b.y-.4*b.x)*S(-.3,.24,b.y)*(.3+r)*S(-.6,.3,d),weight);
   rock=max(d,rock);
  }
  if(rock<-.75)continue;
  vec2 tex=p*.022+17.*k;
  float m=.68*n(tex)+.32*n(tex*2.5);
  float occlusion=1.-.69*g((x-70.)/373.)*g((p.y+238.)/141.);
  
  vec3 stone=mix(vec3(.009,.045,.045),vec3(.003,.009,.011),k*.5)+vec3(.117,.104,.061)*tone*tone*m*shafts*occlusion;
  c=mix(c,stone,S(-.34,.36,rock+.84*(m-.5))*S(84.+34.*k,122.+34.*k,-p.y));
 }
 return c;
}
// Cubic Hermite interpolation of dorsal and ventral landmarks
vec2 span(float x,float a,float b,vec4 A,vec4 B){
 float u=clamp((x-a)/(b-a),0.,1.);
 return mix(A.xy,B.xy,u*u*(3.-2.*u))+(b-a)*u*(1.-u)*mix(A.zw,-B.zw,u);
}
vec2 shape(float x){
 vec4 a=vec4(15,-7,1.45,-1.47),b=vec4(53,-48,.57,-.42),c=vec4(86,-82,.26,-.27),d=vec4(112,-108,0,.01),e=vec4(86,-76,-.27,.27),l=vec4(39,-34,-.09,.048),r=vec4(42,-37,.21,-.19);
 if(x<44.)return span(x,0.,44.,a,b);
 if(x<140.)return span(x,44.,140.,b,c);
 if(x<368.)return span(x,140.,368.,c,d);
 if(x<605.)return span(x,368.,605.,d,e);
 if(x<816.)return span(x,605.,816.,e,l);
 return span(x,816.,877.,l,r);
}
float flecks(vec2 p,float density){
 vec2 id=floor(p),q=fract(p)-.5;
 float a=h(id),b=h(id+63.);
 q-=.47*(vec2(a,b)-.5);
 float d=length(q+vec2(.4*q.y*(b-.5),0));
 return (1.-S(.07+.105*a,.13+.105*a,d))*S(0.,.08,density-h(id-31.));
}
// Fin membrane parameterized from root to distal rays
void fin(inout vec3 c,float u,float v,float count,float opacity,float spots,vec2 p){
 if(u<-.035||u>1.04||abs(v)>1.09)return;
 float ray=(v+.028*sin(u*4.+v*3.))*count;
 float r=fract(ray),a=h(vec2(floor(ray),count));
 float cut=.37*sq(v+.21)+.091*v;
 if(count==11.)cut=.38*sq(sq(sq(v)))-.047*sq(v);
 if(count==6.||count==5.)cut=.39*(v+.52)+.25*sq(v+.05);
 if(count==2.)cut=.51*v*v;
 float edge=min(min(u,1.-u-.024*a-cut),1.-abs(v)-.16*u*u);
 float mask=S(-.018,.018,edge);
 if(count==7.)mask*=S(.0,.145,u-.067*v*v);
 if(count==5.)mask*=S(.0,.14,u-.11*v*v);
 float vein=.53+.32*g((r-.34)*5.)+.22*g((fract(ray*2.)-.4)*6.)*u;
 vec3 col=mix(vec3(.022,.015,.009),vec3(.19,.084,.028),u)*vein*(.5+a*.56)*sun(p);
 col+=vec3(.15,.14,.097)*band(v+1.-.16*u*u,.038);
 col+=vec3(.021,.036,.023)*u;
 col*=.53+.47*S(0.,.62,u);
 col*=.57+.59*n(p*.08)+.36*n(p*.34);
 if(count==11.)col+=vec3(.08,.114,.084)*g(u*3.)*g(v*1.6);
 if(uLightMode==3)col*=1.69;
 if(uLightMode==2)col*=.63;
 if(count==6.||count==11.||count==2.)col*=vec3(.71,1.15,1.19);
 col*=1.-spots*.84*flecks(vec2(u*7.,ray*.41),.83);
 c=mix(c,col,mask*opacity*(1.-.38*u+.14*vein));
}
vec3 trout(vec2 p,vec3 c){
 if(abs(p.y)>289.||p.x< -8.||p.x>1100.)return c;
 float x=p.x;
 float s=clamp(x*.001,0.,1.);
 float wave=beat-6.7*s;
 float amp=(39.+67.*flow+17.*uOpen)*s*s*s;
 float bend=amp*sin(wave);
 x+=.23*bend+.0022*amp*amp*sq(cos(wave));
 float y=p.y-.51*bend-5.*sin(t+2.*s);
 p=vec2(x,y);
 if(x< -5.||x>1035.||abs(y)>220.)return c;
 float v=(y-3.+.21*(x-842.)*sin(wave)*flow)/(40.+.46*max(0.,x-839.));
 fin(c,(x-828.-22.*v*v)/(135.+42.*v*v),v,11.,.9,1.,p);
 float u=(y-90.)/93.;
 fin(c,u,(x-472.-19.*u)/(87.-39.*u),6.,.88,1.,p);
 fin(c,(y-43.)/32.,(x-747.-22.*(y-43.)/44.)/22.,2.,1.,.3,p);
 fin(c,(-y-40.)/81.,(x-704.+.86*(y+40.))/49.,5.,.88,.3,p);
 float kick=sin(beat+1.);
 fin(c,(x-488.)/104.,(y+88.+(x-488.)*(.53+.13*kick))/34.,5.,.89,0.,p);
 fin(c,(x-191.)/108.,(y+73.+(x-191.)*(.61+.19*sin(t*3.)))/30.,6.,.67,0.,p);
 vec2 profile=shape(x);
 float mid=.5*(profile.x+profile.y),rad=.5*(profile.x-profile.y);
 float d=min(min(rad-abs(y-mid),x-.021*sq(y-4.)),876.-x-.008*y*y);
 if(d>-px){
  float j=clamp((y-mid)/rad,-1.,1.),z=sqrt(max(0.,1.-j*j));
  float grain=h(floor(p*1.4)),m=fb(p*.057),rough=n(p*.36);
  float lat=j+.17-.11*s+.115*(m-.5);
  float head=213.-.004*sq(y-8.)+2.*sin(t*2.);
  float seam=x-head;
  float cheek=1.-S(-2.,5.,seam);
  vec3 skin=mix(vec3(.75,.715,.54),vec3(.17,.26,.18),S(-.72,.41,lat));
  skin=mix(skin,vec3(.054,.081,.035),S(.42,1.,lat));
  float blush=g(lat*4.)*(.57+.34*m);
  skin=mix(skin,vec3(.55,.13,.116),blush);
  skin=mix(skin,mix(vec3(.54,.37,.21),vec3(.072,.092,.044),S(-.83,.61,lat)),cheek);
  skin=mix(skin,vec3(.51,.097,.066),.86*g((x-162.)/46.)*g((y+13.)/43.));
  vec2 sc=vec2(x*.224,asin(j)*rad*.22)+.32*m;
  sc+=.14*vec2(rough,n(p*.17));
  sc.x+=mod(floor(sc.y),2.)*.5;
  vec2 cell=fract(sc)-.5;
  float scale=mix(h(floor(sc)),rough*.47,cheek),rim=cell.x+.94*cell.y*cell.y;
  float nacre=(scale-.5)*.31+.43*g((rim-.32)*9.)-.26*g((rim-.44)*13.);
  nacre*=1.-.61*abs(cell.y);
  skin*=1.+nacre*(1.-cheek)+.39*(rough-.5)+.93*(m-.5)+.3*(grain-.5);
  vec2 st=p*.046+vec2(m,n(p*.039))*.57;
  float spot=max(flecks(st,S(-.36,.65,lat)*.84),flecks(st*1.79+5.,S(-.49,.77,lat)*.49));
  skin*=1.-.94*spot;
  float side=y-mid+.11*rad+.91*(m-.5);
  skin*=1.-.41*band(side,.94)*(.52+.92*rough)*S(205.,239.,x);
  float lip=y-6.+.409*x-.00093*x*x+3.4*g((x-5.)/12.)+3.1*g((x-81.)/16.)-3.*sin(2.*t)*exp(-x*.023);
  float mand=lip+9.+.035*x;
  skin*=1.-.34*g(mand/2.6)*(1.-S(72.,116.,x));
  skin+=vec3(.26,.21,.15)*g((mand+4.)/4.)*(1.-S(74.,126.,x));
  skin*=1.-.84*g(length((p-vec2(40.,21.))*vec2(.64,1.))/3.);
  skin*=1.-.5*g((lip-8.)/1.7)*g((x-58.)/34.);
  float jaw=1.-S(91.,104.,x);
  skin*=1.-.89*band(lip,1.85+1.2*g((x-83.)/17.))*jaw;
  skin+=vec3(.29,.21,.15)*g((lip+5.)/2.5)*jaw;
  skin*=1.-.82*g(seam/3.8)*g(y/83.);
  skin+=vec3(.31,.24,.17)*g((seam+6.)/3.)*g(y/73.);
  float fold=x-125.+.008*sq(y-10.);
  float plate=x-156.+.011*sq(y-15.);
  skin*=1.-.52*g(plate/3.)*g((y+20.)/37.);
  skin+=vec3(.32,.21,.12)*g((plate+5.)/4.)*g((y+22.)/39.);
  skin*=1.-.49*g((seam-9.)/8.)*g((y+34.)/38.);
  skin*=1.-.65*g((y+59.+.36*(x-214.))/19.)*g((x-239.)/45.);
  skin*=1.-.53*g(fold/3.)*g(y/48.);
  float lighting=sun(p)*(.89+.18*cos(wave));
  float belly=S(.44,.98,-j);
  skin=mix(skin,vec3(.86,.801,.671)*(.71+.55*m),belly*.69);
  skin*=1.-.49*belly*belly;
  skin*=1.-.32*g((seam-4.)/6.)*g((y+47.)/27.);
  skin+=vec3(.082,.078,.057)*g((y+39.+.17*(x-71.))/2.4)*g((x-83.)/36.);
  skin*=1.-.56*g((length((p-vec2(78.,22.))*vec2(.86,1.))-17.)/3.);
  
  vec3 N=normalize(vec3(-.71*exp(-max(x,0.)*.012)+.1*(scale-.5),j,z));
  vec3 L=normalize(uLightMode==2?vec3(-1.,.24,.15):vec3(-.42,.83,uLightMode==3?-.6:.48));
  N.x+=.27*s*s*cos(wave)*flow+.14*(m-.5)+cheek*(.15*g((seam+6.)/5.)-.2*g((seam+14.)/9.));
  N=normalize(N);
  float spec=max(0.,dot(N,normalize(L+vec3(0,0,1))));
  vec3 col=skin*(vec3(.045,.091,.098)+vec3(.254,.254,.208)*max(-j,0.)+max(0.,dot(N,L))*lighting*vec3(.94,1.,.78));
  col+=vec3(.24,.38,.37)*pow(spec,39.)*lighting*(.11+scale*scale*1.34);
  col+=vec3(.076,.123,.136)*g((j+.32)*3.)*(.32+.44*rough+.17*scale)*z*(1.-.84*cheek);
  col+=vec3(.13,.28,.23)*pow(1.-z,3.)*max(0.,j)*(uLightMode==3?5.:1.);
  vec2 e=p-vec2(77.,23.);
  float er=length(e)*1.14;
  if(er<31.){
   col*=1.-.75*g((er-20.)/5.);
   vec3 iris=vec3(.43,.29,.118)*(.41+rough)*(.88-e.y*.033);
   iris*=.74+.45*n(normalize(e+vec2(.0001,0))*23.);
   iris*=1.-.85*g((er-17.)/1.7);
   iris=mix(vec3(.002,.006,.007),iris,S(9.4,10.8,length(e+vec2(2,0))));
   iris+=vec3(.12,.21,.19)*g((e.y-8.+.032*e.x*e.x)/3.);
   iris+=vec3(1.6)*g(length(e-vec2(-5,7))/2.4);
   col=mix(col,iris,S(-19.,-17.,-er));
  }
  c=mix(c,col+vec3(.002,.009,.012),S(-px*.65,px*.65,d)*(1.-S(811.,875.,x+.008*y*y+11.*(m-.5))));
 }
 u=(x-203.)/(143.+13.*kick);
 fin(c,u,(y+52.+u*(53.+28.*sin(t*3.+.6)+10.*kick)-15.*u*u)/max(1.,12.+42.*u),7.,.94,.09,p);
 return c;
}
void main(){
 f=fract(uTime/3.);t=6.2831853*f;
 flow=mix(.5-.5*cos(t+.45),1.,.69*uOpen);
 beat=4.*t-.62*sin(t+.45)+uOpen*.23*sin(2.*t);
 px=(uCamMode==1?477.:1190.)/uResolution.x;
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.x;
 vec2 p=uv*px*uResolution.x+(uCamMode==1?vec2(-273.,10.):vec2(0));
 vec3 c=water(p);
 vec2 b=mat2(.996,.089,-.089,.996)*p+vec2(493.+11.*cos(t),6.+10.*sin(t));
 c=trout(b,c);
 // Suspended silt follows the pulse. Near the tail it is deflected into the wake.
 float wake=S(285.,520.,p.x)*g((p.y+48.)/104.)*flow;
 p.y-=wake*27.*sin(beat-p.x*.014);
 c+=vec3(.018,.051,.046)*wake;
 c+=vec3(.014,.029,.021)*S(-340.,450.,p.x)*S(-430.,100.,p.y);
 
 for(int i=0;i<3;i++){
  float k=float(i),size=46.+48.*k;
  vec2 a=p/size-vec2((f-(.117-.08*uOpen)*sin(t+.45))*(16.-4.*k),.23*sin(t+p.x*.009))+k*12.;
  vec2 id=mod(floor(a),vec2(16.-4.*k,74.));
  vec2 q=fract(a)-.5+.48*(vec2(h(id),h(id+14.))-.5);
  float r=h(id+32.);
  c+=vec3(.48,.62,.49)*g(length(q*vec2(.7,1.))*(69.-28.*k))*r*r*r*(.75-.29*k)*(1.-S(.17,.24,length(q)));
 }
 c*=1.06-1.48*dot(uv,uv);
 c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
 c=pow(c,vec3(.4545));
 c+=.012*(h(gl_FragCoord.xy)-.5);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
