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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-28-off-axis-strobe
// Off axis strobe
uniform int uCamMode, uLightMode;
const vec3 aim=vec3(0.,0.,-2.7);
float cone(vec3 v,vec3 axis){
    float c=dot(normalize(v),axis);
    return smoothstep(.961,.993,c)*(.55+.45*smoothstep(.982,1.,c));
}
float band(float x,float w,float aa){
    return 1.-smoothstep(w-aa,w+aa,abs(x));
}
vec3 panel(vec3 p,vec3 lamp,vec3 axis,float aa){
    vec2 q=p.xy;
    float r=length(q),d=r-.37;
    vec3 v=lamp-p;
    float lux=cone(-v,axis)*8.*exp(-.22*(length(v)+length(p)))/dot(v,v);
    float tooth=grain(vec3(q*300.,1.));
    float stain=billow(vec3(q*7.,4.));
    vec3 col=vec3(.016,.043,.052)*(.33+stain+.3*tooth);
    // Enamel backing with a rolled lip on either side of the amber insert.
    vec2 radial=q/max(r,.0001);
    vec3 h=normalize(normalize(v)-normalize(p));
    float edge=abs(d)-.035;
    float slope=clamp(edge/.010,-.96,.96)*sign(d);
    vec3 n=normalize(vec3(radial*slope,sqrt(1.-slope*slope)));
    float highlight=exp(-dot(h-n,h-n)*52.);
    float fan=bell(dot(h.xy,vec2(-radial.y,radial.x)),.085);
    float machining=grain(vec3(285.*r,radial*4.));
    vec3 lip=vec3(.42,.56,.63)*(.14+4.*highlight+.84*fan)
             *(.38+.72*machining+.27*tooth)*max(.1,dot(n,normalize(v)));
    col*=1.-.88*bell(abs(d)-.046,.009);
    col=mix(col,lip,band(edge,.009,aa));
    // Dark gasket and a fine reflective amber inlay.
    col=mix(col,vec3(.009),band(d,.026,aa));
    float tape=band(d,.020,aa);
    float beads=mix(tooth,.5,smoothstep(.002,.006,aa));
    vec3 amber=vec3(3.2,1.03,.135)*(.79+.36*beads)*(.63+.54*stain);
    amber+=vec3(2.,1.15,.45)*fan*bell(d,.017);
    col=mix(col,amber,tape);
    col+=vec3(.45,.13,.014)*bell(d,.062);
    float index=band(min(abs(q.x),abs(q.y)),.004,aa)*band(r-.48,.018,aa);
    col+=index*vec3(.54,.7,.82);
    return col*(lux+.008);
}
vec3 experiment(vec2 uv){
    float phase=2.*pi*fract(uTime/3.)-1.;
    vec3 lamp=vec3(.90*sin(phase),.355+.045*cos(phase),0.);
    if(uLightMode==2)lamp.x*=1.55;
    if(uLightMode==3)lamp.y=-.52;
    vec3 axis=normalize(aim-lamp);
    float lens=uCamMode==1?.202:.435;
    vec2 slope=lens*uv;
    vec3 ray=normalize(vec3(slope,-1.));
    float aa=2.*lens/uResolution.y;
    vec3 target=vec3(2.7*slope,-2.7);
    vec3 L=panel(target,lamp,axis,aa*1.6);
    int steps=uReference!=0?384:192;
    float dz=2.6/float(steps);
    float fog=0.;
    for(int i=0;i<steps;i++){
        float z=.1+(float(i)+.5)*dz;
        vec3 p=vec3(slope*z,-z),v=p-lamp;
        float g=cone(v,axis);
        if(g>0.){
            float density=.11+1.34*grain(5.*p+grain(2.*p))+.50*grain(19.*p);
            fog+=density*g*(15.*phaseHG(dot(normalize(v),ray)*(-1.),.31))*exp(-.55*(length(v)+length(p)))/(.05+dot(v,v))*dz/(-ray.z);
        }
    }
    float flakes=0.;
    // Stratified planes, radial blur in world units with focus on the marker.
    for(int i=0;i<84;i++){
        float k=float(i);
        float z=.17+2.52*(k+lattice(vec3(k,14.,8.)))/84.;
        vec2 shift=vec2(lattice(vec3(k,5.,1.)),lattice(vec3(k,3.,5.)));
        vec2 grid=slope*z/.093+shift;
        vec3 id=vec3(floor(grid),k);
        float seed=lattice(id);
        if(seed<.58)continue;
        vec2 f=.21+.58*vec2(lattice(id+23.),lattice(id+47.));
        vec2 diff=.093*(fract(grid)-f);
        float size=lattice(id+9.);
        float w=.00055+.0032*size*size*size;
        float blur=.006*(1.-z/2.7);
        float w2=w*w+blur*blur+sq(.46*aa*z);
        // Smoothly taper outside the largest permitted footprint.
        float rr=dot(diff,diff)/min(w2,.000061);
        if(rr>6.)continue;
        vec3 p=vec3(slope*z-diff,-z),v=p-lamp;
        float g=cone(v,axis)*exp(-.46*(length(v)+length(p)))/(.07+dot(v,v));
        flakes+=g*(.22+13.*sq((seed-.58)/.42))*w*w/w2*exp(-rr)*(1.-smoothstep(4.,6.,rr));
    }
    L+=vec3(.35,.77,1.)*.56*fog+vec3(.66,.89,1.)*flakes;
    L+=vec3(.004,.012,.022)*(.55+smoothstep(-1.2,1.3,uv.y));
    // Light transmitted through the amber inlay in rear illumination mode.
    if(uLightMode==3)L+=vec3(1.,.28,.032)*bell(length(target.xy)-.37,.028);
    return L;
}
// Filmic fit by Krzysztof Narkowicz.
out vec4 fragColor;
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 x=max(experiment(uv),vec3(0.));
    if(uLightMode==1)x=vec3(dot(x,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(1./2.2)),1.);
}
