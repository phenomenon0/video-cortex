#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-00-common
// Volume scene coordinates: floor y=-1, medium bounded by an ellipsoid.
// Light direction points from the sample toward the source.
uniform float uTime;
uniform vec2 uResolution;
uniform int uReference, uDebug;
vec3 domainExtent();
struct Lamp {
    vec3 dir;
    float reach;
    vec3 irradiance;
};
Lamp distant(vec3 direction, vec3 power) {
    return Lamp(normalize(direction), 8., power);
}
float segmentTransmission(float extinctionCoefficient, float distance) {
    return exp(-extinctionCoefficient * distance);
}
float phaseHG(float mu, float g) {
    float d = 1. + g * g - 2. * g * clamp(mu, -1., 1.);
    return (1. - g * g) / (12.5663706 * d * sqrt(d));
}
float lattice(vec3 cell) {
    uvec3 c = uvec3(ivec3(cell));
    uint h = c.x * 1597334677u + c.y * 3812015801u + c.z * 2798796415u;
    h = (h ^ (h >> 16u)) * 2246822519u;
    return float((h ^ (h >> 13u)) >> 8u) / 16777216.;
}
float grain(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    f = f * f * (3. - 2. * f);
    vec4 a = vec4(lattice(i), lattice(i + vec3(0, 1, 0)), lattice(i + vec3(0, 0, 1)),
                  lattice(i + vec3(0, 1, 1)));
    i.x += 1.;
    vec4 b = vec4(lattice(i), lattice(i + vec3(0, 1, 0)), lattice(i + vec3(0, 0, 1)),
                  lattice(i + vec3(0, 1, 1)));
    vec4 v = mix(a, b, f.x);
    return mix(mix(v.x, v.y, f.y), mix(v.z, v.w, f.y), f.z);
}
float billow(vec3 p) {
    return .56 * grain(p) + .29 * grain(p * 2.07 + 3.1) + .15 * grain(p * 4.19 - 2.8);
}
vec2 volumeSpan(vec3 o, vec3 d) {
    vec3 extent = domainExtent();
    vec3 a = o / extent, b = d / extent;
    float v = dot(a, b), q = dot(b, b);
    float h = v * v - q * (dot(a, a) - 1.);
    if (h <= 0.)
        return vec2(1., 0.);
    return (-v + vec2(-1., 1.) * sqrt(h)) / q;
}
float envelope(vec3 p) {
    return 1. - smoothstep(.77, 1., length(p / domainExtent()));
}

// Coefficients per unit length for the component-resolved studies.
struct Medium {
    vec3 extinction;
    vec3 scattering;
    vec3 emission;
    float g;
};
// Integral of exp(-sigma*x) over a constant segment, including the vacuum limit.
vec3 segmentWeight(vec3 sigma, float ds) {
    vec3 x = sigma * ds;
    vec3 exact = (1. - exp(-x)) / max(sigma, vec3(1.e-20));
    return mix(exact, ds * (1. - .5 * x + x * x / 6.), lessThan(x, vec3(.002)));
}

float gaussianProfile(float offset) {
    return exp(-offset * offset);
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-17-embedded-lantern
// A finite warm source shines through the near and far walls of a heterogeneous hollow shell.
const int sourceCount = 1;
const vec3 skyLow = vec3(.018, .022, .034), skyHigh = vec3(.035, .049, .072),
           floorTint = vec3(.14, .13, .12);
vec3 domainExtent() {
    return vec3(1.93, 1.37, 1.42);
}
uniform int uCamMode,uLightMode;
uniform float uOpen;
out vec4 fragColor;
const float tau=6.2831853;
const vec3 axes=vec3(1.08,.89,.91);
const vec3 centre=vec3(0,-.02,0);
float phase(){return tau*fract(uTime/3.);}
vec3 bulb(){
    float a=phase();
    return vec3(.386*sin(a),.074+.108*cos(2.*a+.6),.106+.128*cos(a));
}
Lamp sourceAt(vec3 p,int j){
    vec3 v=bulb()-p;
    float r=max(.001,length(v));
    return Lamp(v/r,r,vec3(13.,6.7,2.46)/(.042+r*r));
}
vec2 roots(vec3 o,vec3 d,float r){
    vec3 a=(o-centre)/axes,b=d/axes;
    float v=dot(a,b),q=dot(b,b),h=v*v-q*(dot(a,a)-r*r);
    if(h<=0.)return vec2(1.,-1.);
    return (-v+vec2(-1.,1.)*sqrt(h))/q;
}
// Meridian distance to the nearest cane, and latitude of the winding.
vec2 frame(vec3 s){
    float a=atan(s.z,s.x+.000001)+.128;
    float w=asin(clamp(s.y,-1.,1.));
    return vec2(abs(fract(a*12./tau+.5)-.5)*tau/12.*length(s.xz),
                w*11.+.018*sin(9.*s.x+3.*s.z)+.033*sin(4.*s.z+w*7.));
}
float paper(vec3 s){
    vec3 t=s+vec3(.012,.021,.015)*(grain(s*16.)-.5);
    float tuft=billow(t*12.);
    float pulp=grain(s*97.);
    float strand=grain(vec3(91.*t.x+153.*t.y,34.*t.z,19.*t.y));
    float crossfibre=grain(vec3(122.*t.z-194.*t.y,22.*t.x,17.*t.y));
    return .94+.97*(tuft-.5)+.51*(pulp-.5)+.41*(strand+crossfibre-1.);
}

// Inclusions in the pulp. Curved, tapering lanceolate leaves with a denser midrib.
float leaf(vec2 p,vec2 origin,vec2 v,float bend,float width){
    vec2 q=p-origin;
    float t=dot(q,v)/dot(v,v);
    if(t<=0. || t>=1.)return 0.;
    float y=dot(q,normalize(vec2(-v.y,v.x)))-bend*4.*t*(1.-t);
    float h=width*pow(max(.00001,sin(3.14159*t)),.81)*(1.28-.62*t);
    float vein=abs(fract(12.*t-abs(y)*29.+.5)-.5);
    return (1.-smoothstep(h-.0018,h+.0018,abs(y)))*(.88+.64*gaussianProfile(y/.0026)+.19*gaussianProfile(vein/.11));
}
float twig(vec2 p,vec2 a,vec2 b,float radius){
    vec2 v=b-a;
    float t=clamp(dot(p-a,v)/dot(v,v),0.,1.);
    float w=radius*(1.-.44*t);
    return 1.-smoothstep(w-.002,w+.002,length(p-a-t*v));
}
float pressed(vec2 p){
    vec2 a=vec2(-.71,-.67),b=vec2(-.53,-.27),c=vec2(-.26,-.04),e=vec2(.04,.115);
    float m=twig(p,vec2(-.76,-1.25),a,.024)+twig(p,a,b,.016)+twig(p,b,c,.011)+twig(p,c,e,.007);
    m+=twig(p,b,vec2(-.76,.084),.007)+twig(p,a,vec2(-.33,-.52),.009);
    m+=leaf(p,e,vec2(.434,-.036),.054,.039);
    m+=leaf(p,e,vec2(.254,.278),-.016,.034);
    m+=leaf(p,mix(c,e,.65),vec2(.252,-.262),.054,.043);
    m+=leaf(p,c,vec2(.053,.455),.026,.048);
    m+=leaf(p,c,vec2(-.139,.302),-.012,.031);
    m+=leaf(p,c,vec2(.31,-.23),.035,.041);
    m+=leaf(p,vec2(-.76,.084),vec2(.019,.379),.055,.045);
    m+=leaf(p,vec2(-.76,.084),vec2(.212,.277),-.036,.036);
    m+=leaf(p,vec2(-.76,.084),vec2(-.32,.234),-.042,.049);
    m+=leaf(p,b,vec2(-.51,.128),-.059,.045);
    m+=leaf(p,b,vec2(-.08,.324),-.047,.039);
    m+=leaf(p,vec2(-.33,-.52),vec2(.404,-.15),.074,.058);
    m+=leaf(p,vec2(-.33,-.52),vec2(.297,.125),.026,.041);
    m+=leaf(p,a,vec2(-.433,.179),-.038,.045);
    return m;
}
float depth(vec3 s){
    vec2 f=frame(s);
    float cane=1.-smoothstep(.006,.011,f.x);
    float cord=1.-smoothstep(.013,.047,abs(fract(f.y+.5)-.5));
    vec2 uv=vec2(atan(s.x,s.z+.000001)-.26,asin(clamp(s.y,-1.,1.)));
    float pulp=paper(s);
    float botanical=pressed(uv+.003*(grain(s*110.)-.5));
    float lap=exp(-55.*abs(f.x-.017));
    return max(.32,1.14*pulp)+.53*lap+1.96*cane+.31*cord+1.45*botanical*(.3+.68*pulp);
}
const vec3 absorb=vec3(.92,1.36,2.15);
Medium optics(vec3 p){
    vec3 q=(p-centre)/axes;
    float r=length(q);
    float n=(r>.98 && r<1. && p.y>-.81 && p.y<.77)?depth(q/max(.001,r))*50.:0.;
    return Medium(absorb*n,vec3(.87,1.15,1.42)*n,vec3(0),.32);
}
vec3 shadowTo(vec3 p,Lamp lamp,int samples){
    vec2 h=roots(p,lamp.dir,1.);
    if(h.x<0. || h.x>lamp.reach)return vec3(1);
    vec3 q=p+h.x*lamp.dir;
    vec3 s=(q-centre)/axes;
    float c=abs(dot(s,lamp.dir/axes));
    float rib=frame(s).x;
    float width=.01+.043*h.x/lamp.reach;
    float shade=1.-.008/width*(1.-smoothstep(.0,1.7*width,rib));
    // Average the projected plant over a growing penumbra.
    vec2 v=vec2(atan(s.x,s.z+.000001)-.26,asin(clamp(s.y,-1.,1.)));
    if(v.x> -1.42 && v.x<.65){
        float occlusion=0.;
        for(int k=0;k<12;k++){
            float a=float(k)*2.399963;
            vec2 offset=vec2(cos(a),sin(a))*sqrt((float(k)+.5)/12.)*width*1.75;
            occlusion+=smoothstep(.0,.92,pressed(v+offset));
        }
        shade*=1.-.48*occlusion/12.;
    }
    return shade*smoothstep(-.85,-.76,q.y)*exp(-absorb*(.94+.2*grain(s*9.))/max(c,.1));
}
vec3 incident(vec3 p,vec3 viewRay,Medium m,int samples){
    Lamp l=sourceAt(p,0);
    return l.irradiance*phaseHG(dot(viewRay,l.dir),m.g)*shadowTo(p,l,samples);
}
// Integrate one wall from the camera side. Light arrives from the cavity.
void wall(vec3 p,vec3 d,float ds,inout vec3 T,inout vec3 direct,inout vec3 bounce){
    if(p.y<-.81 || p.y>.77 || ds<=0.)return;
    vec3 s=normalize((p-centre)/axes),n=normalize(s/axes);
    Lamp l=sourceAt(p,0);
    float den=depth(s);
    float ci=max(.14,-dot(l.dir,s/axes));

    vec3 op=absorb*den;
    vec3 scatter=vec3(.87,1.15,1.42)*den;
    vec3 key=normalize(uLightMode==2?vec3(-1,.12,.04):uLightMode==3?vec3(.45,.4,-1):vec3(-.7,.85,.32));
    float sunlight=max(0.,dot(key,n));
    if(uLightMode==3)sunlight+=1.65*pow(max(0.,1.-abs(dot(n,d))),2.);
    vec3 fill=vec3(.018,.025,.038)*(.26+sunlight*1.6);
    if(uLightMode==1)fill=vec3(.04+.23*sunlight);
    if(uLightMode>=2)fill*=5.;
    vec3 flux=l.irradiance*phaseHG(dot(d,l.dir),.32)*(uLightMode==1?.12:1.);
    int count=uReference!=0?24:6;
    float stepLen=ds*50./float(count);
    vec3 weight=segmentWeight(op,stepLen)*scatter;
    vec3 atten=exp(-op*stepLen);
    for(int i=0;i<count;i++){
        float t=(float(i)+.5)/float(count);
        float remaining=dot(d,n)<0.?1.-t:t;
        direct+=T*weight*flux*exp(-op*remaining/ci);
        bounce+=T*weight*(fill+vec3(.108,.035,.007)*exp(-1.7*den*remaining)*ci*(uLightMode==1?.05:1.));
        T*=atten;
        if(T.r<.02)break;
    }
}
float disk(vec2 p,float r,float h,float b){
    vec2 v=abs(p)-vec2(r,h)+b;
    return length(max(v,0.))+min(max(v.x,v.y),0.)-b;
}
vec2 fitting(vec3 p){
    float r=length(p.xz/axes.xz);
    vec2 f=vec2(disk(vec2(r,p.y+.956),.527,.044,.017),0.);
    float d=disk(vec2(r,p.y+.875),.466,.054,.014);
    d=min(d,disk(vec2(r,p.y-.785),.467,.041,.012));
    d=min(d,disk(vec2(r,p.y-.837),.334,.021,.01));
    if(d<f.x)f=vec2(d,0.);
    d=disk(vec2(r,p.y+.816),.498,.021,.007);
    d=min(d,disk(vec2(r,p.y-.76),.507,.018,.006));
    d=min(d,disk(vec2(r,p.y+.927),.51,.007,.004));
    d=min(d,disk(vec2(r,p.y-.873),.125,.023,.01));
    d=min(d,length(vec2(r,p.y-.916))-.061);
    if(d<f.x)f=vec2(d,1.);
    return f;
}
vec3 hardware(vec3 p,vec3 d,float brass){
    vec2 e=vec2(.0004,0);
    vec3 n=normalize(vec3(fitting(p+e.xyy).x-fitting(p-e.xyy).x,
    fitting(p+e.yxy).x-fitting(p-e.yxy).x,fitting(p+e.yyx).x-fitting(p-e.yyx).x));
    vec3 r=reflect(d,n);
    float marks=grain(p*vec3(33,390,33));
    float light=.09+.2*(r.y+.5)+1.65*gaussianProfile((r.x+.52)/.19)*smoothstep(-.6,.4,r.z)
       +.92*gaussianProfile((r.x-.75)/.07)*smoothstep(-.6,.4,r.z)
       +.74*gaussianProfile((r.y-.24)/.13);
    light*=.42+.58*smoothstep(-.93,-.86,p.y);
    vec3 metal=mix(vec3(.056,.032,.022),vec3(.46,.205,.056),brass);
    float warm=max(0.,-n.y*sign(p.y));
    return metal*(max(.035,light)*(.65+.6*marks)+vec3(1.4,.64,.22)*warm)+.006;
}
vec3 bench(vec3 p,vec3 d){
    Lamp l=sourceAt(p,0);
    float radius=length(p.xz/axes.xz);
    vec3 t=p*vec3(1,1,14);
    t.z+=.56*grain(t*.43)+.2*grain(p*3.);
    float board=.48+.55*billow(t*3.)+.27*grain(t*14.)+.18*grain(p*240.);
    vec3 light=l.irradiance*shadowTo(p,l,12)*l.dir.y;
    vec3 c=board*(vec3(.014,.021,.031)+vec3(.052,.041,.032)*light);
    c+=board*vec3(.19,.074,.019)*exp(-1.9*radius)*exp(-3.*(p.x-.54*bulb().x)*(p.x-.54*bulb().x));
    return c*(.15+.85*smoothstep(.51,.71,radius));
}
// ACES fit by Krzysztof Narkowicz.
vec3 display(vec3 c){
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),.0004,1.),vec3(.454545));
}
vec3 render(vec2 offset){
    vec2 uv=(2.*(gl_FragCoord.xy+offset)-uResolution)/uResolution.y;
    vec3 eye=vec3(1.22,1.03,4.55),aim=vec3(0,-.06,0);
    if(uCamMode==1){eye=vec3(-.73,.64,3.46);aim=vec3(-.10,.01,.82);}
    vec3 f=normalize(aim-eye),x=normalize(cross(f,vec3(0,1,0)));
    vec3 d=normalize(f*(uCamMode==1?6.1:3.55)+uv.x*x+uv.y*cross(x,f));
    float stop=d.y<-.0001?(-1.-eye.y)/d.y:100.;
    vec3 bg=vec3(.006,.012,.023)*(1.35-uv.y*.79);
    if(stop<16.)bg=mix(bench(eye+d*stop,d),bg,smoothstep(6.,16.,stop));
    float t=max(0.,length(eye)-1.26);
    for(int i=0;i<90;i++){
        if(t>stop || t>length(eye)+1.2)break;
        vec3 p=eye+d*t;
        vec2 h=fitting(p);
        if(h.x<.00032){stop=t;bg=hardware(p,d,h.y);break;}
        t+=h.x*.85;
    }
    vec2 a=roots(eye,d,1.),b=roots(eye,d,.98);
    vec3 T=vec3(1),direct=vec3(0),bounce=vec3(0);
    if(a.y>a.x){
        if(b.y<b.x)b=vec2(.5*(a.x+a.y));
        float end=min(stop,b.x);
        wall(eye+d*(a.x+end)*.5,d,end-a.x,T,direct,bounce);
        end=min(stop,a.y);
        if(T.r>.02)wall(eye+d*(b.y+end)*.5,d,end-b.y,T,direct,bounce);
    }
    vec3 c=direct+bounce+T*bg*(a.y>a.x && stop>a.x && stop<a.y ? .12 : 1.);
    if(uDebug==2)c=direct;
    if(uDebug==3)c=vec3(0);
    if(uDebug==4)c=bounce;
    c=uDebug==1?T:display(c);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    return c;
}

void main(){
    vec2 delta=vec2(.22,-.27);
    fragColor=vec4(.5*(render(delta)+render(-delta)),1.);
}
