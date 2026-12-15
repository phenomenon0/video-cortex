#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-lib-00-common
// Regions are negative inside. Priority is inclusion, liquid, glass, air.
// All lengths use the same scene units. Y=0 is the receiver plane.
uniform float uTime;
uniform int uCamMode, uLightMode;
float phase, sweep;
float sq(float a){return a*a;}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
const float miss = 100.;
const float hitEps = .00022;
uniform float uLightAzimuth; // radians, shared by receiver and camera passes
vec3 sunDirection() {
    float c = cos(uLightAzimuth+sweep), s = sin(uLightAzimuth+sweep);
    vec2 h = mat2(c, s, -s, c) * vec2(-.54, -.12);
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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-lib-04-fluted-crystal
// Fluted Crystal
const vec3 cameraSetup = vec3(0.72, 3.47, 2.15); // target height, focal length, eye height
const float liquidIOR = 1.333, inclusionIOR = 1.0;
const vec3 liquidAbsorption = vec3(.25,.076,.05);
const vec3 inclusionAbsorption = vec3(0.);
const bool dispersive = false;
Media regions(vec3 p) {
    float a = atan(p.z, p.x + .000001);
    float fade = smoothstep(.085,.34,p.y)*(1.-smoothstep(1.14,1.415,p.y));
    float flute = .032 * fade * cos(14.*a + .46*smoothstep(.23,1.25,p.y));
    float r = length(p.xz), side=.57+.12*p.y;
    // Ground and polish a recess under the foot, leaving a flat bearing annulus.
    float foot=.014*(1.-smoothstep(.385,.49,r));
    float body=shellBand(p,.57+flute,.12,foot,1.48,.034);
    float gap=side-.087-r;
    float cavity=shellBand(p,.483,.12,.21,1.78,.066);
    // Round over the inside separately at the mouth.
    float wall=max(body,-cavity);
    float blend=max(.031-abs(body+cavity),0.);
    if(p.y>1.38) wall+=.25*blend*blend/.031;
    Vessel v=Vessel(.735*wall,cavity,gap);
    return filled(v,p,.94,.026);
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
    return id == 1 ? vec3(.27,.09,.053)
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
    vec3 q = o - vec3(0., .76, 0.);
    float b = dot(q, d), h = b * b - dot(q, q) + 1.19 * 1.19;
    if (h <= 0.)
        return false;
    float root = sqrt(h), end = -b + root;
    if (d.y < -.00001)
        end = min(end, (.0-o.y) / d.y+.0003);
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
        t += max(.0001, .94 * min(dist.x, min(dist.y, dist.z)));
    }
    return false;
}
// A diffused cyclorama, two strip lights and a black flag.
vec3 chartSky(vec3 d) {
    vec2 h=rot(-sweep-uLightAzimuth)*d.xz;
    float a=atan(h.x,h.y+.000001);
    float y=d.y;
    float window=smoothstep(-.44,-.12,y)*(1.-smoothstep(.62,.83,y));
    float left=abs(a+.77);
    float strip=1.-smoothstep(.11,.145,left);
    float edge=1.-smoothstep(.018,.032,abs(left-.205));
    float right=1.-smoothstep(.078,.125,abs(a-1.39));
    float back=smoothstep(.28,.96,-dot(d.xz,vec2(.483,.876)));
    vec3 c=vec3(.019,.034,.059)+vec3(.036,.073,.116)*back*exp(-sq((y-.18)/.43));
    c+=window*(vec3(12.,7.6,3.9)*(strip+.65*edge)+vec3(6.,9.,12.)*right);
    c+=vec3(1.4,1.52,1.7)*smoothstep(.78,.99,y);
    c+=vec3(.65,.84,1.)*exp(-sq((y-.38)/.056))*smoothstep(.24,.86,abs(h.x));
    return c;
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
    vec3 p = o - d * (max(0.,o.y) / d.y);
    vec3 horizon=vec3(.044,.097,.153)+vec3(.096,.145,.19)*smoothstep(-.24,.06,d.y);
    if(length(p.xz)>6.)return horizon;
    float r=length(p.xz);
    vec2 axis=-normalize(sunDirection().xz);
    vec2 q=vec2(dot(p.xz,axis),dot(p.xz,vec2(-axis.y,axis.x)));
    float behind=dot(p.xz,vec2(-.483,-.876));
    float key=exp(-sq((q.x+.65)/2.35)-sq((q.y-.15)/1.48));
    float shade=1.-smoothstep(.53,.84,length(q-vec2(clamp(q.x,0.,.92),0)));
    float contact=smoothstep(.49,.66,r);
    vec3 stone=mix(vec3(.014,.026,.043),vec3(.125,.187,.23),key);
    stone+=vec3(1.12,.76,.44)*exp(-sq((behind-2.6)/1.2)-sq((p.x-.95)*.8));
    vec3 illum=vec3(.98,.98,1.)*(1.-.72*shade)*(.15+.85*contact);
    // Finite-source approximation to the fans cast by the curved ribs.
    for(int i=-4;i<=4;i++){
        float orientation=atan(axis.y,axis.x+.000001);
        float angle=float(i)*.448799 - mod(orientation+.2243995,.448799);
        float x=q.x-.55*cos(angle);
        float z=q.y-.55*sin(angle)+x*.28*sin(angle);
        float w=.009+.047*abs(x);
        float cusp=.47-.22*sq(angle);
        float fold=abs(z+.07*sin(angle)*x)-.38*sqrt(max(0.,cusp-x))*max(0.,cusp-x);

        float beam=contact*exp(-sq((x-.32)/.255))*smoothstep(-.04,.18,x)*(1.-smoothstep(1.12,1.56,abs(angle)));
        illum+=vec3(3.95,3.58,3.2)*beam*(exp(-sq(fold/w))+.33*exp(-sq(z/(w*3.))));
    }
    illum+=vec3(.54,.78,.87)*exp(-sq((r-.574)/.022))*(.55+.45*cos(14.*atan(p.z,p.x+.00001)));
    vec2 uv = p.xz / 5.6 + .5;
    if (uHasReceiver && all(greaterThan(uv, vec2(0))) && all(lessThan(uv, vec2(1))))
        illum += vec3(1.22, 1.10, .91) * texture(uReceiver, uv).rgb;
    return mix(stone * illum, horizon, smoothstep(2.2, 5.8, length(p.xz)));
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
            o = p + n * .00024;
        } else {
            result += throughput * F * chartSky(reflect(d, n));
            throughput *= 1. - F;
            d = refract(d, n, eta);
            medium = next;
            o = p - n * .00024;
        }
    }
    return result;
}
vec3 cameraPath(vec3 o, vec3 d, int band, out int count) {
    int medium = 0;
    // Cone proxy for angular uncertainty after internal reflections.
    float spread=0.;
    vec3 diffuseSky=vec3(.034,.066,.09);
    vec3 weight = vec3(1.), radiance = vec3(0.);
    count = 0;
    for (int i = 0; i < 18; i++) {
        float t;
        int next;
        vec3 n;
        if (!crossing(o, d, medium, t, next, n)) {
            if (medium == 0 && uDebug != 2)
                radiance += weight * mix(studio(o, d),diffuseSky,spread);
            else if(uDebug!=2) radiance+=weight*diffuseSky;
            break;
        }
        count++;
        if(i>=5)spread=mix(spread,1.,.34);
        weight *= exp(-absorption(medium) * t);
        float ct, eta = ior(medium, band) / ior(next, band);
        float F = fresnelPair(clamp(-dot(d, n), 0., 1.), eta, ct);
        vec3 p = o + t * d;
        if (F >= 1.) {
            d = reflect(d, n);
            if(spread<.1){
                vec3 lobe=reflect(d,n);
                float sky=exp(-sq((lobe.y-.52)*3.));
                float warm=exp(-sq((rot(-sweep-uLightAzimuth)*lobe.xz).x*4.));
                diffuseSky+=sky*vec3(.22,.36,.46)+warm*vec3(.48,.34,.2);
            }
            spread=mix(spread,1.,.59);
            o = p + .00024 * n;
        } else {
            vec3 r = reflect(d, n);
            if (F > 0.) {
                vec3 reflected =
                    (uFastReflection || medium != 0 || i>0) ? chartSky(r) : reflectedPath(p + .00024 * n, r, medium, band);
                radiance += weight * F * mix(reflected,diffuseSky,spread);
            }
            weight *= 1. - F;
            d = refract(d, n, eta);
            medium = next;
            o = p - .00024 * n;
        }
    }
    if(count==18)radiance+=weight*diffuseSky;
    return radiance + vec3(.004,.008,.011);
}
vec3 sampleGlass(vec2 pixel) {
    vec3 eye = vec3(1.82, cameraSetup.z, 3.30), f = normalize(vec3(0., cameraSetup.x, 0.) - eye);
    vec3 right = normalize(cross(f, vec3(0, 1, 0)));
    vec2 uv = (2. * pixel - uResolution) / uResolution.y;
    if(uCamMode==1) uv=uv*.41+vec2(.33,.37);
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
    return L;
}
// Filmic fit by Krzysztof Narkowicz.
void main(){
    phase=6.283185307*fract(uTime/3.);
    sweep=.62*sin(phase)+(uLightMode==2?-.72:uLightMode==3?.85:0.);
    vec2 p=gl_FragCoord.xy;
    vec3 c=vec3(0.);
    for(int k=0;k<4;k++){
        vec2 off=vec2(.375,.125);
        if(k>=2) off=vec2(-off.y,off.x);
        c+=.25*min(sampleGlass(p+(k%2==0?off:-off)),vec3(2.8));
    }
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    c*=.78;
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    fragColor=vec4(pow(clamp(c,0.,1.),vec3(.454545)),1.);
}
