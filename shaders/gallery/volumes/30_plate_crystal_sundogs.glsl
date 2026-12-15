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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-30-plate-crystal-sundogs
// Plate crystal sundogs • winter inversion
uniform int uCamMode, uLightMode;
uniform float uLoop, uOpen;
out vec4 fragColor;

float field(vec2 p){
    vec2 q=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(lattice(vec3(q,0)),lattice(vec3(q+vec2(1,0),0)),f.x),
               mix(lattice(vec3(q+vec2(0,1),0)),lattice(vec3(q+1.,0)),f.x),f.y);
}
float cirrus(vec2 p){
    p.y+=.18*field(p*1.8)+.08*field(p*4.2);
    float f=0.,w=.48;
    for(int i=0;i<7;i++){
        f+=w*field(p);
        p=mat2(1.97,.38,-.38,1.97)*p+2.9;
        w*=.54;
    }
    return f;
}
float crest(float x,float id){
    float f=0.,w=.096;
    for(int j=0;j<10;j++){
        float v=field(vec2(x,id));
        f+=w*(.55-abs(2.*v-1.));
        x=x*2.07+6.7;
        w*=.54;
    }
    return f;
}
// Horizontal projection of Snell's law at a vertical face.
// Fold caustic: regularize inverse square root by solar disk width.
vec3 prism(float az,float h,float blur){
    vec3 n=vec3(1.307,1.311,1.317);
    vec3 projected=sqrt(n*n-sq(sin(h)))/cos(h);
    vec3 minimum=2.*asin(.5*projected)-pi/3.;
    vec3 d=az-minimum;
    vec3 x=max(d,0.);
    return smoothstep(vec3(-blur),vec3(.6*blur),d)*inversesqrt(1.+x/.011)*exp(-x*10.);
}
vec3 experiment(vec2 uv){
    float t=2.*pi*fract(uTime/3.);
    float sun=uLightMode==2?.113:uLightMode==3?.21:.158;
    float pitch=sun+.046;
    vec2 p=uv*.495;
    if(uCamMode==1) p=p*.27+vec2(.439,-.021);
    vec3 ray=normalize(vec3(p.x,sin(pitch)+p.y*cos(pitch),cos(pitch)-p.y*sin(pitch)));
    float a=atan(ray.x,ray.z),e=asin(ray.y);
    float r=length(ray-vec3(0,sin(sun),cos(sun)));
    float y=e-sun;
    vec2 q=vec2(a*3.4,e*11.-a*2.2);
    q.y+=.9*field(q*.72+3.);
    float ice=cirrus(q+6.1);
    float veil=cirrus(vec2(a*5.,e*36.+a*3.)+19.);
    float density=smoothstep(.28,.77,ice*.74+.26*veil);
    float haze=exp(-max(e,0.)*8.8);
    vec3 sky=mix(vec3(.004,.054,.165),vec3(.72,.27,.062),haze);
    sky+=vec3(.85,.77,.63)*exp(-r*6.)*.32;
    sky+=vec3(.92,.75,.61)*(.35+.8*haze)*density*density*.23;
    sky+=vec3(1.,.65,.42)*smoothstep(.52,.82,veil)*.21;
    vec3 light=vec3(1.,.78,.5);
    sky+=light*(.039/(r+.004)+3.6*bell(r,.024)+48.*(1.-smoothstep(.004,.0055,r)));
    // A weak randomly oriented component forms the 22 degree arc.
    sky+=prism(2.*asin(.5*r),0.,.009)*density*vec3(.15,.13,.105);
    float wave=cos(t-2.15*a+.63+4.*y);
    float spread=.029+.017*wave;
    float plates=(.34+1.32*density)*(.85-.38*wave);
    // Wind shear breaks the crystal sheet into thin fall streaks.
    float threads=cirrus(vec2(a*13.,e*93.+a*6.)+ice*2.);
    plates*=.46+1.8*threads*threads;
    float profile=bell(y,spread)*.031/spread+.115*bell(y,.069);
    sky+=prism(abs(a),sun,.009)*vec3(4.4,3.1,2.21)*plates*profile;
    if(e<.105){
        for(int j=0;j<5;j++){
            float k=float(j);
            float x=a*(3.6+k*.25)+7.*k;
            float h=-.036-.057*k+.041*abs(a)+.69*crest(x,k+3.);
            float depth=h-e;
            if(depth<-.002) continue;
            // Sloping spurs, shaded facets and snow lodged in ravines.
            vec2 g=vec2(a*41.+k*35.,e*12.);
            g.x+=(smoothstep(-.15,.15,a)*2.-1.)*e*11.+1.3*field(g*.61)+.31*field(g*2.);
            float face=.54*cirrus(g)+.46*cirrus(g*vec2(3.4,5.2));
            float snow=smoothstep(.51,.70,face-.085*max(0.,depth*10.));
            float fog=exp(-k*.81);
            vec3 rock=vec3(.002,.005,.014)+vec3(.012,.021,.036)*(face+.4)*snow;
            rock+=vec3(.24,.169,.158)*fog+vec3(.48,.20,.061)*exp(-abs(a)*6.)*(.025+fog);
            float level=(e+.074+.052*k)*20.;
            float mist=cirrus(vec2(a*8.+31.*k,level*2.4));
            float bank=bell(level+.72*(mist-.5),.74)*(.14+mist*mist);
            rock+=mix(vec3(.11,.133,.18),vec3(.33,.169,.093),exp(-abs(a)*4.))*bank*(1.-.21*k);
            sky=mix(sky,rock,smoothstep(-.0012,.0012,depth));
        }
    }
    return sky;
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-experiment-render
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 L=max(experiment(uv),vec3(0.));
    if(uLightMode==1)L=vec3(dot(L,vec3(.2126,.7152,.0722)));
    vec3 rgb=pow(L/(.61+L),vec3(.54));
    fragColor=vec4(rgb+(lattice(vec3(gl_FragCoord.xy,0))-.5)/255.,1.);
}
