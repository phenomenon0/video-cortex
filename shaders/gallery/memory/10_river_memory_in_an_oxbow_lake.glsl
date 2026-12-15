#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
out vec4 fragColor;

float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
vec4 hash4(vec2 p){
 uvec2 k=uvec2(ivec2(p))*uvec2(1597334677u,3812015801u);
 uvec4 h=k.x+uvec4(0u,1597334677u,0u,1597334677u)+k.y+uvec4(0u,0u,3812015801u,3812015801u);
 h=(h^(h>>16))*2246822519u;
 return vec4(h^(h>>13))*(1./4294967296.);
}
float n(vec2 p){
 vec2 f=fract(p); f=f*f*(3.-2.*f);
 vec4 h=hash4(floor(p));
 return mix(mix(h.x,h.y,f.x),mix(h.z,h.w,f.x),f.y)-.5;
}
const mat2 R=mat2(1.71,1.18,-1.18,1.71);
float fb(vec2 p){
 float v=n(p);p=R*p;v+=.53*n(p);p=R*p;v+=.28*n(p);p=R*p;v+=.15*n(p);
 return v+.08*n(R*p);
}
// Uniform cubic segments by forward differences. Only additions in the inner loop.
void reach(vec2 p,vec2 a,vec2 b,vec2 c,vec2 d,inout vec3 best,float offset){
 const float dt=1./10.;
 vec2 lin=3.*dt*(b-a),quad=3.*dt*dt*(a-2.*b+c),cube=dt*dt*dt*(d-a+3.*(b-c));
 vec2 v=lin+quad+cube,dv=2.*quad+6.*cube;
 vec2 rel=p-a;
 for(int i=0;i<10;i++){
  float f=sat(dot(rel,v)/dot(v,v));
  vec2 r=rel-v*f;
  float dd=dot(r,r);
  if(dd<best.x)best=vec3(dd,offset+(float(i)+f)*dt,sign(r.x*v.y-r.y*v.x));
  rel-=v;v+=dv;dv+=6.*cube;
 }
}
vec3 bed(vec2 p,float m){
 p.x=abs(p.x);
 vec2 top=vec2(0,.25+.085*m), side=vec2(.287+.075*m,.123);
 vec2 neck=vec2(.162-.107*m,-.14);
 vec3 best=vec3(9.,0.,0.);
 if(p.y>-.025)reach(p,top,top+vec2(.196,0),side+vec2(.032,.145),side,best,0.);
 if(p.y>-.32)reach(p,side,side-vec2(.032,.145),neck+vec2(0,.109),neck,best,1.);
 if(p.y<.038)reach(p,neck,neck-vec2(0,.24),vec2(.54,-.095),vec2(.92,-.44),best,2.);
 best.x=sqrt(best.x);
 return best;
}
float crowns(vec2 p){
 return .44*n(p*72.)+.35*n(p*148.)+.21*n(p*314.);
}
vec3 film(vec3 x){return clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.);}
void main(){
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 float t=6.2831853*fract(uTime/3.);
 float age=.5-.5*cos(t),m=smoothstep(.0,.81,age),cut=smoothstep(.57,.76,age),silt=smoothstep(.72,.99,age);
 vec2 p=uCamMode==1?uv*.4+vec2(.015,-.147):uv;
 p.y*=1.13;
 p=mat2(.935,-.355,.355,.935)*p;
 float px=(uCamMode==1?.4:1.)/uResolution.y;
 float cloud=fb(p*3.+vec2(6.,2.));
 float mott=fb(p*17.);
 float fine=fb(p*93.);
 float grit=n(p*594.);
 vec2 q=p+vec2(.061*fb(4.*p+8.),.071*fb(3.6*p-5.))+.008*mott;
 q.y+=.043*sin(p.x*8.+.2);
 vec3 river=bed(q,m);
 float k=river.y;
 float w=.061+.011*mott+.003*fine+.01*uOpen;
 float bar=river.x-w;
 float sand=bar;
 float lake=1.-smoothstep(2.03,2.32,k);
 float plug=bell((k-2.01)*5.6);
 float d=bar+silt*(.018*lake+.087*plug);
 float pass=length((q-vec2(0,-.232))*vec2(.47,1.))-.119*cut+.045-.01*mott-.004*fine;
 float join=sat(.5+.5*(pass-d)/.037);
 d=mix(pass,d,join)-.037*join*(1.-join);
 lake*=join*silt;
 sand=min(sand,d);
 
 // Fade the bias continuously through the thalweg and the new sill.
 float inner=river.z*smoothstep(.0,.056,river.x)*cos(2.55*max(0.,k-.91));
 inner=mix(.15,inner,smoothstep(.0,.86,join));
 float deposit=sat(.40+.48*inner+.89*mott+.19*fine);
 float shelf=mix(sand,d,.48)+.031*mott+.01*fine+.003*grit+.046-.083*deposit;
 shelf=mix(shelf,d+.022*mott+.01*fine,plug*silt);
 float terrace=mix(d+.06,river.x,join)+.011*mott+.002*fine;
 
 float shoal=1.-smoothstep(-.004,.047,shelf);
 float grove=smoothstep(.005,.042,shelf+.054*cloud+.031*fine);
 float h=crowns(p);
 float tuft=n(p*241.+vec2(fine,h)*.82);
 h+=.125*tuft;
 float trees=smoothstep(-.13,.025,h+grove*.69-.45);
 vec2 sun=uLightMode==3?vec2(.26,.966):vec2(-.89,.456);
 float height=trees*(.006+.016*h+.001*fine+.00065*grit+.002*tuft)+.0017*fine+.00032*grit+.001*mott;
 vec2 slope=vec2(dFdx(height),dFdy(height))/px;
 float diff=max(0.,dot(normalize(vec3(-slope,1)),normalize(vec3(sun,uLightMode==2?.16:.58))));
 vec2 dir=mat2(.935,-.355,.355,.935)*sun;
 vec2 grad=vec2(dFdx(d),dFdy(d))/px;
 float facing=clamp(dot(grad,sun),-1.,1.);
 float shade=0.;
 for(int i=1;i<=4;i++){
  float l=float(i)*.0047;
  shade=max(shade,smoothstep(-.04,.09,crowns(p+dir*l)+grove*.52-.39-l*(uLightMode==2?7.:16.)));
 }
 float rings=sin(323.*terrace+3.*mott+1.1*fine);
 vec3 plain=mix(vec3(.102,.154,.058),vec3(.48,.278,.075),sat(.52+mott+fine*.47+.18*rings));
 vec3 crown=mix(vec3(.021,.075,.050),vec3(.143,.187,.060),sat(.28+cloud+.75*mott+h));
 crown=mix(crown,vec3(.85,.329,.035),smoothstep(.16,.42,mott+.41*fine+.22*h+.08*tuft));
 vec3 soil=mix(plain,vec3(.58,.389,.214)*(.88+.09*rings+.26*fine),shoal);
 soil=mix(soil,crown,trees);
 soil*=.79+.41*fine+.38*grit+.42*h;
 soil*=mix(.25,1.,smoothstep(.0,.012,d));
 soil*=1.-.46*sat(facing)*exp(-max(0.,d)*39.);
 vec3 light=uLightMode==2?vec3(2.,.87,.38):vec3(1.48,1.19,.84);
 vec3 land=soil*(vec3(.24,.33,.45)*(.9+.86*h)+light*(1.-.83*shade)*diff*1.43);
 float stream=mix(q.x,sign(q.x)*k*.38,join);
 float current=sin(638.*(d-.002*fine)+7.*mott+sin(54.*stream-3.*t));
 float thread=n(vec2(d*178.+1.4*mott,stream*12.+.37*sin(t)));
 vec3 aqua=mix(vec3(.008,.104,.134),vec3(.04,.283,.264),sat(.5+mott+.22*fine+.115*current+.36*thread));
 aqua=mix(aqua,vec3(.008,.046,.056)+vec3(.021,.043,.035)*mott+.009*fine+.007*thread,lake);
 aqua=mix(aqua,vec3(.48,.421,.228),(.22+.62*deposit)*exp(min(0.,d*(102.-61.*deposit)))*(.84+.32*fine));
 float ripple=n(p*vec2(198,604)+vec2(cos(t),sin(t)))+.38*grit;
 float glint=bell((p.x+.25+.33*p.y+.1*cloud)/(uLightMode==3?.43:.14));
 aqua+=vec3(1.,.84,.58)*glint*(.105+1.64*smoothstep(.32,.67,ripple));
 aqua*=.77+.26*smoothstep(.0,.014,-d)+.108*ripple;
 // A narrow fringe of overhanging crowns breaks up the high bank.
 float fringe=(1.-deposit)*smoothstep(-.02,.14,h+.19*fine);
 float water=1.-smoothstep(-px,px,d+.006*fringe);
 float occlusion=smoothstep(-.024,.0,d+.008*h+.004*fine)*(.32+.66*sat(facing))*(1.-.85*deposit);
 aqua*=1.-occlusion*.92;
 aqua+=vec3(.49,.75,.69)*smoothstep(.33,.62,thread+.17*current+.2*grit)*(1.-lake)*.27;
 vec3 col=mix(land,aqua,water);
 col*=.89+.42*cloud+.18*p.y;
 col+=vec3(.062,.038,.016)*bell((p.x+.52)*3.)*sat(.55+uv.y);
 col*=1.-.46*dot(uv,uv);
 col+=vec3(.006,.011,.019)*(.69+.65*uv.y);
 col=sqrt(film(max(col,vec3(0.))));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1);
}
