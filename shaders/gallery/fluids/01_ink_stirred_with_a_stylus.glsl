#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uCamMode,uLightMode;
uniform vec3 uTouch;
uniform vec3 uPrior;
out vec4 fragColor;

vec4 hash4(uvec4 h){
 h*=0x735a2d97u; h ^= h>>13u; h*=0x9e3779b9u;
 return vec4(h>>8u)*(1./16777216.);
}
float n(vec2 p){
 uvec2 i=uvec2(ivec2(floor(p)));
 vec2 f=fract(p); f=f*f*(3.-2.*f);
 uvec4 k=uvec4(0,1,15317,15318)+i.x+i.y*15317u;
 vec4 h=hash4(k);
 return mix(mix(h.x,h.y,f.x),mix(h.z,h.w,f.x),f.y)-.5;
}
vec2 turn(vec2 v,float a){return cos(a)*v+sin(a)*vec2(-v.y,v.x);}
vec2 spin(vec2 p,vec2 c,float size,float a){
 vec2 d=p-c;
 float x=dot(d,d)/(size*size);
 if(x>11.)return p;
 return c+turn(d,a*exp(-x));
}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
vec3 film(vec3 x){
 return sqrt(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.));
}

void main(){
 vec2 aspect=vec2(uResolution.x/uResolution.y,1.);
 float zoom=uCamMode==1?.4:1.;
 vec2 focus=uCamMode==1?vec2(.085,-.08):vec2(0);
 vec2 p=(gl_FragCoord.xy/uResolution-.5)*aspect*zoom+focus;
 float px=zoom/uResolution.y;
 float a=6.2831853*fract(uTime/3.)-2.96;
 vec2 cs=vec2(cos(a),sin(a));
 vec2 tip=cs*vec2(.23,.149)+vec2(-.055,.028);
 vec2 dir=normalize(vec2(-cs.y*.23,cs.x*.149));
 float age=uTouch.z;
 float touch=age>0.?1.-smoothstep(1.1,2.7,age):0.;
 vec2 hit=(uTouch.xy-.5)*aspect*zoom+focus;
 vec2 delta=uPrior.z>0.?(uTouch.xy-uPrior.xy)*aspect*zoom:vec2(0);
 vec2 drag=delta*inversesqrt(dot(delta,delta)+.00001);
 vec2 pos=mix(tip,hit,touch);
 vec2 q=p;
 // The automatic tip takes over continuously as the impulse dissipates.
 dir=mix(dir,drag,touch*min(1.,length(delta)*200.));
 if(touch>0.){
   vec2 center=hit-.35*drag*min(.24,length(delta))+.05*drag*(1.-exp(-age*3.));
   vec2 side=vec2(-drag.y,drag.x)*.078;
   float force=touch*(1.35+3.*(1.-exp(-age*3.)));
   q=spin(q,center-side,.106,force);
   q=spin(q,center+side,.106,-force);
   q=spin(q,hit,.15,-force*.75);
 }
 q=spin(q,pos-dir*.068,.108,-2.8*(1.-touch));
 q=spin(q,pos-dir*.13-vec2(dir.y,-dir.x)*.073,.085,3.6*(1.-touch));
 // Secondary vortices shed by the main circulation
 q=spin(q,vec2(.05,-.13)+cs*.025,.082,4.5+cs.x);
 q=spin(q,vec2(-.29,.088)-cs*.023,.079,-4.4+cs.y);
 q=spin(q,vec2(.38,.21)+cs*.027,.084,-5.4+cs.y);
 q=spin(q,vec2(-.46,-.21)+cs*.028,.111,4.4-cs.x);
 q+=.005*vec2(n(q*52.+cs*.24),n(q*52.-19.+cs*.24));
 q+=.019*vec2(n(q*18.+cs*.18),n(q*18.+53.+cs*.18));
 q=spin(q,vec2(-.388,.212)+.032*cs,.152,5.+cs.y);
 q=spin(q,vec2(.341,-.224)-.04*cs,.194,5.-cs.x);
 q=spin(q,vec2(-.23,-.26)+.025*cs.yx,.113,-4.5+cs.x);
 q=spin(q,vec2(.17,.318)+.02*cs,.137,-4.+cs.y);
 q=spin(q,vec2(-.067,.017),.316,-5.4-1.05*cs.y);
 q=spin(q,vec2(-.26,.04),.134,4.2+cs.x);
 q=spin(q,vec2(.232,.06),.164,3.5-cs.y);
 // Reconstruct pigment lamellae in material coordinates.
 vec2 s=q+.11*vec2(n(q*4.2+4.),n(q*4.2+18.));
 float d=s.y+.45*s.x+.24*n(s*3.+7.)+.055*n(s*12.);
 float w=fwidth(d);
 float ink=.7*n(s*6.)+.5*n(vec2(d*34.,s.x*3.))
         +.24*n(vec2(d*102.,s.x*6.))/(1.+w*62.)
         +.14*n(vec2(d*312.,s.x*14.))/(1.+w*185.);
 float cloud=exp(-sq(d*3.45));
 float veil=.48+n(q*6.4)+.36*n(q*28.)+.19*n(q*87.)+.09*n(q*239.);
 float pigment=clamp(cloud*(.68+ink*1.36+.35*veil),0.,1.);
 float flake=n(p*670.);
 float widthA=length(vec2(.028,w*.5));
 float widthB=length(vec2(.012,w*.5));
 float gold=bell((d-.151)/widthA)*.028/widthA+bell((d+.104)/widthB)*.012/widthB;
 gold+=.25*bell((d+.23)*14.)*max(0.,veil);
 gold*=clamp(.48+2.2*n(s*10.)+n(vec2(d*210.,s.x*9.))+.48*flake,0.,1.);
 vec3 col=vec3(.003,.009,.022)+vec3(.003,.021,.041)*(.5+n(p*3.));
 col+=mix(vec3(.002,.152,.232),vec3(.42,.89,.88),smoothstep(.53,1.,pigment))*pigment*pigment;
 col+=vec3(.007,.062,.105)*sq(max(0.,veil))*(1.-.6*pigment);
 col*=.82+.42*veil;
 col+=gold*vec3(1.35,.49,.089)*(1.+flake);
 float key=bell((p.x+.27+p.y*.34)*1.65);
 col*=.32+1.19*key;
 // Tiny trapped bubbles. Keep all rims and glints inside each cell.
 vec2 cell=(p+.024*cs+.013*vec2(veil*.18,0.))*18.;
 vec2 uv=fract(cell)-.5;
 uvec2 id=uvec2(ivec2(floor(cell)));
 vec4 seeds=hash4(uvec4(0,248,613,884)+id.x+id.y*9181u);
 if(seeds.x>.77){
   vec2 f=uv+.56*(seeds.yz-.5);
   float radius=.022+.095*sq(seeds.w);
   float dist=length(f);
   float aa=px*17.;
   float rim=1.-smoothstep(radius-aa,radius+aa,dist);
   vec2 light=vec2(-.45,.52);
   col*=1.-rim*(.3+.52*smoothstep(0.,radius,dist));
   col+=vec3(.7,.87,1.)*(bell(length(f-radius*light)/(.21*radius+aa))+.23*bell(length(f+radius*light)/(.32*radius+aa)))*radius/(radius+aa);
 }
 col=mix(col,col.bgr*vec3(1.4,.55,.63)+gold*vec3(.9,.41,.02),uOpen);
 if(uLightMode==2)col*=vec3(1.55,1.11,.72)*(.26+2.*bell((p.y-.2)*6.));
 if(uLightMode==3)col=col*.67+vec3(.6,.76,.89)*bell(length(p)*2.)*exp(-4.*pigment);
 // Brass stylus and surface depression
 vec2 b=turn(p-pos,-.64);
 if(b.x>-.17 && abs(b.y+.1*b.x)<.18+.48*max(0.,b.x)){
 float r=length(b);
 float shaft=.008+.029*smoothstep(-.045,.26,b.x);
 float h=b.y/shaft;
 float shadow=bell((b.y+.015+.22*b.x)/(.023+.24*abs(b.x)))*smoothstep(-.03,.03,b.x);
 col*=1.-.76*shadow;
 col*=1.-.9*bell(r*57.);
 vec2 v=(p-pos)/max(r,.0001);
 float crest=r+.004*dot(v,dir);
 float bow=dot(v,dir);
 col+=vec3(.38,.64,.85)*bell((crest-.032)*235.)*smoothstep(.26,.99,bow)*(.38+.34*v.y);
 col*=1.-.58*bell((crest-.025)*182.)*smoothstep(-.1,1.,bow);
 col+=bell((crest-.015)*540.)*(.024+.86*bell((v.x+.68)*4.))*vec3(.83,.92,1.);
 col+=bell((crest-.022)*190.)*.12*max(0.,v.y)*vec3(.88,.57,.34);
 col+=bell((b.y+.016)*119.)*bell((b.x+.036)*21.)*vec3(.135,.068,.023);
 float blur=px+.004*smoothstep(.19,.61,b.x);
 float edge=length(vec2(min(b.x,0.),b.y))-shaft;
 if(edge<blur){
 // Turned brass, narrow recessed collars, cool bounce below the key.
 float lathe=b.x+.006*(1.-h*h);
 float groove=bell((lathe-.236)*456.)+bell((lathe-.252)*456.);
 float lip=bell((lathe-.240)*591.)+bell((lathe-.256)*591.);
 h+=.05*groove;
 vec3 metal=vec3(.82,.37,.106)*(.027+.46*bell((h-.45)*2.8)+.17*bell((h+.81)*7.));
 metal+=vec3(1.7,1.28,.78)*bell((h-.57)*9.)+vec3(.16,.25,.32)*bell((h+.68)*14.);
 metal*=.63+.34*smoothstep(0.,.16,b.x)+.08*flake;
 metal*=1.-.82*groove+.43*lip+.11*n(vec2(b.x*794.,h*2.));
 metal+=vec3(.21,.18,.11)*lip;
 metal+=vec3(.5,.69,.81)*bell((h+.23)*26.)*bell((b.x-.044)*16.);
 col=mix(col,metal,1.-smoothstep(-blur,blur,edge));
 }
 }
 col=film(col)+.012*flake;
 if(uLightMode==1)col=vec3(dot(col,vec3(.213,.715,.072)));
 fragColor=vec4(col,1.);
}
