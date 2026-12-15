#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float tau=6.2831853;
float sq(float a){return a*a;}
float bell(float a){return exp2(-a*a);}
float hash(vec2 v){
 uvec2 h=floatBitsToUint(v+123.25);
 uint k=h.x*17383921u+h.y*97373117u;
 k=(k^(k>>16))*2654435769u;
 return float(k^(k>>15))/4294967296.;
}
float noise(vec2 v){
 vec2 i=floor(v),f=fract(v);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float mask(float d,float w){return 1.-smoothstep(-w,w,d);}
vec3 film(vec3 x){return sqrt(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.));}
// Modal displacement and axial slope at the saddle and beyond.
vec2 bend(float x,float i,float t){
 float age=max(t-.063*abs(i),0.);
 float env=smoothstep(0.,i==0.?.038:.27,age)*exp(-age*(i==0.?2.65:1.8))*(1.-smoothstep(.74,1.,t));
 float a=clamp((x+.328)/1.258,0.,1.)*3.14159265;
 vec2 mode=vec2(sin(a),cos(a));
 vec2 fundamental=mode*sin(7.*tau*age);
 vec2 octave=vec2(mode.x*mode.y,1.-2.*mode.x*mode.x)*(2.*sin(14.*tau*age));
 float strength=i==0.?1.:(1.-uOpen)*(abs(i)==1.?.82:abs(i)==2.?.51:.06);
 return strength*env*(i==1.?octave:fundamental+.19*octave)*vec2(.079,.1973);
}
void main(){
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec2 p=mat2(.91,-.415,.415,.91)*uv;
 if(uCamMode==1)p=p*.4+vec2(-.27,.015);
 p/=1.-.32*p.y-.20*p.x;
 float x=p.x,y=p.y;
 float stepY=.133,i=floor(y/stepY+.5),v=y-i*stepY;
 float t=fract(uTime/3.);
 float px=length(fwidth(p))*.55;
 float blur=px+.009*smoothstep(.055,.63,abs(y+.13*x));
 float seed=hash(vec2(i,4));
 float dust=hash(floor(p*1170.));
 float key=uLightMode==2?-.78:uLightMode==3?.87:.48;
 vec3 warm=uLightMode==2?vec3(1.,.38,.13):vec3(1.,.76,.47);
 vec3 sky=vec3(.34,.65,1.)*(uLightMode==3?1.9:1.);
 float light=.17+1.6*bell((x+.12-.38*y)*3.)*bell(y*2.)+.7*bell((x-.65)*6.);
 // defocused soundboard and ribs
 vec3 c=vec3(.016,.043,.056)*(.46+noise(p*6.)*.72+1.2*bell((y-.24)*4.));
 float rib=x-.32*y+.11*sq(y);
 c*=.37+.56*bell((rib+.018)*4.);
 float reflected=y+.064+.038*sin(6.*x);
 c*=1.-.55*bell((fract(reflected/stepY+.5)-.5)*4.);
 c+=sky*.049*bell((rib-.26)*27.)*bell((y+.21)*5.);
 c+=warm*.051*bell((rib-.47)*64.);
 c*=.36+.64*smoothstep(.018,.105,abs(rib-.21));
 c+=warm*(.21*bell((rib-.57)*23.)+.045*bell((rib-.63)*9.));
 // One soft disc per bounded cell on the distant frame.
 vec2 cell=p*vec2(6.5,7.5);
 vec2 k=floor(cell);
 vec2 off=vec2(hash(k),hash(k+42.))-.5;
 float lens=length(fract(cell)-.5-.32*off)-.105-.135*hash(k-13.);
 c+=mix(sky,warm,hash(k+4.))*mask(lens,.09)*(.09+.041*bell(lens*12.))*bell((y-.36)*6.)*sq(hash(k+72.));
 // bridge, felt and brass trim
 float a=x+.43;
 if(a<.23){
 float grain=noise(p*vec2(520,12)+noise(p*18.)*3.);
 float pores=noise(p*vec2(1100,95));
 vec3 wood=vec3(.21,.062,.024)*(.25+.83*grain+.48*pores)*light;
 wood*=.38+.62*mask(a-.103,blur);
 wood+=warm*light*(.26*bell((a-.102)*275.)+.065*bell((a-.084)*600.));
 wood=mix(wood,vec3(.3,.008,.018)*(.23+.36*dust+.29*noise(p*vec2(218,482)))*light,mask(abs(a-.16+.003*(dust-.5))-.027,blur));
 float gap=a-.102;
 float shadow=v+.018-bend(x,i,t).x;
 wood*=1.-.84*bell(shadow*43.)*mask(-a,blur);
 float saddle=gap+.00063*(pores-.5);
 vec3 rail=light*vec3(.68,.46,.24)*(.085+.41*bell((saddle+.004)*184.)+.87*bell((saddle+.006)*621.))*(.67+.51*pores);
 rail*=1.-.88*bell((v+.006)*49.);
 wood=mix(wood,rail,mask(abs(saddle)-.011,blur));
 wood*=1.-.64*bell((saddle-.014)*196.);

 c=mix(c,wood,mask(a-.196,blur));
 // turned brass ferrule
 vec2 b=vec2(a,v*1.25);
 float r=length(b);
 c*=1.-.91*bell(length(b+vec2(.006,.018))*17.);
 vec2 n=b/max(r,.0001);
 float spec=dot(n,vec2(-.6,.8));
 vec3 pin=warm*(.08+1.5*bell((spec-.68)*8.)+.68*bell((spec+.94)*13.))*light;
 pin=mix(pin,vec3(.32,.19,.076)*light*(1.+spec*.71+.28*dust),mask(r-.039,blur));
 pin+=warm*1.3*bell((r-.039)/(.0015+blur))*max(0.,spec);
 float cut=r+.00048*(dust-.5);
 pin*=.78+.11*sin(r*2150.)*mask(blur-.002,.0015)+.26*noise(b*183.+i);
 pin*=1.-.69*bell((cut-.034)/(.0007+blur));
 pin+=warm*light*.65*bell((cut-.029)/(.0014+blur))*max(-spec,0.);
 pin=mix(pin,vec3(.011,.005,.003)+warm*.37*bell((r-.025)/.002)*max(-spec,0.),mask(cut-.026,blur));
 pin*=1.-.84*bell((v+.011)*68.)*smoothstep(-.01,.018,a);
 c=mix(c,pin,mask(r-.044,blur));
 }
 // vibrating wound wire
 for(int j=-1;j<=1;j++){
  float id=i+float(j);
  float offset=y-stepY*id;
  if(a<-.016 || abs(offset)>(id==0.?.13:abs(id)==1.?.085:.063)) continue;
  vec2 response=bend(x,id,t);
  float d=offset-response.x;
  if(abs(d)>.024+blur) continue;
  float silk=mask(a-.077-.014*seed,blur);
  float radius=(.0155-.0014*clamp(id,-3.,4.))*(1.+silk*.12)*smoothstep(-.021,.014,a);
  float f=clamp(d/max(radius,.0001),-1.,1.);
  float patina=noise(vec2(x*42.,id*31.+3.*f));
  float phase=(x*(123.+id*8.)+.155*asin(f)+.3*id+.053*patina)*tau;
  float coil=cos(phase);
  float ripple=sin(phase);
  float tilt=response.y*smoothstep(.102,.13,a);
  float glint=.114+.93*bell((x+.085+.12*id+tilt*.79)*5.)+.69*bell((x-.44+.046*id+tilt*.65)*8.);
  vec3 metal=mix(vec3(1.,.384,.154),vec3(.78,.78,.68),smoothstep(.8,2.2,id));
  float sharp=1.-smoothstep(.001,.0048,blur);
  float h=f+(.033*ripple+.057*(patina-.5))*sharp;
  float hot=bell((x+.061+.071*id+.65*tilt)*11.);
  glint*=.62+.61*patina+(id==0.?.62:.08)*hot;
  vec3 wire=metal*(.08+.19*max(f,0.)+.78*bell((h-key)*4.)+2.3*bell((h-key)*14.))*glint;
  wire+=sky*(.026+.48*bell((h+.79)*10.))*(.16+glint);
  wire*=mix(1.,.94+.49*coil+.48*ripple,sharp)*(.88+.23*dust);
  wire+=warm*hot*sharp*bell((h-key+.24)*8.)*bell((ripple-.73)*4.)*1.65;
  wire*=1.-.6*sharp*bell((coil+1.)*7.);
  if(silk>0.){
  float strand=.74+.18*sin((a*238.+.16*asin(f))*tau)+.3*dust;
  wire=mix(wire,mix(vec3(.19,.007,.013),vec3(.46,.026,.009),seed)*(.5+.35*f+.63*bell((f-key)*4.))*strand+sky*.093*bell((f+.73)*7.),silk);
  }
  wire*=.24+.76*smoothstep(-.005,.041,a);
  wire+=warm*bell((h-key)*6.)*bell((x+.07)*16.)*.46;
  c=mix(c,wire,mask(abs(d)-radius-.00068*sharp*coil,blur)*smoothstep(-.014,.003,a));
 }
 c+=warm*.046*bell((x+.076)*11.)*bell((y-bend(x,0.,t).x)*19.);
 c*=1.-.65*smoothstep(.2,.86,length(uv));
 c=film(c+.0025)+.009*(dust-.5);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
