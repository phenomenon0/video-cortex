#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-18-fern-crozier-unfurling
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES Filmic tone mapping curve adapted from Krzysztof Narkowicz (CC0/MIT).
// Botanical reference: Circinate vernation of Matteuccia struthiopteris / Dryopteris filix-mas fiddleheads.
precision highp float;
precision highp int;

uniform vec2  uResolution;
uniform float uTime;
uniform float uOpen;
uniform int   uLightMode;
uniform int   uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// -----------------------------------------------------------------------------
// Math, Hash & Procedural Noise (Hoskins Hash without Sine)
// -----------------------------------------------------------------------------

float sat(float x) {
    return clamp(x, 0.0, 1.0);
}

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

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
float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
// Orthographic botanical portrait. All distances measured on the growing rachis.
float px,R,S,phase,g;
vec2 C,J;
vec3 L;
const float b=.156, k=.154135, start=-.15475;
float sq(float a){return a*a;}
float cover(float d){return 1.-smoothstep(-px*.65,px*.65,d);}
vec2 perp(vec2 t){return vec2(t.y,-t.x);}
vec2 spine(float s,out vec2 t){
 if(s<0.){
    t=normalize(vec2(.64*min(0.,s+J.y),1));
    return J+vec2(.32*sq(min(0.,s+J.y)),s);
 }
 float r=R-k*s,a=start-log(r/R)/b;
 t=vec2(sin(a-start),cos(a-start));
 return C+r*vec2(-cos(a),sin(a));
}
// Defocused fronds further down the bank
float bank(vec2 q,float blur){
 float x=q.x;
 float y=q.y+.29*x*x;
 float tip=1.-smoothstep(.17,.66,x);
 float axis=abs(y)-.007*tip;
 float f=fract(x*8.-abs(y)*3.1+clamp(y*15.,-1.,1.)*.18)-.5;
 float leaflet=max(abs(f)*.125-.032*tip,abs(y)-.32*tip*(1.-.56*abs(f)));
 return (1.-smoothstep(.42,.66,x))*(1.-smoothstep(-blur,blur,min(axis,leaflet)));
}
vec3 woods(vec2 p){
 float n=noise2(p*4.+3.)+.5*noise2(p*10.)+.21*noise2(p*19.);
 float sun=exp(-3.4*dot(p-vec2(.51,.5),p-vec2(.51,.5)));
 vec3 c=mix(vec3(.003,.009,.011),vec3(.02,.075,.056),sq(n*.75));
 c+=vec3(.14,.108,.039)*sun*sq(n);
 for(int i=0;i<3;i++){
   vec2 q=p*(4.+float(i)*3.)+float(i)*7.1;
   vec2 h=hash22(floor(q));
   float d=length(fract(q)-.28-.44*h);
   c+=vec3(.65,.83,.46)*(.09+sun)*pow(h.y,5.)*(1.-smoothstep(.08,.28,d))*(.2+.8*sun);
 }
 float a=bank(rot2(.83)*(p-vec2(-.615,-.09)),.046);
 float bkg=bank(rot2(-.88)*(p-vec2(.69,-.14)),.033);
 c=mix(c,vec3(.006,.026,.018)*(.32+n),a*.62);
 c=mix(c,vec3(.027,.081,.019)*(.26+n),bkg*.52);
 return c;
}
vec3 tissue(vec3 a,vec3 N,float thin,float ao){
 float diff=max(0.,dot(N,L));
 float rim=pow(1.-sat(N.z),3.);
 float sp=pow(sat(dot(N,normalize(L+vec3(0,0,1)))),42.);
 vec3 lit=a*(vec3(.11,.21,.23)+vec3(1.3,1.05,.64)*diff);
 lit+=vec3(1,.92,.58)*(.12*sp+.08*rim);
 lit+=a*vec3(1.8,1.32,.22)*thin*(.14+max(-L.z,0.)+.38*rim);
 return lit*ao;
}
void stem(inout vec3 col,vec2 p){
 vec2 rel=p-C;
 float phi=mod(atan(rel.y,-rel.x+1e-8)-start,TAU);
 float s=min(p.y-J.y,0.);
 vec2 t;
 for(int i=0;i<3;i++){vec2 foot=spine(s,t);s=min(0.,s+dot(p-foot,t)*t.y);}
 float best=length(p-spine(s,t));
 for(int i=0;i<3;i++){
   float a=phi+float(i)*TAU;
   float x=min(S,R*(1.-exp(-b*a))/k);
   if(i==0 && phi>5.95){
     float trial=clamp(p.y-J.y,0.,.08);
     for(int j=0;j<3;j++){
       vec2 foot=spine(trial,t);
       trial=clamp(trial+dot(p-foot,t),0.,.08);
     }
     float gap=length(p-spine(trial,t));
     if(gap<best){best=gap;s=trial;}
   }
   vec2 z=spine(x,t);
   for(int j=0;j<3;j++){
     z=spine(x,t);
     float corr=1.-dot(p-z,perp(t))*.988/(R-k*x);
     x=clamp(x+dot(p-z,t)/max(.45,corr),0.,S);
   }
   float d=length(p-spine(x,t));
   if(d<best){best=d;s=x;}
 }
 vec2 m=spine(s,t);vec2 n=perp(t);
 float w=.012+.086*(.039+k*(S-s));
 float v=dot(p-m,n)/w;
 float u=s-S;
 float fibers=noise2(vec2(v*31.,u*21.))*.6+noise2(vec2(v*84.,u*67.))*.4;
 float edge=best-w*(.969+.062*fibers);
 if(edge>.054)return;
 float h=clamp(v+.093*(fibers-.5)+.13*sin(8.*v),-1.,1.);
 vec3 N=vec3(n*h,sqrt(max(0.,1.-h*h)));
 vec3 a=mix(vec3(.045,.139,.016),vec3(.31,.52,.051),smoothstep(-2.,0.,u));
 a*=.58+.74*fibers;
 a*=1.-.44*exp(-sq((v-.49)*10.));
 vec3 lit=tissue(a,N,.19,.5+.5*smoothstep(.0,.18,length(rel)));
 col=mix(col,lit,cover(edge));
 if(u>-.004)return;
 // Torn ochre scales, widest at insertion and curling away from the stipe
 for(int i=-2;i<=1;i++)for(int j=0;j<5;j++){
   vec2 id=vec2(floor(u*31.)+float(i),j);
   vec2 H=hash22(id),B=hash22(id+17.);
   float base=-1.+.4*(float(j)+H.x);
   float y=(u*31.-id.x-H.y)/mix(.41,2.1,B.x);
   if(y<0.||y>1.)continue;
   float x=(v-base-y*(.56*base+.63*(B.y-.5))+.049*sin(y*7.+id.x));
   float size=(.026+.104*B.y)*pow(1.-y,.74);
   float dist=(abs(x)-size)*w;
   float strand=noise2(vec2(x*75.,y*6.+id.x));
   float m=cover(dist+.001*(strand-.5))*smoothstep(.03,.16,y)*smoothstep(.11,.95,-u);
   vec3 chaff=mix(vec3(.072,.022,.007),vec3(.73,.31,.077),sat(.69*y+.47*strand+.16*x/max(size,.001)));
   col*=1.-.39*exp(-abs(dist)*410.)*smoothstep(.14,.8,-u)*(1.-y)*smoothstep(0.,.15,y);
   col=mix(col,chaff*(.37+sat(dot(N,L))+.32*y),m*.87);
 }
 // translucent hairs emerging from the outer cuticle
 for(int j=-9;j<=1;j++){
   float id=floor(u*362.)+float(j);
   vec2 h2=hash22(vec2(id,5.));
   float y=(u*362.-id-h2.x)*.002762;
   float x=-v*w-w*.94;
   float l=.003+.018*sq(h2.y);
   float d=abs(y-(.18+h2.x*.52)*x-.13*x*sin(x*210.+id));
   float f=cover(d-.00025)*smoothstep(-.004,.003,x)*(1.-smoothstep(.55,1.,x/l));
   col=mix(col,vec3(1,.71,.25),f*(.25+.53*h2.y)*smoothstep(.004,.03,-u));
 }
}
void blade(inout vec3 col,vec2 p,float id,float side){
 vec2 rnd=hash22(vec2(id,side));
 float rem=.019*id+.00155*id*id+.012*side+.007*rnd.x;
 float s=S-rem;
 vec2 T;
 vec2 o=spine(s,T);vec2 N=perp(T);
 float sc=.012+.086*(.039+k*rem);
 float open=smoothstep(-.11,.37,-s);
 float len=sc*(1.94+.72*rnd.y)+open*(.23+.124*rnd.x);
 vec2 q=p-o;
 if(length(q)>len*1.24)return;
 float ang=mix(side>0.?.52+.36*rnd.x:1.72+.24*rnd.x,.29+.29*rnd.y,sqrt(open));
 vec2 D=normalize(N*side*cos(ang)+T*sin(ang));
 vec2 V=perp(D)*(-side);
 float x=dot(q,D),u=sat(x/len);
 float arch=mix(side>0.?.72:-1.25,.16+.42*rnd.x,open);
 float y=dot(q,V)-arch*len*u*(1.-u);
 float width=mix(sc*.62,.036+.011*rnd.y,open);
 float shape=pow(max(.00001,sin(PI*pow(u,.78))),.61);
 float z=y/width;
 float row=u*(3.+8.*smoothstep(12.,29.,id)+rnd.x*2.)-.61*abs(z)+.115*sign(z)+rnd.x;
 row+=.15*noise2(vec2(row*1.24,id+z));
 float cut=noise2(vec2(row*3.4,z*12.));
 float cell=fract(row)-.5;
 float lobe=sqrt(max(0.,1.-4.*cell*cell));
 float margin=width*shape*mix(1.,.08+.96*lobe,.125+.82*open);
 margin*=.77+.27*noise2(vec2(row,id+z))+.11*cut;
 margin*=smoothstep(.012,.16,u);
 float d=max(abs(y)-margin,max(-x,x-len));
 d=min(d,length(vec2(x-clamp(x,0.,len),y))-.003*(1.-u));
 if(d>.023)return;
 col*=1.-.48*exp(-max(d,0.)*200.)*exp(-sq(length(q)/(sc*1.49)));
 float rib=cover(abs(y)-mix(.0026,.00038,u));
 float vein=exp(-sq(13.*cell))+.57*exp(-sq(7.*(fract(abs(z)*6.-abs(cell)*1.5)-.5)));
 float grain=noise2(vec2(row*7.,z*9.));
 vec3 a=mix(vec3(.22,.43,.032),vec3(.019,.17,.035),open);
 a*=.4+.48*grain+.31*vein+.23*z+.11*cut;
 a=mix(a,vec3(.54,.73,.12),.44*rib+.23*exp(-abs(d)*620.));
 vec3 normal=normalize(vec3(V*(z+.27*sign(z))+D*((.19+.32*open)*sin(TAU*cell)-arch*(1.-2.*u)*z+.29*sin(u*9.)+.51*(grain-.5)),.67));
 vec3 lit=tissue(a,normal,.5+.34*abs(z),(.21+.79*smoothstep(.0,.64,u))*(.81+.34*rnd.x));
 col=mix(col,lit,1.-smoothstep(-px*1.05,px*1.05,d));
}
void main(){
 phase=TAU*fract(uTime/3.);
 g=.5-.5*cos(phase);
 g=mix(.73*g,.73+.27*g,sat(uOpen));
 R=.305-.051*g; S=(R-.039-.009*g)/k;
 J=vec2(-.163,.008+.06*g/k);
 C=J-R*vec2(-cos(start),sin(start));
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 float span=uCamMode==1?.46:1.08;
 px=span/uResolution.y;
 vec2 p=uv*span+(uCamMode==1?C:vec2(0,.265*g));
 L=normalize(uLightMode==3?vec3(.34,.44,-1):uLightMode==2?vec3(-1,.08,.12):vec3(.61,.82,.32));
 vec3 col=woods(uv*span+vec2(.0,.035*g));
 for(int i=33;i>=1;i--)blade(col,p,float(i),1.);
 stem(col,p);
 for(int i=33;i>=1;i--)blade(col,p,float(i),-1.);
 col=pow(acesToneMap(col),vec3(.454545));
 if(uLightMode==1)col=vec3(dot(col,vec3(.299,.587,.114)));
 fragColor=vec4(col,1);
}
