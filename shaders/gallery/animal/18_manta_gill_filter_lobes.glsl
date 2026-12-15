#version 300 es
// Manta gill filter lobes | Mobulid ricochet cross-flow filtration
// Hoskins hash, Quilez smooth union and tetrahedral normal, Narkowicz ACES fit.
// See THIRD_PARTY_NOTICES.md and credit.md#shader-animal-lib-18-manta-gill-filter-lobes
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
const float TAU=6.28318530718;
float phase,beat,pix;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float hash(vec2 p){
 vec3 a=fract(p.xyx*.1031);a+=dot(a,a.zyx+31.32);return fract((a.x+a.y)*a.z);
}
float noise2(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float sm(float a,float b,float k){return min(a,b)-.25*k*sq(max(0.,1.-abs(a-b)/k));}
float mid(float x){return .75*sin(.32*x+.7)+.1*sin(beat-.5*x);}
float gap(float x){return 3.76+.38*sat(uOpen)+.13*sin(beat-.31*x)+.1*cos(.64*x);}
float arch(float x){return .42*cos(.48*x-.3)+.14*sin(beat-.42*x);}
vec3 local(vec3 p){
 float z=p.z-mid(p.x);
 return vec3(p.x,p.y-arch(p.x),gap(p.x)-abs(z));
}
// Cambered section, coordinates measured in lobe pitches
vec4 foil(vec3 q,float i,float side){
 float seed=hash(vec2(i,side));
 float span=3.26+.39*(seed-.5);
 float u=sat(q.z/span);
 float x=q.x-i-.14*(seed-.5)-.37*u*u+.21*sin(4.*u)
    -.15*u*sin(beat-.45*i+side);
 float v=max(0.,(u-.65)/.35);
 float scallop=.5+.5*cos(111.*u+4.*sin(7.*u+seed*5.)+seed*14.);
 float w=.28+.26*sin(3.16*u+.21)-.115*v*v+.08*(seed-.5)
         +.034*sq(scallop)*smoothstep(.27,.95,u);
 float a=clamp(x/w,-1.2,1.2);
 float h=-.33*(1.-smoothstep(-.22,.64,q.z))+.04+.42*sin(2.53*u)+.12*sin(6.*u+i*.66)*u;
 float y=q.y-h+(.79+.08*sin(i*.71+beat))*x-.089*(a*a-.45);
 float thick=.158-.061*u-.046*a+.061*exp(-sq((a+.72)*5.));
 float endcap=max(0.,q.z-span+.31)/.31;
 float d=(length(vec3(x/w,y/thick,endcap))-1.)*thick;
 d=max(d,max(-q.z-.19,abs(x)-w-.03));
 return vec4(d,u,a,i);
}
vec4 field(vec3 p){
 vec3 q=local(p);
 float side=sign(p.z-mid(p.x));
 float b=length(vec2(q.z*.84,(q.y+.84)*.66))-.72-.082*cos(TAU*q.x+q.z*1.4+.3*sin(4.*q.x))-.04*sin(q.x*3.1-q.z*9.);
 float fold=17.*q.x+q.y*2.+2.*sin(2.*q.x+q.y)+.7*sin(5.*q.y+.6*q.x);
 float g=abs(q.z+.37)-1.02+.25*sin(2.*q.y+q.x)+(.062*sin(fold)+.015*sin(2.*fold));
 g=min(g,abs(q.z-.83+.48*sin(.98*q.y+q.x*.6))-.36+.1*sin(fold+1.8)+max(0.,q.y+2.));
 g=max(g,-q.y-5.);
 float base=sm(b,-sm(-g,-q.y-.94,.29),.24);
 vec4 f=vec4(8.);
 if(q.z>-.6 && q.y> -1.4){
 float k=floor(q.x-.37*sq(sat(q.z/3.3))+.21*sin(4.*sat(q.z/3.3)));
 vec4 a=foil(q,k,side),c=foil(q,k+1.,side);
 f=a.x<c.x?a:c;

 }
 float d=sm(base,f.x,.19);
 if(base<f.x)f=vec4(d,-1.,q.z,q.y);
 f.x=d;return f;
}
float dist(vec3 p){return field(p).x;}
vec3 normal(vec3 p){
 const vec2 k=vec2(1,-1);float e=.0025;
 return normalize(k.xyy*dist(p+e*k.xyy)+k.yyx*dist(p+e*k.yyx)+k.yxy*dist(p+e*k.yxy)+k.xxx*dist(p+e*k.xxx));
}
vec3 shade(vec3 p,vec3 eye,vec4 f){
 vec3 n=normal(p);
 vec3 l=normalize(uLightMode==2?vec3(-1,.21,.25):uLightMode==3?vec3(-.18,.28,1):vec3(-.48,1,.46));
 float sh=1.,t=.05;
 for(int i=0;i<36;i++){
 float d=dist(p+n*.025+l*t);sh=min(sh,6.*d/t);
 if(d<.002||t>3.)break;
 t+=max(.025,d*.8);
 }
 sh=smoothstep(.0,1.,sh);
 float ao=.23+.77*sat(dist(p+n*.44)*2.9);
 vec3 q=local(p);
 bool leaf=f.y>=0.;
 vec2 st=leaf?vec2(f.z,f.y*3.3)+f.w*13.:vec2(q.x,q.z+.45*q.y);
 float cloud=noise2(st*3.)*.6+noise2(st*9.)*.28+noise2(st*22.)*.12;
 float grain=noise2(st*65.);
 float fibre=noise2(vec2(st.x*2.,(st.y+.23*st.x-.08*st.x*st.x+.024*cloud)*51.));
 float lip=leaf?exp(-sq((f.z+.76)*5.)):0.;
 float edge=leaf?smoothstep(.44,.99,f.z+.28*(cloud-.5))+.53*smoothstep(.77,1.,f.y):0.;
 float root=smoothstep(.43,.98,q.z);
 float strand=noise2(vec2(st.x*29.+.8*cloud,st.y*3.));
 float pigment=sat(.38+.37*(cloud-.5)+.51*(strand-.5)+.19*(grain-.5)-lip*.47);
 vec3 base=mix(vec3(.012,.019,.03),vec3(.095,.178,.194),pigment);
 base=mix(base,vec3(.54,.42,.31),sat(edge));
 vec3 tissue=mix(vec3(.31,.024,.047),vec3(.102,.064,.079),smoothstep(-1.6,.24,q.y));
 vec2 flesh=vec2(q.x,q.z+.47*q.y);
 float cells=noise2(flesh*47.);
 float veins=noise2(flesh*vec2(2.,10.)+noise2(flesh*4.));
 float capillary=1.-smoothstep(.02,.095,abs(veins-.45+.12*(cells-.5)));
 tissue*=.58+.32*noise2(flesh*20.)+.44*veins+.26*cells;
 tissue*=1.-vec3(.1,.42,.37)*capillary;
 if(!leaf)root=0.;
 fibre=mix(cells,fibre,root);
 strand=mix(veins,strand,root);
 grain=mix(cells,grain,root);
 cloud=mix(veins,cloud,root);
 edge*=root;
 base=mix(tissue,base,leaf?root:0.);
 base*=.53+.21*cloud+.53*fibre+.16*grain;
 n=normalize(n+vec3(strand-.5,grain-.5,fibre-.5)*vec3(.125,.072,.19));
 float key=sat(.25+.75*dot(n,l));
 float spec=pow(sat(dot(n,normalize(l+eye))),74.);
 float rim=pow(1.-sat(dot(n,eye)),3.);
 float depth=smoothstep(-2.72,.63,q.y);
 vec3 col=base*(vec3(.19,.31,.42)*ao+key*(.11+1.56*sh)*vec3(.91,1.,1.06));
 col+=vec3(.56,.84,1.)*(spec*.78*sh+.21*rim*ao);
 col+=vec3(.35,.16,.062)*edge*(.22+.64*sh)*(uLightMode==3?2.:.6);
 float pool=.29+1.33*exp(-.078*sq(p.x+1.)-.044*sq(p.z-1.));
 return col*pool*(.14+.86*depth)*(.24+.76*ao);
}
vec3 render(vec2 uv){
 vec3 eye=normalize(uCamMode==1?vec3(-.21,.92,-.39):vec3(-.245,1.,-.82));
 vec3 r=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,r);
 vec3 target=uCamMode==1?vec3(.25,.64,1.95):vec3(0,.1,.6);
 vec3 ro=target+eye*14.+r*uv.x+up*uv.y;
 float t=(ro.y-2.1)/eye.y;
 vec3 deep=ro-eye*((ro.y+5.)/eye.y);
 float fold=.5+.5*sin(deep.x*4.+deep.z*2.+2.*sin(deep.z+deep.x));
 vec3 col=vec3(.004,.011,.018)*(.26+1.42*noise2(deep.xz*.5)+.25*fold);
 for(int i=0;i<175;i++){
 vec3 p=ro-t*eye;
 if(p.y< -4.)break;
 vec4 f=field(p);
 if(f.x<.0017){col=shade(p,eye,f);break;}
 t+=.48*f.x;
 }
 // Three copies of each trajectory, one wavelength apart
 for(int i=0;i<24;i++){
 float j=floor(float(i)/3.),side=mod(j,2.)*2.-1.;
 float x=8.*(fract(phase+.125*j+.087*sin(7.43*j))+mod(float(i),3.)-1.5);
 float span=1.02+1.44*hash(vec2(j,5.))+.12*sin(1.9*x+j);
 float z=mid(x)+side*(gap(x)-span);
 float u=span/3.28;
 float track=x-.37*u*u+.21*sin(4.*u)-.15*u*sin(beat-.45*x+side);
 float hop=abs(sin(3.14159*(track+.45)));
 float y=arch(x)+.04+.42*sin(2.53*u)+.12*sin(6.*u+x*.66)*u
        +.63+.21*hop+.18*hash(vec2(j,3.));
 vec3 dp=ro-vec3(x,y,z);
 vec2 b=vec2(dot(dp,r),dot(dp,up));
 float size=.032+.026*hash(vec2(j,7.));
 if(dot(b,b)>sq(4.*size))continue;
 b/=size; b.x=-b.x;
 float angle=.31*sin(6.283*track+2.)+.14*cos(x+j)-.18;
 b=mat2(cos(angle),-sin(angle),sin(angle),cos(angle))*b;
 float w=pix/size;
 float d=length(vec2(b.x*.59,b.y*(1.-.21*clamp(b.x,-1.5,1.5))));
 float tail=length(vec2(max(abs(b.x+2.)-1.,0.),b.y+.24*sq(b.x+1.)))-.19;
 float leg=length(vec2(max(abs(b.x-1.85)-.98,0.),abs(b.y)-.35*sq(b.x)+.26))-.065;
 float body=1.-smoothstep(1.-w,1.+w,d);
 col=mix(col,vec3(.95,.48,.14),.72*(1.-smoothstep(-w,w,min(tail,leg))));
 vec3 shell=mix(vec3(.46,.115,.012),vec3(1.21,.58,.115),sat(.67+.39*b.y+.18*sin(9.*b.x)));
 shell+=vec3(1.6,1.35,.84)*exp(-9.*sq(b.y-.49)-2.*sq(b.x-.32));
 shell*=1.-.99*exp(-11.*dot(b-vec2(.98,.14),b-vec2(.98,.14)));
 float feeler=length(vec2(max(0.,abs(b.x+.25)-.78),b.y+.94+.14*sin(10.*b.x)))-.08;
 col=mix(col,vec3(.73,.315,.1),.67*(1.-smoothstep(-w,w,feeler)));
 col=mix(col,shell,body*.92);
 }
 return col;
}
void main(){
 phase=fract(uTime/3.);beat=TAU*phase;
 pix=(uCamMode==1?3.7:8.15)/uResolution.y;
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)*pix;
 vec2 aa=vec2(.25,-.19)*pix;
 vec3 c=.5*(render(uv+aa)+render(uv-aa));
 c*=exp(-.012*dot(uv,uv));
 c+=vec3(.002,.005,.008);
 c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1);
}
