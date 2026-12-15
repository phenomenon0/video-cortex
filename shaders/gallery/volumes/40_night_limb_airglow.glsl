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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-40-night-limb-airglow
// Night limb airglow | distances in km, accelerated gravity waves
uniform int uCamMode,uLightMode;
uniform float uOpen;
const float R=6371.;
mat2 spin(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float n(vec2 p){
    vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(lattice(vec3(i,8)),lattice(vec3(i+vec2(1,0),8)),f.x),
               mix(lattice(vec3(i+vec2(0,1),8)),lattice(vec3(i+1.,8)),f.x),f.y);
}
float fb(vec2 p){
    float s=0.,a=.49;
    for(int i=0;i<8;i++){
        s+=a*n(p);
        p=mat2(1.65,1.24,-1.24,1.65)*p+8.4;
        a*=.53;
    }
    return s;
}
vec3 sky(vec2 p){
    vec3 c=vec3(.004,.006,.011);
    for(int j=0;j<3;j++){
        float scale=32.+float(j)*37.;
        vec2 q=scale*p;
        vec2 i=floor(q);
        float v=lattice(vec3(i,3));
        vec2 d=(fract(q)-.24-.52*vec2(lattice(vec3(i,7)),lattice(vec3(i,9))))/scale;
        float w=max(.00039,.45/uResolution.y)/(uCamMode==1?1.9:1.);
        float r=dot(d,d)/(w*w);
        c+=mix(vec3(.55,.73,1),vec3(1,.78,.57),fract(v*117.))*
          smoothstep(.945,1.,v)*(.094+2.2*pow(v,480.))*(exp(-r)+.045*exp(-r*.09));
    }
    return c;
}
float clouds(vec2 p){
    // Wind shear winds the moist front around a low.
    vec2 d=(p-vec2(-350,1710))*.0029;
    float r=length(d);
    d=spin(5.1*exp(-.91*r))*d;
    d+=.82*vec2(fb(d*1.32),fb(d*1.53+6.));
    float vapor=fb(d*vec2(2.1,3.8))+.12*sin(d.y*3.);
    float cell=fb(p*.052+3.*vapor);
    return smoothstep(.42,.74,vapor+.44*(cell-.5))*(.5+.87*cell);
}
vec3 planet(vec2 p,float mu){
    float coast=fb(p*.0015+2.7)-.49;
    float land=smoothstep(-.002,.002,coast);
    float town=land*bell(coast-.031,.071)*smoothstep(.51,.73,fb(p*.011));
    float light=smoothstep(0.,.013,coast)*town*(.056+.75*sq(n(p*.16))+3.*pow(n(p*.32),8.));
    vec2 cp=p+vec2(-p.x,3400.-p.y)*(7./(max(.05,mu)*max(900.,length(vec2(p.x,3400.-p.y)))));
    float cloud=clouds(cp);
    float shade=clouds(cp+vec2(-8.,4.));
    float key=uLightMode==2?1.7:uLightMode==3?.48:1.;
    vec3 c=mix(vec3(.001,.002,.006),vec3(.003,.005,.009),land);
    c+=vec3(.048,.085,.138)*cloud*(1.25-.79*shade)*key;
    c+=mix(vec3(1.,.36,.08),vec3(1.,.72,.39),n(p*.064))*light*exp(-4.*cloud);
    return c;
}
vec3 glow(vec3 p,float z,float t){
    float x=p.x+.16*p.z+19.*sin(p.z*.007+p.x*.004);
    float crest=.012*x+.001*p.z-t+1.1*sin(.005*x+.004*p.z);
    float w=sin(crest);
    float packet=bell(x-240.,610.);
    float ripple=sin(.043*x-3.*t+2.*sin(.008*x+.002*p.z)) * packet;
    float strength=.84+.28*w+.22*ripple+.14*sin(.021*x-.003*p.z-2.*t);
    float green=bell(z-96.-2.4*w-1.2*ripple,5.3)*strength;
    float red=bell(z-240.-12.*w,51.)*(.68+.34*sin(p.x*.006-t)+.18*w);
    return vec3(.000118,.00165,.00063)*green+vec3(.000104,.000017,.000024)*red;
}
vec3 experiment(vec2 uv){
    float t=2.*pi*fract(uTime/3.);
    float zoom=uCamMode==1?2.35:1.;
    vec2 slope=uv*.29/zoom;
    slope.y-=uCamMode==1?.028:.041;
    slope=spin(.136)*slope;
    vec3 ray=normalize(vec3(slope,-1));
    vec3 eye=vec3(0.,R,3400.);
    float b=-dot(eye,ray);
    vec3 nearPt=eye+b*ray;
    float h=length(nearPt)-R;
    bool hit=h<0.;
    vec3 bg=hit?vec3(0):sky(slope);
    if(h>470.)return bg;
    float end=sqrt(max(0.,(470.-h)*(2.*R+470.+h)));
    float rock=sqrt(max(0.,-h*(2.*R+h)));
    if(hit) bg=planet((nearPt-rock*ray).xz,rock/R);
    float ds=(end-rock)/float(uReference!=0?144:72);
    vec3 sum=vec3(0),farLight=vec3(0);
    float trans=1.;
    for(int i=0;i<(uReference!=0?144:72);i++){
        float s=end-(float(i)+.5)*ds;
        vec3 p=nearPt-ray*s;
        float z=length(p)-R;
        float T=exp(-ds*.014*exp(-max(z,0.)/8.));
        sum+=trans*ds*glow(p,z,t);
        if(!hit)farLight+=ds*glow(nearPt+ray*s,z,t);
        trans*=T;
        if(trans<.002)break;
    }
    if(!hit)sum+=trans*trans*farLight;
    // Low altitude moonlit Rayleigh haze and extinction on the full chord.
    float transmission=hit?trans:trans*trans;
    vec3 scatter=vec3(.009,.026,.065)*(1.-transmission);
    return sum+scatter+bg*transmission;
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-experiment-render
out vec4 fragColor;
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 L=max(experiment(uv),vec3(0));
    if(uLightMode==1)L=vec3(dot(L,vec3(.2126,.7152,.0722)));
    // Filmic fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
    vec3 film=L*(2.51*L+.03)/(L*(2.43*L+.59)+.14);
    fragColor=vec4(pow(film,vec3(1./2.2)),1);
}
