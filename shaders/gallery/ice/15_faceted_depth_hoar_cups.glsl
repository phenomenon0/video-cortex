#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ice-lib-15-faceted-depth-hoar-cups
// Faceted depth hoar cups: interlocking 3D cluster of hollow, concentrically
// stepped hexagonal hopper ice crystals formed by kinetic vapor-gradient
// metamorphism. Snow bed with sharp planar facets, icy transmission and
// a moving inspection light.
// Standard uniforms: uResolution, uTime, uOpen, uLightMode, uCamMode.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;

// -----------------------------------------------------------------------------
// Math & NaN-safe helpers

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

// Hash without Sine (adapted from David Hoskins)
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash21(vec2 p) {
    vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}
float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}
vec3 acesFilm(vec3 x) {
    vec3 y = x / (1.0 + 0.04 * x);
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp(((y * (a * y + b)) / max(y * (c * y + d) + e, vec3(1e-5))) * 0.96, 0.0, 0.992);
}
// Narkowicz filmic curve above. All dimensions relative to the largest cup.
float sat(float a){return clamp(a,0.,1.);}
float sq(float a){return a*a;}
vec3 planes(vec2 p){return vec3(p.x,.5*p.x+.8660254*p.y,.5*p.x-.8660254*p.y);}
float hi(vec3 p){return max(max(p.x,p.y),p.z);}
float lo(vec3 p){return min(min(p.x,p.y),p.z);}
vec2 face(vec3 q){
 vec3 a=abs(q);
 if(a.x>=max(a.y,a.z))return vec2(sign(q.x),0);
 return a.y>a.z?sign(q.y)*vec2(.5,.8660254):sign(q.z)*vec2(.5,-.8660254);
}
struct Grain{vec3 base;float r;vec3 axis;float height;};
Grain grain(int i){
 vec3 p;vec3 d;float h;
 if(i==0){p=vec3(-.15,.22,.378);d=vec3(.23,-.41,1);h=.67;}
 else if(i==1){p=vec3(.53,.02,.222);d=vec3(.1,.47,1);h=.52;}
 else if(i==2){p=vec3(-.59,.15,.241);d=vec3(-.25,-.27,1);h=.49;}
 else if(i==3){p=vec3(.21,-.42,.174);d=vec3(.8,-.23,1);h=.32;}
 else if(i==4){p=vec3(-.39,-.41,.17);d=vec3(-.13,.16,1);h=.34;}
 else if(i==5){p=vec3(.19,.87,.184);d=vec3(.6,-.49,1);h=.48;}
 else if(i==6){p=vec3(-.72,.73,.293);d=vec3(.25,.3,1);h=.66;}
 else if(i==7){p=vec3(.78,-.49,.189);d=vec3(.25,-.52,1);h=.49;}
 else if(i==8){p=vec3(-.85,-.48,.184);d=vec3(.4,-1.,1);h=.4;}
 else if(i==9){p=vec3(1.046,.65,.28);d=vec3(-.25,.5,1);h=.59;}
 else if(i==10){p=vec3(-.24,-.83,.181);d=vec3(.65,.49,1);h=.4;}
 else {p=vec3(.04,1.38,.235);d=vec3(-.15,.27,1);h=.46;}
 return Grain(vec3(p.xy,-.008),p.z,normalize(d),h);
}
struct Hit{float t;vec3 n;vec3 uv;float edge;float layer;float id;};
void crystal(vec3 o,vec3 v,int i,inout Hit hit){
 Grain g=grain(i);
 vec3 off=o-g.base-g.axis*g.height*.5;
 float b=dot(off,v);
 if(dot(off,off)-b*b>sq(g.r*1.42)+sq(g.height*.5))return;
 float id=float(i);
 vec3 x=normalize(cross(g.axis,vec3(0,1,0)));
 vec3 y=cross(g.axis,x);
 vec2 turn=rot2(1.27*id+.18)*vec2(1,0);
 mat3 basis=mat3(x*turn.x+y*turn.y,y*turn.x-x*turn.y,g.axis);
 vec3 q=(o-g.base)*basis,d=v*basis;
 vec3 a=planes(q.xy),w=planes(d.xy);
 // Faces advance at different rates but retain the six prism directions.
 vec3 rates=.86+.24*vec3(hash22(vec2(id+3.,4.)),hash11(id+23.));
 a/=rates;w/=rates;
 vec3 inv=1./mix(w,vec3(.000001),lessThan(abs(w),vec3(.000001)));
 float iz=1./(abs(d.z)<.000001?.000001:d.z);
 float count=7.+floor(hash11(id+7.)*5.);
 vec2 fracture=vec2(.38,.18+hash11(id+44.)*.53);
 float limit=g.height+g.r*(.2+.56*hash11(id+6.));
 float denom=d.z+dot(fracture,d.xy);
 float split=(limit-q.z-dot(fracture,q.xy))/(abs(denom)<.000001?.000001:denom);
 float z=0.,r=.18*g.r;
 float wall=g.r*mix(.046,.023,sat(uOpen));
 for(int j=0;j<12;j++){
  float k=float(j);
  if(k>=count)break;
  float f=(k+1.)/count;
  float top=g.height*(f+(f<1.?.68*(hash11(k+id*14.+3.)-.5)/count:0.));
  float outer=g.r*(.18+.82*(f+(f<1.?.78*(hash11(k+id*17.+9.)-.5)/count:0.)));
  float inner=j<=1?0.:r-wall;
  // Intersect the annular prism between consecutive deposition fronts.
  vec3 mid=-a*inv,span=abs(inv)*outer;
  float nearT=hi(mid-span),farT=lo(mid+span);
  float t=max(nearT,(d.z<0.?top-q.z:z-q.z)*iz);
  float end=min(farT,(d.z<0.?z-q.z:top-q.z)*iz);
  bool cut=denom<0. && split>t;
  if(denom<0.)t=max(t,split);else end=min(end,split);
  bool cap=t>nearT,inside=false;
  if(t<end && t<hit.t){
   if(hi(abs(a+w*t))<inner){
    t=lo(mid+abs(inv)*inner);cap=false;cut=false;inside=true;
   }
   if(t<end && t<hit.t){
    vec3 pt=q+d*t;
    vec3 proj=planes(pt.xy)/rates;
    float radius=hi(abs(proj));
    vec2 normal=face(proj);
    float along=dot(pt.xy,vec2(-normal.y,normal.x));
    vec3 n=cap?vec3(0,0,-sign(d.z)):vec3(normal*(inside?-1.:1.),0);
    if(cut)n=normalize(vec3(fracture,1));
    vec3 order=abs(proj);
    float corner=2.*radius+lo(order)-dot(order,vec3(1));
    float edge=cap?min(radius-inner,outer-radius):min(min(top-pt.z,pt.z-z),corner);
    hit=Hit(t,basis*n,vec3(along,cap?radius:pt.z,cap?0.:inside?-1.:1.)/vec3(g.r,g.r,1),min(edge,abs(limit-pt.z-dot(fracture,pt.xy)))/g.r,f,id);
   }
  }
  z=top;r=outer;
 }
}
vec3 light;
float shadow(vec3 p,int skip){
 float s=1.;
 for(int i=0;i<12;i++){
  if(i==skip)continue;
  Grain g=grain(i);
  vec3 delta=g.base+.72*g.height*g.axis-p;
  float t=max(0.,dot(delta,light));
  float r=length(delta-light*t);
  s*=mix(.27,1.,smoothstep(.43*g.r,1.13*g.r+t*.23,r));
 }
 return s;
}
vec3 grains(vec2 p){
 vec2 u=p*13.;
 float a=5.,b=5.;vec2 seed=vec2(0),r=seed;
 for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
  vec2 cell=floor(u)+vec2(i,j);
  vec2 delta=cell+.09+.82*hash22(cell)-u;
  float l=dot(delta,delta);
  if(l<a){b=a;a=l;seed=cell;r=delta;}else b=min(b,l);
 }
 vec3 n=normalize(vec3(hash22(seed+43.)-.5,.38)+vec3(sign(r)*.22,0));
 float lit=.12+.68*sat(dot(n,light))+2.*pow(sat(dot(n,normalize(light+vec3(0,-.5,1)))),38.);
 return vec3(.36,.59,.8)*lit*(.45+.55*smoothstep(.0,.16,b-a))*(.25+.75*vnoise2(p*3.));
}
vec3 snow(vec2 p){
 vec2 q=p+.015*vec2(vnoise2(p*27.),vnoise2(p*25.+7.));
 vec3 c=grains(q*1.6)*.46+grains(q*4.)*.45+grains(q*8.2)*.35;
 return c*sq(.18+vnoise2(p*4.)+.52*vnoise2(p*11.));
}
// Partly buried fragments. Intersect the upper half of a clipped prism,
// allowing the steep view ray to enter through either a flank or a sloping top.
vec3 rubble(vec3 p,vec3 v,vec3 bed){
 float highest=0.,contact=1.;
 vec3 color=bed;
 vec2 u=p.xy*27.;
 for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
  vec2 cell=floor(u)+vec2(i,j);
  vec2 seed=hash22(cell+11.);
  vec2 delta=u-cell-.08-.84*hash22(cell);
  float size=.115+.276*seed.x;
  mat2 turn=rot2(seed.y*6.28);
  vec2 a=turn*delta,b=turn*v.xy/v.z;
  float elong=.51+.48*hash21(cell-2.);
  a.x/=elong;b.x/=elong;
  vec3 base=planes(a),dir=planes(b);
  vec3 inv=1./mix(dir,vec3(.000001),lessThan(abs(dir),vec3(.000001)));
  vec3 mid=-base*inv,span=abs(inv)*size;
  vec2 slope=(hash22(cell+17.)-.5)*.41;
  float top=(size*.54-dot(a,slope))/max(.01,1.+dot(b,slope));
  float side=lo(mid+span);
  float z=min(side,top);
  contact*=mix(.22,1.,smoothstep(.7,1.8,hi(abs(base))/size));
  if(z<=max(highest,hi(mid-span)))continue;
  vec3 q=base+dir*z;
  vec2 m=face(q);
  bool cap=top<side;
  vec2 normal=cap?slope:m;
  vec3 n=normalize(vec3(vec2(normal.x/elong,normal.y)*turn,cap?1.:0.));
  float edge=cap?size-hi(abs(q)):min(top-z,2.*hi(abs(q))+lo(abs(q))-dot(abs(q),vec3(1)));
  float rim=exp(-abs(edge)*63.);
  float lit=abs(dot(n,light));
  float flash=pow(sat(dot(reflect(v,n),light)),30.);
  color=vec3(.48,.74,.98)*(.055+.21*lit+.24*rim)+vec3(.98,.96,.91)*flash;
  color*=smoothstep(0.,.3,z/size)*(.35+.9*vnoise2(p.xy*137.));
  highest=z;
 }
 float cluster=smoothstep(.24,.7,vnoise2(p.xy*6.)*.7+.3*vnoise2(p.xy*22.));
 return mix(bed,highest>0.?color:bed*contact,.72*cluster);
}
vec3 render(vec2 uv){
 vec3 v=normalize(vec3(-.18,1.24,-1.));
 vec3 x=normalize(cross(v,vec3(0,0,1)));
 vec3 o=vec3(-.04,-.025,.39)-v*3.+(x*uv.x+cross(x,v)*uv.y)*(uCamMode==1?.81:1.47);
 Hit hit=Hit(-o.z/v.z,vec3(0),vec3(0),0.,0.,-1.);
 for(int i=0;i<12;i++)crystal(o,v,i,hit);
 vec3 p=o+v*hit.t;
 float s=shadow(p,int(hit.id));
 if(hit.id<0.){
  float ao=1.;
  for(int i=0;i<12;i++){
   Grain g=grain(i);
   ao*=mix(.09,1.,smoothstep(.14,.97,length(g.base.xy-p.xy)/g.r));
  }
  vec3 deep=vec3(.033,.081,.132)*(.36+.74*vnoise2(p.xy*6.));
  return rubble(p,v,snow(p.xy)*.22+deep)*ao*(.24+.76*s);
 }
 vec3 n=hit.n;
 vec2 st=hit.uv.xy+hit.id+floor(n.xy*6.73)*3.41;
 // Exposed outer edges carry finer skeletal accretions.
 float fog=vnoise2(st*12.)*.57+vnoise2(st*39.)*.43;
 float bloom=smoothstep(.42,.83,fog);
 float chips=(.62*vnoise2(st*157.)+.38*vnoise2(rot2(.61)*st*312.));
 float glint=exp(-max(hit.edge,0.)*(180.-117.*bloom));
 float lines=vnoise2(st*vec2(6,209)+fog*.59);
 float frost=smoothstep(.48,.86,fog*.55+.45*chips);
 float rib=vnoise2(st*vec2(3.,76.)+.17*chips);
 n=normalize(n+vec3(lines-.5,rib-.5,chips-.5)*(.033+.146*bloom));
 vec3 local=normalize(light-.31*p);
 float occ=.19+.81*hit.layer*hit.layer;
 vec3 ray=reflect(v,n);
 float spec=pow(sat(dot(ray,local)),54.);
 float sky=smoothstep(-.15,.84,ray.z);
 float f=.025+.975*pow(sat(1.+dot(n,v)),5.);
 float lit=abs(dot(n,local));
 float direct=sat(dot(n,local));

 float shade=mix(.31,1.,smoothstep(.04,.8,direct));
 float scatter=pow(sat(dot(v,local)),3.);
 float veil=.14+.86*smoothstep(.12,.84,hit.layer);
 float bank=smoothstep(.21,.42,abs(ray.y))*(1.-smoothstep(.44,.58,abs(ray.y)));
 vec3 c=vec3(.036,.107,.18)*(.18+sky)*shade+vec3(.42,.69,.94)*(direct*.32+.06*lit)*s;
 c+=vec3(1.,.96,.87)*(spec*1.53*occ+glint*(.1+1.28*lit)*(.27+1.22*chips))*(.32+.68*s);
 c+=vec3(.61,.85,1.)*(f+.09)*(sky*.35+bank*1.4);
 c*=occ*(.21+.72*lines+.24*chips+.49*rib);
 c+=vec3(.82,.95,1.)*(.19+lit)*frost*frost*occ*(.43+s);
 c+=vec3(.27,.61,.84)*scatter*veil*(.28+glint+.34*frost);
 c+=vec3(1.,.94,.81)*s*pow(sat(dot(ray,local)),8.)*.24*veil;
 vec3 r=refract(v,n,1./1.31);
 return c+snow(p.xy-r.xy*p.z/min(-.08,r.z))*.21*occ*(.47+.76*s);
}
void main(){
 float t=6.2831853*fract(uTime/3.);
 light=normalize(vec3(-.54+1.04*cos(t),-.14+1.07*sin(t),.68+.23*cos(t)));
 if(uLightMode==2)light=normalize(vec3(1.,.24*sin(t),.13));
 if(uLightMode==3)light=normalize(vec3(.64*cos(t),1.,.45));
 vec2 res=max(uResolution,vec2(1));
 vec2 uv=gl_FragCoord.xy-.5*res;
 vec2 sub=vec2(.23,-.19);
 vec3 c=.5*(render((uv+sub)/res.y)+render((uv-sub)/res.y));
 c=pow(acesFilm(c+vec3(.003,.007,.014)),vec3(.454545));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1);
}
