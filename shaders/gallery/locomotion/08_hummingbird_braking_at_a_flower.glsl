#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float tau=6.2831853;
float px,t,beat,brake,hover;
vec3 sun;
float sq(float a){return a*a;}
float sat(float a){return clamp(a,0.,1.);}
float S(float a,float b,float x){return smoothstep(0.,1.,(x-a)/(b-a));}
float mask(float d){return S(px,-px,d);}
mat2 R(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
float H(vec2 p){
 uvec2 q=uvec2(ivec2(p))*uvec2(1597334677u,3812015801u);
 uint n=(q.x^q.y)*2246822519u;
 return float(n^(n>>16))*2.3283064e-10;
}
float N(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(H(i),H(i+vec2(1,0)),f.x),mix(H(i+vec2(0,1)),H(i+1.),f.x),f.y);
}
float noise(vec2 p){return N(p)-.5;}
float ellipse(vec2 p,vec2 r){return (length(p/r)-1.)*min(r.x,r.y);}
float join(float a,float b,float k){float h=max(k-abs(a-b),0.);return min(a,b)-h*h*.25/k;}
vec3 forest(vec2 p){
 vec2 q=p+vec2(6.*sin(t),4.*cos(t));
 float l=N(q*.002)+.44*noise(q*.0047)+.16*noise(q*.013);
 float warm=S(-220.,470.,p.y+.48*p.x);
 vec3 c=mix(vec3(.005,.019,.024),mix(vec3(.02,.14,.113),vec3(.52,.46,.14),warm),l*l);
 for(int i=0;i<38;i++){
 float f=float(i);
 vec2 a=vec2(H(vec2(f,1)),H(vec2(f,2)))*vec2(1350,1040)-vec2(675,520);
 float k=H(vec2(f,4));
 vec2 delta=q-a;
 float radius=28.+k*89.;
 if(dot(delta,delta)>sq(radius+59.))continue;
 float d=length(delta)-radius;
 c+=mix(vec3(.045,.093,.071),vec3(.51,.4,.2),warm)*(S(18.+k*40.,-26.,d)+.17*S(14.,0.,abs(d)))*(.04+.56*k*k)*(.16+warm);
 }
 return c;
}
// Curved, cambered vanes in a projected stroke plane
void vane(inout vec3 c,vec2 p,float len,float width,float bend,vec3 pigment,float trans,float soft){
 float x=p.x/len;
 if(x<-.03||x>1.03)return;
 float y=p.y-bend*x*(1.-x);
 float w=width*sqrt(sat(x*9.)*sat((1.-x)*3.8))*(1.-.36*x);
 float d=abs(y)-w;
 if(d>soft+2.)return;
 float u=y/max(1.,w);
 float fibre=noise(vec2(.74*(p.x-abs(y)*1.38+.018*y*y),y*.106));
 float split=S(.29,.49,fibre)*u*u;
 vec3 col=pigment*(.64+.44*x+.25*u+.42*fibre+.24*noise(p*.056));
 col+=vec3(.45,.32,.18)*trans*(.25+.7*x*x+.38*u*u)*(.8+.48*fibre);
 col+=vec3(.029,.025,.018)*(S(2.,0.,abs(y+.8))+.62*S(2.,0.,abs(d+1.)));
 c=mix(c,col,S(soft,-soft,d+split*2.)*S(1.005,.995,x)*(1.-.24*trans-.35*split));
}
void wing(inout vec3 c,vec2 p,float side){
 float farW=step(0.,side);
 float sweep=cos(beat),twist=sin(beat);
 float angle=.18+.76*sweep+.128*sin(2.*beat)+.11*brake-.34*hover+farW*(.55+.15*twist);
 vec2 q=R(-angle)*vec2(-p.x,p.y);
 float len=(444.-farW*112.)*(.65+.31*sweep*sweep+.061*twist);
 if(q.x< -54.||q.x>len+49.||abs(q.y)>196.)return;
 vec3 under=c;
 float spread=(.39+.135*twist+.034*brake);
 float wingLight=.75+.38*sweep+.25*farW+.15*twist;
 for(int i=13;i>=0;i--){
 float f=float(i)/13.;
 float a=spread*(.31-1.68*f);
 vec2 v=R(-a)*q;
 if(abs(v.y)>80.)continue;
 float L=len*(1.-.21*f*f-.51*f+.025*sin(11.*f));
 vane(c,v,L,24.+14.*f,-86.+92.*f+36.*twist,mix(vec3(.019,.016,.017),vec3(.011,.031,.034),f),wingLight*(.147+.155*farW+.29*abs(twist))*(1.-.57*f),px+1.6+abs(twist)*v.x*.036+farW*2.);
 }
 if(q.x<.6*len+26.)for(int i=0;i<8;i++){
 float f=float(i)/7.;
 vane(c,R(spread*(1.5*f-.33))*q,len*(.416-.164*f+.035*sin(f*13.)),25.,-37.,mix(vec3(.046,.062,.027),vec3(.004,.028,.021),f),.034,px+1.);
 }
 if(q.x<100.&&abs(q.y)<82.){
 float stria=noise(q*vec2(.11,.77));
 float blend=S(-5.,84.,q.x+stria*21.+noise(q*.16)*18.);
 c=mix(under*(1.-.48*blend),c,blend);
 }
}
void tail(inout vec3 c,vec2 p){
 if(dot(p,p)>78000.||p.x>35.||abs(p.y)>202.)return;
 float fan=.065+.32*brake+.078*hover+.035*sin(beat);
 for(int i=-4;i<=4;i++){
 float f=float(i)*.25;
 vec2 q=R(f*fan+.13*brake-.09)*(-p);
 vane(c,q,205.+45.*abs(f)+6.*sin(f*8.),30.,31.*f,vec3(.006,.019,.031)*(.6+abs(f)),.032,px);
 }
}
// Overlapping contour feathers with locally correlated iridescence
vec3 plumage(vec2 p,vec3 base,float scale,float flash){
 vec2 q=p/scale;
 q+=vec2(noise(q*.6),noise(q*.48+8.))*.53;
 float best=5.,seed=0.;vec2 uv=vec2(0);
 for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
 vec2 id=floor(q)+vec2(i,j);
 float h=H(id);
 vec2 a=q-id-.5-vec2(h-.5,H(id+31.)-.5)*.81;
 float r=length(a*vec2(.78,1.));
 float d=r+.46*a.x;
 if(d<best){best=d;seed=h;uv=a;}
 }
 float filament=noise(vec2(p.x*.158,p.y*1.05+uv.x*uv.y*3.));
 float barbs=noise(vec2(p.x*.083,p.y*.59+.64*abs(uv.y)));
 float e=length(uv*vec2(.84,1.))+.17*filament+.105*barbs;
 float gleam=S(.37,.88,e)*(.28+seed)*flash;
 vec3 col=mix(base,base.gbr,.18*(seed-.5));
 return col*(.43+.57*seed+.76*filament+.53*barbs+.26*e+gleam*1.56)+vec3(.049,.074,.063)*gleam*gleam;
}
float bodyD(vec2 a,vec2 p){
 float core=ellipse((a+vec2(196.,14.))*vec2(1.,1.-.00265*(a.x+191.)),vec2(177,96));
 float rump=ellipse(a+vec2(293,-24),vec2(120,47));
 return join(join(core,rump,34.),ellipse(R(.12)*(p+vec2(13.,13.)),vec2(88.,72.)),22.);
}
void bird(inout vec3 c,vec2 p,float pitch,float aim){
 vec2 a=R(-pitch)*p;
 vec2 root=R(pitch)*vec2(-159,42);
 tail(c,a+vec2(323,-23));
 wing(c,p-root-vec2(28,13),1.);
 vec2 b=R(-aim)*p;
 float x=b.x/258.;
 float y=b.y+10.+14.*x*x;
 float w=1.+11.*sat(1.-x)+6.*S(.46,.17,x);
 if(x>.14&&x<1.01){
 vec3 bill=mix(vec3(.59,.044,.009),vec3(.013,.008,.009),S(.67,.88,x+.025*noise(b*.4)));
 bill*=.32+.71*S(-w,w,y)+.4*noise(b*vec2(.09,1.));
 bill+=vec3(.54,.42,.27)*S(1.7,0.,abs(y-.67*w));
 bill*=1.-.75*S(1.3,0.,abs(y+.19*w));
 c=mix(c,bill,mask(max(abs(y)-w,b.x-258.)));
 }
 if(abs(a.y)>153.||a.x< -434.||a.x>120.){wing(c,p-root,-1.);return;}
 float d=bodyD(a,p);
 if(a.x< -180.&&a.x> -330.&&a.y< -59.){
 vec2 paw=a+vec2(260,89);
 for(int i=0;i<4;i++){
 float f=float(i);vec2 l=R(.18*f)*(paw-vec2(-6.*f,4.*f));
 float dist=abs(length(l)-10.-f*1.8);
 c=mix(c,vec3(.012,.009,.007)+vec3(.091)*S(1.,0.,abs(dist-1.))*S(0.,-12.,l.y),mask(max(dist-(2.1+.08*l.x),l.y-12.-l.x*.5)));
 }
 }
 if(d<10.){
 float fuzz=noise(a*vec2(.078,.83))*3.6+noise(a*.23)*3.;
 vec2 g=vec2(bodyD(a+R(-pitch)*vec2(2,0),p+vec2(2,0)),bodyD(a+R(-pitch)*vec2(0,2),p+vec2(0,2)))-d;
 float z=sqrt(sat(-d/54.));
 vec3 n=normalize(vec3(g*.5*(1.-.71*z),z+.01));
 float lum=sat(dot(n,sun));
 float rim=exp(-.12*abs(d))*sat(dot(n.xy,vec2(.6,1.)));
 float mott=noise(a*.086)+.55*noise(a*.31);
 float blue=S(-18.,-47.,b.y-.13*b.x+12.*mott)*S(-159.,-79.,b.x+.32*b.y+17.*mott);
 float face=S(55.,24.,abs(b.y+7.+.12*b.x+9.*mott))*S(-106.,-26.,b.x);
 vec3 base=mix(vec3(.006,.126,.046),vec3(.111,.184,.014),S(-33.,82.,a.y+43.*mott));
 base=mix(base,vec3(.007,.022,.021),face);
 base=mix(base,mix(vec3(.005,.034,.24),vec3(.002,.145,.39),S(-160.,-54.,a.x+52.*mott)),blue);
 base+=vec3(.42,.39,.29)*S(14.,4.,length((b+vec2(39,10))*vec2(.58,1.))+8.*mott);
 float flash=S(.25,.84,lum+.33*mott+.29*blue);
 vec2 path=vec2(a.x,a.y+.00085*sq(a.x+100.));
 vec3 col=plumage(path,base,mix(5.4,10.,S(-30.,-254.,a.x)),flash);
 col*=.23+1.29*lum+.21*mott+.29*blue;
 float ao=ellipse(R(.14)*(a-vec2(-173.,63.)),vec2(71.,48.));
 col*=1.-.73*S(36.,-24.,ao);
 col+=vec3(.14,.184,.098)*S(24.,-5.,abs(a.y-65.)+19.*mott)*S(-164.,-315.,a.x)*(.65+noise(a*vec2(.09,.77)));
 col+=vec3(1.15,.77,.32)*rim*(.8+.15*fuzz);
 c=mix(c,col,mask(d+fuzz));
 vec2 e=b*vec2(1.,1.09);
 float gape=S(23.,49.,b.x)*S(105.,83.,b.x)*mask(abs(y)-min(w,.25*(b.x-18.)));
 c=mix(c,(vec3(.37,.024,.007)*(.4+.52*S(-w,w,y)+.28*noise(b*vec2(.14,.8)))+vec3(.33,.18,.14)*S(1.6,0.,abs(y-.67*w)))*(1.-.85*S(1.3,0.,abs(y+.19*w))),gape);
 c*=1.-.84*mask(ellipse(vec2(b.x-55.,y-3.),vec2(5.2,1.45)));
 float r=length(e)+noise(e*.67);
 vec3 eye=vec3(.012,.007,.004)+vec3(.064,.032,.011)*S(9.,13.,r);
 eye+=vec3(.09,.133,.15)*S(-1.,11.,e.y)*S(14.,9.,r);
 eye+=vec3(2.)*S(3.,1.,length(e-vec2(4,6)))+vec3(.4)*S(1.6,0.,length(e-vec2(0,7)));
 eye+=vec3(.27,.23,.15)*S(2.,0.,abs(r-15.))*(.5+.5*sin(.3*e.y));
 c=mix(c,eye,mask(r-16.));
 }
 wing(c,p-root,-1.);
}
void petal(inout vec3 c,vec2 p,float l,float w,float k,float light){
 float x=p.x/l;
 if(x<-.05||x>1.04)return;
 float y=p.y-k*x*x+5.*sin(x*8.+w)+3.*sin(x*17.);
 float h=w*(.54+.53*x)*sqrt(sat((1.-x)*3.5)*sat(x*6.));
 float u=y/max(h,1.);
 float d=max(abs(y)-h+4.*noise(p*.084)+2.*sin(.18*p.y),max(-p.x,p.x-l));
 if(d>5.)return;
 float vein=noise(vec2(x*4.,u*12.))+.52*noise(vec2(x*17.,u*51.));
 float g=.49+.19*sin(5.*u+3.*x)+.17*u+.38*vein+.16*noise(p*.53)+.26*noise(p*.049)+.06*sin(11.*u+4.*x);
 vec3 col=mix(vec3(.092,.002,.008),vec3(1.24,.045,.023),sat(g))*light;
 float papilla=H(floor(p*1.5));
 col*=.87+.24*papilla;
 col+=vec3(.74,.38,.23)*S(.94,1.,papilla)*g*g*S(.4,.9,x);
 col+=vec3(1.,.39,.074)*light*(.21*S(4.,0.,abs(d))+.27*x*x*sat(g));
 c=mix(c,col,mask(d+vein*3.));
}
void flower(inout vec3 c,vec2 p,bool front){
 if(p.x< -189.||p.y>202.||(front&&p.y< -191.))return;
 if(!front){
 vec2 q=p-vec2(266,0);
 q.x+=.97*q.y+.00088*q.y*q.y;
 // A second, defocused plane of foliage
 vec2 leaf=R(.62)*(p-vec2(272,-281));
 float ly=leaf.y-46.*sq(leaf.x/228.);
 float ld=ellipse(vec2(leaf.x,ly),vec2(203.,63.));
 float fl=.4+.5*S(-14.,15.,ly)+.27*noise(vec2((leaf.x-abs(ly)*1.3)*.062,ly*.009));
 c=mix(c,vec3(.031,.113,.037)*fl+vec3(.036,.066,.019)*S(15.,0.,abs(ly)),S(19.,-19.,ld));
 
 c=mix(c,vec3(.055,.088,.012)*(.66+.036*q.x+.28*noise(q*vec2(.23,.028))),S(5.,-5.,max(abs(q.x)-12.,q.y)));
 
 vec2 bud=R(.31)*(p-vec2(253,-8));
 float calyx=ellipse(bud,vec2(39.,32.))+noise(bud*.18)*3.;
 c=mix(c,vec3(.12,.126,.016)*(.71+.023*bud.y+.39*noise(bud*vec2(.055,.32))),mask(calyx));
 if(p.y< -191.)return;
 petal(c,R(-1.97)*(p-vec2(71,6)),165.,73.,51.,1.2);
 petal(c,R(-2.73)*(p-vec2(66,29)),142.,56.,-22.,.68);
 petal(c,R(2.05)*(p-vec2(66,-7)),153.,68.,-34.,.78);
 c=mix(c,vec3(.085,.002,.002)*max(.19,.8+.66*noise(p*.082)+.011*p.y)*(.38+.62*S(23.,62.,abs(p.y))),mask(ellipse(p-vec2(37,0),vec2(53,77))));
 for(int i=0;i<5;i++){
 float f=float(i);
 vec2 v=p-vec2(-76.+25.*sin(f*4.),42.+8.*f+3.*cos(f*2.));
 v.y+=.003*v.x*v.x+.09*v.x*sin(f);
 c=mix(c,vec3(.95,.37,.08),mask(max(abs(v.y)-1.4,abs(v.x-81.)-81.)));
 c=mix(c,vec3(1.45,.74,.083)*(.85+noise(p*.76)),mask(ellipse(R(.53*f)*v,vec2(8,3.2))));
 }
 }else{
 float x=sat((p.x-37.)/240.);
 float h=31.+58.*sq(1.-x)+6.*sin(7.*x);
 float u=(p.y+17.*sin(3.14*x))/h;
 float ridge=noise(vec2(x*5.,u*16.))+.4*noise(vec2(x*16.,u*64.));
 float m=sqrt(sat(1.-u*u));
 float lit=sat(.39+.54*u+.23*m+.24*ridge+.12*noise(p*.44)+.09*sin(u*18.+x*6.));
 vec3 tube=mix(vec3(.049,.001,.007),vec3(1.65,.067,.017),lit*lit);
 tube+=vec3(.54,.18,.024)*S(.87,1.,u);
 tube*=S(-.15,.34,x)*S(1.15,.86,x);
 c=mix(c,tube,mask(max((abs(u)-1.)*h+ridge*2.,max(p.x-255.+23.*u*u,56.-p.x-21.*u*u))));
 
 petal(c,R(2.24)*(p-vec2(112,25)),186.,73.,44.,.96);
 petal(c,R(-1.94)*(p-vec2(110,-34)),166.,71.,-49.,1.13);
 }
}
void main(){
 t=tau*fract(uTime/3.);
 beat=11.*(t-.4*tau)+.22+.43*sin(2.*t+1.24)+uOpen*(1.65+.25*sin(4.*t));
 hover=mix(S(-.53,.65,cos(t-3.31)),1.,uOpen);
 brake=exp(7.*(cos(t-2.17)-1.))*(1.-uOpen);
 vec2 eye=vec2(28.,88.)+vec2(-119.,-62.)*(1.-hover)+vec2(7.*sin(3.*t),9.*cos(2.*t)+2.*sin(beat));
 float pitch=.4+.39*hover+.187*brake;
 float aim=-.115+.26*(1.-hover)+.024*sin(3.*t);
 float zoom=uCamMode==1?2.5:.89;
 px=1200./uResolution.x/zoom;
 vec2 p=(gl_FragCoord.xy-.5*uResolution)*px+(zoom>1.?eye+vec2(-9,-49):vec2(0));
 sun=normalize(uLightMode==2?vec3(1.,.21,.06):uLightMode==3?vec3(.56,.76,-.8):vec3(.58,.82,.48));
 vec3 c=forest(p);
 vec2 flowerUV=R(.37)*(p-vec2(204.+hover*(5.+1.4*sin(beat-.7))+3.*sin(t),45.+4.*cos(2.*t)+1.3*hover*sin(beat-1.)));
 flower(c,flowerUV,false);
 bird(c,p-eye,pitch,aim);
 flower(c,flowerUV,true);
 c*=1.-.41*dot(p/vec2(720.,580.),p/vec2(720.,580.));
 c=max(c,vec3(.002));
 c=sqrt(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.));
 c+=(H(gl_FragCoord.xy)-.5)*.023;
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
