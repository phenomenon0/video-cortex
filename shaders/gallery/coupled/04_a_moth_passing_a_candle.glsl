#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
#define S smoothstep
const float tau=6.2831853;
float aa,t,beat,wind,energy;
vec2 light;
vec3 amber=vec3(1.,.395,.092);
float sq(float x){return x*x;}
float g(float x){return exp(-x*x);}
float h(vec2 p){
 vec3 q=fract(p.xyx*vec3(.1031,.103,.0973));
 q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);
}
float n(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(h(i),h(i+vec2(1,0)),f.x),mix(h(i+vec2(0,1)),h(i+1.),f.x),f.y);
}
float f(vec2 p){return .54*n(p)+.27*n(2.13*p)+.13*n(p*4.41)+.06*n(p*9.12);}
float mask(float d){return 1.-S(-aa,aa,d);}
float line(vec2 p,vec2 a,vec2 b,float r,float e){
 vec2 v=b-a;float u=clamp(dot(p-a,v)/dot(v,v),0.,1.);
 return mask(length(p-a-u*v)-mix(r,e,u));
}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
vec3 room(vec2 p){
 vec3 c=vec3(.004,.009,.015)+vec3(.013,.041,.057)*f(p*5.)*(1.-S(-.5,.34,p.x));
 for(int i=0;i<12;i++){
 float j=float(i);vec2 q=p-vec2(h(vec2(j,4.))*1.5-.75,h(vec2(j,2.))*.64-.17);
 float d=length(q)/(.024+.064*h(vec2(j,7.)));
 c+=mix(vec3(.009,.024,.033),amber*.069,step(.73,h(vec2(j,1.))))*(1.-S(.45,1.4,d));
 }
 float y=p.y+.36;
 if(y<.19){
 vec2 uv=vec2(p.x-.5*y,y/(.34-y));
 float w=f(uv*vec2(4,13));
 vec2 grain=uv*vec2(8,113)+w*3.;
 float a=f(grain),b=n(grain*vec2(5,4));
 b=mix(b,.44,S(.008,.163,abs(y)));
 vec3 wood=vec3(.4,.19,.085)*(.13+.7*a*a+.35*w+.27*b);
 float x=p.x-light.x*3.8;
 float spot=energy/(.16+sq(x)+sq(y*3.6));
 vec3 bench=wood*(vec3(.025,.064,.11)+amber*spot*.32);
 bench+=amber*spot*(.03+.35*sq(b)*a)*g(x/(.08+.26*abs(y)));
 float r=length(vec2(p.x,y*5.));
 bench*=.11+.89*S(.181,.288,r);
 bench*=1.-.77*S(.006,.071,-y)*g((p.x-y*wind)/.172);
 bench+=amber*.31*energy*g((x+.08)*6.)*S(.64,.96,b);
 c=mix(c,bench,1.-S(.118,.18,y));
 float dish=length(vec2(p.x,y*6.));
 if(dish>.25)return c;
 float d=max(dish-.214,-y-.032);
 float v=(y+.034*sqrt(max(0.,1.-sq(p.x/.214))));
 vec3 brass=amber*(.018+.19*g((v-.004)*240.)+1.25*g(v*815.)+.43*g((v+.011)*600.))*(.23+.8*n(p*vec2(35,140))+.4*g((p.x+.08)*34.));
 if(v>.007)brass=amber*(.021+.37*S(.135,.213,dish)*energy)*(.42+.53*b+.55*g((dish-.205)*320.));
 brass*=.43+.57*n(p*vec2(24.,61.))+.87*g((p.x+.111)*46.)+.74*g((p.x-.155)*71.);
 c=mix(c,brass,mask(d-.002));
 }
 return c;
}
// Local bounds also contain the flame at maximum deflection.
vec3 candle(vec3 c,vec2 p){
 if(p.y<-.38||p.y>.28||p.x<-.15||p.x>.19)return c;
 float x=p.x;
 if(p.y<.047&&abs(x)<.144){
 float grit=n(p*502.);
 float r=.115+.008*f(p*17.)+.0007*grit;
 float z=sqrt(max(0.,1.-sq(x/r)));
 float edge=.011*sin(31.*x+1.)+.013*f(p*42.)-.025*z;
 float y=p.y-edge;
 float d=max(abs(x)-r,max(y-.039*z,-p.y-.354-.019*z));
 float top=S(-.002,.002,y);
 float drip=1.;
 for(int i=0;i<9;i++){
 float j=float(i);
 float dx=x+.116-j*.029+.002*sin(j*3.+p.y*43.)+.015*(h(vec2(j,7.))-.5);
 float tail=y+.004+.194*sq(h(vec2(j,9.)))*(.5+.5*cos(3.*j));
 float a=.003+.012*sq(h(vec2(j,6.)));
 drip=min(drip,length(vec2(dx,max(0.,-tail)))-a*(1.+.47*g(tail*87.)));
 }
 d=min(d,max(abs(x)-r-.003,max(drip,y)));
 float facing=.48+.5*z+.31*x/r*wind;
 float lit=energy*exp(9.*min(0.,y))*(.24+facing);
 vec3 wax=vec3(.013,.021,.03)*(.45+.8*z)+vec3(1.,.32,.067)*lit*(.41+.38*f(p*25.));
 wax+=vec3(1.,.62,.22)*energy*exp(min(0.,y)*30.)*.43;
 wax*=.33+.67*z;
 wax*=1.-.46*g((drip-.003)*172.)+.26*g((drip+.004)*350.);
 wax+=vec3(.5,.32,.17)*g((drip+.003)*1100.)*S(.53,.88,n(p*43.));
 wax+=vec3(.14,.18,.23)*g((x+.114)*350.);
 wax=mix(wax,amber*energy*((.46+1.82*g(x*24.)+.84*g(y*410.))*(1.-.86*g((p.y-.007)*106.)*g(x*21.))+2.*g((p.y+.003)*430.)*g(x*89.)),top);
 wax*=.88+.14*grit+.1*n(p*126.);
 c=mix(c,wax,mask(d));
 }
 if(p.y<-.007)return c;
 vec2 q=p-vec2(.004*sin(p.y*89.),.021);
 float wick=max(abs(q.x)-.004,abs(q.y)-.024);
 c=mix(c,vec3(.025,.008,.004)+amber*2.*S(.031,.047,p.y),mask(wick));
 float u=(p.y-.023)/(.235-.048*wind+.007*sin(t*5.));
 float center=(.152*wind+.012*sin(t*3.))*u*(.45+.55*u)+.008*sin(7.*u+t*6.)*u;
 float width=.062*sqrt(max(0.,u))*(1.-u)*(1.65-.92*u);
 float a=abs(x-center);
 float fire=(1.-S(width-.002,width+.003,a))*S(0.,.074,u)*(1.-S(.91,1.,u));
 float core=S(.08,.34,u+a*5.);
 vec3 flame=mix(vec3(.12,.24,.76),vec3(5.,2.65,.55)*(1.1-.57*u)+vec3(1.4,1.4,1.)*g((u-.42)*4.),core);
 c=mix(c,flame*(uLightMode==1?.18:1.),fire*(.52+.48*core));
 return c;
}
void wing(inout vec3 c,vec2 p,float side,float flap){
 // Project the two shoulders at different angles. Feather the edge-on stroke.
 float v=sin(flap+side*.25);
 if(abs(v)<.002)return;
 float s=(p.y-.009*side)/(v+.00001);
 if(s<0.||s>.325)return;
 float x=p.x+s*(.22+side*(.42*cos(flap)+.28))+.15*s*s;
 if(x<-.147||x>.102)return;
 vec2 uv=vec2(x,s);
 float dust=h(floor(uv*1250.));
 float noise=f(uv*vec2(104,46));
 float grain=.55+.65*dust+.28*noise;
 float w=.002*(dust-.5)+.003*(noise-.5);
 float k=s/.32;
 float front=.036+.048*sin(k*2.9)-.024*k;
 float back=front-(.081+.064*sin(k*3.71))*(1.-S(.69,1.035,k))*(.4+.6*S(0.,.28,k));
 front-=.025*sq(k)*k;
 back-=.025*sq(k)*k;
 back+=.0017*sin(k*66.)*S(.28,.56,k);
 float d=max(max(x-front,back-x),.33*(k-.968)+.51*abs(x-front+.004))+w;
 float blade=S(.002,.09,abs(v));
 float hd=length((uv-vec2(-.066,.087))*vec2(1.12,.88))-.079+w+.005*sin(s*53.);
 hd=max(hd,-x-.045-1.42*s);
 hd=min(hd,length((uv-vec2(-.035,.053))*vec2(1.48,1.))-.061+w);
 hd=max(hd,-x-.13+.004*sin(s*78.));
 vec3 illum=(side>0.?vec3(.96,.56,.26):vec3(1.75,.72,.28))*energy*(.31+.88*k+.33*cos(flap*2.));
 vec3 hind=mix(vec3(.046,.022,.021),vec3(.99,.145,.21),(1.-S(-.032,-.02,hd+.009*noise))*S(-.072,-.045,hd)*(.55+.41*noise));
 c=mix(c,hind*grain*illum,mask(hd)*blade*S(.0,.016,s));
 float a=front-x;
 float band=(x+.032-.042*k+.012*sin(k*5.))+.014*(noise-.5);
 float vein=abs(fract(5.*k-5.*x+4.8*k*k+.48*sin(4.*k+11.*x)+noise*.085)-.5);
 vec3 base=vec3(.125,.095,.061)*(.32+noise);
 base=mix(base,vec3(.73,.52,.29),1.-S(.013,.021,abs(band)));
 base*=.48+.56*noise+.65*sq(cos(13.*x+6.*k));
 base*=1.-.78*g((band+.021)*139.);
 base+=vec3(.76,.7,.55)*(1.-S(.008,.063,vein))*S(.008,.04,a)*S(.1,.46,k)*(.45+.77*noise);
 base+=vec3(.47,.32,.21)*g((a-.011)*310.);
 base+=.17*g((back-x+.019)*205.)*noise;
 illum*=.65+.4*S(.08,.75,k)+.31*g((a-.014)*41.);
 illum+=vec3(.036,.084,.12)*g((a-.004)*176.);
 // Rib relief, streaks of pale scales and a soft shadow under the costa.
 float scales=n(vec2(1470.*x+42.*k,104.*k+16.*sin(x*24.)));
 base*=.62+.71*scales;
 base+=vec3(.53,.44,.28)*g((band-.016)*421.)*scales;
 base*=1.-.41*g((vein-.083)*21.)*S(.13,.55,k);
 base*=.38+.62*S(0.,.32,k);
 base+=vec3(.61,.46,.32)*g((x-back-.003)*531.)*scales;
 illum*=.74+.52*g((k-.73-.17*cos(flap))*4.);
 illum+=vec3(.09,.18,.29)*S(.55,.91,k)*(1.-S(.0,.03,x-back));
 base+=vec3(.68,.46,.26)*(g(d*390.)+.34*g((d+.009)*370.));
 c=mix(c,base*illum*grain,mask(d)*blade*S(0.,.028,s));
}
vec3 moth(vec3 c,vec2 p,float flap){
 if(abs(p.y)>.34||p.x<-.47||p.x>.31)return c;
 wing(c,p,-1.,flap+.08);
 if(p.x>-.217&&p.x<.16&&abs(p.y)<.11){
 vec3 gold=vec3(1.,.61,.27)*energy*(.79+.37*cos(t-.54));
 for(int i=0;i<2;i++){
 float j=float(i);
 vec2 a=vec2(.049,.014-j*.007),b=vec2(.102,.078-j*.045),e=vec2(.154-j*.027,.082-j*.037);
 float u=clamp((p.x-a.x)/(e.x-a.x),0.,1.);
 float y=mix(mix(a.y,b.y,u),mix(b.y,e.y,u),u);
 c=mix(c,gold*(.16+.62*u),mask(length(vec2(p.x-mix(a.x,e.x,u),p.y-y))-(.00055+.00135*sin(2.91*u))));
 for(int l=0;l<3;l++){
 float k=float(l)+.18*sin(t*3.+j*3.+float(l));
 a=vec2(.025-.023*k,-.014);b=a+vec2(.039-.029*k,-.024-.008*j+.006*sin(k*2.+t));e=b+vec2(-.025-.019*k,-.021+.009*k);
 float m=max(line(p,a,b,.004,.002),max(line(p,b,e,.002,.0015),line(p,e,e+vec2(-.017-.004*k,.005+.007*sin(k*2.+t)),.0014,.0004)));
 c=mix(c,gold*(.062+.12*j+.44*g(length(p-b)*260.)),m);
 }}
 float u=clamp(-p.x/.202,0.,1.);
 float y=p.y+(.028+.024*sin(t+.6))*u*u;
 float fur=n(vec2(p.x*187.,y*922.+9.*sin(p.x*25.+y*51.)));
 float a=.031*sqrt(max(0.,1.-u*u))*(1.+.052*cos(52.*u));
 float d=max(abs(y)-a,max(-p.x-.201,p.x))+.004*(fur-.5);
 float stripe=fract(u*7.8+.22*y/.03+.12*sq(y/.03)+.13*fur);
 vec3 body=mix(vec3(.095,.053,.034),vec3(.83,.66,.48),g((stripe-.74)*4.6)*g((y-.009)*123.)*(1.-u*.65));
 body+=.24*g((y+.014)*166.)*(.31+.74*stripe);
 body*=.46+1.19*g(y*48.);
 body+=.36*g((y-a)*346.)*fur;
 float z=sqrt(max(0.,1.-sq(y/max(.001,a))));
 body+=vec3(.42,.53,.69)*g((y-.023)*251.)*(.21+.79*fur);
 body*=1.-.49*g((stripe-.12)*9.);
 c=mix(c,body*(.21+fur)*gold*(.16+.45*z+.96*S(.014,.031,y)),mask(d));
 float coat=n(vec2(p.x*98.,p.y*711.+7.*sin(p.x*30.+p.y*23.)));
 float thor=length(p*vec2(.65,1.))-.039+.009*(coat-.5)+.005*(fur-.5);
 float head=length(p-vec2(.048,.003))-.027+.005*(fur-.5);
 vec3 hair=mix(vec3(.116,.083,.067),vec3(.89,.78,.61),S(.017,.026,abs(p.y+.009*sin(57.*p.x))));
 c=mix(c,hair*gold*((.12+fur)*(.31+coat))*(.61+1.6*S(.026,.073,p.x)+g(thor*202.)),mask(min(thor,head)));
 vec2 eye=p-vec2(.054,.006);
 c*=1.-.54*g(length(eye)*66.);
 c=mix(c,vec3(.011,.009,.007)+vec3(.051,.082,.105)*g(length(eye-vec2(-.004,.007))*189.)+gold*(.13*g((length(eye)-.012)*500.)+1.85*g(length(eye-vec2(.007,.005))*528.)),mask(length(eye)-.012));
 vec2 palpus=p-vec2(.062,-.014);
 c=mix(c,gold*(.25+.67*fur),mask(length(palpus*vec2(.62,1.))-.008+.003*(fur-.5)));
 vec2 coil=p-vec2(.069,-.022);
 c=mix(c,gold*.16,mask(abs(length(coil)-.007)-.0014));
 }
 wing(c,p,1.,flap);
 return c;
}
void main(){
 t=tau*(fract(uTime/3.)-.4);
 beat=t*9.+.34*sin(t*2.);
 wind=(.5+.5*cos(t-.43))*(.65+.32*cos(beat-.76))*(1.-uOpen);
 energy=1.03-.32*wind+.036*sin(7.*t);
 light=vec2(.052*wind,.112-.031*wind);
 if(uLightMode==2)amber=vec3(1.,.56,.23);
 aa=.85/uResolution.y;
 vec2 p=(gl_FragCoord.xy-uResolution*.5)/uResolution.y;
 vec2 pos=vec2(-.16-.032*(1.-cos(t))+.073*sin(t),.067+.046*sin(2.*t)+.005*cos(beat));
 if(uCamMode==1){p=p*.46+pos+vec2(-.052,.063);aa*=.46;}
 vec2 q=p-vec2(.237,0);
 vec3 c=room(q);
 c=candle(c,q);
 float r=length(q-light);
 c+=vec3(1.,.25,.034)*.07*g(r*4.5)*energy;
 c+=amber*energy*(.016/(.016+r*r)+.53*g(r*12.))*(uLightMode==1?.065:.49);
 if(uLightMode==2)c+=vec3(.018,.039,.065)*(1.-S(-.6,.3,p.x));
 if(uLightMode==3)c+=amber*.68*g(length(p-pos)*4.);
 // Foreshortening over the approach and retreat.
 float size=.89+.11*cos(t);
 c=moth(c,rot(-.31-.22*sin(t))* (p-pos)/size,.151+1.019*cos(beat));
 c=max(c*(1.-.57*dot(p,p)),vec3(.003,.003,.003));
 c=clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
 c=pow(c,vec3(.4545));
 c+=(h(gl_FragCoord.xy)-.5)*.019;
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
