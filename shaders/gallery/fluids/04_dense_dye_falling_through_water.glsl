#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float tau=6.28318530718;
float sat(float x){return clamp(x,0.,1.);}
mat2 rot(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
// ACES fit by Krzysztof Narkowicz
vec3 film(vec3 x){return x*(2.51*x+.03)/(x*(2.43*x+.59)+.14);}
vec2 lace(vec2 p,float z,int n){
 vec2 f=vec2(0);
 for(int j=0;j<n;j++){
  vec2 v=sin(p.yx+1.6*sin(p+z)+z);
  f+=v*exp2(-float(j)*1.18);
  p=mat2(1.63,1.31,-1.31,1.63)*p+.46*v+3.;
 }
 return f;
}
void main(){
 float t=tau*fract(uTime/3.);
 vec2 p=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
 if(uCamMode==1)p=p*.4+vec2(.55,-.19);
 float key=exp(-.56*dot(p-vec2(-.6,.5),p-vec2(-.6,.5)));
 vec3 bg=mix(vec3(.18,.38,.42),vec3(2.4,1.97,1.5),key);
 if(uLightMode==2)bg*=.21;
 if(uLightMode==3)bg*=1.9;
 vec3 col=vec3(0),tr=vec3(1);
 vec2 flow=vec2(sin(t),cos(t));
 p*=1.1;
 p.x+=.10*p.y+.054*sin(5.*p.y+t)+.03*flow.y;
 p.y+=.06*sin(t-1.)-.09*p.x;
 // Skip clear water beyond the displaced outer envelope.
 float extent=1.34+.17*uOpen;
 if(abs(p.x)<extent){
 vec2 w=lace(p*3.+.31*flow,1.,6)+.32*lace(p*vec2(16.,10.)+.51*flow,4.,5);
 for(int i=0;i<10;i++){
  float z=float(i)*.2-.9;
  float a=float(i)*2.397;
  vec2 q=p+.040*w+.023*lace(p*vec2(7.,4.)+.38*flow,a,2);
  q.x+=.13*z+.06*sin(a+q.y*4.+t);
  // Foreshortened near and far lobes cross the centerline.
  float side=2.*smoothstep(-.14,.14,q.x)-1.;
  q.x=sqrt(q.x*q.x+.001);
  q.y+=.147-.17*z*z+.092*sin(a*3.+side*2.+t)+.05*side;
  float r=.456-.32*z*z+.090*sin(1.5*a+side+.49*flow.x)+.105*uOpen;
  if(q.x>r+.69 && q.x>.66) continue;
  vec2 d=q-vec2(r,0);
  // Secondary roll shed from the outer shoulder
  vec2 c=vec2(.285+.085*sin(a+t),.057+.12*sin(a+side));
  vec2 e=d-c;
  d=c+rot(-2.95*exp(-39.*dot(e,e)))*e;
  float turn=(7.3+1.45*sin(t+a+side))*exp(-7.35*dot(d,d));
  vec2 uv=rot(-turn)*d;
  uv+=.032*lace(uv*vec2(8.,5.)+flow*.55,a+.4,3);
  float edge=uv.x+.176*smoothstep(.12,.69,uv.y)+.058*sin(a*3.);
  float base=uv.y+.028+.15*sat(-uv.x*3.);
  float f=smoothstep(-.115,.075,-edge)*smoothstep(-.06,.09,base);
  float v=edge*(54.+23.*sin(uv.y*4.+a))+2.*sin(uv.y*8.+a+t)+a;
  float silk=.57+.23*sin(v)+.13*sin(1.91*v)+.07*sin(3.11*v);
  float rho=f*(.27+silk)*(.36+smoothstep(.0,.35,q.x)+.36*sin(10.*uv.y+t+a));
  rho+=.41*exp(-abs(edge)*48.)*smoothstep(-.17,.08,base);
  // Central jet, staggered with depth
  float core=q.x-.154-.05*sin(q.y*9.+t+a)-.10*exp(-9.*q.y*q.y);
  float jet=smoothstep(-.075,.08,-core)*smoothstep(-.49,-.22,q.y);
  rho=mix(rho,(.42+.24*sin(73.*core+4.*w.x+2.*sin(15.*q.y+t)))*jet+.04*rho,(1.-smoothstep(.038,.253,q.x)));
  rho*=.61+.32*sin(a+1.);
  // Falling fingers advected through the mouth of the ring
  float lip=q.y+.41+.13*sin(12.*q.x+a+side)+.06*sin(t+2.*a);
  float line=core+.07*sin(8.*lip+t+a)+.026*w.x;
  rho+=.19*smoothstep(-.06,.065,lip)*smoothstep(-.13,.14,-line)
      *(.7+.24*sin(105.*line)+.16*cos(193.*line+a));
  vec3 pass=exp(-vec3(3.35,1.68,.84)*rho);
  float light=.1+.9*sat(.5-.46*side*d.x*3.+d.y);
  vec3 scatter=mix(vec3(.028,.27,.46),vec3(.013,.052,.32),sat(rho*2.))
              *(.12+light)*exp(-2.1*rho)*(.62+.38*sin(uv.y*15.+a+t));
  if(uLightMode==2)scatter*=.3+3.*abs(d.x);
  if(uLightMode==3)scatter*=.25;
  col+=tr*(1.-pass)*scatter;
  tr*=pass;
  if(tr.b<.02)break;
 }
 }
 col=film(bg*tr+col+vec3(.022,.025,.048));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1);
}
