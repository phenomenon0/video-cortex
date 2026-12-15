#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uOpen;
uniform int uLightMode, uCamMode;
out vec4 fragColor;
const float TAU=6.2831853;
// 907 | Counterflow. World length units are shared by the two lenses.
float aa,t,blur,spreadRate,canopy;
vec3 L;
float sq(float x){return x*x;}
float ss(float a,float b,float x){return smoothstep(a,b,x);}
float hash(vec2 p){
 vec3 q=fract(p.xyx*vec3(.1031,.103,.0973));
 q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
 vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
vec2 cell(vec2 p){
 vec2 best=vec2(8.);
 for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
 vec2 k=vec2(i,j),id=floor(p)+k;
 vec3 h=fract(id.xyx*vec3(.1031,.103,.0973));
 h+=dot(h,h.yzx+33.33);
 vec2 d=k-fract(p)+.1+.8*fract((h.xx+h.yz)*h.zy);
 float r=dot(d,d);
 best=vec2(min(best.x,r),min(best.y,max(best.x,r)));
 }
 return sqrt(best);
}
float ridge(float d,float w){return exp2(-sq(d/w));}
float spec(vec3 N,float power){
 return pow(max(0.,dot(N,normalize(L+vec3(0,0,1)))),power);
}
vec3 leaf(vec2 p){
 vec2 q=mat2(.86,-.51,.51,.86)*p;
 float n=noise2(q*.53),m=noise2(q*2.3),fine=noise2(q*37.);
 q.y+=.25*sin(q.x*.6)+.14*n;
 float stem=q.y+4.2;
 float fork=q.x-abs(stem)*(.49+.04*abs(stem))+.42*n+.05*m+.57*sin(.66*q.x+.41*n);
 float side=abs(fract(fork*.209+.32)-.5)*4.78;
 vec2 c=cell(q*vec2(1.35,1.85)+.32*m+.13*n+.031*fine);
 float veins=(1.-blur*.9)*ridge(c.y-c.x,.067)*.043+ridge(side,.089+blur*.17)*.124+ridge(side,.21)*.105+ridge(stem,.25)*.29;
 float h=veins+.042*m+.006*fine+.08*n;
 vec3 N=normalize(vec3(-dFdx(h),-dFdy(h),aa));
 float field=noise2(p*.24+2.)*.68+n*.32;
 float sun=.19+1.1*ss(.24,.76,field);
 sun+=.36*ridge(p.y+.23*p.x,2.55);
 canopy=.37+.69*sun;
 vec3 a=mix(vec3(.008,.053,.047),vec3(.27,.39,.047),clamp(field*1.6-.54+.25*(m-.5)+veins,0.,1.));
 a*=sun*(.47+.69*max(dot(N,L),0.)+.34*fine-.14*c.x);
 a+=veins*vec3(.31,.37,.092)*sun+spec(N,32.)*.063*vec3(.7,.92,1.);
 return mix(a,vec3(.009,.054,.047)*sun,blur*.81);
}
float segment(vec2 p, vec2 a,vec2 b,float r,float s){
 vec2 v=b-a;
 float f=clamp(dot(p-a,v)/dot(v,v),0.,1.);
 return length(p-a-v*f)-mix(r,s,f);
}
float mask(float d){return 1.-ss(-aa*.63,aa*.63,d);}
// Worker silhouette as a sequence of variable cross-sections.
void carapace(inout vec3 col,vec2 p,vec3 light,float id,float sway,float seek){
 if(abs(p.y)>.28+aa || p.x<-.87-aa || p.x>.76+aa)return;
 float x=p.x,y=p.y;
 float edge,groove=0.,rough=1.;
 vec3 dye,N;
 float grit=noise2(p*vec2(88.,132.)+id*46.);
 if(x<-.242){
   // Tapered gaster with telescoping tergites.
   y-=(x+.22)*sway;
   float u=(x+.527)/(.294+.017*id);
   float row=fract(2.91*u-.61*u*u+.37*sq(y/.202)+.17);
   float seam=ridge(row-.106,.075);
   float v=y/((.194+.021*id)*(.97+.19*u-.051*seam));
   edge=(length(vec2(u,v))-1.)*.216;
   N=vec3(.67*u-.2*v*v+.23*ridge(row-.195,.101),v,sqrt(max(.001,1.-u*u-v*v)));
   dye=mix(vec3(.008,.005,.004),vec3(.041,.014,.004),u*.39+.49);
   dye+=vec3(.058,.033,.011)*ridge(row-.205,.049);
   groove=.63*seam;
   rough=.71;
 }else if(x<.261){
   // Petiolar scale, propodeum, saddle, pronotum and neck.
   float w=.033+.037*ridge(x+.181,.016)+.048*ridge(x+.089,.045)
      +.041*ridge(x-.018,.053)+.096*ridge(x-.139,.084)-.022*ridge(x-.228,.024);
   float v=y/w;
   edge=abs(y)-w;
   N=vec3(.41*sin(43.*(x-.126)),v,sqrt(max(.004,1.-v*v)));
   groove=.54*ridge(x-.063+.014*v*v,.011)+.32*ridge(x+.026,.009);
   dye=mix(vec3(.235,.043,.006),vec3(.027,.006,.002),
        .86*ridge(x-.087,.059+.04*id)*ridge(y,.041+.053*id));
   dye*=.36+.64*ss(-.172,-.084,x);
 }else{
   // Broad occiput and converging cheeks.
   y-=(x-.25)*seek;
   float u=(x-.447)/.193;
   float v=y/((.151+.026*id)*(1.-.175*u));
   edge=(sqrt(sqrt(sq(u*u)+sq(v*v)+.59*sq(u*v)))-1.)*.17;
   N=vec3(.83*u*u*u,v*v*v,.64-.29*(u*u+v*v));
   dye=mix(vec3(.187,.031,.004),vec3(.013,.006,.003),
      1.-ss(-.52,.55,u+.59*v*v+.24*grit-.22*id));
   groove=.55*ridge(u-.57+.18*v*v,.062);
   vec2 eye=vec2((x-.411)/.041,(abs(y)-.15-.016*id)/.027);
   if(length(eye)<1.){
     dye=vec3(.005,.003,.002);
     N=vec3(eye.x,sign(y)*eye.y,sqrt(max(0.,1.-dot(eye,eye))));
     edge=min(edge,(length(eye)-1.)*.027);
     rough=.29;
   }
   float jaw=segment(vec2(x,abs(y)),vec2(.574,.082),vec2(.682,.01),.042,.011);
   if(jaw<edge){
      edge=jaw;dye=vec3(.041,.008,.002);N=vec3(.35,sign(y)*.46,.8);
   }
 }
 if(edge>aa)return;
 N=normalize(N+vec3(.13,-.12,.05)*(grit-.5));
 float b=max(0.,dot(N,normalize(light+vec3(0,0,1))));
 vec3 coat=dye*(.19+1.17*max(0.,dot(N,light))+.46*sq(1.-N.z));
 float hair=noise2(p*vec2(52.,130.)+id*31.);
 coat+=vec3(.63,.76,.91)*(.124*pow(b,15.)+.39*pow(b,116.))*(.55+.52*grit);
 coat+=vec3(.23,.27,.29)*rough*(.19+hair)*sq(1.-N.z)*max(0.,dot(N.xy,light.xy));
 coat+=vec3(.058,.046,.032)*ss(.68,.99,hair)*(.29+.68*N.z);
 col=mix(col,coat*canopy*(1.-groove)*(.79+.41*grit),mask(edge));
}
void ant(inout vec3 col,vec2 p,vec3 light,float id,float cycle,float stride,float turn){
 float bob=sin(TAU*cycle);
 float sweep=sin(TAU*(t*5.+id));
 float seek=.158*sweep+.086*turn;
 float sway=.067*bob-.095*turn;
 p.y-=.016*bob;
 vec2 sh=p+light.xy*(.22+.022*cos(TAU*cycle*2.));
 float occlusion=ridge(sh.x+.49,.327)*ridge(sh.y+.23*sway,.219)
   +ridge(sh.x-.437,.218)*ridge(sh.y-.21*seek,.195)
   +.65*ridge(sh.x-.023,.285)*ridge(sh.y,.136);
 col*=1.-min(.91,.91*occlusion+.19*ridge(p.x,.6)*ridge(p.y,.254));
 float side=p.y>0.?1.:-1.;
 vec2 v=vec2(p.x,abs(p.y)),l=light.xy*vec2(1,side);
 float leg=10.,shade=10.,gloss=0.;
 // Linear stance and raised return, alternating support tripods.
 for(int j=-1;j<=1;j++){
   float f=float(j);
   float phase=fract(cycle+(side*(j==0?-1.:1.)>0.?0.:.5)+.022*f);
   float swing=ss(.55,1.,phase);
   float walk=(.275-phase+swing)*stride*(1.-.23*side*turn);
   float lift=4.*swing*(1.-swing);
   vec2 coxa=vec2(.038+.112*f,.051);
   vec2 foot=vec2(.718*f-.058+.055*min(f,0.)+walk,.74-.229*abs(f)+.07*id);
   vec2 pad=foot-vec2(.15*f-.031,.092-.041*abs(f));
   vec2 knee=mix(coxa,pad,.43)+vec2(.111*f-.081,.102+.079*lift+.132*max(0.,-f));
   knee.x-=.17*walk;
   if(v.x<min(coxa.x,min(knee.x,foot.x))-.29 || v.x>max(coxa.x,max(knee.x,foot.x))+.29)continue;
   vec2 femur=knee-coxa;
   float along=clamp(dot(v-coxa,femur)/dot(femur,femur),0.,1.);
   vec2 offset=v-coxa-femur*along;
   float thigh=length(offset)-(.016+.042*along*(1.-along));
   float d=min(thigh,segment(v,knee,pad,.018,.011));
   d=min(d,length(v-knee)-.023);
   if(d<leg){
      vec2 tangent=normalize(femur);
      float sheen=dot(vec2(-tangent.y,tangent.x),offset-.015*l);
      gloss=(.51+.45*along)*ridge(sheen,.008)*(.3+.7*ss(-.004,.012,-thigh));
   }
   vec2 toe=foot+vec2(.051*f-.023,.024-.009*lift);
   leg=min(leg,min(d,min(segment(v,pad,foot,.014,.007),segment(v,foot,toe,.009,.005))));
   vec2 a=coxa-.134*l,b=knee-(.24+.074*lift)*l,c=pad-(.041+.123*lift)*l;
   shade=min(shade,min(segment(v,a,b,.038,.034),min(segment(v,b,c,.03,.017),segment(v,c,foot-.124*lift*l,.017,.011))));
 }
 if(p.x>.41 && v.y<.56){
   // Scape, elbow and probing funiculus.
   float feel=sin(TAU*(t*7.+id*.83)+side*2.);
   vec2 root=vec2(.556,.069+.306*seek*side);
   vec2 elbow=root+vec2(.16+.067*feel,.29-.034*feel);
   vec2 wrist=elbow+vec2(.189,-.06+.066*sweep*side);
   vec2 tip=wrist+vec2(.171,-.083+.058*feel);
   leg=min(leg,min(segment(v,root,elbow,.016,.012),min(segment(v,elbow,wrist,.011,.009),segment(v,wrist,tip,.009,.017))));
   shade=min(shade,min(segment(v,root-.15*l,elbow-.104*l,.015,.011),segment(v,elbow-.104*l,tip-.034*l,.011,.014)));
 }
 col*=1.-.69*(1.-ss(-.022,.044,shade));
 col=mix(col,canopy*(vec3(.027,.006,.002)+vec3(.143,.067,.037)*gloss+vec3(.014,.005,.001)*ridge(leg+.017,.009)),mask(leg));
 carapace(col,p,light,id,sway,seek);
}
float route(float x,float s,float amount){
 return s*(.85+2.05*amount*(1.-ss(.32,4.95,abs(x))))+.22*sin(1.17*x+.6*s);
}
void stream(inout vec3 col,vec2 p,float s,float amount){
 // At most two adjacent walkers can reach this fragment.
 if(p.y*s<-.9 || p.y*s>2.59+2.05*amount)return;
 float u=p.x/2.13-s*t*6.+s*.19;
 for(int j=0;j<2;j++){
 float index=floor(u)+float(j);
 if(abs(index-u)>.905)continue;
 float id=hash(vec2(mod(index,6.),s));
 float x=(index+s*t*6.-s*.19)*2.13+.59*(id-.5)+.11*sin(TAU*(t*3.+id));
 float response=amount+.57*(id-.5)*amount*(1.-amount);
 float y=route(x,s,response)+.177*sin(x*2.+id*39.);
 vec2 v=p-vec2(x,y);
 if(abs(v.x)>1.51 || abs(v.y)>1.51 || dot(v,v)>2.28)continue;
 // Differentiate both forward travel and lateral displacement.
 float a=clamp((abs(x)-.32)/4.63,0.,1.);
 float slope=.2574*cos(1.17*x+.6*s)+.354*cos(x*2.+id*39.)
   -s*sign(x)*2.6566*response*a*(1.-a)
   +2.05*spreadRate*(1.+.57*(id-.5)*(1.-2.*amount))*(1.-a*a*(3.-2.*a))/(12.78+s*2.07345*cos(TAU*(t*3.+id)));
 vec2 dir=s*normalize(vec2(1.,slope));
 mat2 R=mat2(dir,vec2(-dir.y,dir.x));
 float size=.81+.32*id;
 float cycles=22.-floor(5.*id);
 float cycle=t*cycles+id+.11*sin(TAU*(t*3.+id))*s*cycles/12.78;
 float turn=clamp(-s*.75*cos(1.17*x+.6*s)-.52*sin(x*2.+id*39.),-1.,1.);
 vec2 local=v*R/size;
 if(abs(local.y)>.89 || abs(local.x)>1.31)continue;
 ant(col,local,vec3(L.xy*R,L.z),id,cycle,12.78*min(1.4,sqrt(1.+slope*slope))/(cycles*size),turn);
 }
}
void stone(inout vec3 col,vec2 p,float lift){
 vec2 shadow=p+L.xy*(.79+lift*.62);
 col*=1.-.79*(1.-ss(1.31-lift*.19,2.24+lift*.29,length(shadow)))/(1.+lift*.22);
 col*=1.-.62*(1.-ss(1.32,2.4,length(p)))*exp(-lift*5.);
 vec2 v=p-vec2(.25,1.)*lift;
 if(length(v)>2.5)return;
 float n=noise2(v*3.),f=noise2(v*19.),g=noise2(v*53.);
 float mineral=noise2(vec2(v.x*4.,(v.y-.41*v.x)*13.)+1.6*n);
 float h=5.;
 for(int i=0;i<10;i++){
 float a=float(i)*2.4;
 vec2 axis=vec2(cos(a),sin(a));
 h=min(h,(1.49+.33*hash(axis)-dot(v,axis))*(.74+1.8*hash(axis+2.)));
 }
 h=min(h,1.32+v.x*.13-v.y*.14+.12*noise2(v*2.))+.27*(n-.5)+.044*(f-.5)+.011*g+.05*mineral;
 vec3 N=normalize(vec3(-dFdx(h),-dFdy(h),aa));
 vec3 dye=mix(vec3(.041,.041,.052),vec3(.195,.151,.103),n*n);
 dye+=vec3(.17,.135,.074)*ss(.58,.89,mineral)*ss(.2,.73,g);
 vec3 rock=dye*(.3+max(0.,dot(N,L)))*(f+.25+g*.5)+spec(N,49.)*(.061+.46*ss(.47,.89,g));
 col=mix(col,rock*(.89+.14*canopy),1.-ss(-aa-.066*lift,aa+.066*lift,-h));
}
void dew(inout vec3 col,vec2 p){
 vec2 id=floor(p/2.4);
 float seed=hash(id+3.);
 if(seed<.39)return;
 vec2 q=p-2.4*(id+.31+.38*vec2(hash(id),hash(id+12.)));
 if(abs(p.y-q.y)<3.75)return;
 float r=.052+.46*pow(seed,8.);
 float d=length(q)/r;
 if(d>1.77)return;
 vec2 v=q/r;
 vec2 l=normalize(L.xy);
 float h=dot(v,l);
 col*=1.-.63*ridge(length(v+l*.42),.852);
 vec3 N=vec3(v,sqrt(max(0.,1.-d*d)));
 vec3 water=col*(1.24-.73*h)+vec3(.38,.48,.21)*ridge(h+.65,.21);
 water+=vec3(.89,.98,1.)*(spec(N,32.)*.56+spec(N,140.)*3.+ridge(d-.93,.07)*.15);
 col=mix(col,water,mask((d-1.)*r));
}
float splitAt(float phase){
 return ss(.077,.287,phase)*(1.-ss(.768,.992,phase));
}
void main(){
 t=fract(uTime/3.);
 float scale=uCamMode==1?5.12:12.8;
 aa=scale/uResolution.y;
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec2 p=mat2(.944,-.33,.33,.944)*uv*scale;
 if(uCamMode==1)p+=vec2(-2.73,1.83);
 L=normalize(uLightMode==2?vec3(1.,.23,.16):uLightMode==3?vec3(-.1,1.,.23):vec3(-.6,.74,.83));
 float amount=uOpen>0.?uOpen:splitAt(t);
 spreadRate=uOpen>0.?0.:(splitAt(t+.008)-splitAt(t-.008))*62.5;
 float down=uOpen>0.?uOpen:ss(.135,.285,t)*(1.-ss(.764,.91,t));
 // A damped local deflection follows the impact.
 float age=max(0.,t-.285);
 float ripple=uOpen>0.?0.:.048*sin(72.*age)*exp(-22.*age)*(1.-ss(.55,.72,t));
 p*=1.+(.033*down+ripple)*ridge(length(p),3.3);
 blur=ss(2.95,6.7,abs(p.y));
 vec3 col=leaf(p);
 dew(col,p);
 stream(col,p,1.,amount);stream(col,p,-1.,amount);
 stone(col,p,12.*(1.-down));
 col*=1.19-1.36*dot(uv,uv);
 col=clamp((col*(2.51*col+.03))/(col*(2.43*col+.59)+.14),0.,1.);
 col=.025+.966*pow(col,vec3(.45455));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}

