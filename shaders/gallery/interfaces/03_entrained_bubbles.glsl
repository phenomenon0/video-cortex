#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-lib-00-common
// Regions are negative inside. Priority is inclusion, liquid, glass, air.
// All lengths use the same scene units. Y=0 is the receiver plane.
uniform float uTime;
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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-lib-03-entrained-bubbles
// Entrained Bubbles
const vec3 cameraSetup = vec3(0.84, 3.38, 1.90); // target height, focal length, eye height
const float liquidIOR = 1.333, inclusionIOR = 1.0;
const vec3 liquidAbsorption = vec3(0.16, 0.045, 0.018);
const vec3 inclusionAbsorption = vec3(0.);
const bool dispersive = false;

uniform int uCamMode, uLightMode;
uniform float uOpen;
const float tau=6.283185307;
const int N=20;
float loopPhase(){return (uTime-3.*floor(uTime/3.+.000001))/3.;}
// Horizontal coordinates in the plane of the camera and along the viewing axis.
vec2 world(vec2 p){return mat2(.87564,-.48296,.48296,.87564)*p;}
vec2 local(vec2 p){return mat2(.87564,.48296,-.48296,.87564)*p;}
void pocket(int i,out vec3 c,out vec3 radii,out vec2 rot){
    float k=float(i);
    float phase=loopPhase();
    float t=fract(phase+.07+.39*k);
    float r=i==0?.171:.096;
    vec2 axis=vec2(-.145,.113);
    if(i>=2 && i<6){
        t=fract(phase+.145+.25*(k-2.));
        r=i==2?.083:(i==3?.041:(i==4?.063:.032));
        axis=vec2(.205,-.08);
    }
    if(i>=6){
        float j=mod(k-6.,7.);
        t=fract(phase+(j+.34*sin(k*3.73))/7.+.22);
        r=.011+.017*(.5+.5*cos(k*23.));
        axis=i<13?vec2(-.233,-.246):vec2(.092,.351);
    }
    float w=t*tau;
    float amp=i>=6?.071:.028+.16*r;
    vec2 pos=world(axis+amp*vec2(sin(w*1.5+k)*sin(w*.5)+.38*cos(3.*w+k),.57*cos(w*2.+k)));
    float y=.117+1.207*t;
    float squash=1.-r*(1.36+.35*sin(4.*w+k));
    float h=r*squash;
    float edge=min(t,1.-t);
    float grow=min(1.,1.195*edge/(h+.005));
    grow*=smoothstep(0.,.013,edge);
    float a=.24*sin(w*2.+k);
    rot=vec2(cos(a),sin(a));
    c=vec3(pos.x,y,pos.y);
    radii=max(vec3(.00001),grow*vec3(r/sqrt(squash),h,r/sqrt(squash)));
}
mat2 spin(vec2 v){return mat2(v.x,v.y,-v.y,v.x);}
Media vesselField(vec3 p){
    Vessel v=cup(p-vec3(0.,-.004,0.),.60,.025,1.64,.045,.11);
    // Expanding capillary crests after the two largest pockets vent.
    float level=1.33;
    if(p.y>1.16){
        for(int j=0;j<2;j++){
            float k=float(j);
            float age=fract(loopPhase()+.07+.39*k+.075);
            vec2 src=vec2(-.145,.113)+(.028+.16*(j==0?.171:.096))*vec2(.38,.57)*cos(k);
            float rad=length(local(p.xz)-src);
            float delta=rad-1.65*age;
            float amp=(j==0?.0045:.003)*smoothstep(0.,.066,age)*(1.-smoothstep(.10,.41,age));
            level+=amp*cos(41.*delta)*exp(-49.*delta*delta)*smoothstep(0.,.06,v.wallGap);
        }
    }
    return filled(v,p,level,.033);
}
Media regions(vec3 p){
    Media m=vesselField(p);
    for(int i=0;i<N;i++){
        vec3 c,r; vec2 a; pocket(i,c,r,a);
        vec3 q=p-c; q.xy=spin(a)*q.xy;
        m.field.z=min(m.field.z,(length(q/r)-1.)*r.y);
    }
    return m;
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
    return id == 1 ? vec3(.038, .010, .015)
                   : (id == 2 ? liquidAbsorption : (id == 3 ? inclusionAbsorption : vec3(0.)));
}
float boundaryValue(vec3 p, int id) {
    return id==3?regions(p).field.z:vesselField(p).field[id - 1];
}
vec3 boundaryNormal(vec3 p, int id) {
    vec2 e = vec2(.00024, 0.);
    vec3 g = vec3(boundaryValue(p + e.xyy, id) - boundaryValue(p - e.xyy, id),
                  boundaryValue(p + e.yxy, id) - boundaryValue(p - e.yxy, id),
                  boundaryValue(p + e.yyx, id) - boundaryValue(p - e.yyx, id));
    return g * inversesqrt(max(dot(g, g), 1.e-20));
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

    // Analytic ellipsoid roots, needed only in liquid or gas.
    if(before>=2){
        float best=miss;
        vec3 normal=vec3(0.);
        for(int i=0;i<N;i++){
            vec3 c,r; vec2 a; pocket(i,c,r,a);
            if(r.y<.0006)continue;
            vec3 q=o-c,v=d;
            q.xy=spin(a)*q.xy; v.xy=spin(a)*v.xy;
            v/=r; q/=r;
            float b=dot(q,v),A=dot(v,v);
            vec3 mid=q-v*(b/A);
            float h=1.-dot(mid,mid);
            if(h<=0.)continue;
            float side=before==2?1.:-1.;
            float t=-b/A-side*sqrt(h/A);
            if(t>.00001 && t<best){
                best=t;
                normal=side*(q+v*t)/r;
                normal.xy=normal.xy*spin(a);
            }
        }
        if(best<miss){
            travel=best; after=5-before; n=normalize(normal);return true;
        }
    }
    // Every study fits in this sphere. Skip the air before it analytically.
    vec3 q = o - vec3(0., .95, 0.);
    float b = dot(q, d), h = b * b - dot(q, q) + 1.72 * 1.72;
    if (h <= 0.)
        return false;
    float root = sqrt(h), end = -b + root;
    if (d.y < -.00001)
        end = min(end, (.00001+o.y) / -d.y+.001);
    float t = max(0., -b - root), previous = t;
    for (int k = 0; k < 180 && t < end; k++) {
        vec3 f = vesselField(o + t * d).field;
        int id = mediumAt(f);
        if (id != before) {
            float lo = previous, hi = t;
            for (int j = 0; j < 6; j++) {
                float m = .5 * (lo + hi);
                if (mediumAt(vesselField(o + m * d).field) == before)
                    lo = m;
                else
                    hi = m;
            }
            travel = .5 * (lo + hi);
            after = id;
            // For coincident cavity walls both fields share the same tangent.
            n = boundaryNormal(o + travel * d, max(before, after));
            if (dot(n, d) > 0.)
                n = -n;
            return true;
        }
        previous = t;
        vec3 dist = abs(f);
        t += max(.00065, .82 * min(dist.x, min(dist.y, dist.z)));
    }
    return false;
}

float bell(float x){return exp(-x*x);}
vec2 lightSpace(vec2 p){
    float a=uLightAzimuth+(uLightMode==2?.63:0.);
    return spin(vec2(cos(a),sin(a)))*local(p);
}
vec3 chartSky(vec3 d){
    vec2 v=lightSpace(d.xz);
    float x=atan(v.x,v.y+1.e-7);
    float window=smoothstep(-.48,-.14,d.y)*(1.-smoothstep(.57,.82,d.y));
    float key=bell((x+1.22)/.14)+.42*bell((x+1.49)/.038);
    float strip=bell((x-1.75)/.075)+.19*bell((x-1.52)/.15);
    vec3 back=vec3(.37,.86,1.05)*bell((v.x+.28+d.y*.38)/.387)*smoothstep(.22,.85,-v.y)
             *bell((d.y+.08)/.32)*(uLightMode==3?3.:1.);
    return vec3(.004,.008,.017)+back+vec3(.36,.18,.076)*bell((v.x-.56)/.19)*smoothstep(.23,.86,-v.y)+window*(key*vec3(5.,6.,7.)+strip*vec3(7.,4.7,2.6))
        +smoothstep(.76,.99,d.y)*vec3(1.,1.36,1.56);
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-examples-render
uniform vec2 uResolution;
uniform sampler2D uReceiver;
uniform bool uHasReceiver;
uniform int uDebug;
out vec4 fragColor;
vec3 studio(vec3 o, vec3 d) {
    if (d.y >= -.0001)
        return chartSky(d);
    vec3 p = o - d * (o.y / d.y);

    vec2 q=lightSpace(p.xz);
    float r=length(p.xz);
    float pool=bell((q.x+.52)/1.32)*bell((q.y+1.55)/1.93);
    vec3 stone=vec3(.009,.016,.024)+vec3(.13,.27,.32)*pool;
    float occlusion=.76*bell((r-.47)/.17)+.24*bell(r/.39);
    float shadow=bell((q.x-.38)/.68)*bell((q.y-.23)/.64);
    vec3 illum=vec3(1.-.64*shadow)*(1.-occlusion);
    vec2 ca=q-vec2(.56,.26);
    float focus=length(ca*vec2(.89,1.32))+.044*sin(6.*ca.y);
    float arc=bell((focus-.42)/.013)+.28*bell((focus-.38)/.08)
             +.56*bell((focus-.39-.066*q.y)/.014)+.42*bell((focus-.28+.17*q.y)/.038);
    float light=bell((q.x-.87-q.y*.6)/.21)*bell((q.y-.21)/.47);
    stone+=vec3(.036,.13,.155)*arc*light+vec3(.081,.108,.117)*bell((r-.601)/.014)*(.6+.6*sin(q.x*6.+.4));
    stone+=vec3(.16,.26,.31)*bell((q.x+.03)/.42)*bell(q.y/.58);
    illum+=vec3(1.8,2.1,2.2)*(arc+.23)*light*smoothstep(.54,.74,r);
    vec2 uv = p.xz / 5.6 + .5;
    if (uHasReceiver && all(greaterThan(uv, vec2(0))) && all(lessThan(uv, vec2(1))))
        illum += vec3(1.22, 1.10, .91) * texture(uReceiver, uv).rgb;
    return mix(stone * illum, chartSky(d), smoothstep(1.3, 4.9, length(p.xz)));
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
            o = p + n * .00075;
        } else {
            result += throughput * F * chartSky(reflect(d, n));
            throughput *= 1. - F;
            d = refract(d, n, eta);
            medium = next;
            o = p - n * .00075;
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
            break;
        }
        count++;
        weight *= exp(-absorption(medium) * t);
        float ct, eta = ior(medium, band) / ior(next, band);
        float F = fresnelPair(clamp(-dot(d, n), 0., 1.), eta, ct);
        vec3 p = o + t * d;
        if (F >= 1.) {
            d = reflect(d, n);
            o = p + .00075 * n;
        } else {
            vec3 r = reflect(d, n);
            if (F > 0.) {
                vec3 reflected =
                    (uFastReflection || i>1) ? chartSky(r) : reflectedPath(p + .00075 * n, r, medium, band);
                radiance += weight * F * reflected;
            }
            weight *= 1. - F;
            d = refract(d, n, eta);
            medium = next;
            o = p - .00075 * n;
        }
    }
    return radiance;
}
vec3 sampleGlass(vec2 offset) {
    vec3 eye = vec3(1.82, uCamMode==1?1.24:1.98, 3.30), f = normalize(vec3(0., uCamMode==1?.766:.776, 0.) - eye);
    vec3 right = normalize(cross(f, vec3(0, 1, 0)));
    vec2 uv = (2. * (gl_FragCoord.xy+offset) - uResolution) / uResolution.y;
    vec3 d = normalize(uv.x * right + uv.y * cross(right, f) + (uCamMode==1?7.38:3.37) * f);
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
    // ACES fit by Krzysztof Narkowicz
    L=L*.84+.003;
    if(uLightMode==1)L=vec3(dot(L,vec3(.2126,.7152,.0722)));
    L=clamp((L*(2.51*L+.03))/(L*(2.43*L+.59)+.14),0.,1.);
    return pow(L,vec3(1./2.2));
}
void main(){
    vec3 color=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 off=vec2(.375,.125);
        if(i==1)off=vec2(-.125,.375);
        if(i==2)off=vec2(-.375,-.125);
        if(i==3)off=vec2(.125,-.375);
        color+=sampleGlass(off);
    }
    fragColor=vec4(color*.25,1.);
}
