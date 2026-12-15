#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-lib-00-common
// Regions are negative inside. Priority is inclusion, liquid, glass, air.
// All lengths use the same scene units. Y=0 is the receiver plane.
uniform float uTime;
uniform int uLightMode, uCamMode;
uniform float uOpen;
const float tau=6.283185307;
float cycle(){return tau*fract(uTime/3.);}
float sq(float x){return x*x;}

const float miss = 100.;
const float hitEps = .00022;
uniform float uLightAzimuth; // radians, shared by receiver and camera passes
vec3 sunDirection() {
    float c = cos(uLightAzimuth), s = sin(uLightAzimuth);
    vec2 h = mat2(c, s, -s, c) * vec2(-.44, .176);
    return normalize(vec3(h.x, .88, h.y));
}
struct Media {
    vec3 field;
};
float roundBox(vec3 p, vec3 halfSize, float radius) {
    vec3 q = abs(p) - halfSize + radius;
    return length(max(q, 0.)) + min(max(q.x, max(q.y, q.z)), 0.) - radius;
}
float capped(vec2 q) {
    return length(max(q, 0.)) + min(max(q.x, q.y), 0.);
}
float cylinder(vec3 p, float r, float bottom, float top) {
    return capped(vec2(length(p.xz) - r, max(bottom - p.y, p.y - top)));
}
// Cone taper is dr/dy. The slope correction bounds the radial gradient.
float shellBand(vec3 p, float radius, float slope, float bottom, float top, float rounding) {
    float side = (length(p.xz) - (radius + p.y * slope)) / sqrt(1. + slope * slope);
    return capped(vec2(side, max(bottom - p.y, p.y - top)) + rounding) - rounding;
}
// Exponential capillary-rise profile. Parameters describe an illustrative
// wetting surface, rather than a solved Young-Laplace boundary problem.
float wetSurface(float y, float level, float wallGap, float rise, float falloff) {
    return (y - level - rise * exp(-max(0., wallGap) / falloff)) /
           sqrt(1. + rise * rise / (falloff * falloff));
}
struct Vessel {
    float glass;
    float cavity;
    float wallGap;
};
Vessel cup(vec3 p, float r, float slope, float h, float wall, float base) {
    float outer = shellBand(p, r, slope, .005, h, .023);
    float cavity = shellBand(p, r - wall, slope, base, h + .30, .016);
    return Vessel(max(outer, -cavity), cavity, r - wall + slope * p.y - length(p.xz));
}
Media filled(Vessel v, vec3 p, float level, float rise) {
    return Media(vec3(v.glass, max(v.cavity, wetSurface(p.y, level, v.wallGap, rise, .055)), miss));
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-lib-01-half-filled-tumbler
// Half Filled Tumbler
const vec3 cameraSetup = vec3(0.76, 3.28, 2.22); // target height, focal length, eye height
const float liquidIOR = 1.333, inclusionIOR = 1.0;
const vec3 liquidAbsorption = vec3(0.012, 0.004, 0.002);
const vec3 inclusionAbsorption = vec3(0.);
const bool dispersive = false;
Media regions(vec3 p) {
    // Fire-polished lip. Offset the centreline by the normal half thickness.
    float r=length(p.xz), gap=.614+.073*p.y-r;
    float wall=abs(gap+.028)*.997346-.027926;
    float side=length(vec2(wall+.027926,max(0.,p.y-1.542)))-.027926;
    float outside=shellBand(p,.67,.073,0.,1.70,.055);
    // Shallow underside recess leaves a polished annular contact.
    outside=max(outside,.027*(1.-smoothstep(.28,.586,r))-p.y);
    float bore=shellBand(p,.614,.073,.13,1.95,.063);
    float glass=p.y>.4 ? side : max(outside,-bore);
    // First azimuthal slosh mode, approximating J1(1.841 r/R).
    float a=cycle();
    vec2 q=p.xz/.68;
    float u=min(dot(q,q),1.1);
    vec2 axis=vec2(cos(a),sin(a));
    float lift=.106*dot(q,axis)*(1.58+u*(-.67+u*(.095-.005*u)));
    float saddle=.016*(q.x*q.x-q.y*q.y)*sin(2.*a+.7)*(2.-u);
    float surface=wetSurface(p.y,.901+lift+saddle,gap,.033,.047);
    return Media(vec3(glass,max(bore,surface*.88),miss));
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-examples-transport
// Shared by camera and light paths, after the chosen scene module.
int mediumAt(vec3 f) {
    return f.z < 0. ? 3 : (f.y < 0. ? 2 : (f.x < 0. ? 1 : 0));
}
float ior(int id, int band) {
    if (id == 1)
        return dispersive ? (band == 0 ? 1.510 : (band == 1 ? 1.522 : 1.541)) : 1.515;
    return id == 2 ? liquidIOR : (id == 3 ? inclusionIOR : 1.);
}
vec3 absorption(int id) {
    return id == 1 ? vec3(.48,.135,.169)
                   : (id == 2 ? liquidAbsorption : (id == 3 ? inclusionAbsorption : vec3(0.)));
}
float boundaryValue(vec3 p, int id) {
    return regions(p).field[id - 1];
}
vec3 boundaryNormal(vec3 p, int id) {
    vec2 e = vec2(.00024, 0.);
    vec3 g = vec3(boundaryValue(p + e.xyy, id) - boundaryValue(p - e.xyy, id),
                  boundaryValue(p + e.yxy, id) - boundaryValue(p - e.yxy, id),
                  boundaryValue(p + e.yyx, id) - boundaryValue(p - e.yyx, id));
    vec3 n=g*inversesqrt(max(dot(g,g),1.e-20));
    // Low-amplitude draw marks in blown glass, fixed in object space.
    if(id==1 && abs(n.y)<.3){
        float z=atan(p.x,p.z+1.e-7),h=p.y;
        float m=sin(17.*z+.6*sin(6.*h))+.45*sin(39.*z+1.4*h);
        n=normalize(n+.0018*m*vec3(n.z,0.,-n.x)
                    +vec3(0.,.0012*sin(12.*h+3.*sin(z*5.)),0.));
    }
    return n;
}
float fresnelPair(float ci, float eta, out float ct) {
    if (eta == 1.) {
        ct = ci;
        return 0.;
    }
    float sin2 = eta * eta * max(0., 1. - ci * ci);
    ct = sqrt(max(0., 1. - sin2));
    if (sin2 >= 1.)
        return 1.;
    float rs = (eta * ci - ct) / max(eta * ci + ct, 1.e-8);
    float rp = (ci - eta * ct) / max(ci + eta * ct, 1.e-8);
    return .5 * (rs * rs + rp * rp);
}
bool crossing(vec3 o, vec3 d, int before, out float travel, out int after, out vec3 n) {
    // Every study fits in this sphere. Skip the air before it analytically.
    vec3 q = o - vec3(0., .95, 0.);
    float b = dot(q, d), h = b * b - dot(q, q) + 1.72 * 1.72;
    if (h <= 0.)
        return false;
    float root = sqrt(h), end = -b + root;
    if (d.y < -.00001 && before==0)
        end = min(end, -o.y / d.y);
    float t = max(0., -b - root), previous = t;
    for (int k = 0; k < 180 && t < end; k++) {
        vec3 f = regions(o + t * d).field;
        int id = mediumAt(f);
        if (id != before) {
            float lo = previous, hi = t;
            for (int j = 0; j < 6; j++) {
                float m = .5 * (lo + hi);
                if (mediumAt(regions(o + m * d).field) == before)
                    lo = m;
                else
                    hi = m;
            }
            travel = .5 * (lo + hi);
            after = id;
            // For coincident cavity walls both fields share the same tangent.
            n = boundaryNormal(o + travel * d, before==1 || after==1 ? 1 : max(before, after));
            if (dot(n, d) > 0.)
                n = -n;
            return true;
        }
        previous = t;
        vec3 dist = abs(f);
        t += max(.00022, .82 * min(dist.x, min(dist.y, dist.z)));
    }
    return false;
}
// Coordinates in the horizontal frame of the camera.
vec2 frame(vec2 p){
    return mat2(.87565,.48294,-.48294,.87565)*p;
}
float strip(float x,float w,float blur){return 1.-smoothstep(w,w+blur,abs(x));}
vec3 chartSky(vec3 d) {
    vec2 v=frame(d.xz);
    float x=atan(v.x,v.y+1.e-7) + uLightAzimuth + (uLightMode==2?.65:0.);
    float y=d.y;
    vec3 sky=mix(vec3(.007,.017,.026),vec3(.22,.44,.55),smoothstep(-.5,.75,y));
    float h=smoothstep(-.70,-.35,y)*(1.-smoothstep(.62,.87,y));
    sky+=h*(vec3(6.,8.,9.)*(strip(x+1.44,.086,.045)+.6*strip(x+1.19,.012,.018))
             +vec3(9.,6.,3.)*strip(x-2.09,.044,.038)
             +vec3(1.1,1.7,2.)*strip(x-.66,.19,.18));
    sky+=vec3(.85,1.,1.08)*smoothstep(.67,.91,y);
    sky*=1.-.94*strip(abs(x)-1.74,.127,.105);
    float panel=smoothstep(.3,.92,-v.y);
    vec3 wall=mix(vec3(.015,.039,.065),vec3(.44,.54,.59),smoothstep(-.62,.54,-v.x+y*1.4+.015));
    if(uLightMode==3)wall*=2.3;
    return mix(sky,wall,panel);
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-examples-render
uniform vec2 uResolution;
uniform sampler2D uReceiver;
uniform bool uHasReceiver;
uniform int uDebug;
out vec4 fragColor;
float grit(vec2 p){
    vec3 t=fract(p.xyx*vec3(.1031,.103,.0973));
    t+=dot(t,t.yzx+33.33);
    return fract((t.x+t.y)*t.z);
}
float grain(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(grit(i),grit(i+vec2(1,0)),f.x),
               mix(grit(i+vec2(0,1)),grit(i+1.),f.x),f.y);
}
vec3 studio(vec3 o,vec3 d){
    if(d.y>=-.0001)return chartSky(d);
    vec2 p=(o-d*(o.y/d.y)).xz;
    float r=length(p);
    if(r>10.)return chartSky(d);
    vec2 q=frame(p);
    vec2 sun=normalize(frame(sunDirection().xz));
    vec2 v=vec2(-dot(q,sun),dot(q,vec2(-sun.y,sun.x)));
    float a=cycle();
    if(o.y<0.)return vec3(.018,.032,.034);
    float graininess=.80+.16*grain(p*3.)+.12*grain(p*32.)+.12*grain(p*242.);
    float beam=smoothstep(-1.2,.1,q.x-.55*q.y+.54);
    vec3 stone=mix(vec3(.019,.024,.032),vec3(.102,.115,.122),beam)*graininess;
    float shade=length(vec2(v.x-clamp(v.x,0.,.78),v.y));
    float shadow=smoothstep(.60,.84,shade);
    float contact=smoothstep(.58,.71,r);
    vec3 illum=mix(vec3(.165,.28,.33),vec3(1.22,1.13,.96),shadow);
    // Receiver approximation for a tapered cylindrical lens.
    vec2 b=v-vec2(.53,.016*sin(a));
    float arc=length(b*vec2(.91,1.16))-.585+.048*cos(a)*b.y;
    arc+=.085*b.y*b.y+.027*sin(9.*b.y+a)*b.y;
    illum+=vec3(.55,1.21,1.3)*exp(-sq(arc/.047))*(.7+.6*sin(7.*b.y+a));
    illum+=vec3(5.3,5.4,4.)*exp(-sq((arc+.039+.055*b.y)/.015))*smoothstep(.04,.43,b.x)*(.56+.44*cos(13.*b.y-a));
    illum+=vec3(2.8,3.25,2.2)*exp(-sq((v.y-.04*sin(a))/.21)-sq((v.x-.94)/.29));
    float focus=v.y-.062*sin(a+.5);
    illum+=vec3(3.4,3.7,3.1)*exp(-sq((abs(focus)-.76*sq(v.x-1.08))/.034)-sq((v.x-.98)/.21));
    illum*=.17+.83*contact;
    vec2 uv=p/5.6+.5;
    if(uHasReceiver&&all(lessThan(abs(uv-.5),vec2(.5))))illum+=texture(uReceiver,uv).rgb;
    float card=smoothstep(1.45,2.9,r);
    return mix(stone*illum,chartSky(d),card);
}
// Follow a first-generation reflected branch through the actual specimen.
// Later ordinary reflections in this secondary path use the studio environment;
// total internal reflections continue on the same path without losing energy.
uniform bool uFastReflection;
vec3 reflectedPath(vec3 o, vec3 d, int medium, int band) {
    vec3 throughput = vec3(1.), result = vec3(0.);
    for (int j = 0; j < 12; j++) {
        float t;
        int next;
        vec3 n;
        if (!crossing(o, d, medium, t, next, n)) {
            if (medium == 0)
                result += throughput * studio(o, d);
            break;
        }
        throughput *= exp(-absorption(medium) * t);
        float ct, eta = ior(medium, band) / ior(next, band);
        float F = fresnelPair(clamp(-dot(d, n), 0., 1.), eta, ct);
        vec3 p = o + t * d;
        if (F >= 1.) {
            d = reflect(d, n);
            o = p + n * .00028;
        } else {
            result += throughput * F * chartSky(reflect(d, n));
            throughput *= 1. - F;
            d = refract(d, n, eta);
            medium = next;
            o = p - n * .00028;
        }
    }
    return result;
}
vec3 cameraPath(vec3 o, vec3 d, int band, out int count) {
    int medium = 0;
    vec3 weight = vec3(1.), radiance = vec3(0.);
    count = 0;
    for (int i = 0; i < 18; i++) {
        float t;
        int next;
        vec3 n;
        if (!crossing(o, d, medium, t, next, n)) {
            if (medium == 0 && uDebug != 2)
                radiance += weight * studio(o, d);
            else if(medium!=0)radiance+=weight*vec3(.05,.085,.095);
            break;
        }
        count++;
        weight *= exp(-absorption(medium) * t);
        float ct, eta = ior(medium, band) / ior(next, band);
        float F = fresnelPair(clamp(-dot(d, n), 0., 1.), eta, ct);
        vec3 p = o + t * d;
        if (F >= 1.) {
            d = reflect(d, n);
            o = p + .00028 * n;
        } else {
            vec3 r = reflect(d, n);
            if (F > 0.) {
                vec3 reflected =
                    uFastReflection ? chartSky(r) : reflectedPath(p + .00028 * n, r, medium, band);
                radiance += weight * F * reflected;
            }
            weight *= 1. - F;
            d = refract(d, n, eta);
            medium = next;
            o = p - .00028 * n;
        }
    }
    return radiance;
}
vec3 sampleGlass(vec2 pos) {
    vec3 eye = vec3(1.82, cameraSetup.z, 3.30), f = normalize(vec3(0., cameraSetup.x, 0.) - eye);
    vec3 right = normalize(cross(f, vec3(0, 1, 0)));
    vec2 uv = (2. * pos - uResolution) / uResolution.y;
    if(uCamMode==1)uv=uv*.405+vec2(.245,.04);
    vec3 d = normalize(uv.x * right + uv.y * cross(right, f) + cameraSetup.y * f);
    int count;
    vec3 L = cameraPath(eye, d, 1, count);
    if (dispersive) {
        int nr, nb;
        L.r = cameraPath(eye, d, 0, nr).r;
        L.b = cameraPath(eye, d, 2, nb).b;
    }
    if (uDebug == 1) {
        return vec3(float(count)/18.);
    }
    // Narkowicz ACES approximation. Hash adapted from David Hoskins.
    L=max(L,vec3(.005));
    L=L*(2.51*L+.03)/(L*(2.43*L+.59)+.14);
    if(uLightMode==1)L=vec3(dot(L,vec3(.2126,.7152,.0722)));
    return pow(L,vec3(1./2.2));
}
void main(){
    vec3 color=vec3(0.);
    vec2 offset=vec2(.375,.125);
    for(int i=0;i<4;i++){
        color+=sampleGlass(gl_FragCoord.xy+offset);
        offset=vec2(-offset.y,offset.x);
    }
    fragColor=vec4(color*.25,1.);
}
