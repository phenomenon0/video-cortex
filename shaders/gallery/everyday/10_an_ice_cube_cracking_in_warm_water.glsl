#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
float a,front;
vec3 cold=vec3(.44,.91,1.15),warm=vec3(1.,.52,.19);
mat2 rot(float t){float c=cos(t),s=sin(t);return mat2(c,s,-s,c);}
float hash(vec2 p){
 vec3 v=fract(p.xyx*vec3(.1031,.103,.0973));
 v+=dot(v,v.yzx+33.33);
 return fract((v.x+v.y)*v.z);
}
float n(vec2 p){
 vec2 i=floor(p),f=p-i;f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y)-.5;
}
float bell(float x){return exp(-x*x);}
float ice(vec3 p){
 vec3 q=abs(p)-vec3(.753,.73,.74);
 return length(max(q,0.))+min(max(q.x,max(q.y,q.z)),0.)-.219
 +.057*n(p.xy*2.8+p.z*1.7)+.019*n(p.yz*7.-p.x*4.);
}
// Exact gradient of cubic value noise in each displacement plane.
vec2 gradNoise(vec2 p){
 vec2 i=floor(p),f=p-i,u=f*f*(3.-2.*f);
 float l=hash(i),r=hash(i+vec2(1,0)),b=hash(i+vec2(0,1)),h=hash(i+1.);
 return 6.*f*(1.-f)*vec2(mix(r-l,h-b,u.y),mix(b-l,h-r,u.x));
}
vec3 normalAt(vec3 p){
 vec3 fillet=max(abs(p)-vec3(.753,.73,.74),0.);
 vec2 g=.057*gradNoise(p.xy*2.8+p.z*1.7),h=.019*gradNoise(p.yz*7.-p.x*4.);
 vec3 N=normalize(sign(p)*fillet/max(.001,length(fillet))+vec3(g*2.8,1.7*(g.x+g.y))+vec3(-4.*(h.x+h.y),7.*h));
 vec2 q=p.xy+p.z*vec2(.71,-.89);
 return normalize(N+.053*vec3(n(q*23.),n(q*26.+4.),n(q*19.))+.017*vec3(n(q*88.),n(q*101.),n(q*76.)));
}
vec3 lamp(vec3 r){
 float w=n(r.xz*4.+sin(a)*.3);
 float h=r.y+.18*w;
 if(uLightMode==3)return cold*.038+warm*(.2+6.*bell((h-.38)*6.));
 return cold*(.035+.23*smoothstep(.1,.9,h)+3.8*bell((h-.72)*11.)+8.*bell((h-.83)*50.)+
 1.6*bell((r.x+.77)*22.)+1.3*bell((h+.47)*33.))
 +warm*(uLightMode==3?4.:1.)*(.8*bell((r.x-.64)*7.)+5.*bell((r.x-.76)*45.));
}
vec3 water(vec2 p){
 vec2 t=vec2(cos(a),sin(a));
 float w=n(p*vec2(2.,6.)+t*.32)+.3*n(p*vec2(6.,18.)-t*.42);
 float y=p.y+.13*w+.027*n(p*vec2(9.,21.)+t);
 float ripple=n(p*vec2(5.,22.)+t*.7);
 float s=n(vec2(p.x+.46*p.y,p.y*.2)*2.+t*.2);
 return vec3(.004,.015,.027)+cold*(.17*bell((p.x+.95)*1.2)*(.64+s)*(.87+.44*y)+
 (.35+w*.55)*bell((y-1.59)*3.7)+(.91+ripple)*bell((y-1.48)*30.)+.47*bell((y-1.53+ripple*.051)*65.))
 +warm*(uLightMode==3?2.:.43)*bell((p.x-1.65)*1.45)*bell((y-.45)*1.38)*(.7+w);
}
vec3 bubble(vec3 c,vec2 p,float size,float fade){
 vec2 id=floor(p);
 if(size<.15) id.y=mod(id.y,floor(2.+(size-.1)*100.+.5));
 float h=hash(id);
 vec2 q=fract(p)-.5-.62*(vec2(hash(id+7.),hash(id+17.))-.5);
 float r=size*(.13+.85*h*h*h);
 q/=r;
 float d=length(q);
 if(d>1.2)return c;
 vec3 b=c*(.1+.96*bell(d*1.75))+cold*(.7*bell((d-.79)*9.)*max(.0,-q.y)+3.*bell(length(q-vec2(-.28,.52))*6.));
 return mix(c,b,fade*(1.-smoothstep(.82,1.17,d)));
}
// A plane of separation, clipped at the moving stress front.
vec3 split(vec3 c,vec3 p,vec3 v,float len,vec4 line,float endX,float scale){
 float m=line.x,k=line.y;
 float den=v.y-m*v.x-k*v.z;
 if(abs(den)<.0003)return c;
 float u=p.x+v.x*clamp((m*p.x+k*p.z+line.z-p.y)/den,0.,len);
 float jag=.098*n(vec2(u*6.,m))+.034*n(vec2(u*21.,m))+.012*n(vec2(u*67.,m))+.005*n(vec2(u*152.,m));
 jag*=smoothstep(0.,.15,abs(u-line.w));
 float t=(m*p.x+k*p.z+line.z-p.y+jag)/den;
 vec3 b=p+v*t;
 float span=(b.x-line.w)/(endX-line.w);
 if(span<-.03||span>1.03||t<-.04||t>len+.04)return c;
 float d=min(t,len-t);
 float root=1.;
 if(line.w> -1.){
   root=smoothstep(0.,.14,span);
   float width=(.055+.62*sqrt(max(0.,span*(1.-span))))*(scale<.65?.39:1.);
   span=min(span,width-abs(b.z-.91+.16*span)+.065*n(b.xz*18.));
 }
 float gap=front-b.x-.13*(1.-b.z)-.045*abs(m);
 float e=min(min(d*.35,span*.43),min(1.-span,gap));
 if(e<-.012)return c;
 vec2 q=vec2(b.x,b.z);
 float grain=n(q*18.)+.45*n(q*45.)+.18*n(q*125.);
 float arc=length(vec2(b.x-line.w,b.z-.85)*vec2(1.,.63));
 float ridge=n(vec2(arc*94.+grain*2.,b.z*4.));
 float f=n(q*5.+grain*.28)+.42*ridge+.4*grain;
 float rim=bell(e*175.);
 float spec=bell((f+.09*sin(a)-.08)*8.);
 float hackle=n(vec2(arc*216.+grain*5.,b.z*14.));
 vec3 glass=warm*(.09+.4*spec)*bell((b.z-.76+grain*.09)*29.)+cold*.19*max(0.,hackle)+c*.34+cold*(.024+.092*grain+.062*ridge+spec*.62+rim*(3.+grain*4.)+2.4*bell(gap*21.));
 // Flooding removes the reflective air gap, hiding the reset.
 float wet=mix(1.-smoothstep(.72,.995,fract(uTime/3.)),1.,uOpen);
 return mix(c,glass,wet*root*scale*(.75+.25*rim)*smoothstep(-.009,.003,e));
}
void main(){
 float phase=fract(uTime/3.);a=6.2831853*phase;
 front=mix(-1.23,1.62,smoothstep(.095,.41,phase))+uOpen*2.5;
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y*(uCamMode==1?1.37:3.36);
 vec2 st=uv-vec2(.044*sin(a),.048*cos(a));
 vec3 c=water(uv);
 vec3 o=vec3(rot(.14+.048*sin(a))*st,3.),v=vec3(0,0,-1);
 mat2 x=rot(-.28+.044*cos(a)),y=rot(-.42+.066*sin(a));
 o.yz=x*o.yz;v.yz=x*v.yz;o.xz=y*o.xz;v.xz=y*v.xz;
 // Slab bounds include both displacement amplitudes.
 vec3 nearFace=(sign(-v)*1.011-o)/v;
 float t=max(nearFace.x,max(nearFace.y,nearFace.z));
 vec3 farFace=(-sign(-v)*1.011-o)/v;
 if(t>min(farFace.x,min(farFace.y,farFace.z)))t=5.;
 for(int i=0;i<30;i++){if(t>4.8)break;float h=ice(o+t*v);if(h<.001)break;t+=h*.83;}
 if(t<4.8){
 vec3 p=o+t*v,N=normalAt(p);
 float mu=clamp(-dot(N,v),0.,1.);
 vec3 r=refract(v,N,.895);
 vec3 exitFace=(mix(vec3(-1.011),vec3(1.011),step(vec3(0.),r))-p)/mix(min(r,vec3(-.000001)),max(r,vec3(.000001)),step(vec3(0.),r));
 float l=min(exitFace.x,min(exitFace.y,exitFace.z));
 for(int i=0;i<30;i++){float h=ice(p+l*r);if(h<.001||l<0.)break;l-=h*.83;}
 l=max(l,0.);
 vec3 b=p+l*r,B=normalAt(b);
 vec3 outRay=refract(r,-B,1.12);
 vec3 ca=lamp(reflect(r,B));
 c=water(st+(outRay-v).xy*2.6)*.6+vec3(.012,.075,.11);
 c+=ca*(.065+.57*bell((dot(B,r)-.43)*6.));
 c+=cold*.23*bell((b.y+.82)*9.);
 c*=exp(-vec3(.52,.29,.22)*l);
 for(int j=0;j<5;j++){
 vec3 q=p+r*l*(float(j)+.4)*.2;
 c=bubble(c,q.xy*(11.+float(j)*6.)+float(j)*8.,.158,.49);
 }
 c=split(c,p,r,l,vec4(1.88,.455,-.64,.22),.57,.61);
 c=split(c,p,r,l,vec4(.70,.455,-.034,-.50),-.06,.58);
 c=split(c,p,r,l,vec4(-.95,.455,-.79,-.44),.12,.86);
 c=split(c,p,r,l,vec4(1.13,.455,-.072,-.22),.84,.83);
 c=split(c,p,r,l,vec4(-.4,.455,-.125,.23),1.,.76);
 c=split(c,p,r,l,vec4(.23,.455,-.27,-1.2),1.3,.94);
 float fres=(uLightMode==2?.021:.045)+.76*pow(1.-mu,4.);
 c=mix(c,lamp(reflect(v,N)),fres);
 if(uLightMode==2)c=c*.51+cold*3.*bell((N.x+.19)*15.);
 c+=cold*(.008+.55*bell(mu*4.));
 }
 for(int j=0;j<3;j++){
 float z=float(j);
 c=bubble(c,uv*(2.9+z*1.3)+vec2(.14*sin(a+z),-phase*(2.+z)+z*13.),.10+z*.01,.65);
 }
 c*=1.04-.084*dot(uv,uv);
 c=max(c,.002);
 c=clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
 c=sqrt(c)*.984+.009*(hash(gl_FragCoord.xy)-.5);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
