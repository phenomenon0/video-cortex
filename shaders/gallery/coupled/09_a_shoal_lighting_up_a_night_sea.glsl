#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float T=6.283185307;
float sat(float a){return clamp(a,0.,1.);}
float sq(float x){return x*x;}
float h(vec2 p){
 uvec2 q=floatBitsToUint(p+321.);
 uint a=q.x*1597334677u+q.y*3812015801u;
 a=(a^(a>>16))*2246822519u;
 a=(a^(a>>13))*3266489917u;
 return float(a^(a>>16))*2.3283064e-10;
}
float noise(vec2 p){
 vec2 i=floor(p),f=p-i; f=f*f*(3.-2.*f);
 return mix(mix(h(i),h(i+vec2(1,0)),f.x),mix(h(i+vec2(0,1)),h(i+1.),f.x),f.y);
}
float water(vec2 p){
 mat2 m=mat2(1.85,1.13,-1.13,1.85);
 return .51*noise(p)+.27*noise(m*p)+.15*noise(m*m*p)+.07*noise(m*m*m*p);
}
float t,px;
vec2 tide;
float disk(vec2 p,float r,float aa){return 1.-smoothstep(r-aa,r+aa,length(p));}
vec3 fish(vec3 bg,vec2 p,float id,float beat,float aa,float light){
 float x=.49-p.x;
 float u=sat(x/.84);
 float bank=sin(id*54.+t+sin(beat)*.19);
 float y=p.y/(.89+.11*bank+.085*sin(id*193.))-(.004+.053*u*u*u)*sin(beat-5.6*x)+.014*sq(2.*u-1.);
 float a=sqrt(max(0.,u*(1.-u)));
 float r=.209*a*(1.18-.75*u)+.024*smoothstep(.58,.82,u);
 float d=max(abs(y)-r,max(-x,x-.848));
 float v=abs(y);
 float tail=max(max(.775+1.52*v-x,x-.884-1.14*v-.014*sin(v*32.)),v-.126);
 tail=max(tail,x-1.008-.016*sin(beat));
 float dorsal=max(max(.393+(y-.072)*.55-x,x-.634+1.04*y),y-.137-.013*bank+.015*sin(x*32.));
 dorsal=max(dorsal,.041-y);
 float fin=min(tail,min(dorsal,max(abs(x-.686+y*.63)-.064,abs(y+.041)-.018)));
 float rays=x>.76?sin(42.*atan(v,max(.001,x-.785))):sin(x*291.-y*154.);
 vec3 membrane=vec3(.038,.19,.235)*light*(.56+.29*rays+.65*exp(-abs(fin)*125.));
 if(x>.77)membrane=vec3(.009,.043,.062)*light*(.75+.47*rays)+vec3(.07,.31,.42)*exp(-abs(tail)*156.);
 bg=mix(bg,membrane,(x>.77?.91+.065*rays:.57+.21*rays)*(1.-smoothstep(-aa,aa,fin)));
 if(d>aa)return bg;
 float n=clamp(y/max(.001,r),-1.,1.);
 float roll=sin(id*54.+t+3.*x+sin(beat)*.19);
 float g=x-.216+4.9*y*y+.012*sin(36.*y);
 vec2 st=vec2(x*55.,n*6.);
 st.x+=.5*floor(st.y);
 vec2 tile=fract(st)-.5;
 float scaleEdge=exp(-sq(11.*(length(tile*vec2(.86,1.))-.435)));
 float sc=h(floor(st)+id);
 sc+=.31*scaleEdge*smoothstep(.19,.26,x);
 float f=n+.26*roll+.08*sin(beat-6.*x)+.16*(sc-.5);
 vec3 body=mix(vec3(.075,.17,.21),vec3(.004,.032,.055),smoothstep(.05,.52,f));
 body*=.34+.66*sqrt(max(0.,1.-n*n));
 body+=vec3(.65,.92,1.)*(.4+sc)*exp(-sq((f+.11)*6.))*(.07+1.3*sq(sat(roll+.35)));
 body+=vec3(.036,.22,.29)*(.63+.37*bank)*exp(-sq((n-.88)*9.));
 body*=1.-.78*disk(vec2((fract(x*21.)-.5)/21.,y-.019),.009,aa)*smoothstep(.23,.28,x);
 body*=1.-.74*exp(-sq(g*184.));
 body+=vec3(.052,.105,.12)*exp(-sq((g+.011)*138.));
 float pec=max(max(.216-x,x-.39),abs(y+.023+.23*(x-.22))-.015+.068*(x-.22));
 body=mix(body,vec3(.029,.07,.087)*(.85+.42*sin(480.*y+105.*x)),.77*(1.-smoothstep(-aa,aa,pec)));
 body+=vec3(.06,.17,.23)*exp(-sq((n+.94)*13.));
 body*=.78+.22*noise(vec2(x*83.,n*15.)+id);
 if(g<0.){
 body+=vec3(.14,.18,.16)*exp(-sq(31.*(g+.048)))*exp(-sq(y*22.));
 body*=1.-.8*exp(-sq((y+.007+.19*x)*220.))*(1.-smoothstep(.06,.11,x));
 vec2 e=vec2(x-.104,y-.012);
 body=mix(body,vec3(.175,.16,.092)*(.7+10.*e.y),disk(e,.030,aa));
 body=mix(body,vec3(.001,.004,.009),disk(e,.021,aa));
 body+=disk(e+vec2(.009,-.013),.005,aa)*vec3(.6,.92,1.);
 body+=vec3(.07,.13,.15)*exp(-sq((length(e)-.025)*250.))*sat(e.y*50.);
 body*=.91+.09*sin(115.*g+sin(y*100.));
 }
 body*=light*(.53+.47*sat(.65+bank));
 body+=vec3(.004,.043,.075)*smoothstep(.44,.9,x)*(1.-n*.85)*(1.-uOpen);
 return mix(bg,body,1.-smoothstep(-aa,aa,d));
}
vec3 aces(vec3 x){return clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.);}
void main(){
 t=T*fract(uTime/3.); tide=vec2(cos(t),sin(t));
 float zoom=uCamMode==1?2.5:1.;
 px=1./(zoom*uResolution.y);
 vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
 if(uCamMode==1)p+=vec2(-.15,-.09);
 bool gray=uLightMode==1;
 float sun=uLightMode==2?.48:-.31;
 float z=max(.045,.65-p.y);
 vec2 s=vec2(p.x/z,1./z);
 float caustic=0.;
 if(p.y>.143){
 float swell=water(s*vec2(3.,6.)+tide*.55);
 float rip=water(s*vec2(14.,32.)+swell*6.-tide);

 caustic=smoothstep(.19,.57,p.y+.09*(swell-.5))*sq(rip)*(.2+2.*swell);
 }
 float shafts=noise(vec2((p.x-sun)/(.96-p.y)*15.,1.)+.24*tide);
 float lamp=exp(-3.*length((p-vec2(sun,.54))*vec2(1.24,1.)));
 vec3 key=uLightMode==2?vec3(1.,.56,.25):vec3(.24,.66,1.);
 vec3 c=vec3(.001,.004,.012)+key*(.24+.76*shafts)*lamp*(.16+caustic*3.6)*(uLightMode==3?3.:1.);
 vec2 drift=p*vec2(21.,58.)+.7*tide;
 float fog=water(drift+4.*water(drift*.33-tide));
 float fleck=h(floor(p*870.+tide*10.));
 float glow=gray?.04:1.-.97*uOpen;
 for(int j=0;j<15;j++){
 float l=float(j),depth=l/14.;
 float size=.052+.218*depth*depth;
 float count=floor(1.65/(size*1.34));
 float stepX=1.65/count;
 float offset=h(vec2(l,19.));
 float k=(p.x-1.65*t/T)/stepX+offset*count;
 float cell=floor(k);
 float wave=4.5*p.x-0.58*sin(t)+offset*.57;
 float amp=.112+.065*offset;
 float center=amp*sin(wave)+.19*p.x-.055+(.48-offset)*.38;
 float slope=amp*4.5*cos(wave)+.19;
 float m=inversesqrt(1.+slope*slope);
 float b=(p.y-center)*m/size;
 // Reject the entire stream outside the excursion of any body or wake.
 if(abs(b)>1.54)continue;
 for(int i=-1;i<=2;i++){
 float a=cell+float(i);
 vec2 seed=vec2(mod(a,count),l);
 float id=h(seed),rnd=h(seed+13.);
 float dx=(k-a-.24-.52*id)*stepX;
 float dy=b-(rnd-.5)*1.52-.15*sin(t+id*23.);
 float X=dx/(m*size)+slope*dy;
 if(X < -3.6||X>.66||abs(dy)>.62)continue;
 float pitch=-.58*cos(t)*amp*cos(wave)/.55+.11*cos(t+id*23.)*size/.26;
 float side=dy-X*pitch*(1.-smoothstep(.45,1.3,abs(X)));
 float beat=floor(13.-6.*depth+id*3.)*t+id*63.;
 float scale=.79+.29*h(seed+28.);
 float age=max(0.,-X-.33*scale);
 float w=.043+.115*age;
 float eddy=side+.053*sin(beat-4.9-age*10.)+(fog-.5)*(.17+.59*age);
 float energy=(1.-smoothstep(1.7,2.23,a-k+.24+.52*id))*(1.-smoothstep(.4,.62,abs(dy)))*exp(-age*2.15)*smoothstep(.04,.49,-X)*(.12+id)*(.08+.67*depth)*(.82+abs(slope));
 float trail=exp(-sq(eddy/w))*(.14+fog*fog*1.8+4.*sq(sq(sq(fleck))));
 c+=glow*energy*(vec3(.009,.67,1.08)*trail+vec3(.002,.082,.235)*exp(-sq(dy/.30)));
 if(abs(X)<.61&&abs(side)<.235){
 float light=(.31+depth*.61)*(.21+lamp+id*.55+shafts*.42)*(uLightMode==3?.19:1.);
 vec3 shaded=fish(c,vec2(X,side)/scale,id,beat,px/(size*scale),light);
 c=mix(c,shaded,.58+.42*depth);
 }
 }
 }
 // Suspended marine snow, with a softer near-camera layer.
 for(int i=0;i<2;i++){
 float f=float(i);
 vec2 q=p*(42.-24.*f)+(.18+.12*f)*tide;
 vec2 cell=floor(q);
 float seed=h(cell);
 float radius=length(fract(q)-.25-.5*vec2(seed,h(cell+91.)));
 c+=vec3(.058,.23,.34)*smoothstep(.72,1.,seed)*exp(-sq(radius/(.032+.035*f)))*(.74-.65*f);
 }
 c=pow(aces(c),vec3(.45455));
 if(gray)c=vec3(dot(c,vec3(.21,.72,.07)));
 fragColor=vec4(c,1.);
}
