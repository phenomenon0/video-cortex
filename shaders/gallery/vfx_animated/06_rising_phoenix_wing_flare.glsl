#version 300 es
// Rising phoenix wing flare | solar updraft
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx-animated-lib-06-rising-phoenix-wing-flare
// David Hoskins hash and Krzysztof Narkowicz filmic curve, see THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;
const float TAU=6.28318530718;
float phase,t,lift,spread,pix;
vec2 orbit;
float sat(float x){return clamp(x,0.,1.);}
float bell(float x){return exp(-x*x);}
float hash(vec2 p){
 vec3 h=fract(p.xyx*.1031); h+=dot(h,h.yzx+33.33);return fract((h.x+h.y)*h.z);
}
float noise2(vec2 p){
 vec2 a=floor(p),u=fract(p);u=u*u*(3.-2.*u);
 return mix(mix(hash(a),hash(a+vec2(1,0)),u.x),mix(hash(a+vec2(0,1)),hash(a+1.),u.x),u.y);
}
float cloud(vec2 p){
 float v=0.;
 for(int i=0;i<5;i++){v+=exp2(-float(i)-1.)*noise2(p);p=mat2(1.7,1.2,-1.2,1.7)*p+9.;}
 return v-.484375;
}
// Two moving gas parcels, zero weight on each reset.
float flow(vec2 p,vec2 v){
 float a=fract(phase+.5);
 return mix(cloud(p-phase*v),cloud(p+17.-a*v),.5+.5*cos(t));
}
vec3 fire(float h){
 h=max(0.,h);
 return vec3(1.5,.072+.29*h,.009+.035*h*h)*h;
}
// Composite the long primaries first, then two staggered rows of coverts.
vec3 wings(vec2 p,vec2 ed,float gas,vec3 c){
 vec2 q=vec2(abs(p.x),p.y-lift);
 float key=uLightMode==2?clamp(.63+.42*p.x,.18,1.15):1.;
 for(int i=0;i<32;i++){
  float tier=i<12?0.:i<23?1.:2.;
  float s=i<12?float(i)/11.:i<23?float(i-12)/10.:float(i-23)/8.;
  float rnd=hash(vec2(i,8));
  float lag=.5+.5*cos(t-2.513-.42*s+.15);
  float f=.68+.32*lag;
  vec2 root=vec2(.055+.38*s,.01+.205*s*s)*vec2(f,1.);
  vec2 tip=vec2(.25+1.01*sin(s*1.70),-.374+.88*s+.23*s*s);
  tip.x*=f*(.88+.098*rnd);
  tip.y+=.06*rnd-.52*(1.-lag)*s-.13*(1.-spread);
  tip.y-=.095*s*s;
  tip=mix(tip,root,.29*tier);
  tip.y+=.075*tier+.023*sin(9.*s+t);
  vec2 axis=tip-root;
  float len=length(axis);
  vec2 dir=axis/len;
  vec2 d=q-root;
  float u=dot(d,dir)/len;
  if(u<-.25||u>1.23)continue;
  float b=sat(u);
  float bend=(.064+.11*sin(3.14*s))*(1.-tier*.31);
  float y=dot(d,vec2(-dir.y,dir.x))-bend*4.*u*(1.-u)*(1.-.55*u);
  float w=(.067+.026*rnd)*(1.-.17*tier);
  float flare=smoothstep(.22,1.,b);
  y+=dot(ed,vec2(-dir.y,dir.x))*(.012+.093*flare)+.012*sin(13.*b+t+float(i))*b;
  u+=.12*ed.y*flare;
  b=sat(u);
  float width=w*pow(max(.0,1.-b),.8)*(.75+1.13*b);
  float r=abs(y)/max(.003,width);
  float envelope=smoothstep(-.06,.16,u)*(1.-smoothstep(.78,1.,u));
  float split=noise2(vec2((u*len-abs(y)*1.15)*88.,float(i)));
  float fuel=1.-r+.36*split+.94*gas;
  float depth=smoothstep(-.23,.27,fuel)*envelope;
  float edge=bell((fuel-.08)*10.);
  float spine=bell(y/(.003+.006*(1.-b)));
  float barb=noise2(vec2((u*len-abs(y)*1.15)*200.,float(i)));
  barb=mix(barb,.5,smoothstep(.22,.7,pix*200.));
  float heat=(.021+.63*(1.-b)+.064*tier+1.18*gas+.22*barb+.79*edge+spine*1.49)*(.7+.35*spread);
  heat*=(.53+.81*rnd)*(.75+.46*bell(r*1.75));
  heat+=.38*bell((r-.81)*10.)*(.5+split);
  float trans=exp(-2.45*depth);
  vec3 src=fire(heat)*key;
  if(uLightMode==3)src+=fire(edge*1.4);
  if(uLightMode==1)src=vec3(.065+.23*(1.-sat(r))+.12*barb+.19*spine);
  c=mix(src,c,trans)+fire(.052)*bell(y/(width+.043))*envelope;
 }
 return c;
}
vec3 vortex(vec2 p,vec2 ed,float gas){
 float h=(p.y+.73)/(.73+lift);
 if(h<0.||h>1.)return vec3(0);
 float env=sin(h*3.14159);
 float rad=.174*env;
 vec3 c=vec3(0);
 for(int i=0;i<9;i++){
  float k=float(i);
  float a=9.*h-t+(.22*k+.19*sin(4.*k))+.21*sin(14.*h-2.*t+k);
  float x=rad*(.7+.06*k)*sin(a)+ed.x*.138*env;
  float d=(p.x-x)/sqrt(1.+3.*env*env*cos(a)*cos(a));
  float w=.009+.026*env;
  float heat=bell(d/w)*(.57+gas*1.95)+.65*bell(d/.004)+.16*bell(d/.082);
  c+=fire(heat)*(.4+.27*cos(a))*(1.-.05*k);
 }
 return c*smoothstep(0.,.022,h)*(1.-smoothstep(.94,1.,h));
}
vec3 stage(vec2 p,vec3 bg){
 if(p.y>-.42)return bg;
 float z=.31/max(.001,-p.y-.42);
 vec2 q=vec2(p.x*z,(z-1.)*2.5);
 float r=length(q);
 float rock=cloud(q*vec2(26.,40.));
 float a=atan(q.y,q.x+1e-6);
 float ring=min(abs(r-.74),abs(r-.778));
 float cut=min(abs(r-.38),abs(r-1.015));
 float intensity=bell(r/.19)*1.8+bell(ring/.013)*(.76+.35*sin(5.*a-t))+bell(cut/.009)*(.34+.23*sin(8.*a+t));
 vec3 c=vec3(.009,.014,.03)+fire(intensity*(1.+rock))+
 fire(.19)*bell(ring/.07)+fire(.52)*bell((p.x+.11*rock)/.13)*exp(-r);
 // Broken amber reflections on the polished ground
 float refl=cloud(vec2(p.x*11.,p.y*95.));
 float trail=bell((abs(p.x)+refl*.29-.57)/.29)*(.4+refl);
 c+=fire(.16)*trail*(.24+spread)*smoothstep(.48,.8,-p.y);
 c+=vec3(.094,.028,.012)*(.5+rock)*exp(-r*.85);
 return mix(bg,c,smoothstep(.43,.61,-p.y));
}
void main(){
 phase=fract(uTime/3.); t=phase*TAU;orbit=vec2(cos(t),sin(t));
 spread=.5+.5*cos(t-2.513); lift=.045+.185*spread;
 pix=max(2./uResolution.y,2.74/uResolution.x);
 vec2 p=(gl_FragCoord.xy-.5*uResolution)*pix;
 if(uCamMode==1){p=p*.43+vec2(.39,lift+.085);pix*=.43;}
 vec2 q=p-vec2(0,lift);
 float r=length(q);
 vec2 ed=vec2(flow(p*6.,vec2(clamp(p.x*2.,-1.,1.)*1.8,3.)),flow(p*7.+41.,vec2(0,3.)));
 float gas=flow(p*18.+ed*3.,vec2(0,7.));
 float fog=cloud(p*3.4+ed*1.6+orbit*.24);
 vec3 c=vec3(.006,.009,.022)+vec3(.009,.024,.046)*smoothstep(-.26,.33,fog);
 c+=fire(.098)*exp(-r*2.25)*(.69+fog*1.5)*(uLightMode==3?2.:1.);
 c=stage(p,c);
 // Foreshortened mirror of the lowest coil, broken up by surface roughness.
 if(p.y<-.73){
  vec2 mirror=vec2(p.x+.055*cloud(p*vec2(40,160)),-1.46-p.y);
  c+=.23*vortex(mirror,ed,gas)*exp(10.*(p.y+.73));
 }
 c+=vortex(p,ed,gas);
 c=wings(p,ed,gas,c);
 float rim=abs(r-.114);
 vec2 radial=q/max(r,.0001);
 float corona=cloud(radial*6.+ed*1.6+orbit);
 c=mix(vec3(.009,.006,.014),c,smoothstep(.11,.116,r));
 float fringe=abs(r-.117-.018*corona);
 c+=fire(1.16*bell(fringe/.0035)*smoothstep(-.18,.18,corona));
 c+=fire(2.8*bell(rim/.005)+.56*bell(rim/.024)+(.48+corona)*exp(-rim*13.)*smoothstep(.095,.124,r));
 c+=fire(1.14)*exp(-rim*16.)*smoothstep(.01,.26,corona)*smoothstep(.112,.126,r);
 for(int i=0;i<145;i++){
  float k=float(i),age=fract(phase+hash(vec2(k,3)));
  float seed=hash(vec2(k,5));
  vec2 center=vec2((seed-.5)*(.6+2.3*age)+.14*sin(k+t),-.72+1.7*age);
  vec2 d=p-center;
  d.x-=d.y*((seed-.5)*1.35+.52*cos(k+t));
  float size=.0012+.0032*pow(hash(vec2(k,11)),2.);
  d.y*=.32+.53*hash(vec2(k,9));
  c+=fire(1.32*sin(age*3.14159)*bell(length(d)/max(size,.5*pix)));
 }
 if(uLightMode==1)c=vec3(dot(c,vec3(.4,.5,.1)));
 c=max(c,vec3(.004));
 c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
 fragColor=vec4(pow(min(c,vec3(.978)),vec3(.45455)),1);
}
