#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-textiles-lib-12-velvet
// Cut velvet | light grazes a folded and brushed garnet pile.
// WebGL2: draw a fullscreen triangle with uResolution set to the framebuffer size.
precision highp float;
precision highp int;
uniform float uTime, uOpen;
uniform int uLightMode,uCamMode;
uniform vec2 uResolution;
out vec4 fragColor;
const float PI=3.14159265359;
const float TAU=6.28318530718;
float sat(float x) { return clamp(x,0.,1.); }
float sq(float x) { return x*x; }
float hash(vec2 p) {
    vec3 v=fract(p.xyx*vec3(.1031,.11369,.13787));
    v+=dot(v,v.yzx+19.19);
    return fract((v.x+v.y)*v.z);
}
float noise(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float pixel() { return 2./max(1.,min(uResolution.x,uResolution.y)); }
vec2 field() { return (gl_FragCoord.xy-.5*uResolution)*pixel(); }
mat2 turn(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }
float bell(float x){return exp(-x*x);}
float edge(float x){return -.29+.19*sin(2.75*x+.3)+.07*x-.09*bell((x+.23)/.37);}
float ground(vec2 p){
 float x=p.x,y=p.y;
 float d=x-.52*y+.13*sin(3.*y+.45*x);
 float pinch=bell((y-.08)/.64);
 float a=.54*bell((d+.44)/(.42-.21*pinch));
 float b=.33*bell((d-.54)/(.22+.19*pinch));
 float c=.23*bell((y+.36*x-.82+.16*sin(3.*x))/.21);
 return a+b+c+.19*bell((d+1.2)/.32)-.11*bell((d+.095)/.115)*pinch;
}
float depth(vec2 p,bool top){
 if(!top)return ground(p);
 float d=max(.00001,edge(p.x)-p.y);
 float freeHeight= .73+.37*sqrt(1.-exp(-d*6.))-1.04*d+.13*sin(4.*p.x+2.*d)-.14*bell((p.x+.15+.74*d)/.24);
 // Compress against the lower layer, preserving a backing and pile allowance.
 float support=ground(p)+.042;
 float k=max(0.,.13-abs(support-freeHeight));
 return max(support,freeHeight)+k*k/.52;
}
vec3 light;
// Cut ends emerge in loose bundles. Centre each shaft on its sample cell.
float tufts(vec2 g,vec2 axis,float width){
 vec2 base=floor(g);
 float sum=0.;
 for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
   vec2 id=base+vec2(i,j);
   float a=hash(id),b=hash(id+43.),c=hash(id-11.);
   float tint=hash(id+94.);
   vec2 q=g-id-.5-.81*(vec2(a,b)-.5);
   vec2 strand=turn((c-.5)*1.18)*axis*(.61+.68*b);
   float t=clamp(dot(q,strand)/max(.0001,dot(strand,strand)),-.5,.5);
   float dist=length(q-t*strand);
   float w=.058+.52*width;
   sum+=bell(dist/w)*.062/w*(.085+1.19*t+.84*(tint-.5));
 }
 return sum*(1.-smoothstep(.48,1.18,width));
}

vec3 velvet(vec2 p,bool top){
 float h=.0002;
 vec2 grad=vec2(depth(p+vec2(h,0),top),depth(p+vec2(0,h),top))-depth(p,top);
 grad/=h;
 vec3 N=normalize(vec3(-grad,1.));
 vec3 U=normalize(vec3(1,0,grad.x)),V=cross(N,U);
 // Approximate developed length along the main cross-section.
 float d=edge(p.x)-p.y;
 float u=p.x-.52*p.y+.13*sin(3.*p.y+.45*p.x);
 vec2 uv=top?vec2(p.x,1.33*d+.21*(1.-exp(-8.*sqrt(max(0.,d))))):
 vec2(u+.32*tanh((u+.44)*4.)-.14*tanh((u+.44)*8.)+.105*tanh((u-.54)*4.),p.y+.42*p.x);
 float z=depth(p,top);
 float vis=1., cavity=0.;
 for(int i=1;i<=12;i++){
   float t=.007*float(i*i);
   vec2 q=p+light.xy*t;
   float slope=(depth(q,top)-z)/t;
   float mask=top?smoothstep(0.,.23*t,edge(q.x)-q.y):1.;
   vis=min(vis,mix(1.,smoothstep(-.55,.55,light.z-slope),mask));
   if(!top){
     float rise=ground(p+vec2(t,0))+ground(p-vec2(t,0))-2.*z;
     cavity=max(cavity,sat(.41*rise/t));
   }
 }
 float brush=bell((uv.y+.22*sin(3.*uv.x)+.08*noise(uv*6.))/.24);
 float comb=.65*(noise(uv*6.)-.5)+.28*(noise(uv*26.)-.5)+.18*(noise(uv*77.)-.5);
 comb+=.57*brush;
 float fp=pixel()*(uCamMode==1?.32:1.);
 vec2 nx=dFdx(uv)/fp, ny=dFdy(uv)/fp;
 vec3 F=normalize(N+(-.24+.58*comb)*U+(.1+.46*comb)*V);
 float r=sat(.27+.73*dot(light,N));
 float gloss=bell(dot(F,normalize(light+vec3(0,0,1)))/.59);
 float gap=max(0.,depth(vec2(p.x,edge(p.x)),true)-z);
 float ao=top?1.:1.-.91*exp(-max(0.,p.y-edge(p.x))/(.048+.12*gap));
 ao*=1.-.67*cavity;
 r*=.23+.77*vis;
 float compression=top?1.-smoothstep(.043,.16,z-ground(p)):0.;
 float shine=(gloss*(.065+.935*r)+.51*sq(1.-N.z)+.27*bell((N.z-.49)/.29)*sqrt(r));
 shine*=1.-.32*compression;
 vec3 c=vec3(.46,.023,.081)*(.32+.86*r)+vec3(.94,.49,.48)*shine;
 c=c/(1.+.65*c)*1.17;
 vec2 dir=turn(-.17)*F.xy;
 vec2 shaft=nx*dir.x+ny*dir.y;
 shaft*=1.08/max(.42,length(shaft));
 float footprint=max(length(nx),length(ny))*fp;
 float hairs=tufts(uv*156.,shaft,footprint*156.);
 hairs+=.74*tufts(turn(.71)*uv*213.+7.,turn(.71)*shaft,footprint*213.);
 float scatter=(noise(uv*331.)-.5)*(1.-smoothstep(.65,1.7,footprint*331.));
 return vec3(.034,.007,.021)+c*ao*(.976+.23*scatter+.54*hairs+.14*(noise(uv*92.)-.5));
}
// Densely overlapping ends at the tangent of the roll.
float fringe(float x,float d,float fp){
 float g=x*705.;
 float tilt=(edge(x-.001)-edge(x+.001))*500.;
 float cover=smoothstep(-.0015-fp,.0015+fp,d);
 for(int i=-6;i<=6;i++){
   float id=floor(g)+float(i);
   float a=hash(vec2(id,47.)),b=hash(vec2(id,73.));
   float len=.001+.0057*a*a;
   float offset=g-id-b+(tilt*.43+.56*(a-b)+.03)*min(d,0.)*705.;
   float width=.00019+.54*fp;
   float fiber=bell(offset/(705.*width))*.00024/width*smoothstep(-fp,fp,d+len);
   cover+=fiber*(1.-cover);
 }
 return sat(cover);
}
void main(){
 float phase=TAU*fract(uTime/3.);
 light=normalize(vec3(.96*cos(phase),.65+.35*sin(phase),.55));
 if(uLightMode==2)light=normalize(vec3(-1,.2+.48*sin(phase),.13+.1*cos(phase)));
 if(uLightMode==3)light=normalize(vec3(.65*cos(phase),1,-.16+.1*sin(phase)));
 vec2 p=turn(-.17)*field()*(uCamMode==1?.32:1.)+(uCamMode==1?vec2(.13,-.20):vec2(0));
 float d=edge(p.x)-p.y;
 float fp=pixel()*(uCamMode==1?.32:1.);
 float fuzz=.002*(noise(vec2(p.x*169.,1.))-.5)+.001*(noise(vec2(p.x*407.,3.))-.5);
 vec3 c=mix(velvet(p,false),velvet(vec2(p.x,min(p.y,edge(p.x)-.0006)),true),
            fringe(p.x,d+fuzz,fp));
 if(uLightMode==1)c=vec3(dot(c,vec3(.3,.59,.11)));
 fragColor=vec4(c,1);
}
