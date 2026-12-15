#version 300 es
// 958   Soap bubble leaving a wand   |   3 s
// uOpen increases the liquid film thickness by 220 nm.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
#define S smoothstep
const float R=.475, K=.38, C=.9249865;
float t,ph,px;
vec2 p;
float sq(float x){return x*x;}
float hash(vec2 a){
 vec3 v=fract(a.xyx*vec3(.1031,.1030,.0973));
 v+=dot(v,v.yzx+33.33);
 return fract((v.x+v.y)*v.z);
}
float noise2(vec2 a){
 vec2 i=floor(a),f=fract(a);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
mat2 rot(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
vec3 garden(vec2 q){
 float f=noise2(q*2.2)+.5*noise2(q*4.3+1.)+.18*noise2(q*8.);
 vec3 col=vec3(.003,.009,.018)+vec3(.016,.06,.068)*sq(f)*S(-1.1,.8,q.y);
 col+=vec3(.19,.076,.029)*exp(-2.8*dot(q-vec2(1.,.7),q-vec2(1.,.7)))*f;
 // A defocus disc fits inside its jitter cell even at maximum blur.
 for(int i=0;i<5;i++){
  float j=float(i);
  vec2 uv=rot(j*1.18)*q*(1.08+.31*j)+vec2(j*4.1,2.73*j);
  vec2 cell=floor(uv);
  vec2 seed=vec2(hash(cell),hash(cell+37.));
  float b=hash(cell+11.);
  float r=.056+.225*b;
  float d=length(fract(uv)-.5-(seed-.5)*(.97-2.9*r))/r;
  col+=mix(vec3(.020,.094,.12),vec3(.47,.164,.041),S(-.5,.85,q.x+.43*q.y))*(.042+.76*sq(seed.y))*
   (1.-S(.96-.68*b,1.09+.31*b,d))*(.35+.34*d*d);
 }
 return col;
}
vec3 env(vec3 d){
 if(uLightMode==2)d.xy=rot(-1.3)*d.xy;
 if(uLightMode==3){d.z=-d.z; d.x=-d.x;}
 
 float tree=.15;
 if(abs(d.y)<.52) tree=noise2(d.xz*10.)*.18+.075*noise2(d.xz*26.)+.035*noise2(d.xz*70.)+.014*noise2(d.xz*167.);
 float sky=S(-.082,.13,d.y+.045-tree+.12*d.x);
 vec3 e=mix(vec3(.025,.05,.05),mix(vec3(1.85,1.45,1.16),vec3(.18,.56,1.15),S(.13,.76,d.y)),sky);
 e+=vec3(.3,.56,.66)*exp(-sq((d.y+.71)*5.));
 vec2 w=vec2(d.x+.54,d.y-.61);
 float panel=length(vec2(w.x+w.y*.4,w.y*4.6))-.24;
 e+=vec3(39.,42.,46.)*(1.-S(-.075,.05,panel))*S(.0,.35,d.z);
 float h=dot(d,normalize(vec3(.76,.49,-.45)));
 e+=vec3(1.,.62,.3)*(6.*exp(25.*(h-1.))+105.*exp(360.*(h-1.)));
 e+=vec3(6.,7.,8.)*exp(-sq((panel-.075)*30.))*S(.12,.56,d.z)*S(.015,.09,w.y);
 e+=vec3(.4,1.1,1.6)*exp(-sq((d.x+.91)*27.))*S(-.7,.1,-d.y);
 return e;
}
float flow(vec2 q){
 vec2 center=vec2(.47+.28*sin(ph),.48+.21*cos(ph));
 vec2 dif=q-center;
 q=center+rot(3.9*exp(-2.4*dot(dif,dif)))*dif;
 q+=.19*vec2(sin(ph+q.y),cos(ph+q.x));
 vec2 start=q;
 for(int i=0;i<4;i++){
  vec2 u=vec2(noise2(q+7.),noise2(q+19.))-.5;
  q=mat2(1.57,1.15,-1.15,1.57)*(q+u*.4);
 }
 float stria=noise2(q*vec2(.26,1.33));
 return .27*stria+.73*noise2(start*2.+.017*q)+.036*sin(32.*stria+q.y);
}
vec3 film(vec3 col,vec3 n,vec3 point,float weight){
 vec3 d=reflect(vec3(0,0,-1),n);
 float mu=abs(n.z);
 vec2 q=vec2(point.x+.52*point.z,point.y+.27*point.x);
 float f=flow(q*1.95);
 f+=.058*sin(63.*f+22.*q.y+ph)*S(-.26,.26,q.y);
 float h=536.+220.*uOpen-218.*q.y+230.*(f-.5)+44.*sin(7.*q.y+4.*f+ph);
 vec3 ir=1.-.83*cos(h*12.56637*sqrt(.77+mu*mu)/vec3(650,535,445));
 float F=.032+.86*pow(1.-min(mu,1.),4.);
 vec3 a=min(vec3(.92),ir*F);
 return mix(col,col*(1.-a)+env(d)*a+vec3(.35,.56,.65)*exp(-14.*mu),weight);
}
// Each section is a quadratic in axial distance s. In this basis
// radial depth z points toward the eye and s = x/C + K*z/C.
vec4 lo,hi;
void hit(float z,float s,float slope,float mask){
 vec4 h=vec4(z,s,slope,mask);
 if(z<lo.x)lo=h;
 if(z>hi.x)hi=h;
}
void profile(float l,float r,float center,float radius2,float A,float B){
 float x=p.x/C-center,k=K/C;
 float a=1.-A*k*k,b=-(A*x+.5*B)*k,c=p.y*p.y-radius2-(A*x+B)*x;
 float D=b*b-a*c;
 if(D<=0.)return;
 float root=sqrt(D);
 float v=-b-(b<0.?-root:root);
 vec2 z=vec2(v/(abs(a)<1e-7?1e-7:a),c/v);
 for(int i=0;i<2;i++){
  float s=x+k*z[i]+center;
  if(s>=l&&s<r)hit(z[i],s,A*(s-center)+.5*B,S(0.,px*R,D));
 }
}
void section(float l,float r,float center,float radius2,float A){
 profile(l,r,center,radius2,A,0.);
}
vec3 shade(vec3 col,vec4 h,float mid){
 vec3 n=normalize(vec3(-h.z,p.y,h.x+1.e-9));
 n.xz=vec2(C*n.x-K*n.z,K*n.x+C*n.z);
 return film(col,n,vec3(h.y-mid*S(.36,.70,h.y),p.y,h.x),h.w);
}
// Brass core with a fine helical winding, wet edge and collected drops.
vec4 wand(){
 if(abs(p.x)>.25&&p.y>-.42)return vec4(0.);

 vec2 q=vec2(p.x/K,p.y);
 float theta=atan(q.y,q.x+1e-7);
 vec2 m=normalize(q+1e-7);
 vec2 g=vec2(m.x/K,m.y);
 float d=(length(q)-R)/length(g);
 float u=theta*81.+d*97.;
 float rad=.028+.0012*cos(u);
 vec2 nn=normalize(g);
 vec2 b=rot(-.32)*(p-vec2(0,-R));
 bool handle=b.y<0.&&abs(b.x)-.039<abs(d)-rad;
 if(handle){
 d=b.x;rad=.038+.013*S(-.17,-.12,b.y)+.002*cos(210.*b.y)*S(-.27,-.19,b.y);
 nn=vec2(.949,.315);u=b.y*210.+d*17.;
 }
 if(abs(d)>rad+.027+px)return vec4(0.);
 float grain=noise2(p*196.);
 float v=clamp(d/rad,-1.,1.);
 float winding=handle?S(-.26,-.19,b.y):1.;
 vec3 n=normalize(vec3(nn*v+(.054*sin(u)*winding+.038*(grain-.5))*vec2(-nn.y,nn.x),sqrt(max(.001,1.-v*v))));
 vec3 ray=reflect(vec3(0,0,-1),n);
 vec3 metal=(vec3(.063,.023,.007)*(1.+.51*n.y)+env(ray)*vec3(.24,.11,.048)
 +vec3(.54,.31,.11)*exp(-sq((v+.49)*7.)))*(.82+.29*grain+.13*winding*cos(u));
 float alpha=1.-S(rad-px,rad+px,abs(d));
 if(!handle){
  float wet=noise2(vec2(17.*theta,2.))*.005;
  float men=abs(d)-rad-wet;
  float glint=exp(-sq(men/(px+.001)));
  metal+=vec3(.36,.64,.84)*glint*(.35+.65*sq(sin(theta*3.1)));
  alpha=max(alpha,.76*(1.-S(0.,px,men)));
  float id=floor(theta*6.);
  float size=min(.004+.014*sq(hash(vec2(id,6.))),.034*length(vec2(m.y*K,m.x)));
  vec2 drop=vec2((fract(theta*6.)-.5)*length(vec2(m.y*K,m.x))*R/6.,d+.029)/size;
  float rr=length(drop);
  if(rr<1.1){
   vec3 water=vec3(.011,.026,.033)+vec3(.27,.55,.58)*exp(-sq((rr-.85)*6.))
    +vec3(3.)*exp(-26.*dot(drop+.32,drop+.32));
   float cover=1.-S(.76,1.08,rr);
   metal=mix(metal,water,cover);
   alpha=max(alpha,cover);
  }
 }
 return vec4(metal,alpha);
}
void main(){
 t=3.*fract(uTime/3.);ph=2.0943951*t;
 float zoom=uCamMode==1?2.5:1.;
 px=2./(uResolution.y*zoom);
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)*px;
 p=rot(-.26)*uv+vec2(uCamMode==1?.54:.63,0.);
 p+=vec2(.026*sin(ph),.03*cos(ph));
 vec3 col=garden(uv+vec2(.01*cos(ph),.015*sin(ph)));
 float g=S(.38,1.52,t),r=R+.147*g;
 float m=R*(1.-S(.65,1.55,t)),a=.45*g;
 float delta=max(0.,t-1.55);
 // Collapse the trailing bridge as the neck closes, then conserve
 // ellipsoid volume during free oscillation.
 float c=a+sqrt(max(0.,r*r-m*m))+.16*g*(1.-S(1.26,1.55,t))+.83*delta+.83*delta*delta;
 float h=R*(.11+.89*S(2.,3.38,t<.38?t+3.:t));
 if(t>=1.55&&t<2.)h=mix(.05225,.45,exp(-13.*delta)*(1.-S(.22,.45,delta)));
 lo=vec4(10.);hi=vec4(-10.);
 if(t>=1.55&&delta<.17){
  float k=S(0.,.17,delta);
  float A=(1.-2.*k)*sq(R/h);
  // Blend a cone into a recoiling ellipsoidal cap, holding the rim fixed.
  float B=-R*R/h-A*h;
  profile(0.,h,0.,R*R,A,B);
 }
 else if(t<.38||t>=1.55)section(0.,2.,0.,R*R,-sq(R/h));
 else if(a>.00001){
 float j=c-(r*r-m*m)/(c-a);
 section(0.,a,a,m*m,(R*R-m*m)/(a*a));
 if(j>a+.000001)section(a,j,a,m*m,(c-j)/max(1e-7,j-a));
 section(j,3.,c,r*r,-1.);
 }else section(0.,2.,0.,R*R,-1.);
 vec4 ring=wand();
 bool back=p.x>0.&&p.y>-.47;
 if(back)col=mix(col,ring.rgb,ring.a);
 if(lo.x<9.)col=shade(col,lo,t>=1.55?0.:c);
 if(hi.x>lo.x)col=shade(col,hi,t>=1.55?0.:c);
 if(!back)col=mix(col,ring.rgb,ring.a);
 if(t>=1.55){
 lo=vec4(10.);hi=vec4(-10.);
 float w=.106*sin(21.*delta)*exp(-3.8*delta);
 p.y-=.32*delta+.058*sin(7.*delta);
 section(0.,8.,c,r*r/(1.+w),-1./((1.+w)*sq(1.+w)));
 if(lo.x<9.)col=shade(col,lo,c);
 if(hi.x>lo.x)col=shade(col,hi,c);
 }
 col*=1.06-.19*dot(uv,uv);
 col=clamp(col*(2.51*col+.03)/(col*(2.43*col+.59)+.14),0.,1.);
 col=pow(col,vec3(.45455));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}
