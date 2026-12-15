#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;

float rand(vec2 p){
 uvec2 a=uvec2(ivec2(p));
 uint x=a.x*14981713u+a.y*19349663u;
 x=(x^(x>>15))*2246822519u;
 x=(x^(x>>13))*3266489917u;
 return float(x^(x>>16))*2.3283064e-10;
}

float aa;
float fill(float d){return smoothstep(-aa,aa,-d);}
float box(vec2 p,vec2 r,float b){
 vec2 d=abs(p)-r+b;
 return length(max(d,0.))+min(max(d.x,d.y),0.)-b;
}
vec3 gold=vec3(1.,.34,.052),blue=vec3(.24,.59,1.);
float age(float x,float r){
 return fract(fract(uTime/3.)-.32-mix(1.,-1.,uOpen)*(.695*x-.008*r+.025*sin(.22*r)));
}
void main(){
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 float zoom=uCamMode==1?.4:1.;
 vec2 p=uv*zoom+(uCamMode==1?vec2(.08,-.24):vec2(0));
 float k=1.+.43*p.x;
 float v=(p.y-.135*p.x*p.x-.125*p.x)/k;
 float x=log(k)/.43;
 float px=zoom/(k*uResolution.y);
 float row=-log(max(.04,(.56-v)/1.12))/.046;
 float grazing=uLightMode==2?1.:0.,back=uLightMode==3?1.:0.;
 if(uLightMode==1){gold=vec3(.43);blue=vec3(.62);}
 vec3 col=vec3(.006,.014,.024);
 float grain=rand(gl_FragCoord.xy);
 float spot=exp(-18.*(x+.36-v)*(x+.36-v));
 float pool=.22+.94*spot+.49*smoothstep(.3,.63,x);
 // Concourse and cantilever
 float deck=v>.28?.412:.16;
 float z=v-deck;
 float bay=fract(x*6.)-.5;
 aa=px;
 if(z<.045 && z>-.069){
 float pane=rand(vec2(floor(x*60.),0.));
 col+=blue*(.012+.07*step(.006,z)*step(abs(bay),.44));
 col+=gold*(.012+.68*pane*pane)*smoothstep(.005,.029,z)*step(.008,z)*step(z,.027)*step(.04,abs(fract(x*60.)-.5));
 col*=.27+.73*smoothstep(-.028,.002,z);
 float rail=abs(fract(x*31.)-.5);
 col*=1.-.91*fill(max(rail*.032-.001,abs(z-.012)-.015));
 col+=blue*.17*fill(abs(z-.026)-.0008);
 col+=blue*.14*fill(abs(z-.004)-.0008);
 float brace=abs(abs(bay)-.36-1.5*z);
 col+=blue*.075*fill(max(max(.021+z,-.064-z),brace-.028));
 col*=1.-.69*fill(max(abs(z+.039)-.017,brace-.021));
 col+=blue*.09*fill(abs(z+.05)-.0009);
 col+=gold*.85*fill(max(abs(z+.033)-.001,abs(fract(42.*x)-.5)*.02-.002));
 col+=blue*.39*fill(abs(z+.008)-.0015);
 col+=gold*.4*fill(abs(z+.015)-.001);
 }else{
 col+=blue*(.017+.012*sin(450.*z));
 col=max(col,vec3(.005));
 col*=1.-.9*fill(abs(bay+z*.65)*.166-.004);
 }
 float beam=fract(age(x,10.)+.418)-.5;
 float glow=exp(-190.*beam*beam);
 // Paint from the last potentially visible riser to the first.
 for(int i=0;i<3;i++){
 float r=floor(row)-float(i);
 if((r>=19.&&r<25.)||r>=41.)continue;
 float h=1.12*exp(-.046*r);
 float Y=(v-.56+h)/(.046*h);
 if(Y>2.79)continue;
 float X=x/(.064*h)+.5*mod(r,2.);
 float j=floor(X);
 float a=fract(X)-.5;
 vec2 id=vec2(j,r);
 float seed=rand(id),m=fract(seed*263.);
 aa=px/(.064*h)*.72;
 float center=x-a*.064*h;
 float t=age(center,r);
 // Single arrival per lap. Cull inactive cells above their maximum reach.
 if(Y>1.39 && t>.22 && t<.98)continue;
 t=fract(t+.029*(seed-.5));
 float lift=smoothstep(0.,.061,t)*(1.-smoothstep(.095,.196,t));
 float heat=smoothstep(0.,.04,t)*(1.-smoothstep(.09,.24,t));
 float H=1.23+1.41*sin(lift*1.57)+.09*(m-.5);

 float aisle=abs(fract((x-a*.064*h)*2.46+.18)-.5);
 if(aisle<.056){
 if(i==0){
 float stepY=fract(fract(row)*2.);
 float tread=smoothstep(.55,.65,stepY);
 col=blue*(.011+.085*tread)*(.64+.52*seed);
 col+=gold*fill(abs(stepY-.62)-.047)*(.13+.22*glow);
 col*=.45+.55*smoothstep(.0,.032,.058-aisle);
 }
 continue;
 }
 Y+=.24*a*a+.08*a*(m-.5);
 if(Y>H+aa)continue;
 float f=Y/H;
 float w=.439-.23*f*(1.-f);
 vec2 q=vec2(a,Y-H*.5);
 float d=box(q,vec2(w,H*.5),.146);
 float grip=box(vec2(a,Y-H+.19),vec2(.187,.049),.046);
 d=max(d,-grip);
 float b=fill(d);
 float rim=exp(-32.*abs(d));
 float l=sqrt(max(0.,1.-4.*a*a));
 float edge=abs(a);
 float spec=exp(-170.*(a+.286-.1*m)*(a+.286-.1*m));
 float worn=grain;
 vec3 material=mix(vec3(.003,.012,.024),vec3(.023,.091,.12),seed);
 vec3 c=material*(.26+.63*l+.38*m)*(1.-.7*back);
 float side=smoothstep(.27,.38,edge);
 c+=blue*(spec*.116+rim*(.08+.56*f)+side*.052)*(.52+grazing);
 float inset=box(vec2(a,Y-.5*(H-.26)),vec2(w-.091,.5*(H-.48)),.125);
 float seam=exp(-96.*abs(inset));
 c*=pool;
 // Directional sheen on the moulded top lip
 float lip=exp(-52.*abs(Y-H+.053));
 c+=blue*lip*(.19+.82*spec)*pool;
 c+=gold*(heat*(.13+.68*f+spec)*(.46+m)+glow*.048)*(1.-.55*rim);
 c*=1.-.8*seam;
 c+=gold*heat*fill(inset)*(.11+.85*f*f);
 c+=blue*.085*exp(-88.*abs(inset+.023));
 c*=.085+.915*smoothstep(.14,1.,f);
 c*=.54+.46*smoothstep(.02,.16,abs(a)+f-.64);
 c+=gold*heat*.38*seam;
 c+=gold*heat*rim*1.44;
 float vents=box(vec2(mod(a+.042,.084)-.042,Y-.53*H),vec2(.013,.105*H),.013);
 c*=1.-.88*fill(max(vents,edge-.223));
 float bolt=length(vec2(edge-.318,Y-H+.175));
 c=mix(c,vec3(.015)+blue*.65*step(.015,bolt)*step(H-.18,Y),fill(bolt-.032));
 c*=.89+.22*worn;
 col=mix(col,c,b);
 if(Y<.35){
 // pivot and fixed pan
 float pan=box(vec2(a,Y-.123),vec2(.463,.124),.087);
 float pivot=length(vec2(edge-.392,Y-.235));
 vec3 steel=blue*(.03+.3*exp(-51.*abs(pan)))+heat*gold*.18;
 col=mix(col,steel,fill(pan));
 col=mix(col,blue*(.02+.68*exp(-104.*abs(pivot-.048))*step(.224,Y))+heat*gold*.25,fill(pivot-.078));
 }
 }
 // Floodlight array and mist
 aa=px;
 vec2 lamp=vec2(bay/6.,v-.42);
 float L2=dot(lamp,lamp);
 float dots=length(fract(lamp*310.)-.5);
 col+=blue*fill(max(abs(lamp.x)-.026,abs(lamp.y)-.006))*(1.4+6.*(1.-smoothstep(.22,.5,dots)));
 col+=blue*(.25+back)*(.00045/(.00035+L2)+.13*exp(-6.*abs(v-.4)));
 float stair=abs(fract(x*2.46+.18)-.5);
 if(stair<.014 && ((row<18. && row>0.)||(row>25. && row<40.))){
 float rail=stair/2.46;
 float upright=abs(fract(row*.25)-.5);
 float width=v>.18?.0015:.003;
 col*=1.-.7*fill(rail-width*1.8)*fill(upright-.047);
 col=mix(col,blue*(.012+.65*exp(-abs(rail-.63*width)/(.22*width)))+gold*.22*glow,fill(rail-width));
 }
 float shaft=fract((x+.36*v)*3.)-.5;
 float haze=exp(-5.*abs(v-.42));
 col+=blue*haze*(.063+.16*back)*exp(-24.*shaft*shaft);
 col+=gold*glow*.053;
 col*=.97+.06*grain;
 col*=1.-.67*dot(p,p);
 col=max(vec3(.004),col);
 col=(col*(2.51*col+.03))/(col*(2.43*col+.59)+.14);
 col=pow(col,vec3(.4545));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}
