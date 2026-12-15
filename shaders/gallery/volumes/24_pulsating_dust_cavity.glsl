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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-24-pulsating-dust-cavity
// Pulsating dust cavity
uniform int uLightMode, uCamMode;
uniform float uOpen;
float flash(float phase){
    return exp(5.8*(cos(phase)-1.));
}
vec3 stars(vec2 uv,float scale,float seed){
    vec2 q=uv*scale;
    vec3 id=vec3(floor(q),seed);
    float mag=lattice(id);
    vec2 v=fract(q)-.19-.62*vec2(lattice(id+3.),lattice(id+8.));
    float width=.0012*scale*(.65+.7*mag);
    float d=length(v);
    return mix(vec3(.45,.68,1.),vec3(1.,.73,.45),lattice(id+12.))*
        smoothstep(.86,1.,mag)*(.06+1.4*pow(mag,50.))*
        (bell(d,width)+.04*bell(d,width*2.3))*(1.-smoothstep(.14,.19,d));
}
vec3 experiment(vec2 uv){
    float phase=2.*pi*fract(uTime/3.);
    float b=length(uv);
    vec3 sky=vec3(.002,.004,.009)+stars(uv,35.,9.)+stars(uv,75.,1.)*.22;
    if(b>=1.22)return sky;
    float span=sqrt(1.22*1.22-b*b);
    int steps=uReference!=0?1024:(uCamMode==1?768:512);
    float ds=2.*span/float(steps);
    vec3 L=vec3(0.);
    float T=1.,starT=1.;
    for(int i=0;i<steps;i++){
        float z=span-(float(i)+.5)*ds;
        vec3 p=vec3(uv,z);
        float r=length(p);
        if(r<.30)continue;
        vec3 n=p/r;
        // Wind clears a longer channel along the tilted low-density axis.
        vec3 axis=normalize(vec3(.9,.32,.32));
        float pole=dot(n,axis);
        vec3 q=.62*n+.38*p;
        vec3 curl=vec3(grain(q*3.),grain(q*3.+8.),grain(q*3.-9.))-.5;
        q+=.21*curl;
        float mass=billow(q*2.35+4.);
        float R=.695+.225*sq(pole)-.44*(mass-.5);
        float d=r-R;
        if(abs(d)>.31)continue;
        // Corrugated compression front and diffuse upstream material.
        vec3 w=p+.24*curl;
        float bend=billow(w*6.+23.)-.5;
        w+=vec3(.14,-.12,.1)*bend;
        float eddy=billow(w*18.)-.5;
        float fine=billow(w*54.+7.)-.5;
        fine+=.19*(grain(w*169.+eddy)-.5);
        d+=.31*bend+.109*eddy+.037*fine;
        float fill=exp(8.*(mass-.56)+5.*bend+5.*eddy+3.*fine);
        float column=fill*(.13+.87*smoothstep(.12,.79,1.-abs(n.z)));
        float skin=bell(d,.013);
        float rho=column*(22.*skin+2.1*bell(d-.033,.06)+.8*bell(d-.11,.089));
        rho*=smoothstep(.30,.39,r)*(1.-smoothstep(1.13,1.22,r))*(1.-smoothstep(.24,.31,abs(r-R)));
        float incident=exp(-column*(.50*smoothstep(-.024,.024,d)+.36*smoothstep(-.07,.17,d)));
        float pulse=flash(phase-2.*pi*(r-z)/1.88);
        vec3 tint=mix(vec3(1.,.30,.11),vec3(.105,.52,1.),smoothstep(-.18,.21,n.z+.46*bend-.055));
        float gain=1.;
        if(uLightMode==2)gain=.25+1.8*max(0.,dot(n,normalize(vec3(-1.,.5,.1))));
        if(uLightMode==3)gain=.15+2.6*max(0.,-n.z);
        float a=1.-exp(-rho*ds);
        L+=T*a*tint*gain*(.17+1.48*pulse)*incident*(.46+1.3*skin)/(.2+r*r);
        T*=1.-a;
        if(z>0.)starT=T;
        if(T<.02)break;
    }
    float flux=(.14+flash(phase))*(uLightMode==1?.24:1.);
    vec2 v=abs(uv);
    float rays=(bell(v.x,.0015)+bell(v.y,.0015))*exp(-b*26.);
    vec3 source=vec3(1.,.83,.6)*flux*(48.*bell(b,.008)+.54*rays+.046/(.002+sq(b/.11)));
    return L+starT*source+sky*T+vec3(.0018,.002,.003)*(1.-smoothstep(1.,1.22,b));
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-experiment-render
// Filmic curve by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
out vec4 fragColor;
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    if(uCamMode==1)uv=uv*.4+vec2(.662,-.25);
    vec3 c=experiment(uv);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    fragColor=vec4(pow(clamp(c,0.,1.),vec3(1./2.2)),1.);
}
