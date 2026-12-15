#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Sakura pink healing blossom | ink, nacre and pollen
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx_stylized-lib-07-sakura-pink-healing-blossom
// David Hoskins hash and Krzysztof Narkowicz filmic curve (THIRD_PARTY_NOTICES.md).
// Orthographic layered illustration. All dimensions in half-frame heights.
const float TAU=6.28318530718;
const vec3 rose=vec3(1.,.031,.166), pearl=vec3(1.65,1.12,.92), ink=vec3(.067,.004,.025);
float t,px,spread,glow;
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
vec2 dir(float a){return vec2(cos(a),sin(a));}
float sq(float a){return a*a;}
float sat(float x){return clamp(x,0.,1.);}
float fill(float d,float w){return 1.-smoothstep(-w,w,d);}
float hash21(vec2 p){
 vec3 q=fract(p.xyx*.1031); q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash21(i),hash21(i+vec2(1,0)),f.x),mix(hash21(i+vec2(0,1)),hash21(i+1.),f.x),f.y);
}
vec3 stage(vec2 p){
 vec2 g=p+vec2(0,.29);
 g.y/=.72;
 vec2 uv=turn(.29)*g*1.36+.48;
 float grain=noise2(uv*17.)*.55+noise2(uv*63.)*.3+noise2(uv*210.)*.15;
 vec2 e=.5-abs(fract(uv)-.5);
 float d=min(e.x,e.y)+.006*(grain-.5);
 float tile=.6+.4*hash21(floor(uv))+.45*(grain-.5);
 float edge=fill(d-.011,px*1.5);
 vec3 c=vec3(.017,.021,.048)*tile;
 c+=vec3(.012,.012,.024)*fill(abs(d-.016)-.002,px*1.6);
 c*=1.-.67*edge;
 c*=1.-.65*exp(-dot(g,g)*3.6);
 c+=vec3(.17,.018,.053)*exp(-sq((length(g)-.61)*2.6))*(1.-.8*edge)*tile*glow;
 return c*(1.-.31*sat(dot(p,p)*.5));
}
// Three long tapered brush strokes. Advance by one sector per cycle.
void currents(inout vec3 c,vec2 p){
 vec2 q=p/vec2(1.,.696);
 float r=length(q),a=atan(q.y,q.x+1.e-7);
 for(int i=0;i<3;i++){
  float u=mod(a-t/3.-float(i)*TAU/3.+1.6,TAU)/3.77;
  if(u>=1.)continue;
  float w=sin(u*TAU*.5);
  float radius=.32+.854*u+.074*sin(7.*u-.3)+.035*sin(10.*u-t);
  float y=r-radius;
  float twist=sin(9.*u-t+.4);
  float width=.079*w*(.7+.54*twist);
  float d=abs(y)-width;
  float h=y/max(width,.001);
  float light=.5+.5*cos(14.*u-2.*t);
  c+=rose*glow*.47*w*exp(-abs(y)*15.);
  vec3 silk=mix(rose*.66,vec3(1.45,.22,.42),smoothstep(-.88,-.67,h));
  silk=mix(silk,pearl,smoothstep(.02,.14,h+twist*.45));

  // Traveling specular brush marks stay filtered at narrow ends.
  float stroke=abs(y+width*(.54+.15*twist));
  silk*=.39+light;
  silk+=vec3(.9,.38,.18)*fill(stroke-.002,px);
  silk+=rose*.84*exp(-sq((h-.87)*4.));
  c=mix(c,silk,fill(d,px)*smoothstep(0.,.09,w));
  c+=pearl*fill(abs(d)-.0017,px)*w*(.38+light);
  float wisp=abs(y-(.115+.041*sin(u*12.+t))*w);
  c+=vec3(1.,.39,.33)*w*(fill(wisp-.002,px)+.22*exp(-65.*wisp));
  c+=rose*w*fill(abs(y+.124*w)-.002,px);
 }
}
// Projected petal with a split distal margin, curled shoulders and fluted lamina.
void petal(inout vec3 c,vec2 q,float angle,float size,float width,float seed,float tier,float aa){
 vec2 b=turn(-angle)*q/size;
 if(b.x<-.14||b.x>1.16||abs(b.y)>width+.21)return;
 float x=b.x;
 float y=(b.y+.052*sin(seed)*x*x)/width;
 float fold=y+.11*sin(seed+x*3.);
 float u=x+.157*exp(-abs(fold)*8.)*smoothstep(.62,.95,x)+.028*sin(y*8.+seed)*x+.007*cos(19.*y+seed)*x*x;
 float d=(length(vec2((u-.51)*2.,y/(.64+.52*x)))-1.)*.44;
 float fuzz=aa/size;
 if(d>.23)return;
 c*=1.-.56*exp(-max(d,0.)*21.);
 float vein=y/(.25+x)+.055*sin(5.*x+seed);
 float fan=cos(vein*10.+seed+1.6*x);
 float fiber=vein*3.4+.17*sin(vein*6.+x*3.+seed);
 float fine=abs(fract(fiber+.5)-.5);
 float branch=abs(fract(fiber+.5+max(x-.49,0.)*sign(y)*1.39)-.5);
 float ribs=fill(min(fine,branch)-.022,max(.018,3.*fuzz/(.4+x)));
 ribs*=smoothstep(.07,.34,x)*(1.-smoothstep(.69,.99,x));
 vec2 slope=vec2(.99*x-.39,1.45*y+.22*fan+.32*sin(seed));
 vec3 n=normalize(vec3(turn(angle)*(-slope),1.));
 vec3 l=normalize(uLightMode==2?vec3(1.,.2,.08):uLightMode==3?vec3(.05,1.,-.31):vec3(-.65,.72,.8));
 float nd=dot(n,l);
 float cel=.26+.33*smoothstep(.04,.1,nd)+.42*smoothstep(.58,.64,nd);
 float blush=sat(x*.99-.19*tier+.065*fan+.06*cos(seed));
 vec3 dye=mix(vec3(.39,.006,.061),vec3(1.14,.13,.31),smoothstep(.01,.56,blush));
 dye=mix(dye,pearl,smoothstep(.32,1.,blush));
 vec3 color=dye*(cel+.14*nd+.085*fan);
 color+=vec3(.22,.015,.062)*(1.-cel);
 color+=pearl*(.13+.6*smoothstep(.76,.96,x))*exp(-abs(d)*40.);
 color*=1.-.17*ribs;
 color+=vec3(.33,.125,.078)*smoothstep(.44,.83,x)*smoothstep(.65,.91,fan);
 color*=.66+.34*smoothstep(.27,.77,x);
 color+=rose*exp(-sq(vein*5.))*.18;
 if(uLightMode==3)color+=vec3(1.1,.26,.19)*smoothstep(.36,1.,x);
 float line=.006+min(.011,fuzz*.65);
 color=mix(ink,color,fill(d+line,fuzz));
 c=mix(c,color,fill(d,fuzz));
}
void bloom(inout vec3 c,vec2 p,float scale,float tilt,float spin,bool mainFlower){
 vec2 q=p/scale;q.y/=tilt;
 float r=length(q),aa=px/scale;
 c+=rose*glow*.22*exp(-2.*r*r);
 if(r>1.25)return;
 for(int k=0;k<3;k++){
  if(k>0&&!mainFlower)break;
  float tier=float(k);
  int count=mainFlower?(k==2?5:7):5;
  for(int j=0;j<7;j++){
   if(j>=count)break;
   float seed=float(j)*13.73+tier*32.;
   float a=spin+TAU*float(j)/float(count)+tier*.53+.042*sin(seed);
   float size=(1.-tier*(.293-.046*spread+.022*cos(t-.8*tier)))*(.97+.053*sin(seed*1.57)+.055*sin(t-tier*.89+seed*.12));
   vec2 b=q-vec2(0,.063*tier);
   petal(c,b,a,size,mainFlower?.465:.527,seed,tier,aa);
  }
 }
 q.y-=mainFlower?.136:0.;
 r=length(q);
 c=mix(c,vec3(.48,.017,.055),fill(r-.123,.046+aa));
 c+=vec3(.96,.24,.044)*glow*exp(-r*r*34.);
 if(r>.42)return;
 for(int j=0;j<23;j++){
  if(!mainFlower&&j>=7)break;
  float i=float(j);
  float bearing=i*2.4+spin;
  vec2 end=dir(bearing)*(.103+.148*fract(.707*i+.67))+vec2(0,.033);
  // Perpendicular deflection preserves the longitudinal parameter.
  vec2 side=normalize(vec2(-end.y,end.x));
  float f=sat(dot(q,end)/dot(end,end));
  float d=length(q-f*end-side*((.081*sin(i*7.1)+.024)*f*(1.-f)));
  c=mix(c,vec3(1.4,.48,.093),fill(d-.005,aa));
  vec2 local=turn(-bearing)* (q-end);
  local.x*=1.34;
  float tip=length(local);
  c=mix(c,vec3(.53,.12,.018),fill(tip-.024,aa));
  c=mix(c,vec3(1.92,.85,.12)+pearl*.49*fill(local.y,.007),fill(length(local-vec2(-.003,.003))-.018,aa));
 }
 c+=pearl*glow*(.64+.23*cos(t-2.4))*exp(-r*r*580.);
}
void main(){
 float frame=uCamMode==1?.428:1.;
 px=2.*frame/uResolution.y;
 vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
 t=TAU*fract(uTime/3.);
 spread=clamp(uOpen,0.,1.);
 glow=uLightMode==1?.08:1.;
 vec3 c=stage(p);
 p.y-=.038*sin(t);
 currents(c,p);
 float pulse=.5+.5*cos(t-2.4);
 bloom(c,p,.494+.085*pulse+.048*spread,.81,.2*sin(t),true);
 for(int j=0;j<6;j++){
  float i=float(j),alt=mod(i,2.);
  float a=i*TAU/6.+t/3.+.13;
  vec2 center=dir(a)*vec2(1.,.72)*(.86+.135*alt+.026*spread);
  center.y+=.042*sin(t+a*3.);
  bloom(c,p-center,.129+.038*alt,.72+.19*sin(a+t),a+.38*sin(t+3.*a),false);
 }
 for(int j=0;j<54;j++){
  float i=float(j);
  float group=floor(i/3.)+1.;
  float a=2.4*group+(mod(i,3.)*TAU+t)/3.;
  if(j<12)a=.48+1.0472*mod(group,2.)+.32*step(2.5,group)
             +(mod(i,3.)*TAU+t)/3.+.07*sin(t+group);
  float r=.77+.38*fract(group*.347)+.042*sin(t+group);
  if(j<12)r=.84+.253*step(2.5,group)+.038*sin(t+group);
  vec2 q=p-dir(a)*r*vec2(1.,.708);
  if(j<12){
    petal(c,q,a+1.57+sin(t+group)*.94,.076+.026*sin(group),.38,group,0.,px);
  }else{
    float star=.5+.5*cos(group*2.91+a+t);
    float sz=(j<21?.087:.018)*(.38+star);
    vec2 z=abs(q)*vec2(1.35,1.);
    float d=z.x+z.y+6.*z.x*z.y/sz-sz*.78;
    c+=vec3(1.9,1.26,.48)*(.1+.9*star)*(fill(d,px*2.)+.34*glow*exp(-dot(q,q)/(sz*sz*.41)));
  }
 }
 c=max(c,vec3(0));
 c=clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(pow(c,vec3(1./2.2)),1);
}
