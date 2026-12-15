#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float T=6.28318530718;
const vec2 axes=vec2(1.,.78);
const vec2 focus=vec2(.6257795,0);
const mat2 rot=mat2(.96,.28,-.28,.96);
const vec2 slope=vec2(.28,.96)*.80;
const vec3 gold=vec3(1.,.42,.105),ice=vec3(.19,.72,1.);
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float ga(float x){return exp2(-x*x);}
float hash(vec2 p){
 uvec2 i=uvec2(ivec2(p));
 uint k=i.x*1597334677u+i.y*3812015801u;
 k=(k^(k>>16))*2246822519u;
 return float(k^(k>>13))*2.3283064e-10;
}
float noise(vec2 p){
 vec2 i=floor(p),f=p-i; f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float rock(vec2 p){
 return .43*noise(p*6.)+.27*noise(p*23.)+.18*noise(p*93.)+.12*noise(p*420.);
}
float radius(vec2 p){return length(p/axes);}
float hit(vec2 p,vec2 v){
 p/=axes; v/=axes;
 float b=dot(p,v),a=max(dot(v,v),1e-7);
 return (sqrt(max(0.,b*b+a*(1.-dot(p,p))))-b)/a;
}
float angle(vec2 p){return atan(p.y/.78,p.x)/T+.5;}
float seam(float x){return abs(fract(x+.5)-.5);}
float H,travel;
vec2 key;
vec3 wall(vec2 p,float h){
 float u=angle(p),bay=u*40.,x=fract(bay)-.5,z=abs(h)/H;
 float id=hash(vec2(floor(bay),2));
 float r=h<0.? .5:rock(vec2(u*14.,h*.6));
 float lit=sat(.45+dot(normalize(-p),key));
 float fl=seam(bay*7.);
 float lum=.03+.14*lit+.15*ga((z-.8)*5.);
 vec3 c=vec3(.46,.52,.56)*lum*(.18+r)*(.45+fl+.32*ga((fl-.34)*14.));
 float arch=z+.22*sq(x*3.);
 float win=(1.-smoothstep(.74,.79,arch))*smoothstep(.09,.12,z);
 float fire=(.25+id)*win*(.17+.83*lit);
 c*=1.-.94*win;
 c+=gold*(.09+r)*(.22+lit)*(ga((arch-.79)*54.)+.6*ga((arch-.85)*62.))*smoothstep(.24,.5,z);
 c+=gold*(.17+lit)*ga((z-.14)*61.)*(.26+win);
 c+=gold*fire*(.55*ga(x*54.)+1.3*ga((z-.25)*24.)*ga(x*9.));
 c+=gold*fire*(.22*ga(x*5.)+2.9*ga(x*19.));
 c+=gold*(.03+.48*lit)*ga((abs(x)-.41)*42.)*(.25+r);
 c+=gold*(.17+lit)*ga((z-.91)*55.);
 float foot=ga((z-.075)*22.);
 c+=vec3(.08,.31,.37)*foot*(.14+.88*r)*(.25+fl);
 return c*(.38+.62*smoothstep(0.,.2,z));
}
vec3 terrace(vec2 p,float ring){
 float u=angle(p),v=radius(p)-ring;
 float n=rock(p*1.7),fine=hash(floor(p*810.));
 float j=u*56.+floor((ring-1.)*9.+.2)*.5;
 float slab=hash(vec2(floor(j),ring*100.));
 float l=sat(.48+dot(normalize(p),key));
 float shaft=p.x+.54*p.y;
 float sun=.23+.97*ga((shaft+.36)*2.5)+.46*ga((shaft-.38)*6.)+.39*ga((shaft+1.08)*9.);
 float light=.042+.43*l*l*sun;
 float vein=abs(n+.046*sin(31.*p.y+9.*p.x)-.48);
 n+=.21*ga(vein*82.);
 fine*=.64;
 vec3 c=vec3(.56,.65,.72)*light*(.1+1.5*n*n+.21*slab+.23*fine);
 c*=.34+.66*smoothstep(.001,.038,seam(j));
 c*=.36+.64*smoothstep(.0,.03,.11-v);
 c+=gold*(.07+1.25*l*sun)*(.1+n)*(.68*ga((v-.009)*255.)+.35*ga((v-.021)*620.));
 if(v>.11){
   float y=(v-.11)*30.;
   c=vec3(.042,.045,.052)*(.26+n)*(.27+l)*(.65+.35*cos(480.*u*T))*(.35+sat(y));
   c+=gold*ga((y-.13)*22.)*(.05+l*.48);
 }
 return c;
}
// Four branches of a folded ray path in the ellipse.
vec3 packet(vec2 d,float start,float dir){
 float r=length(d);
 float x=travel-start-dir*r;
 if(x<-.05 || x>.45)return vec3(0.);
 float env=ga((x-.057)*10.)*smoothstep(-.05,.012,x);
 float w=env*inversesqrt(.09+r);
 return vec3(dir*d/max(r,.001)*cos(118.*x)*w,w);
}
vec3 pool(vec2 p){
 float r=radius(p);

 vec3 w=packet(p+focus,0.,1.)+packet(p-focus,2.,-1.)+
        packet(p-focus,2.,1.)+packet(p+focus,4.,-1.);
 // The trailing half of the returning packet crosses the phase seam.
 if(travel<.45)w+=packet(p+focus,0.,-1.);
 if(travel>3.95)w+=packet(p+focus,4.,1.);

 vec2 q=p*vec2(32.,87.)+2.*vec2(cos(travel*T*.25),sin(travel*T*.25));
 vec2 ripple=vec2(noise(q),noise(q+12.))-.5;
 vec2 g=.135*w.xy*(1.+.39*ripple.x)+.049*ripple;
 // Clamp the reflected slope near the focus to keep the ray above the water.
 g*=inversesqrt(1.+4.*dot(g,g));
 vec2 v=slope+g*2.;
 float z=hit(p,v);
 vec3 refl=vec3(0.);
 if(z<H+.07)refl=wall(p+v*z,-z);
 float s=dot(g,key);
 vec3 c=vec3(.004,.023,.032)*(.33+.76*noise(p*7.+g*.8))*(.16+sat((1.-r)*8.));
 c+=mix(ice,gold,.25)*(.008+.036*ga((p.x+.38)*3.+s*5.));
 c+=refl*(.45+1.1*abs(s))*(1.-smoothstep(H-.04,H+.07,z));
 float wake=ga((p.y+.56)*4.)*ga((p.x-.16)*3.);
 c+=gold*.054*wake*ga((ripple.x+.4*ripple.y)*11.);
 float beam=ga((p.x+.36+p.y*.54+g.x*.34)*4.);
 c*=.61+.55*beam+.29*smoothstep(-.7,.3,p.y);
 c+=ice*beam*(.014+.04*ga((ripple.x+ripple.y)*7.));
 c+=ice*(.065*w.z+.86*abs(s)+1.6*ga((s-.155)*32.)*sat(w.z));
 c+=gold*(.14+.7*ga((p.y-.44)*7.))*ga((s+.15)*34.)*sat(w.z);
 c+=ice*.15*ga((1.-r)*140.);
 vec2 d=p-vec2(sign(p.x)*focus.x,0.);
 float t=length(d);
 // Contact shadows, broken reflection and a raised, hammered bronze crown.
 float flash=ga((mod(travel-(p.x>0.?2.:0.)+2.,4.)-.0)*8.)+ga((mod(travel-(p.x>0.?2.:0.)+2.,4.)-4.)*8.);
 c*=1.-.88*ga(length(d+key*.068)*13.);
 c*=.37+.63*smoothstep(.091,.133,t);
 vec2 mirror=d+slope*.064+g*.31;
 float reflection=1.-smoothstep(.049,.079,length(mirror));
 c=mix(c, gold*(.02+.32*ga((dot(mirror,key)-.027)*74.)+.092*flash),reflection*.83);
 c+=gold*(.054+.32*flash)*ga(length(mirror)*16.);
 c+=gold*(.09+w.z*.22)*ga(t*9.);
 if(t<.145){
   float x=t/.093;
   vec2 radial=d/max(.0001,t);
   float m=dot(radial,key);
   float l=.06+.35*sat(.44+m)+1.7*ga((m-.87)*16.);
   float grit=noise(d*940.);
   if(x<1.){
    c=gold*l*(.44+.35*cos(48.*x)+.3*ga((x-.8)*23.))*(.4+grit)+.012;
    c+=gold*(.3+flash*2.)*ga((x-.82)*45.);
    c*=1.-.96*ga(length(d+key*.043)*14.);
    c+=gold*(.22+flash)*ga((x-1.)*58.);
    float cuts=seam(angle(d*axes)*32.);
    c+=gold*(.15+l)*ga((x-.903)*40.)*ga(cuts*7.);
   }
   vec3 V=normalize(vec3(-slope,1.));
   vec3 Q=vec3(d,-.019);
   float B=dot(Q,V),D=B*B-dot(Q,Q)+sq(.057);
   if(D>0. && B<sqrt(D)){
     vec3 N=(Q+V*(sqrt(D)-B))/.057;
     float wear=rock(N.xy*1.7);
     N=normalize(N+vec3(grit-.5,wear-.5,0.)*.033);
     vec3 R=reflect(-V,N);
     float k=dot(R.xy,key);
     float belt=ga((R.z-.18)*6.);
     float env=.018+.15*sat(R.z)+.42*belt*(.5+.49*cos(atan(R.y,R.x)*40.))+.08*sat(-R.z);
     env+=2.9*ga((k-.65)*5.)*ga((R.z-.75)*9.)+1.5*ga((k+.92)*16.)*ga((R.z-.34)*5.);
     float lathe=.91+.09*cos(N.z*133.);
     c=gold*env*lathe*(.35+wear*1.26)+vec3(.02,.055,.064)*sat(-R.z);
     c+=gold*(.27+flash)*ga((N.z-.76)*64.);
     c*=.27+.73*smoothstep(-.35,.2,N.z);
     c+=vec3(1.,.84,.56)*ga((1.-dot(R,normalize(vec3(key,.84))))*120.);
   }
 }
 return c;
}
void main(){
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.x;
 travel=fract(uTime/3.)*4.;
 H=mix(.24,.055,uOpen);
 key=normalize(uLightMode==2?vec2(1.,.1):uLightMode==3?vec2(0.,1.):vec2(-.8,.64));
 vec2 p=transpose(rot)*(uv*vec2(1.,1.28)*(uCamMode==1?.92:2.38));
 p+=uCamMode==1?vec2(.56,.07):slope*.096;
 vec3 c;
 vec2 top=p-slope*H;
 if(radius(top)>=1.){
   float rim=1.;
   for(int i=1;i<=10;i++){
    vec2 test=top-slope*(.041*float(i));
    if(dot(test/axes,test/axes)<sq(1.+.11*float(i)))break;
    rim=1.+.11*float(i);
   }
   vec2 surf=top-slope*((rim-1.)*.041/.11);
   c=terrace(surf,rim);
 }else if(radius(p)>1.){
   float h=H-hit(top,slope);
   c=wall(p-slope*h,h);
 }else c=pool(p);
 if(uLightMode==2)c*=vec3(1.5,1.,.65);
 if(uLightMode==3)c*=vec3(.65,.95,1.42)*(.55+1.7*sat(uv.y+.34));
 c*=1.12-.98*dot(uv,uv);
 if(uLightMode==1)c=vec3(.02+.74*dot(c,vec3(.3,.6,.1)));
 c=max(c,vec3(.006));
 c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
 fragColor=vec4(sqrt(c),1.);
}
