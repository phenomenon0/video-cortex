#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;

float sq(float x){return x*x;}
float hash(vec2 p){
 uvec2 q=uvec2(ivec2(p));
 uint h=q.x*1597334677u+q.y*3812015801u;
 h=(h^(h>>16))*2246822519u;
 return float(h^(h>>13))*2.3283064e-10;
}
float n(vec2 p){
 vec2 i=floor(p),f=p-i; f=f*f*(3.-2.*f);
 uvec2 q=uvec2(ivec2(i));
 uvec4 h=q.x*1597334677u+q.y*3812015801u+uvec4(0u,1597334677u,3812015801u,1114383182u);
 h=(h^(h>>16))*2246822519u;
 vec4 v=vec4(h^(h>>13))*2.3283064e-10;
 vec2 row=mix(v.xz,v.yw,f.x);
 return mix(row.x,row.y,f.y)-.5;
}
float spread;
float pad(vec2 p,vec2 c,vec2 r,float slope){
 p-=c;
 p.x-=slope*p.y;
 vec2 v=r*r+spread;
 float d=dot(p,p/v);
 return exp2(-1.03*d*(.31+.69*d))*r.x*r.y*inversesqrt(v.x*v.y);
}
float ridge,detail,limit;
float finger(vec2 p,vec2 a,vec2 b,float w,float strength){
 vec2 axis=normalize(b-a);
 vec2 q=(p-a)*mat2(axis.yx*vec2(1,-1),axis);
 float l=length(b-a);
 if(abs(q.x)>w*1.95+limit || q.y< -19.-limit || q.y>l+24.+limit)return 0.;
 bool thumb=w>9.;
 vec2 tip=q-vec2(0,l);

 float bend=.08*q.x+.018*q.x*q.x;
 float line=abs(q.y-l*.788+bend);
 if(!thumb)line=min(line,abs(q.y-l*.39-bend));
 float joint=1.-detail*.65*exp2(-sq(line*1.12));
 // Two offset ridge foci produce ovals with a recurving lower arch.
 vec2 f=tip+vec2(.92*sin(a.x),1.6);
 f.x+=.014*f.y*f.y*sin(a.y+1.);
 f.y*=.86-.16*smoothstep(0.,6.,-f.y);
 float whorl=length(f-vec2(.3,1.7))+length(f+vec2(.3,1.7));
 ridge+=sin(whorl*(5.37+.23*cos(a.x)))*exp2(-dot(tip,tip)*.008);
 float body=thumb ? .72*pad(q,vec2(.7,l*.51),vec2(w*.86,14.),-.04)
 : .77*pad(q,vec2(.5,l*.596),vec2(w*.91,l*.203),-.06)
 +.78*pad(q,vec2(0,l*.18),vec2(w*1.02,l*.234),.02);
 return strength*joint*(pad(q,vec2(0,l),vec2(w*.95,w*1.6),.04)+body);
}
float contact(vec2 p,float age){
 ridge=0.;
 float h=finger(p,vec2(-31,-9),vec2(-54,38),6.3,.95)
 +finger(p,vec2(-12,0),vec2(-25,65),7.6,1.1)
 +finger(p,vec2(7,4),vec2(6,78),8.1,1.17)
 +finger(p,vec2(26,1),vec2(40,67),7.8,1.08)
 +finger(p,vec2(41,-57),vec2(79,-22),9.4,1.04);
 if(p.y>12.+limit || abs(p.x)>53.+limit)return h;
 float m=pad(p,vec2(-25,-49),vec2(15,34),-.19)*.89
 +pad(p,vec2(-11,-74),vec2(15,12),-.5)*.64
 +pad(p,vec2(20,-62),vec2(21,32),.36)*1.05
 +pad(p,vec2(30,-38),vec2(14,18),.24)*.41
 +pad(p,vec2(-4,-19),vec2(37,13),.25)*.36
 +pad(p,vec2(-6,-36),vec2(27,24),-.15)*.32;
 m+=.58*pad(p,vec2(-28,-23),vec2(10,11),-.15)
 +.6*pad(p,vec2(-11,-14),vec2(10,10),-.05)
 +.68*pad(p,vec2(7,-12),vec2(11,11),.08)
 +.72*pad(p,vec2(25,-13),vec2(11,13),.14);
 float x=p.x,y=p.y;
 float life=x-1.-.011*sq(y+71.);
 float heart=y+24.+.12*x+.006*sq(x+12.);
 float head=y+34.-.37*x+.002*sq(x);
 float creases=.48*exp2(-sq(life*.85)-sq((y+49.)*.043))
              +.55*exp2(-sq(heart*1.23)-sq((x+19.)*.049))
              +.51*exp2(-sq(head*1.16)-sq((x-3.)*.037));
 m*=1.-creases*detail;
 ridge+=.42*sin(9.6*length(vec2(x+51.,y*.68+38.)))*min(m,1.);
 return h+m;
}
vec3 aces(vec3 v){return clamp(v*(2.51*v+.03)/(v*(2.43*v+.59)+.14),0.,1.);}
// Capillary beads on the cold plate
vec2 dew(vec2 p,float scale,float density){
 vec2 cell=floor(p/scale);
 float r=hash(cell);
 if(r>density)return vec2(0);
 vec2 pos=fract(p/scale)-.5;
 pos-=(vec2(hash(cell+73.),hash(cell+11.))-.5)*.54;
 float radius=.036+.161*sq(r/density);
 vec2 v=pos/radius;
 float d=length(v);
 float aa=min(.62,211./(uResolution.y*scale*radius)*(uCamMode==1?.4:1.));
 float inside=1.-smoothstep(1.-aa,1.+aa,d);
 float glint=exp2(-dot(v+vec2(.48,-.43),v+vec2(.48,-.43))*25.);
 float focus=exp2(-sq((d-.76)*6.))*max(0.,dot(v,vec2(.75,-.7)));
 return vec2(.81*inside,glint+focus*.46);
}
void main(){
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec2 p=uv*211./(1.-uv.y*.19);
 p.y*=1.14;
 if(uCamMode==1)p=p*.4+vec2(-21,59);
 vec2 q=mat2(.965,-.262,.262,.965)*p+vec2(8,-9);
 float time=3.*fract(uTime/3.);
 // Alternate view holds the contact pattern at peak pressure.
 float hold=step(.5,uOpen);
 float age=max(time-.96+.0012*clamp(-q.y,-90.,90.),0.);
 float pulse=smoothstep(.20,.93,time+.002*clamp(q.y,-90.,90.))*exp2(-age*1.29)*(1.-smoothstep(2.52,3.,time));
 pulse=mix(pulse,.86,hold);
 age*=1.-hold;
 spread=1.+51.*age*(.38+age);
 limit=2.1*sqrt(spread);
 detail=exp2(-age*3.2);
 float grain=hash(floor(p*5.))-.5;
 float cloud=n(p*.034)+.53*n(p*.086)+.28*n(p*.24)+.16*n(p*.7);
 float h=0.;
 if(pulse>.0001 && abs(q.y)<106.+limit && q.x> -72.-limit && q.x<98.+limit){
  vec2 warp=vec2(n(q*.14),n(q*.21+37.))*1.38+vec2(n(q*.53),n(q*.48+4.))*.65;
  h=contact(q+warp,age);
  h*=pulse*(1.+(.18*cloud+.16*grain+.235*ridge*smoothstep(380.,830.,uResolution.y*(uCamMode==1?2.5:1.))+.15*n(q*1.53))*exp2(-age*2.));
 }
 vec2 b=vec2(p.x,p.y-.16*p.x);
 float brush=n(b*vec2(.041,3.8))+.46*n(b*vec2(.23,2.4));
 float key=exp2(-sq((p.x+.57*p.y+96.)/36.));
 if(uLightMode==2)key=1.7*exp2(-sq((p.x-.32*p.y-50.)/17.));
 if(uLightMode==3)key=2.*smoothstep(-40.,124.,p.y);
 float metal=(.065+.31*key)*exp2(1.04*cloud+.53*brush+.34*grain-2.8*dot(uv,uv));
 vec3 col=vec3(.3,.69,.92)*metal;
 vec2 water=dew(p,8.6,.18+.085*cloud)+dew(p+13.,3.1,.32+.16*cloud);
 water*=1.-smoothstep(.02,.29,h);
 col+=vec3(.042,.058,.069)*exp2(-sq((p.x+.57*p.y+113.)/10.)-sq((p.y-14.)/63.));
 col=col*(1.-min(.9,water.x))+water.y*vec3(.38,.65,.81)*(.52+key*2.);
 vec3 heat=vec3(1.82,.072,.005)*h*h+vec3(.36,.027,.14)*h+vec3(.32,.49,.055)*h*h*h*h;
 col=col*(1.-.8*smoothstep(.02,.66,h))+heat;
 if(uLightMode==1)col=vec3(metal*.61+water.y*.23+.37*h);
 fragColor=vec4(sqrt(aces(col)),1);
}
