#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Crimson oni blade cleave | ink and ember
// Original study f5bfb61, look reference Seedream v4.5 via fal.ai (no assets).
// See credit.md and THIRD_PARTY_NOTICES.md. Distance blends after Inigo Quilez.
// Original hash and value noise retained.
const float TAU=6.28318530718;
float hash21(vec2 p) {
    p = fract(p * vec2(234.34, 435.345));
    p += dot(p, p + 34.23);
    return fract(p.x * p.y);
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-4);
    return min(a, b) - h * h * k * 0.25;
}

const vec3 ink=vec3(.041,.026,.067), red=vec3(.93,.029,.108), fire=vec3(1.,.29,.117),
 hot=vec3(1.,.97,.83), brass=vec3(1.,.695,.26);
float aa,t,power,opening,start,span,R,light;
vec2 center;
float sq(float x){return x*x;}
float fill(float d){return 1.-smoothstep(-aa,aa,d);}
vec2 dir(float a){return vec2(cos(a),sin(a));}
vec2 perp(vec2 v){return vec2(-v.y,v.x);}
float box(vec2 p,vec2 b){vec2 d=abs(p)-b;return min(max(d.x,d.y),0.)+length(max(d,0.));}
float side(vec2 p,vec2 a,vec2 b){return dot(p-a,normalize(perp(b-a)));}
float tri(vec2 p,vec2 a,vec2 b,vec2 c){
 vec3 d=vec3(side(p,a,b),side(p,b,c),side(p,c,a));
 d*=sign(side(a,c,b)); return fill(max(max(d.x,d.y),d.z));
}
// Bilaterally cut lacquer crest. Work in the moving local frame.
vec3 oni(vec3 col,vec2 p){
 p.x=max(aa,abs(p.x));
 float x=p.x,y=p.y;
 float skull=max(max(x-63.+.38*abs(y+1.),abs(y+8.)-67.),x*.84-y-78.);
 float horn=max(max(38.+.33*(y-38.)-x,x-58.-.12*(y-38.)+.002*sq(y-45.)),38.-y);
 float ear=tri(p,vec2(41,21),vec2(91,42),vec2(48,-19));
 float cheek=tri(p,vec2(39,4),vec2(74,-6),vec2(18,-58));
 float shape=max(max(ear,cheek),fill(min(skull,horn)));
 vec3 c=ink;
 float mask=max(x-56.+.37*abs(y),abs(y+7.)-60.);
 c=mix(c,vec3(.61,.028,.102),fill(mask));
 c=mix(c,red,tri(p,vec2(0,3),vec2(0,53),vec2(37,51)));
 c=mix(c,fire,tri(p,vec2(0,19),vec2(9,36),vec2(0,49)));
 c=mix(c,ink,tri(p,vec2(0,21),vec2(4,34),vec2(0,40)));
 c=mix(c,brass,fill(horn+3.));
 c=mix(c,hot,fill(horn+3.)*fill(x-44.-.33*(y-38.)));
 c=mix(c,red,tri(p,vec2(47,14),vec2(82,35),vec2(56,2)));
 c=mix(c,ink,tri(p,vec2(6,1),vec2(67,36),vec2(32,-20)));
 c=mix(c,ink,tri(p,vec2(6,1),vec2(21,25),vec2(57,32)));
 c=mix(c,fire,tri(p,vec2(9,9),vec2(32,31),vec2(49,32)));
 c=mix(c,brass,tri(p,vec2(11,1),vec2(48,18),vec2(31,-8)));
 c=mix(c,hot,tri(p,vec2(14,1),vec2(43,14),vec2(30,-5)));
 c=mix(c,ink,fill(abs(x-28.)+.22*abs(y-3.)-2.3)*fill(abs(y-3.)-7.));
 c=mix(c,red,tri(p,vec2(23,-16),vec2(66,-7),vec2(37,-30)));
 c=mix(c,ink,tri(p,vec2(12,-23),vec2(55,-11),vec2(29,-36)));
 c=mix(c,fire,tri(p,vec2(0,8),vec2(15,-17),vec2(0,-12)));
 c=mix(c,ink,tri(p,vec2(1,-20),vec2(17,-14),vec2(12,-22)));
 float mouth=max(abs(y+39.-.012*x*x)-13.+.11*x,x-39.);
 c=mix(c,ink,fill(mouth));
 float tooth=abs(mod(x,10.)-5.);
 c=mix(c,brass,fill(mouth+2.)*fill(4.-abs(y+39.-.012*x*x)+1.45*tooth));
 c=mix(c,hot,tri(p,vec2(17,-26),vec2(28,-23),vec2(20,-48)));
 c=mix(c,hot,tri(p,vec2(26,-37),vec2(39,-33),vec2(43,-13)));
 c=mix(c,fire,tri(p,vec2(0,-61),vec2(24,-49),vec2(0,-56)));
 return mix(col,c,shape);
}
vec3 stage(vec2 p){
 float z=max(.3,1.+p.y*.0017);
 vec2 q=(p-vec2(610,125))/z;
 vec2 uv=mat2(.94,.342,-.342,.94)*vec2(q.x,q.y*1.85)/208.;
 float n=noise2(uv*5.)*.5+noise2(uv*18.)*.32+noise2(uv*77.)*.18;
 vec2 g=(.5-abs(fract(uv)-.5))*208.+.9*(n-.5);
 float gap=min(g.x,g.y);
 float tile=hash21(floor(uv));

 float fade=exp(-.000002*dot(p-vec2(620,400),p-vec2(620,400)));
 vec3 c=vec3(.045,.043,.097)+vec3(.13,.18,.25)*fade*(.29+.34*tile+.63*n);
 if(uLightMode==2)c+=vec3(.18,.158,.15)*exp(-sq((p.y-370.-p.x*.32)/170.))*n;
 if(uLightMode==3)c+=vec3(.32,.13,.12)*exp(-sq((p.x-693.)/307.))*smoothstep(400.,900.,p.y)*n;
 float d=length(q*vec2(.83,1.45));
 float line=min(abs(d-376.)-1.9,abs(d-390.)-.65);
 c+=vec3(.18,.102,.08)*fill(line)*smoothstep(.27,.6,n);
 float x=p.x-center.x;
 float foot=exp(-sq(x/430.)-sq((p.y-140.)/100.));
 c*=1.-.73*foot;
 float distx=(x+180.-210.*power);

 float streak=noise2(vec2(q.x*.03,q.y*.38))*.6+n*.65;
 float pool=exp(-sq(distx/320.)-sq((p.y-99.)/115.));
 c+=light*vec3(.77,.032,.071)*pool*(.15+streak*streak)*(.13+power);
 c+=vec3(.13,.15,.185)*fill(abs(gap-2.4)-.68)*fade*n;
 c=mix(c,ink*.75,fill(gap-1.55)*.88);
 return c;
}
// Overlapping scalloped lobes, with a rolled inner contour.
vec3 smoke(vec3 c,vec2 p,float seed){
 p.y-=.00082*sq(p.x)-.13*p.x;
 float d=length((p-vec2(127,16))*vec2(.16,1.))-23.,roll=1e3;
 float shade=1e3;
 for(int i=0;i<9;i++){
  float k=float(i), h=hash21(vec2(k,seed));
  float f=k/8.;
  float r=(21.+53.*h)*(.52+f*.78);
  vec2 v=p-vec2(36.*k,23.*f+r*.32+sin(t+k)*9.+f*f*22.+h*18.);
  d=smin(d,length(v)-r,9.);
  vec2 curl=v+vec2(.12,.21)*r;
  float theta=atan(curl.y,curl.x+1e-6)+3.14159;
  float swirl=length(curl)-r*(.24+.095*theta);
  float stroke=abs(swirl)-r*.06*sin(.5*theta);
  if(i%2==0)roll=min(roll,max(stroke,1.-min(theta,6.28-theta)*5.));
  shade=min(shade,length(v+vec2(.22,.49)*r)-r*.99);
 }
 d+=6.*noise2(p*.04)+2.*noise2(p*.08);
 vec3 a=mix(vec3(.49,.258,.325),vec3(.98,.717,.542),smoothstep(4.,94.,p.y));
 a=mix(a,vec3(.225,.135,.238),fill(shade)*.88);
 a=mix(a,ink,fill(roll)*.78);
 a=mix(a,ink,fill(-d-3.));
 a+=light*power*vec3(.37,.044,.025)*exp(-abs(p.y)*.027);
 return mix(c,a,fill(d)*(.07+.93*power));
}
vec3 ornament(vec3 col,vec2 p){
 float x=p.x,y=p.y;
 float grip=box(p-vec2(174,0),vec2(125,18))-3.;
 float guard=length((p-vec2(51,0))*vec2(2.6,1.))-55.;
 float metal=min(min(box(p-vec2(16,0),vec2(22,19)),box(p-vec2(79,0),vec2(10,22))),box(p-vec2(296,0),vec2(13,21)))-2.;
 float d=min(grip,min(guard*.39,metal));
 vec3 a=mix(ink,vec3(.21,.176,.265),smoothstep(-7.,17.,y));
 float weave=abs(mod(x-87.,28.)-14.)+.9*abs(y);
 a=mix(a,red,fill(weave-10.));
 a=mix(a,brass,fill(weave-6.));
 a=mix(a,ink,fill(abs(mod(x+y*.91,28.)-14.)-1.5));
 float cord=abs(mod(x-87.,28.)-14.)+.9*abs(y);
 a+=vec3(.19,.13,.09)*fill(abs(cord-14.)-.8)*smoothstep(-5.,11.,y);
 float l=y+(uLightMode==2?9.:-2.);
 vec3 gold=mix(vec3(.49,.17,.054),brass,fill(-l));
 gold=mix(gold,hot,fill(abs(l-11.)-3.));
 gold=mix(gold,ink,fill(abs(metal+4.)-1.));
 a=mix(a,gold,fill(metal));
 vec3 g=mix(brass,vec3(.56,.184,.056),fill(x-50.));
 g=mix(g,ink,fill(guard+7.));
 g=mix(g,brass,fill(abs(guard+13.)-1.6));
 g=mix(g,hot,fill(abs(guard+4.)-2.)*fill(20.-y));
 g=mix(g,brass,fill(abs(x-51.)*2.6+abs(y)-14.));
 g=mix(g,red,fill(abs(x-51.)*2.6+abs(y)-8.));
 g=mix(g,brass,fill(length(vec2(x-51.,abs(y)-27.))-3.4));
 a=mix(a,g,fill(guard));
 return mix(mix(col,ink,fill(d-3.)),a,fill(d));
}
void main(){
 t=TAU*fract(uTime/3.);
 power=.5-.5*cos(t);
 opening=clamp(uOpen,0.,1.);
 light=uLightMode==1?0.:(uLightMode==3?1.28:1.);
 R=447.+20.*opening;
 start=1.61-.29*sin(t+.75);
 span=2.55+1.04*power+.08*opening;
 center=vec2(648.,452.-26.*power);
 float scale=max(1200./uResolution.x,900./uResolution.y);
 if(uCamMode==1)scale*=.405;
 aa=.81*scale;
 vec2 p=(gl_FragCoord.xy-.5*uResolution)*scale+vec2(600,450);
 float crest=start+.414*span;
 vec2 aspect=vec2(1.,.69);
 vec2 face=center+aspect*dir(crest)*(R-115.);
 if(uCamMode==1)p+=face-vec2(600,450);
 vec3 c=stage(p);
 for(int i=0;i<2;i++){
  float s=i==0?-1.:1.;
  vec2 v=p-vec2(604.+s*(67.+82.*power),107.);
  v.x*=s;
  c=smoke(c,v/(.64+.34*power+.07*opening),s+4.);
 }
 // Radiating flecks where the arc skims the tile plane.
 vec2 dust=p-vec2(610.,112.);
 for(int i=0;i<34;i++){
  float k=float(i);
  float age=fract(t/TAU*2.+hash21(vec2(k,17.)));
  float sideX=i%2==0?-1.:1.;
  vec2 travel=vec2(sideX*(172.+266.*hash21(vec2(k,9.))),-45.+283.*sq(hash21(vec2(k,7.))));
  vec2 loc=vec2(78.*sideX,0.)+travel*age;
  loc.y-=74.*age*age;
  vec2 normal=normalize(vec2(travel.x,travel.y-148.*age));
  vec2 v=dust-loc;
  float lengthPx=(8.+48.*hash21(vec2(k,13.)))*sin(age*3.14159)*power;
  float hit=abs(dot(v,perp(normal)))+.08*abs(dot(v,normal))-.08*lengthPx;
  c=mix(c,i%3==0?hot:fire,fill(hit)*power*smoothstep(0.,12.,lengthPx)*smoothstep(22.,50.,112.+loc.y));
 }
 vec2 q=(p-center)/aspect;
 float a=mod(atan(q.y,q.x+1e-6)+TAU,TAU);
 float u=(a-start)/span;
 float f=clamp(u,0.,1.);
 float env=max(0.,sin(3.14159265*f));
 float r=length(q),b=R-r;
 float pulse=exp(-sq(sin(3.14159265*u-.5*t)/.52))*env;
 float w=36.*(1.-f)+(155.+45.*power+28.*opening)*env*(1.24-.45*f);
 float flow=900.*u-50.*sin(t)-27.*sin(2.*t);
 float n=noise2(vec2(flow*.038,1.4))+.48*noise2(vec2(flow*.098,6.))+.2*noise2(vec2(flow*.26,8.))-.84;
 float bounds=max(-u,u-1.)*1200.;
 float edge=b+env*(n*12.+3.);
 float inside=w-b+env*(n*22.+12.*sin(34.*u+t));
 float sdf=max(bounds,-min(edge,inside));
 c+=light*vec3(.6,.018,.046)*exp(-max(0.,max(bounds,abs(edge)))/44.)*(.4+power*.6);
 // Individual tapered speed strokes share the same polar projection.
 for(int i=0;i<31;i++){
  float k=float(i),h=hash21(vec2(k,3.));
  float v=.08+.84*hash21(vec2(k,5.))+.05*sin(t+k);
  float z=(u-v)/(.04+.18*h);
  float strip=i<14?b+env*(18.+73.*h+z*21.):b-w*(.62+.8*h+.25*z);
  float width=(1.-z*z)*(1.5+mod(k,5.)*1.6)*env;
  c=mix(c,i%4==0?fire:(i%3==0?ink:red),fill(max(abs(strip)-width,bounds))*smoothstep(0.,1.,width));
 }
 vec3 body=mix(vec3(.24,.012,.081),red,fill(b-w*.74+n*27.*env));
 body=mix(body,vec3(.66,.014,.09),fill(b-w*.51+env*31.*n));
 body=mix(body,fire,fill(b-w*.28+env*48.*n));
 // Shear the pigment down the length of the stroke.
 float v=b/max(w,1.);
 vec2 grain=vec2(u*16.-sin(t),v*10.+sin(31.*u+t)*.54+n*.34);
 float curl=noise2(grain)+.43*noise2(grain*2.8);
 body=mix(body,ink, smoothstep(.88,.96,curl)*smoothstep(.48,.75,v)*.86);
 body=mix(body,fire,smoothstep(.91,.96,curl)*smoothstep(.27,.32,v)*(1.-smoothstep(.56,.77,v)));
 float rim=edge-(.135*w+env*(12.+36.*n+8.*pulse));
 body=mix(body,ink,fill(abs(rim-5.)-2.4*env));
 body=mix(body,hot,fill(rim));
 body=mix(body,red,fill(edge-3.*env));
 c=mix(mix(c,ink,fill(sdf-3.)),body,fill(sdf));
 vec2 m=p-face;
 vec2 axis=dir((crest-3.14159)*.55-.19);
 c=oni(c,vec2(dot(m,axis),dot(m,perp(axis)))/(.76+.29*power));
 vec2 anchor=center+aspect*dir(start)*(R-18.);
 vec2 tangent=normalize(-perp(dir(start))*aspect);
 vec2 h=p-anchor;
 c=ornament(c,vec2(dot(h,tangent),dot(h,perp(tangent))));
 for(int i=0;i<92;i++){
  float k=float(i),rnd=hash21(vec2(k,12.));
  float life=fract(t/TAU+hash21(vec2(k,11.)));
  float phase=start+(.08+.85*rnd)*span+.31*life;
  vec2 v=dir(phase);
  vec2 pos=center+aspect*v*(R+life*(38.+114.*hash21(vec2(k,6.)))*(i%3==0?-1.55:1.));
  vec2 delta=p-pos,ax=dir(phase+1.13+.48*sin(t+k));
  float size=(6.+27.*sq(hash21(vec2(k,4.))))*sq(sin(life*3.141593));
  size*=smoothstep(7.,42.,min(min(pos.x,1200.-pos.x),min(pos.y,900.-pos.y)));
  size*=smoothstep(95.,137.,length(pos-face));
  float y=dot(delta,perp(ax));
  float d=abs(dot(delta,ax))*.30+abs(y)-size*.28;
  c+=light*vec3(.31,.009,.016)*exp(-length(delta)*.08)*size*.055;
  c=mix(c,y>0.?red:(i%3==0?hot:fire),fill(d)*smoothstep(0.,3.,size));
 }
 if(uLightMode==2)c*=vec3(.88,.77,.89)+.32*smoothstep(650.,1090.,1200.-p.x);
 if(uLightMode==3)c+=vec3(.14,.05,.06)*smoothstep(330.,900.,p.y);
 if(uLightMode==1)c=vec3(dot(c,vec3(.33,.55,.12))*.87);
 fragColor=vec4(clamp(c,.023,.986),1.);
}
