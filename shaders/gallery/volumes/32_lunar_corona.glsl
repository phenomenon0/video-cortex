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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-32-lunar-corona
// Lunar corona
// J1 power series near the origin and its oscillatory asymptote farther out.
float airy(float x) {
    if (x < .001)
        return 1.;
    float amplitude;
    if (x < 7.) {
        float term = 1.;
        amplitude = term;
        for (int k = 1; k <= 16; k++) {
            term *= -.25 * x * x / (float(k) * float(k + 1));
            amplitude += term;
        }
    } else {
        float phase = x - .75 * pi;
        amplitude = 2. / x * sqrt(2. / (pi * x)) *
                    (cos(phase) * (1. + 15. / (128. * x * x)) - .375 * sin(phase) / x);
    }
    return amplitude * amplitude;
}
uniform int uCamMode, uLightMode;
uniform float uLoop;
float field(vec2 p,float z){
    float f=0.,w=.43;
    for(int i=0;i<8;i++){
        f+=w*(grain(vec3(p,z))-.5);
        p=mat2(1.62,1.24,-1.24,1.62)*p+3.25;
        w*=.61;
    }
    return f;
}
// Two successive parcels cross the view at the same wind velocity.
float parcel(vec2 p,float t,float z){
    p-=vec2(.53,.09)*t;
    vec2 q=vec2(p.x,p.y-.21*p.x)*vec2(2.3,4.8);
    if(z>60.)q=vec2(1.45*q.x,.57*q.y+.41*q.x);
    q+=.94*vec2(field(q*.51,z),field(q*.62,z+4.));
    return field(q,z+9.);
}
float veil(vec2 p,float t,float z){
    float b=fract(t+.5);
    return parcel(p,t,z)*sq(sin(pi*t))+parcel(p,b,z+25.)*sq(sin(pi*b));
}
float sea(vec2 p,vec2 c,vec2 s){return length((p-c)/s);}
vec3 moon(vec2 p){
    float h=sqrt(max(0.,1.-dot(p,p)));
    float grit=field(12.*p,22.);
    vec2 q=p+.22*vec2(field(p*4.,2.),field(p*5.,8.))+.08*grit;
    float d=min(sea(q,vec2(-.31,.37),vec2(.34,.29)),sea(q,vec2(-.64,.02),vec2(.21,.45)));
    d=min(d,sea(q,vec2(.29,.34),vec2(.19,.18)));
    d=min(d,sea(q,vec2(.40,.07),vec2(.23,.18)));
    d=min(d,sea(q,vec2(.69,.27),vec2(.104,.13)));
    d=min(d,sea(q,vec2(-.28,-.15),vec2(.21,.14)));
    d=min(d,sea(q,vec2(.62,-.17),vec2(.14,.19)));
    d=min(d,sea(q,vec2(-.53,-.34),vec2(.11,.14)));
    float albedo=.29+.59*smoothstep(.61,1.39,d)+.68*grit+.38*field(4.*p,15.);
    // Bright ejecta fan on the southern highlands.
    vec2 x=p-vec2(-.13,-.64);
    float rays=grain(vec3(x/max(length(x),.001)*13.,11.));
    albedo+=.48*bell(length(x),.056)+.31*rays*exp(-3.8*length(x));
    return vec3(1.,.965,.88)*max(.15,albedo)*(.65+.35*h);
}
vec3 experiment(vec2 uv){
    float t=fract(uTime/3.),phase=2.*pi*t;
    vec2 p=uv-vec2(.03,.08);
    vec2 slope=.086*p;
    float angle=scatteringAngle(slope);
    float thin=veil(p,t,3.);
    float low=veil(p*1.03+vec2(.4,.76),fract(t+.17),65.);
    float tau=.103+1.48*smoothstep(-.235,.34,thin);
    float bank=3.9*smoothstep(.015,.41,low-.19*p.y-.047);
    float T=exp(-tau),B=exp(-bank);
    float radius=10.7+1.85*cos(phase+.72)+.85*thin;
    float spread=.039+.019*sin(phase)+.03*abs(thin);
    vec3 L=vec3(0.);
    for(int k=0;k<5;k++){
        float theta=diskSampleAngle(slope,k,.00445);
        vec3 base=2.*pi*radius*sin(theta)/wavelengthMicrons();
        for(int j=-2;j<=2;j++){
            vec3 x=base*(1.+spread*float(j));
            L+=vec3(airy(x.r),airy(x.g),airy(x.b))*.04;
        }
    }
    vec3 sky=vec3(.0016,.003,.008);
    vec2 cell=42.*p;
    float seed=lattice(vec3(floor(cell),6.));
    vec2 delta=fract(cell)-.2-.6*fract(seed*vec2(51.,341.));
    float star=smoothstep(.985,1.,seed)*exp(-dot(delta,delta)*108.);
    sky+=smoothstep(.25,.95,length(p))*star*vec3(.44,.57,.76)*T*B;
    float r=angle/.00445;
    float aa=1.1*fwidth(r);
    float mask=1.-smoothstep(1.-aa,1.+aa,r);
    vec3 disk=vec3(0.);
    if(mask>0.)disk=moon(slope/.00445)*mask;
    vec3 halo=vec3(.32,.59,1.)*(.022+.93/(1.+sq(6.*length(p))));
    vec3 diffraction=vec3(.87,.97,1.12)*mix(L,L.ggg,.145);
    vec3 light=B*(tau*T*14.*diffraction/(1.+2.8*L.g)+halo*(1.-T)+9.*T*disk);
    light+=(1.-B)*halo*(.25+.92*B)+vec3(1.,.94,.82)*.29*exp(-max(0.,r-1.)*1.75);
    return sky+light;
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-experiment-render
out vec4 fragColor;
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    if(uCamMode==1)uv=uv*.33+vec2(.03,.08);
    vec3 L=experiment(uv);
    if(uLightMode==2)L*=vec3(1.25,.87,.63);
    if(uLightMode==3)L*=1.5;
    if(uLightMode==1)L=vec3(dot(L,vec3(.213,.715,.072))*.53);
    fragColor=vec4(pow(L/(1.+L),vec3(1./2.2)),1.);
}
