#version 300 es
// float sdSegment(vec2 p, vec2 a, vec2 b) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf2d/fn-104-sdSegment
precision highp float;
precision highp int;
precision mediump sampler3D;
uniform vec3 iResolution;
uniform float iTime;
uniform float iTimeDelta;
uniform float iFrameRate;
uniform int iFrame;
uniform vec4 iMouse;
uniform vec4 iDate;
uniform float iChannelTime[4];
uniform vec3 iChannelResolution[4];
uniform highp sampler2D iChannel0;
uniform highp sampler2D iChannel1;
uniform highp sampler2D iChannel2;
uniform highp sampler2D iChannel3;
out vec4 st_FragColor;


// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: hash ----
// PCG-style 1D integer hash.
uint pcgHash(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}
// 3D integer hash, three decorrelated outputs.
uvec3 pcg3d(uvec3 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return v;
}
// Map a uint to [0,1) using the top 24 bits, so the result can never round up to 1.0.
float uintToUnit(uint h) { return float(h >> 8u) * (1.0 / 16777216.0); }
vec2 uintToUnit(uvec2 h) { return vec2(h >> 8u) * (1.0 / 16777216.0); }
vec3 uintToUnit(uvec3 h) { return vec3(h >> 8u) * (1.0 / 16777216.0); }
vec4 uintToUnit(uvec4 h) { return vec4(h >> 8u) * (1.0 / 16777216.0); }
// Random float in [0,1) for an integer-valued 2D input.
float hash12(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p)));
    return uintToUnit(pcgHash(q.x + pcgHash(q.y)));
}
// Random float in [0,1) for an integer-valued 3D input.
float hash13(vec3 p) {
    uvec3 q = uvec3(ivec3(floor(p)));
    return uintToUnit(pcgHash(q.x + pcgHash(q.y + pcgHash(q.z))));
}
// Random vec2 in [0,1)^2 for an integer-valued 2D input.
vec2 hash22(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x2545u))).xy;
}
// Random vec3 in [0,1)^3 for an integer-valued 2D input.
vec3 hash32(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x9E37u)));
}

// ---- shader-skills library: noise ----
// Quintic fade 6t^5 - 15t^4 + 10t^3: C2-continuous interpolation weights for lattice noise.
vec2 quinticFade(vec2 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
vec3 quinticFade(vec3 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
// Derivative of quinticFade: 30 t^2 (t - 1)^2.
vec2 quinticFadeDeriv(vec2 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
vec3 quinticFadeDeriv(vec3 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
// 2D value noise with analytic derivatives. Returns vec3(value, d/dx, d/dy).
vec3 valueNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = quinticFade(f), du = quinticFadeDeriv(f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    float k1 = b - a, k2 = c - a, k3 = a - b - c + d;
    return vec3(a + k1 * u.x + k2 * u.y + k3 * u.x * u.y,
                du * vec2(k1 + k3 * u.y, k2 + k3 * u.x));
}
// 2D value noise.
float valueNoise(vec2 p) { return valueNoiseD(p).x; }
// 3D value noise.
float valueNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f);
    return mix(mix(mix(hash13(i + vec3(0, 0, 0)), hash13(i + vec3(1, 0, 0)), u.x),
                   mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), u.x), u.y),
               mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), u.x),
                   mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), u.x), u.y), u.z);
}

// ---- shader-skills library: sdf3d ----
// Axis-aligned box with half-extents b.
float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

// ---- shader-skills library: sdf2d ----
// Axis-aligned rectangle with half-extents b.
float sdBox(vec2 p, vec2 b) {
    vec2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}
// Unsigned distance to segment a-b. Subtract a width to get a stroke.
float sdSegment(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// AgX: log encoding plus a sigmoid inside an inset/outset gamut. Mid-grey 0.18 maps to about 0.5 display. Minimal implementation after Troy Sobotka's AgX and Benjamin Wrensch's polynomial fit (both MIT).
vec3 tonemapAgX(vec3 c) {
    const mat3 inset = mat3(0.842479062253094, 0.0423282422610123, 0.0423756549057051,
                            0.0784335999999992, 0.878468636469772, 0.0784336,
                            0.0792237451477643, 0.0791661274605434, 0.879142973793104);
    const mat3 outset = mat3(1.19687900512017, -0.0528968517574562, -0.0529716355144438,
                             -0.0980208811401368, 1.15190312990417, -0.0980434501171241,
                             -0.0990297440797205, -0.0989611768448433, 1.15107367264116);
    const float minEv = -12.47393, maxEv = 4.026069;
    c = inset * max(c, 0.0);
    c = clamp((log2(max(c, 1e-10)) - minEv) / (maxEv - minEv), 0.0, 1.0);
    vec3 x2 = c * c, x4 = x2 * x2;
    c = 15.5 * x4 * x2 - 40.14 * x4 * c + 31.96 * x4 - 6.868 * x2 * c + 0.4298 * x2 + 0.1191 * c - 0.00232;
    c = outset * c;
    return pow(max(c, 0.0), vec3(2.2));
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// EMBER • thermal expansion in a vintage pilot lamp
// @render time=1.05
const float span=350.;
const float turns=12.;
const float gauge=6.4;
const float drop=21.;
const vec3 amber=vec3(1.,.217,.025);
const vec3 sky=vec3(.42,.73,1.);
float bell(float x){return exp(-x*x);}
float cover(float d,float px){return 1.-smoothstep(-.68*px,.68*px,d);}
float axisY(float x,float sag){
    float s=x/span;
    return 55.-(66.+drop*sag)*(1.-s*s)+4.*sin(s*3.141593);
}
// The wire straightens into each ferrule. The view foreshortens its depth.
vec3 wind(float u,float sag){
    float a=6.2831853*u+3.14159265+.12*sin(u*2.32);
    float x=span*(2.*u/turns-1.);
    float r=(54.+1.6*sin(3.1*u)+sag)*smoothstep(.28,1.42,min(u,turns-u));
    return vec3(x+.46*r*sin(a),axisY(x,sag)+r*cos(a),r*sin(a));
}
vec3 room(vec2 p,float heat){
    float rim=length((p-vec2(40.,-172.))*vec2(.85,1.))-465.;
    vec3 c=sky*(.003+.045*bell((p.x+360.+.36*p.y)/133.)+
        .057*bell(rim/19.)+.04*bell((rim+28.)/6.));
    c+=amber*(.014+heat*.041)*bell((rim+45.)/50.);
    for(int j=0;j<24;j++){
        vec3 h=hash32(vec2(43.,float(j)));
        vec2 center=(h.xy-.5)*vec2(1150.,740.);
        float radius=12.+64.*h.z;
        float d=length((p-center)*vec2(1.14,1.))-radius;
        c+=mix(sky,amber,step(.54,h.x))*(.006+.053*h.z*h.z)*
           (cover(d,26.)+.35*bell(d/8.))*smoothstep(35.,240.,abs(center.y));
    }
    return c;
}
// Drawn nickel leads and swaged end sleeves. Keep machining marks in local coordinates.
vec3 mount(vec3 c,vec2 p,float heat,float px){
    float side=sign(p.x);
    vec2 q=vec2(abs(p.x)-span,p.y-55.);
    vec2 v=normalize(vec2(.31+.03*side,1.));
    vec2 uv=vec2(dot(q,vec2(v.y,-v.x)),dot(q,v));
    float d=sdSegment(q,-540.*v,vec2(0.))-14.;
    float grain=valueNoise(uv*vec2(1.3,.032)+side*11.);
    float oxide=valueNoise(uv*.11);
    float h=uv.x/14.+.064*(grain-.5)+.04*(oxide-.5);
    float shine=.06+.72*bell((h-.63)*7.)+1.9*bell((h-.74)*34.)+.32*bell((h+.87)*18.);
    float bounce=heat*(.1+2.8*bell((h+.46)*7.))*bell((uv.y+95.)/179.);
    vec3 rod=(sky*shine*(.4+.45*oxide)+amber*bounce)*(.72+.55*grain);
    rod*=.16+.84*smoothstep(17.,39.,-uv.y);
    c=mix(c,rod,cover(d,px));
    vec2 f=q+vec2(5.,0.);
    float lip=abs(f.x)-20.;
    float groove=bell((abs(f.x)-14.)/1.7);
    float wall=18.-2.*groove;
    float edge=sdBox(f,vec2(20.,wall-4.))-4.;
    float grit=valueNoise((f+side*92.)*.58);
    float wear=valueNoise(f*.18+side*8.);
    float n=f.y/wall+.1*(grit-.5)+.12*(wear-.5);
    float bevel=smoothstep(-1.,4.,lip);
    float key=.04+.65*bell((n-.55)*5.)+2.*bell((n-.72)*19.)+.23*bell((n+.91)*16.);
    vec3 sleeve=(sky*key+amber*(.12+heat*1.7)*(.08+bell((n+.32)*6.)))*
        (.36+.52*grit+.37*wear)*(1.-.69*groove);
    sleeve=mix(sleeve,(f.x<0.?amber*(.16+heat):sky*.06)*(.55+grit),bevel);
    sleeve+=sky*bell((edge+1.3)*1.4)*(.22+.6*grit);
    c=mix(c,sleeve,cover(edge,px));
    return c;
}
// Two depth layers prevent one turn from cutting through the next.
// Each vec4 stores nearest projected distance, curve parameter, depth and signed offset.
vec3 tungsten(vec3 c,vec4 hit,float heat,float px){
    float u=hit.y;
    float ends=min(u,turns-u);
    float k=heat*smoothstep(.32,2.65,ends)*(.96+.04*sin(4.5*u));
    float rough=valueNoise(vec2(116.*u,hit.w*.48));
    float n=hit.w/gauge+.065*(rough-.5);
    float z=hit.z/56.;
    float diffuse=.04+.48*bell((n-.51)*6.)+1.25*bell((n-.72)*18.)+.23*bell((n+.85)*11.);
    vec3 metal=mix(sky,vec3(.91,.65,.43),.49)*diffuse*(.45+.67*rough);
    vec3 hot=vec3(1.,.036+.37*k*k,.003+.11*k*k)*k*k*(6.4+4.8*z);
    vec3 wire=metal*(1.-.72*k)+hot*(1.18-.64*n*n)*(.93+.13*rough);
    return mix(c,wire,cover(hit.x-gauge,px+1.65*max(0.,-z)));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float px=540./iResolution.y;
    vec2 screen=(fragCoord-.5*iResolution.xy)*px;
    vec2 p=mat2(.97014,-.24254,.24254,.97014)*screen;
    float t=6.2831853*fract(iTime/3.);
    float heat=.54-.46*cos(t+.23*sin(t));
    float sag=.5-.5*cos(t-.42);
    vec3 c=mount(room(screen,heat),p,heat,px);
    float v=clamp(.5*(1.+p.x/span)*turns,0.,turns);
    vec4 back=vec4(1000.,0.,0.,0.),front=back;
    float glow=0.;
    if(abs(p.y)<161. && abs(p.x)<410.){
        int start=int(floor(v*40.))-54;
        vec3 a=wind(float(start)/40.,sag);
        for(int i=1;i<=108;i++){
            float u=float(start+i)/40.;
            vec3 b=wind(u,sag);
            if(u>0. && u<=turns){
                float d=sdSegment(p,a.xy,b.xy);
                vec2 ab=b.xy-a.xy;
                float h=clamp(dot(p-a.xy,ab)/max(dot(ab,ab),1e-7),0.,1.);
                float z=mix(a.z,b.z,h);
                float along=u+(h-1.)/40.;
                float s=sign(dot(p-a.xy,vec2(-ab.y,ab.x)));
                vec4 hit=vec4(d,along,z,d*s);
                if(z<0.){if(d<back.x)back=hit;}
                else if(d<front.x)front=hit;
                glow+=bell(d/17.)*length(ab)*smoothstep(.4,2.5,min(along,turns-along));
            }
            a=b;
        }
    }
    c*=1.-.75*bell(min(front.x,back.x)/12.);
    // Where a continuous bend straddles the layer boundary use only its
    // closest point. Otherwise the artificial half-turn cap prints a ring.
    if(abs(front.y-back.y)<.24 && min(front.x,back.x)<16.){
        if(back.x<front.x)front=back;
        back.x=1000.;
    }
    c=tungsten(c,back,heat,px);
    c=tungsten(c,front,heat,px);
    // A pressed band captures the cold tail inside the terminal.
    vec2 f=vec2(abs(p.x)-span+4.,p.y-55.);
    float strap=sdBox(f,vec2(6.,12.))-3.;
    float fleck=valueNoise(f*.62+sign(p.x)*17.);
    float ridge=(f.y+1.1*(fleck-.5))/15.;
    float fillet=bell((strap+1.1)/.82);
    vec3 clip=sky*(.025+.63*bell((ridge-.43)*4.)+1.5*bell((ridge-.62)*14.)+
              .22*bell((ridge+.86)*12.)+.42*fillet);
    clip+=amber*(.09+.53*heat)*bell((ridge+.29)*4.);
    clip*=(.46+.76*fleck)*(1.-.77*smoothstep(6.,9.,abs(f.x)));
    c*=1.-.84*cover(strap-2.,4.);
    c=mix(c,clip,cover(strap,px));
    float halo=bell((p.y-axisY(p.x,sag))/104.)*bell(pow(abs(p.x)/299.,4.));
    c+=amber*heat*heat*(.009*glow+.24*halo);
    // Soft virtual image in the far wall of the lamp envelope.
    vec2 g=p-vec2(7.,-171.);
    float echo=bell((g.y-axisY(g.x,sag)*.43)/31.)*bell(g.x/219.);
    c+=amber*heat*heat*echo*(.023+.039*bell(sin(g.x*.073+.6)*1.5));
    c*=1.-.34*dot(screen/580.,screen/580.);
    fragColor=vec4(linearToSrgb(tonemapAgX(c))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
