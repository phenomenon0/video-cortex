#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
#define S smoothstep
const float T=6.2831853;
float h(vec2 p){
 uvec2 q=uvec2(ivec2(p));
 uint v=q.x*1597334677u+q.y*3812015801u;
 v=(v^(v>>16))*2246822519u;
 return float(v^(v>>13))*2.3283064e-10;
}
float n(vec2 p){
 vec2 i=floor(p),f=p-i;f=f*f*(3.-2.*f);
 return mix(mix(h(i),h(i+vec2(1,0)),f.x),mix(h(i+vec2(0,1)),h(i+1.),f.x),f.y);
}
float bell(float x){return exp(-x*x);}
float disc(vec2 p,float r,float b){return 1.-S(r-b,r+b,length(p));}
// Passage after rain. Coordinates in metres, y up and z along the street.
const float H=.53,C=.082,X=-.206,Z=1.13;
float t,a,rain,level;
vec3 sky=vec3(.47,.59,.69),lamp=vec3(.92,.47,.154);
float sat(float v){return clamp(v,0.,1.);}
float band(float v,float w,float aa){return 1.-S(w-aa,w+aa,abs(v));}
float sq(float x){return x*x;}
float edge(vec2 q){return min(q.x,q.y);}
vec3 air(vec3 c,float z){return mix(c,sky*.87,1.-exp(-.019*max(z-1.,0.)*(1.+.047*z)));}
// Ochre brickwork with recessed beds, soot wash and stone footing
vec3 brick(vec2 p){
 float grit=n(p*332.),pit=n(p*109.),stain=n(p*vec2(13,3));
 vec2 q=p+(.003*grit+.003*pit-.003);
 vec2 u=q/vec2(.242,.081);
 u.x+=.5*mod(floor(u.y),2.);
 float id=h(floor(u));
 vec2 e=(.5-abs(fract(u)-.5))*vec2(.242,.081);
 float d=edge(e)+.0015*(stain-.5);
 vec3 base=mix(vec3(.066,.031,.019),vec3(.205,.092,.043),id);
 base=mix(vec3(.092,.084,.068),base,S(.002,.006,d));
 base*=.58+.31*pit+.45*grit+.39*stain;
 base*=1.-.6*bell((d-.004)*480.)+.38*bell((d-.008)*621.)*step(.5,fract(u.y));
 if(q.y<.248){
  float joint=abs(fract(q.x*2.1)-.5);
  base=vec3(.063,.065,.061)*(.29+.46*grit+.53*pit+.47*stain)*(.38+.62*S(.003,.012,joint));
  base*=1.+.87*bell((q.y-.242)*248.)-.48*bell((q.y-.229)*176.);
 }
 return base*(.29+.71*S(.08,.21,q.y))*(.36+.64*S(.03,.16,abs(p.x-Z)));
}
// Narrow commercial street, recessed glazing and canvas shop blinds
vec3 street(vec2 ray,float eye){
 bool left=ray.x<0.;
 float z=min(26.,(left?.675:2.62)/max(.0001,abs(ray.x)));
 float y=eye+z*ray.y;
 if(left&&z<2.06)return eye>0.?brick(vec2(z,y)):vec3(.087,.046,.032);
 float s=z<26.?z:ray.x*26.+29.;
 float bay=floor(s/4.15),j=h(vec2(bay,left?1:2));
 float u=fract(s/4.15)-.5;
 float roof=4.7+6.*j;
 float style=h(vec2(bay+11.,left?29.:38.));
 vec3 c=mix(vec3(.13,.107,.082),vec3(.23,.235,.211),j);
 float r=h(vec2(floor(s*19.),bay));
 c*=.82+.18*r;
 if(style<.46)c*=vec3(.87,.61,.48);
 c*=.8+.2*step(.025,fract(y*7.));
 float win=abs(fract(s*3./4.15)-.5);
 if(y>2.82){
  float row=fract((y-2.82)/2.84);
  vec2 e=vec2(.297-win,.33-abs(row-.51));
  float d=edge(e);
  float id=h(vec2(floor(s*3./4.15),floor((y-2.82)/2.84)));
  vec3 glass=mix(vec3(.023,.042,.049),sky*.44,id);
  glass*=.53+.47*step(.04,min(win,abs(row-.48)));
  c=mix(c,glass,S(-.009,.014,d));
  c*=1.-.49*bell((d+.017)*34.)+.52*bell((row-.15)*48.);
 }else{
  vec3 paint=mix(vec3(.013,.029,.026),vec3(.059,.032,.02),j);
  float frame=min(.428-abs(u),min(y-.29,2.28-y));
  float panel=abs(fract(s*1.205)-.5);
  float door=band(u+.303,.109,.007);
  vec3 glass=vec3(.021,.031,.032)+sky*.07;
  float shelf=fract(y*2.78);
  float item=h(vec2(floor(s*10.),floor(y*2.78)));
  float bulbs=bell((y-1.91)*13.)*bell(panel*6.);
  float glow=(.12+.61*bell((y-1.43)*1.8))*(.53+.41*cos(6.*u))*(.26+.92*j);
  glass+=lamp*(glow*(.28+.72*S(.03,.12,shelf)*S(.13,.27,shelf+.34*item))*(.4+.6*item)+1.9*bulbs);
  glass*=.17+.83*S(.016,.035,panel);
  glass+=sky*.26*bell((y-1.19)*3.)*step(.64,item);
  glass*=1.-.73*door;
  glass+=lamp*.38*door*bell((y-1.01)*23.);
  if(style<.38){
    glass=vec3(.062,.079,.081)*(.55+.41*fract(y*14.)+.24*r);
    paint*=.5;
  }
  if(style>.68){
    glass*=vec3(1.34,.93,.66)*1.75;
    if(y<.71)glass=paint*(.61+.34*step(.13,panel));
    if(y>.71&&y<1.46){
     float ob=h(vec2(floor(s*7.),23.));
     float silhouette=(1.-S(.0,.042,y-.72-.32*ob))*band(fract(s*7.)-.5,.439,.026);
     glass*=1.-.75*silhouette;
     glass*=.32+.68*S(.007,.04,abs(y-1.137));
    }
  }
  c=mix(paint,glass,S(.0,.042,frame));
  c+=sky*(.11*bell((frame+.018)*60.)+.07*bell((y-.22)*48.));
  if(y>2.25&&abs(u)<.49&&style>.32){
   c=mix(vec3(.12,.039,.018),vec3(.025,.069,.062),step(.5,j))*(.55+.4*step(2.48,y)+.13*cos(s*13.));
  }
  if(style<.34&&abs(u)>.32)c=vec3(.084,.074,.066)*(.61+.39*r);
  if(abs(u)>.453)c=vec3(.115,.101,.08)*(.54+.46*r);
  if(y<.16)c=vec3(.048,.052,.049)*(.49+.51*step(.132,y));
 }
 if(left&&z<4.15){
  float flute=fract(s*5.);
  c=vec3(.014,.028,.026)*(.63+.32*step(.07,flute)+.58*bell((flute-.1)*31.));
  if(y>.54&&abs(s-3.)<.73)c=vec3(.061,.084,.088)*(.54+.46*step(.1,flute))+.13*lamp*bell((s-3.4)*6.);
  c*=.54+.46*S(.01,.05,abs(y-.37));
 }
 c*=.44+.56*S(.002,.037,.5-abs(u));
 return mix(air(c,z),sky,S(roof-.09,roof+.03,y));
}
// Three cast iron bollards on the far pavement, visible in both rays
vec3 posts(vec3 c,vec2 ray,float eye){
 if(ray.x>.083){
  for(int i=0;i<3;i++){
   float z=i==0?3.24:i==1?6.8:10.36;
   float x=ray.x*z-1.65;
   float y=eye+ray.y*z;
   if(abs(x)<.101&&y>0.&&y<.895){
    float cap=sqrt(max(.0,.0049-sq(y-.821)));
    float rad=y>.78?cap:.046+.032*(1.-S(.11,.175,y))+.013*band(y-.74,.028,.007)+.009*band(y-.186,.014,.007);
    float u=x/(rad+.001);
    vec3 iron=vec3(.009,.014,.015)+sky*(.099*bell((u+.59)*4.)+.24*bell((u-.79)*12.)+.18*bell((y-.858)*48.)+.21*bell((y-.754)*218.));
    iron+=lamp*.11*bell((u-.51)*6.);
    c=mix(c,air(iron,z),band(x,rad,.003*z));
   }
  }
 }
 return c;
}
vec2 impact(vec2 p,float seed){
 vec2 i=floor(p);
 float r=h(i+seed),k=h(i-seed);
 vec2 v=fract(p)-.5+.32*(vec2(r,k)-.5);
 float age=fract(t*(3.+floor(k*5.))+r*27.);
 float d=length(v);
 float x=d-(.16+.13*k)*sqrt(age);
 return v/(d+.002)*sin(79.*x)*bell(x*19.)*S(0.,.08,age)*(1.-S(.14,.91,age))*(.18+r);
}
float moving(vec2 p,vec2 speed){
 return mix(n(p-speed*t),n(p-speed*(t-1.)),S(0.,1.,t));
}
vec3 road(vec2 ray){
 float z=-H/ray.y;
 vec2 g=vec2(ray.x*z,z);
 bool walk=g.x<X;
 bool riser=walk&&g.x*(H-C)/H>X;
 if(walk)g*=(H-C)/H;
 if(riser)g=vec2(X,X/ray.x);
 float fine=n(g*387.),grit=n(g*172.),rock=n(g*65.),pore=n(g*19.);
 float tex=.28*fine+.32*grit+.24*rock+.16*pore;
 float x=g.x-X;
 vec2 q=g-vec2(-.335,Z);
 float d=length(q),channel=bell(q.y*8.)*S(-.464,-.321,g.x);
 float water=walk?max((.14+.095*rain-d)*3.,channel*.94)-.214:
  .168+.94*level-.56*uOpen-x+.39*(pore-.5)+.17*sin(4.*g.y+1.)+.22*channel+.33*S(1.55,3.4,g.y);
 float wet=S(-.05,.04,water+.26*(.5-tex));
 vec2 slab=walk?vec2(x/.135,g.y/.64):vec2(x/.182,g.y/.276);
 bool stone=x<.18;
 if(walk&&x<-.135)slab=vec2((x+.135)/.37,g.y/.47+.34);
 slab+=.021*(tex-.5);
 vec2 e=abs(fract(slab+.5)-.5)*vec2(walk?.135:.182,walk?.64:.276);
 float joint=edge(e);
 vec3 base=stone?vec3(.127,.123,.109)*(.61+.62*h(floor(slab))):vec3(.052,.056,.057);
 base*=.17+3.3*tex*tex;
 if(stone)base*=.21+.79*S(.001,.005,joint)+.31*bell((joint-.006)*477.);
 base*=1.-.48*wet;
 float eddy=exp(-12.*length(vec2(x-.024,(g.y-Z)*.65)))*(.47+rain);
 float stream=rain*exp(-8.*d)+channel*.44+eddy;
 vec2 jitter=vec2(moving(g*vec2(26,52),vec2(13,-3)),n(79.*g+sin(a*3.)))-.5;
 vec2 slope=(.048+.24*stream)*jitter;
 slope+=.046*impact(g*3.14+jitter*.05,42.)+.026*impact(g*5.8,8.);
 slope+=vec2(grit-.5,rock-.5)*mix(.143,.007,wet);
 slope+=stream*q/(d+.002)*.056*sin(127.*d-17.*a+jitter.y*5.);
 vec2 mirror=vec2(ray.x,-ray.y)+slope;
 vec3 env;
 if(abs(mirror.x)<.083&&mirror.y>.51)env=sky;
 else env=posts(street(mirror,walk?2.*C-H:-H),mirror,-H);
 float fres=.115+.72*exp(3.6*ray.y);
 vec3 c=base*(.72-.21*float(walk))+env*fres*mix(.17,1.23,wet);
 c*=1.-.73*bell((g.x-1.65)*3.)*bell((g.y-3.24)*3.);
 if(walk)c*=.48+.52*S(-.675,-.49,g.x);
 if(walk&&wet>.01)c+=sky*wet*(.057+.66*stream*sq(.42+jitter.x))*(.44+grit);
 if(riser){
  float y=H+ray.y*g.y;
  c=vec3(.051,.052,.046)*(.18+tex)*(.27+.73*S(.0,.05,y));
  c+=sky*.14*bell((y-.078)*290.);
  float flow=moving(vec2(g.y*94.+.54*jitter.x,y*32.),vec2(0,-23));
  float spill=S(.26,.52,channel*(.49+.74*rain)+.38*(flow-.5));
  c=mix(c,sky*(.026+.49*flow*flow+.34*bell(y*182.)),spill);
 }
 if(!walk){
  float froth=S(.43,.81,jitter.y+.54*grit+.12*rock);
  c+=sky*eddy*(.045+.76*froth);
  c+=sky*.11*wet*bell((water+.26*(.5-tex))*61.);

  vec2 dr=g-vec2(-.046,.905);
  float rim=max(abs(dr.x)-.134,abs(dr.y)-.18);
  if(rim<.01){
   float bar=abs(fract(25.*dr.y+.5)-.5);
   float hole=S(.15,.205,bar)*S(.012,.022,-rim)*S(.005,.013,abs(dr.x));
   vec3 iron=vec3(.038,.029,.021)*(.52+tex)+sky*(.17*bell((bar-.16)*21.)+.12*bell((rim+.006)*431.));
   float stud=length(abs(dr)-vec2(.124,.167));
   iron*=.54+.68*grit;
   iron+=sky*.18*bell((stud-.005)*821.);
   c=mix(iron,vec3(.004,.006,.006),hole)+env*fres*wet*(.46-.31*uOpen);
   c*=.37+.63*S(.0,.006,abs(rim-.006));
  }
  c*=.45+.55*S(.0,.065,x);
 }
 return air(c,g.y);
}
vec3 outfall(vec3 c,vec2 b){
 if(b.x>-.062||b.x<-.69||b.y<-.095)return c;
 // Pipe shoe bends through 55 degrees, followed by a short straight socket.
 vec2 v=b-vec2(-.482,.402);
 vec2 dir=vec2(.819,-.574);
 vec2 elbow=vec2(-.0574,-.0819);
 vec2 end=elbow+dir*.128;
 vec2 f=v-end;
 float along=dot(f,dir),across=dot(f,vec2(.574,.819));
 float sd=v.y>0.?v.x+.1:dot(v-elbow,dir)<0.?.1-length(v):across;
 float bandY=abs(v.y-.203);
 if(bandY<.023&&v.x<-.1&&v.x>-.206){
  c=vec3(.027,.022,.018)*(.61+.42*n(b*242.))+sky*(.175*bell((bandY-.019)*498.)+.14*disc(v+vec2(.181,-.209),.006,.002));
 }
 float collar=min(abs(v.y-.045),abs(along+.031)+step(.0,v.y));
 float rad=.058+.007*band(bandY,.016,.002)+.008*band(collar,.022,.002);
 float tip=along-.011*sqrt(max(0.,1.-sq(across/.058)));
 if(abs(sd)<rad&&tip<0.){
  float u=sd/rad;
  float grain=n(b*320.),wear=n(b*68.)*.58+n(b*13.)*.42;
  float rust=S(.52,.86,wear+.21*(grain-.5));
  vec3 metal=mix(vec3(.018,.024,.024),vec3(.13,.05,.017),rust);
  metal*=.38+.87*grain+.28*u;
  metal+=sky*(.29*bell((u-.61)*3.8)+.15*bell((u-.83)*19.)+.065*bell((u+.89)*14.))*(.34+wear)*(1.-rust*.81);
  metal*=1.-.78*bell((collar-.025)*309.)-.64*bell((bandY-.019)*401.);
  metal+=sky*(.21*bell((collar-.019)*599.)+.24*bell((bandY-.014)*707.)+.32*bell((tip+.003)*517.))*(.53+.47*u);
  return metal;
 }
 float fall=-f.y;
 if(fall>-.048&&fall<.19){
  float mid=.081*(sqrt(max(0.,1.+fall*22.))-1.);
  float w=f.x-mid;
  float width=(.027+.038*rain)*(1.-fall*1.51);
  if(abs(w)<width+.032){
   vec2 g=vec2(w*116.,fall*27.);
   float v1=moving(g,vec2(0,35))-.5;
   float v2=moving(g*2.4,vec2(0,66))-.5;
   float side=abs(w+.033*v1+.016*v2)-width;
   vec3 sheet=mix(c*.43,sky,.06+.67*bell((v1+.32*v2-.155)*6.));
   sheet+=sky*(.51*bell((side+.006)*251.)+.51*S(.29,.49,v2+.27*v1));
   c=mix(c,sheet,(1.-S(-.003,.002,side))*S(-.005,.006,along)*S(.075,.116,b.y));
  }
 }
 vec2 q=b-vec2(-.338,C);
 if(abs(q.x)<.272&&abs(q.y)<.174){
  float spray=0.;
  vec2 crown=vec2(q.x,q.y*1.73);
  float turbulence=moving(crown*63.,vec2(0,17.));
  float rim=length(crown)-.072-.079*(turbulence-.43);
  c+=sky*(.12+.55*turbulence)*bell(rim*108.)*S(.0,.025,q.y)*(.42+.58*rain);
  for(int i=1;i<=78;i++){
   float j=float(i),r=fract(j*.61803),k=fract(j*j*.1737);
   float age=fract(t*(5.+floor(6.*k))+fract(j*.778));
   vec2 pt=vec2((r-.36)*.39*age,(.12+.51*k)*age*(1.-age)-.052*age*fract(j*.323))*(.52+.48*rain);
   if(abs(q.x-pt.x)<.006)spray+=disc(q-pt,.001+.002*fract(j*.419),.0012)*(1.-age)*S(.0,.052,age);
  }
  float d=length(q*vec2(1.,2.2));
  float foam=moving(q*91.,vec2(8,6))*.53+n(q*376.+sin(7.*a))*.47;
  c=mix(c,sky*(.18+foam),S(.19,.76,foam)*(1.-S(.02,.13,d+.13*(.5-foam)-.017*rain)));
  c+=sky*spray;
 }
 return c;
}
void main(){
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec2 p=(uCamMode==1?.4*uv+vec2(-.26,-.128):uv)-vec2(.04,.205);
 vec2 ray=p/.925;
 t=fract(uTime/3.);a=T*t;
 rain=.52+.46*cos(a-1.69);
 level=.5+.5*cos(a-2.81);
 if(uLightMode==2){sky=vec3(.72,.59,.41);lamp*=.54;}
 if(uLightMode==3){sky*=1.61;lamp*=.36;}
 if(uLightMode==1)lamp*=.24;
 float z=min(26.,(ray.x<0.?.675:2.62)/max(.0001,abs(ray.x)));
 vec3 c=H+ray.y*z>(ray.x<0.?C:0.)?street(ray,H):road(ray);
 c=posts(c,ray,H);
 c=outfall(c,ray*Z+vec2(0,H));
 for(int i=1;i<=3;i++){
  float k=float(i);
  vec2 g=vec2(uv.x-.091*uv.y,uv.y)*vec2(51.+19.*k,8.+k);
  float id=h(vec2(floor(g.x),k));
  float speed=17.+floor(id*26.);
  g.y+=speed*t+id*42.;
  vec2 v=fract(g)-.5;
  v.x+=.51*(id-.5);
  c+=sky*.081*rain*bell(v.x*15.)*bell(v.y*7.)*h(vec2(floor(g.x),mod(floor(g.y),speed)));
 }
 c*=.92-.61*dot(uv,uv);
 if(uLightMode==1)c=vec3(dot(c,vec3(.25,.63,.12)));
 c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
 fragColor=vec4(.021+.958*sqrt(clamp(c,0.,1.)),1.);
}
