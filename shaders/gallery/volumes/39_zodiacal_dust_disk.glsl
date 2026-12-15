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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-39-zodiacal-dust-disk
// Zodiacal dust disk
uniform int uLightMode, uCamMode;
uniform float uLoop;

// Fixed tangent-plane catalogue, Gaussian cores and broad optical wings.
vec3 stars(vec2 p,float scale,float seed,float width,float gain){
    vec2 q=p*scale, id=floor(q);
    vec3 k=vec3(id,seed);
    vec2 x=(fract(q)-.15-.7*vec2(lattice(k),lattice(k+12.)))/scale;
    float m=lattice(k+32.);
    float w=min(.056/scale,sqrt(sq(width)+sq(.56/uResolution.y)));
    float r2=dot(x,x)/(w*w);
    vec3 tint=mix(vec3(.51,.73,1.),vec3(1.,.63,.32),sq(lattice(k+2.)));
    return tint*gain*pow(m,13.)*(exp(-r2)+.032*exp(-r2*.108)+.002*exp(-r2*.041));
}

vec3 experiment(vec2 uv){
    float a=2.*pi*fract(uTime/3.);
    float z=uCamMode==1?.44:1.;
    vec2 v=mat2(.8,.6,-.6,.8)*uv*z;
    vec3 ray=normalize(vec3(-1.,.62*v.y,.62*v.x+(uCamMode==1?.167:.53)));
    // Survey ellipse around the 1 AU vantage point, fixed sky pointing.
    vec3 eye=normalize(vec3(1.,.052*sin(a),.078*cos(a)));
    if(uLightMode==2)eye=normalize(vec3(1.,.009*sin(a),.078*cos(a)));
    if(uLightMode==3)eye=normalize(vec3(1.,.095+.04*sin(a),.078*cos(a)));
    float nearSun=-dot(ray,eye);
    float b=length(cross(ray,eye));
    float h=sqrt(.035*.035+b*b);
    float limb=max(.00025,.46*.62*z/uResolution.y);
    float sun=1.-smoothstep(.00465-limb,.00465+limb,b);
    // Integrate in angular coordinates about closest approach.
    int steps=uReference!=0?192:96;
    float lo=atan(-nearSun/h), da=(atan((4.-nearSun)/h)-lo)/float(steps);
    float L=0.;
    for(int i=0;i<steps;i++){
        float t=tan(lo+(float(i)+.5)*da);
        vec3 p=eye+(nearSun+h*t)*ray;
        float r=max(.035,length(p));
        // Warm, vertically extended population plus a colder inclined family.
        float lat=(p.y+.012*p.z)/r;
        float cold=(p.y-.019*p.x-.026*p.z)/r;
        float family=bell(abs(cold)-.082,.021)*bell(r-1.92,.59);
        float density=(exp(-sqrt(sq(lat/.103)+.038))+.51*bell(cold,.033)+.45*family)
                     *pow(r,-1.3)*smoothstep(.05,.15,r);
        L+=(t>0.?1.-sun:1.)*density*phaseHG(-t*h/r,.39)*da*h*(1.+t*t)/(r*r);
    }
    // Field in one common gnomonic chart for both focal lengths.
    vec2 sky=mat2(.8,-.6,.6,.8)*vec2(ray.z/(-ray.x)-.53,ray.y/(-ray.x))/.62;
    float focal=uCamMode==1?.52:1.;
    vec3 q=vec3(sky*3.6,3.);
    float cloud=billow(q+billow(q*1.7))+.32*(billow(q*9.)-.5)+.14*(grain(q*55.)-.5);
    float gal=bell(sky.x-.52*sky.y-.77+.27*(cloud-.5),.29);
    float veil=gal*smoothstep(.31,.75,cloud);
    vec3 c=vec3(.00059,.00127,.0031)*(.68+cloud)+vec3(.009,.015,.028)*veil;
    c+=stars(sky,74.,3.,.00076*focal,.115)*(.74+veil*4.)
       +stars(sky,25.,5.,.00122*focal,1.25)
       +stars(sky,7.,7.,.00225*focal,7.);
    c+=vec3(1.,.614,.316)*.141*pow(L,1.24);
    if(uLightMode!=1){
        // Solar disk with an extended instrument response.
        c*=1.-sun;
        c+=vec3(1.,.87,.66)*(.00016/(sq(b)+.000013)+45.*sun+6.*bell(b,.014));
    }
    return c;
}
out vec4 fragColor;
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 c=experiment(uv);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(c/(1.+c),vec3(1./2.2)),1.);
}
