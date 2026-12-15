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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-33-aircraft-glory
// Unpolarized water-sphere phase density per steradian. See the volume notes.
const vec3 gloryPhase[151] = vec3[151](vec3(1.1522892e-01, 1.9263496e-02, 3.9638733e-02),
                                       vec3(1.1354396e-01, 1.8917053e-02, 3.8406458e-02),
                                       vec3(1.0863520e-01, 1.7976741e-02, 3.5100389e-02),
                                       vec3(1.0092616e-01, 1.6721860e-02, 3.0794391e-02),
                                       vec3(9.1074835e-02, 1.5561664e-02, 2.6973594e-02),
                                       vec3(7.9907251e-02, 1.4960689e-02, 2.5153789e-02),
                                       vec3(6.8334635e-02, 1.5352027e-02, 2.6482883e-02),
                                       vec3(5.7263050e-02, 1.7052879e-02, 3.1420063e-02),
                                       vec3(4.7505018e-02, 2.0196483e-02, 3.9570793e-02),
                                       vec3(3.9702421e-02, 2.4692002e-02, 4.9719819e-02),
                                       vec3(3.4268608e-02, 3.0219593e-02, 6.0058465e-02),
                                       vec3(3.1355516e-02, 3.6262329e-02, 6.8557318e-02),
                                       vec3(3.0848783e-02, 4.2170787e-02, 7.3401338e-02),
                                       vec3(3.2390821e-02, 4.7250917e-02, 7.3389494e-02),
                                       vec3(3.5428743e-02, 5.0862023e-02, 6.8208471e-02),
                                       vec3(3.9281461e-02, 5.2510001e-02, 5.8518217e-02),
                                       vec3(4.3218272e-02, 5.1921548e-02, 4.5829355e-02),
                                       vec3(4.6540175e-02, 4.9087891e-02, 3.2199187e-02),
                                       vec3(4.8655074e-02, 4.4271196e-02, 1.9813308e-02),
                                       vec3(4.9138893e-02, 3.7972453e-02, 1.0544767e-02),
                                       vec3(4.7776361e-02, 3.0865446e-02, 5.5866043e-03),
                                       vec3(4.4577624e-02, 2.3706548e-02, 5.2359658e-03),
                                       vec3(3.9769592e-02, 1.7233618e-02, 8.8731235e-03),
                                       vec3(3.3763759e-02, 1.2068816e-02, 1.5134790e-02),
                                       vec3(2.7104739e-02, 8.6394212e-03, 2.2238267e-02),
                                       vec3(2.0405818e-02, 7.1278534e-03, 2.8380870e-02),
                                       vec3(1.4279030e-02, 7.4575587e-03, 3.2124697e-02),
                                       vec3(9.2676620e-03, 9.3159815e-03, 3.2683085e-02),
                                       vec3(5.7885741e-03, 1.2210268e-02, 3.0049880e-02),
                                       vec3(4.0903674e-03, 1.5546573e-02, 2.4949924e-02),
                                       vec3(4.2314977e-03, 1.8720561e-02, 1.8630021e-02),
                                       vec3(6.0800430e-03, 2.1205340e-02, 1.2544656e-02),
                                       vec3(9.3343644e-03, 2.2623887e-02, 8.0121672e-03),
                                       vec3(1.3561587e-02, 2.2795756e-02, 5.9204789e-03),
                                       vec3(1.8248943e-02, 2.1752078e-02, 6.5467071e-03),
                                       vec3(2.2861766e-02, 1.9717902e-02, 9.5261277e-03),
                                       vec3(2.6901404e-02, 1.7065905e-02, 1.3970193e-02),
                                       vec3(2.9956625e-02, 1.4249732e-02, 1.8699106e-02),
                                       vec3(3.1743043e-02, 1.1728061e-02, 2.2529696e-02),
                                       vec3(3.2126709e-02, 9.8914684e-03, 2.4549358e-02),
                                       vec3(3.1129959e-02, 9.0032786e-03, 2.4313295e-02),
                                       vec3(2.8919701e-02, 9.1630021e-03, 2.1923105e-02),
                                       vec3(2.5780319e-02, 1.0297090e-02, 1.7974350e-02),
                                       vec3(2.2075038e-02, 1.2177316e-02, 1.3391886e-02),
                                       vec3(1.8200709e-02, 1.4462760e-02, 9.1970964e-03),
                                       vec3(1.4541524e-02, 1.6757837e-02, 6.2649519e-03),
                                       vec3(1.1426998e-02, 1.8676610e-02, 5.1284085e-03),
                                       vec3(9.0988047e-03, 1.9903017e-02, 5.8737045e-03),
                                       vec3(7.6898104e-03, 2.0237718e-02, 8.1465245e-03),
                                       vec3(7.2170322e-03, 1.9624744e-02, 1.1261814e-02),
                                       vec3(7.5885491e-03, 1.8154596e-02, 1.4385820e-02),
                                       vec3(8.6227459e-03, 1.6044313e-02, 1.6743332e-02),
                                       vec3(1.0076903e-02, 1.3598608e-02, 1.7799428e-02),
                                       vec3(1.1681198e-02, 1.1159045e-02, 1.7373601e-02),
                                       vec3(1.3173744e-02, 9.0497781e-03, 1.5662417e-02),
                                       vec3(1.4332416e-02, 7.5285771e-03, 1.3169908e-02),
                                       vec3(1.4999806e-02, 6.7506267e-03, 1.0567133e-02),
                                       vec3(1.5098685e-02, 6.7502285e-03, 8.5183462e-03),
                                       vec3(1.4636641e-02, 7.4424411e-03, 7.5174488e-03),
                                       vec3(1.3699913e-02, 8.6434243e-03, 7.7738694e-03),
                                       vec3(1.2437796e-02, 1.0105315e-02, 9.1732135e-03),
                                       vec3(1.1040027e-02, 1.1559331e-02, 1.1318752e-02),
                                       vec3(9.7103170e-03, 1.2759770e-02, 1.3639964e-02),
                                       vec3(8.6394920e-03, 1.3521788e-02, 1.5538724e-02),
                                       vec3(7.9815622e-03, 1.3747174e-02, 1.6535970e-02),
                                       vec3(7.8355262e-03, 1.3434581e-02, 1.6383232e-02),
                                       vec3(8.2348466e-03, 1.2673344e-02, 1.5113590e-02),
                                       vec3(9.1455007e-03, 1.1622767e-02, 1.3022456e-02),
                                       vec3(1.0472400e-02, 1.0481004e-02, 1.0586040e-02),
                                       vec3(1.2072962e-02, 9.4491989e-03, 8.3401164e-03),
                                       vec3(1.3775788e-02, 8.6970456e-03, 6.7502870e-03),
                                       vec3(1.5401905e-02, 8.3353899e-03, 6.1055000e-03),
                                       vec3(1.6785826e-02, 8.4000956e-03, 6.4594577e-03),
                                       vec3(1.7793882e-02, 8.8493164e-03, 7.6316961e-03),
                                       vec3(1.8337759e-02, 9.5740099e-03, 9.2650399e-03),
                                       vec3(1.8381866e-02, 1.0419335e-02, 1.0922568e-02),
                                       vec3(1.7944034e-02, 1.1212874e-02, 1.2198421e-02),
                                       vec3(1.7089898e-02, 1.1794671e-02, 1.2814680e-02),
                                       vec3(1.5922047e-02, 1.2043983e-02, 1.2681347e-02),
                                       vec3(1.4565672e-02, 1.1898418e-02, 1.1906647e-02),
                                       vec3(1.3152692e-02, 1.1362582e-02, 1.0757705e-02),
                                       vec3(1.1806461e-02, 1.0505219e-02, 9.5838868e-03),
                                       vec3(1.0628891e-02, 9.4457916e-03, 8.7236375e-03),
                                       vec3(9.6914081e-03, 8.3331474e-03, 8.4187541e-03),
                                       vec3(9.0305604e-03, 7.3201414e-03, 8.7569830e-03),
                                       vec3(8.6484182e-03, 6.5385698e-03, 9.6558424e-03),
                                       vec3(8.5172885e-03, 6.0785476e-03, 1.0889739e-02),
                                       vec3(8.5877154e-03, 5.9755444e-03, 1.2151626e-02),
                                       vec3(8.7983854e-03, 6.2068884e-03, 1.3132314e-02),
                                       vec3(9.0864068e-03, 6.6979061e-03, 1.3596953e-02),
                                       vec3(9.3964988e-03, 7.3362635e-03, 1.3439876e-02),
                                       vec3(9.6878915e-03, 7.9917869e-03, 1.2705229e-02),
                                       vec3(9.9381533e-03, 8.5382607e-03, 1.1569877e-02),
                                       vec3(1.0143658e-02, 8.8735363e-03, 1.0294581e-02),
                                       vec3(1.0316914e-02, 8.9347391e-03, 9.1570048e-03),
                                       vec3(1.0481422e-02, 8.7063255e-03, 8.3839606e-03),
                                       vec3(1.0665053e-02, 8.2200337e-03, 8.0996621e-03),
                                       vec3(1.0893102e-02, 7.5471629e-03, 8.3019514e-03),
                                       vec3(1.1182156e-02, 6.7848606e-03, 8.8709639e-03),
                                       vec3(1.1535740e-02, 6.0390098e-03, 9.6064275e-03),
                                       vec3(1.1942379e-02, 5.4067296e-03, 1.0282873e-02),
                                       vec3(1.2376326e-02, 4.9614124e-03, 1.0708120e-02),
                                       vec3(1.2800786e-02, 4.7426297e-03, 1.0770326e-02),
                                       vec3(1.3173067e-02, 4.7523022e-03, 1.0462455e-02),
                                       vec3(1.3450841e-02, 4.9573910e-03, 9.8791999e-03),
                                       vec3(1.3598512e-02, 5.2982564e-03, 9.1885188e-03),
                                       vec3(1.3592697e-02, 5.7009160e-03, 8.5861140e-03),
                                       vec3(1.3425999e-02, 6.0908698e-03, 8.2450479e-03),
                                       vec3(1.3108486e-02, 6.4060212e-03, 8.2732533e-03),
                                       vec3(1.2666669e-02, 6.6065184e-03, 8.6890886e-03),
                                       vec3(1.2140144e-02, 6.6799874e-03, 9.4200679e-03),
                                       vec3(1.1576405e-02, 6.6415104e-03, 1.0323866e-02),
                                       vec3(1.1024619e-02, 6.5286531e-03, 1.1225201e-02),
                                       vec3(1.0529281e-02, 6.3926895e-03, 1.1958611e-02),
                                       vec3(1.0124706e-02, 6.2877862e-03, 1.2406212e-02),
                                       vec3(9.8311431e-03, 6.2601793e-03, 1.2521411e-02),
                                       vec3(9.6530898e-03, 6.3392871e-03, 1.2333580e-02),
                                       vec3(9.5800082e-03, 6.5322729e-03, 1.1933753e-02),
                                       vec3(9.5893132e-03, 6.8229027e-03, 1.1446169e-02),
                                       vec3(9.6511353e-03, 7.1747482e-03, 1.0993784e-02),
                                       vec3(9.7341001e-03, 7.5380222e-03, 1.0666896e-02),
                                       vec3(9.8112052e-03, 7.8587183e-03, 1.0502693e-02),
                                       vec3(9.8648545e-03, 8.0883746e-03, 1.0480319e-02),
                                       vec3(9.8902308e-03, 8.1927252e-03, 1.0531775e-02),
                                       vec3(9.8964311e-03, 8.1577639e-03, 1.0564906e-02),
                                       vec3(9.9051266e-03, 7.9922355e-03, 1.0491812e-02),
                                       vec3(9.9468858e-03, 7.7262270e-03, 1.0254946e-02),
                                       vec3(1.0055663e-02, 7.4062088e-03, 9.8441642e-03),
                                       vec3(1.0262255e-02, 7.0874713e-03, 9.3006260e-03),
                                       vec3(1.0587716e-02, 6.8253140e-03, 8.7070172e-03),
                                       vec3(1.1037765e-02, 6.6664999e-03, 8.1671191e-03),
                                       vec3(1.1599117e-02, 6.6423874e-03, 7.7803134e-03),
                                       vec3(1.2238439e-02, 6.7648033e-03, 7.6176708e-03),
                                       vec3(1.2904244e-02, 7.0252160e-03, 7.7055669e-03),
                                       vec3(1.3531683e-02, 7.3971808e-03, 8.0206012e-03),
                                       vec3(1.4049707e-02, 7.8414803e-03, 8.4965811e-03),
                                       vec3(1.4389779e-02, 8.3129561e-03, 9.0412803e-03),
                                       vec3(1.4495000e-02, 8.7677943e-03, 9.5583702e-03),
                                       vec3(1.4328442e-02, 9.1700209e-03, 9.9688941e-03),
                                       vec3(1.3879507e-02, 9.4961684e-03, 1.0227098e-02),
                                       vec3(1.3167374e-02, 9.7374538e-03, 1.0327151e-02),
                                       vec3(1.2240904e-02, 9.8992815e-03, 1.0299784e-02),
                                       vec3(1.1174863e-02, 9.9983634e-03, 1.0200424e-02),
                                       vec3(1.0062771e-02, 1.0058153e-02, 1.0092453e-02),
                                       vec3(9.0071504e-03, 1.0103553e-02, 1.0030126e-02),
                                       vec3(8.1082931e-03, 1.0155912e-02, 1.0045473e-02),
                                       vec3(7.4529223e-03, 1.0229244e-02, 1.0142144e-02),
                                       vec3(7.1041345e-03, 1.0328282e-02, 1.0297158e-02),
                                       vec3(7.0939105e-03, 1.0448632e-02, 1.0469432e-02),
                                       vec3(7.4191706e-03, 1.0578869e-02, 1.0612288e-02),
                                       vec3(8.0419224e-03, 1.0704032e-02, 1.0686335e-02));

vec3 dropletPhase(float angle) {
    float index = angle * 10.;
    float i = clamp(index, 0., 150.);
    int k = min(int(i), 149);
    return mix(gloryPhase[k], gloryPhase[k + 1], i - float(k));
}
uniform int uCamMode, uLightMode;
uniform float uLoop;
mat2 rotation(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
// Periodic along the flight path. Each octave has an integral number of cells.
float field(vec2 p,float period){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    vec2 y=mod(i.y+vec2(0,1),period);
    return mix(mix(lattice(vec3(i.x,y.x,8)),lattice(vec3(i.x+1.,y.x,8)),f.x),
               mix(lattice(vec3(i.x,y.y,8)),lattice(vec3(i.x+1.,y.y,8)),f.x),f.y);
}
// Periodic oblique basis. Translation by one flight length shifts
// both lattice indices by whole multiples of the same period.
float oblique(vec2 p,float n,vec2 axis){
    vec2 v=mat2(axis.x,axis.y,-axis.y,axis.x)*p*n;
    vec2 i=floor(v),f=fract(v);
    f=f*f*(3.-2.*f);
    float a=lattice(vec3(mod(i,n),2));
    float b=lattice(vec3(mod(i+vec2(1,0),n),2));
    float c=lattice(vec3(mod(i+vec2(0,1),n),2));
    float d=lattice(vec3(mod(i+1.,n),2));
    return mix(mix(a,b,f.x),mix(c,d,f.x),f.y);
}
vec2 eddy(vec2 p,float n){
    return vec2(field(p*n+4.5,n),field(p*n-8.3,n))-.5;
}
// Smooth envelope of overlapping convective heads with unequal buoyancy.
float domes(vec2 p,float n){
    vec2 g=floor(p*n), f=fract(p*n);
    float sum=0.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 k=vec2(i,j), cell=g+k;
        cell.y=mod(cell.y,n);
        vec2 site=vec2(lattice(vec3(cell,9)),lattice(vec3(cell,12)));
        vec2 r=f-k-.1-.8*site;
        sum+=exp(5.*lattice(vec3(cell,5))-12.*dot(r,r));
    }
    return log(max(sum,.0001))*.1;
}
float cloud(vec2 p){
    vec2 w=p+.055*eddy(p,6.);
    w+=.017*eddy(w,19.);
    w+=.006*eddy(w,53.);
    float h=.52+.38*field(w*5.+3.4,5.);
    h+=.33*domes(w,7.)+.19*domes(w,17.)+.085*domes(w,43.);
    float n=35.,amp=.044;
    for(int i=0;i<4;i++){
        float b=oblique(w,n,(i%2==0)?vec2(2,1):vec2(1,-3));
        h+=amp*(b-.86);
        amp*=.57;
        n=1.+2.*n;
    }
    return h;
}
// Planform in metres, positive y forward.
float aircraft(vec2 p){
    p.x=abs(p.x);
    float fuselage=length(vec2(p.x,max(0.,p.y-14.)*.45))-2.04;
    fuselage=max(fuselage,max(-19.-p.y,p.x-2.04+.19*max(0.,-p.y-9.)));
    float wing=max(p.x-18.,abs(p.y+.40*p.x-.9)-(3.85-.17*p.x));
    float tail=max(p.x-6.9,abs(p.y+14.4+.47*p.x)-(1.95-.17*p.x));
    float engine=length(vec2(p.x-5.8,max(0.,abs(p.y-1.55)-.95)))-1.23;
    return min(min(fuselage,wing),min(tail,engine));
}
vec3 experiment(vec2 uv){
    float t=fract(uTime/3.);
    float a=2.*pi*t;
    vec2 q=uv*(uCamMode==1?.46:1.)-vec2(.085*sin(a),.045*cos(a));
    vec2 slope=.157*q;
    vec2 track=rotation(.59+.045*sin(a))*slope;
    vec2 p=track*1.54+vec2(3.17,t+.32);
    float h=cloud(p);
    float d=475.-60.*(field(p*5.+3.4,5.)-.5);
    vec2 sun=normalize(uLightMode==3?vec2(.5,-1.):vec2(-.58,.82));
    float horizon=cloud(p+(uLightMode==2?.086:.042)*sun)-h;
    float mid=cloud(p+.012*sun)-h;
    float fine=cloud(p+.003*sun)-h;
    float occ=max(horizon-.08,max(mid-.035,fine-.01));
    float light=smoothstep(.17,1.07,h-.55*occ-.35*mid-.24*fine);
    float depth=mix(.53,1.,smoothstep(.20,.63,h));
    vec3 phase=vec3(0.);
    for(int j=0;j<5;j++)phase+=.2*dropletPhase(degrees(diskSampleAngle(slope,j,.00465)));
    float ang=degrees(scatteringAngle(slope));
    phase=mix(phase,vec3(.011),smoothstep(2.8,7.4,ang));
    vec2 pos=track*d;
    float shadow=0.;
    if(length(pos)<27.){
        for(int i=0;i<32;i++){
            float phi=float(i)*2.399963;
            vec2 s=vec2(cos(phi),sin(phi))*sqrt((float(i)+.5)/32.);
            shadow+=(1.-smoothstep(-1.2,1.2,aircraft(pos+s*.00465*d)))/32.;
        }
    }
    vec3 ambient=mix(vec3(.031,.068,.139),vec3(.077,.115,.18),light);
    vec3 direct=vec3(1.,.925,.81)*(.18+3.48*light*light*light);
    vec3 glory=(phase-.011)*22.*(1.-.32*light);
    vec3 col=ambient+direct*(.40+glory)*(1.-.97*shadow);
    col=mix(vec3(.065,.11,.172)*(.7+.55*field(p*13.,13.)),col,depth);
    if(uLightMode==2)col*=vec3(1.25,.81,.61)*(.68+.6*light);
    if(uLightMode==3)col=col*.51+vec3(.09,.135,.21)*(1.-light);
    return col;
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-experiment-render
// Scene output is linear radiance. Apply the same exposure curve across studies.
out vec4 fragColor;
void main() {
    vec2 uv = (2. * gl_FragCoord.xy - uResolution) / uResolution.y;
    vec3 L = max(experiment(uv), vec3(0.));
    if(uLightMode==1)L=vec3(dot(L,vec3(.2126,.7152,.0722)));
    fragColor = vec4(pow(L / (1. + L), vec3(1. / 2.2)), 1.);
}
