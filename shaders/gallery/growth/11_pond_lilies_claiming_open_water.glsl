#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float tau=6.283185307;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float hash(vec2 p){
 uvec2 q=uvec2(ivec2(p));
 uint k=q.x*1597334677u+q.y*3812015801u;
 k=(k^(k>>16))*2246822519u;
 return float(k^(k>>13))*2.3283064e-10;
}
float noise(vec2 p){
 vec2 a=floor(p),b=fract(p); b=b*b*(3.-2.*b);
 return mix(mix(hash(a),hash(a+vec2(1,0)),b.x),mix(hash(a+vec2(0,1)),hash(a+1.),b.x),b.y);
}
float fb(vec2 p){return noise(p)*.55+noise(p.yx*2.17)*.27+noise(p*4.85)*.13+noise(p*11.2)*.05;}
mat2 rot(float a){float s=sin(a),c=cos(a);return mat2(c,s,-s,c);}
float T,px;
vec2 wind,light;
const vec2 bloom=vec2(-.218,.071);
// xy anchor, maximum radius, sinus bearing
const vec4 pads[14]=vec4[](
 vec4(-.83,.04,.565,-.41),vec4(-.36,.94,.438,4.91),vec4(.735,.70,.542,-2.19),
 vec4(1.053,-.532,.64,2.72),vec4(-.59,-1.096,.525,1.14),vec4(-1.43,-.816,.423,1.68),
 vec4(1.52,1.27,.381,-2.3),vec4(-1.42,1.28,.436,-.76),vec4(.265,1.56,.207,3.9),
 vec4(.025,-.432,.378,-1.18),vec4(.113,.41,.146,1.65),vec4(.277,-1.287,.347,-2.69),
 vec4(-1.21,.754,.142,-.69),vec4(1.319,.224,.163,2.95));
float leafD(vec2 q,float a,float seed){
 float r=length(q),w=atan(q.y,q.x+1e-7);
 vec2 z=rot(-a)*q;
 float seam=sin(seed*4.73+1.);
 float scallop=sin(12.*w+seed+sin(7.*w))*.013+.007*sin(w*31.+seed*3.);
 float edge=.965+.046*sin(w*3.+seed)+.021*cos(5.*w-seed)+scallop
  +.055*cos(w*2.-seed)-.09*sq(sat(z.x))+.05*z.y*seam;
 float lip=z.y+.16*seam*z.x*z.x;
 float cut=min(z.x+.028,z.x*(.051+.057*seam+.13*smoothstep(.54,1.,z.x))-abs(lip));
 edge-=.052*exp(-abs(lip)*9.)*sat(z.x*2.);
 if(r>.77){
  float damage=noise(q*33.+seed);
  float split=abs(sin(4.*w+seed*7.+.88*sin(w*3.)));
  edge-=.122*exp(-split*19.)*smoothstep(.78,.87,r)*sat(sin(3.*seed+2.)+.2);
  edge-=(.37+.63*sat(cos(seed)))*(.018*damage+.018*smoothstep(.7,.9,damage));
 }
 return max(r-edge,cut);
}
vec3 leaf(vec2 p,vec2 q,float d,float R,float seed,float sun){
 float r=length(q),a=atan(q.y,q.x+1e-7);
 vec2 st=q+seed;
 float grain=noise(st*178.),m=fb(st*8.);
 float spot=.65*noise(st*27.)+.35*noise(st.yx*63.);
 float count=10.+floor(6.*fract(seed*2.21));
 float v=a*(count/tau)+.136*sin(a*4.+seed)+.19*r*sin(3.*a+seed)+.12*m+seed;
 float fork=abs(fract(v+.5)-.5)-.87*max(0.,r-.38-.15*sin(seed+a*3.));
 float f=fract(v+.5)-.5;
 float branch=fract((r-abs(f)*(.28+.16*sin(5.*a)))*12.+.78*m+.26*spot)-.5;
 float vein=exp(-abs(f)*(26.+18.*r)*r)*(1.-.81*r);
 vein=max(vein,.42*exp(-abs(fork)*38.)*smoothstep(.35,.57,r));
 float sub=exp(-abs(branch)*17.)*smoothstep(.12,.55,r);
 float fold=cos(6.283*v)*.003+.008*sin(5.*a+seed+r*4.);
 float lift=.49+.48*sin(4.*a+seed*11.+3.*m);
 float h=r*fold+.003*vein+.00062*sub+.049*lift*exp(-abs(d)*23.)+.022*m+.0013*spot+.00038*grain-.065*exp(-r*9.);
 vec3 n=normalize(vec3(-dFdx(h),-dFdy(h),px/R));
 float age=fract(seed*.317+.19);
 vec3 col=mix(vec3(.009,.068,.037),vec3(.107,.196,.022),age);
 col=mix(col,vec3(.171,.057,.014),smoothstep(.62,.78,spot*.4+m*.37+.23*noise(st*3.)+.106*age*age));
 col*=.52+.66*m+.28*grain;
 col+=vec3(.103,.129,.032)*(vein+.29*sub);
 col=mix(col,vec3(.204,.133,.034),(.36+.58*lift)*exp(-abs(d)*47.));
 float nl=sat(dot(n,uLightMode==2?vec3(light*.987,.16):vec3(light*.79,.61)));
 float spec=sat(dot(n,normalize(vec3(light*.43,1))));
 col*=vec3(.19,.29,.34)+sun*vec3(1.59,1.37,.79)*(.15+nl);
 col+=vec3(.7,.88,1.)*(.016+.046*pow(spec,17.))+sun*vec3(1.,.87,.59)*pow(spec,110.)*.36;
 float submerged=(1.-smoothstep(0.,.132,-d))*(1.-lift);
 col=mix(col,vec3(.013,.049,.052)*(.56+m),submerged*.74);

 if(uLightMode==3)col+=sun*vec3(.16,.18,.018)*(.19+vein+.76*exp(-abs(d)*19.));
 // Hydrophobic beads, reflected sky, caustic and contact penumbra
 for(int i=0;i<2;i++){
  vec2 grid=rot(seed)*st*(i==0?3.4:13.);
  vec2 id=floor(grid);
  float size=hash(id);
  vec2 z=(fract(grid)-.31-.38*vec2(hash(id+31.),hash(id-19.)))/(.028+.168*size*size*size*size*size);
  float l=length(z);
  if(l<1.65 && size>.73+.17*m && d<-.038){
   float hi=sq(length(z-light*.48));
   float lo=sq(length(z+light*.63));
   vec3 base=col;
   col*=1.-.65*exp(-sq(length(z+.52*light))*1.7);
   vec3 drop=col*(.37+2.9*exp(-lo*9.))+.025*vec3(.55,.87,1.)*(1.+dot(z,light));
   drop+=vec3(.45,.73,.94)*(.48*exp(-sq((l-.86)*11.))*sat(dot(z,light))+.13*exp(-hi*4.));
   drop+=vec3(1.,.95,.81)*sun*(4.*exp(-hi*52.)+.27*exp(-lo*44.));
   col=mix(base,mix(col,drop,1.-smoothstep(.89,1.05,l)),smoothstep(.04,.16,-d));
  }
 }
 return col;
}
// Filaments curve up from the receptacle and end in paired anther sacs.
vec3 heart(vec3 col,vec2 p,float sun){
 p.y-=.14;
 if(dot(p,p)>.023)return col;
 float r=length(p);
 col=mix(col,vec3(.69,.193,.008),1.-smoothstep(.05,.093,length(p+vec2(0,.046))));
 col*=.27+.73*smoothstep(.045,.16,r);
 for(int i=0;i<83;i++){
  float j=float(i),h=hash(vec2(j,39)),k=hash(vec2(91,j));
  float a=2.4*j+.47*k;
  vec2 axis=vec2(cos(a),sin(a));
  float shell=1.-j*.009;
  vec2 root=axis*.039*shell-vec2(0,.056);
  vec2 tip=axis*shell*(.093+.042*h)+vec2(.017*k,.048*k-.008);
  vec2 stem=tip-root;
  if(dot(p,axis)<-.066 || dot(p,axis)>.145*shell+.061)continue;
  float len=length(stem);
  vec2 v=stem/max(len,.001);
  vec2 q=p-root;
  float along=dot(q,v), t=along/max(len,.001);
  if(t<-.3||t>1.18)continue;
  float side=dot(q,vec2(-v.y,v.x))+.008*sin(3.14*t)*sin(j);
  if(abs(side)>.018)continue;
  float d=length(vec2(side,along-clamp(along,0.,len)))-(.003+.002*h);
  float anther=length(vec2(side,(along-len+.008)*.49))-.0057;
  d=min(d,anther);
  if(d>.012)continue;
  col*=1.-.69*exp(-max(0.,d)*222.);
  vec3 gold=mix(vec3(.34,.052,.002),vec3(1.2,.62,.012),smoothstep(.02,.94,t));
  gold*=.14+sun*(.69+.39*sin(a)+.31*h-.27*sin(side*495.));
  gold+=vec3(1.,.72,.11)*exp(-sq((abs(side)-.002)*568.)-sq((along-len+.004)*79.));
  if(anther<.001){
   float pollen=hash(floor(p*689.+j));
   gold*=.71+.48*pollen-.28*exp(-sq(side*970.));
   gold+=vec3(.48,.21,.023)*smoothstep(.86,1.,pollen);
  }
  col=mix(col,gold,1.-smoothstep(-px*.78,px*.78,d));
 }
 return col;
}
// Radii and elevations are shared between the flower and its projection.
float lift(float j,float k,float tier){
 float bob=.013*sin(T+.39*j+.7);
 return .068+.071*tier+.131*k+.083*uOpen+bob
  -(tier==0.?(.055+.054*sin(j*5.1)):0.);
}
float bladeAngle(float j,float h){
 float a=j<7.?.015+.47*j:j<14.?-.13+.54*(j-7.):j<19.?.14+.71*(j-14.):
          j<22.?3.65+.99*(j-19.):j<27.?3.42+.64*(j-22.):3.31+.445*(j-27.);
 return a+.31*(h-.5)+.03*wind.x;
}
float spanOf(float j,float g,float tier){
 return (.441-.069*tier)*(.825+.262*g)*(1.-.19*uOpen);
}
vec3 ground(vec3 bg,vec2 p,float sd,float sun,float wave){
 float shade=0.,base=0.,contact=0.;
 vec2 projectDir=light*(uLightMode==2?1.83:1.18);
 // Directional silhouettes. Penumbra opens with distance to receiver.
 for(int i=0;i<14;i++){
  float j=i<7?float(i):float(i+20);
  float h=hash(vec2(34,j)),k=hash(vec2(j,70)),g=hash(vec2(j,136));
  float a=bladeAngle(j,h);
  vec2 dir=vec2(cos(a),sin(a));
  float height=lift(j,k,0.);
  float z=max(.012,height)+.045;
  vec2 projected=dir*spanOf(j,g,0.)+vec2(0,height-.056);
  vec2 rel=p-vec2(.014,.056)+.006*light;
  float u=sat(dot(rel,projected)/max(.001,dot(projected,projected)));
  float s=sin(3.14159*u);
  vec2 lateral=vec2(-dir.y,dir.x);
  float dist=length(rel-u*projected-lateral*s*((g-.46)*.133+height*.24*dir.x))-.112*sqrt(max(0.,s));
  float spread=.041+.26*z;
  contact=max(contact,(1.-smoothstep(-.024,spread,dist))*(.82-.99*z));
  vec2 end=dir*spanOf(j,g,0.)-projectDir*z;
  vec2 q=p+projectDir*.048;
  vec2 line=end+projectDir*.048;
  float t=clamp(dot(q,line)/max(.0001,dot(line,line)),0.,1.);
  float soft=.012+.265*mix(.052,z,t);
  vec2 bend=vec2(-dir.y,dir.x)*((g-.46)*.133);
  float arch=sin(3.141593*t);
  float d=length(q-line*t-bend*arch)-.105*(.8+.33*h)*sqrt(max(0.,arch));
  shade=max(shade,1.-smoothstep(-soft,1.45*soft,d));
  base=max(base,(1.-smoothstep(-.015,.038,d))*exp(-z*16.));
 }
 bg*=1.-shade*(.41+.25*sat(sun))-.094*base;
 bg+=vec3(.007,.0018,.0028)*shade;
 // Sepals brush the surface and disappear behind a lifted leaf margin.
 for(int i=0;i<5;i++){
  float j=float(i);
  vec2 q=rot(-(.25+1.257*j+.17*sin(43.*j)+.03*wind.x))*p;
  float x=q.x/(.458+.032*cos(11.*j));
  if(x<0.||x>1.)continue;
  float w=.102*sin(3.141593*x)*(.88+.25*x);
  float y=q.y+.041*sin(j+x*2.)*x;
  float d=w-abs(y);
  if(d<-.033)continue;
  float side=y/max(.001,w);
  float wet=smoothstep(.7,.99,x+.055*sin(j+T)+wave);
  float visible=smoothstep(-.023,.006,sd);
  vec3 olive=mix(vec3(.071,.153,.021),vec3(.177,.054,.028),sat(.52*side+.38*x));
  float fibre=noise(vec2(12.*x+j,42.*side));
  olive*=.23+sun*(.54+.32*side+.042*cos(22.*side)+.29*exp(-abs(y)*221.)+.25*fibre);
  olive*=.7+.42*noise(q*47.);
  bg*=1.-.37*visible*exp(min(0.,d)*89.);
  olive+=vec3(.14,.19,.077)*exp(-abs(d)*282.)*wet;
  bg=mix(bg,olive,visible*(1.-.55*wet)*smoothstep(-px*1.5,px*1.5,d));
 }
 bg*=1.-.81*contact;
 bg+=contact*vec3(.019,.004,.003)*sun;
 return bg;
}
// Raised blades are projected obliquely onto the pond. Back wall, heart,
// then the near wall. An inclined blade may expose its underside.
vec3 flower(vec3 col,vec2 p,float sun,float sd,float wave){

 col=ground(col,p,sd,sun,wave);
 float cover=0.;
 vec3 under=col;
 vec2 bounds=(p-vec2(0,.094))*vec2(1.,.94);
 if(dot(bounds,bounds)>.286)return col;
 for(int i=0;i<34;i++){
  if(i==31)col=heart(col,p,sun);
  int slot=i<19?i:i<26?i+8:i<31?i-4:i-12;
  float j=float(slot),h=hash(vec2(34,j)),k=hash(vec2(j,70)),g=hash(vec2(j,136));
  float tier=slot<7||slot>=27?0.:slot<14||slot>=22?1.:2.;
  float a=bladeAngle(j,h);
  vec2 axis=vec2(cos(a),sin(a));
  if(dot(p,axis)<-.21 && axis.y<.1)continue;
  float rise=lift(j,k,tier);
  float span=spanOf(j,g,tier);
  vec2 root=axis*.026+vec2(.014,.056+.008*wind.y);
  if(i>=19)rise=min(rise,span*.61);
  vec2 tip=axis*span+vec2(0,rise);
  vec2 v=tip-root;
  float len=length(v);
  v/=max(len,.001);
  vec2 crossV=vec2(-v.y,v.x);
  vec2 offset=p-root;
  float x=dot(offset,v)/max(.001,len);
  if(x<0.||x>1.){
   vec2 end=x<0.?root:tip;
   float endDist=length(p-end);
   if(endDist<.085)col*=1.-cover*(.37+.24*k)*exp(-endDist*(31.+27.*h))*(1.-smoothstep(.041,.085,endDist));
   continue;
  }
  float bend=(g-.46)*.133+rise*.24*v.x;
  float s=sin(3.141593*x);
  float across=dot(offset,crossV)-bend*s;
  float width=(.099-.012*tier)*(.86+.3*h)*(.82+.34*x);
  width*=pow(max(0.,s),.69+.16*k)*(1.+.037*sin(x*11.+j));
  float d=width-abs(across);
  if(d<-.085)continue;
  col*=1.-cover*(.37+.24*k)*exp(min(0.,d)*(31.+27.*h))*(1.-smoothstep(.041,.085,-d));
  if(d<-2.*px)continue;
  float y=across/max(.0001,width);
  float flank=abs(y);
  float silk=noise(vec2(x*5.+j,y*39.+x*1.4));
  silk+=.32*(noise(vec2(x*32.+j,y*107.))-.5);
  float rib=.43*sin(y*25.+j+3.*x)+.31*sin(y*56.+7.*x)+1.74*(silk-.5);
  float pigment=sat(.04+.59*x*x*x+.27*sq(flank)+.039*rib+.19*k);
  vec3 c=mix(vec3(1.,.899,.811),vec3(.98,.016,.153),pigment);
  c.gb*=1.-.67*pigment;
  float side=dot(light,crossV),along=dot(light,v);
  float tilt=rise/span+.48*x-.47+.16*sin(6.*x+j);
  float curl=-1.46*y+.061*rib+(.55-h)*1.13+.16*sin(5.*x+j);
  vec3 n=normalize(vec3(-tilt,curl,1.));
  float lit=sat(dot(n,vec3(along*.86,side*.86,.51)));
  float trans=sat(dot(light,axis)*tilt+curl*side*.27);
  float occl=.054+.99*smoothstep(.11,.91,x);
  float high=smoothstep(.005,.165,rise);
  float altitude=.55+.28*high+.20*tier;
  occl*=altitude;
  occl*=.87+.19*noise(vec2(4.*x+j,2.3*y));
  c*=occl*(vec3(.153,.132,.16)+sun*(lit*1.24+trans*vec3(.92,.44,.32)+.084));
  c+=vec3(.29,.202,.19)*sun*pow(sat(dot(n,normalize(vec3(along*.46,side*.46,1.)))),34.)*x;
  c+=vec3(.16,.086,.055)*exp(-abs(d)*194.)*(.21+lit)*sun;
  c+=vec3(.022,.047,.024)*x*(1.-high)*(.41+sun);
  c*=.87+.13*silk;
  c+=vec3(.57,.238,.006)*exp(-x*4.)*(tier*.43);
  float surface=mix(.108,rise,x)+.036*sin(3.14159*x)+wave;
  float wet=(1.-smoothstep(-.009,.023,surface))*smoothstep(.0,.008,sd);
  float hidden=(1.-smoothstep(.05,.064,surface))*(1.-smoothstep(-.008,.002,sd));
  if(j==30.)hidden=1.-smoothstep(-.004,.002,sd);
  float feather=px*1.36+.0011+.0018*(1.-high);
  float mask=smoothstep(-feather,feather,d)*(1.-hidden);
  c=mix(c,under*.58+vec3(.018,.025,.025),.75*wet);
  c+=vec3(.14,.157,.123)*exp(-abs(surface)*311.)*smoothstep(.0,.012,sd);
  vec2 bead=vec2((x-.4-.42*g)*len,across-.047*sin(j*13.));
  if(k>.63 && dot(bead,bead)<.0003){
   vec2 z=bead/(.006+.010*h);
   vec2 key=vec2(along,side);
   c*=1.-.71*exp(-dot(z,z)*1.3);
   c+=vec3(.11,.156,.17)*exp(-sq((length(z)-.81)*6.))*sat(dot(key,z));
   c+=sun*(1.7*exp(-sq(length(z-.43*key))*32.)+.13*exp(-sq(length(z+.6*key))*9.));
  }
  col=mix(col,c,mask);
  cover=max(cover,mask);
 }
 return col;
}
// A reflected skylight between tree crowns. The long waves move the
// projected limbs, short capillaries break up the small openings.
vec3 water(vec2 p,float d,vec2 local,vec2 flowerPos,float fade){
 vec2 w=p*vec2(4.8,12.);
 float wave=sin(w.y*1.86+w.x+.7*sin(w.x*1.3+T)+T);
 float ripple=fb(w+.49*wind)-.5+.081*wave;
 float nearRim=1.-smoothstep(.0,.117,d);
 float rings=sin(104.*d-2.*T+3.*ripple+p.x);
 vec2 rel=p-flowerPos;
 float radius=length(rel);
 float wake=sin(74.*radius-2.*T+rel.x*4.)*exp(-sq((radius-.362)*8.));
 ripple+=.035*wake;
 vec2 skyUV=p+vec2(.093*(noise(w*1.8+wind)-.5),.385*ripple+.022*nearRim*rings);
 vec2 z=rot(.37)*skyUV;
 float cloud=fb(2.74*z+8.);
 float crown=fb(9.1*z+cloud);
 float lace=noise(39.*z+crown);
 float canopy=.51*cloud+.34*crown+.15*lace;
 float limb=abs(z.x+.684+.09*sin(z.y*4.)+.036*crown);
 float twig=abs(z.x+.63-.42*z.y+.05*crown);
 float gap=smoothstep(.403,.563,canopy+.081*z.y)*smoothstep(.018,.059,limb)*smoothstep(.005,.026,twig);
 vec3 leafLight=vec3(.018,.054,.021)*sq(crown+.13);
 vec3 depth=vec3(.004,.019,.016)+leafLight*(1.-gap);
 float glint=exp(-2.3*sq(z.x+.91)-1.91*sq(z.y-.67));
 vec3 sky=mix(vec3(.061,.143,.207),vec3(.53,.62,.62),glint);
 vec3 pond=depth+gap*sky*(.31+.75*cloud);
 pond+=glint*vec3(1.,.73,.36)*1.78*smoothstep(.625,.823,canopy)*gap;
 vec2 dir=local*inversesqrt(.00001+dot(local,local));
 float angle=dot(dir,light)*fade;
 float shade=exp(-max(0.,d)*(27.+15.*angle));
 float reflection=smoothstep(.32,.86,.47+.34*dir.y*fade+ripple)*nearRim;
 pond=mix(pond,vec3(.037,.087,.023)*(.36+crown),reflection*.77);
 pond*=1.-.83*shade;
 pond+=vec3(.25,.34,.29)*exp(-abs(d-.006)*328.)*sat(.12+angle*.47+ripple*1.7);

 vec2 mirror=rel+vec2(.018*wave,.106*ripple+.025*wake);
 float blush=exp(-sq(mirror.x*3.43)-sq((mirror.y+.288)*6.4));
 pond=mix(pond,vec3(.267,.071,.079),blush*(.126+.398*smoothstep(-.04,.19,ripple+.13*wave)));
 return pond;
}
void main(){
 T=tau*fract(uTime/3.);wind=vec2(cos(T),sin(T));
 light=uLightMode==2?vec2(.96,.28):uLightMode==3?vec2(.1,.995):vec2(-.74,.673);
 vec2 uv=(gl_FragCoord.xy*2.-uResolution)/uResolution.y;
 float zoom=uCamMode==1?2.5:1.;
 px=2./(uResolution.y*zoom);
 vec2 p=uv/zoom*vec2(1,1.45)+(uCamMode==1?vec2(-.29,.127):vec2(0));
 vec2 flowerPos=bloom+vec2(.019,.013)*rot(.78)*wind;
 float second=.17,mature=5.,folded=0.,best=.17,R=1.,seed=0.;vec2 q=vec2(0);
 for(int i=0;i<14;i++){
  vec4 b=pads[i];float j=float(i);
  // Maximum free-circle radii in pads[] are baked nearest-rim distances.
  // Only candidates that could affect the meniscus need an angular contour.
  vec2 dp=p-b.xy;
  float reach=max(best+.064,0.)+b.z*(i>=9?1.22:1.14)+.024;
  if(dot(dp,dp)>reach*reach)continue;
  float curl=0.;
  if(i>=9){
   float lag=i==9?.29:i==10?2.38:i==11?-1.19:i==12?-2.52:1.44;
   float g=smoothstep(-.96,.61,-cos(T+lag));
   b.z*=mix(.19,1.062,g);
   curl=sq(1.-g);
  }
  float delay=-1.63*b.x-.85*b.y+.32*j;
  vec2 drift=rot(delay)*wind;
  vec2 z=(dp-vec2(.019,.013)*drift)/b.z;
  float a=b.w+.053*sin(T+delay-.69);
  if(i>=9){
   vec2 axis=vec2(-sin(a),cos(a));
   z+=axis*(dot(axis,z)*2.8*curl);
   a+=curl*.38;
  }
  float bound=1.14*b.z+max(0.,best+.064);
  if(dot(z,z)*b.z*b.z>bound*bound)continue;
  float d=leafD(z,a,j*4.11)*b.z;
  if(i<9)mature=min(mature,d);
  else d=max(d,.0018-mature);
  second=min(second,max(best,d));
  if(d<best){best=d;R=b.z;seed=j*4.11;q=z;folded=curl;}
  if(best<-.084)break;
 }
 vec2 shadeUV=p*2.13+.09*wind+7.;
 float canopy=.59*noise(shadeUV)+.28*noise(shadeUV.yx*2.17)+.13*noise(shadeUV*4.85);
 float sun=.041+1.16*smoothstep(.33,.62,canopy+.16-.23*abs(p.y+.68*p.x));
 sun*=.76+.34*smoothstep(.34,.6,noise(p*4.7+.14*wind));
 if(uLightMode==2)sun*=.53+1.08*smoothstep(-.85,.91,p.x);
 if(uLightMode==3)sun*=.38+2.32*smoothstep(-.85,1.,p.y);
 vec3 col=vec3(0);
 if(best<px*3.){
  col=leaf(p,q,best/R,R,seed,sun);
  col*=mix(vec3(1),vec3(1.86,.49,.29),folded);
 }
 if(best>-px){
  vec3 pond=water(p,best,q,flowerPos,smoothstep(.0,.064,second-best));
  col=mix(col,pond,smoothstep(-px,px,best));
 }
 vec2 fp=(p-flowerPos)/.9;
 float wave=.011*sin(66.6*length(fp)-2.*T+fp.x*3.6);
 if(dot(fp,fp)<.525){
 float fleck=noise(p*6.24+.14*wind);
 float mottled=smoothstep(.21,.76,.48*fleck+.52*canopy+.51*fp.y-.27*fp.x);
 col=flower(col,fp,sun*(.27+1.05*mottled),best,wave);
 }
 col*=max(.32,1.14-.346*dot(uv,uv));
 col=clamp((col*(2.51*col+.03))/(col*(2.43*col+.59)+.14),0.,1.);
 col=sqrt(col+.00065);
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}
