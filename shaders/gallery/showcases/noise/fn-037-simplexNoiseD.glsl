#version 300 es
// vec3 simplexNoiseD(vec2 p, float rotation) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-037-simplexNoiseD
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
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;
// 2D rotation matrix. `rot2(a) * v` rotates v counter-clockwise by a radians. (cos, sin) is renormalized because GLSL ES leaves trig precision undefined: on SwiftShader and some mobile GPUs a raw cos/sin pair is far enough from unit length that rotations stop preserving distances.
mat2 rot2(float a) {
    vec2 cs = normalize(vec2(cos(a), sin(a)));
    return mat2(cs.x, cs.y, -cs.y, cs.x);
}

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
// Random vec2 in [0,1)^2 for an integer-valued 2D input.
vec2 hash22(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x2545u))).xy;
}

// ---- shader-skills library: noise ----
// Unit gradient for a 2D lattice point.
vec2 latticeGradient(vec2 cell) {
    float a = TAU * hash12(cell);
    return vec2(cos(a), sin(a));
}
// 2D simplex noise with analytic gradient. Returns vec3(value, d/dx, d/dy). Sums three radial kernels (0.5 - r^2)^4 on a triangular lattice instead of blending four square-cell corners, so it has fewer axis-aligned artifacts than gradientNoise. rotation (radians) spins every lattice gradient: animating it gives flow noise that churns in place instead of sliding (Perlin and Neyret 2001). Scaled so |value| <= 1 exactly.
vec3 simplexNoiseD(vec2 p, float rotation) {
    const float SKEW = 0.36602540378;     // (sqrt(3) - 1) / 2: square lattice -> triangle lattice
    const float UNSKEW = 0.21132486541;   // (3 - sqrt(3)) / 6
    vec2 cell = floor(p + (p.x + p.y) * SKEW);
    vec2 d0 = p - cell + (cell.x + cell.y) * UNSKEW;
    vec2 o = (d0.x > d0.y) ? vec2(1.0, 0.0) : vec2(0.0, 1.0);   // which of the cell's two triangles holds p
    vec2 corners[3] = vec2[3](cell, cell + o, cell + 1.0);
    vec2 offsets[3] = vec2[3](d0, d0 - o + UNSKEW, d0 - 1.0 + 2.0 * UNSKEW);
    mat2 spin = rot2(rotation);
    vec3 sum = vec3(0.0);
    for (int k = 0; k < 3; k++) {
        vec2 d = offsets[k];
        float t = max(0.5 - dot(d, d), 0.0);
        vec2 g = spin * latticeGradient(corners[k]);
        float gd = dot(g, d);
        float t3 = t * t * t;
        // value t^4 (g.d); gradient t^4 g - 8 t^3 (g.d) d
        sum += vec3(t3 * t * gd, t3 * t * g - 8.0 * t3 * gd * d);
    }
    return 99.2 * sum;   // 1 / max over the simplex of sum t^4 |d|
}
vec3 simplexNoiseD(vec2 p) { return simplexNoiseD(p, 0.0); }
// 2D simplex noise.
float simplexNoise(vec2 p) { return simplexNoiseD(p, 0.0).x; }

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// AgX with the "punchy" look (more contrast and saturation) for stylized art.
vec3 tonemapAgXPunchy(vec3 c) {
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
    c = pow(max(c, 0.0), vec3(1.35));
    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = luma + 1.4 * (c - luma);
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
// Surface tension | Gerris at dusk
// @render time=0.5
const float angle=.29;
const float elevation=.68;
// Orthographic camera and nearest hit, shared by primary and mirror rays.
// A point at depth t is origin - t * ray.
vec2 aperture;
vec3 V,ray,origin,normal;
float depth,phase,bodyZ;
vec3 pigment;

float material;
vec3 local;
const vec3 sun=vec3(.12,.832,.54);
const float flow=.015;
vec2 nearest(vec2 p,vec2 a,vec2 b){
    vec2 ab=b-a;
    return p-a-ab*clamp(dot(p-a,ab)/dot(ab,ab),0.,1.);
}
void limb(vec3 a,vec3 b,float r,float endR){
    vec3 d=b-a, q=origin-a;
    vec3 e=d-ray*dot(d,ray);
    float t=clamp(dot(q,e)/max(1e-9,dot(e,e)),0.,1.);
    vec3 u=q-d*t;
    float h=dot(u,ray);
    vec3 w=u-h*ray;
    float radius=mix(r,endR,t);
    float disc=radius*radius-dot(w,w);
    if(disc>0. && h+sqrt(disc)>depth){
        depth=h+sqrt(disc);
        // Rotate the cross-section normal into the plane perpendicular to the leg.
        vec3 side=normalize(cross(d,ray)+vec3(1e-8,0,0));
        vec3 front=normalize(cross(side,d));
        normal=normalize(w+front*sqrt(disc));
        material=0.;
        local=vec3(t,radius,0.);
        pigment=mix(vec3(.022,.009,.004),vec3(.32,.12,.035),smoothstep(.55,.99,t));
    }
}
void shell(vec3 c,vec3 size,vec3 dye,float id){
    vec3 q=(origin-c)/size, d=ray/size;
    float a=dot(d,d),b=dot(q,d),k=b*b-a*(dot(q,q)-1.);
    if(k>0.){
        float t=(b+sqrt(k))/a;
        if(t>depth){
            depth=t;
            normal=normalize((q-d*t)/size);
            pigment=dye;
            local=q-d*t;
            material=id;
        }
    }
}
// Slowly sculling middle legs. Sample the same wave at each tarsus.
// Each yz multiplier includes amplitude times input frequency.
vec3 wave(vec2 p){
    vec3 a=simplexNoiseD(p*.87+3.7,phase);
    vec3 b=simplexNoiseD(p*2.28+7.,-phase);
    vec3 c=simplexNoiseD(p*5.8,2.*phase);
    return flow*(a*vec3(1.,.87,.87)+b*vec3(.18,.4104,.4104)+c*vec3(.024,.1392,.1392));
}
vec3 feet[6];
vec2 skate(int i,float s){
    return vec2(i==0?.075:-.165,s*.06);
}
void setupFeet(){
    for(int j=0;j<2;j++){
        float s=float(j)*2.-1.;
        for(int i=0;i<3;i++){
            float stroke=sin(phase+s*.2);
            vec2 f=i==0?vec2(.68,.48):i==1?vec2(.09+.109*stroke,1.12):vec2(-1.06,.76);
            f.y*=s;
            feet[3*j+i]=vec3(f,wave(f).x-.035);
        }
    }
}
void insect(){
    depth=-5.;
    vec3 z=vec3(0,0,bodyZ);
    for(int j=0;j<2;j++){
        float s=float(j)*2.-1.;
        for(int i=0;i<3;i++){
            vec3 a=z+vec3(i==0?.26:i==1?.05:-.07,s*.064,0);
            vec3 f=feet[3*j+i];
            vec3 b=mix(a,f,.43)+vec3(i==1?.18:.06,0,.19);
            vec3 h=mix(b,f,.55)+vec3(.008,0,.013);
            limb(a,b,.023,.012);
            shell(b,vec3(.016),vec3(.064,.023,.007),1.);
            limb(b,h,.012,.009);
            limb(h,f,.009,.005);
            limb(f,f+vec3(skate(i,s),.009),.007,.002);
            shell(a+vec3(0,s*.033,0),vec3(.045,.03,.037),vec3(.15,.06,.011),1.);
        }
        vec3 e=z+vec3(.57,s*.12,.075);
        limb(z+vec3(.39,s*.04,.01),e,.009,.005);
        vec3 m=e+vec3(.114,s*(.052+.028*sin(phase)),.024);
        limb(e,m,.006,.004);
        limb(m,m+vec3(.1,s*(.071+.034*sin(phase+.64)),-.043),.004,.0018);
        shell(z+vec3(.365,s*.078,.054),vec3(.055,.048,.054),vec3(.009,.012,.012),2.);
        // Paired folded forewings
        shell(z+vec3(-.234,s*.042,.049),vec3(.357,.048,.057),vec3(.06,.032,.009),3.);
    }
    for(int i=0;i<8;i++){
        float f=float(i)/7.;
        float w=.096-.05*f*f;
        shell(z+vec3(-.087-.068*float(i),0,-.013),vec3(.069,w,w*.8),vec3(.071,.033,.009),4.);
    }
    shell(z+vec3(.125,0,.016),vec3(.193,.12,.116),vec3(.033,.017,.008),5.);
    shell(z+vec3(.362,0,.023),vec3(.097,.087,.093),vec3(.021,.016,.006),6.);
}
vec3 sky(vec3 r,vec2 field){
    vec2 q=r.xy+.132*field;
    float k=length((q-sun.xy)*vec2(1.,1.4));
    float canopy=smoothstep(.18,.82,r.z+.16*field.y+.14*sin(q.x*14.+q.y*8.));
    vec3 col=mix(vec3(.014,.065,.075),vec3(.43,1.14,1.72),canopy);
    return col+vec3(10.,3.9,.72)*exp(-33.*k*k)+vec3(160,81,26)*exp(-510.*k*k);
}
// A depressed strip with a decaying capillary train around each foot.
vec3 surface(vec2 p){
    vec3 field=wave(p);
    for(int j=0;j<2;j++)for(int i=0;i<3;i++){
        vec2 f=feet[j*3+i].xy;
        vec2 axis=skate(i,float(j)*2.-1.);
        vec2 u=p-f-.42*axis;
        vec2 along=axis*dot(u,axis)/dot(axis,axis);
        vec2 g=u-.51*along;
        float r=sqrt(dot(u,u)+.00004);
        float h=-.042*exp(-86.*dot(u,g));
        float w=(49.+float(i)*3.)*r-2.*phase+float(j)+float(i)*2.1;
        float amp=.00118*exp(-3.6*r)*(i==1?1.34:.75);
        field+=vec3(h+amp*sin(w),-172.*h*g+amp*((49.+float(i)*3.)*cos(w)-3.6*sin(w))*u/r);
    }
    return field;
}
vec3 pond(vec2 base){
    // Solve for the displaced surface along the viewing ray.
    vec2 p=base;
    for(int i=0;i<5;i++) p=base+V.xy/V.z*surface(p).x;
    vec3 f=surface(p);

    vec3 n=normalize(vec3(-f.yz,1));
    vec3 reflection=reflect(-V,n);
    float fr=.022+.978*pow(1.-clamp(dot(V,n),0.,1.),5.);
    ray=normalize(vec3(reflection.xy+.029*aperture,-max(.15,reflection.z)));
    origin=vec3(p,f.x);
    insect();
    vec3 env=depth>.001?vec3(.044,.077,.09):sky(reflection,rot2(angle)*p);
    vec2 u=nearest(p+sun.xy*bodyZ/sun.z,vec2(-.48,0),vec2(.34,0));
    float shade=1.-.84*exp(-34.*dot(u,u));
    vec3 col=vec3(.002,.026,.031)*shade+fr*env*1.6;
    // Flecks of pollen floating on the surface
    vec2 q=(p+.007*vec2(cos(phase),sin(phase)))*12.;
    vec2 seed=hash22(floor(q));
    float d=length(fract(q)-.13-.74*seed);
    col+=vec3(1.,.63,.18)*smoothstep(.64,1.,seed.x)*(1.-smoothstep(.008,.052,d));
    return col;
}
vec3 cuticle(){
    vec3 pos=origin-depth*ray;
    vec3 n=normal;
    vec2 uv=vec2(pos.x,pos.y+(pos.z-bodyZ)*.53);
    float grain=hash12(floor(uv*460.));
    float silk=simplexNoise(uv*vec2(43,206));
    float rough=.051;
    float trim=0.;
    if(material==3.){
        float seam=abs(local.y+.056*silk);
        float vein=abs(sin(17.*local.y+3.*local.x+sin(local.x*6.)+.19*silk));
        trim=.43*smoothstep(.64,.94,seam)+.13*(1.-smoothstep(.0,.34,vein));
        pigment*=.68+.52*silk;
        n.y+=.083*sin(34.*local.y+6.*local.x);
    }
    if(material==4.) trim=.7*smoothstep(.45,.8,local.x);
    if(material>=5.){
        float a=abs(local.y)+.035*silk;
        trim=smoothstep(.58,.66,a)*(1.-smoothstep(.76,.84,a));
        trim+=.33*(1.-smoothstep(.02,.08,a));
        n.x+=.16*smoothstep(.86,1.,cos(local.x*7.5));
    }
    if(material==0.){
        pigment*=.42+.66*grain;
        trim=.31*smoothstep(.89,.94,local.x);
    }
    if(material==2.){
        rough=.006;
        pigment*=.45+.35*grain;
    }
    pigment=mix(pigment,vec3(.73,.41,.105)*(.78+.41*silk),trim);
    n=normalize(n+rough*vec3(silk,grain-.5,.0));
    vec3 R=reflect(-V,n);
    float edge=pow(1.-clamp(dot(n,V),0.,1.),3.);
    float key=max(0.,dot(n,sun));
    vec3 softbox=normalize(vec3(-.48,-.38,.8));
    vec3 lit=pigment*(vec3(.26,.34,.41)+vec3(3.9,2.,.7)*key+max(dot(n,softbox),0.));
    if(material==0.){
        lit*=.49;
        edge*=.62;
    }
    lit+=vec3(.35,.68,.99)*(.05+.27*edge)*smoothstep(.15,.91,R.z);
    lit+=vec3(.9,1.,1.1)*(.24+edge)*exp(22.*(dot(R,softbox)-1.));
    lit+=vec3(8.,4.2,1.5)*(.62+edge)*exp(65.*(dot(R,sun)-1.));
    lit+=vec3(1.8,.91,.34)*edge*key*(.45+grain);
    // Occlusion at leg roots and beneath the ridges of the folded wings.
    float root=length(vec2(pos.x-.08,pos.y*1.65));
    float ao=mix(.37,1.,smoothstep(-.05,.065,pos.z-bodyZ));
    if(material==0. || material==1.) ao=mix(.4,1.,smoothstep(.16,.32,root));
    if(material==4.) ao*=.46+.54*smoothstep(-.8,.32,local.x);
    return lit*ao;
}
void setupCamera(){
    phase=TAU*fract(iTime/3.);
    bodyZ=.165+.014*sin(phase);
    V=vec3(rot2(-angle)*vec2(0,-cos(elevation)),sin(elevation));
    setupFeet();
}
vec3 scene(vec2 uv){
    vec2 p=rot2(-angle)*((uv-vec2(.105,-.024))/vec2(1.,V.z));
    vec3 col=pond(p);
    origin=vec3(p,0);
    ray=-V;
    insect();
    if(depth> -4.) col=cuticle();
    return col*exp(-.22*dot(uv,uv));
}
void mainImage(out vec4 fragColor, in vec2 fragCoord){
    setupCamera();
    vec3 sum=vec3(0);
    for(int i=0;i<9;i++){
        aperture=vec2((i*5)%3-1,(i*5)%9/3-1);
        vec2 uv=(2.*(fragCoord+vec2(i%3-1,i/3-1)/3.)-iResolution.xy)/iResolution.y;
        sum+=tonemapAgXPunchy(scene(uv)*2.);
    }
    fragColor=vec4(linearToSrgb(sum/9.)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
