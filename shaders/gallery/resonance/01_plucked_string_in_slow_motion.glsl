#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float PI=3.14159265, TAU=6.28318531;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float h(vec2 p){
 uvec2 u=uvec2(ivec2(p));
 uint v=u.x*1597334677u+u.y*3812015801u;
 v=(v^(v>>16))*2246822519u;
 return float(v^(v>>13))*2.3283064e-10;
}
float noise(vec2 p){
 vec2 i=floor(p),s=fract(p);s=s*s*(3.-2.*s);
 return mix(mix(h(i),h(i+vec2(1,0)),s.x),mix(h(i+vec2(0,1)),h(i+1.),s.x),s.y);
}
float aa,t,a,age,amp;
vec3 gold=vec3(1.,.52,.19),ice=vec3(.36,.7,1.);
// Odd continuation enforces both fixed ends. Convolve the triangular
// displacement with a tent of half-width w (modal gain sinc^2(n*pi*w/2)).
float pulse(float s,float w){
 float r=mod(s+1.,2.)-1.;
 float x=abs(r);
 float m=max(0.,1.-abs(x-a)/w);
 return sign(r)*(min(x*(1.-a),a*(1.-x))-w*m*m*m/6.)/(a*(1.-a));
}
float stringY(float x){
 float s=clamp(.5+x/3.3,0.,1.);
 float w=sqrt(.000144+.0054*age);
 return -.5*amp*(pulse(s-age*4.16,w)+pulse(s+age*4.16,w));
}
vec3 body(vec2 p){
 vec2 q=(p-vec2(.15,.12))*vec2(.84,1.19);
 float r=length(q),d=r-.81;
 float w=.009+.017*abs(p.y);
 vec3 inner=vec3(.008,.011,.016)+vec3(.108,.034,.009)*bell((d+.19)*6.)*bell((p.x+.42)*2.);
 // Recessed edge and soft reflected soundboard inside the cavity.
 inner+=vec3(.115,.044,.016)*bell((d+.043)*31.)*smoothstep(-.35,.72,q.y);
 inner+=ice*.022*bell((p.x-.63)*4.)*bell((p.y+.22)*4.);
 if(d<-.085)return inner;
 float grain=p.y+.009*noise(p*vec2(3,10))+.003*noise(p*vec2(15,50));
 float f=noise(vec2(p.x*3.,grain*90.));
 float g=noise(vec2(p.x*14.,grain*290.));
 vec3 c=vec3(.58,.246,.071)*(.55+.53*f+.19*g+.09*sin(330.*grain));

 float band=abs(d-.143);
 if(band<.134){
 float ang=atan(q.y,q.x);
 float tile=abs(fract(ang*(120./TAU))-.5);
 vec3 trim=mix(vec3(.05,.016,.009),vec3(.68,.39,.15),bell((tile+band*6.-.42)*6.));
 trim=mix(trim,vec3(.86,.57,.28),bell((band-.061)/.011)+.65*bell((band-.097)/.009));
 trim+=vec3(.12,.31,.27)*bell((band-.079)*152.)*(.12+g);
 c=mix(c,trim*(.6+.5*f),1.-smoothstep(.106-w,.106+w,band));
 }
 float light=.068+1.76*bell((p.x+.79)*1.6)*bell((p.y-.55)*2.35)+.4*bell((p.x-1.)*3.);
 if(uLightMode==2)light=.036+2.4*bell((p.y+.73+.28*p.x)*5.);
 if(uLightMode==3)light=.034+1.46*bell((p.y-.88)*3.);
 // Lacquer sheen and irregular pores in the cross-light
 c+=vec3(.39,.28,.17)*bell((p.y+.24*p.x-.48)*7.)*(.23+g*.29);
 c*=light*(1.-.28*bell((abs(p.y+.108)-.47*(1.-.07*p.x))*19.));
 c+=ice*.069*bell((p.x-1.24)*3.)*(.4+g);
 return mix(inner,c,smoothstep(-w,w,d))+gold*.25*bell(d/w);
}
vec3 wire(vec3 c,vec2 p,float y,float rad,float blur,float id){
 float v=p.y-y,b=blur+aa;
 if(abs(v)>rad+3.*b+.06)return c;
 float n=clamp(v/rad,-.999,.999);
 float x=p.x;
 float L=bell((x+.48)*2.)+.5*bell((x-.97)*3.);
 vec3 m;
 if(id!=0.){
 float glint=bell((x+.76+.16*id)*10.)+.67*bell((x-.78+.25*id)*16.);
 m=(gold*(.08+.69*L)+ice*.09)*(.46+.54*bell((n-.35)*1.8));
 m+=gold*glint*.87;
 }
 else{
  // Helical coordinate and circular cross section of each winding
  float u=x/(rad*.48)-asin(n)/TAU+.036*noise(vec2(x*57.,0.));
  rad*=1.-.082*sq(sq(2.*fract(u)-1.));
  float z=fract(u)*2.-1.;
  float nz=sqrt(max(.0,1.-z*z));
  float wear=noise(vec2(u*.41,n*3.));
  float rough=noise(vec2(u*3.,n*12.));
  float tilt=.11*sin(5.*x+3.*y)+.064*(rough-.5);
  L*=.43+1.25*bell((x+.61-1.3*y)*6.)+.63*wear;
  float k=n+tilt;
  vec3 metal=mix(vec3(.46,.126,.046),gold,wear);
  m=metal*(.07+.36*max(k,0.))*nz;
  m+=metal*(.36+1.84*L)*bell((k-.53)*4.)*nz*nz;
  m+=ice*(.28+1.9*bell((x-.55)*3.))*bell((k+.75)*8.)*nz;
  m+=vec3(1.,.89,.68)*(1.+4.*L)*bell((k-.43)*10.)*bell((z+.23)*3.);
  m+=gold*.63*bell((k+.25)*8.)*bell((z-.52)*4.);
  m+=ice*.57*bell((k+.49)*22.)*nz*wear;
  m+=gold*2.*bell((k-.12)*14.)*bell((z+.59)*7.)*rough;
  m*=.66+.56*rough;
  m=mix(m,metal*(.13+1.32*bell((k-.5)*4.))+ice*.43*bell((k+.75)*7.),smoothstep(.002,.009,aa));
 }
 float cov=smoothstep(-b,b,rad-abs(v))*min(1.,rad/b);
 return mix(c,m,cov)+gold*.059*L*bell(v/(rad+.027));
}
void main(){
 vec2 uv=(gl_FragCoord.xy*2.-uResolution)/uResolution.y;
 bool macro=uCamMode==1;
 aa=(macro?.8:2.)/uResolution.y;
 t=fract(uTime/3.)*3.;
 a=uOpen>0.?mix(.23,.77,uOpen):.32+.14*(1.-smoothstep(0.,.48,t)+smoothstep(2.45,3.,t));
 age=max(0.,t-.48);
 amp=.338*smoothstep(0.,.48,t)*exp(-.55*age)*(1.-smoothstep(2.55,3.,t));
 if(uLightMode==2)gold=vec3(1.,.34,.095);
 if(uLightMode==3){gold=vec3(.29,.52,.74);ice=vec3(1.,.55,.23);}
 vec2 p=mat2(.962,-.273,.273,.962)*uv;
 float px=(a-.5)*3.3;
 p=macro?p*.4+vec2(px*.75,.026):p;
 float y=abs(p.y)<amp+.31?stringY(p.x):0.;
 vec3 c=body(p);
 c*=1.-.45*bell((p.y-y+.119)*15.);
 for(int i=-2;i<=2;i++)if(i!=0){
 float j=float(i);
 c=wire(c,p,j*.47*(1.-.07*p.x),.022-.003*j,.026*abs(j),j);
 }
 float lift=smoothstep(.49,.87,t)-smoothstep(2.58,3.,t);
 if(lift<.995){
 float tip=1.98*lift-.338*smoothstep(0.,.48,t)*(1.-smoothstep(1.,2.,t))+.024;
 vec2 b=p-vec2(px+.13*smoothstep(.48,.65,t)*(1.-smoothstep(1.,2.,t)),tip);
 b.x+=.28*b.y;
 float sd=b.y<.045?length(b-vec2(0.,.082))-.082:.8944*abs(b.x)-.4472*(b.y-.082)-.082;
 c*=1.-.52*bell(max(0.,sd+.023)/.089);
 if(sd<aa){
 float tort=noise(b*12.+noise(b*8.)*2.);
 c=mix(c,vec3(.025,.007,.005)+gold*(.42*sq(sq(tort))+.53*bell((sd+.005)/.006)+.18*bell(sd/.022))+ice*.25*bell((sd+.017)/.003)*smoothstep(.0,.1,b.x),1.-smoothstep(-aa,aa,sd));
 }
 }
 c=wire(c,p,y,.029,.0004,0.);
 c*=1.-.29*dot(uv,uv);
 c=max(c,vec3(.006));
 c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
 c=pow(c,vec3(.454545))+.012*(h(gl_FragCoord.xy)-.5);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
