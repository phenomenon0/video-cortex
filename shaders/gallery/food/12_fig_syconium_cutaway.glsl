#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-food-lib-12-fig-syconium-cutaway
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

// Hash & Procedural Noise (Hoskins hash-without-sine)
// ----------------------------------------------------------------------------

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);

    return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    const mat3 m = mat3(
         0.00,  0.80,  0.60,
        -0.80,  0.36, -0.48,
        -0.60, -0.48,  0.64
    );
    for (int i = 0; i < 3; i++) {
        v += a * vnoise(p);
        p = m * p * 2.03 + vec3(7.1, 11.4, 3.9);
        a *= 0.5;
    }
    return v;
}

// 2D Voronoi returning vec3(F1, F2 - F1, cellId)
out vec4 fragColor;
// Black Mission fig | longitudinal section. Original study food/12.
// Smooth union and tetrahedral normals after Inigo Quilez.
// ACES fitted curve after Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
const float PI=3.14159265;
float sq(float a){return a*a;}
float sat(float a){return clamp(a,0.,1.);}
float joinD(float a,float b,float k){return min(a,b)-.25*k*sq(max(0.,1.-abs(a-b)/k));}
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
mat3 pose(float a,float b){
 return mat3(cos(a),sin(a),0.,-sin(a),cos(a),0.,0.,0.,1.)*
 mat3(cos(b),0.,sin(b),0.,1.,0.,-sin(b),0.,cos(b));
}
mat3 A,B;
vec3 ca,cb;
vec3 local(vec3 p,bool right){return right?transpose(B)*(p-cb):transpose(A)*(p-ca);}
float bend(float y){return .072*smoothstep(.20,.72,y)+.014*sin(y*8.);}
float body(vec3 p){
 p.x-=bend(p.y);
 float r=length(p.xz);
 float a=atan(p.z,p.x+1e-7);
 float rib=(.005*cos(9.*a+1.7*sin(3.*a+p.y*5.))+.003*sin(5.*a+6.*p.y))*smoothstep(.04,.25,r);
 float w=1.-.34*smoothstep(.055,.46,p.y)+.026*sin(p.y*14.);
 float d=(length(vec2((r-rib)/w,p.y*.88))-.39)*w;
 float neck=length(vec2(r*1.04,(p.y-.39)*.57))-.141;
 d=joinD(d,neck,.093);
 float stem=max(r-.043-.033*(1.-smoothstep(.49,.68,p.y)),p.y-.705+.24*p.x+.003*sin(p.x*134.));
 d=joinD(d,max(stem,.44-p.y),.023);
 return max(d,.039-length(vec2(r,p.y+.451)));
}
float halfFig(vec3 p){return -joinD(-body(p),-p.z,.007);}
float scene(vec3 p){return min(halfFig(local(p,false)),halfFig(local(p,true)));}
vec3 normalAt(vec3 p){
 vec2 k=vec2(1,-1);float e=.0004;
 return normalize(k.xyy*scene(p+e*k.xyy)+k.yyx*scene(p+e*k.yyx)+k.yxy*scene(p+e*k.yxy)+k.xxx*scene(p+e*k.xxx));
}
float gloss(vec3 n,vec3 h,float power){return pow(sat(dot(n,h)),power);}
vec3 section(vec2 p,vec3 L,vec3 V){
 // Continuous parallax in the juice-lined hollow.
 vec2 start=p;
 vec2 axis=p-vec2(.016*sin(28.*p.y)+.006*sin(83.*p.y),.025);
 float throat=length(axis*vec2(1.56,.51))-.055+.043*(fbm3(vec3(p*21.,6.))-.5);
 p-=V.xy*.032*(1.-smoothstep(-.049,.016,throat));
 float depth=-body(vec3(p,0));
 float f=fbm3(vec3(p*13.,2.));
 float g=vnoise(vec3(p*173.,1.));
 float h=vnoise(vec3(p*60.,3.));
 float edge=depth-.061-.087*smoothstep(.23,.54,p.y)+.056*(f-.5)+.014*(h-.5);
 float fibers=fbm3(vec3((p.x-bend(p.y))*128./(.7+1.8*max(.0,.56-p.y)),p.y*16.,8.));
 edge+=.023*(fibers-.5)+.012*(g-.5);
 float inside=smoothstep(-.022,.017,edge);
 vec3 rind=mix(vec3(.039,.012,.034),vec3(.51,.32,.16),smoothstep(.002,.020,depth));
 vec3 cream=mix(vec3(.91,.73,.47),vec3(.82,.34,.20),smoothstep(-.064,.011,edge));
 cream*=.51+.32*g+.17*h+.46*fibers;
 cream=mix(cream,vec3(.49,.42,.13)*(.3+fibers),smoothstep(.40,.70,p.y+.08*(fibers-.5)));
 cream*=1.-.22*smoothstep(.67,.9,vnoise(vec3(p*265.,6.)));
 vec3 base=mix(rind,cream,smoothstep(.009,.034,depth));
 vec2 d=p-vec2(.022*sin(17.*p.y)+.009*sin(38.*p.y),.013);
 float voidD=length(d*vec2(1.45,.56))-.053+.051*(f-.5)+.015*(h-.5);
 float lip=smoothstep(-.022,.033,voidD);
 // Staggered flowers with swollen tips packed towards the lumen
 vec2 uv=p*39.+vec2(f,h)*vec2(.59,.21);
 vec2 seedSlope=vec2(0.);
 float best=-1.,seed=0.,id=0.;
 vec2 slope=vec2(0.);
 for(int j=-2;j<=2;j++)for(int i=-2;i<=2;i++){
   vec2 cell=floor(uv)+vec2(i,j);
   vec2 random=hash22(cell);
   vec2 center=cell+.5+.92*(random-.5);
   vec2 axis=normalize(center*vec2(1.,.68)+2.4*(hash22(cell+17.)-.5)+.0001);
   axis=turn((random.x-.5)*.78)*axis;
   mat2 basis=mat2(axis,vec2(-axis.y,axis.x));
   vec2 t=(uv-center)*basis;
   float k=hash12(cell+9.);
   vec2 scale=vec2(.68+.86*k,.26+.24*random.y);
   t.y+=.084*sin(3.*t.x+k*8.);
   vec2 b=t/scale;
   float mound=1.-dot(b,b)+.34*(random.x-.5);
   if(mound>best){
     best=mound;id=k;
     slope=basis*(b/scale);
     vec2 pit=(t+vec2(.26,.01))*vec2(3.7,5.9)*(.84+.44*random.y);
     seedSlope=basis*pit;
     seed=(1.-smoothstep(.67,1.1,length(pit)))*smoothstep(.41,.71,k);
   }
 }
 seed*=smoothstep(.008,.065,edge)*lip;
 float flesh=sat(best);
 float cells=vnoise(vec3(p*293.,4.));
 float strand=fbm3(vec3(p*vec2(110.,87.),4.));
 vec3 pulp=mix(vec3(.055,.001,.005),vec3(.78,.038,.042),.08+.53*flesh+.33*f+.13*h);
 pulp+=vec3(.31,.098,.044)*sq(id)*flesh*(.26+g);
 pulp=mix(pulp,vec3(.91,.47,.136)*(.55+.44*g+.28*dot(seedSlope,L.xy)),seed);
 pulp*=mix(.19,1.,lip)*(.23+.63*f+.35*g+.32*strand+.19*cells)*(.42+.58*smoothstep(-.33,.46,best))*exp(-31.*length(p-start));
 vec3 n=normalize(vec3(.44*slope*smoothstep(-.18,.35,best)+vec2(h-.5,g-.5)*.52+vec2(strand-.5,cells-.5)*.49+.81*seedSlope*seed,1.));
 vec3 H=normalize(L+V);
 vec3 col=base*(.42+.69*L.z);
 vec3 juice=pulp*(.46+.80*sat(dot(n,L)))+(.039*gloss(n,H,24.)+(.27+.84*sq(g))*gloss(n,H,122.)+.14*gloss(n,normalize(V+vec3(.9,.2,.4)),97.))*lip;
 return mix(col,juice,inside);
}
vec3 skin(vec3 q,vec3 N,vec3 V,vec3 L){
 float a=atan(q.z,q.x-bend(q.y)+1e-6);
 vec3 st=vec3(cos(a),sin(a),q.y);
 float f=fbm3(q*9.),m=fbm3(st*vec3(11,11,7)+f*2.2)*.46+.54*fbm3(q*17.),g=vnoise(q*190.);
 float green=smoothstep(.29,.62,q.y+.24*(m-.5)+.16*(f-.5));
 vec3 pigment=mix(vec3(.012,.004,.019),vec3(.104,.015,.036),smoothstep(.24,.79,m));
 pigment=mix(pigment,vec3(.23,.26,.058),green);
 float pore=smoothstep(.78,.94,vnoise(q*127.));
 pigment+=vec3(.31,.24,.15)*pore;
 float bloom=smoothstep(.31,.68,f+.14*(g-.5));
 pigment+=vec3(.057,.052,.086)*bloom*(1.-green);
 float scar=abs(vnoise(st*vec3(27.,27.,5.)+f*2.)-.54);
 pigment+=vec3(.26,.144,.058)*(1.-smoothstep(.009,.079,scar))*smoothstep(.54,.76,fbm3(q*16.))*smoothstep(-.34,.03,q.y);
 pigment*=.55+.46*g+.51*m;
 vec3 n=normalize(N+.115*(vec3(g,m,f)-.5));
 return pigment*(.38+1.06*sat(dot(n,L)))+vec3(.76,.82,1.)*(.068*gloss(n,normalize(V+L),19.)+.13*pow(1.-sat(dot(N,V)),3.))*(.61+.8*g);
}
// Lower envelope of the ribbed belly, sampled in 15 degree increments.
// Once the cut edge carries the weight its height follows a circular arc.
float support(float a){
 if(a>=PI*.5)return .384*max(0.,sin(a));
 float v=a*12./PI;
 vec4 p=v<2.?vec4(.396,.389,.399,.391):v<4.?vec4(.399,.391,.3945,.386):vec4(.3945,.386,.384,.384);
 return mix(p[0],p[1],sat(mod(v,2.)))+max(0.,mod(v,2.)-1.)*(p[2]-p[1]);
}
vec3 render(vec2 uv){
 float phi=2.*PI*fract(uTime/3.)-2.513274;
 float open=clamp(uOpen,0.,1.);
 float roll=(1.-open)*PI;
 A=pose(.43,0.); B=pose(-.46,roll);
 ca=vec3(-.398,-.103,.3958);cb=vec3(.426,.119,support(roll));
 float yaw=.28*sin(phi), tilt=.61+.095*cos(phi);
 vec3 V=vec3(sin(yaw)*sin(tilt),-cos(yaw)*sin(tilt),cos(tilt));
 vec3 X=vec3(cos(yaw),sin(yaw),0.);
 vec3 target=uCamMode==1?ca+vec3(.02,.025,0.):vec3(0,.074,.22+.14*smoothstep(0.,.47,open));
 vec3 ro=target+V*2.+(uv.x*X+uv.y*cross(V,X))*(uCamMode==1?.595:1.49+.18*smoothstep(0.,.47,open));
 vec3 L=normalize(uLightMode==2?vec3(-1.,.14,.21):uLightMode==3?vec3(.18,1.,.42):vec3(-.65,.38,.91));
 float floorT=ro.z/V.z;
 float t=.83;
 for(int i=0;i<112;i++){
  float dist=scene(ro-t*V);
  if(dist<.00018||t>=floorT)break;
  t+=dist*.52;
 }
 vec3 p=ro-min(t,floorT)*V;
 bool floorHit=t>=floorT||scene(p)>.0006;
 if(floorHit)p=ro-floorT*V;
 vec3 N=floorHit?vec3(0,0,1):normalAt(p);
 float shade=1.,ao=1.;
 float ray=.009;
 for(int i=0;i<34;i++){
  float dist=scene(p+N*.002+ray*L);
  shade=min(shade,3.8*dist/ray);
  ray+=max(.006,.72*dist);
  if(ray>1.4||shade<.001)break;
 }
 for(int i=1;i<=5;i++){
  float s=.012*float(i*i);
  ao*=.61+.39*sat(scene(p+N*s)/s);
 }
 vec3 col;
 if(floorHit){
  float f=fbm3(p*6.),g=fbm3(p*54.);
  col=vec3(.068,.081,.089)*(.71+.38*f+.31*g+.22*vnoise(p*192.))*(.53+.59*L.z);
 }else{
  bool b=halfFig(local(p,true))<halfFig(local(p,false));
  mat3 M=b?B:A;
  vec3 q=local(p,b);
  col=skin(q,N,V,L);
  // Warm light scattered through the thin skin at the eye.
  float eye=length(vec2(q.x-bend(q.y),q.z));
  if(q.y<-.38) col+=vec3(.24,.068,.018)*(1.-smoothstep(.024,.060,eye))*(.38+.62*vnoise(q*118.));
  float mask=smoothstep(.22,.96,dot(N,M[2]));
  if(mask>.001)col=mix(col,section(q.xy,L*M,V*M),mask);
  ao*=.39+.61*smoothstep(0.,.16,p.z);
 }
 return col*(.22+.78*sat(shade))*ao;
}
void main(){
 vec2 uv=gl_FragCoord.xy-.5*uResolution;
 vec2 off=vec2(.24,-.17);
 float size=min(uResolution.y,.75*uResolution.x);
 vec3 c=.5*(render((uv+off)/size)+render((uv-off)/size));
 c*=1.13-.45*dot(uv/size,uv/size);
 c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
 c=pow(clamp(c,.0015,.97),vec3(1./2.2));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1);
}
