#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float T=6.283185307;
float px,phase;
vec3 sun,sky;
float sat(float a){return clamp(a,0.,1.);}
float sq(float a){return a*a;}
float hash(vec2 p){
 vec3 h=fract(p.xyx*vec3(.1031,.1030,.0973));
 h+=dot(h,h.yzx+33.33);return fract((h.x+h.y)*h.z);
}
float n(vec2 p){
 vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fb(vec2 p){
 mat2 m=mat2(1.65,1.23,-1.23,1.65);
 float f=.5*n(p);p=m*p;f+=.26*n(p);p=m*p;f+=.14*n(p);p=m*p;return f+.1*n(p);
}
float edge(float d){return 1.-smoothstep(-px*.6,px*.6,d);}
float bank(vec2 p){return abs(p.x+.31*p.y+1.25*sin(.66*p.y)+.4)-3.3-.7*cos(p.y*1.4)+2.7*(fb(p*1.3)-.5);}
vec3 land(vec2 p,float d,float grain){
 float rough=fb(p*3.),m=fb(p*.54+rough*.41);
 float h=rough+.08*n(p*38.);
 vec3 c=mix(vec3(.074,.061,.05),vec3(.36,.21,.073),smoothstep(.3,.74,m));
 c=mix(c,vec3(.77,.86,.92),smoothstep(.48,.66,.94*m+.19*rough+.025*grain-.19*exp(-max(d,0.))));
 c*=mix(.23,1.,smoothstep(-.15,1.,d));
 c*=sky*.49+sun*max(0.,(h-fb(p*3.+vec2(-.19,.26)))*2.1);
 // angular cobbles protrude through the snow line
 vec2 g=mat2(1.21,.67,-.67,1.21)*p+rough*.56;
 vec2 v=fract(g)-.5;
 float seed=hash(floor(g));
 v+=.12*vec2(seed-.5,hash(floor(g)+5.)-.5);
 float r=.024+.32*seed*seed*seed;
 float fac=max(length(v*vec2(.94,1.24)),abs(v.x+.61*v.y))/r+.64*(rough-.5);
 c*=1.-.68*(1.-smoothstep(.65,1.42,length((v-vec2(.055,-.08))*vec2(1.,1.17))/r));
 float lit=sat(.19+dot(v,vec2(-.78,1.2))/r+1.34*(h-.51));
 vec3 rock=(.033+.23*lit*lit)*(sky+sun*lit);
 c=mix(c,rock,1.-smoothstep(.86,1.07,fac));
 return c*(.87+.22*grain);
}
vec3 river(vec2 p,float d){
 vec2 a=vec2(cos(T*phase),sin(T*phase));
 float swell=fb(p*vec2(1.6,3.1)+.32*a);
 float w=fb(p*vec2(4.,17.)+swell*4.-a*.78);
 float glint=exp(-.095*sq(p.x+3.5+.46*p.y));
 vec3 c=mix(vec3(.014,.048,.059),vec3(.1,.29,.29),sat(1.6*swell-.41));
 c*=sky*(.5+w);
 c+=sun*(.07+glint)*(.22*smoothstep(.37,.65,w)+2.4*smoothstep(.65,.84,w));
 c+=vec3(.33,.43,.44)*smoothstep(-.55,.0,d)*smoothstep(.45,.7,w);
 return c;
}
float rod(vec2 p,vec2 a,vec2 b,float r,float s){
 vec2 v=b-a;float t=sat(dot(p-a,v)/max(dot(v,v),.00001));
 return length(p-a-v*t)-mix(r,s,t);
}
vec2 proj(vec2 v,float h){return vec2(v.x,.64*v.y+.77*h);}
// Ellipse distance with a projected normal. Blend across muscle groups.
vec3 mass(vec2 p,vec2 center,vec2 axis,vec2 radii){
 vec2 a=normalize(axis),b=vec2(-a.y,a.x);
 vec2 v=p-center;
 vec2 u=vec2(dot(v,a),dot(v,b))/radii;
 vec2 g=u/radii;
 return vec3((length(u)-1.)*min(radii.x,radii.y),(a*g.x+b*g.y)*inversesqrt(.0001+dot(g,g)));
}
vec3 joinMuscle(vec3 a,vec3 b,float k){
 float w=sat(.5+.5*(b.x-a.x)/k);
 return mix(b,a,w)-vec3(k*w*(1.-w),0,0);
}
vec3 deer(vec3 c,vec2 p,vec2 f,float id,float wet,float scale,float age){
 vec2 side=vec2(-f.y,f.x),axis=proj(f,0.);
 float mature=smoothstep(.14,.39,age),bull=smoothstep(.68,.91,age);
 float tempo=5.+floor(2.99*fract(17.6*id));
 float cycle=phase*tempo+id*8.61;
 float t=cycle*T;
 float load=cos(2.*t-2.43);
 float z=.96-.045*load-.19*wet;
 float attitude=.09+.84*fract(13.7*id)+.15*sin(T*phase+id*31.);
 vec2 rump=proj(-.46*f,z+.046+.031*sin(t));
 vec2 chest=proj(.39*f,z+.059-.039*sin(t));
 vec2 spine=chest-rump;
 vec2 look=normalize(f+side*(.24*sin(T*phase+id*51.)+.13*cos(2.*T*phase+id)));
 vec2 head=chest+proj(look*(.55-.23*attitude),.25+.39*attitude+.043*sin(t-.45)+.083*wet);
 vec2 muzzle=proj(look*(.255+.066*mature+.042*sin(43.*id)),-.146-.12*attitude+.053*cos(t));
 vec3 ink=vec3(.009,.007,.006),ivory=vec3(.54,.43,.31);
 float fleck=n((p-rump)*vec2(45.,122.)+id*35.);
 float hair=n(vec2(p.x*32.+p.y*18.,p.y*74.-p.x*24.)+21.*id);
 float fibre=.61*fleck+.39*hair;
 vec3 coat=mix(vec3(.046,.024,.015),vec3(.30,.206,.134),fract(4.94*id))*(.54+.91*fibre);
 vec3 legColor=coat*.32+ink;
 // Diagonal trot. Contact displacement follows the ground speed.
 for(int i=0;i<2;i++){
  float k=i==0?1.:-1.;
  float legs=4.,sock=4.,hooves=4.,impact=0.;
  if(p.y<1.26&&abs(p.x)<1.19){
   for(int j=0;j<2;j++){
    float l=j==0?1.:-1.;
    float a=fract(cycle+.5*float(i+j)+.052*l+.019*k);
    float stance=.453+.032*wet;
    float swing=sat((a-stance)/(1.-stance)),lift=4.*swing*(1.-swing);
    float travel=10.08/(scale*tempo*max(f.x,.79));
    float stride=travel*(.5*stance-a+swing*swing*(3.-2.*swing));
    vec2 base=side*k*.143+l*.465*f;
    vec2 plant=proj(base+f*stride,0.);
    vec2 foot=plant+vec2(0.,.77*((.156+.142*wet)*lift-.138*wet));
    vec2 anchor=(j==0?chest:rump)+proj(side*k*.122,-.037);
    vec2 elbow=proj(base+f*(.19*stride-.087*l+.12*lift),z-.305+.066*lift);
    vec2 wrist=proj(base+f*(.56*stride+.034*l+.137*l*lift-.064),z*.43+.13*lift-.091*wet);
    vec2 fetlock=foot+proj(f*(-.05+.044*lift),.115-.029*max(load,0.));
    legs=min(legs,rod(p,anchor,elbow,j==0?.102:.139,.062));
    legs=min(legs,rod(p,elbow,wrist,.062,.032));
    legs=min(legs,rod(p,wrist,fetlock,.033,.021));
    sock=min(sock,rod(p,fetlock,foot,.033,.032));
    hooves=min(hooves,rod(p,foot,foot+proj(f*.088,-.028-.04*lift),.047,.029));
    if(p.y<.92){
     vec2 g=p-plant;
     vec2 legShade=plant+vec2(.18,-.168);
     float shadow=rod(p,plant,legShade,.046,.089);
     c*=1.-.81*(1.-wet)*(1.-.68*lift)*(1.-smoothstep(-.021,.093+.072*lift,shadow));
     if(wet>.0){
      // Follow each strike from contact through the collapsing spray crown.
      vec2 hit=g+axis*(travel*swing*swing*(3.-2.*swing));
      float arc=sat(2.25*a);
      float d=length(hit*vec2(1.,1.68));
      float ring=1.-smoothstep(.012,.094,abs(d-.054-.46*a+.083*(hair-.5)));
      float jet=length(hit-vec2(-.075,.59*arc*(1.-arc)));
      impact+=wet*(.32*ring+.74*(1.-smoothstep(.0,.235,jet)))*(1.-smoothstep(.12,.79,a));
     }
    }
   }
   float waterline=-p.y-.83+wet*(.67+.04*fibre);
   float merge=1.;
   if(i==1)merge=smoothstep(.063,.244,min(length(p-rump),length(p-chest)));
   c=mix(c,legColor*(.37+.54*float(i))*(.68+.49*hair),merge*edge(max(legs,waterline)));
   c=mix(c,ivory*.16,edge(max(sock,waterline)));
   c=mix(c,ink,edge(max(hooves,waterline)));
   c+=impact*(sky*.48+sun*.36)*(.18+.92*smoothstep(.31,.86,fibre));
  }
  if(i==0&&p.y>-.07&&p.x>-.95&&p.x<1.23){
   float len=length(spine);
   vec3 rib=mass(p,mix(rump,chest,.56)-vec2(0,.041),spine,vec2(.64*len,.293+.049*bull));
   vec3 hip=mass(p,rump-vec2(.0,.032),vec2(.23,1),vec2(.291,.25));
   vec3 shoulder=mass(p,chest,vec2(.24,1),vec2(.32+.045*bull,.253));
   vec3 body=joinMuscle(joinMuscle(rib,hip,.088),shoulder,.105);
   vec2 throat=head-chest;
   vec3 neck=mass(p,chest+.46*throat,throat,vec2(.61*length(throat)+.056,.146+.062*bull));
   vec3 bib=mass(p,chest+.35*throat+vec2(.077,-.084),throat,vec2(.218,.105+.046*bull));
   neck=joinMuscle(neck,bib,.135);
   float mane=smoothstep(-.13,.18,body.x-neck.x+.085*(fibre-.5));
   body=joinMuscle(body,neck,.095);
   float tail=rod(p,rump-.16*axis,rump-.3*axis+vec2(0,.07*cos(t)),.071,.043);
   body.x=min(body.x,tail);
   float belly=smoothstep(.14,.28,dot(mix(chest,rump,.5)-p,normalize(vec2(-spine.y,spine.x))));
   float pale=max(mane,max(.28*belly,1.-smoothstep(.13,.24,length(p-rump+.205*axis)+.071*hair)));
   vec3 albedo=mix(coat,ivory*(.53+.81*fibre),pale);
   float damp=wet*smoothstep(-.84,-.38,-p.y+.18*hair);
   float rim=smoothstep(-.055,.0,body.x);
   float facing=dot(body.yz,vec2(-.55,.835));
   float light=sat(.34+facing*.45+.24*(fibre-.5));
   vec3 hide=albedo*(sky*.31+sun*light*light*1.58)*(1.-.49*damp);
   hide+=sun*(.19+.61*hair)*rim*smoothstep(.13,.94,facing);
   hide+=sky*damp*.064*smoothstep(.65,.95,fleck);
   c=mix(c,hide,edge(body.x+.034*(fibre-.5)));
  }
 }
 vec2 q=p-head;
 if(q.y<-.64||abs(q.x)>1.12)return c;
 vec2 ear=proj(-look*.133-side*.111,.201+.061*sin(T*phase*3.+id));
 float d=min(rod(q,vec2(0),muzzle,.142,.072+.016*bull),rod(q,vec2(-.03,.05),ear,.063,.017));
 d=min(d,rod(q,vec2(.0,-.046),muzzle+vec2(-.044,-.053),.095,.034));
 float face=sat(.48+4.*(q.y-muzzle.y*sat(dot(q,muzzle)/max(.01,dot(muzzle,muzzle)))));
 vec3 mask=mix(coat*.72,ivory*.44,1.-smoothstep(.016,.156,length(q-muzzle+vec2(0,.068))));
 mask+=ivory*.18*smoothstep(.58,.96,face);
 c=mix(c,mask*(sky*.25+sun*face*face),edge(d));
 vec2 eye=.21*muzzle+vec2(.0,.024);
 float nose=rod(q,muzzle+vec2(-.044,.034),muzzle+vec2(.039,.003),.043,.034);
 c=mix(c,ink*2.,edge(min(nose,length(q-eye)-.021)));
 c=mix(c,ivory*.19,edge(rod(q,vec2(-.04,.049),ear,.039,.006)));
 c=mix(c,ivory*.43,edge(rod(q,vec2(-.055,.079),proj(-look*.175+side*.12,.16),.041,.008)));
 c=mix(c,sun*.42,edge(length(q-eye+vec2(.006,-.006))-.008));
 if(q.y<-.18||age<.17)return c;
 for(int i=0;i<2;i++){
  float k=i==0?1.:-1.;
  float seed=fract(id*19.2+k*.36);
  float rack=(.22+.78*age)*(.86+.19*seed);
  vec2 b=proj(side*k*.063,.09);
  vec2 m=b+rack*proj(-look*.32+side*k*.28,.32);
  vec2 bend=b+rack*proj(-look*(.34+.11*seed)+side*k*.36,.645);
  vec2 e=b+rack*proj(look*(.28*seed-.19)+side*k*.414,.83+.14*seed);
  vec2 lo=mix(b,m,.69),hi=mix(bend,e,.44);
  vec2 base=mix(m,bend,.36),arc=mix(m,bend,.79);
  vec2 crown=.25*base+.5*bend+.25*hi;
  float ant=min(rod(q,b,lo,.013+.012*age,.017),rod(q,lo,base,.017,.016));
  ant=min(ant,rod(q,base,arc,.016,.014));
  ant=min(ant,rod(q,arc,crown,.014,.013));
  ant=min(ant,rod(q,crown,hi,.013,.013));
  ant=min(ant,rod(q,hi,e,.013,.004));
  if(seed>.12)ant=min(ant,rod(q,hi,bend+rack*proj(look*.05,.245),.014,.002));
  if(age>.44){
   ant=min(ant,rod(q,mix(bend,e,.67),e+rack*proj(look*.174,.093),.018,.004));
   ant=min(ant,rod(q,mix(hi,e,.69),e+rack*proj(-look*.06,.164),.012,.002));
   vec2 shovel=b+rack*proj(look*.316,.204);
   ant=min(ant,rod(q,mix(b,m,.22),shovel,.013,.019));
   ant=min(ant,rod(q,shovel,shovel+rack*proj(look*.114,.13),.019,.003));
  }
  if(seed>.5)ant=min(ant,rod(q,base,m+rack*vec2(-.17,.118),.017,.004));
  c=mix(c,ivory*(.09+.27*float(i)+.34*q.y+.16*hair),edge(ant));
 }
 return c;
}
// Projected streamline and tangent, evaluated together.
vec2 path(float x,float lane){
 float v=sat((abs(x)-1.4)/10.1);
 float a=.54*x,b=x*1.5+lane*34.;
 float y=lane*(1.12+.65*uOpen+1.89*v*v*(3.-2.*v))+.85*sin(a)-1.05+.18*sin(b);
 float dy=lane*sign(x)*1.1227723*v*(1.-v)+.459*cos(a)+.27*cos(b);
 return vec2(.64*y,dy);
}
void main(){
 phase=fract(uTime/3.);
 px=(uCamMode==1?6.9:17.6)/uResolution.x;
 vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
 sun=vec3(1.35,.89,.47);sky=vec3(.55,.79,1.);
 if(uLightMode==2){sun=vec3(1.88,.65,.22);sky*=.57;}
 if(uLightMode==3){sun=vec3(1.36,1.45,1.62);sky*=.52;}
 if(uLightMode==1){sun=vec3(.86);sky=vec3(1.32);}
 float grain=hash(gl_FragCoord.xy),d=bank(p);
 vec3 c=d>0.?land(p,d,grain):river(p,d);
 for(int i=4;i>=-4;i--){
  float lane=float(i),bias=hash(vec2(lane,7.));
  float stepX=3.36;
  float u=p.x/stepX-bias-3.*phase;
  for(int j=0;j<=1;j++){
   float index=floor(u)+float(j);
   float id=hash(vec2(lane,mod(index,3.)));
   float x=(index+bias+3.*phase)*stepX+.83*(id-.5);
   if(abs(p.x-x)>2.14)continue;
   vec2 flow=path(x,lane);
   vec2 delta=p-vec2(x,flow.x);
   if(delta.y< -1.85||delta.y>2.87)continue;
   vec2 f=normalize(vec2(1.,flow.y));
   float wet=1.-smoothstep(-1.,.6,abs(x+.31*flow.x+1.25*sin(.66*flow.x)+.4)-3.3-.7*cos(flow.x*1.4));
   float age=pow(fract(id*52.+.24),.81);
   float scale=.69+.25*smoothstep(.05,.42,age)+.15*age;
   vec2 q=delta/scale;
   float sh=rod(q,vec2(.38,-.39)-proj(f*.57,0.),vec2(.69,-.62)+proj(f*.86,0.),.31,.187);
   c*=1.-(.82-.58*wet)*(1.-smoothstep(-.09,.15,sh));
   float footShadow=rod(q,-proj(f*.56,0.),proj(f*.56,0.),.12,.12);
   c*=1.-(.79-.39*wet)*exp(-sq(max(footShadow,0.))*13.);
   if(wet>0.){
    vec2 ref=q+vec2(.14,.46)+.28*(n(p*vec2(7.,34.))-.5);
    c*=1.-.68*wet*(1.-smoothstep(.18,.49,rod(ref,-proj(f*.54,0.),proj(f*.73,-.32),.07,.07)));
   }
   if(wet>0.&&abs(q.y)<.83&&abs(q.x)<1.48){
    vec2 local=mat2(f.x,-f.y,f.y,f.x)*vec2(q.x,1.56*q.y);

    float froth=n(p*vec2(8.,23.)+.71*cos(T*phase));
    float trail=abs(local.y)-.23+.39*local.x+.28*(froth-.5);
    float wake=(1.-smoothstep(.0,.235,abs(trail)))*(1.-smoothstep(.4,1.34,abs(local.x)));
    c+=wet*(sky*.22+sun*.19)*(.05+froth*froth)*wake;
   }
   if(q.x> -1.23&&q.x<1.66&&q.y>-.85&&q.y<2.83)c=deer(c,q,f,id,wet,scale,age);
  }
 }
 c*=.56+.73*smoothstep(.13,.7,fb(.16*p+5.));
 c+=sun*.103*exp(-.045*sq(p.x+6.)-.038*sq(p.y-7.));
 c=mix(c,vec3(.42,.46,.53),.006+.18*smoothstep(2.,9.,p.y));
 vec2 uv=gl_FragCoord.xy/uResolution-.5;
 c*=1.04-.85*dot(uv,uv);
 c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
 c=pow(c,vec3(.45455))+.026*(grain-.5);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1);
}
