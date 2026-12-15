#version 300 es
// Smocked honeycomb pleats — deeply gathered celadon-sage fine linen pleats
// pinched alternately in staggered brick pairs by gleaming antique-gold and
// coral-rose silk tie-stitches, forming elastic 3D honeycomb diamond cells that
// release into flowing free-hanging accordion folds at the front hem.
// uOpen (0..1): stretches the smocked honeycomb laterally to demonstrate elastic expansion.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// Hash without sine (David Hoskins)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
// Credits https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-textiles-lib-20-smocked-honeycomb-pleats
const float PI=3.14159265, TAU=6.28318531;
float pitch,peak,pixel;
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
const float row=1.52;
// Return the exposed surface, material address and stitch layer.
float profile(float u,float pinch){
 float h=pow(max(0.,.5+.5*cos(TAU*u)),2.38-1.42*pinch);
 return mix(h,.66+.34*h,pinch*pinch);
}
// Integrate a half wave and mirror it. Keep the same yarn count per fold.
float address(float width,float u,float pinch,float depth){
 float len=0.,walk=0.,prev=1.;
 for(int j=1;j<=16;j++){
   float h=profile(float(j)/32.,pinch);
   float ds=length(vec2(width/32.,(prev-h)*depth));
   walk+=ds*sat(min(u,1.-u)*32.+1.-float(j));
   len+=ds;prev=h;
 }
 float a=.5*walk/len;
 return u<.5?a:1.-a;
}
vec4 surface(vec3 P,bool weave){
 vec2 p=P.xy;
 float x=p.x/pitch;
 float y=(p.y+.094*sin(.78*x-.39*p.y)+.062*sin(1.87*x+.72*p.y)+.035*sin(3.17*p.y-.96*x))/row;
 x-=.13*sin(p.y*.76+x*.55)+.044*sin(p.y*1.41+x*1.19)+.027*sin(p.y*2.46-.74*x);
 float a=.5*(pitch-.24)*cos(PI*max(y,-1.))*smoothstep(-1.95,-1.,y);
 float i=floor(x);
 float dir=1.-2.*mod(i,2.);
 float t=(x-i)*pitch;
 if(t<a*dir){i--;dir=-dir;t+=pitch;}
 else if(t>pitch-a*dir){i++;dir=-dir;t-=pitch;}
 float width=pitch-2.*a*dir;
 float u=sat((t-a*dir)/width);
 float r=floor(y+.5);
 float dx=(mod(x-r+.5,2.)-1.)*pitch;
 float dy=(y-r)*row;

 float bulge=.044*sin(3.2*y+2.4*x)+.031*cos(4.34*x-1.22*y);
 float top=.054+peak+bulge;
 float pinch=1.-smoothstep(.24,1.24,width);
 float h=profile(u,pinch);
 top+=.012*sin(6.*x+9.*y)+.009*cos(13.*x-6.*y);
 float knot=r>=-1.?exp(-10.*dx*dx-20.*dy*dy):0.;
 top-=.068*knot;
 top+=.019*sin(27.*dy+3.*dx)*knot;

 float tension=r>=-1.?exp(-4.4*dx*dx-3.6*dy*dy)*(1.-smoothstep(.52,.755,abs(dy)))*(1.-smoothstep(.7,.99,abs(dx))):0.;
 float fan=sin(36.*dy+6.*dx+2.*sin(9.*dx))- .58*cos(46.*dy-7.*dx);
 float z=.029+(top-.029)*h+.031*fan*tension*smoothstep(.1,.37,abs(dx))
        +.022*h*sin(9.*x+4.*y+sin(5.*y))*(1.-knot);
 z+=.033*h*sin(1.87*x+1.33*y)+.013*sin(18.*x+3.*y)*h*(1.-knot);
 top+=.033*sin(1.87*x+1.33*y);
 z-=.029*knot*exp(-sq((abs(dx)-.128)*27.));

 float hem=-4.34+.12*sin(x*1.3)+.034*sin(4.*x);
 z+=.019*exp(-sq((p.y-hem-.057)*17.))-.014*exp(-sq((p.y-hem-.145)*47.));
 float cloth=max(P.z-z,hem-p.y);
 if(p.y<hem+.92)cloth=max(cloth,z-P.z-.057-.98*max(0.,p.y-hem));

 vec4 result=vec4(cloth,i+(weave?address(width,u,pinch,top-.045):u),y*row,0.);
 if(r>=-1. && abs(dx)<.34 && abs(dy)<.32){
   // Two parallel silk passes folded into the compressed shoulders.
   float hz=P.z-top-.004;
   float theta=atan(abs(dy)-.041,hz+2.3*sq(dx)+145.*sq(sq(dx))+.00001);
   float gold=length(vec2(abs(dy)-.041,hz+2.3*sq(dx)+145.*sq(sq(dx))))-.039-.002*cos(3.*theta+dx*121.);
   float rose=length(vec2(dx,length(vec2(dy*.63,hz))-.069))-.03;
   if(gold<result.x)result=vec4(gold,dx,dy,1.);
   if(rose<result.x)result=vec4(rose,dx,dy,2.);
 }
 if(P.z<result.x)result=vec4(P.z,p,3.);
 return result;
}
vec4 field(vec3 p){return surface(p,false);}
// Tetrahedral gradient after Inigo Quilez
vec3 normalAt(vec3 p){
 vec2 k=vec2(1.,-1.);
 return normalize(k.xyy*field(p+.001*k.xyy).x+k.yyx*field(p+.001*k.yyx).x+
 k.yxy*field(p+.001*k.yxy).x+k.xxx*field(p+.001*k.xxx).x);
}
vec3 shade(vec2 off){
 vec2 uv=(gl_FragCoord.xy+off-.5*uResolution)*pixel;
 vec3 V=normalize(vec3(.12,-.41,1.)),X=normalize(vec3(1.,.28,-.0052));
 vec3 Y=cross(V,X);
 vec3 orig=X*uv.x+Y*uv.y+vec3(.53,-.08,.45);
 vec3 ray=V/V.z;
 vec3 p=orig+ray*(1.14-orig.z);
 float stepZ=.0085;
 for(int j=0;j<140;j++){
    if(field(p).x<0.)break;
    p-=ray*stepZ;
 }
 for(int j=0;j<9;j++){
   stepZ*=.5;p+=ray*stepZ*(field(p).x<0.?1.:-1.);
 }
 vec4 f=surface(p,true);
 vec3 N=normalAt(p);
 vec3 L=normalize(vec3(-.85,.52,.84));
 if(uLightMode==2)L=normalize(vec3(-1.,-.22,.22));
 if(uLightMode==3)L=normalize(vec3(.18,1.,.34));
 float sh=1.;
 float contact=1.;
 if(f.w<.5){
   float ry=f.z/row;
   float idx=floor(ry+.5);
   float ax=mod(f.y-idx+.5,2.)-1.;
   if(idx>=-1.)contact-=.68*exp(-sq(ax*1.87)-sq((ry-idx)*10.));
 }else if(f.w<1.5)contact-=.53*exp(-sq(f.y*21.));

 float shelter=0.;
 for(int j=0;j<8;j++){
    float a=TAU*float(j)/8.;
    vec2 axis=vec2(cos(a),sin(a));
    float d=.044;
    for(int l=0;l<3;l++){
       vec3 v=vec3(axis*d,d*.8);
       float occ=sat(-field(p+v).x/d+.24);
       shelter+=occ*(.5+.5*dot(N,normalize(v)));
       d*=2.7;
    }
 }
 for(int k=1;k<=67;k++){
   float d=.008*float(k)+.00038*sq(float(k));
   sh=min(sh,smoothstep(-.38,.32,(field(p+d*L).x+.006)/d));
 }
 float ao=(.22+.78*smoothstep(.01,.89,p.z))*exp(-.149*shelter);
 if(f.w>2.5){
   float dist=-p.y-4.34+.12*sin(p.x/pitch*1.3);
   ao=.23+.69*smoothstep(.0,.83,dist);
   sh=.23*smoothstep(.12,.94,dist+.16*cos(TAU*p.x/pitch));
 }

 vec2 q=f.yz*vec2(53.,25.);
 vec2 grad=sqrt(dFdx(q)*dFdx(q)+dFdy(q)*dFdy(q));
 float resolve=1.-smoothstep(.34,.99,max(grad.x,grad.y));
 vec3 albedo=vec3(.228,.366,.338);
 vec3 H=normalize(V+L);
 float fibre=0.;
 if(f.w<.5){
   q+=.29*vec2(vnoise(q*vec2(.27,.073)),vnoise(q*vec2(.05,.32)));
   vec2 id=floor(q+.5);
   vec2 c=cos(PI*q),s=sin(PI*q);
   float warp=smoothstep(-.22,.22,c.x*c.y+.63*(c.x*c.x-c.y*c.y));
   float crest=mix(c.y*c.y,c.x*c.x,warp);
   float slub=mix(vnoise(vec2(q.x*.053,id.y)),vnoise(vec2(id.x,q.y*.086)),warp);
   // Oriented flax fibrils broken up along the two yarn families.

   float fine=1.-smoothstep(.14,.39,max(grad.x,grad.y));
   float lint=mix(vnoise(q.yx*vec2(4.2,1.52)),vnoise(q*vec2(4.2,1.52)),warp)-.5;
   float flax=mix(vnoise(q.yx*vec2(5.1,.44)+.16*sin(q.x*3.)),vnoise(q*vec2(5.1,.44)+.16*sin(q.y*3.)),warp);
   float glint=smoothstep(.74,.94,flax)*fine;

   float yarnPhase=mix(q.x+q.y*2.,q.y-q.x*2.,warp);
   vec3 T=normalize(vec3(N.z,0.,-N.x)+vec3(.0001));
   vec3 B=cross(N,T);
   vec3 axis=mix(T,B,warp);
   float ridge=mix(c.y*s.y,c.x*s.x,warp);
   N=normalize(N+resolve*(ridge*.66*mix(B,T,warp)+.13*axis*sin(PI*(q.x+q.y))));
   float body=1.+resolve*(.35*(crest-.56)+.41*(slub-.5)+.076*sin(TAU*yarnPhase)+.32*lint*fine+.31*(flax-.5)*fine+.18*glint);
   float nap=vnoise(f.yz*vec2(73.,41.))-.5;
   albedo*=1.+(.26-.13*resolve)*nap*smoothstep(240.,850.,uResolution.y);
   albedo*=body*(.84+.26*vnoise(f.yz*4.)+.08*vnoise(f.yz*19.));
   fibre=(.042+.07*glint)*exp(-7.*sq(dot(axis,H)))*resolve+.017*(1.-resolve);
 }else if(f.w<2.5){
   bool silk=f.w<1.5;
   float arc=silk?f.y:f.z;
   float angle=atan(N.z,(silk?N.y:N.x)+.00001);
   float twist=arc*121.+angle*3.;
   float filament=sin(5.*twist+3.*angle)*smoothstep(.001,.005,.006-pixel);
   float ply=cos(twist);
   albedo=(silk?vec3(.79,.334,.069):vec3(.43,.035,.058))*(.86+.16*ply+.066*cos(4.*twist+angle)+.11*filament);
   vec3 axis=silk?vec3(1,0,0):vec3(0,1,0);
   N=normalize(N+(.24*sin(twist)+.12*filament)*axis);
   fibre=.19*exp(-9.*sq(dot(axis,H)+.23*sin(twist)));
 }else{
   albedo=vec3(.065,.044,.033)*(.72+.52*vnoise(p.xy*63.));
 }
 float rim=pow(1.-sat(dot(N,V)),3.);
 float spec=pow(sat(dot(N,H)),24.)*(f.w>0. && f.w<2.5?.75:.038);
 vec3 color=albedo*(vec3(.315,.35,.37)*ao+sh*sat(dot(N,L))*vec3(.99,.88,.73)*exp(-.091*shelter))+
 (spec+fibre*sat(dot(N,L)))*sh+.068*rim*ao;
 if(uLightMode==3 && f.w<.5)color+=vec3(.11,.116,.074)*ao*ao*(.3+rim);
 return color*contact;
}
// ACES filmic fit by Krzysztof Narkowicz
void main(){
 // Three-second pull and recovery. Sewn pairs retain their .24 separation.
 float tension=.5-.5*cos(TAU*fract(uTime/3.));
 pitch=1.+.135*tension+.19*sat(uOpen);
 peak=.86-.38*(pitch-1.);
 pixel=(uCamMode==1?2.74:7.94)/uResolution.y;
 vec3 x=.5*(shade(vec2(.24,-.18))+shade(vec2(-.24,.18)));
 vec3 c=pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(1./2.2));
 if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
 fragColor=vec4(c,1.);
}
