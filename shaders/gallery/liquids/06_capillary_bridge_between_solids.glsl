#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-liquids-lib-06-capillary-bridge-between-solids
// A pendular water bridge between two glazed ceramic beads.
// uResolution: framebuffer dimensions in pixels. Optional uTime: seconds (default 0).
precision highp float;
uniform vec2 uResolution;
uniform float uTime;
precision highp int;
uniform int uCamMode,uLightMode;
uniform float uOpen;
out vec4 fragColor;
// ACES curve by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
const float R=.7;
float gap,c,h,b,D;
vec3 key;
float sq(float x){return x*x;}
float hash(vec2 p) {
    vec3 q=fract(p.xyx*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p) {
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float terrain(vec2 p) {
    mat2 m=mat2(1.62,1.19,-1.19,1.62);
    return .54*noise2(p)+.27*noise2(m*p+7.1)+.13*noise2(m*m*p+19.)+
           .06*noise2(m*m*m*p-8.3);
}

// Circular meridian fitted to volume .05 after subtracting both spherical caps.
// x parameterizes half-separation. Contact angle .36 rad through the water.
void setup(){
 float x=-cos(6.283185307*fract(uTime/3.));
 gap=.125+.06*x;
 c=.290496309+x*(-.025423621+x*(.010501449+x*(-.002352471+x*(.000275956+x*.000038869))));
 h=gap+R-sqrt(R*R-c*c);
 float a=.36+asin(c/R);
 b=h/cos(a);
 D=c+b*sin(a);
 key=normalize(uLightMode==2?vec3(1.,.12,.08):uLightMode==3?vec3(-.55,.24,-1.):vec3(-.88,.44,.62));
}
float radius(float y){return D-sqrt(max(.000001,b*b-y*y));}
vec3 normalAt(vec3 p){return normalize(vec3(p.x,-p.y*length(p.xz)/sqrt(max(.000001,b*b-p.y*p.y)),p.z));}
float sphere(vec3 p,vec3 d,float side){
 p.y-=side*(R+gap);
 float t=-dot(p,d),k=t*t+R*R-dot(p,p);
 return k>0. && t>0.?t-sqrt(k):10.;
}
vec3 sky(vec3 d,float blur){
 float l=dot(d,key);
 float box=smoothstep(.93-blur,.95+blur,l)*(1.-smoothstep(.23-blur,.25+blur,abs(d.y-key.y)));
 float rim=1.-smoothstep(.048,.06+blur,abs(d.x-.83+.08*d.y));
 return vec3(.014,.027,.05)+vec3(1.,.89,.74)*(box*(17.+56.*smoothstep(.10,.17,key.y-d.y))+2.*exp(12.*(l-1.)))+
 vec3(.57,.84,1.)*rim*(25.+28.*exp(-sq(d.y/.18)))*smoothstep(-.58,.15,d.y)+vec3(.38,.52,.71)*smoothstep(.45,.99,d.y);
}
vec3 backdrop(vec3 p,vec3 d){
 vec2 q=p.xy+1.5*d.xy;
 return vec3(.009,.021,.038)+vec3(.029,.088,.109)*exp(-3.*dot(q+vec2(.45,.14),q+vec2(.45,.14)))+
 vec3(.29,.14,.059)*exp(-6.*sq(q.x-.28*q.y-.64)-2.*sq(q.y-.2));
}
vec3 bead(vec3 p,vec3 d,bool wet){
 float s=sign(p.y);
 vec3 n=normalize(p-vec3(0,s*(R+gap),0));
 vec2 uv=1.5*n.xz/(max(.15,1.-s*n.y))+s*8.;
 float cloud=terrain(uv*10.);
 vec2 grain=uv*142.+.39*vec2(noise2(uv*231.),noise2(uv*213.));
 float fleck=noise2(grain);
 float iron=smoothstep(.74,.92,noise2(.34*grain)+.12*(fleck-.5));
 float pit=smoothstep(.78,.96,fleck);
 vec3 clay=mix(vec3(.47,.28,.13),vec3(.92,.85,.66),.22+.75*cloud+.12*fleck)*(1.-.48*pit-.39*iron);
 vec3 ns=normalize(n+.018*(vec3(noise2(uv*72.),fleck,cloud)-.5));
 float contact=abs(p.y)-h;
 float ao=.42+.58*smoothstep(-.025,.275,contact);
 ao*=1.-.52*exp(-abs(contact)*140.);
 float shade=smoothstep(-.23,.23,length(cross(vec3(0,-s*(R+gap),0)-p,key))-R);
 if(dot(vec3(0,-s*(R+gap),0)-p,key)<0.)shade=1.;
 vec3 diffuse=clay*(vec3(.058,.084,.108)+vec3(1.08,.9,.74)*shade*max(0.,dot(ns,key)))*ao;
 vec3 r=reflect(d,ns);
 float F=.042+.72*pow(max(0.,1.+dot(d,ns)),5.);
 vec3 spec=sky(r,.085)*.53*F;
 spec*=.12+.88*smoothstep(.49,.93,length(cross(vec3(0,-s*(R+gap),0)-p,r))+max(0.,s*r.y));
 diffuse+=vec3(.048,.13,.14)*exp(-sq((contact-.033)/.042))*max(.0,-s*n.y)*smoothstep(-.4,.65,dot(n.xz,key.xz));
 return wet?diffuse*vec3(.68,.98,1.07):diffuse+spec;
}
vec3 scene(vec3 p,vec3 d){
 float t=min(sphere(p,d,1.),sphere(p,d,-1.));
 if(t<3.)return bead(p+t*d,d,false);
 float window=exp(-sq((d.x+.22+.26*d.y)/.18)-sq((d.y-.04)/.51));
 vec3 behind=backdrop(p,d)+vec3(.54,.71,.78)*window+vec3(.032,.085,.112)*exp(-sq(d.y/.41));
 behind*=.12+.88*smoothstep(.04,.26,abs(d.x-.08-.43*d.y));
 behind+=vec3(.76,.95,1.)*exp(-sq((d.x+.51+.13*d.y)/.053));
 return mix(sky(d,.008),behind,smoothstep(.22,.54,-d.z));
}
vec3 water(vec3 p,vec3 d){
 vec3 n=normalAt(p);
 vec3 refl=scene(p,reflect(d,n));
 float F=.0204+.9796*pow(max(0.,1.+dot(n,d)),5.);
 d=refract(d,n,1./1.333);
 vec3 sum=F*refl,weight=vec3(1.-F);
 for(int j=0;j<3;j++){
   float solid=min(sphere(p,d,1.),sphere(p,d,-1.));
   float cap=(h-sign(d.y)*p.y)/max(abs(d.y),.000001);
   float lo=0.,hi=min(.9,min(solid,cap));
   vec3 q=p+hi*d;
   bool hit=solid<=hi && length(q.xz)<=radius(q.y);
   if(!hit){
     for(int i=0;i<15;i++){
       float m=.5*(lo+hi);
       q=p+m*d;
       if(length(q.xz)<radius(q.y))lo=m;else hi=m;
     }
   }
   p+=hi*d;
   weight*=exp(-vec3(3.4,1.12,.86)*hi);
   if(hit)return sum+weight*bead(p,d,true);
   n=normalAt(p);
   vec3 outRay=refract(d,-n,1.333);
   if(dot(outRay,outRay)>.1){
     float f=.0204+.9796*pow(max(0.,1.-dot(outRay,n)),5.);
     sum+=weight*(1.-f)*scene(p,outRay);
     weight*=f;
     if(weight.g<.04)break;
   }
   d=reflect(d,n);
 }
 return sum;
}
vec3 sampleRay(vec2 uv){
 vec2 q=mat2(.966,.259,-.259,.966)*uv*(uCamMode==1?.364:.696);
 // Orthographic elevation. Bound the wet surface by the contact cylinder,
 // then minimize squared radial clearance before isolating the front root.
 float slope=uCamMode==1?.26:.175;
 vec3 d=normalize(vec3(0,-slope,-1));
 float y=q.y/(-d.z);
 vec3 ro=vec3(q.x,y+slope,1.);
 float t=min(sphere(ro,d,1.),sphere(ro,d,-1.));
 if(abs(q.x)<c){
   float zmax=sqrt(max(0.,c*c-q.x*q.x));
   float low=max(-zmax,(-h-y)/slope),high=min(zmax,(h-y)/slope);
   if(high>low){
     float mid=0.;
     for(int i=0;i<6;i++){
       float v=clamp(y+mid*slope,-h,h);
       mid=slope*radius(v)*v/sqrt(b*b-v*v);
     }
     low=clamp(mid,low,high);
     if(q.x*q.x+low*low<sq(radius(y+low*slope))){
       for(int i=0;i<16;i++){
         mid=.5*(high+low);
         if(q.x*q.x+mid*mid<sq(radius(y+mid*slope)))low=mid;else high=mid;
       }
       if(high>1.+t*d.z+.000002)return water(vec3(q.x,y+high*slope,high),d);
     }
   }
 }
 if(t<3.)return bead(ro+t*d,d,false);
 return backdrop(vec3(q,0),vec3(0,0,-1));
}
void main(){
 setup();
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)*2./min(uResolution.x,uResolution.y);
 vec3 col=vec3(0);
 for(int i=0;i<4;i++)col+=.25*sampleRay(uv+(vec2(i%2,i/2)-.5)/min(uResolution.x,uResolution.y));
 col=clamp((col*(2.51*col+.03))/(col*(2.43*col+.59)+.14),0.,1.);
 col=pow(col,vec3(.454545));
 if(uLightMode==1)col=vec3(dot(col,vec3(.213,.715,.072)));
 fragColor=vec4(col,1);
}
