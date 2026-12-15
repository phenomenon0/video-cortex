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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-experiment-common
// Series III: orthographic sections use scene units; angular views use radians.
vec3 domainExtent() {
    return vec3(1.);
}
const float pi = 3.14159265359;
float sq(float x) {
    return x * x;
}
float bell(float x, float width) {
    return exp(-sq(x / width));
}
float sphereMask(vec2 uv, float radius) {
    return 1. - smoothstep(radius - .003, radius + .003, length(uv));
}
vec3 nightSky(vec2 uv) {
    vec2 cell = uv * 105.;
    float seed = lattice(vec3(floor(cell), 3.));
    vec2 offset = vec2(fract(seed * 51.), fract(seed * 341.)) * .6 + .2;
    float star =
        exp(-55. * dot(fract(cell) - offset, fract(cell) - offset)) * smoothstep(.945, 1., seed);
    return vec3(.002, .004, .011) + star * vec3(.9, .94, 1.);
}
vec3 daylight(vec2 uv) {
    float haze = exp(-3. * max(uv.y + .38, 0.));
    float mist = billow(vec3(2.8 * uv + vec2(.013 * uTime, 0.), 2.));
    return mix(vec3(.070, .16, .33), vec3(.48, .50, .52), haze) * (.82 + .32 * mist);
}
vec3 wavelengthMicrons() {
    return vec3(.65, .55, .45);
}
float scatteringAngle(vec2 slope) {
    return atan(length(slope));
}
vec3 interfaceTransmission(vec3 cosI, vec3 cosT, vec3 index) {
    vec3 rs = (cosI - index * cosT) / max(cosI + index * cosT, vec3(1.e-8));
    vec3 rp = (index * cosI - cosT) / max(index * cosI + cosT, vec3(1.e-8));
    return 1. - .5 * (rs * rs + rp * rp);
}
// Prism deviation distribution: uniform incident flux sampled in impact parameter.
vec3 iceRefraction(float angle, float blur) {
    vec3 index = vec3(1.307, 1.311, 1.317), sum = vec3(0.);
    for (int j = 0; j < 256; j++) {
        float incidence = asin((float(j) + .5) / 256.);
        vec3 exitSine = index * sin(pi / 3. - asin(sin(incidence) / index));
        vec3 deviation = incidence + asin(clamp(exitSine, -1., 1.)) - pi / 3.;
        vec3 weight = exp(-pow(abs((angle - deviation) / blur), vec3(2.)));
        vec3 entry = asin(sin(incidence) / index), exitAngle = pi / 3. - entry;
        vec3 cosOut = sqrt(max(vec3(0.), 1. - exitSine * exitSine));
        vec3 transmission = interfaceTransmission(vec3(cos(incidence)), cos(entry), index) *
                            interfaceTransmission(cos(exitAngle), cosOut, 1. / index);
        sum += weight * transmission * (1. - step(vec3(1.), exitSine));
    }
    return sum / (256. * blur);
}

// Equal-weight disk quadrature matching the radial second moment of a uniform disk.
vec2 diskOffset(int sampleIndex, float radius) {
    if (sampleIndex == 0)
        return vec2(0.);
    float phi = .5 * pi * float(sampleIndex - 1);
    return sqrt(5. / 8.) * radius * vec2(cos(phi), sin(phi));
}
float diskSampleAngle(vec2 slope, int sampleIndex, float radius) {
    vec3 view = normalize(vec3(slope, 1.)),
         source = normalize(vec3(diskOffset(sampleIndex, radius), 1.));
    return atan(length(cross(view, source)), dot(view, source));
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-31-ice-plate-light-pillar
// Ice plate light pillar
uniform int uCamMode,uLightMode;
out vec4 fragColor;
float phase,px;
float n(vec2 p){
 vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
 return mix(mix(lattice(vec3(i,0)),lattice(vec3(i+vec2(1,0),0)),f.x),
 mix(lattice(vec3(i+vec2(0,1),0)),lattice(vec3(i+1.,0)),f.x),f.y);
}
float fb(vec2 p){
 float a=.51,h=0.;
 for(int i=0;i<7;i++){
 h+=a*n(p);p=mat2(1.8,1.,-1.,1.8)*p+11.;a*=.51;
 }return h;
}
float edge(float d){return 1.-smoothstep(-px,px,d);}
vec3 alpine(vec2 q){
 float haze=exp(-max(q.y,0.)*7.);
 float veil=fb(q*vec2(4,18)+3.);
 vec3 sky=mix(vec3(.002,.005,.019),vec3(.085,.132,.21),haze*(.6+veil));
 sky+=vec3(.018,.022,.035)*smoothstep(.48,.79,veil);
 vec2 st=q*128.;
 float seed=lattice(vec3(floor(st),3.));
 vec2 offset=fract(seed*vec2(321.,71.))*.72+.14;
 float width=max(.07,px*128.);
 sky+=vec3(.58,.75,1.)*bell(length(fract(st)-offset),width)*sq(.07/width)*smoothstep(.942,1.,seed)*(1.-haze);
 for(int i=0;i<3;i++){
 float k=float(i);
 float x=q.x+7.21*k;
 float ridge=.025+.30*abs(q.x)+.23*(fb(vec2(x*4.,37.))-.47)-.05*k;
 float h=ridge-q.y;
 vec2 p=vec2(x*39.-q.y*16.,q.y*14.);
 p+=2.4*fb(p*.4);
 float r=fb(p);
 float facet=fb(p+vec2(.094,0.))-r;
 float snow=smoothstep(.32,.54,r+q.y-.07-h*.48+facet*1.6);
 vec3 rock=mix(vec3(.004,.009,.024),vec3(.067,.11,.189),snow*(.56+2.4*facet));
 sky=mix(sky,rock*(.55+r*.75)+vec3(.011,.018,.034)*(2.-k),edge(-h));
 }
 return sky;
}
vec3 forest(vec2 q,vec3 sky,vec3 light){
 for(int i=0;i<3;i++){
 float k=float(i),freq=94.-23.*k;
 float x=q.x*freq+13.87*k;
 float ground=-.052+.085*abs(q.x)+.061*(fb(vec2(q.x*9.,k+4.))-.5)-.013*k;
 float d=q.y-ground;
 float a=0.;
 for(int j=-1;j<=1;j++){
 float id=floor(x)+float(j);
 float seed=lattice(vec3(id,k,17));
 float height=(.4+2.36*seed)*(.35+1.15*n(vec2(id*.13,k)))/freq;
 float t=(q.y-ground)/height;
 float dx=abs(x-id-.5-.75*(fract(seed*31.)-.5)+t*.095*(seed-.5));
 float w=(1.-t)*(.31+.42*fract(seed*78.))*(.28+.78*n(vec2(id*3.+sign(x-id-.5),t*32.+dx*3.)));
 float tree=max(t-1.,(dx-w)/(freq*height));
 if(tree*height<d){d=tree*height;a=seed;}
 }
 vec3 tint=vec3(.002,.005,.012)+vec3(.006,.011,.019)*(2.-k);
 sky=mix(sky,tint+light*.06*bell(q.x,.084)*(.35+a),edge(d));
 }
 return sky;
}
// Projected diamond dust. One row of descent per cycle, wrapped over
// the full altitude band instead of respawning at individual cell edges.
float dust(vec2 q,float eye){
 if(abs(q.x)>.106)return 0.;
 float sum=0.;
 for(int i=0;i<3;i++){
 float layer=float(i);
 float z=1.32+.18*layer;
 vec2 p=q+vec2(eye*(1./z-1./3.)-.006*sin(phase+layer),0.);
 p.x+=.009*sin(q.y*51.+layer*7.+phase);
 vec2 grid=p*vec2(91.,1.);
 vec2 id=floor(grid);
 // Repeat identical horizontal tapes at successive heights with
 // independent fall phases per column.
 float seed=lattice(vec3(id.x,layer,7));
 float spacing=.042+.049*fract(seed*53.);
 grid.y=q.y/spacing+phase/(2.*pi)+seed*13.;
 float fy=fract(grid.y);
 vec2 offset=vec2(fract(seed*73.)*.54+.23,.5);
 vec2 delta=(vec2(fract(grid.x),fy)-offset)*vec2(1./91.,spacing);
 float w=max(px*1.08,.00065);
 float flash=.5+.5*sin(phase*(2.+layer)+seed*341.+q.y*115.);
 sum+=bell(length(delta),w)*sq(.00065/w)*sq(sq(flash))*bell(q.x,.007+.08*max(q.y,0.));
 }
 return sum*smoothstep(.0,.09,q.y)*(1.-smoothstep(.30,.435,q.y));
}
float pillar(vec2 q,float eye,float power){
 if(abs(q.x)>.12 || q.y<.0)return 0.;
 int steps=uReference!=0?192:96;
 float sum=0.,ds=2.98/float(steps);
 vec3 d=normalize(vec3(q.x-eye/3.,q.y,1.));
 for(int j=0;j<steps;j++){
 float u=(float(j)+.5)/float(steps)*2.-1.;
 float z=1.5+1.49*u*(.15+.85*u*u);
 ds=2.98*(.15+2.55*u*u)/float(steps);
 vec3 p=vec3(eye,.18,0.)+d*(z/d.z);
 vec3 l=vec3(0.,.18,3.)-p;
 vec3 b=normalize(l)-d;
 // Horizontal mirrors require a vertical half vector. The ratio
 // below is the squared tangent of the required plate tilt.
 float tilt2=dot(b.xz,b.xz)/max(.0000001,b.y*b.y);
 float y=p.y+.021*sin(p.x*12.+2.*z+phase);
 float layer=(.37*bell(y-.35,.21)+bell(y-.475,.119)+.56*bell(y-.646,.066))*(.18+1.7*grain(vec3(14.*p.x+sin(phase),36.*p.y+.48*cos(phase),p.z*6.)));
 sum+=ds*layer*exp(-tilt2/.0018-.17*z)/(.016+dot(l,l));
 }
 return power*sum;
}
vec3 experiment(vec2 uv){
 phase=2.*pi*fract(uTime/3.);
 float eye=.086*sin(phase);
 float scale=uCamMode==1?.172:.35;
 px=scale/uResolution.y*1.4;
 vec2 q=uv*scale+vec2(eye/3.,uCamMode==1?.092:.148);
 vec2 v=q;
 vec3 col=alpine(q-vec2(eye*.30,0.));
 vec3 lamp=uLightMode==3?vec3(.56,.83,1.):vec3(1.,.409,.095);
 float power=uLightMode==1?.23:uLightMode==2?.62:1.;
 col=forest(q-vec2(eye*.086,0.),col,lamp*power);
 float shore=-.063+.006*(fb(vec2(q.x*26.,9.))-.5);
 float bank=-.054+.011*(fb(vec2(q.x*16.,12.))-.5);
 if(q.y<shore){
 float z=-.18/q.y;
 vec2 p=vec2(eye+(q.x-eye/3.)*z,z);
 float frost=fb(p*vec2(12,41));
 float rough=fb(p*vec2(25,280));
 col=alpine(vec2(q.x-eye*.30,-q.y-.064)+.027*(rough-.5))*.34+vec3(.022,.039,.067)*frost;
 col+=lamp*power*bell(q.x+.13*(rough-.5),.011)*exp(10.*(q.y-shore))*.67;
 col+=vec3(.066,.11,.165)*smoothstep(.51,.72,frost+.18*(rough-.5));
 }else{
 float drift=fb(q*vec2(165,530));
 vec3 snow=(vec3(.08,.13,.21)+lamp*power*.98*bell(q.x,.077))*(.4+drift);
 col=mix(col,snow,edge(q.y-bank)*smoothstep(shore,shore+.004,q.y));
 }
 col*=1.-.75*bell(q.x,.007)*bell(q.y+.059,.0018);
 float pole=max(abs(q.x)-.0016,max(-q.y-.059,q.y));
 col=mix(col,vec3(.002,.004,.009),edge(pole));
 float r=length(v);
 float lum=18.*bell(r,.006)+.85*bell(r,.018)+.12*bell(r,.07)+.032*bell(r,.19);
 float ice=pillar(v,eye,power);
 col+=lamp*(power*lum+ice*4.8+power*dust(q,eye)*1.65);
 return col;
}
void main(){
 vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
 vec3 c=experiment(uv);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(pow(c/(1.+c),vec3(1./2.2)),1.);
}
