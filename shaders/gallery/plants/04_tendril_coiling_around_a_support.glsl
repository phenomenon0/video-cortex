#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-04-tendril-coiling-around-a-support
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// Cucurbit tendril under cyclic wind loading
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uOpen, uLoop;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float PI=3.14159265;
const float TAU=6.28318531;
float sat(float x){return clamp(x,0.,1.);}
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fbm(vec2 p){
    mat2 turn=mat2(.8,.6,-.6,.8);
    return .55*noise2(p)+.27*noise2(turn*p*2.13+5.)
         +.13*noise2(p*4.57-9.)+.05*noise2(turn*p*9.12);
}
float gauss(float x){return exp(-x*x);}
float wind,sway,px;
vec3 L;
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
vec3 film(vec3 x){return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));}
vec3 canopy(vec2 p){
 vec2 q=rot(.47)*p;
 float glow=fbm(q*1.53+17.);
 float light=smoothstep(.33,.79,glow+.16*p.y);
 vec3 c=mix(vec3(.004,.018,.019),vec3(.061,.133,.044),light*light);
 for(int i=0;i<57;i++){
 float k=float(i);
 vec2 center=vec2(2.86,2.1)*(vec2(hash(vec2(k,7)),hash(vec2(k,9)))-.5);
 float r=hash(vec2(k,2));
 float d=length(center-p)-.038-.108*r;
 c+=vec3(.27,.28,.137)*(.027+.59*light*light)*r*r*(1.-smoothstep(-.053,.038,d));
 }
 float shade=gauss((p.x-.77+.54*p.y)/.133)+gauss((p.x+.36-.34*p.y)/.18);
 c*=1.-.6*shade;
 c+=vec3(.18,.118,.035)*gauss((p.x-1.05)/.44)*gauss((p.y-.81)/.82);
 return c*(1.-.32*sat(dot(p,p)*.59));
}
float wood(float y){return .134-.021*y+.008*sin(y*9.)+.013*gauss((y+.49)/.087);}
float axis(float y){return .47+.023*sin(4.*y);}
vec3 stem(float y){return vec3(-.75+.31*y+.062*sin(4.*y)+wind*(1.+.26*y),y,.91+sway);}
float radius(float t){return .024-.009*t-.009*smoothstep(.89,1.,t);}
vec3 grip(float t){
 float y=-.12+.77*t+.042*sin(5.*t)+.018*sin(13.*t);
 float a=TAU*(2.48*t+.74*t*t);
 float r=wood(y)+radius(t)-.00055;
 return vec3(axis(y)+r*sin(a),y,r*cos(a));
}
vec3 spring(float t){
 vec3 start=stem(-.26)+vec3(.044,.008,.035),end=grip(0.);
 vec3 p=mix(start,end,t);
 float f=smoothstep(.69,1.,t);
 p.z+=.755*(t-1.)*f;
 p.y+=.119*sin(PI*t)+.858*(t-1.)*f;
 float angle=TAU*(4.55*t+.045*sin(6.28*t))-.51;
 float rad=(.128+.038*wind-.018*sway)*smoothstep(.025,.22,t)*(1.-smoothstep(.60,.955,t));
 float flip=1.-2.*smoothstep(.39,.60,t);
 p+=rad*(vec3(.53,0,.85)*cos(angle)*flip+vec3(0,1,0)*sin(angle));
 return p;
}
struct Hit {float z; vec3 n; float id; float t;};
void sweep(inout Hit h,vec2 p,vec3 a,vec3 b,float ra,float rb,float id,float t,float dt){
 vec3 v=b-a;
 vec2 d=p-a.xy;
 float dr=rb-ra,A=max(1.e-10,dot(v.xy,v.xy)-dr*dr);
 float m=(dot(v.xy,d)+ra*dr)/A;
 float s=sat(m);
 vec2 w=d-v.xy*s;
 float r=ra+s*dr;
 if(r*r<dot(w,w))return;
 float top=ra*ra-dot(d,d)+m*m*A;
 s=sat(m+v.z*sqrt(max(0.,top)/(A*(A+v.z*v.z))));
 w=d-v.xy*s; r=ra+s*dr;
 float dz=sqrt(max(0.,r*r-dot(w,w)));
 float z=a.z+v.z*s+dz;
 if(z>h.z)h=Hit(z,vec3(w,dz)/r,id,t+s*dt);
}
Hit plant(vec2 p){
 Hit h=Hit(-10.,vec3(0,0,1),0.,0.);
 float y=p.y;
 float r=wood(y)+.0026*(fbm(vec2(y*62.,2.))-.5);
 float x=p.x-axis(y);
 if(abs(x)<r){
 float z=sqrt(r*r-x*x);
 h=Hit(z,normalize(vec3(x,-x*.092*cos(4.*y)-r*(wood(y+.001)-wood(y-.001))*500.,z)),1.,y);
 }
 if(p.x<-.08){
 for(int i=-2;i<=2;i++){
 float a=(floor(y*20.)+float(i))*.05;
 sweep(h,p,stem(a),stem(a+.05),.061+.02*gauss((a+.26)/.074),.061+.02*gauss((a+.21)/.074),2.,a,.05);
 }
 vec3 node=stem(-.26);
 sweep(h,p,node,node+vec3(-.238,.451,-.24),.041,.018,5.,0.,.47);
 }
 if(abs(x)<.215 && y>-.17&&y<.72){
 vec3 a=grip(0.);
 for(int i=0;i<216;i++){
 float t=float(i)/216.,dt=1./216.;
 vec3 b=grip(t+dt);
 if(abs(y-a.y)<.04)sweep(h,p,a,b,radius(t),radius(t+dt),3.,t,dt);
 a=b;
 }}
 if(y>-.38&&y<.18&&p.x<.50&&p.x>-1.06){
 vec3 a=spring(0.);
 for(int i=0;i<200;i++){
 float t=float(i)/200.,dt=.005;
 vec3 b=spring(t+dt);
 if(abs(p.x-a.x)<.073)sweep(h,p,a,b,.024+.012*gauss(t/.09),.024+.012*gauss((t+dt)/.09),4.,t,dt);
 a=b;
 }}
 return h;
}
vec3 leaf(vec2 p,vec3 bg){
 vec2 q=rot(-.34)*(p-stem(-.26).xy-vec2(-.238,.451))/.656;
 q+=.013*vec2(sin(21.*q.y),sin(13.*q.x)); float a=atan(q.x,q.y+.000001),r=length(q);
 float w=.83+.154*cos(a*6.)-.041*abs(a)-.53*smoothstep(1.8,2.87,abs(a))+.015*sin(87.*a);
 float d=max(r-w,r*(abs(a)-2.86));
 float s=mod(a+.524,1.048)-.524;
 float v=abs(s)*r;
 float row=(r-.76*v-.52*v*v)*9.+.42*noise2(q*5.);
 float rib=abs(fract(row)-.5);
 float fine=abs(fract(v*39.+.51*sin(row*4.)+.31*noise2(q*61.))-.5);
 float vein=gauss(v/.009)+.44*gauss(rib/.044)+.13*gauss(fine/.09);
 float m=fbm(q*32.);
 vec3 c=mix(vec3(.009,.032,.008),vec3(.133,.226,.018),sat(.31+.115*cos(s*5.)+.48*(m-.5)+.45*vein+.065*sin(row*TAU)+.18*q.y));
 c*=.81+.17*sin(a*3.+r*6.)+.16*q.y;
 return mix(bg,c,1.-smoothstep(-px*2.,px*2.,d));
}
float bark(vec2 uv){
 vec2 scar=(uv-vec2(-.049,-.485))*vec2(1.28,.74);
 float ring=length(scar);
 uv.x+=.029*scar.x/max(.02,ring)*gauss(ring/.106);
 float w=fbm(uv*vec2(15,6));
 vec2 q=uv+vec2(.029*w+.004*noise2(uv*95.),0);
 return .56*fbm(q*vec2(88,10))+.25*fbm(q*vec2(230,53))+.19*w-.21*gauss(ring/.036)+.14*gauss((ring-.046)/.007);
}
vec3 render(vec2 p,vec3 bg){
 Hit h=plant(p);
 if(h.id==0.)return bg;
 vec3 n=h.n;
 vec3 base;
 float ao=1.,shadow=1.;
 if(h.id==1.){
 vec2 uv=vec2(.133*atan(n.x,n.z+.00001),p.y);
 float b=bark(uv)+.088*(noise2(uv*357.)-.5);
 vec2 grad=vec2(bark(uv+vec2(.0015,0)),bark(uv+vec2(0,.0015)))-b;
 n=normalize(n-2.6*(grad.x*vec3(n.z,0,-n.x)+grad.y*vec3(0,1,0)));
 base=mix(vec3(.034,.011,.006),vec3(.32,.19,.11),smoothstep(.28,.75,b));
 vec3 pos=vec3(p,h.z);
 for(int i=0;i<130;i++){
 float t=float(i)/129.;
 vec3 d=grip(t)-pos;
 float l=max(0.,dot(d,L));
 float r=radius(t);
 ao=min(ao,.33+.67*smoothstep(0.,.05,length(d)-r));
 shadow=min(shadow,smoothstep(-.009,.009+l*.19,length(d-l*L)-r));
 }
 }else{
 // Reproject the sphere envelope normal onto the continuous curve frame.
 float t=h.t;
 vec3 tangent;
 if(h.id==4.)tangent=spring(t+.0003)-spring(t-.0003);
 else if(h.id==3.)tangent=grip(t+.0003)-grip(t-.0003);
 else tangent=stem(t+.001)-stem(t-.001);
 bool petiole=h.id==5.;
 if(petiole)tangent=vec3(-.238,.451,-.24);
 tangent=normalize(tangent);
 n=normalize(n-tangent*dot(tangent,n));
 vec3 across=normalize(cross(tangent,vec3(0,0,1)));
 float arc=dot(across,n);
 vec2 uv=vec2(arc*((h.id==2.||petiole)?15.:6.),(h.id==2.||petiole)?t*17.:(h.id==4.?t-1.:t)*35.);
 float cells=noise2(uv*vec2(3.,9.));
 float g=.52*fbm(uv)+.28*cells+.20*noise2(uv*vec2(.42,.24));
 n=normalize(n+across*(.26*(g-.5)+.055*sin(uv.x*3.)));

 base=(h.id==2.||petiole)?mix(vec3(.02,.066,.008),vec3(.18,.34,.032),g):mix(vec3(.041,.124,.004),vec3(.33,.479,.034),smoothstep(.04,1.02,g));
 if(h.id==3.)base=mix(base,vec3(.47,.22,.017),smoothstep(.68,1.,t)*.81);
 if(h.id==4.)base*=.64+.36*smoothstep(.04,.42,t);
 if(h.id==3.||h.id==4.)ao=.52+.48*smoothstep(0.,.035,length(vec2(p.x-axis(p.y),h.z))-wood(p.y));
 }
 float diff=max(0.,dot(n,L));
 float spec=pow(max(0.,dot(n,normalize(vec3(0,0,1)+L))),32.);
 float rim=pow(1.-sat(n.z),3.);
 vec3 col=base*(vec3(.19,.25,.28)+vec3(1.44,1.21,.79)*diff*shadow)+.098*spec*shadow;
 if(h.id!=1.)col+=vec3(.66,.83,.17)*(.28*rim+.18*max(0.,-L.z));
 if(h.id==2.||h.id==5.)col*=.71+.24*noise2(vec2(p.y*7.,2.));
 return col*ao;
}
void main(){
 float a=TAU*fract(uTime/3.);
 wind=.124*sin(a)+.016*sin(2.*a);
 sway=.036*cos(a);
 L=normalize(uLightMode==3?vec3(-.4,.52,-.8):uLightMode==2?vec3(.95,.23,.12):vec3(-.69,.79,.47));
 px=(uCamMode==1?.79:1.81)/uResolution.y;
 vec2 p=rot(.16)*(gl_FragCoord.xy-.5*uResolution)*px+(uCamMode==1?vec2(.373,.075):vec2(-.034,.035));
 vec3 bg=leaf(p,canopy(p));
 // Slender tapered stem bristles, laid out at irregular axial intervals.
 float side=sign(p.x-stem(p.y).x);
 float row=p.y*86.;
 float x=abs(p.x-stem(p.y).x)-.051;
 if(x>-.021&&x<.085){
 for(int i=-3;i<=3;i++){
 float k=floor(row)+float(i);
 float y=(k+hash(vec2(k,side)))/86.;
 float r=.061+.02*gauss((y+.26)/.074);
 vec2 d=p-vec2(stem(y).x+side*r*.89,y);
 vec2 v=vec2(side*(.011+.023*hash(vec2(k,3))),.032*hash(vec2(k,6))-.009);
 float f=sat(dot(d,v)/dot(v,v));
 float dist=length(d-v*f);
 bg+=vec3(.47,.53,.17)*(.58-.55*f)*(1.-smoothstep(0.,px+.0008,dist));
 }}
 vec2 off=px*vec2(.21,-.26);
 vec3 c=film(.5*(render(p+off,bg)+render(p-off,bg)));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
