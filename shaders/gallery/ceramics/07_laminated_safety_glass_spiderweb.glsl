#version 300 es
// Laminated safety glass spiderweb: 3D architectural glass-PVB-glass
// sandwich pane with exposed green-tinted beveled edges resting flat on a
// studio bench; an impact site spawns radial and concentric
// fracture planes with projected silver reflections
// while the PVB interlayer holds the shards intact.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;
// Revised flat bench inspection. Hash without sine by David Hoskins,
// ACES fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ceramics-lib-07-laminated-safety-glass-spiderweb
const float TAU=6.283185307;
const vec2 size=vec2(.68,.5), origin=vec2(-.104,.047);
const float H=.027, film=.003;
float px,phase,scan,sev;
float sq(float v){return v*v;}
float gauss(float x){return exp(-x*x);}
float sat(float v){return clamp(v,0.,1.);}
float hash21(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

vec2 hash22(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.xx + q.yz) * q.zy);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float sdRoundBox2(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float sd(vec2 p){return sdRoundBox2(p,size,.015);}
float slab(vec3 p){
 float d=sd(p.xy),z=abs(p.z)-H;
 return max(max(d,z),.7071*(d+z+.004))-.00035;
}
vec3 bench(vec2 p){
 float d=sd(p);
 float grit=vnoise2(p*420.)+.48*vnoise2(p*118.)+.32*vnoise2(p*28.);
 float brush=vnoise2(vec2(p.x*9.,p.y*370.+p.x*63.));
 float pool=gauss((p.x+.8-.45*p.y)*1.23)*gauss(p.y-.45);
 vec3 c=vec3(.013,.017,.024)+vec3(.084,.096,.111)*pool;
 if(uLightMode==3)c+=vec3(.32,.31,.26)*gauss((p.y-.52)*2.);
 if(uLightMode==2)c*=.62;
 c*=.77+.21*grit+.09*brush;
 float shadow=sd(p-vec2(.049,-.036));
 c*=1.-.53*gauss(d/.016)-.23*gauss(d/.068);
 c*=.59+.41*smoothstep(-.02,.03,shadow);
 return c+vec3(.015,.043,.027)*gauss((shadow+.018)/.019)*(.24+.76*gauss((p.x+.43)/.42))*smoothstep(.001,.037,d);
}
// Inspection panel and its narrower companion reflected in the two surfaces.
vec3 lamps(vec2 p){
 float x=p.x-.52*p.y-scan;
 float box=1.-smoothstep(.115,.15,abs(x));
 return vec3(.78,.91,1.)*(.24*gauss(x/.34)+box*.61+.49*gauss((x+.178)/.018))
       +vec3(.64,.86,1.)*.82*gauss((p.y+.23*p.x-.46)/.095);
}
// Project a tilted fracture through its finite ply along the refracted ray.
// The two intersections with ply boundaries give separate silver lips.
void wall(inout vec3 c,float d,vec2 n,vec2 travel,float id,float strength,vec2 p){
 float w=dot(n,travel)+.007*(id-.5);
 float halfW=.41*abs(w)*strength;
 float a=abs(d)-halfW;
 if(a>px*1.6)return;
 float face=1.-smoothstep(-px*.64,px*.64,a);
 float lip=gauss(a/(.52*px+.00021));
 float t=clamp(d/(halfW+.0003),-1.,1.);
 float flake=vnoise2(p*96.+id*12.);
 float hackle=vnoise2(p*370.+n*t*1.1);
 float ridges=vnoise2(p*137.+t*n*.62);
 float align=dot(n,vec2(cos(phase),sin(phase)));
 float glint=gauss((abs(align)-.58+.24*(id-.5)+.16*t+.49*(flake-.5)+.21*(ridges-.5)+.084*(hackle-.5))/.089);
 float strip=gauss((p.x-.52*p.y-scan)/.24);
 vec3 light=vec3(.76,.92,1.)*(.006+1.87*glint+.055*strip);
 if(uLightMode==2)light*=vec3(1.4,1.,.64);
 light*=.31+.22*t*sign(w)+.53*hackle;
 light*=.87+.13*cos(vec3(14.,17.,20.)*(.38+id+.24*ridges+.08*t));
 light+=vec3(.018,.042,.038)*ridges;
 c=mix(c,light,face*strength*.88);
 c+=vec3(.79,.96,1.)*lip*(.029+.15*id+.65*glint+.36*sq(hackle))*(.71+.55*sign(d)*sign(w))*strength*min(1.,.00128/px);
}
float angleAt(float i,float count,float seed){
 return (i+.83*(hash21(vec2(mod(i,count),seed))-.5))*TAU/count;
}
void web(inout vec3 c,vec2 q,vec2 travel,bool rear){
 vec2 p=q-origin;
 float r=length(p);
 float extent=(rear?.39:.68)+sev*.38;
 if(r>extent+.05)return;
 float seed=rear?71.:3., count=rear?14.:27.;
 vec2 warp=vec2(vnoise2(p*9.+seed),vnoise2(p*11.-seed))-.5;
 warp*=.026*smoothstep(.0,.25,r);
 warp+=(vec2(vnoise2(p*45.),vnoise2(p*48.+19.))-.5)*.0052;
 warp+=(vec2(vnoise2(p*157.),vnoise2(p*175.+13.))-.5)*.0017;
 warp+=(hash22(floor(p*460.))-.5)*.00038;
 p+=warp;
 r=max(.00001,length(p));
 float a=atan(p.y,p.x+1e-9)+(rear?.145:0.);
 float i=floor(a*count/TAU);
 if(angleAt(i,count,seed)>a)i--;
 else if(angleAt(i+1.,count,seed)<a)i++;
 float lo=angleAt(i,count,seed),hi=angleAt(i+1.,count,seed);
 float f=(a-lo)/(hi-lo);
 vec2 radial=p/r, tangent=vec2(-radial.y,radial.x);
 vec2 reach;
 for(int k=0;k<2;k++){
  float j=mod(i+float(k),count);
  vec2 h=hash22(vec2(j,seed+4.));
  float end=extent*(.47+.53*h.x);
  reach[k]=end;
  float d=(a-mix(lo,hi,float(k)))*r;
  float fade=(1.-smoothstep(.62*end,end,r))*(rear?.56:1.);
  wall(c,d,tangent,travel,h.y,fade,q);
  float split=.061+.21*h.y;
  if(k==0 && r>split && h.x>.16){
   float s=(1.-exp(-8.*(r-split)));
   wall(c,d-s*r*(hi-lo)*(.38+.43*h.y),tangent-radial*.25,travel,1.-h.y,fade*.69,q);
  }
 }
 float j=mod(i,count);
 float freq=(rear?3.8:5.8)+3.2*hash21(vec2(j,seed+6.));
 float b=log(r+.026)*freq+hash21(vec2(j,seed+31.));
 vec2 h=hash22(vec2(j+seed,floor(b)));
 float slope=(h.y-.5)*.7;
 float bend=(f-.5)*slope+.26*f*(1.-f)+.4*(h.x-.5);
 float d=(fract(b)-.5+bend)*(r+.026)/freq;
 float limit=min(reach.x,reach.y)*(.57+.34*h.x);
 float arcRadius=exp((floor(b)+.5-hash21(vec2(j,seed+31.)))/freq)-.026;
 if(h.x>.23 && arcRadius<limit && arcRadius>.022)
 wall(c,d,radial+tangent*(slope+.16-.32*f)/(freq*(hi-lo)),travel,h.y,(rear?.39:.74)*(1.-smoothstep(limit-.032,limit,arcRadius)),q);
}
vec3 impact(vec3 c,vec2 p){
 float r=length(p);
 if(r>.115)return c;
 vec2 x=p*vec2(238.,322.)+vec2(vnoise2(p*213.),vnoise2(p*276.))*.84;
 x+=.29*vec2(vnoise2(p*649.),vnoise2(p*676.));
 vec2 cell=floor(x),local=fract(x);
 float first=9.,second=9.,id=0.;
 for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
  vec2 v=vec2(i,j);
  vec2 h=hash22(cell+v);
  vec2 d=v+.12+.76*h-local;
  float l=dot(d,d);
  if(l<first){second=first;first=l;id=h.x;}
  else second=min(second,l);
 }
 float rim=gauss((second-first)*9.);
 float crushed=1.-smoothstep(.017,.073+sev*.018,r+.022*(id-.5));
 float dust=vnoise2(p*884.);
 float cone=gauss((r+.005*dust-.031)/.006);
 vec3 chips=vec3(.83,.95,1.)*(.018+.44*rim+1.6*gauss((id-.5-.31*cos(phase))/.115)+.41*gauss(r/.016)+.35*cone)*(.37+1.23*dust);
 return mix(c,chips,crushed);
}
vec3 render(vec2 uv){
 vec3 target=uCamMode==1?vec3(origin,H):vec3(0.,-.069,0.);
 vec3 eye=target+vec3(.91,-1.85,2.75);
 vec3 fw=normalize(target-eye),rt=normalize(cross(fw,vec3(0,0,1))),up=cross(rt,fw);
 vec3 rd=normalize(fw+(uv.x*rt+uv.y*up)/length(eye-target));
 vec3 p=eye+rd*((H+.00035-eye.z)/rd.z);
 if(sd(p.xy)>-.005){
 for(int i=0;i<24;i++){
  float d=slab(p);
  if(d<.00002)break;
  p+=rd*d;
  if(p.z < -H-.0004)return bench(eye.xy+rd.xy*((-H-.00035-eye.z)/rd.z));
 }
 }
 vec3 ray=refract(rd,vec3(0,0,1),1./1.52);
 vec2 stepZ=ray.xy/(-ray.z);
 vec2 exitP=p.xy+stepZ*2.*H;
 float d=sd(p.xy),e=sd(exitP);
 if(d>-.004 || e>-.004){
  float h=d>-.004?p.z:H-sat((-.004-d)/max(.000001,e-d))*2.*H;
  float stripe=gauss((abs(h)-film)/.0016);
  float l=.24+.14*vnoise2(vec2((p.x+p.y)*19.,h*460.))+.6*gauss((p.x+.3*p.y-scan)/.25)+.3*gauss((h+.017)/.006);
  vec3 col=vec3(.004,.079,.051)*l*(.51+.46*gauss((h-.011)/.005)+.44*gauss((h+.016)/.004))+vec3(.05,.11,.082)*stripe;
  col+=vec3(.64,.91,.87)*(.23+.62*gauss((p.x-p.y*.5-scan)/.29)+.34*gauss((p.x+.54)/.25))*(.58*gauss((d+.003)/.0013)+.47*gauss((e+.003)/.0014)*smoothstep(H-.004,H,p.z)+.38*gauss((abs(p.z)-H+.003)/.0014));
  return col;
 }
 vec3 c=bench(exitP)*exp(vec3(7.,1.3,2.9)*(.054/ray.z));
 vec2 travel=stepZ*(H-film);
 web(c,exitP-.5*travel,travel,true);
 web(c,p.xy+.5*travel,travel,false);
 c=impact(c,p.xy-origin);
 float F=.043+.957*pow(max(0.,1.+rd.z),5.);
 return c*.92+F*(lamps(p.xy)+.61*lamps(exitP));
}
void main(){
 phase=TAU*fract(uTime/3.);
 scan=.79*cos(phase+.21);
 sev=sat(uOpen);
 px=(uCamMode==1?.41:1.46)/min(uResolution.y,.75*uResolution.x);
 vec2 p=gl_FragCoord.xy-.5*uResolution;
 vec2 o=vec2(.23,.18);
 vec3 x=.5*(render((p+o)*px)+render((p-o)*px));
 x=max(x,vec3(.002));
 x=x/(1.+.16*x);
 x=pow((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),vec3(1./2.2));
 if(uLightMode==1)x=vec3(dot(x,vec3(.299,.587,.114)));
 fragColor=vec4(x,1.);
}
