#version 300 es
// 994 | The surface film — Aquarius remigis
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float T=6.2831853;
const float Y=.69,Z=.724;
float px,t,grain;
mat2 R;
vec2 center,p,w,slope;
vec4 ink;
float mirror,ao;
vec2 dir(float a){return vec2(cos(a),sin(a));}
mat2 rot(float a){vec2 v=dir(a);return mat2(v,vec2(-v.y,v.x));}
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float hash(vec2 v){
 uvec2 a=uvec2(ivec2(v));uint b=a.x*1597334677u+a.y*3812015801u;
 b=(b^(b>>16))*2246822519u;b=(b^(b>>13))*3266489917u;
 return float(b^(b>>16))*2.3283064e-10;
}
float noise(vec2 v){
 vec2 i=floor(v),f=fract(v);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float stroke(float a){return tanh(2.5*sin(2.*a-4.5));}
float yaw(float a){return -.48-.51*tanh(1.65*sin(a-2.23));}
vec2 pos(float a){return vec2(.19*stroke(a)+.12*sin(a),.11*cos(a+.2));}
vec2 project(vec2 v,float h){
 vec2 q=center+R*v;return vec2(q.x,q.y*Y+h*Z);
}
vec2 oar(float a,float s){
 float b=1.32+.484*stroke(a)+s*.087*cos(a);
 return vec2(-.055,s*.095)+vec2(1,s)*(.84*dir(b)+.69*dir(b+.25));
}
vec2 foot(vec2 a,vec2 b,float pressure){
 a=center+R*a;b=center+R*b;
 vec2 d=w-a,l=b-a;
 float contact=sat(dot(d,l)/dot(l,l));
 d-=l*contact;
 pressure*=.42+.65*sqrt(4.*contact*(1.-contact));
 if(dot(d,d)>.25)return d;
 float r=length(d);
 ao*=1.-.74*pressure*bell(r/.025);
 slope+=pressure*d*(.34*exp(-r*22.)+.092*bell(r/.126))/(r+.016);
 return d;
}
void packet(vec2 origin,float age,float power){
 vec2 d=w-origin;
 float r=length(d),x=r-3.22*age;
 if(abs(x)>1.55)return;
 slope+=power*d/(r+.04)*smoothstep(0.,.06,age)*exp(-2.69*age-6.*x*x)*sin(32.*x-9.*age+6.*x*x);
}
float along(vec2 d,vec2 l){return sat(dot(d,l)/dot(l,l));}
void stick(vec2 a,float h,vec2 b,float k,float radius,float tip){
 vec2 A=project(a,h),B=project(b,k),l=B-A;
 // Cull both projected segments, including the distorted virtual image.
 vec2 M=p+slope*(h+k)*.71;
 vec2 ma=A-vec2(0,2.*Z*h),mb=B-vec2(0,2.*Z*k);
 float pad=radius*1.34+px;
 if(all(lessThan(abs(p-(A+B)*.5),abs(l)*.5+pad))){
 float f=along(p-A,l);
 vec2 v=p-A-f*l;
 float r=mix(radius,tip,f)*(1.+.32*bell(f*12.)+.21*bell((1.-f)*17.));
 float d=length(v);
 float alpha=1.-smoothstep(-px*.64,px*.64,d-r);
 if(alpha>0.){
 float n=dot(v,normalize(vec2(-l.y,l.x)))/r;
 float rim=bell((n-.53*dot(normalize(vec2(-l.y,l.x)),vec2(-.66,.75)))*4.);
 float band=bell((f-.92)*37.)+.65*bell((f-.075)*22.);
 vec3 c=vec3(.019,.011,.008)+vec3(.17,.072,.021)*(band+.16+.28*grain)+rim*vec3(.72,.58,.37)*(.36+grain*.47);
 c*=.56+.23*cos(f*7.);
 c+=vec3(.32,.21,.094)*bell((f-.987)*63.)*bell(n*2.);
 ink=mix(ink,vec4(c,1.),alpha);
 }
 }
 l=mb-ma;
 if(any(greaterThan(abs(M-(ma+mb)*.5),abs(l)*.5+radius+.005+.06*max(h,k))))return;
 A=ma;
 vec2 q=M-A;
 float g=along(q,l);
 float blur=.005+.06*mix(h,k,g);
 mirror=max(mirror,sat((mix(radius,tip,g)+blur-length(q-l*g))/(blur*1.6)));
}
void leg(float s,int id,bool water){
 vec2 S=vec2(1,s);
 float a=t+.036*s,load=1.,lift=0.;
 vec2 root,joint,heel,end;
 float h=.17+.022*sin(t*4.);
 if(id==0){
 root=S*vec2(.36,.067);
 joint=S*vec2(.59,.194+.023*sin(3.*a));
 heel=S*vec2(.676,.134+.048*cos(2.*a));
 end=heel+S*vec2(.087,-.033);load=.56;
 }else if(id==1){
 root=S*vec2(-.055,.095);
 float b=1.32+.484*stroke(a)+s*.087*cos(a);
 joint=root+S*.84*dir(b);
 heel=oar(a,s);
 end=heel+S*.347*dir(b+.38);
 lift=.16*smoothstep(.08,.96,-cos(2.*a-4.5));
 load=(1.-smoothstep(.0,.045,lift))*(.81+.36*max(0.,cos(2.*a-4.5)));
 h=.25+lift*.55;
 }else{
 root=S*vec2(-.204,.077);
 float b=2.53+.092*sin(a+.7)+s*.08*cos(a);
 joint=root+S*.815*dir(b);
 heel=joint+S*.63*dir(b+.285);
 end=heel+S*.32*dir(b+.34);load=.84+.12*sin(2.*a);
 }
 if(water){
 foot(heel,end,load);
 if(id==2){
 float dt=mod(t-2.13+.082*s,T*.5);
 float u=t-dt;
 float angle=2.53+.092*sin(u+.036*s+.7)+s*.08*cos(u+.036*s);
 packet(pos(u)+rot(yaw(u))*(root+S*(.815*dir(angle)+.74*dir(angle+.285))),dt,.085);
 }
 if(id==1){
 float age=mod(t-2.23-.06*s,T*.5);
 float past=t-age;
 packet(pos(past)+rot(yaw(past))*oar(past+.036*s,s),age,.211);
 }
 return;
 }
 stick(root,.115+.017*sin(4.*t),joint,h,id==0?.022:.017,.0105);
 stick(joint,h,heel,lift,.011,.0055);
 stick(heel,lift,end,lift,.0065,.002);
}
void body(){
 vec2 q=(p-vec2(center.x,Y*center.y+Z*(.142+.017*sin(4.*t))))/vec2(1,Y)*R;
 q.y*=.87;
 vec2 m=(p-vec2(center.x,Y*center.y-Z*(.142+.017*sin(4.*t)))+slope*.32)/vec2(1,Y)*R;
 vec2 torso=vec2(m.x-clamp(m.x,-.47,.469),m.y);
 float width=.145-.113*abs(m.x);
 mirror=max(mirror,.95*(1.-smoothstep(width-.023,width+.067,length(torso))));
 ao*=1.-.51*bell(length(((w-center)*R)/vec2(.59,.21)));
 if(abs(q.x)>.72||abs(q.y)>.18)return;
 float x=q.x,y=abs(q.y);
 float abdomen=.086*sqrt(sat(1.-sq((x+.245)/.423)))*(1.+.042*sin(76.*x));
 float chest=.126*sqrt(sat(1.-sq((x-.023)/.269)));
 float shield=.093*sqrt(sat(1.-sq((x-.228)/.235)))*(1.-1.67*(x-.23));
 float head=.064*sqrt(sat(1.-sq((x-.503)/.083)));
 float r=max(max(abdomen,chest),max(shield,head));
 r*=1.-.114*bell((x-.421)*56.)-.068*bell((x+.199)*29.);
 r+=.0016*(noise(q*290.)-.5);
 float eye=length((vec2(x,y)-vec2(.472,.052))/vec2(.039,.032));
 if(r==0.&&eye>1.2)return;
 float n=q.y/max(.001,r);
 float z=sqrt(sat(1.-n*n));
 float seg=fract(12.*x+.26*z);
 
 float groove=x<-.15?1.-.72*bell((seg-.1)*9.):1.-.8*bell((y-shield)/.007);
 float fibre=noise(q*vec2(91,390));
 vec3 c=vec3(.075,.035,.017)*(.23+z*.73+grain*.44)*groove;
 c+=vec3(.32,.28,.21)*bell((n-.58)*3.)*(.17+fibre*.65)*groove;
 c+=vec3(.81,.57,.26)*bell((abs(n)-.86)*13.)*(.12+.47*fibre);
 c+=vec3(.24,.34,.38)*bell((n+.51)*5.)*.32*fibre;
 c+=vec3(.9,.86,.72)*bell((n-.35)*8.)*bell((x-.25)/.089);
 // Pronotal lip, lateral silver setae and overlapping abdominal tergites
 float edge=abs(y-shield);
 if(x>.005&&x<.46){
 c*=1.-.76*bell((edge-.005)*110.);
 c+=vec3(.32,.196,.066)*bell(edge*255.);
 c*=1.-.72*bell((x-.411-.028*z)*106.);
 }
 if(x<-.14){
 c*=.55+.43*smoothstep(.05,.37,seg);
 c+=vec3(.28,.18,.08)*bell((seg-.18)*15.)*(.16+z*.45);
 }
 float hair=noise(vec2(x*68.+y*33.,y*514.+12.*x*x));
 c*=.394+.29*grain+.42*hair;
 c+=vec3(.23,.183,.108)*smoothstep(.69,.91,hair)*bell((n-.27)*2.4);
 c*=1.-.37*bell(q.y*190.)*smoothstep(-.03,.1,x);
 c+=vec3(.22,.17,.097)*bell((q.y-.005)*311.)*bell((x-.18)*6.);
 
 c+=vec3(.16,.22,.25)*bell((n+.73)*10.)*fibre;
 c*=1.-.71*bell((x+.116-.05*z)*69.);
 c+=vec3(.87,.64,.35)*bell((x-.102)*40.)*bell((n-.47)*9.);
 
 ink=mix(ink,vec4(c,1.),(1.-smoothstep(-px,px,y-r))*step(.001,r));
 vec2 uv=(vec2(x,y)-vec2(.472,.052))/vec2(.039,.032);
 vec3 e=vec3(.01,.009,.008)+vec3(.12,.148,.15)*bell(length(uv-vec2(-.21,.52*sign(q.y)))*1.82)+vec3(.096,.046,.011)*bell((eye-.88)*9.)+vec3(1.7)*bell(length(uv-vec2(-.31,.47*sign(q.y)))*5.);
 ink=mix(ink,vec4(e,1.),1.-smoothstep(.88,1.08,eye));
}
vec3 pool(){
 vec2 b=w+dir(t)*.045;
 float n=noise(b*.9)+.46*noise(b*2.2)+.2*noise(b*5.);
 vec2 g=slope+vec2(sin(b.x*3.+n*4.),cos(b.y*4.+b.x+n*4.))*.022;
 vec2 uv=w+g*5.5;
 float tree=noise(uv*1.14)+.42*noise(uv*2.55)+.2*noise(uv*6.2);
 float sun=exp(-.48*sq(uv.x+1.48)-.32*sq(uv.y-1.64));
 vec3 c=mix(vec3(.008,.034,.039),vec3(.128,.277,.296),smoothstep(.36,1.34,tree));
 c*=.49+.64*n;
 c+=sun*vec3(1.,.65,.27)*(.32+2.*smoothstep(.74,1.36,tree));
 c+=vec3(.57,.86,1.)*1.8*smoothstep(.13,.39,g.y-g.x*.44);
 c+=vec3(1.,.83,.48)*3.8*bell(length(uv-vec2(-1.3,1.6))*2.2);
 // Pollen in the film at varying distances from the focal plane
 vec2 cell=b*7.+n*.38;
 vec2 i=floor(cell);
 vec2 d=fract(cell)-.5-.66*(vec2(hash(i),hash(i+71.))-.5);
 float k=hash(i-13.);
 float def=.014+.049*abs(p.y);
 c+=vec3(.95,.78,.43)*smoothstep(.807,1.,k)*exp(-dot(d,d)/sq(def))*.017/def;
 // Reflected slit of sky in the steep, concave portion of a meniscus.
 float steep=dot(slope,slope);
 c*=1.-.76*smoothstep(.012,.049,steep);
 c+=vec3(1.,.88,.61)*smoothstep(.145,.238,dot(slope,vec2(-.71,.70)))*1.35;
 return c;
}
void main(){
 t=T*fract(uTime/3.);
 center=pos(t);R=rot(yaw(t));
 px=(uCamMode==1?1.51:3.69)/uResolution.y;
 p=(gl_FragCoord.xy-.5*uResolution)*px;
 if(uCamMode==1)p+=project(vec2(.12,0),.125);
 grain=hash(gl_FragCoord.xy);
 w=p/vec2(1,Y);slope=vec2(0);ink=vec4(0);ao=1.;mirror=0.;
 for(int i=0;i<6;i++)leg(i<3?-1.:1.,i%3,true);
 slope*=1.+.75*uOpen;
 for(int i=0;i<6;i++)leg(i<3?-1.:1.,i%3,false);
 if(abs(p.x-center.x)<1.18&&abs(p.y-center.y*Y)<1.03)for(int i=0;i<2;i++){
 float s=i==0?-1.:1.;
 vec2 a=vec2(.55,.033*s),b=a+vec2(.147,s*(.076+.021*sin(3.*t+s))),c=b+vec2(.086,s*.073);
 stick(a,.145,b,.193,.007,.005);
 stick(b,.193,c,.207,.005,.004);
 stick(c,.207,c+vec2(.11,.038*s),.177,.004,.0017);
 }
 body();
 vec3 water=pool()*ao*(1.-.83*mirror);
 if(uLightMode==2){water*=vec3(1.65,.77,.4);ink.rgb*=vec3(1.52,1.,.61);water+=vec3(.8,.31,.055)*smoothstep(.06,.22,-slope.x);}
 if(uLightMode==3)water=water.bgr*1.37;
 vec3 col=water*(1.-ink.a)+ink.rgb*(uLightMode==3?.42:1.);
 col*=1.-.34*dot(p,p)/6.;
 col=max(col,vec3(.004));
 col=sqrt(clamp(col*(2.51*col+.03)/(col*(2.43*col+.59)+.14),0.,1.));
 col+=.018*(grain-.5);
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}
