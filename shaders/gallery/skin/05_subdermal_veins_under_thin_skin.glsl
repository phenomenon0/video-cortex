#version 300 es
// Subdermal veins under thin translucent inner-wrist/forearm skin.
// Demonstrates physically based depth-dependent red-channel Beer-Lambert
// absorption (deeper veins shift cyan-blue, shallower veins show warm
// purple-violet), branching 3D venous protrusion, skin micro-relief, and
// a proximal anatomical cutaway exposing the embedded vessel cross-section.
// uOpen (0..1) increases venous engorgement and surface protrusion.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
float safePow(float x, float e) { return pow(max(x, 0.0), e); }
vec3 safeNorm(vec3 v) { return v * inversesqrt(max(dot(v, v), 1e-12)); }
mat2 rot2(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-6);
    return min(a, b) - h * h * k * 0.25;
}
float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float hash21(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
        mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
        u.y
    );
}

float fbm2(vec2 p) {
    float s = 0.0, a = 0.54;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        s += a * vnoise2(p);
        p = m * p * 2.03 + vec2(13.7, -9.2);
        a *= 0.48;
    }
    return s;
}

// Voronoi cellular distance (for Langer skin furrows and subcutaneous adipose lobules)
vec2 voronoi2(vec2 p) {
    vec2 n = floor(p);
    vec2 f = p - n;
    float md = 8.0, md2 = 8.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = vec2(hash21(n + g), hash21(n + g + vec2(37.1, 19.7)));
            vec2 r = g + 0.16 + 0.68 * o - f;
            float d = dot(r, r);
            if (d < md) {
                md2 = md;
                md = d;
            } else if (d < md2) {
                md2 = d;
            }
        }
    }
    return vec2(sqrt(max(md, 0.0)), sqrt(max(md2, 0.0)));
}

// Hoskins hash, Quilez smooth minimum and cellular distances, Narkowicz ACES.
// See THIRD_PARTY_NOTICES.md and credit.md, skin/05.
float fill,px;
float bell(float x){return exp(-x*x);}
float widthAt(float x){return 21.+.077*x+1.2*bell((x+32.)/6.);}
float outline(vec2 p){return smax(abs(p.x)-40.,abs(p.y)-widthAt(p.x),5.);}
float axis(float x){
 return 1.+.16*x+1.55*sin(.148*x+.9)+.38*sin(.39*x)+.15*sin(.71*x);
}
// Rows are lateral offset, external radius and thickness of cover (mm).
mat3 paths(vec2 p){
 float x=p.x,a=axis(x),r=1.+.32*smoothstep(-17.,0.,x)+.16*bell((x-8.)/2.);
 float b=mix(9.+.045*x+1.7*sin(.23*x)+.4*cos(.49*x),a,smoothstep(-24.,-5.,x));
 float c=-10.+1.6*sin(.14*x-.5)+.64*cos(.32*x);
 return mat3(vec3(p.y-a,r*(1.+.32*fill),.88+.37*sin(.17*x+.6)+.24*(1.-fill)),
 vec3(p.y-b,(.74+.09*sin(x*.34))*(1.+.31*fill),1.1+.55*cos(.2*x)),
 vec3(p.y-c,(.93+.19*cos(.185*x))*(1.+.3*fill),1.63+.65*sin(.17*x)));
}
float ridge(vec3 v){return v.y*(.38+.52*fill)*exp(-.63*v.z)*bell(v.x/(1.32*v.y+.65*v.z));}
float heightAt(vec2 p){
 float x=p.x,z=p.y,w=widthAt(x);
 mat3 v=paths(p);
 float lift=smax(ridge(v[0]),ridge(v[1])*(1.-smoothstep(-10.,-5.,x)),.08)+ridge(v[2]);
 float tendons=(.97*bell((z+.7)/3.)+.72*bell((z+7.)/2.3))*bell((x+32.)/19.);
 float fold=x+30.+1.3*sin(.19*z)+.035*z;
 return 15.+.05*x-4.6*sq(z/w)-1.5*sq(sq(z/w))+lift+tendons
       -(.27*bell(fold/.5)+.14*bell((fold-3.-.08*z)/.37))*bell(z/13.);
}
float notch(vec3 p){return smax(smax(22.-p.x,-.9-p.z,.8),6.-p.y,.55);}
float scene(vec3 p){
 float edge=outline(p.xz);

 float body=smax(edge,p.y-heightAt(p.xz),2.4);
 return smax(smax(body,-p.y,1.4),-notch(p),.24);
}
vec3 normalAt(vec3 p){
 vec2 k=vec2(1,-1);
 return normalize(k.xyy*scene(p+.027*k.xyy)+k.yyx*scene(p+.027*k.yyx)
 +k.yxy*scene(p+.027*k.yxy)+k.xxx*scene(p+.027*k.xxx));
}
vec3 loss(vec3 v){
 float w=v.y+.43*v.z;
 vec3 pass=exp(-v.z*vec3(.205,1.06,2.3));
 return pass*(1.02*v.y/w)*(.88*bell(v.x/w)+.12*bell(v.x/(2.*w)));
}
float textureH(vec2 p){
 vec2 q=p+.28*vec2(vnoise2(p*1.6),vnoise2(p*1.8+13.));
 vec2 d=voronoi2(q*vec2(1.85,1.3));
 return .009*(vnoise2(p*9.)-.5)+.031*(vnoise2(p*4.)-.5)-.008*bell((d.y-d.x)/.14)-(.013+.04*vnoise2(p*1.3))*bell(d.x/.135);
}
float lobules(vec2 uv){
 vec2 d=voronoi2(uv*.64+.48*vec2(fbm2(uv*.8),fbm2(uv*.8+13.)));
 return .09*smoothstep(.0,.38,d.y-d.x)-.12*d.x+.035*vnoise2(uv*4.);
}
vec3 section(vec3 p,float depth,vec3 n,out vec3 ns){
 vec2 uv=vec2(p.z+p.x,p.y+.32*p.z-.66*p.x);
 float grain=fbm2(uv*2.3);
 vec2 d=voronoi2(uv*.61+.84*vec2(grain,fbm2(uv*.87)));
 float lobe=smoothstep(.01,.34,d.y-d.x);
 vec3 fat=mix(vec3(.48,.203,.098),vec3(.89,.54,.26),.19+.42*lobe+.58*(grain-.5)+.42*(fbm2(uv*.52)-.42));
 vec3 c=mix(vec3(.69,.325,.228),fat,smoothstep(1.1,1.65,depth+.65*(grain-.5)));
 c=mix(vec3(.45,.175,.107),c,smoothstep(.15,.28,depth));
 mat3 v=paths(p.xz);
 for(int i=0;i<3;i++){
  vec3 tube=v[i];
  if(i==1 && p.x>-5.)continue;
  float center=heightAt(vec2(p.x,p.z-tube.x))-tube.z-tube.y;
  vec2 crossUV=vec2(tube.x,p.y-center)/tube.y;
  float r=length(crossUV*vec2(.96,1.04))+.036*(grain-.5);
  c=mix(c,vec3(.38,.135,.16)*(.94+.55*grain+.26*(tube.x/tube.y)),1.-smoothstep(.99,1.09,r));
  c=mix(c,vec3(.104,.006,.018)*(.36+.72*r+.36*tube.x/tube.y),1.-smoothstep(.76,.85,r));
  c+=vec3(.24,.11,.095)*bell((r-.83)/.043)*sat(.6-crossUV.y)*(.5+grain);
  c+=vec3(.14,.059,.045)*bell(length(crossUV-vec2(-.38,.36))/.135);
 }
 float e=max(.06,px);
 vec2 k=vec2(e,0.);
 vec2 slope=vec2(lobules(uv+k)-lobules(uv-k),lobules(uv+k.yx)-lobules(uv-k.yx))/(2.*e);
 vec3 g=vec3(slope.x-.66*slope.y,slope.y,slope.x+.32*slope.y);
 ns=normalize(n-(g-n*dot(g,n))*(.14+.75*smoothstep(1.3,2.,depth))*smoothstep(.1,.3,c.r));
 return c*(.8+.38*grain);
}
vec3 render(vec2 uv){
 float phase=6.2831853*fract(uTime/3.);
 fill=.21+.18*cos(phase-2.5)+.61*sat(uOpen);
 vec3 view=normalize(vec3(.66,1.14,.79));
 vec3 side=normalize(cross(vec3(0,1,0),view)),up=cross(view,side);
 vec3 focus=uCamMode==1?vec3(7.,14.,2.):vec3(1.,6.,0.);
 uv=rot2(-.12)*uv;
 vec3 ro=focus+uv.x*side+uv.y*up+view*110.;
 vec3 L=normalize(vec3(1.35*sin(phase-2.4),.88+.34*cos(phase),-.68));
 if(uLightMode==2)L=normalize(vec3(-1.,.22,.26));
 if(uLightMode==3)L=normalize(vec3(.15,.46,-1.));
 float floorT=ro.y/view.y,t=(ro.y-20.)/view.y;
 bool hit=false;
 for(int j=0;j<112;j++){
  vec3 q=ro-t*view;
  float edge=outline(q.xz);
  float h=edge>3.?edge:scene(q);
  if(h<.009){hit=true;break;}
  t+=h*.55;
  if(t>floorT)break;
 }
 vec3 p=ro-view*(hit?t:floorT),n=hit?normalAt(p):vec3(0,1,0);
 float sh=1.,s=.19;
 for(int j=0;j<30;j++){
  float h=scene(p+.07*n+s*L);
  sh=min(sh,sat(2.1*h/s));
  if(h<.01||s>110.)break;
  s+=max(.09,h*.6);
 }
 float ao=1.;
 for(int i=1;i<=4;i++){
  float a=.47*float(i*i);
  ao-=.19*sat(1.-scene(p+n*a)/a);
 }
 if(!hit){
  float pool=bell(length(p.xz+vec2(15,12))/65.);
  return vec3(.028,.04,.052)*(.45+.84*pool)*(.57+.43*sh)*ao*
  (.46+.54*smoothstep(0.,5.,max(0.,outline(p.xz))));
 }
 float depth=heightAt(p.xz)-p.y;
 vec3 c,ns=n;
 if(notch(p)<.09||outline(p.xz)>-.09 && abs(n.x)>.95){
  c=section(p,depth,n,ns);
 }else{
  vec2 q=p.xz+vec2(.08,1.0*sign(p.z))*max(0.,depth-.5);
  float blot=fbm2(q*.37)-.48;
  float grain=fbm2(q*2.6)-.48;
  c=vec3(.56,.267,.202)*exp(vec3(.26,.61,.68)*blot+.16*grain);
  mat3 v=paths(p.xz);
  vec3 absorb=max(loss(v[0]),loss(v[1])*(1.-smoothstep(-10.,-5.,p.x)))+loss(v[2]);
  // Fine feeders narrow and disappear into deeper tissue distally.
  float x=p.x;
  float f=smoothstep(-27.,-7.,x);
  float a=axis(x);
  float feeder=mix(-6.5+.56*sin(.51*x)+.22*sin(.92*x),a,f);
  vec3 fine=loss(vec3(p.z-feeder,.24+.25*f,1.35-.79*f))*(1.-smoothstep(-12.,-7.,x));
  float g=smoothstep(-8.,15.,x);
  float near=mix(15.+1.36*sin(.25*x)+.27*cos(.94*x),a,g);
  fine+=loss(vec3(p.z-near,.31+.25*g,1.7-g))*(1.-smoothstep(10.,15.,x));
  float h=smoothstep(-18.,1.,x);
  float far=mix(-16.+.49*sin(.47*x),p.z-v[2].x,h);
  fine+=loss(vec3(p.z-far,.42,1.3-.56*h))*(1.-smoothstep(-5.,1.,x));
  absorb=max(absorb,fine*.84);
  c*=1.-min(absorb,vec3(.9))*smoothstep(.22,.76,n.y);
  float pigment=smoothstep(.74,.94,vnoise2(q*1.34)+grain*.2)*smoothstep(.49,.8,fbm2(q*.49+7.));
  c*=1.-vec3(.24,.35,.39)*pigment;
  // Fine tapered vellus fibres lie close to the surface with a displaced shadow.
  vec2 cell=rot2(.21)*q*.36;
  vec2 id=floor(cell), local=fract(cell)-.5;
  float seed=hash21(id+61.);
  vec2 hair=rot2(seed*1.6-.8)*(local-.39*(vec2(hash21(id),hash21(id-21.))-.5));
  float u=sat((hair.x+.16)/(.21+.22*seed));
  float curve=hair.y-.052*u*(1.-u)*4.;
  float w=max(.005,.33*px);
  float mask=smoothstep(.42,.84,seed)*smoothstep(0.,.07,u)*(1.-u)*.007/w;
  c*=1.-mask*(.59*bell(curve/w)+.19*bell((curve+.023*u)/(w*1.7)));
  c+=.14*mask*bell((curve-.008)/w);
  float e=max(px*.63,.042);
  vec2 k=vec2(e,0);
  vec2 grad=vec2(textureH(q+k)-textureH(q-k),textureH(q+k.yx)-textureH(q-k.yx))/(2.*e);
  ns=normalize(n-vec3(grad.x,0.,grad.y)*.66);
 }
 float key=sat((dot(ns,L)+.32)/1.32);
 vec3 diffuse=c*(vec3(.24,.218,.24)+.082*n.y+vec3(1.02,.94,.89)*key*(.2+.8*sh));
 float glint=sat(dot(ns,normalize(L+view)));
 float spec=.133*safePow(glint,24.)+.19*safePow(glint,114.);
 float rim=safePow(1.-sat(dot(ns,view)),3.);
 return ao*(diffuse+spec*sh+rim*vec3(.064,.061,.066));
}
void main(){
 px=(uCamMode==1?36.:80.)/min(uResolution.y,.75*uResolution.x);
 vec2 p=gl_FragCoord.xy-.5*uResolution;
 vec2 d=vec2(.24,-.18);
 vec3 c=.5*(render((p+d)*px)+render((p-d)*px));
 c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
 if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
 fragColor=vec4(c,1.);
}
