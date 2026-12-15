#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-textiles-lib-07-zipper-teeth-and-slider
// Brass zip on indigo twill | crimped teeth, slider flanges, bridge and pierced pull.
// WebGL2: draw a fullscreen triangle with uResolution set to the framebuffer size.
precision highp float;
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
float aa(float d,float footprint) { return 1.-smoothstep(-footprint*.55,footprint*.55,d); }
float band(float phase,float footprint) { return cos(phase)*exp(-.11*sq(min(footprint,12.))); }
float box(vec2 p,vec2 extent,float r) {
    vec2 q=abs(p)-extent+r;
    return length(max(q,0.))+min(max(q.x,q.y),0.)-r;
}
float segment(vec2 p,vec2 a,vec2 b) {
    vec2 v=b-a;
    return length(p-a-v*sat(dot(p-a,v)/max(dot(v,v),1e-8)));
}
precision highp int;
uniform float uTime;
uniform int uLightMode,uCamMode;
// Filmic curve adapted from Krzysztof Narkowicz.
float slide,fp;
vec3 L;
float ex(float d,float z,float r){
 vec2 h=vec2(d,z)+r;
 return min(0.,max(h.x,h.y))+length(max(h,0.))-r;
}
// Continuous feed: circular throat followed by two tangent runs.
const float R=6.,A=.42;
vec2 rail(float s){
 float a=clamp(s/R,0.,A);
 return R*vec2(1.-cos(a),sin(a))+(s-R*a)*vec2(sin(a),cos(a));
}
float feed(vec2 p){
 float a=clamp(atan(p.y,max(.01,R-p.x)),0.,A);
 return R*a+dot(p,vec2(sin(a),cos(a)))-R*sin(a);
}
vec2 tooth(vec2 p,float side){
 p=vec2(p.x*side,p.y-slide+1.);
 float offset=.25*side+slide-1.;
 float s=floor(feed(p)+offset+.5)-offset;
 return turn(clamp(s/R,0.,A))*(p-rail(s));
}
float die(vec3 p,float side){
 vec2 q=tooth(p.xy,side);
 float jaw=box(q-vec2(1.04,0),vec2(.41,.344),.105);
 float neck=box(q-vec2(.465,0),vec2(.38,.183),.074);
 float head=box(q,vec2(.224,.225),.106);
 float cleft=box(q-vec2(1.426,0),vec2(.184,.085),.072);
 float face=max(min(jaw,min(neck,head)),-cleft);
 float press=.055*exp(-sq((q.x-.782)*13.))+.042*exp(-sq(length(q)*6.));
 return ex(face,abs(p.z-.12)-.235+press,.051);
}
vec2 scene(vec3 p){
 float d=min(die(p,1.),die(p,-1.));
 p.y-=slide;
 vec2 hit=vec2(d,1.);
 float w=1.69+.93*smoothstep(-1.25,2.55,p.y);
 float plate=box(p.xy-vec2(0,.15),vec2(w,2.04),.51);
 float body=ex(plate,abs(p.z-.61)-.205,.132);
 body=min(body,ex(abs(plate+.176)-.089,abs(p.z-.812)-.061,.056));
 // Channel lips straddle the woven tape. The web joins the back plate
 // inside the widening gap between the two chains.
 float guide=clamp((p.y+1.)/4.42,0.,A);
 float edge=R-4.42*cos(guide)+(p.y+1.-4.42*sin(guide))*tan(guide);
 float lip=ex(max(max(plate,-plate-.112),edge-abs(p.x)),abs(p.z-.377)-.132,.043);
 float web=ex(box(vec2(p.x,p.y-1.85),vec2(.21+.225*(p.y-1.85),.33),.078),abs(p.z-.088)-.416,.044);
 body=min(body,min(web,lip));
 body=min(body,ex(plate,abs(p.z+.304)-.124,.092));
 if(body<hit.x)hit=vec2(body,2.);
 vec2 b=p.xy-vec2(0,.56);
 float bridge=ex(box(b,vec2(.42,.86),.26),abs(p.z-1.21)-.47,.19);
 bridge=max(bridge,-box(vec2(b.y,p.z-.954),vec2(.32,.27),.071));
 if(bridge<hit.x)hit=vec2(bridge,3.);
 float width=.775+.21*smoothstep(.7,3.5,-b.y);
 float tab=box(b+vec2(0,1.99),vec2(width,2.18),.37);
 float eye=box(b+vec2(0,.68),vec2(.524,.553),.205);
 float hole=box(b+vec2(0,3.),vec2(.55,.728),.31);
 float pull=ex(max(tab,-min(hole,eye)),abs(p.z-1.077)-.147,.076);
 // Rolled lip around the grip window and recessed thumb flutes.
 float border=ex(abs(hole-.124)-.061,abs(p.z-1.218)-.048,.041);
 pull=min(pull,border);
 float flutes=box(vec2(b.x,mod(b.y+.061,.122)-.061),vec2(.49,.029),.028);
 pull=max(pull,-max(abs(b.y+1.76)-.35,ex(flutes,abs(p.z-1.226)-.034,.023)));
 if(pull<hit.x)hit=vec2(pull,4.);
 return hit;
}
vec3 normal(vec3 p){
 vec2 k=vec2(1,-1);float e=.003;
 return normalize(k.xyy*scene(p+k.xyy*e).x+k.yyx*scene(p+k.yyx*e).x+k.yxy*scene(p+k.yxy*e).x+k.xxx*scene(p+k.xxx*e).x);
}
// Warp-dominant 3/1 twill. Plain binding on tape.
vec3 yarn(vec2 g,float scale,bool denim){
 g+=.14*vec2(noise(vec2(g.x*.43,g.y*.08)),noise(vec2(g.y*.47,g.x*.084)));
 vec2 i=floor(g+.5),f=g-i;
 float period=denim?4.:2.;
 vec2 phase=mod(i.x+i.y+f.yx+period*.5,period)-period*.5;
 vec2 crown=smoothstep(vec2(.14),vec2(.89),abs(phase));
 vec2 arc=sqrt(max(vec2(.001),1.-3.91*f*f));
 vec2 lift=arc*.56+(2.*crown-1.)*vec2(.268,-.268);
 float over=smoothstep(-.07,.07,lift.x-lift.y);
 float roundness=mix(arc.y,arc.x,over);
 float across=mix(f.y,-f.x,over);
 float along=mix(g.x,g.y,over);
 float ply=band(19.*across+5.7*along+1.7*noise(g*.58),scale*18.);
 float lint=noise(vec2((across+.17*along)*9.,along*1.6))-.5;
 float sheen=1.-sq(dot(L,normalize(vec3(1.-over,over,.22*ply))));
 float shade=(.71+.37*sheen)*(.32+.88*roundness+.39*across+.32*ply+.86*lint)*(.64+.36*smoothstep(0.,.32,abs(lift.x-lift.y)));
 vec3 dye=denim?mix(vec3(.047,.065,.084),vec3(.016,.042,.077),over):vec3(.039,.049,.056);
 dye*=.52+.51*mix(noise(vec2(g.x*.36,i.y)),noise(vec2(i.x,g.y*.36)),over)+.41*noise(g*.23)+.13*noise(g*2.);
 return mix(dye*shade,denim?vec3(.024,.049,.079):vec3(.043,.054,.061),smoothstep(.30,.75,scale));
}
// Invert the projected fold. Roll the doubled hem into the seam trough.
vec2 chart(vec2 p){
 float v=p.y-slide+1.;
 float a=asin(clamp(v/R,0.,sin(A)));
 float s=R*a+(v-R*sin(a))/cos(a);
 float lateral=abs(p.x)-rail(s).x;
 float x=lateral*mix(cos(a),1.,smoothstep(1.5,8.,lateral));
 return vec2(x,s+slide-1.);
}
float hem(vec2 g){
 return g.x-2.67-.047*sin(1.65*g.y)-.027*noise(vec2(g.y*1.5,7.));
}
float height(vec2 g){
 float u=hem(g);
 float y=g.y;
 float fold=.32*sin(1.32*u+.62*sin(.84*y)+.18*y)+.13*sin(2.34*u-1.13*y);
 float dent=.095*exp(-sq((u-.46)*4.))+.061*exp(-sq((u-.99)*5.));
 return .147*exp(-sq((g.x-1.16)*5.))+smoothstep(-.13,.34,u)*(.39+.25*exp(-sq((u-.28)*3.))-dent*(.85+.15*cos(6.28*y))+fold*smoothstep(1.,3.8,u));
}
vec3 fabric(vec2 p){
 vec2 coords=chart(p);
 float x=coords.x,y=coords.y;
 if(x<.93)return vec3(.021,.016,.015)*(.68+.56*noise(p*12.)+.17*noise(p*44.));
 float u=hem(coords);
 float h=height(coords);
 vec2 slope=vec2(height(coords+vec2(.025,0))-h,height(coords+vec2(0,.025))-h)/.025;
 vec3 n=normalize(vec3(-sign(p.x)*slope.x,-slope.y,1));
 float light=.39+.71*sat(dot(L,n));
 light+=.093*pow(1.-sat(n.z),2.)+.055*noise(coords*vec2(17.,4.));
 vec2 g=vec2(u,y);
 vec3 c=yarn(g*vec2(8.,6.),fp*8.,false);
 // The bound selvage is pinched under each jaw, puffing up in the gaps.
 float q=tooth(p,sign(p.x)).y;
 float gap=smoothstep(.30,.48,abs(q));
 float cord=exp(-sq((x-1.145)/(.12+.054*gap)));
 c*=.64+.36*smoothstep(.93,1.08,x)+cord*(.24+.72*gap+.31*band(y*64.+x*26.,fp*70.));
 if(u<0.)return c*light*(1.-.84*exp(3.*u));
 float ridge=.41+.31*noise(vec2(.45*g.x,1.1*g.y)+sign(p.x)*40.)+.32*sin(.93*u+.75*sin(y*.72))+.31*noise(g*.61)+.22*noise(g*vec2(4,.5));
 vec2 grid=vec2((x+.16*smoothstep(0.,.32,u)+.12*h)*sign(p.x),y)*vec2(12.,10.3)+1.23*vec2(noise(g*.69),noise(g*.45));
 c=yarn(grid,fp*12.,true)*(.62+.56*ridge)*(.57+.58*smoothstep(0.,.18,u)+.33*exp(-sq((u-.2)*7.)));
 for(int i=0;i<2;i++){
  float h=y+.37*float(i);
  float z=fract(h)-.5;
  float dx=u-.38-.61*float(i)+.034*(noise(vec2(y*3.,1.))-.5)+.033*z;
  // Three plies winding around the stitch. The ends sink into the
  // needle holes and the fabric gathers along the bobbin line.
  float end=smoothstep(.334,.496,abs(z));
  float radius=.054*(1.-.68*end);
  float theta=asin(clamp(dx/radius,-1.,1.));
  float twist=3.*theta+59.*z+1.4*noise(vec2(5.*y,1.));
  float strand=band(twist,fp*83.);
  float fly=noise(vec2(theta*6.+z*110.,y*24.));
  float d=abs(dx)-radius*(1.+.10*strand+.105*(fly-.5));
  c*=1.-.90*exp(-sq(dx/.112)-sq((abs(z)-.48)/.112));
  c*=1.-.63*exp(-sq((dx-.034)/.096));
  float glint=sat(.67*cos(theta)+.41*L.x*sign(p.x)*sin(theta)+.17*strand);
  vec3 thread=vec3(.55,.272,.074)*(.17+glint)*(.69+.57*fly+.21*strand)*(1.-.90*end);
  c=mix(c,thread,aa(d,fp));
 }
 return c*light;
}
vec3 shade(vec2 uv){
 vec3 rd=normalize(vec3(-.31,.42,-1));
 vec3 p=vec3(uv.x,uv.y*1.12,0.)-rd*2.1;
 float id=0.;
 for(int i=0;i<56;i++){
  vec2 h=scene(p);
  if(h.x<.002){id=h.y;break;}
  p+=rd*h.x*.78;
  if(p.z<0.)break;
 }
 if(id==0.){
  vec3 base=p-rd*p.z/rd.z;
  p=base;
  for(int i=0;i<5;i++)p=mix(p,base+rd*height(chart(p.xy))/rd.z,.69);
 }
 vec3 n=id==0.?vec3(0,0,1):normal(p);
 float occ=1.,sh=1.,t=.045;
 for(int j=0;j<15;j++){
  float h=scene(p+n*.024+L*t).x;
  sh=min(sh,sat(4.*h/t));t+=max(h,.045);
  if(t>4.||sh<.01)break;
 }
 for(int j=1;j<=3;j++){
  float h=.108*float(j*j);
  occ*=.55+.45*sat(scene(p+n*h).x/h);
 }
 if(id==0.)return fabric(p.xy)*(.32+.68*sh)*occ;
 vec2 st=p.xy-vec2(0,slide);
 if(id==1.){
  float side=die(p,1.)<die(p,-1.)?1.:-1.;
  st=tooth(p.xy,side)+vec2(3.*floor(feed(vec2(side*p.x,p.y-slide+1.))+slide-1.+side*.25+.5),0);
 }
 float mott=noise(st*6.)*.44+noise(st*19.)*.32+noise(st*48.)*.24;
 float brush=noise(st*vec2(6,112))-.5;
 float score=noise(turn(.67)*st*vec2(3,87))-.5;
 float scuff=smoothstep(.22,.49,score)*noise(st*4.);
 vec2 bend=id==1.?vec2(.23*fract(st.x/3.+.09),.54*st.y):vec2(.125*st.x,.065*st.y);
 if(id==3.)bend*=3.;
 n=normalize(n+vec3(bend+.095*vec2(mott-.5,brush)+.072*score,0.)*max(n.z,0.));
 vec3 r=reflect(rd,n);
 vec3 v=normalize(r+.155*vec3(p.xy,0.));
 float k=v.x+.46*v.y;
 float panel=1.18*exp(-sq(4.6*(k+.206)))+.82*exp(-sq(8.*(k-.45)))+1.63*exp(-sq(7.*(v.y-.87)));
 float spec=2.3*exp(-sq(length(r-L)*3.7));
 float softbox=exp(-sq((v.y+.35*v.x-.37)*5.));
 float shine=.064+.097*sat(v.z)+panel*(1.-.62*softbox)+spec+.38*softbox;
 if(id==1.)shine*=.69+.35*smoothstep(-.35,.35,st.y);
 float wear=sat(.12*noise(st*3.)+.68*(1.-occ)+.74*(.58-mott)+.19*brush);
 vec3 brass=mix(vec3(.72,.408,.152),vec3(.19,.088,.032),wear);
 vec3 F=mix(brass,vec3(.96,.83,.58),.48*pow(1.-sat(dot(n,-rd)),3.)+.21*scuff);
 float block=sat(scene(p+n*.028+r*.32).x/.28);
 return F*shine*(.41+.59*sh)*occ*(.52+.48*block)*(.75+.46*mott+.21*brush-.34*scuff);

}
void main(){
 float phase=TAU*fract(uTime/3.);
 slide=-1.85*cos(phase);
 L=normalize(uLightMode==2?vec3(-1,.3,.21):uLightMode==3?vec3(.2,1,.39):vec3(-.65,.52,1));
 fp=pixel()*(uCamMode==1?3.34:7.7);
 vec2 uv=turn(-.42)*field()*fp/pixel()+vec2(.3,uCamMode==1?slide:0.);
 vec3 c=(1.-.24*sat(dot(uv,uv)*.009))*.5*(shade(uv+fp*vec2(.27,.15))+shade(uv-fp*vec2(.27,.15)));
 c=sqrt(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
