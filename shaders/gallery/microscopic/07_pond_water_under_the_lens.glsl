#version 300 es
precision highp float;
precision highp int;
// 901 • Pond water under the lens
uniform vec2 uResolution;
uniform float uTime, uOpen;
uniform int uLightMode, uCamMode;
out vec4 fragColor;
const float TAU=6.28318530718;
float t, px, focus;
vec2 key;
vec3 ice, gold;
mat2 rot(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
float sq(float a){return a*a;}
float bell(float d,float w){return exp(-sq(d/w));}
// Gaussian line spread conserving integrated intensity
float line(float d,float w,float b){float s=length(vec2(w,b));return w/s*bell(d,s);}
float fill(float d,float b){return 1.-smoothstep(-b,b,d);}
vec3 random3(vec2 p){
 uvec3 q=uvec3(ivec3(p.x,p.y,p.x+p.y));
 q=q*1664525u+1013904223u;
 q=(q ^ (q.yzx>>16u))*2246822519u;
 q=(q ^ (q.zxy>>13u))*3266489917u;
 return vec3(q ^ (q>>16u))/4294967296.;
}
float n(vec2 x){
 vec2 i=floor(x),f=fract(x);f=f*f*(3.-2.*f);
 return mix(mix(random3(i).x,random3(i+vec2(1,0)).x,f.x),
 mix(random3(i+vec2(0,1)).x,random3(i+1.).x,f.x),f.y);
}
vec2 orbit(float a){return vec2(cos(a),sin(a));}
float blur(float z){return length(vec2(px,.024*(focus-z)));}
// Sparse film of detritus, each grain at its own depth
vec3 dust(vec2 p,float scale,float z){
 p=p*scale+12.7;
 vec2 i=floor(p-.5);
 vec3 sum=vec3(0);
 for(int y=0;y<=1;y++)for(int x=0;x<=1;x++){
  vec2 j=i+vec2(x,y);
  vec3 h=random3(j);
  vec2 v=p-j-.18-.64*h.xy-.09*orbit(t+38.*h.z);
  float b=blur(z+.65*(h.x-.5))*scale;
  float r=.008+.061*sq(sq(h.z)),s=length(vec2(r,b));
  float d=length(v);
  sum+=mix(ice,gold,h.y)*(.074+.83*sq(h.x))*sq(r/s)*fill(d-.48,.10)*(bell(d,s)+.43*bell(d-s,s*.25)+.065*bell(d,s*3.));
 }
 return sum;
}
// Polydisperse inclusions with a dark core and oblique scattering rim
vec3 beads(vec2 p,float b){
 vec2 i=floor(p-.5);
 vec3 sum=vec3(0);
 for(int y=0;y<=1;y++)for(int x=0;x<=1;x++){
  vec2 j=i+vec2(x,y);
  vec3 h=random3(j);
  vec2 v=p-j-.1-.8*h.xy;
  float r=.05+.4*sq(h.z),d=length(v)-r;
  float l=.5+.5*dot(key,v/max(length(v),.001));
  float a=line(d,.18*r,b)*(.07+.84*sq(l))+.18*line(d,.46*r,b);
  sum+=vec3(a,fill(d,b)*r/(b+r),a*h.y)*fill(d+r-.536,.063);
 }
 return sum;
}
vec3 star(vec2 p,float r,float b,vec3 c){
 float d=length(p)+.002*(n(p*84.)-.5);
 float a=atan(p.y,p.x+1e-7);
 float spoke=cos(8.*a+.62*sin(3.*a)+.5*sin(5.*a+t));
 float canal=bell(d-1.55*r,.74*r)*line(1.-spoke,.12,b*3./r);
 c*=1.-.75*fill(d-r,b)-.21*canal;
 return c+ice*((.24+.35*n(p*97.))*canal+(.34+.27*cos(a-2.))*line(d-r,.0016,b)+.075*line(d-r,.005,b));
}
vec3 slipper(vec2 p,vec3 c,float b){
 if(abs(p.x)>.51||abs(p.y)>.32)return c;
 float x=p.x/.393;
 p.y+=.052*x*x+.013*sin(4.*x+t);
 float groove=.028*bell(x-.16,.37);
 p.y+=groove*smoothstep(-.01,.11,p.y);
 vec2 e=vec2(p.x/.393,p.y/(.161+.021*x));
 float a=atan(e.y,e.x+1e-7);
 float r=length(e);
 float d=(r-1.)*length(vec2(.393*cos(a),.161*sin(a)))*.78;
 if(d>.058+b*3.)return c;
 float fine=bell(b,.008);
 d+=.003*(n(p*65.)-.5)+.002*sin(13.*a+t);
 float edge=fill(d,b*1.6);
 float l=.5+.5*dot(key,normalize(e*vec2(.5,1)+.00001));
 vec2 q=p+.011*orbit(t+8.*p.x)+.004*orbit(2.*t+17.*p.y)+.0019*orbit(42.*p.x+32.*p.y+t);
 float f=mix(n(q*9.),n(q*23.),bell(b,.017)),g=mix(.5,n(q*71.),fine),m=n(q*209.);
 float density=.14+.83*f+.4*g;
 vec3 cyt=mix(vec3(.012,.102,.113),vec3(.41,.153,.025),smoothstep(.36,.76,f+.24*g));
 cyt*=density*(.24+fine*(g*.54+m*.92-.22));
 vec3 ves=vec3(.064,.23,.03),micro=vec3(.056,.23,.028);
 if(b<.020)ves=mix(ves,beads(q*22.3,b*22.3),fill(b-.012,.008));
 if(b<.008)micro=mix(micro,beads(q*68.,b*68.),fill(b-.005,.003));
 cyt*=1.-.54*min(1.,ves.y);
 cyt+=mix(gold,ice,f)*(.47*ves.x+.5*micro.x)+ice*.28*ves.z;
 cyt+=gold*(.022+.37*fine*sq(m)*g)*density;
 // Macronucleus
 vec2 k=rot(.31)*(q+vec2(.043,.038));
 k.y+=.018*sin(22.*k.x);
 float nuc=(length(k*vec2(.46,1))-.049)+.006*(g-.5);
 cyt=mix(cyt,vec3(.023,.043,.085)+ice*(.025+fine*(.21*g*m+.19*micro.x)),.88*fill(nuc,b+.002));
 cyt+=ice*(.15*line(nuc,.002,b)+.064*line(nuc,.009,b));
 // Small micronucleus nestled against the long nuclear envelope
 float mn=length(k-vec2(.036,.063))-.014;
 cyt=mix(cyt,vec3(.037,.088,.112)+ice*.18*g*m,fill(mn,b));
 cyt+=ice*.34*line(mn,.0017,b);
 cyt=star(q-vec2(.239,.009),.027+.005*sin(t),b,cyt);
 cyt=star(q+vec2(.253,.012),.024-.005*sin(t),b,cyt);
 // Oral furrow
 float lip=p.y-.054-.24*p.x-1.09*sq(p.x);
 float cut=bell(p.x-.077,.114);
 cyt*=1.-cut*.8*bell(lip,.024);
 cyt+=ice*cut*(line(lip+.013,.002,b)*.46+line(lip-.011,.008,b)*(.12+.1*fine*sin(p.x*683.+t*8.)));
 // Oblique rows of cortical sockets and refractive longitudinal ridges
 float latitude=p.y+.04*sin(6.*p.x+t)+.016*cos(13.*p.x+p.y*8.);
 float row=latitude*554.+1.6*f+.65*g;
 float pit=.5+.5*cos(613.*p.x+row*.44+3.*g);
 float ridge=.5+.5*cos(row);
 cyt+=fine*ice*(.016*ridge+.14*sq(sq(ridge*pit)))*(.39+.61*l);
 cyt*=1.-.17*fine*sq(1.-ridge);
 float cortex=bell(d+.014,.016);
 float ribs=.5+.5*cos(186.*a+d*230.+2.*sin(a*9.));
 cyt=mix(cyt,ice*(.15+.18*l+.18*fine*ribs),.67*cortex);
 c=mix(c,cyt+.23*c,edge*.93);
 c+=ice*(((.24+1.86*sq(l))*(.51+.93*g))*line(d,.002,b)+.43*line(d+.008,.0014,b)+.17*line(d,.012,b)+.033*line(d,.038,b));
 // Metachronal waves along the pellicle
 float wave=sin(21.*a-7.*t);
 float strand=205.*a-245.*d+wave*8900.*d*d+1.64*sin(11.*a)+.48*sin(57.*a)+.39*sin(93.*a);
 float bristle=.5+.5*cos(151.*a-350.*d+wave*5700.*d*d+1.51*sin(39.*a));
 c+=ice*bell(d-.016,.018+.005*wave)*fine*sq(sq(bristle))*.22*(.2+m);
 float hair=.5+.5*cos(strand);
 c+=ice*bell(d-.012,.014+.005*wave)*(.022+(.20+.32*l)*fine*sq(sq(hair))*(.1+g)*(.42+.96*m));
 return c;
}
vec3 boat(vec2 p,float size,float b,vec3 c){
 p/=size;b/=size;
 if(length(p)>1.+4.*b)return c;
 float x=p.x,y=p.y;
 float d=length(vec2(max(abs(x)-.967,0.),max(abs(y)-.199*max(0.,1.-x*x),0.)))-.026;
 d+=min(0.,abs(y)-.199*max(0.,1.-x*x))*fill(abs(x)-.94,.05);
 float fine=bell(b,.055);
 float bars=.5+.5*cos(153.*x-11.*x*abs(y)+2.*sin(4.*x));
 float pores=.5+.5*cos(197.*y+4.*x);
 float f=mix(.45,n(p*17.),fine)+.23*n(p*4.);
 float raphe=line(y-.018*sin(x*5.),.012,b);
 vec3 hue=mix(gold,ice,.24);
 vec3 body=gold*(.04+.42*fine*f+.26*line(abs(y)-.105,.065,b));
 body+=hue*(.081+fine*(bars*(.13+.61*pores)-.17))*(.6+.5*f);
 c=mix(c,c*.25+body,fill(d,b*1.4));
 c+=hue*((.8+.37*(smoothstep(-b,b,y)*2.-1.))*line(d,.014,b)+.44*line(d+.043,.009,b)+.11*line(d,.065,b)+raphe*.54*fill(abs(x)-.93,b));
 return c;
}
vec3 wheel(vec2 p,float size,float b,vec3 c){
 p/=size;b/=size;
 float r=length(p),a=atan(p.y,p.x+.00001);
 if(r>1.14+4.*b)return c;
 float d=r-1.,fine=bell(b,.036),f=mix(.4,n(p*12.),fine)+.21*(n(p*3.)-.5);
 float l=.5+.5*dot(key,orbit(a));
 vec3 hue=mix(ice,vec3(.61,.94,.19),.61);
 float spoke=.5+.5*cos(a*72.+.55*sin(a*13.));
 float pore=.5+.5*cos(r*128.+1.48*sin(a*36.));
 float rays=.5+.5*cos(a*24.+.62*sin(8.*a));
 float rim=bell(r-.86,.084);
 vec3 body=hue*(.042+.13*f+.74*fine*spoke*pore+.34*fine*rays*rim+.11*line(r-.81,.15,b));
 body+=gold*(.093+.29*fine*f)*bell(r-.48,.21)*(.6+.4*bell(b,.18)*cos(9.*a+f*3.));
 body+=ice*(.31*line(d+.103,.011,b)+.23*line(r-.29,.009,b)+.47*line(r-.69,.006,b)*mix(.5,rays,fine));
 c=mix(c,c*.27+body,fill(d,1.4*b));
 c+=hue*((.49+1.48*l)*line(d,.016,b)+.16*line(d,.065,b)+.65*fine*sq(spoke)*bell(d,.058));
 return c;
}
void main(){
 t=TAU*(fract(uTime/3.)-.4);
 float zoom=uCamMode==1?2.5:1.;
 px=.76/(zoom*uResolution.y);
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec2 p=uv/zoom;
 focus=(1.-uOpen)*sin(t)*(.46+.54*sq(sin(t)));
 key=orbit(uLightMode==2?-.35:2.25);
 ice=vec3(.37,.88,1.);gold=vec3(1.,.54,.135);
 if(uLightMode==2){ice=vec3(.28,.57,1.);gold=vec3(1.,.31,.078);}
 vec2 far=p+.075*orbit(t+2.);
 float mist=n(far*3.)+.37*n(far*8.)+.12*n(far*17.);
 vec3 c=vec3(.002,.009,.019)+vec3(.006,.072,.092)*sq(mist)*(.7+.55*p.y);
 if(uLightMode==3)c+=vec3(.24,.54,.61)*bell(length(p-vec2(.25,.15)),.45);
 c+=dust(far,5.,-1.77)+dust(far,12.,-1.);
 float b=blur(-1.);
 c=boat(rot(.68+.1*sin(t))*(far-vec2(-.425,.314)),.246,b,c);
 c=boat(rot(-1.21+.17*sin(t))*(far-vec2(.46,.288)),.173,b,c);
 c=boat(rot(-.29+.09*cos(t))*(far-vec2(-.062,-.492)),.219,blur(-1.42),c);
 c=boat(rot(1.44)*(far-vec2(-.554,-.164)),.142,b,c);
 vec2 mid=p-.047*vec2(sin(t),.66*cos(t));
 c+=dust(mid,24.,0.)+dust(rot(.67)*mid,39.,.14)*.49;
 c=slipper(rot(-.52-.13*sin(t))*mid,c,blur(0.));
 vec2 nearP=p+.074*vec2(sin(t+.6),cos(t));
 c=wheel(rot(.21*sin(t))* (nearP-vec2(.437,-.181)),.145,blur(1.),c);
 c=wheel(rot(.62)*(nearP-vec2(-.654,.098))*vec2(1.,1.66),.114,blur(.9),c);
 c=wheel(rot(-.28)*(nearP-vec2(.19,.576))*vec2(1.5,1.),.063,blur(1.08),c);
 c+=dust(nearP,10.,.98)+dust(nearP,4.,1.67);
 c*=exp(-1.94*dot(uv,uv))*(uLightMode==2?.72:1.);
 c=max(c,vec3(.004));
 c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
 c=pow(c,vec3(.45455));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
