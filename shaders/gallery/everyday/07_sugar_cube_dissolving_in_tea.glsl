#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
mat2 turn(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
float hash(vec2 p){
 vec3 a=fract(p.xyx*vec3(.1031,.1030,.0973));a+=dot(a,a.yzx+33.33);return fract((a.x+a.y)*a.z);
}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float field(vec3 p){
 vec3 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 vec4 v=dot(i,vec3(1,113,317))+vec4(0,1,113,114);
 vec4 a=fract(v*.1031),b=fract((v+317.)*.1031);
 a*=a+33.33;b*=b+33.33;
 vec4 g=mix(fract(a*a*2.),fract(b*b*2.),f.z);
 vec2 h=mix(g.xz,g.yw,f.x);return mix(h.x,h.y,f.y);
}
float phase,ang,size,wear;
float shape(vec3 p){
 float low=smoothstep(-.2,.4,-p.y);
 float r=.058+wear+low*.07;
 vec3 q=abs(p)-size+r;
 float d=length(max(q,0.))+min(max(q.x,max(q.y,q.z)),0.)-r;
 return d+(.023+.067*low)*(field(p*11.)-.42)+.024*(field(p*42.)-.5)+.014*(field(p*121.)-.5);
}
vec3 sugar(vec3 p,vec3 v){
 vec2 k=vec2(1,-1);
 float e=.013;
 vec3 n=normalize(k.xyy*shape(p+k.xyy*e)+k.yyx*shape(p+k.yyx*e)+k.yxy*shape(p+k.yxy*e)+k.xxx*shape(p+k.xxx*e));
 vec3 face=normalize(sign(p)*max(abs(p)-size+.085+wear,vec3(.0001)));
 n=normalize(mix(n,face,.64));
 vec3 L=normalize(vec3(-.87,.78,.23));
 if(uLightMode==2)L=normalize(vec3(.95,.25,-.24));
 if(uLightMode==3)L=normalize(vec3(-.2,.5,-1));
 vec3 g=p*86.;
 vec3 seed=floor(g+.32*field(g));
 vec3 keys=fract((dot(seed,vec3(1,113,317))+vec3(0,12499,7327))*.1031);
 keys*=keys+33.33;
 keys=fract(keys*keys*2.);
 float a=keys.x,b=keys.y,c=keys.z;
 float fine=field(g*3.7);
 vec3 m=normalize(n+1.25*(vec3(a,b,c)-.5));
 float wrap=sat(.45+.55*dot(n,L));
 float fres=sq(1.-sat(dot(n,v)));
 float direct=sat(dot(m,L));
 float grain=(.44+.72*fine)*(.55+.78*b);
 float flash=pow(sat(dot(m,normalize(L+v))),50.);
 vec3 col=mix(vec3(.23,.098,.044),vec3(1.25,1.18,1.02),wrap*wrap);
 col+=vec3(.19,.13,.065)*sat(.7+n.y);
 float pit=smoothstep(.27,.69,field(p*55.+23.));
 col*=mix(.47,1.07,pit);
 col+=vec3(.097,.034,.009)*smoothstep(.19,.37,-p.y);
 col*=grain*(.75+.65*direct);
 col+=vec3(1,.79,.46)*(flash*4.+fres*(.32+.7*wrap));
 return col;
}
// Downward transport of two overlapping parcels
float flow(vec2 p){
 float a=phase,b=fract(phase+.5);
 vec2 u=p+vec2(0,a*1.62),v=p+vec2(0,b*1.62);
 float w=.5-.5*cos(ang);
 return mix(noise(v)+.45*noise(v*2.4)+.22*noise(v*5.3),noise(u)+.45*noise(u*2.4)+.22*noise(u*5.3),w);
}
float cloud(vec2 p){
 float d=-p.y;
 float t=flow(p*vec2(5,3));
 float x=p.x+.17*(d+.15)*(t-.79)+.11*sin(5.*d-ang)*d;
 float f=flow(vec2(x*10.,p.y*4.)+t*.8);
 float silk=flow(vec2(x*23.,p.y*8.)+vec2(1.8*f,t));
 x+=.09*(silk-.8)*d;
 float width=.32+.19*d;
 return smoothstep(.12,.46,d)*exp(-sq(x/width)*1.7)*(.14+.54*sq(f)+.33*sq(silk))*(.29+.75*t);
}
vec3 tea(vec2 p){
 float x=p.x-.38*p.y;
 float light=exp(-sq(x+.86)*1.7);
 float rays=noise(vec2(x*8.,sin(ang)*.22))+.45*noise(vec2(x*25.,cos(ang)*.15));
 vec3 col=vec3(.042,.006,.002)+vec3(1.,.32,.028)*light*(.25+.49*rays)*exp(1.65*p.y-.8);
 col+=vec3(.28,.049,.005)*exp(-sq(p.x-1.23)*6.+p.y);
 float y=.84-p.y+.013*sin(7.*p.x+ang)+.021*noise(vec2(p.x*9.,sin(ang)))+.012*sin(14.*p.x-ang);
 float ripple=noise(vec2(p.x*5.,y*86.+sin(ang)))+.45*noise(vec2(14.*p.x,y*203.+cos(ang)));
 col*=1.-.72*exp(-sq((p.x+.12+.083*ripple)/.44)-sq(y/.1));
 col*=1.-.91*smoothstep(-.04,.06,-y);
 col+=vec3(1,.61,.18)*exp(-abs(y)*14.)*(.08+light*1.5)*sq(ripple);
 return col;
}
float dust(vec2 p,float scale,float speed,float id){
 vec2 u=p*scale;
 u.x+=sin(6.*p.y-ang+id)*.4;
 u.y+=phase*speed;
 vec2 cell=floor(u);cell.y=mod(cell.y,speed);
 vec2 r=vec2(hash(cell+id),hash(cell-id));
 vec2 f=fract(u)-.5-(r-.5)*.68;
 float h=hash(cell+44.);
 return (1.-smoothstep(.012,.065+.085*h,length(f)))*h*h;
}
// Rising air pockets with a bright lower internal reflection
vec3 air(vec2 p,float scale,float speed,float id,vec3 bg){
 vec2 u=p*scale;
 u.x+=.24*sin(ang+id+4.*p.y);
 u.y-=phase*speed;
 vec2 cell=floor(u);cell.y=mod(cell.y,speed);
 vec2 r=vec2(hash(cell+id),hash(cell-id));
 float h=hash(cell+44.);
 if(h<.84)return bg;
 vec2 f=(fract(u)-.5-(r-.5)*.57)/(.026+.095*h*h);
 float d=length(f);
 vec3 c=bg*(.36+.54*smoothstep(.57,.8,d));
 c+=vec3(1.,.71,.32)*(exp(-sq(9.*(d-.78)))*sat(-f.y+.36*f.x)+3.*exp(-38.*dot(f+vec2(.32,-.5),f+vec2(.32,-.5))));
 return mix(bg,c,(1.-smoothstep(.82,1.08,d))*smoothstep(.84,.98,h)*smoothstep(.12,.6,r.y)*(1.-smoothstep(.69,.82,p.y)));
}
void main(){
 phase=fract(uTime/3.);ang=6.2831853*phase;
 vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
 if(uCamMode==1)uv=uv*.4+vec2(.126,.035);
 vec2 p=uv-vec2(-.055+.042*sin(ang),.18+.045*cos(ang));
 wear=.043*(1.-cos(ang))+.07*uOpen;
 size=.406-.42*wear-.055*uOpen;
 vec3 col=vec3(0);
 vec3 ro=vec3(p,1.1),rd=vec3(0,0,-1);
 ro.xy=turn(-.24+.095*sin(ang))*ro.xy;
 ro.yz=turn(.28+.11*sin(ang))*ro.yz;rd.yz=turn(.28+.11*sin(ang))*rd.yz;
 ro.xz=turn(.72+.14*cos(ang))*ro.xz;rd.xz=turn(.72+.14*cos(ang))*rd.xz;
 // Clip to the maximum remaining sugar extent before sampling displacement.
 vec3 inv=sign(rd)/max(abs(rd),vec3(.00001));
 vec3 mid=-ro*inv, span=(size+.057)*abs(inv);
 vec3 nearT=mid-span,farT=mid+span;
 float t=max(max(nearT.x,nearT.y),nearT.z);
 float limit=min(min(farT.x,farT.y),farT.z);
 bool solid=false;
 if(t<=limit)
 for(int i=0;i<74;i++){
  vec3 q=ro+t*rd;
  float d=shape(q);
  if(d<.00075){col=sugar(q,-rd);solid=true;break;}
  t+=.45*d;if(t>limit)break;
 }
 if(!solid){
 col=tea(uv);
 float shadow=exp(-sq((p.x+.39*p.y)/.37))*smoothstep(.1,.48,-p.y)*exp(1.45*p.y);
 col*=1.-.82*shadow;
 if(p.y<-.05 && abs(p.x)<1.25){
 float fog=cloud(p);
 col=mix(col,vec3(.87,.48,.22),1.-exp(-.49*fog));
 float grains=dust(p,20.,27.,3.)+dust(p,39.,62.,7.)+dust(p,64.,75.,18.);
 col+=vec3(1.,.71,.36)*grains*(1.6+fog*2.)*smoothstep(.05,.4,-p.y)*exp(-sq(p.x/.52)*1.5+p.y);
 }
 col=air(uv,6.,15.,28.,col);
 }
 // Coarser fragments separate along the wetted bottom lip.
 if(p.y<-.16){
 vec2 drift=p+vec2(.043*sin(7.*p.y+ang),0.);
 float release=smoothstep(.2,.46,-p.y)*exp(-sq(drift.x/.36)*1.4+1.25*p.y);
 col+=release*vec3(1.,.82,.55)*(5.*dust(drift,11.,24.,59.)+2.6*dust(drift,17.,38.,36.));
 }
 col+=vec3(1,.65,.28)*(.036*dust(uv,6.,5.,66.)+.065*dust(uv,15.,9.,24.));

 col=air(uv,12.,26.,12.,col);
 col*=1.-.24*dot(uv*.75,uv*.75);
 col=clamp((col*(2.51*col+.03))/(col*(2.43*col+.59)+.14),0.,1.);
 col=pow(col,vec3(.4545));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1);
}
