#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
const float TAU=6.283185307;
float aa,t,a,flight,weight,rattle;
vec3 L;
mat2 turn(float x){float c=cos(x),s=sin(x);return mat2(c,s,-s,c);}
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float h(vec2 p){
 uvec2 k=floatBitsToUint(p+vec2(73.13,51.74));
 uint x=k.x*1597334677u+k.y*3812015801u;
 x=(x^(x>>16))*2246822519u;x=(x^(x>>13))*3266489917u;
 return float(x^(x>>16))*2.3283064e-10;
}
float n(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(h(i),h(i+vec2(1,0)),f.x),mix(h(i+vec2(0,1)),h(i+1.),f.x),f.y);
}
float mask(float d){return 1.-smoothstep(-aa,aa,d);}
float seg(vec2 p,vec2 b,vec2 e,out float u){
 vec2 v=e-b;u=sat(dot(p-b,v)/dot(v,v));return length(p-b-v*u);
}
float line(vec2 p,vec2 b,vec2 e){float u;return seg(p,b,e,u);}
vec3 field(vec2 p){
 p+=.025*vec2(sin(a),cos(a));
 float f=n(p*1.7)+.46*n(p*3.8)+.15*n(p*9.);
 vec3 c=mix(vec3(.005,.018,.022),vec3(.117,.19,.071),smoothstep(.34,1.49,f+.27*p.y));
 c+=vec3(.38,.267,.102)*exp(-1.9*dot(p+vec2(.92,-.93),p+vec2(.92,-.93)));
 // Defocused highlights through the canopy
 float glow=.065*(1.-smoothstep(.09,.16,length(p-vec2(-1.12,-.12))))
 +.081*(1.-smoothstep(.05,.12,length(p-vec2(-.41,.74))))
 +.055*(1.-smoothstep(.13,.24,length(p-vec2(.83,.51))))
 +.129*(1.-smoothstep(.05,.097,length(p-vec2(1.16,-.55))))
 +.039*(1.-smoothstep(.16,.235,length(p-vec2(-.87,.46))))
 +.055*(1.-smoothstep(.04,.088,length(p-vec2(.24,.82))));
 c+=vec3(1,.84,.49)*glow;
 return c;
}
void petal(inout vec3 c,vec2 p,vec2 center,vec2 size,float angle,float id,float shadow){
 vec2 q=turn(angle)*(p-center)/size;
 if(dot(q,q)>1.48)return;
 vec2 seed=vec2(id*17.,id*31.);
 float radius=length(p),theta=atan(p.x,abs(p.y+.11)+.08);
 vec2 uv=vec2(theta*12.,radius*3.)+seed;
 float warp=n(uv*.64)+.38*n(uv*2.3)+.09*n(uv*5.);
 uv.x+=warp*.65;
 float ridges=n(uv)+.52*n(uv*2.7)+.31*n(uv*6.)+.13*n(uv*14.);
 float d=length(q)-.916-.095*(ridges-.6)-.14*(n(q*3.+seed)-.5)-.025*n(q*32.);
 d*=size.y;
 if(d>aa)return;
 float fine=n(uv*vec2(37,10))+.5*n(uv*vec2(90,28));
 float fold=n(uv+vec2(.09,0))-n(uv-vec2(.09,0));
 float light=.55+.48*q.y-.24*q.x+.59*(ridges-.79)+1.45*fold+.28*warp;
 float crinkle=n(q*54.+warp)+.58*n(q*138.);
 float vein=pow(max(.01,1.-abs(fine-.77)),10.);
 light+=.14*(crinkle-.76)+.11*(fine-.75)+.049*vein;
 float base=smoothstep(.158,.304,radius+.109*(warp-.72)+.037*fine);
 float edge=exp(d*65.);
 float pleat=n(uv*vec2(3.5,1.3)+.43*crinkle);
 light+=.37*(pleat-.5)+.16*(crinkle-.8);
 if(id>2.5){
 light*=.28+.89*smoothstep(-.92,.84,q.y);
 light+=.37*edge;
 }
 light+=.25*(n(uv*vec2(17,3)+.86*crinkle)-.5);
 vec3 red=vec3(.69,.004,.012)*(.13+max(.0,light)) + vec3(.46,.039,.016)*(sq(max(light-.61,0.))+.53*edge);
 if(uLightMode==3)red+=vec3(.57,.086,.022)*(.4+edge+warp);
 if(uLightMode==2)red*=.38+1.6*abs(fold)+edge;
 vec3 col=mix(vec3(.013,.006,.013)*(.6+ridges),red,base);
 col+=vec3(.49,.114,.048)*edge*(.09+.64*sat(q.y*.75-q.x*.55));
 col+=vec3(.13,.041,.034)*sq(sat(2.9*fold+.58*pleat))*(.21+.34*crinkle);
 col*=1.-shadow*.8*exp(-7.*radius*radius);
 if(id<2.5)col*=1.-.85*shadow*exp(-6.*sq(p.x-.32)-17.*sq(p.y-.085));
 if(id>2.5)col*=1.-.67*shadow*exp(-17.*sq(p.x-.32)-58.*sq(p.y-.03));
 c=mix(c,col,mask(d));
}
void stamen(inout vec3 c,vec2 p,float side){
 if(abs(p.x)>.4||p.y<-.158||p.y>.257||p.y>.18+.078*side)return;
 for(int i=0;i<62;i++){
 float j=float(i)+side*80.;
 float x=h(vec2(j,9))*2.-1.,r=h(vec2(j,3)),z=sqrt(1.-x*x);
 vec2 b=vec2(.136*x,-.079+side*.065*z);
 vec2 e=vec2((.22+.136*r)*x,.021+.123*h(vec2(j,7))+side*.077*z-.067*abs(x));
 e.x+=.026*sin(j+a*2.)+.049*rattle*sin(14.*a+j);
 if(abs(p.x-.5*(b.x+e.x))>.046+.5*abs(e.x-b.x)||p.y>e.y+.034||p.y<b.y-.012)continue;
 float u;float d=seg(p+vec2(.016*sin(16.*p.y+j),0),b,e,u);
 c=mix(c,vec3(.012,.006,.016)+vec3(.04,.029,.034)*smoothstep(.001,.005,d),mask(d-.0038));
 vec2 q=turn(j*13.+rattle)*(p-e)/vec2(.009+.006*r,.016+.01*r);
 float k=length(q);
 if(k<1.5){
 float grit=h(floor((p-e)*740.));
 vec3 col=vec3(.009,.006,.015)+vec3(.104,.08,.099)*sq(sat(.36+q.y-q.x*.4))*(.2+grit)+vec3(.54,.3,.054)*smoothstep(.87,1.,grit);
 c=mix(c,col,mask((k-1.)*.012));
 }
 }
}
void joint(inout vec3 c,vec2 p,vec2 b,vec2 e,float r,float s,float farSide){
 float u;float d=seg(p,b,e,u);
 float w=mix(r,s,u)*(.84+.16*sin(u*3.14));
 if(d>w+.006)return;
 float f=h(floor(p*670.));
 float spec=sat(dot(p-mix(b,e,u),L.xy)/w+.22);
 vec3 col=vec3(.009,.006,.008)+vec3(.21,.137,.078)*spec*spec*(.32+f)+vec3(.039,.016,.005)*sq(cos(u*3.14));
 c=mix(c,col*(1.-.62*farSide),mask(d-w-.003*f));
}
void legs(inout vec3 c,vec2 p,float side,float bob){
 for(int i=0;i<3;i++){
 float j=float(i)-1.;
 vec2 hip=vec2(j*.086,-.089);
 vec2 knee=vec2(j*.194-.084*side+.037,-.118+.033*side+.003*j)+flight*vec2(.038,.014);
 vec2 ankle=vec2(j*.241-.135*side-.058,-.224-.067*j-bob+.044*side)+flight*vec2(.089,.03*j);
 vec2 foot=ankle+vec2(.048*j-.059,-.060+.006*j)+flight*vec2(.05,-.03);
 if(j>.5){
 vec2 delta=p-foot;
 delta.y+=.19*delta.x;
 c*=1.-.87*sat(weight)*exp(-sq(delta.x/.081)-sq(delta.y/.021));
 }
 if(j<-.5){
 knee+=vec2(.071,-.055);
 ankle+=vec2(.071,.011);
 foot+=vec2(.082,.024);
 }
 joint(c,p,hip,knee,.011,.018,side);
 joint(c,p,knee,ankle,.008,j>.5?.022:.013,side);
 if(j>.5&&side<.5){
 vec2 basket=turn(.32)*(p-mix(knee,ankle,.68));
 float grain=n(p*315.);
 float mound=length(basket/vec2(.022,.043));
 c=mix(c,vec3(.536,.206,.019)*(.32+.91*grain+7.*basket.y-8.*basket.x-4.*abs(basket.x)),mask((mound-.93-.27*grain)*.022));
 }
 joint(c,p,ankle,foot,j>.5?.016:.009,.006,side);
 vec2 toe=foot+vec2(.042*j-.009,-.011+.015*flight);
 joint(c,p,foot,toe,.006,.003,side);
 joint(c,p,toe,toe+vec2(.006,-.01),.003,.001,side);
 }
}
// Tangent comb in projected coordinates
void coat(inout vec3 c,vec2 p,vec2 size,float part){
 vec2 q=p/size;
 if(part>1.5){q.y+=.27*q.x*q.x;q.y*=1.+.14*q.x;}
 if(part<.5)q.x-=.33*q.y*q.y-.17*q.y;
 float d=length(q);
 if(d>1.24)return;
 vec2 root=q+vec2(.4*part-.46,.09);
 root+=.062*vec2(n(p*19.),n(p*26.+3.));
 float angle=atan(root.y,root.x+.000001);
 vec2 uv=vec2(angle*144.,length(root)*11.);
 float tuft=n(uv*vec2(.16,.61));
 uv.x+=1.65*tuft+1.21*n(p*63.)+.42*n(p*143.);
 float f=n(uv)+.69*n(uv*vec2(1.62,1.21)+7.)+.37*n(uv*vec2(2.87,1.8));
 float fur=.51*(f-1.)+.14*(tuft-.5);
 float edge=d-.966-fur*.212-.067*tuft-.039*(n(p*245.)-.5);
 vec3 N=normalize(vec3(q,sqrt(max(.001,1.-d*d))));
 float nl=sat(dot(N,L));
 float rim=pow(max(.001,1.-N.z),2.)*sat(dot(q,L.xy)+.17);
 float band=q.x+.19*q.y-.124*q.y*q.y+.28*fur+.11*n(p*29.);
 vec3 dye=vec3(.012,.009,.01);
 if(part>.5&&part<1.5)dye=mix(dye,vec3(.91,.43,.032),1.-smoothstep(-.36,-.16,band));
 if(part>1.5){
 dye=mix(dye,vec3(.87,.387,.024),smoothstep(-.67,-.52,band)*(1.-smoothstep(-.12,.034,band)));
 dye=mix(dye,vec3(.78,.68,.49),smoothstep(.43,.57,band));
 }
 if(part>1.5){
 float plate=fract((band-.21*fur)*2.61);
 dye*=.73+.27*smoothstep(.0,.18,plate);
 }
 vec3 col=dye*(vec3(.21,.166,.135)+nl*vec3(1.14,.94,.76))+vec3(.085,.086,.093)*nl*nl;
 col+=rim*vec3(.71,.46,.169);
 col+=vec3(.014,.009,.005)*sat(-q.y);
 col*=exp(3.1*fur)*(.58+.64*tuft);
 if(part>1.5)col*=.23+.77*smoothstep(-1.,-.41,q.x);
 if(part>.5&&part<1.5)col*=.32+.68*smoothstep(-1.,-.42,q.x+.37*q.y);
 col+=vec3(.58,.32,.046)*smoothstep(.811,1.,n(p*234.))*sat(-q.y+.17);
 c=mix(c,col,mask(edge*size.y));
}
void wing(inout vec3 c,vec2 p,float angle,float scale){
 vec2 q=turn(-angle)*p/scale;
 if(q.x<0.||q.x>.67||abs(q.y)>.14)return;
 float x=q.x/.66;
 q.y-=.023*sin(x*3.14);
 float d=length(vec2(2.*x-1.,q.y/(.036+.079*x)))-1.;
 if(d>.07)return;
 float v=min(abs(q.y-.044*x),abs(q.y+.027*x));
 v=min(v,line(q,vec2(.2,.013),vec2(.44,.093)));
 v=min(v,line(q,vec2(.25,-.01),vec2(.38,-.094)));
 v=min(v,line(q,vec2(.4,.027),vec2(.47,-.018)));
 v=min(v,line(q,vec2(.47,-.018),vec2(.6,-.055)));
 v=min(v,line(q,vec2(.51,.034),vec2(.56,.088)));
 v=min(v,line(q,vec2(.323,.0215),vec2(.347,-.0142)));
 v=min(v,line(q,vec2(.322,.0215),vec2(.3,.0397)));
 v=min(v,line(q,vec2(.47,-.018),vec2(.442,-.09)));
 v=min(v,line(q,vec2(.576,.0384),vec2(.604,-.021)));
 float vein=mask(min(v-.0017,-d*.068-.003));
 vec3 film=.154+.039*cos(vec3(0,2,4)+q.y*46.+q.x*11.);
 film+=vec3(.23,.192,.123)*exp(-sq((q.y-.011-.1*q.x)/.009));
 vec3 col=mix(c*.57+film*(.32+.47*n(q*40.)+.28*n(q*310.)),vec3(.055,.029,.017)+.22*film,vein);
 c=mix(c,col,mask(d*.069)*(1.-.51*flight));
}
void bee(inout vec3 c,vec2 p){
 float bob=.011*sin(6.*a)*weight;
 p=turn(-.29+.22*flight-.024*sin(4.*a))*p;
 p.y-=bob;
 if(abs(p.x)>.84||p.y<-.58||p.y>.85)return;
 float beating=smoothstep(.0,.124,flight);
 float flap=beating*(.276+.275*sin(a*37.));
 if(beating>.001&&p.x>-.062&&p.y>.08){
 vec2 w=p-vec2(-.048,.091);
 float az=atan(w.y,w.x);
 float arc=length(w);
 c+=vec3(.13,.116,.089)*beating*smoothstep(.01,.23,az)*(1.-smoothstep(.59,.96,az))*
 smoothstep(.05,.38,arc)*(1.-smoothstep(.43,.58,arc))*(.68+.32*cos(az*29.+a*37.));
 }
 wing(c,p-vec2(-.052,.098),.31+flap+.24*uOpen,.91-.175*beating);
 legs(c,p,1.,bob);
 coat(c,turn(.21)*(p-vec2(.312,.023)),vec2(.242,.166),2.);
 coat(c,p,vec2(.208,.199),1.);
 legs(c,p,0.,bob);
 vec2 g=turn(.16+.092*sin(5.*a))*(p-vec2(-.207,-.072));
 for(int i=0;i<2;i++){
 float j=float(i);
 vec2 b=vec2(-.086,.026),el=vec2(-.177-.06*j,.068+.063*j+.02*cos(5.*a+j));
 joint(c,g,b,el,.005,.004,j);
 vec2 tip=el+vec2(-.085,-.063+.052*sin(a*4.+j));
 vec2 mid=mix(el,tip,.59)+vec2(-.009,.006);
 joint(c,g,el,mid,.005,.005,j);
 joint(c,g,mid,tip,.005,.003,j);
 }
 joint(c,g,vec2(-.063,-.071),vec2(-.14,-.164+.113*flight),.014,.002,0.);
 coat(c,g,vec2(.119,.141),0.);
 vec2 eye=turn(.24)*(g-vec2(-.023,.023))/vec2(.049,.071);
 float d=length(eye);
 if(d<1.12){
 vec3 N=vec3(eye,sqrt(max(0.,1.-d*d)));
 float k=length(eye-vec2(-.32,.48));
 vec3 col=vec3(.005,.004,.006)+vec3(.074,.087,.095)*sat(N.y+.19)*(.3+.7*n(eye*26.));
 col+=.47*exp(-136.*k*k)+.065*exp(-7.*k*k)+.053*smoothstep(.83,1.,d)*sat(eye.y);
 c=mix(c,col,mask((d-1.)*.05));
 }
 wing(c,p-vec2(-.048,.091),.036+flap,1.-.14*beating);
}
float response(float x){
 x=max(0.,x);return 1.-(1.-smoothstep(.91,1.12,x))*exp(-6.*x)*(cos(17.*x)+.353*sin(17.*x));
}
void main(){
 t=fract(uTime/3.)*3.;a=TAU*t/3.;
 aa=1.55/uResolution.y;
 float age=mod(t+1.13,3.);
 flight=sq(sin(3.141593*min(1.,age/1.76)));
 weight=response(t-.63)-response(t-1.87);
 rattle=sin(age*33.)*exp(-4.*age)*(1.-smoothstep(1.,2.,age));
 vec2 center=vec2(-.083+.12*weight+.032*sin(a),-.222-.137*weight+.016*sin(2.*a));
 vec2 p=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
 if(uCamMode==1){p=p*.41+center+vec2(-.054,.309)+flight*vec2(.228,.331);aa*=.41;}
 L=normalize(uLightMode==3?vec3(-.4,.71,-.6):uLightMode==2?vec3(.96,.15,.11):vec3(-.62,.78,.39));
 vec3 c=field(p);
 float y=p.y-center.y;
 float root=smoothstep(-.98,center.y,p.y);
 float dx=p.x-mix(-.443,center.x,root)-.26*y*root;
 if(y<0.&&abs(dx)<.09){
 float f=n(vec2(dx*346.,p.y*19.));
 float bristle=n(vec2(dx*33.,(y-.48*abs(dx))*390.));
 c+=vec3(.36,.237,.054)*smoothstep(.83,1.,bristle)*mask(abs(dx)-.076);
 c=mix(c,vec3(.138,.226,.039)*(.09+sat(.43-dx*18.)*(.46+f))*smoothstep(.16,.47,-y),mask(abs(dx)-.04-.005*f));
 }
 vec2 q=turn(.043+.141*weight+.027*sin(a))* (p-center);
 petal(c,q+vec2(0.,.019*rattle*q.x),vec2(-.29,.197),vec2(.72,.351),.22,1.,weight);
 petal(c,q,vec2(.473,.162),vec2(.652,.342),-.31,2.,weight);
 stamen(c,q,1.);
 vec2 disc=q/vec2(.139,.091);
 float k=length(disc);
 float ray=cos(10.*atan(disc.y,disc.x+.00001));
 c=mix(c,vec3(.201,.179,.071)*max(.065,.43+.37*ray+.29*disc.y+.32*n(q*170.)),mask(.09*(k-1.+.052*ray)));
 vec2 b=vec2(.139+.012*sin(3.*a),.352)+flight*vec2(.228+.133*sin(a),.331);
 bee(c,q-b);
 stamen(c,q,-1.);
 petal(c,q,vec2(-.545,-.078),vec2(.657,.294),.266,3.,weight);
 petal(c,q,vec2(.431,-.203),vec2(.751,.237),-.178,4.,weight);
 float py=q.y-.065+1.53*age*age;
 if(age<1.14&&py>.35*age-.018&&py<1.68*age+.018&&abs(q.x+.27*age)<.214+.655*age){
 for(int i=0;i<90;i++){
 float j=float(i);
 float r=h(vec2(j,19)),s=h(vec2(j,17));
 vec2 pos=vec2((r-.5)*(.39+1.31*age)-.27*age,.065+age*(.35+1.33*s)-1.53*age*age);
 float d=length(q-pos);
 c+=vec3(.84,.48,.107)*(.56+.72*r)*mask(d-.0017-.005*h(vec2(j,8)))*smoothstep(0.,.1,age)*(1.-smoothstep(.48,1.14,age));
 }}
 c*=1.04-.29*dot(p,p);
 c=max(c,vec3(0.))+.003;
 c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
 c=pow(c,vec3(.4545))+.018*(h(gl_FragCoord.xy)-.5);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
