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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-lib-09-pendant-drop
// Pendant Drop
const vec3 cameraSetup = vec3(0.99, 3.15, 1.60); // target height, focal length, eye height
const float liquidIOR = 1.333, inclusionIOR = 1.0;
const vec3 liquidAbsorption = vec3(0.06, 0.011, 0.006);
const vec3 inclusionAbsorption = vec3(0.);
const bool dispersive = false;

uniform int uCamMode, uLightMode;
const float lip=1.46;
float height;
vec4 low,high;
void pump(){
    float b=-cos(6.28318530718*fract(uTime/3.));
    height=.82+.14*b;
    vec3 w=vec3(.5*b*(b-1.),1.-b*b,.5*b*(b+1.));
    // Young-Laplace profiles fitted in normalized height. Pin radius at both ends.
    low=mat3x4(vec4(.3144467,-.07724048,-.03999429,-.01968082),
               vec4(.37589367,-.16035838,-.07848827,-.03138833),
               vec4(.39371255,-.2929202,-.12985082,-.02340189))*w;
    high=mat3x4(vec4(-.01142856,-.00555903,.00404229,.0047329),
                vec4(-.00546752,.01032915,.01449933,.00615073),
                vec4(.05652107,.07073863,-.00053418,-.02568915))*w;
}
Media regions(vec3 p) {
    float r=length(p.xz), y=p.y-lip;
    float glass=capped(vec2(abs(r-.125)-.030,abs(y-.50)-.491))-.009;
    float x=clamp(1.+y/height,0.,1.), z=2.*x-1.;
    vec4 v=vec4(1.,z,z*z,z*z*z);
    float r2=x*(.024025+(1.-x)*(dot(low,v)+v.z*v.z*dot(high,v)));
    float a=.55*(x-.5);
    float bulb=length(vec2(r,a))-sqrt(r2+a*a)+max(-height-y,0.);
    float water=y>0.?max(r-.155,y-1.00):bulb;
    return Media(vec3(glass,max(water,-glass),miss));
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
    return regions(p).field[id - 1];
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
    // Every study fits in this sphere. Skip the air before it analytically.
    vec3 q = o - vec3(0., .95, 0.);
    float b = dot(q, d), h = b * b - dot(q, q) + 1.72 * 1.72;
    if (h <= 0.)
        return false;
    float root = sqrt(h), end = -b + root;
    // Terminal diffuse feed above the visible length of the pipette.
    if (d.y > .00001) end=min(end,(2.19-o.y)/d.y);
    if (d.y < -.00001)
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

float sq(float x){return x*x;}
vec3 chartSky(vec3 d) {
    float ang=uLightAzimuth+(uLightMode==2?1.15:uLightMode==3?2.6:0.);
    d.xz=mat2(cos(ang),sin(ang),-sin(ang),cos(ang))*d.xz;
    float a=atan(d.x,d.z+1.e-8);
    vec3 base=vec3(.003,.008,.018)+vec3(.045,.15,.24)*exp(-sq((d.y+.28)*3.8)-sq((d.x-.33)*1.7));
    float tall=smoothstep(-.43,-.34,d.y)*(1.-smoothstep(.63,.79,d.y));
    float key=1.-smoothstep(.23,.27,abs(a+.98));
    float edge=1.-smoothstep(.045,.06,abs(a-1.68));
    float hair=1.-smoothstep(.012,.026,abs(a+.62));
    return base+tall*((key*6.+hair*3.)*vec3(.74,.93,1.)+edge*vec3(12.,6.8,3.2))
      +vec3(.6,.88,1.)*4.*smoothstep(.78,.98,d.y)
      +vec3(.34,.73,1.)*5.*exp(-sq((a+2.22)*11.)-sq((d.y-.2)*2.));
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-examples-render
uniform vec2 uResolution;
uniform sampler2D uReceiver;
uniform bool uHasReceiver;
uniform int uDebug;
out vec4 fragColor;
vec3 studio(vec3 o, vec3 d) {
    // Frosted sweep behind the test stand, evaluated at the ray intersection
    // so the drop images the light transition upside down.
    if(d.z < -.12 && (d.y>=0. || (o.z+1.95)*d.y>o.y*d.z)){
        vec2 st=o.xy-d.xy*((o.z+1.95)/d.z);
        float v=st.y-.37*st.x+.055*st.x*st.x;
        float glow=exp(-sq((v-.67)*1.75)-sq((st.x+.75)*.44));
        float line=exp(-sq((v-.795)*12.5)-sq((st.x+.32)*.6));
        float warm=exp(-sq((st.x-1.36)*1.65)-sq((v-.35)*3.2));
        vec3 sweep=vec3(.004,.012,.029)+vec3(.035,.15,.23)*glow+
                   vec3(.072,.14,.15)*line+vec3(.45,.18,.057)*warm;
        if(uLightMode==3)sweep*=4.;
        return mix(chartSky(d),sweep,smoothstep(.12,.59,-d.z));
    }
    if (d.y >= -.0001)
        return chartSky(d);
    vec3 p = o - d * (o.y / d.y);
    vec3 l=sunDirection();
    vec2 q=p.xz+l.xz/l.y*(lip-height*.62);
    float shadow=exp(-dot(q,q)*8.);
    float focus=length(q);
    vec3 stone=vec3(.008,.023,.043)+vec3(.06,.17,.23)*exp(-.8*dot(p.xz,p.xz));
    vec3 illum=vec3(1.-.8*shadow)+vec3(.62,.92,1.)*(8.*exp(-sq(21.*focus))+1.2*exp(-sq((focus-.116)*38.)));
    vec2 uv = p.xz / 5.6 + .5;
    if (uHasReceiver && all(greaterThan(uv, vec2(0))) && all(lessThan(uv, vec2(1))))
        illum += vec3(1.22, 1.10, .91) * texture(uReceiver, uv).rgb;
    return mix(stone * illum, chartSky(d), smoothstep(3., 14., length(p.xz)));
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
            if (medium != 0) result+=throughput*vec3(.18,.29,.37);
            else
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
            if (uDebug != 2)
                radiance += weight * (medium==0?studio(o,d):vec3(.18,.29,.37));
            break;
        }
        count++;
        if(count==1 && next==1 && uDebug!=2){
            vec3 h=o+d*t;
            float tick=(h.y-lip-.074)/.048;
            float k=floor(tick+.5);
            float width=mod(k,5.)==0.?.145:.071;
            float ink=(1.-smoothstep(.032,.075,abs(tick-k)))*
                      (1.-smoothstep(width,width+.005,abs(h.x+.136)))*step(0.,k);
            radiance+=weight*ink*vec3(.46,.52,.56);
            weight*=1.-ink;
        }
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
                    uFastReflection ? chartSky(r) : reflectedPath(p + .00075 * n, r, medium, band);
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
vec3 sampleDrop(vec2 coord){
    float zoom=uCamMode==1?2.1:1.;
    vec3 eye=vec3(0.,1.01,3.8);
    vec3 f=normalize(vec3(0.,uCamMode==1?1.395:1.075,0.)-eye);
    vec3 right=vec3(1,0,0);
    vec2 uv=(2.*coord-uResolution)/uResolution.y;
    vec3 d=normalize(uv.x*right+uv.y*cross(right,f)+5.35*zoom*f);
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
    // Filmic fit by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
    L=max(L,vec3(.002));
    L=clamp((L*(2.51*L+.03))/(L*(2.43*L+.59)+.14),0.,1.);
    if(uLightMode==1)L=vec3(dot(L,vec3(.2126,.7152,.0722)));
    return pow(L,vec3(1./2.2));
}
void main(){
    pump();
    vec2 p=gl_FragCoord.xy;
    vec2 e=vec2(.125,.375);
    fragColor=vec4(.25*(sampleDrop(p+e)+sampleDrop(p-e)+
        sampleDrop(p+vec2(e.y,-e.x))+sampleDrop(p+vec2(-e.y,e.x))),1.);
}
