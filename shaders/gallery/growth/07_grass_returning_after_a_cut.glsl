#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float tau=6.2831853;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
vec4 seed(float k){
 uint a=uint(int(k))*747796405u+2891336453u;
 a=((a>>((a>>28u)+4u))^a)*277803737u;
 a=(a>>22u)^a;
 return vec4(uvec4(a,a*1274126177u,a*2246822519u,a*3266489917u)>>8u)*(1./16777216.);
}
vec3 film(vec3 x){return (x*(2.51*x+.03))/(x*(2.43*x+.59)+.14);}
void main(){
 float zoom=uCamMode==1?2.5:1.;
 vec2 p=(gl_FragCoord.xy-.5*uResolution.xy)/(uResolution.y*zoom)+vec2(zoom>1.?.195:0.,zoom>1.?.373:.5);
 float px=1./(zoom*uResolution.y);
 float t=fract(uTime/3.),w=t*tau;
 bool graze=uLightMode==2,back=uLightMode==3;
 vec2 sun=vec2(back?-.1:graze?.76:-.45,.94);
 float d=length(p-sun);
 float glow=exp(-3.6*d);
 vec3 warm=graze?vec3(1.,.43,.12):vec3(1.,.72,.29);
 vec3 bg=vec3(.009,.041,.048)*(.6+p.y)+warm*(.003+glow*glow*1.6);
 for(int i=0;i<36;i++){
  vec4 a=seed(float(i)+1200.);
  vec2 q=p-(a.xy*vec2(1.55,.69)+vec2(-.78,.41));
  float r=.012+.084*a.z;
  if(dot(q,q)>1.42*r*r)continue;
  bg+=warm*(.016+glow*.34)*a.w*(1.-smoothstep(r*.5,r*1.19,length(q)));
 }
 vec3 col=vec3(0.);
 float tr=1.;
 for(int i=0;i<19;i++){
  float z=float(i);
  vec4 layer=seed(990.+z);
  float foot=-.24+.023*z+.064*(layer.z-.5);
  float y=p.y-foot;
  float blur=px*.78+min(.020,.00038*sq(z-6.));
  if(y< -blur||y>.91+blur)continue;
  float wind=.062*sin(w+z*.39-p.x*3.)+.023*sin(2.*w+p.x*6.+z);
  float shift=y*((layer.y-.5)*.45+y*((layer.x-.5)*.76+wind));
  float spacing=.043;
  float cell=floor((p.x-shift)/spacing-layer.w);
  // Remaining bend is bounded by .024. The two adjacent cells
  // cover the widest projected ribbon plus the lens footprint.
  float flex=y*y/(1.+3.15*y*y);
  blur=min(blur,.032-.099*flex);
  for(int j=-1;j<=1;j++){
   float id=cell+float(j);
   vec4 a=seed(id+z*143.+250.);
   float x=(id+.5+layer.w+(a.x-.5)*.81)*spacing;
   if(abs(p.x-x-shift)>.014+blur+.099*flex)continue;
   float age=fract(t-.177-.268*x-.055*(layer.x-.5)-.046*(a.z-.5));
   float grown=smoothstep(.006,.355+.40*a.y,age)*(1.-smoothstep(.977,1.,age));
   grown=mix(grown,1.,uOpen);
   float height=mix(.244+.085*a.z,.59+.30*a.w,grown);
   if(y>height+blur+.012)continue;
   float bend=(a.y-.5)*.154+.022*sin(6.*y+a.x*14.);
   float dx=p.x-x-shift-bend*flex;
   float h=sat(y/height);
   float twist=5.*a.w+(a.z-.5)*6.*h;
   float face=sin(twist);
   float radius=(.006+.008*a.z)*(.32+.68*abs(face))*(1.-.34*h-.65*grown*h*h*h);
   float dew=0.;
   if(a.w>.84 && a.z>.32 && i>=4 && i<=8)
    dew=(.003+.006*a.x)*(1.-smoothstep(.16,.61,grown));
   if(abs(dx)>max(radius,dew)+blur)continue;
   if(dew>.0002 && y>height-.010-blur){
    vec2 q=vec2(dx,y-height+.0016-dew*.23)/dew;
    q.y*=1.1;
    float l=length(q);
    float coverage=(1.-smoothstep(1.-blur/dew,1.+blur/dew,l))*min(1.,dew/blur);
    vec2 light=normalize(sun-vec2(x,foot+height));
    float sparkle=exp(-45.*dot(q-light*.54,q-light*.54));
    float caustic=exp(-10.*dot(q+light*.63,q+light*.63));
    vec3 drop=vec3(.014,.047,.034)+warm*(.19*sq(min(l,1.))+caustic*1.14)+vec3(5.)*sparkle*min(1.,dew/blur);
    col+=tr*coverage*drop;
    tr*=1.-coverage;
   }
   float u=dx/max(.0002,radius);
   float tip=height-y+dx*(a.x-.5)*1.23-.002*abs(sin(u*6.+a.y*42.));
   float alpha=(1.-smoothstep(radius-blur,radius+blur,abs(dx)))*min(1.,radius/blur)*smoothstep(-blur,blur,tip)*smoothstep(-blur,blur,y);
   float side=clamp(u,-1.,1.);
   float rib=exp(-abs(side)*16.);
   float edge=smoothstep(.69,1.,abs(side));
   // Long vascular bundles and interrupted wax striations
   float lane=side+.011*sin(27.*y+5.*a.w);
   float fibre=sin(19.*lane+4.*a.z)+.68*sin(42.*lane+a.x*13.);
   float wax=sin(81.*lane+sin(45.*y+3.*side)+a.w*57.);
   fibre+=.48*wax*sat(radius/(blur*17.));
   float detail=sat(radius/(blur*5.));
   float fold=.68+.24*face*(2.*smoothstep(-.134,.134,side)-1.)+detail*(.27*rib+.098*fibre);
   float beam=exp(-2.1*abs(x-sun.x));
   float lit=(.27+beam*1.95)*(.28+.72*a.x)*sq(h)*(.56+.44*face);
   vec3 leaf=mix(vec3(.016,.24,.106),vec3(.53,.67,.037),a.y*a.y);
   vec3 c=vec3(.004,.013,.012)+leaf*(.08+.24*h)*vec3(.42,.82,1.)*fold;
   c+=leaf*warm*lit*fold*(back?2.2:1.1);
   c+=warm*lit*(edge*.38*detail+.52*exp(-abs(tip)*350.)*(1.-grown));
   float split=abs(side+.38-.71*a.w);
   float fray=(1.-grown)*exp(-abs(tip)*114.);
   c+=warm*(.035+lit)*fray*(.34+.66*exp(-split*22.));
   c+=vec3(.54,.78,.84)*detail*sq(h)*(.075+.025*fibre)*exp(-48.*sq(face+.25*side-.87));
   float shade=smoothstep(-.035,.035,y-.31+.08*sin(x*19.+z)+.06*sin(x*31.+z*8.));
   c*=.54+.46*shade;
   c*=.25+.75*smoothstep(.0,.44,y);
   c=mix(c,bg,sat((z-8.)*.048));
   col+=tr*alpha*c;
   tr*=1.-alpha;
  }
  if(tr<.012)break;
 }
 col+=tr*bg+glow*.014*warm+vec3(.002,.004,.005);
 col=sqrt(film(col))*(1.-.24*dot(p-vec2(0.,.53),p-vec2(0.,.53)));
 col+=(seed(gl_FragCoord.x+gl_FragCoord.y*4096.).x-.5)*.012;
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}
