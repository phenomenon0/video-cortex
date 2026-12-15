#version 300 es
// Red cabbage folded section | food/15
// Hash adapted from David Hoskins, Hash without Sine. Filmic curve by K. Narkowicz.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-food-lib-15-red-cabbage-folded-section
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
float hash(vec2 p){
 vec3 a=fract(p.xyx*.1031);a+=dot(a,a.zyx+31.32);return fract((a.x+a.y)*a.z);
}
float n(vec2 p){
 vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y)-.5;
}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float fb(vec2 p){return n(p)+.48*n(rot(.87)*p*2.12)+.22*n(rot(-.4)*p*4.45);}
vec2 wr(vec2 p){return vec2(fb(p),fb(p+18.5));}
float outline(vec2 q){
 vec2 radial=q/max(length(q),.001);
 return 1.+.025*fb(radial*3.)+.009*fb(14.*radial)+.004*n(radial*57.);
}
vec2 curl(vec2 p,vec2 c,float r,float k){
 vec2 d=p-c;
 return c+rot(k*exp(-dot(d,d)/(r*r)))*d;
}
float anatomy(vec2 p){
 float env=(1.-smoothstep(.67,1.,length(p)))*smoothstep(-.67,.24,p.y);
 vec2 q=p+.009*wr(13.*p)+.0016*wr(43.*p);
 q+=env*.048*wr(5.*q);
 q=curl(q,vec2(-.34,.43),.17,2.8);
 q=curl(q,vec2(.12,.55),.15,-2.55);
 q=curl(q,vec2(.49,.24),.19,2.8);
 q=curl(q,vec2(-.6,.02),.14,-2.2);
 q=curl(q,vec2(.01,.19),.118,2.65);
 q=curl(q,vec2(-.18,.11),.098,-2.35);
 q=curl(q,vec2(.35,-.08),.14,-2.3);
 q=curl(q,vec2(-.51,-.33),.125,1.72);
 q=curl(q,vec2(.67,-.26),.121,-1.9);
 q=curl(q,vec2(-.06,.74),.114,2.2);
 q+=.089*env*wr(q*4.7);
 float r=length(q);
 q.y-=.22*(1.-r);
 q.y*=1.+.24*(1.-r);
 // Basal sheaths rise from staggered insertion heights on the stalk.
 float base=smoothstep(.04,.64,-p.y);
 float x=abs(q.x+.024*sin(4.*p.y));
 float flare=exp(-x*5.);
 float bend=.084*fb(vec2(3.7*q.x,q.y*5.))+.047*sin(11.*q.x-3.*p.y);
 float petiole=length(q*vec2(.96,.90))+.105*(1.-flare)+bend*(1.-smoothstep(.65,1.,r));
 float h=mix(length(q),petiole,base);
 return 14.*h+.53*sin(13.*h+4.*p.x)+.44*fb(p*4.)+.28*fb(8.*q);
}
vec3 film(vec3 x){return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));}
vec3 shade(vec2 uv){
 float t=6.2831853*fract(uTime/3.);
 float a=.47+.22*cos(t-1.0), b=.29+.09*sin(t-1.);
 vec3 V=vec3(sin(a)*cos(b),-sin(b),cos(a)*cos(b));
 vec3 X=vec3(cos(a),0,-sin(a)),Y=cross(V,X);
 vec3 aim=uCamMode==1?vec3(-.085,.155,0):vec3(-.06,.02,-.18);
 vec3 ray=aim+(X*uv.x+Y*uv.y)*(uCamMode==1?.84:2.16);
 vec2 p=(ray-ray.z*V/V.z).xy;
 vec2 g=(ray-(ray.z+.88)*V/V.z).xy;
 vec3 L=normalize(vec3(-.65,.55,.85));
 if(uLightMode==2)L=normalize(vec3(-1,.25,.18));
 if(uLightMode==3)L=normalize(vec3(.18,1.,-.34));
 vec3 H=normalize(V+L);
 vec2 w=g*rot(.15); w.y+=.04*fb(w*vec2(1.,4.));
 float wood=fb(w*vec2(1.2,32.))+.47*fb(w*vec2(6,195.))+.24*n(w*vec2(35,450));
 float sh=length((g+.26*L.xy)*vec2(.9,1.));
 vec3 board=vec3(.068,.046,.033)*exp(.39*wood)*(.09+.91*smoothstep(.36,1.37,sh))*(1.-.15*length(uv));
 vec3 scale=vec3(1.09,.93,.88);
 vec2 q=p/scale.xy;
 float radius=mix(1.,outline(q),smoothstep(.78,.99,length(q)));
 float r=length(q)/radius;
 vec2 s=q/mix(1.,radius,.62);
 float phase=anatomy(s);
 float pix=(uCamMode==1?.84:2.16)/uResolution.y;
 // Object-space slope stays fixed as the viewing angle changes.
 vec2 e=vec2(.0018,0);
 vec2 grad=vec2(anatomy(s+e)-anatomy(s-e),anatomy(s+e.yx)-anatomy(s-e.yx))/(2.*e.x*scale.xy);
 float freq=max(length(grad),1.);
 vec2 dir=grad/freq;
 float id=floor(phase);
 float seed=hash(vec2(id,2));
 float d=abs(fract(phase)-.5);
 float cell=n(p*273.)+.55*n(p*482.);
 float tissue=fb(p*51.)+.35*cell;
 float lower=smoothstep(.12,.85,-s.y);
 float rib=smoothstep(.17,.64,fb(p*7.)+.18+seed*.21);
 float width=clamp((.043+.094*lower+.105*rib+.026*tissue+.05*seed)*(.96+.085*fb(p*28.)),.025,.28);
 float aa=clamp(freq*pix*.39,.017,.23);
 float pale=1.-smoothstep(width-aa-.016,width+aa+.012,d);
 float gap=.094+.084*fb(p*9.)+.08*clamp(uOpen,0.,1.);
 float crease=smoothstep(.5-gap-aa-.013,min(.5,.5-gap+aa+.01),d);
 float axis=abs(p.x+.028*sin(5.*p.y));
 float core=axis-(.042-.159*p.y+.022*fb(10.*p)+.043*lower*fb(4.*p));
 float attach=1.-smoothstep(-.015,.22,core);
 float fan=attach*smoothstep(-.03,.25,-p.y);
 pale=max(pale,fan*(1.-smoothstep(.21,.45,d)));
 float stalk=1.-smoothstep(-.033,.032,max(core+.14*d*d,p.y-.03));
 float strands=fb(vec2((p.x+.025*sin(5.*p.y))*192./max(.2,1.-p.y),p.y*6.));
 vec3 white=mix(vec3(.50,.26,.44),vec3(.92,.81,.78),.29+.54*lower+.27*rib+.23*seed)*(.90+.33*tissue);
 vec3 purple=mix(vec3(.041,.003,.051),vec3(.26,.009,.136),.38+.36*seed+.34*fb(6.*p)+.22*tissue);
 purple*=1.-.66*smoothstep(.19,.5,d);
 vec3 flesh=mix(purple,white,pale);
 flesh=mix(flesh,mix(vec3(.84,.70,.52),vec3(.56,.32,.37),.48*exp(-abs(core)*25.)+.24*smoothstep(.45,.9,-p.y))*(.98+.46*strands+.055*cell+.06*tissue),stalk);
 crease*=1.-stalk;
 float slope=sign(fract(phase)-.5)*smoothstep(.16,.46,d)*(1.-stalk);
 vec3 N=normalize(vec3(dir*slope*1.17+.19*wr(p*143.)+.12*wr(p*38.),1.));
 float shine=pow(max(0.,dot(H,N)),97.);
 float glint=pow(max(0.,dot(normalize(V+normalize(vec3(-.24,.47,1.))),N)),145.);
 float wall=smoothstep(.21,.42,d)*(1.-stalk);
 vec3 face=flesh*(.23+.87*max(dot(N,L),0.))*(.86-.43*p.x+.29*p.y)+(.26*shine+.11*glint)*(.72+.48*cell)*(.39+wall)*(1.-.78*stalk);
 face=mix(face,vec3(.009,.0018,.009),clamp(crease,0.,1.));
 // Dome intersection. Surface coordinates follow the rounded back.
 vec3 D=V/scale,O=vec3(q,0);
 float B=dot(D,O),A=dot(D,D),disc=B*B-A*(dot(O,O)-radius*radius);
 // Interpolate from cut rim to the projected tangent of the dome.
 vec3 T=O-D*B/A;
 float shell=mix(radius,outline(T.xy),1.-smoothstep(0.,.20,disc));
 disc=B*B-A*(dot(O,O)-shell*shell);
 vec3 P=O-D*(B-sqrt(max(0.,disc)))/A;
 vec2 st=vec2(P.x+P.z*.74,P.y+P.z*.64);
 float vein=abs(st.x+.49*st.y-.36+.06*fb(st*4.));
 float v=exp(-vein*65.);
 float fine=exp(-abs(fb(st*vec2(11.,5.)))*23.);

 float wax=fb(st*9.);
 vec3 norm=normalize(P/scale+vec3(.125*wr(28.*st),.20*wax));
 vec3 rind=vec3(.069,.012,.066)*(.85+.5*wax)*(.34+max(dot(norm,L),0.))+
 vec3(.09,.105,.16)*(.08+.13*wax+.48*pow(1.-clamp(dot(norm,V),0.,1.),3.))+.046*v+.013*fine+.074*pow(max(dot(norm,normalize(vec3(1.,.25,.24))),0.),8.)*(.65+.64*wax);
 float edge=smoothstep(-pix,pix,disc)*step(0.,B);
 vec3 col=mix(board,rind,edge);
 face=mix(face,rind,smoothstep(.991,1.002,r));
 return mix(col,face,1.-smoothstep(1.-pix,1.+pix,r));
}
void main(){
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec2 h=vec2(.375,.125)/uResolution.y;
 vec2 k=vec2(-h.y,h.x);
 vec3 c=film(max(.25*(shade(uv+h)+shade(uv-h)+shade(uv+k)+shade(uv-k)),vec3(.002)));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
