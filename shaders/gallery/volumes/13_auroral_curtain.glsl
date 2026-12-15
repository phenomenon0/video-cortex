#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-00-common
// Sky scene. Observer at y=-1. Footpoints at y=0, looking along +z.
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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-13-auroral-curtain
// A folded emissive sheet with oxygen-green lower folds and a red upper fringe.
#define OPEN_SKY
const int sourceCount = 0;
const vec3 skyLow = vec3(.0016, .003, .012), skyHigh = vec3(.005, .014, .036),
           floorTint = vec3(.14, .13, .12);
uniform int uCamMode, uLightMode;
uniform float uLoop;
vec3 domainExtent(){ return vec3(6.,5.,5.); }
float noise1(float x){
    float i=floor(x), f=fract(x);
    return mix(lattice(vec3(i,1,7)),lattice(vec3(i+1.,1,7)),f*f*(3.-2.*f));
}

vec2 eddy(vec2 d,float radius,float angle){
    float a=angle*exp(-dot(d,d)/(radius*radius));
    return mat2(cos(a),sin(a),-sin(a),cos(a))*d-d;
}
// Project along the local magnetic field onto the lower emission plane.
Medium optics(vec3 p){
    float phase=6.28318530718*fract(uTime/3.);
    vec2 q=p.xz-vec2(.105,-.06)*p.y;
    vec2 w=q;
    w+=eddy(q-vec2(.47,1.77),.52,2.65+.28*sin(phase));
    w+=eddy(q-vec2(-1.05,2.23),.48,-2.1+.3*cos(phase));
    float x=w.x;
    float drift=phase-x*3.;
    float z=1.97-.42*sin(2.35*x+.17*sin(drift))+.19*sin(4.1*x+.25*cos(phase))+
        .14*(noise1(7.*x+.4*sin(drift))-.5)+.044*(noise1(17.*x+.38*cos(drift))-.5);
    float dist=w.y-z;
    float core=gaussianProfile(dist/.033);
    float veil=gaussianProfile((dist-.115)/.14);
    float farD=q.y-3.22-.32*sin(2.*q.x+.2*cos(phase))-.14*noise1(q.x*4.);
    float farArc=gaussianProfile(farD/.085);
    float sheet=core+.093*veil+.105*farArc;
    if(sheet<.00001)return Medium(vec3(0),vec3(0),vec3(0),0.);
    float u=q.x/max(.3,q.y);
    float s=u+.005*sin(14.*u-phase)+.0015*sin(43.*u-2.*phase)+.025*noise1(5.*x);
    float pack=noise1(11.*s+.36*sin(drift));
    float fine=.47*noise1(58.*s)+.34*noise1(152.*s)+.19*noise1(392.*s);
    float rays=.24+.84*pack+3.3*max(0.,fine-.47);
    float flux=(.52+.48*pow(.5+.5*cos(6.*x-phase+3.*noise1(x*2.)),2.))*
               (.42+.85*noise1(3.*x+1.7));
    float h=p.y+.021*sin(6.*x+sin(drift))+.019*(noise1(x*13.)-.5);
    float bottom=smoothstep(-.021,.023,h);
    float green=bottom*exp(-(5.9-2.1*pack)*max(h,0.));
    float red=gaussianProfile((h-.62)/.56)*smoothstep(.03,.56,h);
    float skirt=gaussianProfile((h-.14)/.23);
    vec3 emission=core*flux*(vec3(.109,1.,.36)*green*rays+
                  vec3(.16,.018,.096)*red*(.61+.39*rays));
    emission+=vec3(.045,.92,.65)*(.035*veil*skirt*flux+
                  .082*farArc*smoothstep(-.034,.037,h)*exp(-5.*max(h,0.))*(.1+noise1(x*2.)+.29*noise1(23.*q.x)));
    emission+=vec3(.12,.02,.095)*core*gaussianProfile(h/.022)*flux;
    return Medium(vec3(.026*sheet),vec3(0),9.*emission,0.);
}
Lamp sourceAt(vec3 p, int j) {
    return distant(vec3(0, 1, 0), vec3(0));
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-components
// Series II. Each scene supplies coefficients per scene unit. Emission is
// radiance per unit length; it can remain nonzero in a transparent medium.
out vec4 fragColor;
#ifdef RAYLEIGH_PHASE
// Bound the atmosphere about the planet rather than the studio origin.
vec2 mediumSpan(vec3 o, vec3 d) {
    vec3 q = o - planetCenter;
    float b = dot(q, d), radius = planetRadius + 1.15;
    float h = b * b - dot(q, q) + radius * radius;
    if (h <= 0.)
        return vec2(1., 0.);
    return -b + vec2(-1., 1.) * sqrt(h);
}
float mediumEnvelope(vec3 p) {
    return 1. - smoothstep(.90, 1.15, length(p - planetCenter) - planetRadius);
}
#else
#define mediumSpan volumeSpan
#define mediumEnvelope envelope
#endif
vec3 shadowTo(vec3 p, Lamp lamp, int samples) {
    float end = min(lamp.reach, mediumSpan(p, lamp.dir).y);
    if (end <= 0.)
        return vec3(1.);
    float ds = end / float(samples);
    vec3 tau = vec3(0.);
    for (int j = 0; j < samples; j++) {
        vec3 q = p + lamp.dir * ((float(j) + .5) * ds);
        tau += optics(q).extinction * mediumEnvelope(q) * ds;
    }
    return exp(-tau);
}
vec3 incident(vec3 p, vec3 viewRay, Medium m, int samples) {
    vec3 L = vec3(0.);
    for (int j = 0; j < sourceCount; j++) {
        Lamp lamp = sourceAt(p, j);
        float mu = dot(viewRay, lamp.dir);
#ifdef RAYLEIGH_PHASE
        float phase = 3. * (1. + mu * mu) / (16. * 3.14159265);
#else
        float phase = phaseHG(mu, m.g);
#endif
        L += lamp.irradiance * shadowTo(p, lamp, samples) * phase;
    }
    return L;
}
#ifdef SECOND_ORDER
// Fourteen weighted axis and diagonal directions approximate the spherical integral.
// At each direction integrate the once-scattered light arriving from the cloud.
vec3 secondOrder(vec3 p, vec3 viewRay, float g) {
    vec3 total = vec3(0.);
    for (int axis = 0; axis < 14; axis++) {
        vec3 w = vec3(0.);
        float angularWeight;
        if (axis < 6) {
            w[axis / 2] = (axis % 2 == 0) ? 1. : -1.;
            angularWeight = 1. / 15.;
        } else {
            int corner = axis - 6;
            w = normalize(vec3((corner & 1) == 0 ? -1. : 1., (corner & 2) == 0 ? -1. : 1.,
                               (corner & 4) == 0 ? -1. : 1.));
            angularWeight = .075;
        }
        int steps = uReference != 0 ? 9 : 4;
        float ds = max(0., mediumSpan(p, w).y) / float(steps);
        vec3 T = vec3(1.), incoming = vec3(0.);
        for (int k = 0; k < steps; k++) {
            vec3 q = p + w * ((float(k) + .5) * ds);
            Medium m = optics(q);
            float e = mediumEnvelope(q);
            if (e * m.extinction.x <= .0001)
                continue;
            vec3 t = m.extinction * e;
            incoming += T * segmentWeight(t, ds) * m.scattering * e *
                        incident(q, w, m, uReference != 0 ? 8 : 4);
            T *= exp(-t * ds);
        }
        total += incoming * (12.5663706 * angularWeight) * phaseHG(dot(viewRay, w), g);
    }
    return total;
}
#endif
float stars(vec2 st,float scale,float threshold){
    vec2 cell=floor(st*scale);
    float a=lattice(vec3(cell,scale));
    vec2 offset=.68*(vec2(lattice(vec3(cell,2)),lattice(vec3(cell,3)))-.5);
    vec2 d=(fract(st*scale)-.5-offset)/scale;
    float radius=min(.051/scale,max(.52/uResolution.y,.00057)*(1.+.65*a));
    return smoothstep(threshold,1.,a)*(exp(-dot(d,d)/(radius*radius))+.032*exp(-dot(d,d)/(12.*radius*radius)));
}
// ACES fitted curve, Krzysztof Narkowicz
vec3 film(vec3 v){return pow(clamp(v*(2.51*v+.03)/(v*(2.43*v+.59)+.14),0.,1.),vec3(1./2.2));}
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    float angle=.508;
    vec3 eye=vec3(0,-1,0);
    if(uLightMode==2)eye.x=-.38;
    if(uLightMode==3)eye.x=.36;
    if(uCamMode==1)uv=uv*.4+vec2(.36,.04);
    vec3 f=vec3(0,sin(angle),cos(angle));
    vec3 rd=normalize(1.64*f+vec3(uv.x,uv.y*f.z,-uv.y*f.y));
    vec2 st=rd.xy/rd.z;
    float haze=exp(-4.*max(0.,rd.y));
    vec3 sky=vec3(.003,.006,.021)+haze*vec3(.038,.061,.089);
    sky+=vec3(.7,.85,1.)*(.54*stars(rd.xy/(1.+rd.z)*2.,21.,.88)+.095*stars(rd.xy/(1.+rd.z)*2.,56.,.93));
    // Atmospheric separation increases with distance to the ridgeline.
    for(int j=0;j<3;j++){
        float k=float(j);
        float t=st.x*3.9+17.3*k;
        float ridge=.008-.058*k,amp=.081;
        ridge+=.118*max(0.,1.-abs(st.x+.46-.48*k)*3.3);
        // Follow branching ribs downslope. Sample both sides of the
        // displaced crest for a directional slope and a snow catchment.
        float slope=0., weight=1.;
        for(int i=0;i<8;i++){
            float a=noise1(t);
            ridge+=amp*(.58-abs(a-.43)*1.65);
            float below=max(0.,ridge-st.y);
            float r=t+below*(2.7+3.*sin(t*.08))*(.081/amp);
            float face=abs(noise1(r-.083)-.43)-abs(noise1(r+.083)-.43);
            slope+=weight*face;
            weight*=.88;
            t=t*2.13+1.7;
            amp*=.545;
        }
        vec3 rock=mix(vec3(.010,.019,.034),vec3(.002,.004,.009),k*.5);
        float cut=billow(vec3(st*vec2(104.,171.),k));
        float snow=smoothstep(.029,.128,st.y+.056*(cut-.5)-.33*max(0.,ridge-st.y));
        float face=smoothstep(-.04,.21,slope+.22*(cut-.5));
        rock+=vec3(.023,.043,.065)*snow*face*(.27+.85*cut);
        rock+=vec3(.005,.011,.02)*exp(-15.*max(0.,st.y+.06))*(1.-.5*k);
        sky=mix(sky,rock,1.-smoothstep(-.0016,.0016,st.y-ridge));
    }
    int n=uReference!=0?360:192;
    // Integrate over the field footprint, so every altitude spans both sheets.
    float dz=rd.z+.06*rd.y;
    float ds=2.9/(float(n)*dz);
    vec3 glow=vec3(0),T=vec3(1);
    for(int i=0;i<n;i++){
        vec3 p=eye+rd*(.99/dz+(float(i)+.5)*ds);
        Medium m=optics(p);
        glow+=T*segmentWeight(m.extinction,ds)*m.emission;
        T*=exp(-m.extinction*ds);
    }
    vec3 L=glow+T*sky;
    if(uDebug==1){fragColor=vec4(T,1);return;}
    if(uDebug==2||uDebug==4)L=vec3(0);
    if(uDebug==3)L=glow;
    if(uLightMode==1)L=vec3(dot(L,vec3(.18,.52,.08)));
    fragColor=vec4(film(L),1);
}
