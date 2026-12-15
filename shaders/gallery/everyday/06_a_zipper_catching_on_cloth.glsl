#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
float px,focus;
float sq(float x){return x*x;}
float g(float x){return exp(-x*x);}
float hash(vec2 p){
 uvec2 a=uvec2(ivec2(p));
 uint b=a.x*1597334677u+a.y*3812015801u;
 b=(b^(b>>16))*2246822519u;
 return float(b^(b>>13))*2.3283064e-10;
}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float box(vec2 p,vec2 b,float r){
 vec2 v=abs(p)-b+r;
 return length(max(v,0.))+min(max(v.x,v.y),0.)-r;
}
float mask(float d){return 1.-smoothstep(-px*.65,px*.65,d);}
vec2 grad(float h){return vec2(dFdx(h),dFdy(h))/px;}
vec3 key;
vec3 metal(vec3 c,vec2 p,float d,float bevel,float h,float tint){
 vec2 normal=grad(d),relief=grad(h);
 if(d>px)return c;
 float f=clamp(1.+d/bevel,0.,1.);
 float grain=noise(p*64.)-.5,pat=noise(p*6.);
 vec2 slope=normal*f*1.6-relief+.053*vec2(grain,pat-.5);
 vec3 n=normalize(vec3(slope,1.));
 vec3 r=reflect(vec3(0,0,-1),n);
 float a=dot(r,key);
 float scuff=noise(p*vec2(5.,119.)+p.yx*vec2(.3,26.));
 float scratch=smoothstep(.72,.97,scuff)*focus;
 r.y+=.11*scratch;
 float s=r.y+.32*r.x+.18*sin(p.x*2.+p.y);
 float shine=1.7*g((s-.44)*6.)+.6*g((s+.55)*9.)+3.*g((a-.98)*12.);
 vec3 m=vec3(.59,.308,.105)*(.14+.24*r.y+.18*pat+.15*grain+shine);
 m+=vec3(1.,.86,.65)*(.95*g((s-.51)*24.)+2.*g((a-.99)*38.));
 m+=vec3(.29,.32,.38)*g((r.x-.83)*8.);
 m*=1.-.42*scratch-.20*smoothstep(.65,.86,pat);
 m+=vec3(.17,.039,.014)*max(r.x,0.)*max(0.,-r.y);
 return mix(c,max(m,vec3(.012,.008,.004))*tint,mask(d));
}
vec3 textile(vec2 uv,float h,vec3 dye,float gloss,float outside){
 vec2 slope=grad(h);
 if(outside>.035)return vec3(0.);
 vec3 n=normalize(vec3(-slope,1.));
 float l=dot(n,key);
 vec2 w=uv*vec2(26.,31.)+h*1.7;
 float yarn=sin(6.283*(w.x+w.y*.52))*.21+sin(6.283*w.y)*.14;
 float nap=hash(floor(w*vec2(3,2)))-.5;
 float fleck=noise(uv*9.)-.5;
 float lit=.14+max(0.,l)*.93;
 return (dye*lit+vec3(1.,.73,.52)*gloss*g((1.-dot(n,normalize(key+vec3(0,0,1))))*7.))*
 (1.+yarn*focus*(1.-smoothstep(.014,.032,px))+.53*nap*focus+.32*fleck);
}
void main(){
 float t=3.*fract(uTime/3.);
 float jam=(1.-uOpen)*smoothstep(.66,1.23,t)*(1.-smoothstep(1.38,1.55,t));
 float dt=max(t-1.46,0.);
 float snap=(1.-uOpen)*sin(39.*dt)*exp(-10.*dt)*(1.-smoothstep(1.9,2.4,t));
 float travel=.5-.5*cos(6.2831853*t/3.);
 float sy=mix(-2.25+2.1*smoothstep(.0,.92,t)+.21*jam+.23*snap+1.65*smoothstep(1.44,1.98,t)-3.75*smoothstep(2.,3.,t),-2.25+3.75*travel,uOpen);
 float zoom=uCamMode==1?4.2:10.;
 px=zoom/uResolution.y;
 vec2 v=(gl_FragCoord.xy-.5*uResolution)*px;
 vec2 p=mat2(.84,.542586,-.542586,.84)*v+vec2(.26,-.58);
 if(uCamMode==1)p+=vec2(.62,sy+1.43);
 focus=.27+.73*g((p.y-.48)*.40);
 key=normalize(uLightMode==2?vec3(-1.,.28,.14):uLightMode==3?vec3(.45,1.,.22):vec3(-.76,.73,.74));
 float y=p.y-sy;
 float split=.42*max(y+.61,0.)*smoothstep(-.61,1.56,y);
 float side=sign(p.x);
 float x=abs(p.x)-split;
 vec2 uv=vec2(x,p.y);
 float h=.16*sin(2.*x+.84*p.y)+.22*sin(2.6*p.y+.6*x+side)+.055*noise(p*2.);
 vec3 c=vec3(.005,.008,.014)*(.74+.28*sin(2.9*p.x+p.y)+.17*noise(p*24.));
 float tape=.08*sin(6.*x)+.07*sin(3.*p.y)+.11*g((x-.79)*8.);
 vec3 web=textile(uv,tape,vec3(.034,.061,.091),.014,max(.53-x,x-1.94));
 c=mix(c,web,mask(.53-x));
 float edge=x-1.65-.08*sin(2.3*p.y+side)-.04*h;
 vec3 denim=textile(uv,h+.11*g((edge-.13)*5.),vec3(.037,.086,.146),.028,-edge);
 c*=1.-.75*g(edge*3.);
 c=mix(c,denim*(.34+.66*smoothstep(0.,.18,edge)),mask(-edge));
 vec2 st=vec2(edge-.21,mod(p.y,.39)-.195);
 st.x+=.006*(hash(vec2(side,floor(p.y/.39)))-.5);
 float stitch=box(st,vec2(.029,.16),.028);
 c*=1.-.65*g(length(st*vec2(1,.24))*13.);
 c=mix(c,vec3(.51,.29,.12)*(.18+.69*g(st.x*47.))*(.88+.12*sin(165.*(st.y+st.x))),mask(stitch));
 // staggered brass chain
 float pitch=.55;
 for(int i=0;i<2;i++){
 float hand=i==0?-1.:1.;
 float row=floor((p.y+.1375*hand)/pitch+.5);
 vec2 z=vec2(p.x*hand-split,p.y+.1375*hand-pitch*row);
 float tooth=min(box(z-vec2(.504,0),vec2(.348,.236),.075),box(z-vec2(.02,0),vec2(.18,.123),.074));
 float cup=length(z-vec2(-.055,0));
 float crown=.036*g(z.y*7.)+.021*g((z.x-.69)*16.)-.019*g(cup*16.)+.008*g((z.x-.51)*24.);
 c*=1.-.71*smoothstep(-.16,.02,-tooth);
 c=metal(c,z+vec2(0,row),tooth,.065,crown,.57+.32*hash(vec2(row,hand)));
 }
 // silk under tension
 float anchor=g((p.x-1.)*.54);
 float reach=.23+jam*.91-.46*snap;
 float ridge=p.y-1.06+anchor*(-.375*jam+.19*snap)-.36*(p.x-1.)-.13*sin(1.8*p.x);
 float width=.16+.21*max(0.,p.x-.8);
 float lip=2.21+.10*sin(2.7*p.y)+.09*sin(p.y*1.6+.5)-reach*1.42*g(ridge/.82)-p.x+.009*(noise(p*38.)-.5);
 float silk=.48*g(ridge/width)-.23*g((ridge+.56)/.35)+.13*sin(2.*ridge+1.9*p.x)+jam*anchor*.15*g((ridge-.65*width-.3)/(width*.55))+.19*g((lip+.21)*3.5)+.019*noise(p*3.)+.07*jam*anchor*g((ridge+.35+.15*p.x)/.115);
 vec3 lining=textile(vec2(p.x+anchor*(jam-.36*snap)*g(ridge/1.2),p.y+anchor*(-.39*jam+.18*snap)),silk,vec3(.48,.026,.011),.20,lip);
 c*=1.-.84*g(lip*2.3)*smoothstep(-.3,.0,p.x);
 c=mix(c,lining*(.36+.64*smoothstep(0.,.16,-lip)),mask(lip));
 // slider and swinging tab
 vec2 q=vec2(p.x,y);
 float body=box(q,vec2(1.01+.39*smoothstep(-.72,.84,y),1.38),.43);
 float sole=box(q+vec2(-.067,.105),vec2(1.01+.39*smoothstep(-.72,.84,y),1.38),.43);
 float angle=.28+.11*sin(6.2831853*t/3.)+.18*jam-.33*snap;
 vec2 b=mat2(cos(angle),sin(angle),-sin(angle),cos(angle))*(q-vec2(0,.48));
 vec2 a=b+vec2(0,1.89);
 float tab=box(a,vec2(.54-.047*a.y,2.19),.32);
 tab=max(tab,-box(a-vec2(0,.43),vec2(.264,1.35),.2));
 float grip=smoothstep(1.13,1.25,-a.y)*(1.-smoothstep(1.87,1.95,-a.y))*(1.-smoothstep(.38,.46,abs(a.x)));
 float flutes=.007*grip*sin(a.y*39.);
 float bridge=box(q-vec2(0,.17),vec2(.333,.88),.25);
 float pinch=jam*g((q.x-.91)*2.6)*g((q.y-1.4)*3.);
 c*=1.-.63*pinch;
 c*=.19+.81*smoothstep(-.05,.51,body+dot(grad(body),vec2(-.14,.16)));
 c=metal(c,q,sole,.085,.022*sin(4.*q.x),.32);
 c=metal(c,q,body,.18,.11*g(q.x)+.033*g((body+.25)*12.),.94);
 c*=.27+.73*smoothstep(-.06,.44,tab+dot(grad(tab),vec2(-.09,.15)));
 c=metal(c,b,tab+.055*dot(grad(tab),vec2(-.7,1.)),.04,.01*a.y,.32);
 c=metal(c,b,tab,.093,.079*g(a.x*2.)+flutes+.015*g((tab+.15)*17.),1.);
 c*=.38+.62*smoothstep(-.02,.21,bridge);
 c=metal(c,q,bridge,.13,.14*g(q.y-.2)-.027*g((q.y+.44)*11.),1.1);
 c*=1.42*exp(-.021*dot(v,v));
 c=max(c,vec3(.0023));
 c=sqrt(clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
