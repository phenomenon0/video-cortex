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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-21-dust-sheet-echo
// Dust sheet echo | time in light travel units, observer at +Z.
uniform int uCamMode, uLightMode;
const mat2 spin=mat2(.8,.6,-.6,.8);
float cloud(vec2 p){
    float a=.56,t=0.;
    for(int k=0;k<8;k++){
        t+=a*(grain(vec3(p,7.))-.5);
        p=spin*p*2.08+5.32;
        a*=.66;
    }
    return t;
}
vec3 stars(vec2 uv,float freq,float strength){
    vec2 q=uv*freq;
    vec3 sum=vec3(0.);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 id=floor(q)+vec2(i,j);
        float b=lattice(vec3(id,freq));
        vec2 d=q-id-.5-.68*(vec2(lattice(vec3(id,11.)),lattice(vec3(id,23.)))-.5);
        float r=length(d)/freq;
        float w=.0010+.0012*sq(b);
        sum+=mix(vec3(.46,.69,1.),vec3(1.,.64,.39),lattice(vec3(id,8.)))*
            (bell(r,w)+.045*bell(r,w*2.6))*strength*smoothstep(.75,1.,b)*sq(sq(b));
    }
    return sum;
}
float wrapDelay(float x){return mod(x+.43,.86)-.43;}
vec3 experiment(vec2 uv){
    float age=.86*fract(uTime/3.);
    float r=length(uv);
    vec2 p=spin*uv;
    vec2 warp=vec2(cloud(2.1*p),cloud(2.4*p+17.));
    vec2 q=p+.18*warp;
    float broad=cloud(q*vec2(2.,4.5)+8.);
    float fine=cloud(q*vec2(5.,16.)+9.);
    // Shear stretches the condensations along the main flow. A second,
    // less inclined fold crosses the first at a different depth.
    float strand=cloud((p+.075*warp)*vec2(4.,34.)+2.);
    float rear=cloud(spin*(p-.13*warp)*vec2(3.,8.)-4.);
    float density=exp(5.*broad+2.6*fine+2.*strand);
    float rearDensity=exp(4.7*rear+1.6*strand);
    float trough=abs(q.y-.26*q.x-.13+.04*fine);
    float lane=bell(trough,.035)*smoothstep(-.5,.42,q.x);
    float base=.34+.14*uv.x+.145*warp.y+.075*broad;
    float fold=.17+.06*uv.x-.1*warp.x+.12*rear;
    float z0=(base+fold)*.5;

    float envelope=smoothstep(.09,.28,r)*(1.-smoothstep(.79,1.18,r));
    int steps=uReference!=0?96:48;
    float ds=.60/float(steps);
    float grazing=uLightMode==2?.17+1.7*smoothstep(-.6,.6,q.y):1.;
    vec3 L=vec3(0.),T=vec3(1.);
    for(int j=0;j<steps;j++){
        float h=.30-(float(j)+.5)*ds;
        float z=z0+h;
        float dist=sqrt(r*r+z*z+.000001);
        // The observer is at +Z. Subtract the direct path and sample
        // the periodic source at retarded time, including prior flashes.
        float dt=wrapDelay(age-(dist-z));
        float rho=(.048*bell(h,.118)+bell(z-base,.019))*density+
                  .57*bell(z-fold,.024)*rearDensity;
        rho*=1.-.96*lane;
        float tau=rho*ds*envelope*2.85;
        vec3 tr=exp(-tau*vec3(.7,.95,1.35));
        vec3 pulse=vec3(.28,.65,1.24)*bell(dt,.022)+vec3(.46,.21,.105)*bell(dt-.066,.048);
        float phase=phaseHG(z/dist,uLightMode==3?.61:.33)*4.*pi;
        vec3 source=(pulse*phase*1.32+vec3(.046,.025,.02))*grazing/(dist*dist+.08);
        L+=T*(1.-tr)*source;
        T*=tr;
        if(T.r<.02)break;
    }
    float burst=bell(wrapDelay(age),.036);
    vec3 sky=stars(uv,59.,.15)+stars(uv,13.,2.1);
    vec2 axis=spin*uv;
    float spikes=bell(axis.x,.0016)+bell(axis.y,.0016);
    sky+=mix(vec3(1.,.64,.36),vec3(.62,.81,1.),burst)*(1.+6.*burst)*(9.*bell(r,.008)+.36*bell(r,.018)+
        .078*bell(r,.068)+.013*bell(r,.19)+.31*spikes*exp(-r*26.));
    return vec3(.003,.005,.012)+L+T*sky;
}
// Filmic fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-experiment-render
out vec4 fragColor;
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    uv=uCamMode==1?uv*.46+vec2(.425,.12):uv*1.18;
    vec3 c=experiment(uv);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    fragColor=vec4(pow(clamp(c,0.,1.),vec3(1./2.2)),1.);
}
