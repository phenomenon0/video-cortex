#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;
const float TAU = 6.28318530718;

// -----------------------------------------------------------------------------
// Hash & Noise Utilities
// -----------------------------------------------------------------------------

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

vec3 hash32(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Impact crater in flour powder. Original provenance in credit.md, granular/04.
// Hoskins hashes, Quilez smooth minimum, Narkowicz ACES fit (THIRD_PARTY_NOTICES.md).
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float n(vec2 p){return noise2(p)-.5;}
const mat2 rot=mat2(.8,.6,-.6,.8);
float fb(vec2 p){return n(p)+.5*n(rot*p*2.1+17.)+.25*n(p*4.4-5.)+.125*n(p*8.9);}
float low(float a,float b,float k){return min(a,b)-.25*k*sq(max(0.,1.-abs(a-b)/k));}
float R,depth;
// Cohesive pieces with a crushed base and an uneven crown.
float crumb(vec2 p,float freq){
 vec2 g=p*freq, cell=floor(g), q=fract(g);
 float h=0.;
 for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
  vec2 k=vec2(i,j);
  vec3 seed=hash32(cell+k+13.);
  vec2 v=q-k-.08-.84*seed.xy;
  float radius=.055+.31*sq(seed.z);
  float z=dot(v,v)+.45*abs(v.x*v.y);
  h=max(h,radius*.72*sq(max(0.,1.-z/(radius*radius))));
 }
 return h/freq;
}
float terrain(vec2 p){
 float r=length(p);
 if(r>1.92)return 0.;
 vec2 d=p/max(r,.01);
 float m=fb(p*3.+3.2), f=fb(p*19.);
 float apron=length((p-vec2(.053,-.02))*vec2(.94,1.11))+.125*m+.016*f;
 float bed=.37-.101*apron*apron+(.048*m+.009*f)*smoothstep(.21,.91,r/R);
 bed=low(bed,.51*(1.41-apron),.155);
 float sector=n(d*3.1+1.2)+.36*n(d*7.+p*4.);
 float stream=n(d*11.+r*2.)+.38*n(d*26.+p*7.);
 float ray=max(0.,.29+sector+.68*stream);
 float u=r/R;
 float s=u+(.054*sector+.012*f+.006*stream)*smoothstep(.42,1.,u);
 float bowl=-depth+(depth+.105)*sq(s);
 float lip=(.081+.05*sector+.019*f+.009*stream)*bell((s-1.)/.34);
 float outflow=smoothstep(.94,1.2,u)*exp(-max(u-1.2,0.)*2.5);
 float ridge=.056*ray*outflow*(.72+f);
 // Discontinuous slump scarps just under the crest, localized by cohesion.
 float slip=smoothstep(-.1,.26,n(d*3.9+8.)+.22*f);
 float seam=u+.065*m+.021*f+.058*sector-.818;
 bowl+=slip*(.015*smoothstep(-.028,.028,seam)-.0075)*bell(seam/.113);
 float h=bed+low(bowl,lip,.061)+ridge;
 float fragments=max(0.,f+.34*n(p*59.)-.13);
 h+=fragments*(.022*bell((u-1.)/.39)+.024*ray*outflow+.021*smoothstep(.95,1.32,apron));
 float pieces=crumb(p+vec2(f,n(p*39.))*.019,9.1)+crumb(rot*p+vec2(m,f)*.014,18.2);
 float broken=smoothstep(.92,1.14,u)*(.18+.48*bell((u-1.08)/.39)+.41*ray*outflow+.11*smoothstep(1.,1.4,apron));
 h+=pieces*broken;
 return max(0.,h)+pieces*(.015+.62*smoothstep(.03,.44,m+.5*f))*smoothstep(1.22,1.4,apron)*(1.-smoothstep(1.38,1.77,r));
}
float flour(vec2 p){
 float u=length(p)/R;
 float rough=.61+.61*smoothstep(.3,.85,u)+.7*bell((u-1.05)/.31);
 return rough*(.0027*fb(p*51.)+.0022*n(rot*p*178.)+.00135*n(p*345.));
}
float lightAt(vec3 p,vec3 l){
 float vis=1.,t=.004;
 for(int i=0;i<58;i++){
  vec3 q=p+l*t;
  float h=q.y-terrain(q.xz);
  vis=min(vis,.5+4.5*h/t);
  if(vis<=0.||q.y>.67||t>2.)break;
  t+=max(.002+t*.086,.4*h);
 }
 return smoothstep(0.,1.,vis);
}
vec3 aces(vec3 x){return clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.);}
void main(){
 R=.465+.12*uOpen;depth=.24+.068*uOpen;
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec3 target=uCamMode==1?vec3(-.32,.34,-.13):vec3(0.,.28,.026);
 vec3 view=normalize(uCamMode==1?vec3(.59,1.15,1.):vec3(.14,1.26,1.));
 vec3 right=normalize(cross(vec3(0,1,0),view));
 vec3 up=cross(view,right);
 vec3 ro=target+view*5.;
 vec3 rd=normalize((right*uv.x+up*uv.y)*(uCamMode==1?.91:2.00)-5.*view);
 float t=(.71-ro.y)/rd.y, prev=t;
 for(int i=0;i<108;i++){
  vec3 q=ro+t*rd;
  float h=q.y-terrain(q.xz);
  if(h<.00012){
   if(h<0.)for(int k=0;k<6;k++){
    float mid=.5*(prev+t);vec3 a=ro+mid*rd;
    if(a.y>terrain(a.xz))prev=mid;else t=mid;
   }
   break;
  }
  prev=t;t+=.38*h;
 }
 vec3 pos=ro+t*rd;
 vec2 p=pos.xz;
 float a=TAU*fract(uTime/3.)-2.08;
 if(uLightMode==2)a=.15+.45*sin(a);
 if(uLightMode==3)a=1.57+.57*sin(a);
 vec3 L=normalize(vec3(-cos(a),uLightMode==2?.22:.51,-sin(a)));
 float H=terrain(p);
 vec2 e=vec2(uCamMode==1?.001:.002,0.);
 vec4 taps=vec4(terrain(p+e),terrain(p-e),terrain(p+e.yx),terrain(p-e.yx));
 float micro=flour(p);
 vec4 fine=vec4(flour(p+e),flour(p-e),flour(p+e.yx),flour(p-e.yx));
 vec4 b=taps+fine;
 vec3 N=normalize(vec3(b.y-b.x,2.*e.x,b.w-b.z));
 float cavity=(dot(b,vec4(.25))-H-micro)/e.x;
 float ao=exp(- .88*max(0.,cavity));
 for(int i=0;i<4;i++){
  vec2 v=rot*vec2(.012*exp2(float(i)*1.42),0.);
  float dh=terrain(p+v)+terrain(p-v)+terrain(p+v.yx*vec2(1,-1))+terrain(p-v.yx*vec2(1,-1))-4.*H;
  ao*=exp(-.22*max(0.,dh)/length(v));
 }
 float shadow=lightAt(vec3(p.x,H+.001,p.y),L);
 float lam=max(0.,dot(L,N));
 float direct=(lam+.048)*shadow;
 vec3 col=vec3(.175,.182,.20)*ao*(.64+.36*N.y)+vec3(1.45,1.2,.91)*direct*sqrt(ao);
 float dust=fb(p*7.)*.18+.21*n(p*85.)+.23*n(p*301.)+.45*(1.53-length(p));
 float cover=max(smoothstep(0.,.0017,H),smoothstep(.01,.34,dust));
 vec3 slate=vec3(.031,.042,.053)*(.54+.91*shadow)*(.92+.29*fb(p*vec2(4.,13.))+.13*n(p*95.));
 col=mix(slate*ao,col,cover);
 col=pow(aces(col*(1.-.27*dot(uv,uv))),vec3(1./2.2));
 if(uLightMode==1)col=vec3(dot(col,vec3(.299,.587,.114)));
 fragColor=vec4(col,1.);
}
