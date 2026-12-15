#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float TAU=6.2831853;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float g(float x){return exp(-x*x);}
float hash(vec2 p){
 uvec2 k=uvec2(ivec2(p))*uvec2(1597334677u,3812015801u);
 uint a=k.x^k.y;a=(a^(a>>16))*2246822519u;
 return float(a^(a>>13))*(1./4294967296.);
}
float noise(vec2 p){
 uvec2 i=uvec2(ivec2(floor(p)));
 vec2 f=fract(p);f=f*f*(3.-2.*f);
 uvec4 a=((i.x+uvec4(0,1,0,1))*1597334677u)^((i.y+uvec4(0,0,1,1))*3812015801u);
 a=(a^(a>>16))*2246822519u;
 vec4 v=vec4(a^(a>>13))*(1./4294967296.);
 return mix(mix(v.x,v.y,f.x),mix(v.z,v.w,f.x),f.y);
}
vec3 gold=vec3(1.,.48,.15),ice=vec3(.28,.63,1.);
vec3 metal(float a,float h){
 float t=a+.38*h+(uLightMode==2?1.:uLightMode==3?2.3:0.);
 float x=cos(t),y=sin(t);
 return vec3(.028,.024,.021)+gold*(.13+.12*y+1.8*g((x+.64)*7.)+3.*g((x-.28)*34.)+.4*g((x+.4)*28.))
 +ice*(.08+.9*g((x-.85)*11.)+1.6*g((x+.93)*40.)+.7*g((x+.12)*20.));
}
// ACES filmic fit by Krzysztof Narkowicz, followed by approximate display gamma.
vec3 film(vec3 c){return sqrt(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.));}
void main(){
 vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
 float scale=uCamMode==1?.383:.936,px=2.*scale/uResolution.y;
 const float tilt=.638,up=.770;
 vec2 p=uv*scale-vec2(0,.113);
 if(uCamMode==1)p+=vec2(.44,-.24);
 p.y/=tilt;
 // Approximate fixed-boundary modes with a regular core and radial phase correction.
 float r=length(p);
 float time=mod(fract(uTime/3.)*3.+2.654,3.),t=mod(time,1.5);
 float rad=uOpen>0. ? uOpen*.965:step(1.5,time)*.82;
 vec2 hit=rad*vec2(.866,.5);
 float d=length(p-hit);
 float env=smoothstep(0.,.06,t)*(1.-smoothstep(1.14,1.5,t));
 float edge=smoothstep(.02,.91,rad);
 float x0=18.071*r;
 float m=x0<2.4?3.69*(1.-sq(x0)*(.25-sq(x0)*(.015625-sq(x0)*(.000434-.00000678*sq(x0))))):sin(18.071*(1.-r))*inversesqrt(2.08*r);
 float mode=m,low=sin(8.65*(1.-r));
 if(edge>0.){
   float c=dot(p,vec2(.8660254,.5))/max(r,.0001);
   float c2=2.*c*c-1.;
   float n=sin(17.616*(1.-r)-.45*(1./max(r,.2)-1.))*(2.*c2*c2-1.)*smoothstep(.09,.36,r);
   mode=mix(m,n,edge);
   low=mix(low,sin(10.2*(1.-r))*c2*smoothstep(0.,.29,r),edge);
 }
 float pulse=t>.72?0.:sin(32.*(d-3.8*t))*g((d-3.8*t+.23)*3.)*smoothstep(0.,.18,1.-r);
 float arrival=smoothstep(-.13,.26,3.8*t-d);
 float z=env*arrival*exp(-.53*t)*(.023*mode*sin(31.*t)+.008*low*sin(17.*t)+.026*pulse);
 vec2 grad=vec2(dFdx(z),dFdy(z)*tilt)/px;
 float grit=hash(floor(p*530.));
 
 vec3 col=vec3(.008,.011,.017);
 float slope=up/tilt;
 vec2 q=p-vec2(0,.055*slope);
 float R=length(q),A=R>.89 && R<1.21?atan(q.y,q.x+.000001):0.;
 if(R>1.059 && (abs(p.x)>1.025 || q.y>0.))col=vec3(.008,.013,.022)*(.55+.54*noise(p*3.)+.12*(grit-.5))+gold*.057*g(length(p-vec2(-1.,1.))*.93);
 if(r<1. && R<1.){
   float fleck=noise(113.*p);
   float mott=noise(7.*p)+.55*noise(26.*p)+.39*fleck-.97;
   vec3 L=normalize(uLightMode==3?vec3(.13,1.,.17):uLightMode==2?vec3(1.,.1,.063):vec3(-.85,.83,.31));
   vec3 N=normalize(vec3(-grad+.065*vec2(grit-.5,fleck-.5),1));
   vec3 H=normalize(L+vec3(0,-up,tilt));
   float key=max(dot(N,L),0.)*(.7+.48*dot(p,L.xy));
   float spec=exp(39.*(dot(N,H)-1.));
   vec3 light=vec3(1.,.61,.31);
   col=(vec3(.017,.034,.05)+ice*(.045+.083*max(0.,dot(N,vec3(.8,.1,.2))))+light*(.26*key+.65*spec))*(.66+.31*grit+.44*mott)*(.81-.39*p.x+.23*p.y);
   // Grains nearest the front kick upward, then fall as the packet passes.
   float jump=env*max(0.,1.-sq((3.8*t-d-.39)*1.76));
   float sand=noise(p*215.+grad*.79-vec2(0,16.*jump));
   col*=1.-.41*smoothstep(.66,.93,sand);
   col+=gold*(jump*smoothstep(.74,.93,sand)*2.3);

   float nodes=g((mode+.17*mott+.04*(sand-.5))*6.);
   float amount=env*smoothstep(.01,1.1,3.8*t-d)*nodes*(1.-edge*(1.-smoothstep(.09,.23,r)))*(.62+.46*mott)*smoothstep(.03,.09,1.-r);
   float bits=smoothstep(.71,.83,sand+.37*amount+.1*mott);
   col=mix(col,gold*(.18+1.62*key+2.7*sq(grit)),bits*sat(.086+amount*2.));
   col+=gold*(.18*amount+.24*env*g(d*12.)*exp(-5.*t));
   col*=.27+.73*smoothstep(.0,.11,1.-r);
 }else if(R<1.){
   float h=(q.y-sqrt(max(0.,1.-q.x*q.x))+.055*slope)/(.055*slope);
   col=metal(A,h*.4)*(.04+.31*h+.6*g((h-.78)*16.));
 }else if(R<1.059){
   float h=(R-1.)/.059+.006*(grit-.5);
   col=metal(A,h*2.)*(.42+.38*sin(8.*h)+1.2*g((h-.07)*17.)+.64*g((h-.92)*28.)+.08*grit);
   col+=vec3(.12,.087,.043)*g((h-.16)*22.);
 }else if(abs(p.x)<1.059){
   float y=-sqrt(max(0.,sq(1.059)-sq(p.x)));
   float h=(y-q.y)/slope;
   if(h>0.&&h<.112){
    float b=atan(y,p.x);
    col=metal(b,.16*h)*(.15+.63*g((h-.023)*49.)+.31*g((h-.09)*148.)+.033*grit);
   }else if(h>=.112&&abs(p.x)<1.025){
    float Y=-sqrt(sq(1.025)-sq(p.x));
    float B=atan(Y,p.x);
    float H=(Y-q.y)/slope;
    float grain=noise(vec2(B*5.,H*223.+noise(vec2(B*7.,H*14.))*5.));
    col=vec3(.22,.035,.012)*(.45+grain)*(.42+.57*g((B+2.3)*3.))+metal(B,0.)*.12;
    col*=smoothstep(.094,.22,H)*(.81+.19*grit);
    float dx=(fract(B*10./TAU+.63)-.5)*TAU/10.;
    // Project each post from its own axis to keep the shoulders level.
    float axis=B-dx;
    float X=p.x-1.038*cos(axis);
    float Z=(1.038*sin(axis)-q.y)/slope;
    float x=abs(X);
    col*= (.25+.41*g((B+2.18)*2.3))*(1.-.88*g((dx-.035)/.088)*smoothstep(.17,.26,H)-.38*g(dx/.034)*(1.-smoothstep(.17,.26,H)));
    col*=.21+.79*smoothstep(.13,.26,H);
    col+=vec3(.005,.006,.008);
    if(x<.066 && Z>.20+.050*sq(x/.066))col=vec3(.008,.009,.011);
    if(x<.014)col=metal(129.*X+B,0.)*(.41+.15*cos(506.*Z))*(.23+.77*smoothstep(.091,.16,Z));
    if(x<.027&&Z>.201+.01*sq(x/.027))col=metal(70.*X+B,0.)*(.19+.57*g((Z-.217)*254.));
    float bevel=Z-.242-.036*sq(x/.054);
    if(x<.054&&bevel>0.){
      float face=B+X*33.+.38*g(bevel*49.);
      col=metal(face,Z)*(.14+.82*g((bevel-.015)*62.)+.48*g((bevel-.044)*256.)+.24*g((x-.046)*313.));
      col*=.82+.18*grit;
    }
   }
 }
 if(R>.968 && R<1.145){
 float angle=TAU/10.,k=(floor(A/angle+.63)-.13)*angle;
 vec2 rot=vec2(cos(k),sin(k));
 vec2 v=q-rot*1.053;
 float s=length(v);
 col*=1.-.65*g(s/.055)*(1.-smoothstep(.063,.085,s));
 if(s<.049)col=metal(atan(v.y,v.x+.000001),s*16.)*(.09+.52*g((s-.045)*378.));
 if(abs(v.x)<.032&&v.y>0.&&v.y<.022)col=metal(v.x*60.,0.)*.27;
 v.y-=.018*slope;
 s=length(v);
 if(s<.032){
  float b=atan(v.y,v.x+.000001);
  col=metal(b,0.)*(.18+.55*g((s-.028)*421.));
  float hex=s*cos(mod(b+angle,TAU/6.)-TAU/12.);
  if(hex<.022)col=vec3(.24,.19,.14)*(.75+.38*grit)+.36*metal(k,0.)+metal(b,0.)*g((hex-.02)*572.);
  if(max(abs(v.x),abs(v.y))<.011)col*=.06;
 }
 }
 col=film(max(vec3(.002),col)*(1.04-.26*dot(uv,uv)));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}
