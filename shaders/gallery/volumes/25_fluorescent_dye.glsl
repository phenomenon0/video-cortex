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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-25-fluorescent-dye
// Fluorescent dye
// Distance inside the ellipsoid behind the sample along the incoming pump.
float illuminatedPath(vec3 q, vec3 scaledDirection) {
    float a = dot(scaledDirection, scaledDirection), b = dot(q, scaledDirection);
    float h = b * b + a * (1. - dot(q, q));
    if (h <= 0.)
        return 0.;
    float root = sqrt(h);
    return clamp((b + root) / a, 0., 2. * root / a);
}
uniform int uCamMode,uLightMode;
uniform float uOpen,uLoop;
const float R=.77;
const vec3 blue=vec3(.032,.13,1.75), green=vec3(.134,1.,.282);
vec3 beam;
float power;
float strip(vec2 p, vec2 size,float blur){
    vec2 d=abs(p)-size;
    return 1.-smoothstep(-blur,blur,max(d.x,d.y));
}
vec3 lab(vec3 d){
    vec3 c=vec3(.0024,.005,.013)+vec3(.012,.025,.045)*bell(d.y-.22,.31);
    vec2 a=vec2(dot(d.xy,vec2(.76,.65)),d.z);
    if(d.x<0. && d.y>0.)
        c+=vec3(.65,.88,1.)*(16.*strip(a-vec2(.04,.21),vec2(.43,.034),.009)
            +3.*strip(a-vec2(.04,.32),vec2(.43,.015),.012)
            +.6*bell(a.y-.22,.18)*bell(a.x,.51));
    if(d.z<0.) {
        c+=vec3(.22,.48,.85)*strip(d.xy-vec2(.61,.15),vec2(.017,.49),.009)*5.;
        c+=vec3(.15,.38,.5)*bell(d.y+.65,.09)*smoothstep(0.,.32,-d.z);
    }
    return c;
}
// Inverse map a partially mixed sheet through a counter-rotating vortex pair.
vec2 roll(vec2 p,vec2 center,float radius,float angle){
    vec2 v=p-center;
    float a=angle*exp(-dot(v,v)/(radius*radius));
    return center+mat2(cos(a),sin(a),-sin(a),cos(a))*v;
}
float dye(vec3 p){
    vec2 q=p.xy+vec2(.092,-.073)*p.z;
    q+=.031*sin(13.*q.yx+4.*sin(3.*q+1.1*p.z));
    q=roll(q,vec2(-.42,.12),.21,6.);
    q=roll(q,vec2(-.16,-.21),.28,-5.);
    q=roll(q,vec2(.27,.07),.34,5.4);
    float y=q.y+.10*sin(6.*q.x+1.1*p.z)+.17*p.z;
    return .08+.29*bell(y,.16)+.78*bell(y-.043,.032)
        +.51*bell(y+.088,.015)+.19*bell(y-.115,.019);
}
vec3 sampleCell(vec2 uv){
    float r=length(uv);
    float h=dot(uv,vec2(-beam.y,beam.x));

    float tr=exp(-2.8*illuminatedPath(vec3(uv,0)/R,beam/R));
    vec3 bg=vec3(.0016,.003,.009)*(1.4-.44*r)+vec3(.002,.006,.021)*bell(uv.y-.48,.51)*bell(uv.x+.7,.74);
    bg+=blue*tr*power*(1.8*bell(h,.008)+.13*bell(h,.039)+.018*bell(h,.14));
    float entry=length(uv+beam.xy*R);
    vec3 flare=power*(blue*.21+green*.56)*(4.*bell(entry,.017)+.91*bell(entry,.052)+.19*bell(entry,.12)+.026*bell(entry,.36));
    if(r>=R)return bg+flare;
    vec3 n=vec3(uv,sqrt(max(0.,R*R-r*r)))/R;
    vec3 ray=vec3(0,0,-1);
    vec3 d=refract(ray,n,.75);
    float len=-2.*R*dot(n,d);
    vec3 back=n*R+len*d;
    vec3 outRay=refract(d,-back/R,1./.75);
    float F=1.-interfaceTransmission(vec3(n.z),vec3(-dot(d,n)),vec3(1./.75)).x;
    vec3 c=vec3(0.);
    int steps=uReference!=0?224:144;
    float ds=len/float(steps);
    vec3 weight=segmentWeight(vec3(.52),ds);
    for(int i=0;i<steps;i++){
        float t=(float(i)+.5)*ds;
        vec3 p=n*R+d*t;
        float s=illuminatedPath(p/R,beam/R);
        float rad=length(cross(p,beam));
        float w=.029*(1.-.25*s/R);
        float pump=power*exp(-2.8*s);
        float conc=dye(p);
        float field=bell(rad,w)*sq(.029/w)+.074*bell(rad,.083)+.006*bell(rad,.29);
        c+=weight*exp(-.52*t)*green*195.*pump*field*(.57+1.07*conc)
            +weight*exp(-.52*t)*conc*(green*power*(.084+.62*pump)*bell(rad,.38)+vec3(.004,.031,.092));
    }
    vec3 ref=reflect(ray,n);
    vec3 l=lab(ref)+lab(reflect(d,back/R))*.32;
    l+=vec3(.10,.27,.52)*bell(ref.z+.966,.027)*(.38+.36*ref.y+.21*ref.x);
    if(uLightMode==2)l+=vec3(.6,.72,1.)*bell(ref.x+.64,.058)*smoothstep(.0,.45,-ref.z)*5.;
    vec3 b=lab(outRay)*(uLightMode==3?1.8:.29);
    b+=vec3(.002,.006,.016)*len;
    b+=green*power*(.024*bell(entry,.48)+.006*bell(h,.43));
    c=(1.-F)*(c+b*exp(-len*vec3(1.3,.45,.77)))+F*l;
    // Bloom from side scatter in the luminous chord, including the virtual image near the rim.
    float edge=length(uv-beam.xy*R);
    c+=power*(.19*green*bell(edge,.043)+.044*blue*bell(edge,.018));
    return c+flare;
}
vec3 experiment(vec2 uv){
    float a=2.*pi*fract(uTime/3.);
    float tilt=.32*sin(a);
    beam=vec3(cos(tilt),sin(tilt),0.);
    power=.73-.27*cos(a);
    if(uCamMode==1)uv=uv*.43+vec2(-.50,0.);
    vec3 c=sampleCell(uv);
    if(abs(length(uv)-R)<2./uResolution.y){
        vec2 e=vec2(.5,-.5)*(uCamMode==1?.43:1.)/uResolution.y;
        c=.25*(sampleCell(uv+e)+sampleCell(uv-e)+sampleCell(uv+e.xx)+sampleCell(uv-e.xx));
    }
    if(uLightMode==1)c=vec3(dot(c,vec3(.21,.72,.07))*.52);
    return c;
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-experiment-render
out vec4 fragColor;
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 c=max(experiment(uv),vec3(0.));
    fragColor=vec4(pow(c/(1.+c),vec3(1./2.2)),1.);
}
