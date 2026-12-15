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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-35-polarized-skylight
// Polarized skylight
uniform int uLightMode, uCamMode;
uniform float uOpen;
// Condensation layer with a shared lifting level, shear and turbulent edge erosion.
float density(vec3 p){
    float h=(p.y-1.)*2.45;
    vec3 q=p*vec3(2.6,3.9,2.6)+vec3(7.4,11.,2.);
    q.x-=h*.32;
    float cover=grain(q*.57);
    float shape=billow(q*1.75+cover);
    float gap=length((p.xz-vec2(.12,1.42))*vec2(1.,.71));
    float d=.51*cover+.49*shape-.517-.25*h*h-.12*bell(h,.09)
           -.38*(1.-smoothstep(.36,.98,gap));
    if(d<-.105||h>1.||h<0.) return 0.;
    vec3 eddy=q*10.+shape*3.;
    d+=.143*(billow(eddy)-.5)+.025*(grain(eddy*5.)-.5);
    return smoothstep(-.014,.082,d)*smoothstep(0.,.076,h);
}
vec4 clouds(vec3 ray,vec3 sun){
    float count=mix(224.,122.,smoothstep(.12,.68,ray.y));
    float ds=.41/(ray.y*count);
    float T=1.;
    float shift=.36*(lattice(vec3(gl_FragCoord.xy,7.))-.5);
    vec3 sum=vec3(0);
    for(int j=0;j<224;j++){
        if(float(j)>=count) break;
        vec3 p=ray*(1./ray.y+(float(j)+.5+shift)*ds);
        float d=density(p);
        if(d<.001) continue;
        float tau=0.;
        for(int k=0;k<6;k++) tau+=density(p+sun*(.025+.05*float(k)));
        vec3 source=vec3(.24,.37,.63)*(.52+1.8*(p.y-1.)+.58*exp(-tau))
                  +vec3(5.3,4.57,3.63)*exp(-.76*tau);
        float a=1.-exp(-31.*d*ds);
        sum+=T*a*source;
        T*=1.-a;
        if(T<.02) break;
    }
    return mix(vec4(.91,1.11,1.43,0.),vec4(sum,T),smoothstep(.047,.26,ray.y));
}
vec3 mount(vec2 uv,float axis,vec3 sky,float px,vec2 key){
    float r=length(uv);
    vec2 n=uv/max(r,.0001);
    float phi=atan(n.x,n.y+.000001);
    float light=dot(n,normalize(key));
    float glint=bell(light-.92,.09)+.45*bell(light+.84,.15);
    vec3 steel=vec3(.59,.74,.91);
    vec3 metal=steel*(.007+.018*max(n.y,0.)+.089*glint);
    metal+=steel*(.14+glint)* (bell(r-.769,.002)+bell(r-.827,.0028)+.45*bell(r-.786,.0017));
    metal*=1.-.89*bell(r-.797,.0019);
    metal+=steel*(.05+1.4*glint)*bell(r-.800,.0011);
    metal+=vec3(1.,.79,.45)*bell(r-.773,.0016)*(.04+.66*glint);
    metal*=1.-.81*bell(r-.765,.0025);
    metal*=.9+.12*grain(vec3(uv*290.,3.))+.09*sin(1400.*r);
    float major=1.-smoothstep(.025,.061,abs(sin(6.*phi)));
    float tick=abs(sin(36.*phi));
    float marks=(1.-smoothstep(.023,.112,tick))*smoothstep(.807-.009*major,.811-.009*major,r)*(1.-smoothstep(.82,.823,r));
    metal+=vec3(.58,.68,.78)*marks;
    float index=1.-smoothstep(.006,.009,abs(sin(phi-axis)));
    metal+=vec3(2.,.78,.12)*index*smoothstep(.776,.778,r)*(1.-smoothstep(.793,.795,r));
    return mix(sky,metal,smoothstep(.76-px,.76+px,r)*(1.-smoothstep(.832-px,.832+px,r)));
}
vec3 experiment(vec2 uv){
    float zoom=uCamMode==1?.40:1.;
    uv=uv*zoom+(uCamMode==1?vec2(.63,.03):vec2(0));
    float px=1.2*zoom/uResolution.y;
    vec3 ray=normalize(vec3(.51*uv,1.));
    vec3 world=vec3(ray.x,.84*ray.y+.542586*ray.z,.84*ray.z-.542586*ray.y);
    vec3 sun=normalize(uLightMode==3?vec3(.55,.54,.64):uLightMode==2?vec3(-.97,.22,.03):vec3(.95,.37,-.09));
    vec3 localSun=vec3(sun.x,.84*sun.y-.542586*sun.z,.542586*sun.y+.84*sun.z);
    // A linear analyzer and both index marks repeat after a half turn.
    float axis=pi*(fract(uTime/3.)+.07);
    vec3 a=vec3(sin(axis),cos(axis),0.);
    a=normalize(a-ray*dot(a,ray));
    float mu=dot(ray,localSun);
    // Rayleigh I = 1 + mu^2. Project the physical axis onto each ray's tangent plane.
    float through=sq(mu)+sq(dot(cross(ray,localSun),a));
    float glass=(1.-smoothstep(.765,.772,length(uv)))*(1.-clamp(uOpen,0.,1.));
    vec3 blue=vec3(.036,.205,.78)*(.71+.23/world.y);
    vec3 air=vec3(.87,.91,.94)*exp(-7.6*world.y)+vec3(.032,.029,.022)*phaseHG(mu,.76);
    vec4 cloud=clouds(world,sun);
    vec3 diffuse=air+cloud.rgb;
    vec3 color=cloud.a*blue*mix(1.+mu*mu,through,glass)+diffuse*(1.-.5*glass);
    color=mount(uv,axis,color,px,localSun.xy);
    if(uLightMode==1) color=vec3(dot(color,vec3(.2126,.7152,.0722)));
    return color;
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-experiment-render
// Scene output is linear radiance. Apply the same exposure curve across studies.
out vec4 fragColor;
void main() {
    vec2 uv = (2. * gl_FragCoord.xy - uResolution) / uResolution.y;
    vec3 L = max(experiment(uv), vec3(0.));
    fragColor = vec4(pow(L / (1. + L), vec3(1. / 2.2)), 1.);
}
