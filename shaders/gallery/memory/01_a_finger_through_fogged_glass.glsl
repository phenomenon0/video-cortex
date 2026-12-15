#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
uniform vec3 uTouch,uPrior;
out vec4 fragColor;
const float tau=6.2831853;
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
vec3 rand3(vec2 p){
 uvec3 q=uvec3(ivec3(p.xyx))*uvec3(1597334677u,3812015801u,2798796415u);
 q=(q^q.zxy^(q.yzx>>3))*2246822519u;
 q=(q^(q>>16))*3266489917u;
 return vec3(q^(q>>15))/4294967296.;
}
float noise2(vec2 p){
 vec2 i=floor(p),f=p-i;f=f*f*(3.-2.*f);
 return mix(mix(rand3(i).x,rand3(i+vec2(1,0)).x,f.x),
 mix(rand3(i+vec2(0,1)).x,rand3(i+1.).x,f.x),f.y)-.5;
}
vec3 film(vec3 c){return sqrt(clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.));}
vec2 arc(float a){return vec2(-.055,-.64)+.79*vec2(sin(a),cos(a));}
// Circle of confusion with a slightly brighter pupil edge
vec3 lamp(vec2 p,vec2 pos,float radius,vec3 c,float haze){
 vec2 q=(p-pos)/radius;
 float r=length(q),b=.11+haze*1.9;
 return c*((1.-smoothstep(1.-b,1.+b,r))*(.72+.35*r*r)/(1.+4.*haze)
 +.16*exp(-r*r*.28));
}
vec3 night(vec2 p,float haze){
 vec3 c=vec3(.004,.012,.022);
 // Lamps along the quay, receding to the left
 vec3 amber=vec3(1.,.31,.068),blue=vec3(.09,.61,.87);
 c+=lamp(p,vec2(-.246,.102),.055,vec3(2.,.85,.32),haze);
 c+=lamp(p,vec2(-.181,.087),.033,amber*.86,haze);
 c+=lamp(p,vec2(-.104,.067),.018,amber*.47,haze);
 c+=lamp(p,vec2(-.052,.074),.012,amber*.75,haze);
 c+=lamp(p,vec2(.221,.094),.044,blue*1.18,haze);
 c+=lamp(p,vec2(.292,.078),.029,blue*.36,haze);
 c+=lamp(p,vec2(-.395,.032),.029,vec3(.98,.102,.028),haze);
 c+=lamp(p,vec2(-.461,.025),.018,amber*.88,haze);
 c+=lamp(p,vec2(.448,.018),.055,amber*1.2,haze);
 c+=lamp(p,vec2(.381,.013),.021,amber*.9,haze);
 c+=lamp(p,vec2(.056,.19),.029,amber*.64,haze);
 c+=lamp(p,vec2(.097,.196),.014,amber*.68,haze);
 c+=lamp(p,vec2(-.022,.257),.022,blue*.26,haze);
 return c;
}
// Closest wet cap, using a cell margin for the entire footprint
vec3 bead(vec2 p,float scale,float density){
 vec2 g=p*scale;
 vec3 h=rand3(floor(g));
 float r=.038+.287*h.z*h.z;
 vec2 q=(fract(g)-.5-(h.xy-.5)*(.99-2.32*r))/r;
 q.y*=.91+.13*h.x;
 q.x*=1.+.09*clamp(q.y,-1.,1.);
 return vec3(q,h.y<density?length(q):10.);
}
void main(){
 float t=3.*fract(uTime/3.);
 float zoom=uCamMode==1?.4:1.;
 vec2 aspect=uResolution/uResolution.y;
 vec2 p=(gl_FragCoord.xy/uResolution.y-.5*aspect)*zoom;
 if(uCamMode==1)p+=vec2(-.207,.245);
 
 float travel=smoothstep(.02,1.67,t);
 float angle=mix(-.98,.71,travel);
 float a=clamp(atan(p.x+.055,p.y+.64),-.98,angle);
 vec2 tip=arc(angle);
 float d=distance(p,arc(a)),s=a*.79;
 float age=max(0.,t-(.02+1.65*(.5-sin(asin(clamp(1.-2.*(a+.98)/1.69,-1.,1.))/3.))));
 float pressure=smoothstep(0.,.22,t)*(1.-smoothstep(2.77,3.,t));
 if(uTouch.z>0.){
  tip=(uTouch.xy-.5)*aspect*zoom+vec2(-.207,.245)*float(uCamMode==1);
  vec2 delta=uPrior.z>0.?(uPrior.xy-uTouch.xy)*aspect*zoom:vec2(0);
  float k=sat(dot(p-tip,delta)/max(dot(delta,delta),1e-7));
  d=length(p-tip-k*delta);s=k*length(delta);
  age=mix(uTouch.z,max(uPrior.z,uTouch.z),k);
  pressure=1.;
 }
 // Gravity carries displaced liquid down the underside of the stroke.
 float x=p.x+.003*noise2(p*24.)+.001*noise2(p*75.);
 vec2 fall=vec2(x+.165,x-.102);
 vec2 top=vec2(.032,.018);
 vec2 span=vec2(.146,.066)*smoothstep(vec2(.70,1.),vec2(1.94,2.35),vec2(t));
 vec2 along=top-p.y;
 vec2 trails=exp(-abs(fall)*vec2(132.,207.))*smoothstep(vec2(-.02),vec2(.015),along)
             *(1.-smoothstep(span,span+.01,along));
 float runoff=uTouch.z>0.?0.:smoothstep(.7,1.25,t)*(1.-smoothstep(2.28,3.,t));
 float track=runoff*(trails.x+trails.y);
 vec2 drop=vec2(fall.x,(span.x-along.x)*.73)/.012;
 vec2 second=vec2(fall.y,(span.y-along.y)*.8)/.008;
 if(length(second)<length(drop))drop=second;
 drop.x*=1.+.19*clamp(drop.y,-1.,1.);
 float m=noise2(p*6.)+.52*noise2(p*17.)+.29*noise2(p*42.)+.18*noise2(p*122.);
 float grit=noise2(p*360.);
 float grain=rand3(floor(gl_FragCoord.xy)).z-.5;
 float w=.118+.009*sin(12.*s)+.003*sin(47.*s);
 float edge=d-w+.011*m+.004*grit;
 float recovery=smoothstep(.39,1.48-.22*m,age);
 float wipe=pressure*(1.-smoothstep(-.024-.10*recovery,.004,edge+.12*recovery+.033*recovery*m))*(1.-recovery);
 float ridges=noise2(vec2((d+.002*m)*392.,s*6.));
 float rings=sin(1060.*(d+.001*m)+ridges*2.);
 float drag=smoothstep(.034,.12,d)*(.5+ridges);
 wipe*=.991-.19*drag+.008*rings;
 // Latent ridge transfer in the last, compressed pad contact
 vec2 pad=p-tip;
 pad.x+=.21*pad.y+.014*sin(31.*pad.y);
 float whorl=length(pad*vec2(1.,.72)+vec2(.016,-.014))+.003*m;
 float imprint=exp(-135.*dot(p-tip,p-tip))*smoothstep(.005,.034,whorl);
 wipe*=1.-imprint*(.074+.065*sin(1140.*whorl+1.7*grit))*smoothstep(.06,.34,age);
 float rim=edge+.003*noise2(vec2(s*70.,p.y*6.))+.0018*grit;
 float wet=pressure*(1.-recovery);
 float bank=wet*exp(-abs(rim)*215.);
 float lip=wet*exp(-abs(rim-.003)*570.);
 vec3 pearls=bead(p+vec2(.03,rim*.3),74.,1.);
 float pearl=(1.-smoothstep(.68,1.1,pearls.z))*exp(-abs(rim)*95.)*wet;
 bank+=pearl*.55;
 vec2 warp=p+.005*vec2(m,noise2(p*21.));
 vec3 b=bead(warp,13.,.33);
 vec3 smallB=bead(warp+2.3,39.,.69);
 if(b.z>1. && smallB.z<b.z)b=smallB;
 vec3 micro=bead(p,113.,.95);
 if(b.z>1. && micro.z<b.z)b=micro;
 float runCap=runoff*(1.-smoothstep(.88,1.02,length(drop)));
 b=mix(b,vec3(drop,length(drop)),runCap);
 float cap=(1.-smoothstep(.84,1.02,b.z))*(1.-wipe);
 vec2 n=b.xy*cap;
 vec2 light=uLightMode==2?vec2(.57,.02):vec2(-.32,.48);
 float key=exp(-length((p-light)*vec2(2.,2.5)));
 vec3 cool=vec3(.19,.41,.56),warm=vec3(1.,.47,.19);
 if(uLightMode==3)light=vec2(.04,.1);
 vec3 fog=(.065+1.85*key+.18*p.y)*cool+warm*.52*exp(-length((p-vec2(.49,.21))*3.9));
 if(uLightMode==3)fog+=warm*1.1*exp(-length(p-light)*4.);
 fog*=1.-.57*track+.56*m+.34*grit+.16*grain+.24*noise2(p*vec2(120,5));
 vec3 city=night(p-.115*n+vec2(.004*m,.001*grit+.018*bank),(1.-wipe)*(1.-uOpen));
 float cleared=mix(wipe,1.,.77*uOpen);
 vec3 c=mix(fog,city,.065+.929*cleared);
 c*=1.-.74*cap-.49*bank;
 vec2 L=(light-p)*inversesqrt(max(1e-6,dot(light-p,light-p)));
 vec2 h=n-.57*L;
 float spec=exp(-75.*dot(h,h))+.34*exp(-145.*dot(h+vec2(.23,.04),h+vec2(.23,.04)));
 c+=cap*(city*.4+.07)*exp(-6.*sq(b.z-.53));
 float caustic=exp(-32.*sq(b.z-.77))*sat(-dot(n,L)*1.4);
 c+=cap*((cool+.5)*spec*2.+caustic*(fog+.16))+.019*bank+.21*lip+.43*pearl;
 c*=1.-.52*dot(p,p);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(film(max(c,vec3(.002)))+.022*grain,1);
}
