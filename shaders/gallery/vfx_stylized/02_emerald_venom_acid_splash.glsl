#version 300 es
precision highp float;
precision highp int;

// Stylized cel-shaded 3D emerald acid-lime toxic venom splash crown erupting from
// a bubbling puddle on an ink-grouted charcoal arena floor, with levitating
// ink-outlined acid droplets and lime/violet toxic smoke curls.
// uTime: 3-second seamless loop; uOpen: 0..1 erupts taller splash crown & wider droplets.

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// Material IDs
const float MAT_FLOOR   = 1.0;
const float MAT_ACID    = 2.0;
const float MAT_DROPLET = 3.0;
const float MAT_SMOKE   = 4.0;

// -----------------------------------------------------------------------------
// Hash & Procedural Noise
// -----------------------------------------------------------------------------
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = rot * p * 2.03 + vec2(11.3, 7.1);
        a *= 0.5;
    }
    return v;
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

// -----------------------------------------------------------------------------
// SDF Primitives & Smooth Boolean Ops
// -----------------------------------------------------------------------------
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-5);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}
// Original study credits: credit.md#shader-vfx-stylized-lib-02-emerald-venom-acid-splash
// Hash: David Hoskins. Distance blends and tetrahedral normal: Inigo Quilez.
// ACES fit: Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
float ph, burst, op, height, spread;
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float angle(vec2 v){return atan(v.y,v.x+1e-7);}
float shoreline(vec2 q){
 float a=angle(q);
 return length(q)-1.15-.11*sin(3.*a+.8)-.098*sin(5.*a)-.06*sin(9.*a+1.)-.032*cos(15.*a)-.028*burst;
}
// Locate the seven local crests on the same warped azimuth as the sheet.
vec4 tips[7];
void buildLip(){
 for(int i=0;i<7;i++){
   float peak=(float(i)+.25)*TAU;
   float a=peak/7.,h=1.;
   for(int k=0;k<8;k++){
     a=(peak-.72*sin(3.*a+.5)-.45*h-.37*sin(ph))/7.;
     h=1.+.13*sin(3.*a+.32+sin(ph)*.32)+.08*sin(5.*a-ph)+
       (.19+.29*burst)*(.8+.34*sin(4.*a+1.));
   }
   h-=.035/height;
   float r=.165+.23*exp(-h*9.)+spread*sq(h)/(1.+.41*(h-.93+sqrt(sq(h-.93)+.008)))+
     (.035+.019*sin(11.*a-2.*h+.5*sin(ph))+.041*cos(3.*a+.8*h))*smoothstep(.03,.78,h)+.012*sin(13.*h-3.*ph+2.*a);
   vec2 q=r*vec2(cos(a),sin(a))+vec2(.074*sin(3.8*h-ph),.052*cos(4.*h-ph))*h;
   tips[i]=vec4(q.x,h*height,q.y,.049+.021*sin(3.*a+ph));
 }
}
float field(vec3 p){
 float y=p.y;
 vec2 q=p.xz;
 float d=y-.09;
 if(y<.27){
   float edge=shoreline(q);
   float r=length(q);
   float wave=.014*sin(17.*r-3.*ph+.55*sin(4.*angle(q)))*exp(-r);
   d=smax(edge,y-.064-wave,.055);
   for(int i=0;i<14;i++){
     float f=float(i),a=2.4*f;
     vec2 b=vec2(cos(a),sin(a))*(.49+.5*fract(f*.358+.11));
     float br=(.045+.089*fract(f*.634+.17))*(.77+.23*sin(ph*2.+f));
     d=smin(d,length(p-vec3(b.x,.046,b.y))-br,.032);
     vec2 off=vec2(sin(a),-cos(a));
     b+=off*(br+.033);
     d=smin(d,length(p-vec3(b.x,.058,b.y))-.28*br,.012);
     b+=vec2(off.y,-off.x)*(.05+.02*sin(f));
     d=smin(d,length(p-vec3(b.x,.059,b.y))-.16*br,.008);
   }
 }
 float h=clamp(y/height,0.,2.1);
 q-=vec2(.074*sin(3.8*h-ph),.052*cos(4.*h-ph))*h;
 float a=angle(q), r=length(q);
 float fold=sin(7.*a+.72*sin(3.*a+.5)+.45*h+.37*sin(ph));
 float ribs=.035*fold+.019*sin(11.*a-2.*h+.5*sin(ph))+.041*cos(3.*a+.8*h);
 float rim=1.+.13*sin(3.*a+.32+sin(ph)*.32)+.08*sin(5.*a-ph)+
 (.19+.29*burst)*sq(sq(.5+.5*fold))*(.8+.34*sin(4.*a+1.));
 float radius=.165+.23*exp(-h*9.)+spread*sq(h)/(1.+.82*(.5*(h-.93+sqrt(sq(h-.93)+.008))))+
 ribs*smoothstep(.03,.78,h)+.012*sin(13.*h-3.*ph+2.*a);
 float wall=.026+.108*(1.-smoothstep(.09,.78,h))+.024*exp(-sq((rim-h)*13.));
 float shell=max(r-radius-wall,(radius-r-wall)*smoothstep(.02,.28,h)-.25*(1.-smoothstep(.02,.28,h)));
 // Rounded liquid roll, widening where the tip decelerates.
 float cup=smax(shell,(y-height*rim)*.21,.076);
 if(y>height*.48){
   for(int i=0;i<7;i++)cup=smin(cup,length(p-tips[i].xyz)-tips[i].w,.061);
 }
 return smin(d,cup,.105);
}
vec3 normalAt(vec3 p){
 vec2 k=vec2(1,-1);
 float e=.0016;
 vec3 n=k.xyy*field(p+e*k.xyy)+k.yxy*field(p+e*k.yxy)+k.yyx*field(p+e*k.yyx)+k.xxx*field(p+e*k.xxx);
 return n/max(length(n),1e-7);
}
vec3 ink=vec3(.009,.006,.022);
vec3 venom(vec3 p,vec3 n,vec3 v,vec3 light,float occ,bool bead){
 float facing=sat(dot(n,v)), l=dot(n,light);
 vec3 r=reflect(-v,n);
 float fres=.035+.965*pow(1.-facing,5.);
 float thin=bead?.6:smoothstep(.25,1.6,p.y);
 float a=angle(p.xz);
 float vein=a+.12*sin(4.*a+p.y*3.-ph)+.11*sin(8.*p.y-2.*ph+a);
 float curl=fbm2(vec2(vein*9.,2.3*p.y+.4*sin(4.*a-ph-p.y*5.)));
 float seam=smoothstep(2.4,3.1,abs(a));
 curl=mix(curl,.5,seam);
 float lit=.54*l+.14*n.y+.1*thin+.13*sin(p.y*7.-ph*2.+n.x*3.)-.19;
 if(!bead){
    lit+=(curl-.5)*.72*smoothstep(.1,.6,p.y);
    lit+=.12*cos(length(p.xz)*12.-ph*2.+.7*sin(5.*a)+.6*cos(3.*a))-.13+.28*(fbm2(p.xz*5.)-.5)*(1.-smoothstep(.08,.19,p.y));
 }
 vec3 c=mix(vec3(.002,.023,.037),vec3(.004,.255,.067),smoothstep(-.21,-.15,lit));
 c=mix(c,vec3(.056,.75,.015),smoothstep(.12,.18,lit));
 c=mix(c,vec3(.64,1.26,.034),smoothstep(.52,.57,lit));
 c*=.49+.48*thin+.21*n.y;
 if(!bead){
    float bank=shoreline(p.xz);
    float pool=1.-smoothstep(.075,.155,p.y);
    c+=vec3(.38,.69,.016)*pool*exp(-sq((bank+.063)*18.));
    c+=vec3(.44,.73,.012)*smoothstep(.62,.69,curl)*thin;
 }
 c+=vec3(.42,.84,.015)*smoothstep(.45,.54,dot(n,normalize(vec3(.34,-.9,.4))))*thin;
 c=mix(c,vec3(.36,.047,.84),smoothstep(.55,.66,r.x)*smoothstep(.1,.68,1.-facing));
 c+=vec3(.32,.92,.51)*fres*2.;
 float gloss=dot(light,r);
 c+=vec3(.78,1.,.7)*(.19*smoothstep(.80,.85,gloss)+2.3*smoothstep(.945,.968,gloss));
 c+=vec3(.45,1.,.68)*smoothstep(.93,.98,dot(r,normalize(vec3(.28,.73,-.66))));
 // Narrow caustic just inside the pigment contour.
 c+=vec3(.28,.62,.014)*exp(-sq((facing-.39)*13.))*smoothstep(-.5,.65,-n.y);
 if(!bead && p.y<.16){
   float wash=fbm2(5.*p.xz+vec2(.32*sin(ph),.32*cos(ph)));
   float poolFade=1.-smoothstep(.085,.16,p.y);
   c*=mix(1.,.69+.44*wash+.25*sin(length(p.xz)*15.-ph*3.+wash*6.),poolFade);
   c+=vec3(.19,.49,.017)*poolFade*smoothstep(.61,.67,wash);
 }
 c*=occ;
 c*=.57+.43*smoothstep(.19,.47,facing);
 if(uLightMode==1)c=vec3((.13+.49*sat(l)+.11*n.y+.32*fres+.23*smoothstep(.92,.95,gloss))*occ);
 return mix(ink,c,smoothstep(.145,.30,facing));
}
vec3 stage(vec3 p,vec3 light){
 vec2 q=rot2(.29)*p.xz;
 float r=length(q),edge=shoreline(p.xz);
 vec2 tile=q/1.22+.38;
 float grain=fbm2(q*14.);
 vec2 cell=abs(fract(tile)-.5);
 float gap=.5-max(cell.x,cell.y)+.019*(grain-.46);
 vec3 base=vec3(.029,.024,.059)*(.51+grain+.26*hash12(floor(tile)));
 base+=vec3(.12,.027,.19)*exp(-length(q-vec2(1.8,.5)));
 base+=vec3(.04,.36,.065)*exp(-2.7*max(0.,edge))*(.45+grain);
 base*=mix(.22,1.,smoothstep(.007,.014,gap))+.54*exp(-sq((gap-.018)*130.));
 base*=.34+.66*smoothstep(0.,.12,edge);
 float t=.035,sh=1.;
 for(int i=0;i<28;i++){
   float h=field(p+t*light);
   sh=min(sh,9.*h/t);
   if(h<.001||t>3.)break;
   t+=max(.015,h*.67);
 }
 base*=.53+.47*smoothstep(.0,.5,sh);
 return mix(base,vec3(.024,.011,.052),smoothstep(2.,5.,r));
}
vec3 mist(vec2 q,vec3 bg){
 float y=q.y;
 float a=q.x<0.?0.:2.2;
 q.x=abs(q.x)-.92-.32*y-.18*sin(y*4.-ph+a);
 vec2 u=vec2(q.x*3.,y*2.5+a);
 u+=vec2(.48*sin(u.y*2.-ph+a),.53*cos(u.x+ph));
 vec2 drift=vec2(.45*sin(ph+a),.54*cos(ph+a));
 u+=1.9*vec2(fbm2(u+drift),fbm2(u*.91-drift));
 float w=fbm2(u+drift);
 float den=(w-.30)*1.9-abs(q.x+.35*(w-.5))*.89;
 float fade=smoothstep(-.06,.34,y)*(1.-smoothstep(.75,2.3,y));
 vec3 f=mix(vec3(.27,.058,.61),vec3(.25,.84,.32),sat(w*1.56-.58*y));
 return mix(bg,f,fade*(1.-exp(-1.4*max(0.,den)))*.57);
}
vec3 aces(vec3 x){return (x*(2.51*x+.03))/(x*(2.43*x+.59)+.14);}
void main(){
 ph=TAU*fract(uTime/3.);
 op=sat(uOpen);
 burst=.5+.5*cos(ph-2.38);
 height=.63+(.55+.15*op)*burst;
 spread=.35+.19*burst+.07*op;
 buildLip();
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/min(uResolution.x,uResolution.y);
 float tilt=uCamMode==2?1.13:uCamMode==1?.20:.354;
 vec3 v=vec3(0,sin(tilt),cos(tilt)),up=vec3(0,v.z,-v.y);
 vec3 focus=vec3(0,.99,0);
 float scale=3.45+.46*op;
 if(uCamMode==1){scale=1.49;focus.y=height*.95;}
 if(uCamMode==2){scale=4.35;focus.y=.41;}
 vec3 ro=focus+scale*(vec3(uv.x,0,0)+uv.y*up)+5.*v;
 vec3 light=normalize(vec3(-.64,.74,.39));
 if(uLightMode==2)light=normalize(vec3(.93,.22,.29));
 if(uLightMode==3)light=normalize(vec3(.32,.46,-.93));
 float floorT=ro.y/v.y;
 vec3 floorP=ro-floorT*v;
 float stop=floorT;
 vec3 bn=vec3(0);
 float halo=1.,contact=1.;
 // Analytic flight paths, depth-tested against the sheet.
 for(int i=0;i<44;i++){
   float f=float(i),seed=hash12(vec2(f,7.));
   float a=f*2.4+.3*seed+3.92;
   float t=fract(ph/TAU-.09-.37*seed+.19*sin(f*7.));
   float life=.47+.17*hash12(vec2(3.,f));
   t/=life;
   float rad=(.014+.087*pow(hash12(vec2(f,19.)),3.))*smoothstep(0.,.12,t)*(1.-smoothstep(.95,1.12,t));
   if(rad<.0004)continue;
   float flight=min(t,1.);
   float rr=.35+(1.14+.50*seed+.21*op)*flight*(1.42-.42*flight);
   float y=(1.-t)*(.64+(3.35+3.21*hash12(vec2(f,9.))+.76*op)*t);
   vec3 c=vec3(rr*cos(a),max(rad*.22,y),rr*.59*sin(a));
   contact=min(contact,length(c.xz-floorP.xz)/(rad+.025)+c.y*2.);
   float squash=1.-.78*smoothstep(.985,1.,t);
   c.y=max(c.y,squash*rad);
   vec3 m=vec3(1.,1./squash,1.);
   vec3 b=(ro-c)*m,dir=v*m;
   float tc=dot(b,dir)/dot(dir,dir);
   vec3 delta=b-tc*dir;
   float ds=length(delta)-rad;
   if(tc<floorT+.01)halo=min(halo,ds);
   if(ds<0.){
     float hit=tc-sqrt(max(0.,rad*rad-dot(delta,delta))/dot(dir,dir));
     if(hit<stop){stop=hit;bn=normalize((b-hit*dir)*m);}
   }
 }
 float t=2.7;
 bool hit=false;
 if(abs(ro.x)<1.63)for(int i=0;i<150;i++){
   if(t>min(stop,7.35))break;
   vec3 p=ro-t*v;
   float d=field(p);
   halo=min(halo,d);
   if(d<.00075){hit=true;break;}
   t+=.53*d;
 }
 vec3 col;
 if(hit){
   vec3 p=ro-t*v,n=normalAt(p);
   float occ=.54+.46*sat(field(p+n*.068)/.058);
   col=venom(p,n,v,light,occ,false);
   if(p.y<.032)col=mix(ink,col,smoothstep(.004,.032,p.y));
 }else if(stop<floorT)col=venom(ro-stop*v,bn,v,light,1.,true);
 else{
   col=stage(floorP,light)*(.39+.61*smoothstep(.7,1.65,contact));
   col=mist((ro-5.*v).xy,col);
   col=mix(ink,col,smoothstep(.004,.011,halo));
 }
 col*=1.-.37*dot(uv,uv);
 col=sqrt(max(vec3(0),aces(max(col,vec3(.005)))));
 if(uLightMode==1)col=vec3(dot(col,vec3(.21,.72,.07)));
 fragColor=vec4(min(col,vec3(.986)),1.);
}
