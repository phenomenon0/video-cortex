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
// Prism deviation distribution: cosine-weighted incidence, uniform flux in impact parameter.
vec3 iceRefraction(float angle, float blur) {
    vec3 index = vec3(1.307, 1.311, 1.317), sum = vec3(0.);
    for (int j = 0; j < 256; j++) {
        float incidence = (.5*pi)*(float(j)+.5)/256.;
        vec3 exitSine = index * sin(pi / 3. - asin(sin(incidence) / index));
        vec3 deviation = incidence + asin(clamp(exitSine, -1., 1.)) - pi / 3.;
        vec3 weight = exp(-pow(abs((angle - deviation) / blur), vec3(2.)));
        vec3 entry = asin(sin(incidence) / index), exitAngle = pi / 3. - entry;
        vec3 cosOut = sqrt(max(vec3(0.), 1. - exitSine * exitSine));
        vec3 transmission = interfaceTransmission(vec3(cos(incidence)), cos(entry), index) *
                            interfaceTransmission(cos(exitAngle), cosOut, 1. / index);
        sum += (.5*pi*cos(incidence))*weight * transmission * (1. - step(vec3(1.), exitSine));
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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-29-cirrus-ice-halo
// Cirrus ice halo
uniform int uCamMode, uLightMode;
uniform float uOpen, uLoop;
float noise2(vec2 p){
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(lattice(vec3(i,1)),lattice(vec3(i+vec2(1,0),1)),f.x),
               mix(lattice(vec3(i+vec2(0,1),1)),lattice(vec3(i+1.,1)),f.x),f.y);
}
float tufts(vec2 p,float footprint){
    float sum=0., a=.52;
    for(int k=0;k<6;k++){

        sum+=a*mix(noise2(p),.5,smoothstep(.32,1.25,footprint));
        p=mat2(1.82,.94,-.94,1.82)*p+13.3;
        footprint*=2.05;
        a*=.53;
    }
    return sum;
}
// Two overlapping lifetimes for advection through a persistent humidity field.
float plume(vec2 p,float t){
    float pixel=max(length(dFdx(p)),length(dFdy(p)));
    p.x-=.19*t;
    float humid=tufts(p*2.4,pixel*2.4);
    p.y+=.105*tufts(p*1.6,pixel*1.6)+.025*tufts(p*5.,pixel*5.)+.10*sq(humid);
    p.x+=.12*humid;
    p*=vec2(4.,15.);
    p.x-=.22*t;
    float body=tufts(p,pixel*15.);
    float filaments=tufts(p*vec2(2.5,4.3)+8.,pixel*64.);
    return 2.7*sq(max(0.,body+.73*filaments+1.08*humid-1.385));
}
float deck(vec2 p,float t){
    float b=fract(t+.5);
    return mix(plume(p,t),plume(p,b),sq(cos(pi*t)));
}
vec3 experiment(vec2 uv){
    float t=fract(uTime/3.);
    if(uCamMode==1)uv=uv*.39+vec2(.48,.43);
    vec2 slope=.58*(uv-vec2(-.08,.10));
    float a=scatteringAngle(slope);
    float h=uLightMode==2?.79:1.02;
    vec3 ray=normalize(vec3(slope,1.));
    float up=ray.y*cos(h)+ray.z*sin(h);
    vec2 p=vec2(ray.x,ray.y)/max(.14,up);
    float high=deck(mat2(.94,-.34,.34,.94)*p+2.,t);
    float low=deck(mat2(.99,.135,-.135,.99)*p*1.45-5.,fract(t+.23));
    float tau=(.009+.85*high+.135*low)/max(.25,up);
    float trans=exp(-tau);
    vec3 sky=mix(vec3(.009,.085,.278),vec3(.56,.64,.73),exp(-5.*max(up,0.)));
    vec3 sun=uLightMode==2?vec3(1.,.71,.45):vec3(1.,.94,.85);
    float glare=uLightMode==1?.08:uLightMode==3?1.65:1.;
    vec3 L=sky*trans+sun*(1.-trans)*(.54+.075/(.035+a*a));
    L+=sun*glare*(.0026/(.00039+a*a)+.79*bell(a,.017)+24.*(1.-smoothstep(.0038,.0055,a)))*trans;
    vec3 phase=iceRefraction(a,.008+.14*max(0.,a-.415));
    L+=sun*phase*tau*trans*.72;
    return L;
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-experiment-render
out vec4 fragColor;
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 L=max(experiment(uv),vec3(0.));
    if(uLightMode==1)L=vec3(dot(L,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(L/(1.+L),vec3(1./2.2)),1.);
}
