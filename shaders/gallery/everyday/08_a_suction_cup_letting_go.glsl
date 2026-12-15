#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
// 957 | A suction cup letting go
float bell(float x){return exp(-x*x);}
float sat(float x){return clamp(x,0.,1.);}
float hash(vec2 p){
 vec3 q=fract(p.xyx*vec3(.1031,.1030,.0973));
 q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);
}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float joinD(float a,float b,float k){
 float h=max(k-abs(a-b),0.);return min(a,b)-h*h*.25/k;
}
float box(vec2 p,vec2 b,float k){
 vec2 q=abs(p)-b+k;
 return min(max(q.x,q.y),0.)+length(max(q,0.))-k;
}
float peel,front,pop,shift,radius;
vec2 axis=vec2(.92,.391918);
void cycle(){
 float t=3.*fract(uTime/3.);
 float s=max(t-1.18,0.);
 peel=smoothstep(.55,1.32,t)*(1.-smoothstep(1.39,1.98,t));
 front=smoothstep(.92,1.49,t)*(1.-smoothstep(2.25,2.86,t));
 pop=smoothstep(1.18,1.43,t)*(1.+.34*sin(32.*(s-.25))*exp(-6.*max(s-.25,0.)))*(1.-smoothstep(2.04,2.8,t));
 shift=.205*smoothstep(1.34,1.76,t)*(1.-smoothstep(1.76,2.39,t));
 peel=mix(peel,1.,uOpen);front=mix(front,.51,uOpen);
 pop*=1.-uOpen;shift*=1.-uOpen;
 radius=1.-.085*pop;
}
float gap(vec2 p){
 float x=dot(p,axis);
 float a=max(x-.52,0.);
 float lift=peel*a*a*.91;
 float air=smoothstep(1.09-2.45*front,1.53-2.45*front,x);
 return shift+lift+air*(.069+.061*x)*smoothstep(0.,.32,front);
}
float shape(vec3 p){
 float r=length(p.xz)/radius;
 float h=p.y-gap(p.xz);
 float y=h-.14*pop*(1.-smoothstep(.22,1.,r));
 float a=max(0.,1.-r);
 float roof=.049+.112*a+.372*a*a;
 roof+=.009*bell((r-.898)*70.);
 float skin=(y-roof)*.85;
 float skirt=max(max(skin,-skin-.039-.066*a),r-1.);
 skirt=joinD(skirt,length(vec2(r-.982,h-.025))-.025,.012);
 if(p.x>.61){
 vec2 q=vec2(dot(axis,p.xz)/radius,dot(axis,vec2(p.z,-p.x))/radius);
 float tab=box(vec2(length((q-vec2(1.,0.))*vec2(.77,1.)),h-.036),vec2(.108,.029),.021);
 skirt=joinD(skirt,tab,.031);
 }
 y=p.y-shift-.14*pop-.069*smoothstep(0.,.32,front)*smoothstep(1.09-2.45*front,1.53-2.45*front,0.);
 if(r>.45)return min(skirt,max((r-.315)*radius,abs(y-.556)-.219));
 float neck=box(vec2(r,y-.485),vec2(.201,.146),.045);
 y+=.024*smoothstep(.17,.27,r);
 float cap=box(vec2(r,y-.677),vec2(.309,.091),.055);
 cap=max(cap,.018-length(vec2(r-.31,y-.662)));
 float head=joinD(neck,cap,.028);
 return joinD(skirt,head,.066);
}
vec3 normalAt(vec3 p){
 const vec2 k=vec2(1,-1);const float e=.00065;
 return normalize(k.xyy*shape(p+k.xyy*e)+k.yyx*shape(p+k.yyx*e)+k.yxy*shape(p+k.yxy*e)+k.xxx*shape(p+k.xxx*e));
}
float march(vec3 o,vec3 d){
 // Clip the ray against the radial envelope and the platen.
 float bound=(o.x>.61?1.15:1.012)*radius;
 if(abs(o.x)>bound)return -1.;
 float z=sqrt(bound*bound-o.x*o.x);
 float t=max((o.z-z)/(-d.z),(o.y-.79-shift-.14*pop-.084)/(-d.y));
 float farT=min((o.z+z)/(-d.z),o.y/(-d.y));
 float last=t,prev=1.;
 for(int i=0;i<202;i++){
  if(t>farT)break;
  float h=shape(o+d*t);
  if(h<.00048){
   if(h<0.)for(int j=0;j<6;j++){
    float mid=.5*(last+t);
    if(shape(o+d*mid)<0.)t=mid;else last=mid;
   }
   return t;
  }
  last=t;
  // Use a bounded secant estimate when grazing the dished surface.
  float factor=(i>42 && h<.012 && prev<1.16*h)?3.6:.76;
  t+=h*factor;
  prev=h;
 }
 return -1.;
}
vec3 lamp;
vec3 studio(vec3 r,float rough){
 float a=rough;
 float strip=bell((r.y-.42-.17*r.x)/(.062+a))*smoothstep(.15,.77,-r.z);
 float key=bell((r.x+.63)/(.24+a))*smoothstep(.1,.75,r.y);
 float edge=bell((r.x-.76)/(.09+a))*smoothstep(-.45,.36,r.y);
 return vec3(.75,.92,1.)*(strip*1.9+key*.86)+vec3(1,.69,.4)*edge*1.4;
}
vec3 rubber(vec3 p,vec3 v){
 vec3 n=normalAt(p);
 float r=length(p.xz)/radius;
 float h=p.y-gap(p.xz);
 // Mould grain follows the stretched membrane.
 vec2 uv=p.xz/radius+vec2(.27,.58)*(h-.14*pop*(1.-smoothstep(.22,1.,r)));
 float grain=noise(uv*380.)-.5;
 n=normalize(n+.023*vec3(grain,noise(uv*231.)-.5,noise(uv*430.)-.5));
 float tool=sin(710.*r+noise(uv*27.)*2.);
 n=normalize(n+vec3(uv.x,0,uv.y)*tool*.009);
 float ndv=sat(dot(n,v)),nl=dot(n,lamp);
 float rim=1.-ndv;
 float thin=smoothstep(.31,.96,r);
 float occ=(1.-smoothstep(.2,.48,r))*smoothstep(.32,.42,h)*(1.-smoothstep(.53,.63,h));
 float ao=sat(shape(p+n*.087)/.087)*.47+.53;
 ao*=1.-.72*occ;
 ao*=.32+.68*smoothstep(0.,.14,p.y);
 float shadow=length(p.xz+lamp.xz*max(0.,.63-h))-.31;
 float light=sat(.38+.62*nl)*mix(.14,1.,smoothstep(-.13,.19,shadow)+0.);
 if(h>.55)light=sat(.38+.62*nl);
 vec3 c=mix(vec3(.38,.024,.009),vec3(.94,.115,.018),thin);
 c*=.23+light*.93;
 c+=vec3(.87,.068,.008)*(.15+.85*thin)*(.24+rim*rim)*(.4+.6*sat(-nl));
 c*=ao*(.95+.09*noise(uv*23.)+.09*grain);
 vec3 R=reflect(-v,n);
 float fres=.045+.53*rim*rim*rim;
 vec3 env=studio(R,.087)*fres*ao;
 if(uLightMode==2){env=studio(R*vec3(-1,1,1),.06)*fres;c*=.68;}
 if(uLightMode==3){env*=.55;c*=.35;c+=vec3(1.3,.23,.021)*thin*(.23+rim*rim)*sat(.6-p.z);}
 c+=env;
 c+=vec3(.51,.108,.014)*thin*smoothstep(.01,.19,p.y)*(.45+.55*rim)*smoothstep(.82,1.,r);
 c+=vec3(.58,.81,1.)*.19*bell((R.x+.88)*22.)*sat(R.y+.26);
 c+=vec3(1.,.89,.73)*exp(95.*(dot(R,lamp)-1.))*.59;
 return c;
}
// Small water beads with a shadow, bright foot and reflected strip light.
vec3 beads(vec3 c,vec2 q,float focus){
 vec2 id=floor(q);
 float f=hash(id);
 if(f<.79)return c;
 vec2 m=fract(q)-.5+.48*(vec2(hash(id+1.3),hash(id+9.6))-.5);
 float r=.031+.161*pow(hash(id+3.8),3.);
 m/=r;
 float a=length(m);
 float b=min(1.3,.021/(focus*r));
 float mask=1.-smoothstep(1.-b,1.+b,a);
 c*=1.-.63*focus*(1.-smoothstep(.55,1.6+b,length(m-vec2(.34,.42))));
 vec3 bead=c*.43+vec3(.07,.13,.16)*sat(m.y+.1);
 bead+=vec3(1.6,1.88,2.)*bell(length(m+vec2(.34,.38))/(.22+b))*(1.-.69*b);
 return mix(c,bead,mask*focus);
}
vec3 steel(vec3 p,vec3 v){
 vec2 q=p.xz;
 float g=gap(q),r=length(q)/radius;
 float focus=.028+.972*bell((q.y-.54)*.96);
 vec2 st=mat2(.96,.28,-.28,.96)*q;
 float grain=noise(st*vec2(6,430))+.55*noise(st*vec2(34,930))-.77;
 float l=bell((q.x+.75-.67*q.y)/.8);
 vec3 c=vec3(.023,.052,.068)*(.53+3.7*l)+vec3(.14,.075,.033)*bell((q.x-1.6-.52*q.y)/.43);
 c*=1.+grain*.26+noise(q*3.)*.15;
 float shadow=(1.-smoothstep(.47,1.23,length(q+lamp.xz*.26)));
 c*=1.-.68*shadow;
 // Rough metal integrates the projected lower lip over a widening lobe.
 float z=sqrt(max(0.,radius*radius-q.x*q.x));
 float lift=gap(vec2(q.x,z));
 float dz=(q.y-z)*v.y/v.z-lift-.029;
 float width=.044+.52*lift;
 float fade=1.-smoothstep(radius-.05,radius+.06+lift*.26,abs(q.x));
 c+=vec3(.27,.036,.006)*fade*bell((dz+.008*grain)/width)*exp(-5.*lift)*(.71+grain*.31);
 float contact=exp(-max(0.,r-1.)/(.018+g*.47)-g*11.);
 c*=1.-.91*contact;
 c+=vec3(.12,.022,.004)*bell((r-1.)/(.06+.35*g))*exp(-3.*g);
 c+=vec3(.22,.29,.32)*bell((r-1.016-.002*grain)*290.)*sat(q.y)*exp(-6.*g);
 float wet=smoothstep(.98,1.13,length(q));
 if(wet>.001){
  vec3 drops=beads(c,q*8.5,focus);
  drops=beads(drops,q*21.+.13,focus*.85);
  c=mix(c,drops,wet);
 }
 if(uLightMode==3)c+=vec3(.33,.47,.54)*bell((q.x-.35)*1.5)*smoothstep(.2,2.,-q.y);
 if(uLightMode==2)c*=vec3(.76,.64,.57);
 return c;
}
void main(){
 cycle();
 lamp=normalize(vec3(-.66,.8,-.57));
 if(uLightMode==2)lamp=normalize(vec3(1.,.13,.37));
 if(uLightMode==3)lamp=normalize(vec3(.22,.31,-1.));
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec3 v=vec3(0,.32,.94741754);
 vec3 target=vec3(.02,.412,0);
 float scale=1.92;
 if(uCamMode==1){scale=.79;target=vec3(.755,.24,.49);}
 vec3 o=target+scale*(vec3(1,0,0)*uv.x+vec3(0,v.z,-v.y)*uv.y)+v*2.;
 float t=march(o,-v);
 vec3 c=t>=0.?rubber(o-v*t,v):steel(o-v*(o.y/v.y),v);
 c*=1.-.51*dot(uv,uv);
 c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
 c=pow(max(c,vec3(.001)),vec3(.45455));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1);
}
