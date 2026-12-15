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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-36-milk-pencil-beam
// Milk pencil beam
// Surface radiant exitance from the dipole diffusion approximation.
// Coefficients are illustrative reduced scattering and absorption in inverse scene units.
vec3 diffusion(float r, vec3 reduced, vec3 absorption) {
    vec3 st = reduced + absorption, D = 1. / (3. * st), tr = sqrt(absorption / D);
    vec3 zr = 1. / st, zv = zr + 4. * 1.8 * D;
    vec3 dr = sqrt(r * r + zr * zr), dv = sqrt(r * r + zv * zv);
    return (reduced / st) / (4. * pi) *
           (zr * (1. + tr * dr) * exp(-tr * dr) / (dr * dr * dr) +
            zv * (1. + tr * dv) * exp(-tr * dv) / (dv * dv * dv));
}
uniform int uLightMode, uCamMode;
uniform float uLoop;
out vec4 fragColor;
const float S=.68,C=.7332121;
vec2 entry;
float concentration;
vec3 cards(vec3 d){
    vec3 cool=vec3(.57,.81,1.);
    return vec3(.022,.033,.05)+cool*(1.7*bell(d.x+.68,.15)+.65*bell(d.x-.33,.052)+
           4.*bell(d.x+.88,.022))*smoothstep(-.42,.28,d.z)+
           vec3(1.,.84,.66)*2.2*bell(d.x-.85,.105)*smoothstep(-.6,.1,d.z)
           +cool*.45*bell(d.z-.68,.08);
}

// Spherical caps pinned at the contact line. Each cluster is culled as a unit.
vec3 cap(vec3 c,vec2 p,vec2 center,float radius){
    vec2 v=(p-center)/radius;
    float r=length(v);
    float aa=min(.48,1.1/(uResolution.y*radius)*(uCamMode==1?.48:1.));
    float body=1.-smoothstep(1.-aa,1.+aa,r);
    float rim=bell(r-.85,.1+aa*.42);
    float sheen=bell(length(v-vec2(-.36,.28)),.175+aa*.55);
    float caustic=bell(length(v-vec2(.34,-.48)),.31);
    vec3 film=c*(.91-.61*rim+.82*caustic)+vec3(.64,.82,1.)*(1.4*sheen+.32*rim*max(v.y,0.));
    return mix(c*(1.-.15*bell(r-1.,.23)),film,body);
}
vec3 foam(vec2 p,vec3 c){
    if(distance(p,vec2(-0.580598,0.704610))<.16){
        c=cap(c,p,vec2(-0.622780,0.601935),0.017287);
        c=cap(c,p,vec2(-0.555520,0.690884),0.008700);
        c=cap(c,p,vec2(-0.564343,0.718946),0.002600);
        c=cap(c,p,vec2(-0.571471,0.728928),0.003952);
        c=cap(c,p,vec2(-0.482523,0.684049),0.004987);
        c=cap(c,p,vec2(-0.547388,0.719508),0.003372);
        c=cap(c,p,vec2(-0.597958,0.704619),0.008224);
        c=cap(c,p,vec2(-0.560600,0.736070),0.002728);
        c=cap(c,p,vec2(-0.582913,0.673154),0.003615);
        c=cap(c,p,vec2(-0.593699,0.723928),0.003840);
        c=cap(c,p,vec2(-0.549504,0.763094),0.002898);
        c=cap(c,p,vec2(-0.608791,0.727052),0.002894);
        c=cap(c,p,vec2(-0.614573,0.707412),0.002909);
        c=cap(c,p,vec2(-0.636715,0.689991),0.007576);
        c=cap(c,p,vec2(-0.626201,0.685854),0.002692);
        c=cap(c,p,vec2(-0.603640,0.647008),0.002624);
        c=cap(c,p,vec2(-0.513942,0.793926),0.004104);
        c=cap(c,p,vec2(-0.584146,0.727795),0.003160);
        c=cap(c,p,vec2(-0.559698,0.751077),0.005325);
        c=cap(c,p,vec2(-0.620628,0.713762),0.003885);
        c=cap(c,p,vec2(-0.573465,0.718750),0.005795);
        c=cap(c,p,vec2(-0.535883,0.740730),0.008149);
        c=cap(c,p,vec2(-0.643658,0.663690),0.002617);
        c=cap(c,p,vec2(-0.628969,0.667527),0.004714);
        c=cap(c,p,vec2(-0.561710,0.764122),0.004070);
        c=cap(c,p,vec2(-0.579189,0.740617),0.005353);
        c=cap(c,p,vec2(-0.589686,0.691559),0.006032);
        c=cap(c,p,vec2(-0.520133,0.734087),0.006996);
        c=cap(c,p,vec2(-0.578541,0.646081),0.005388);
        c=cap(c,p,vec2(-0.650399,0.672507),0.006617);
        c=cap(c,p,vec2(-0.568894,0.697698),0.002641);
        c=cap(c,p,vec2(-0.653464,0.649224),0.012249);
        c=cap(c,p,vec2(-0.573823,0.751883),0.002600);
        c=cap(c,p,vec2(-0.610514,0.698375),0.002624);
        c=cap(c,p,vec2(-0.552435,0.727485),0.004160);
    }
    if(distance(p,vec2(-0.691436,0.596226))<.16){
        c=cap(c,p,vec2(-0.754398,0.535897),0.016126);
        c=cap(c,p,vec2(-0.736695,0.576459),0.002702);
        c=cap(c,p,vec2(-0.660741,0.613400),0.010049);
        c=cap(c,p,vec2(-0.728096,0.584206),0.007832);
        c=cap(c,p,vec2(-0.674823,0.626056),0.002643);
        c=cap(c,p,vec2(-0.723987,0.608633),0.003520);
        c=cap(c,p,vec2(-0.735760,0.557428),0.006615);
        c=cap(c,p,vec2(-0.697442,0.636454),0.002615);
        c=cap(c,p,vec2(-0.667991,0.522172),0.006565);
        c=cap(c,p,vec2(-0.702014,0.626885),0.002642);
        c=cap(c,p,vec2(-0.686661,0.612798),0.003105);
    }
    if(distance(p,vec2(0.758649,0.507958))<.16){
        c=cap(c,p,vec2(0.773272,0.474754),0.014554);
        c=cap(c,p,vec2(0.767990,0.526006),0.007433);
        c=cap(c,p,vec2(0.760447,0.536960),0.004254);
        c=cap(c,p,vec2(0.743136,0.543606),0.012294);
        c=cap(c,p,vec2(0.773328,0.508426),0.002600);
        c=cap(c,p,vec2(0.796985,0.425728),0.007958);
        c=cap(c,p,vec2(0.746258,0.576847),0.006526);
        c=cap(c,p,vec2(0.772721,0.539954),0.003130);
        c=cap(c,p,vec2(0.769627,0.552501),0.005394);
        c=cap(c,p,vec2(0.726256,0.505805),0.002602);
        c=cap(c,p,vec2(0.711783,0.548407),0.006597);
        c=cap(c,p,vec2(0.777674,0.433074),0.007730);
        c=cap(c,p,vec2(0.707860,0.502002),0.006723);
        c=cap(c,p,vec2(0.694151,0.600932),0.002769);
        c=cap(c,p,vec2(0.788467,0.529073),0.002657);
        c=cap(c,p,vec2(0.795711,0.480696),0.005879);
        c=cap(c,p,vec2(0.815746,0.473821),0.004796);
        c=cap(c,p,vec2(0.787828,0.492213),0.003776);
        c=cap(c,p,vec2(0.774499,0.446530),0.004392);
        c=cap(c,p,vec2(0.687781,0.454682),0.010194);
        c=cap(c,p,vec2(0.729909,0.595174),0.002604);
        c=cap(c,p,vec2(0.751619,0.523556),0.002661);
        c=cap(c,p,vec2(0.834783,0.440310),0.003162);
        c=cap(c,p,vec2(0.755894,0.494876),0.002735);
    }
    if(distance(p,vec2(0.477833,0.777975))<.16){
        c=cap(c,p,vec2(0.516972,0.759047),0.018686);
        c=cap(c,p,vec2(0.456785,0.807570),0.002610);
        c=cap(c,p,vec2(0.497859,0.803480),0.003959);
        c=cap(c,p,vec2(0.448689,0.679813),0.006224);
        c=cap(c,p,vec2(0.536861,0.776406),0.006875);
        c=cap(c,p,vec2(0.506397,0.702792),0.010867);
    }
    if(distance(p,vec2(-0.769439,-0.491459))<.16){
        c=cap(c,p,vec2(-0.697756,-0.516753),0.016270);
        c=cap(c,p,vec2(-0.758742,-0.546373),0.005416);
        c=cap(c,p,vec2(-0.782052,-0.512392),0.011701);
        c=cap(c,p,vec2(-0.795779,-0.490108),0.008717);
        c=cap(c,p,vec2(-0.830379,-0.433715),0.012402);
        c=cap(c,p,vec2(-0.738221,-0.465979),0.010405);
        c=cap(c,p,vec2(-0.751764,-0.515141),0.006684);
        c=cap(c,p,vec2(-0.803553,-0.504211),0.003427);
        c=cap(c,p,vec2(-0.777061,-0.478606),0.002779);
        c=cap(c,p,vec2(-0.808971,-0.490094),0.003467);
        c=cap(c,p,vec2(-0.716456,-0.435924),0.003842);
        c=cap(c,p,vec2(-0.748282,-0.565874),0.003827);
        c=cap(c,p,vec2(-0.753354,-0.491982),0.009284);
        c=cap(c,p,vec2(-0.792287,-0.443688),0.008275);
        c=cap(c,p,vec2(-0.725638,-0.526432),0.002915);
        c=cap(c,p,vec2(-0.734390,-0.431583),0.006642);
        c=cap(c,p,vec2(-0.732038,-0.545646),0.004646);
        c=cap(c,p,vec2(-0.817001,-0.467084),0.003141);
    }
    if(distance(p,vec2(0.746669,-0.525409))<.16){
        c=cap(c,p,vec2(0.727580,-0.544356),0.017051);
        c=cap(c,p,vec2(0.723730,-0.586944),0.009371);
        c=cap(c,p,vec2(0.723895,-0.571010),0.005746);
        c=cap(c,p,vec2(0.700841,-0.451334),0.012850);
        c=cap(c,p,vec2(0.766757,-0.530145),0.002625);
        c=cap(c,p,vec2(0.747909,-0.564060),0.004297);
        c=cap(c,p,vec2(0.785803,-0.419061),0.010263);
        c=cap(c,p,vec2(0.701547,-0.564944),0.005944);
        c=cap(c,p,vec2(0.749308,-0.517751),0.003218);
        c=cap(c,p,vec2(0.812797,-0.460828),0.006871);
        c=cap(c,p,vec2(0.712241,-0.480854),0.004174);
        c=cap(c,p,vec2(0.762339,-0.548866),0.003617);
        c=cap(c,p,vec2(0.806801,-0.500349),0.003458);
        c=cap(c,p,vec2(0.649465,-0.509210),0.002621);
    }
    if(distance(p,vec2(-0.180672,0.894945))<.16){
        c=cap(c,p,vec2(-0.211518,0.837360),0.015893);
        c=cap(c,p,vec2(-0.161240,0.931506),0.005629);
        c=cap(c,p,vec2(-0.239762,0.912202),0.005047);
        c=cap(c,p,vec2(-0.166676,0.888271),0.012668);
        c=cap(c,p,vec2(-0.231138,0.869439),0.008887);
    }
    if(distance(p,vec2(-0.412837,0.814331))<.16){
        c=cap(c,p,vec2(-0.383150,0.831963),0.018805);
        c=cap(c,p,vec2(-0.423597,0.816923),0.011310);
        c=cap(c,p,vec2(-0.508396,0.762763),0.002611);
        c=cap(c,p,vec2(-0.402815,0.859025),0.004190);
        c=cap(c,p,vec2(-0.290065,0.881099),0.002623);
        c=cap(c,p,vec2(-0.503855,0.794522),0.003466);
    }
    if(distance(p,vec2(0.098059,-0.907719))<.16){
        c=cap(c,p,vec2(0.146687,-0.908297),0.019998);
        c=cap(c,p,vec2(0.080832,-0.927181),0.002608);
        c=cap(c,p,vec2(0.120944,-0.933678),0.008723);
        c=cap(c,p,vec2(0.013480,-0.929415),0.003199);
    }
    return c;
}
vec3 milk(vec2 p){
    float gap=max(.957-length(p),0.);
    float slope=1.12*exp(-gap/.021);
    vec3 n=normalize(vec3(-p*slope,1.));
    vec3 eye=vec3(0.,-C,S);
    float dist=length(p-entry);
    vec3 profile=vec3(0.);
    for(int j=0;j<12;j++){
        float phi=2.39996323*float(j);
        vec2 off=.035*sqrt((float(j)+.5)/12.)*vec2(cos(phi),sin(phi));
        profile+=diffusion(length(p-entry-off),concentration*vec3(7.,9.,12.),vec3(.10,.19,.34))/12.;
    }
    float ambient=.52+.35*p.y-.26*p.x+.26*bell(length(p-vec2(-.61,.51)),.45);
    if(uLightMode==2)ambient=.47+.41*p.x;
    if(uLightMode==3)ambient=.45+.42*p.y;
    vec3 base=vec3(.133,.165,.195)*ambient*(1.-.58*exp(-gap/.046));
    vec3 scattered=.43*profile+vec3(3.,4.,5.)*bell(dist,.019);
    // Long reflected diffuser, bent across the rising meniscus.
    vec3 ray=reflect(-eye,n);
    vec2 panel=p+1.25*ray.xy;
    float stripe=panel.y-.24*panel.x+.06*sq(panel.x);
    float window=bell(stripe-1.94,.115)+.34*bell(stripe-1.77,.023);
    base+=vec3(.085,.117,.14)*window*bell(panel.x+.45,.53)*smoothstep(.1,.45,ray.z);
    base+=vec3(.026,.037,.05)*bell(gap-.016,.011)*(.58+.41*p.y);
    float f=.022+.9*pow(1.-clamp(dot(n,eye),0.,1.),5.);
    return foam(p,(base+scattered*(uLightMode==1?.35:1.))*(1.-f)+f*cards(reflect(-eye,n)));
}
vec3 experiment(vec2 uv){
    float t=2.*pi*fract(uTime/3.);
    entry=vec2(.46*sin(t),.06+.14*cos(t));
    concentration=1.+.38*cos(t);
    vec2 q=uv*.949;
    if(uCamMode==1)q=q*.495+vec2(0.,.255);
    vec2 p=vec2(q.x,(q.y-.034)/S);
    vec2 ground=p+vec2(0.,.21*C/S);
    float g=length(ground);
    float light=.39+.8*bell(length(ground-vec2(-1.1,1.3)),1.42);
    float shadow=smoothstep(.95,1.28,length(ground-vec2(.12,-.14)));
    vec3 col=vec3(.024,.046,.064)*light*(.71+.42*billow(vec3(ground*6.,4.))+.13*grain(vec3(ground*420.,1.)))*
        (.23+.77*shadow)*(.32+.68*smoothstep(.976,1.058,g));
    col+=vec3(.06,.12,.14)*bell(g-1.035,.022)*bell(ground.x-.54,.28);
    if(length(p)<.957)col=milk(p);
    // Heights where the view crosses the back and front cylinder walls.
    float h=sqrt(max(0.,1.-q.x*q.x));
    float back=(q.y-.034-sqrt(max(0.,.957*.957-q.x*q.x))*S)/C;
    float front=(q.y-.034+h*S)/C;
    vec2 top=vec2(q.x,(q.y-.034-.079*C)/S);
    float r=length(top);
    if(abs(q.x)<1. && ((back<.079 && back>-.21 && length(p)>=.957)||(front>=-.21 && front<.079))){
        bool nearSide=front<.079;
        float z=nearSide?front:back;
        vec2 radial=vec2(q.x,nearSide?-h:h);
        float warp=.006*(grain(vec3(radial*36.,z*3.))-.5);
        float x=q.x+warp+.016*z;
        vec3 refl=cards(reflect(vec3(0,C,S),vec3(radial,0.)));
        float softbox=bell(x+.64,.115)+.6*bell(x-.82,.071);
        float strip=bell(x+.754,.008)+.38*bell(x+.726,.012)+bell(x-.74,.009);
        float foot=bell(z+.175,.016);
        float transmitted=bell(z-.025,.021);
        float wet=1.-smoothstep(.012,.033,z);
        vec3 wall=mix(vec3(.014,.032,.043),vec3(.077,.11,.134),wet);
        wall*=.32+.46*h-.18*q.x;
        wall+=vec3(.078,.099,.11)*wet*(1.-foot);
        wall+=vec3(.19,.25,.28)*transmitted*(.34+softbox);
        wall*=.2+.8*smoothstep(-.19,-.158,z);
        wall+=vec3(.22,.35,.38)*bell(z+.193,.007)*(.18+refl);
        wall+=refl*(.048+.46*pow(1.-h,4.));
        wall+=vec3(.59,.78,.91)*(.27*softbox+.51*strip)*(.63+z*2.1+foot);
        wall+=vec3(.29,.52,.63)*bell(z+.151,.004)*(.12+softbox+strip);
        wall*=.55+.45*softbox+.32*strip+.15*bell(z+.06,.04);
        wall+=vec3(.038,.049,.055)*bell(z+.138,.014);
        wall*=1.-.73*bell(z+.16,.008);
        wall+=vec3(.09,.15,.18)*bell(z-.055,.006);
        wall+=vec3(.2,.28,.36)*bell(z-.037,.003)*(.22+softbox);
        if(!nearSide)wall*=.57+.43*smoothstep(0.,.02,z);
        col=wall;
    }
    float a=(r-.979)/.021;
    if(abs(a)<1.){
        vec3 norm=vec3(normalize(top)*a,sqrt(1.-a*a));
        vec3 b=cards(reflect(vec3(0,C,-S),norm));
        float lit=.12+bell(q.x+.57,.32)+.62*bell(q.x-.79,.19);
        col=.34*b+vec3(.032,.078,.095)*(.7+.6*a)+lit*(.8*bell(a+.42,.14)+.43*bell(a-.72,.1));
    }
    // Project a collimated shaft into the same view as its footprint.
    vec2 v=q-vec2(entry.x,entry.y*S+.034);
    vec2 axis=normalize(vec2(-.46,1.));
    float d=abs(dot(v,vec2(axis.y,-axis.x)));
    col+=vec3(.49,.76,1.)*(.43*bell(d,.005)+.039*bell(d,.026)+.01*bell(d,.12))*
         smoothstep(0.,.065,dot(v,axis))*(uLightMode==1?0.:1.);
    return col;
}
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
vec3 render(vec2 coord){
    vec3 x=max(experiment((2.*coord-uResolution)/uResolution.y),vec3(0.));
    if(uLightMode==1)x=vec3(dot(x,vec3(.2126,.7152,.0722)));
    return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(1./2.2));
}
void main(){
    vec2 d=vec2(.24,.19);
    fragColor=vec4(.5*(render(gl_FragCoord.xy+d)+render(gl_FragCoord.xy-d)),1.);
}
