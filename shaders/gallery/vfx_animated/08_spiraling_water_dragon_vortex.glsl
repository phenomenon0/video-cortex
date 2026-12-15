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
const float LOOP_DUR = 3.0;

// -----------------------------------------------------------------------------
// Math, Hash & Turbulent 3D / 2D Noise Helpers (100% NaN-safe, zero textures)
// -----------------------------------------------------------------------------
float sq(float x) {
    return x * x;
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}
float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}
// Original study credits: glsl-studies/credit.md#shader-vfx_animated-lib-08-spiraling-water-dragon-vortex
// Hoskins hash, Quilez smooth distance union and tetrahedral normal,
// Narkowicz ACES fit. See THIRD_PARTY_NOTICES.md.
float T,spin;
vec2 axis(float a){return vec2(cos(a),sin(a));}
float bell(float a){return exp(-a*a);}
float joinD(float a,float b,float k){
 return min(a,b)-.25*k*sq(max(0.,1.-abs(a-b)/k));
}
float noise(vec2 q){return vnoise2(q)-.5;}
float fb(vec2 q){
 mat2 m=mat2(1.76,1.16,-1.16,1.76);
 return noise(q)+.48*noise(m*q)+.23*noise(m*m*q)+.11*noise(m*m*m*q);
}
// s is unwrapped azimuth. Crests travel one turn along the standing spiral.
vec3 spineAt(float s,float T){
 float f=s-T;
 float y=.314*s+.11*sin(1.4*s+T)+.064*sin(3.*f+.4*s);
 float r=.46+.085*s+.14*sin(2.*f+.3*s)+.13*sin(s*.86);
 float w=(.29+.055*sin(3.*f)+.064*sin(1.5*s-T)+.10*bell((s-13.8)*1.6))*(1.-smoothstep(14.15,15.85,s));
 return vec3(r,y,w);
}
vec4 field(vec3 p){
 float r=length(p.xz),a=atan(p.z,p.x+1e-7);
 float s=a-spin;
 s+=TAU*floor(.5+(p.y/.314-s)/TAU);
 vec3 c=spineAt(s,T);
 float x=r-c.x,y=p.y-c.y;
 float f=s-T;
 vec2 q=vec2(x,y-.12*x-.15*sin(2.*f)*x);
 float rough=.044*noise(4.*p.xz+axis(T)*1.7+p.y*4.)+.017*noise(12.*p.xz+p.y*9.+axis(T)*2.);
 float d=length(q*vec2(.78,1.14))-c.z+rough;
 float lip=(.12+.23*sq(.5+.5*sin(4.*f+sin(2.*s)))+.11*sin(7.*f))*smoothstep(0.,.6,x);
 lip*=smoothstep(.025,.16,c.z);
 float sheet=length(vec2(.22*(x-c.z),q.y-lip))-.31*c.z+rough*2.25+.029*(1.-smoothstep(.02,.14,c.z));
 d=joinD(d,sheet,.07);
 d=max(d,max(.96*(s-15.85),.20-r));
 d=max(d,p.y-5.36);
 d=max(d,r-3.1);
 float u=x,v=y;
 if(p.y<1.46){
   float h=a-T;
   float ridge=1.73+.26*sin(3.*h+r*.45)+.11*sin(5.*a+T);
   float crest=.14+.66*sq(sq(sin(h+1.4)))+.13*sin(7.*h)+.06*cos(13.*a-2.*T);
   float wave=p.y-.078-.46*bell(r*1.55)-.16*bell((r-1.)*1.7)-.075*sin(10.*r+3.*a-2.*T)*bell(r*.56);
   float wall=length(vec2(r-ridge-.76*sq(p.y),max(0.,p.y-crest)))-max(.022,.25-.31*p.y);
   wave=joinD(wave,wall,.29)+rough*(.35+1.75*bell((r-1.7)*1.6));
   if(wave<d){u=r-ridge;v=p.y;}
   d=joinD(d,wave,.21);
 }
 return vec4(d,u,v,a);
}
float D(vec3 p){return field(p).x;}
vec3 normal(vec3 p){
 vec2 k=vec2(1.,-1.);float e=.002;
 return normalize(k.xyy*D(p+k.xyy*e)+k.yyx*D(p+k.yyx*e)+k.yxy*D(p+k.yxy*e)+k.xxx*D(p+k.xxx*e));
}
vec3 light;
vec3 env(vec3 v){
 float sun=max(0.,dot(v,light));
 return vec3(.005,.012,.029)+vec3(.12,.27,.44)*smoothstep(.1,.92,v.y)
 +vec3(1.,.94,.82)*(16.*pow(sun,65.)+1.3*pow(sun,8.))
 +vec3(.45,.9,1.)*(4.*bell((v.y-.22)*11.)*smoothstep(.1,.8,-v.x)+1.5*bell((v.y+.56)*6.));
}
vec3 shade(vec3 p,vec3 rd){
 vec3 n=normal(p);
 vec4 h=field(p);
 float s=h.w-spin;
 s+=TAU*floor(.5+(p.y/.314-s)/TAU);
 // Track the current in cylindrical space and unroll the radial cross section.
 vec2 local=axis(s-T);
 vec2 flow=local*(1.55+h.y*1.7)+vec2(h.z*2.,s*.43+h.z*1.8);
 vec2 base=axis(h.w-T)*(length(p.xz)+.1)+vec2(p.y*2.,-p.y*2.);
 flow=mix(base,flow,smoothstep(.45,1.22,p.y));
 float curl=fb(flow*2.);
 vec2 uv=flow*5.+curl*1.2;
 float ripple=fb(uv);
 // Resolve capillary ripples across folds where the flow chart is foreshortened.
 vec2 cap=vec2(dot(p,vec3(.78,.41,-.46)),dot(p,vec3(-.26,.81,.57)))*13.+local*3.2;
 float crosswave=fb(cap+ripple);
 float micro=.66*fb(uv*3.4+ripple*.9)+.72*crosswave;
 vec3 bump=vec3(ripple,fb(uv+12.),fb(uv-12.));
 n=normalize(n+.35*bump+.21*vec3(micro,fb(cap+6.),-crosswave));
 float mu=clamp(-dot(rd,n),0.,1.);
 vec3 tr=refract(rd,n,.75);
 float thick=.04+max(0.,-D(p+.13*tr))*2.+max(0.,-D(p+.36*tr))*2.;
 float shadow=exp(-4.*(max(0.,-D(p+.24*light))+max(0.,-D(p+.68*light))));
 float key=.5+.5*dot(n,light);
 float line=bell((ripple+.32*curl+.18*crosswave)*11.);
 vec3 haze=mix(vec3(.003,.065,.21),vec3(.004,.46,.36),smoothstep(-.2,.4,curl+.32*n.y))*(.14+key*key+.58*line)*shadow;
 vec3 trans=exp(-vec3(8.,3.,1.8)*thick);
 vec3 col=mix(haze,env(tr)*.36+vec3(.003,.135,.19),trans);
 vec3 spec=env(reflect(rd,n));
 col=mix(col,spec*shadow,.022+.978*pow(1.-mu,5.))+.082*spec*shadow;
 float foam=smoothstep(.43,.65,min(.32,h.y*.57)+h.z*.27+curl*.32+ripple*.43+micro*.4+.24*fb(cap*3.));
 foam*=smoothstep(.12,.47,p.y);
 float pool=1.-smoothstep(.10,.37,p.y);
 float r=length(p.xz);
 float wake=bell((r-1.58)*1.4);
 vec3 floorLight=vec3(.002,.009,.021)+vec3(.015,.26,.31)*bell(.88*p.x+1.3*ripple)*(.35+key)*smoothstep(-1.,2.,p.z);
 floorLight+=vec3(.025,.29,.39)*wake*(.3+line+.54*ripple)+spec*.012;
 col=mix(col,floorLight,pool);
 col=mix(col,vec3(.74,.93,1.)*(.19+key*shadow+ripple*.32+micro*.36),foam);
 col*=.16+.84*smoothstep(-2.3,1.4,p.z);
 return mix(vec3(.003,.006,.016),col,smoothstep(-3.3,-1.4,p.z)*(1.-smoothstep(3.,6.6,p.z)));
}
vec3 film(vec3 x){return clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,.965);}

// Ballistic packets leave the ridge with tangential velocity and vertical lift.
vec3 spray(vec3 color,vec3 ro,vec3 rd,vec3 up,float depth,float aa){
 for(int i=0;i<156;i++){
   float id=float(i);
   float age=fract(2.*T/TAU+hash12(vec2(id,38.)));
   float birth=T-PI*age;
   float s=.88+14.56*hash12(vec2(id,7.));
   float a=s-.64+.56*sin(birth)+.18*cos(2.*birth);
   vec3 c=spineAt(s,birth);
   vec2 radial=axis(a),tangent=vec2(-radial.y,radial.x);
   vec2 origin=radial*(c.x+c.z*.99);
   if(i<52){
     a=hash12(vec2(id,83.))*TAU;
     radial=axis(a); tangent=vec2(-radial.y,radial.x);
     float k=a-birth;
     c.y=.14+.66*sq(sq(sin(k+1.4)))+.13*sin(7.*k)+.06*cos(13.*a-2.*birth);
     origin=radial*(1.73+.26*sin(3.*k+.8)+.11*sin(5.*a+birth)+.76*sq(c.y));
   }
   vec2 travel=tangent*(.42+.87*hash12(vec2(id,8.)))+radial*.46;
   vec3 center=vec3(origin.x,c.y+.10,origin.y)+vec3(travel.x,1.53-2.65*age,travel.y)*age;
   vec3 gap=center-ro;
   vec2 q=vec2(gap.x,dot(gap,up));
   if(dot(q,q)>.31 || dot(rd,gap)>depth+.1)continue;
   for(int j=0;j<17;j++){
     vec2 h=vec2(id,float(j)*3.45);
     vec2 offset=vec2(hash12(h+12.),hash12(h*1.72+vec2(9.,87.)))-.5;
     vec2 d=q+offset*(.115+.76*age);
     float sz=.0026+.021*sq(sq(hash12(h*2.1+vec2(25.,48.))))*(j==0?1.53:.73);
     vec2 vel=normalize(vec2(travel.x,1.53-5.3*age)+offset*.57+vec2(.0001));
     d-=vel*clamp(dot(vel,d),-sz*.25,sz*.25);
     float l=length(d);
     float alpha=(1.-smoothstep(sz-aa,sz+aa,l))*smoothstep(0.,.16,age)*(1.-smoothstep(.56,1.,age))*smoothstep(.15,.45,center.y);
     color=mix(color,vec3(.42,.81,.98)*(.06+.58*smoothstep(.2,1.,l/sz)+1.35*bell(length(d/sz+vec2(.25,.4))*3.)),alpha*min(1.,sz/aa)*smoothstep(0.,.19,depth-dot(rd,gap)+.075));
   }
 }
 return color;
}
vec3 sampleWater(vec2 shift){
 T=TAU*fract(uTime/LOOP_DUR);spin=-.64+.56*sin(T)+.18*cos(2.*T);
 light=normalize(uLightMode==2?vec3(.95,.17,.12):uLightMode==3?vec3(-.2,.38,-1.):vec3(.65,.83,-.38));
 float px=(uCamMode==1?2.45:6.69)/min(uResolution.y,uResolution.x*.82);
 vec2 uv=(gl_FragCoord.xy+shift-uResolution*.5)*px;
 vec3 rd=normalize(vec3(0.,-.155,-1.)),up=vec3(0.,-rd.z,rd.y);
 vec3 ro=vec3(uv.x,2.29,0.)+up*uv.y-rd*7.7;
 float floorT=-ro.y/rd.y;
 float t=0.,last=t,mist=0.;bool hit=false;
 for(int i=0;i<200;i++){
   vec3 p=ro+rd*t;
   if(t>min(floorT,11.2))break;
   float d=D(p);
   if(d<.0015){
     if(d<0.)for(int b=0;b<5;b++){float m=(last+t)*.5;if(D(ro+rd*m)<0.)t=m;else last=m;}
     hit=true;break;
   }
   last=t;
   t+=clamp(.39*d,.0005,.24);
   mist+=(t-last)*bell(6.*d)*smoothstep(.26,.87,p.y)*bell(max(0.,p.y-4.92)*5.);
 }
 vec3 col=vec3(.003,.006,.016)+vec3(.008,.033,.049)*bell(.49*uv.x)*bell(.52*uv.y);
 if(hit)col=shade(ro+rd*t,rd);
 col+=vec3(.002,.014,.021)*mist;
 col+=vec3(.009,.028,.042)*bell((uv.x-.55*uv.y-1.12)*.92)*bell((uv.y-1.6)*.56);
 col=spray(col,ro,rd,up,hit?t:15.,px*.79);
 col=pow(film(max(col,vec3(.002))),vec3(.4545));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 return col;
}
void main(){
 vec3 a=sampleWater(vec2(.23,-.22));
 vec3 b=sampleWater(vec2(-.23,.22));
 fragColor=vec4((a+b)*.5,1.);
}
