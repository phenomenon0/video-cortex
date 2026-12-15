#version 300 es
// vec3 shadePBR(vec3 n, vec3 v, vec3 l, vec3 albedo, float roughness, float metallic) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/shading/fn-188-shadePBR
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
// Soundcheck — a zebra humbucker. One unit = string spacing.
// @render time=0.77
#define AA 4 // samples per axis at gallery resolution

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float PI  = 3.14159265358979;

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

// ---- shader-skills library: shading ----
// Schlick Fresnel. u is VoH for lights and NoV for environment reflections and rims. f0 = 0.04 for dielectrics (plastic, skin, stone, water ~0.02); for metals f0 = base color.
vec3 fresnelSchlick(float u, vec3 f0) {
    float m = clamp(1.0 - u, 0.0, 1.0);
    float m2 = m * m;
    return f0 + (1.0 - f0) * (m2 * m2 * m);
}
// GGX / Trowbridge-Reitz normal distribution. alpha = roughness^2.
float distributionGGX(float NoH, float alpha) {
    float a2 = alpha * alpha;
    float d = NoH * NoH * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d);
}
// Height-correlated Smith visibility. Already contains the 1 / (4 NoL NoV) term.
float visibilitySmithGGX(float NoV, float NoL, float alpha) {
    float a2 = alpha * alpha;
    float gv = NoL * sqrt(NoV * NoV * (1.0 - a2) + a2);
    float gl = NoV * sqrt(NoL * NoL * (1.0 - a2) + a2);
    return 0.5 / max(gv + gl, 1e-6);
}
// Microfacet specular for one light: pi * D * V * F * NoL (artist units). roughness is perceptual, in [0,1].
vec3 specularGGX(vec3 n, vec3 v, vec3 l, float roughness, vec3 f0) {
    vec3 h = normalize(v + l);
    float NoL = clamp(dot(n, l), 0.0, 1.0);
    float NoV = max(dot(n, v), 1e-4);
    float NoH = clamp(dot(n, h), 0.0, 1.0);
    float VoH = clamp(dot(v, h), 0.0, 1.0);
    float alpha = max(roughness, 0.045);
    alpha *= alpha;
    return PI * distributionGGX(NoH, alpha) * visibilitySmithGGX(NoV, NoL, alpha) * fresnelSchlick(VoH, f0) * NoL;
}
// Complete metallic-roughness shading for one light (diffuse + specular, NoL included, artist units). Multiply by light color and shadow. Keep albedo around 0.05-0.7 (linear); brighten lights, not albedo.
vec3 shadePBR(vec3 n, vec3 v, vec3 l, vec3 albedo, float roughness, float metallic) {
    vec3 f0 = mix(vec3(0.04), albedo, metallic);
    float NoL = clamp(dot(n, l), 0.0, 1.0);
    vec3 F = fresnelSchlick(max(dot(n, v), 0.0), f0);
    vec3 diffuse = albedo * (1.0 - metallic) * (1.0 - F) * NoL;
    return diffuse + specularGGX(n, v, l, roughness, f0);
}
// Split-sum environment specular without a lookup texture (Karis 2014, after Lazarov). Multiply by the sky or environment color in the reflection direction.
vec3 envBRDFApprox(vec3 f0, float NoV, float roughness) {
    vec4 r = roughness * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
    float a = min(r.x * r.x, exp2(-9.28 * NoV)) * r.x + r.y;
    vec2 ab = vec2(-1.04, 1.04) * a + r.zw;
    return f0 * ab.x + ab.y;
}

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
const float aperture=.093;
const float focusDistance=13.35;
const float cycle=6.283185307;
float phase;
mat2 spin2(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float rectD(vec2 p,vec2 b,float r){return sdBox(p,b-r)-r;}
float solid(float a,float z,float fillet){
    vec2 d=vec2(a,z)+fillet;
    return min(max(d.x,d.y),0.0)+length(max(d,0.0))-fillet;
}
vec2 closerPart(vec2 a,float d,float id){return d<a.x?vec2(d,id):a;}
vec2 pole(vec2 p){return p-vec2(clamp(floor(p.x),-3.0,2.0)+.5,(p.y<0.?-.705:.705));}
vec2 map(vec3 p){
    vec2 u=p.xy;
    float hole=rectD(u,vec2(3.51,1.51),.39);
    vec2 h=vec2(max(p.z,-hole),1);
    float rim=max(rectD(u,vec2(4.32,1.91),.23),-hole);
    h=closerPart(h,solid(rim,abs(p.z-.15)-.17,.065),2.);
    h=closerPart(h,max(hole,p.z-.17),3.);
    // Recessed corner fasteners with a raised countersink lip.
    vec2 seat=abs(u)-vec2(4.01,1.59);
    float rad=length(seat);
    h.x=max(h.x,.16-rad);
    float head=solid(rad-.149,p.z-.345+.87*rad*rad,.013);
    vec2 cut=spin2(.57+sign(p.x)*1.48)*seat;
    h=closerPart(h,max(head,min(.021-abs(cut.x),p.z-.292)),9.);
    h=closerPart(h,max(rad-.18,p.z-.249),3.);
    vec2 q=pole(u);
    float r=length(q);
    float bob=rectD(vec2(u.x,abs(u.y)-.705),vec2(3.40,.695),.62);
    // Mould tooling holes, blind with a radiused opening.
    float bore=length(abs(u)-vec2(1.,.705));
    float shell=solid(max(bob,.253-r),p.z-.65,.045);
    shell=max(shell,.058-bore+.005*smoothstep(.638,.65,p.z));
    h=closerPart(h,shell,p.y>0.?4.:5.);
    h=closerPart(h,max(bore-.07,p.z-.54),3.);
    float cap=solid(r-.242,p.z-.716+(p.y>0.?.095:.76)*r*r,.034);
    if(p.y<0.){
        vec2 s=spin2(7.42*floor(p.x)+.4)*q;
        // A narrow chamfer along the slot catches the lamp.
        float slot=.031-abs(s.y)+.27*(p.z-.682);
        cap=max(max(cap,slot),.69*(cap+slot)+.005);
        cap=max(cap,p.z-.716);
        cap=min(cap,solid(r-.242,p.z-.637,.012));
    }
    h=closerPart(h,cap,6.);
    vec2 b=spin2(.45+sign(p.x)*.62)*(u-vec2((p.x<0.?-3.91:3.91),0.));
    float screw=solid(length(b)-.209,p.z-.424+.9*dot(b,b),.033);
    screw=max(screw,min(.035-min(abs(b.x),abs(b.y)),p.z-.35));
    return closerPart(h,screw,7.);
}
float stringX(float i,float y){
    float a=phase-i*.63;
    // Stroboscopic slow motion. Stagger the release and the sympathetic mode.
    float env=pow(.5+.5*cos(a),5.);
    return i-2.5+(.095-.009*i)*env*(sin(5.*a)+.21*sin(10.*a+.6))*cos(.11*y);
}
float gauge(float i){return .064-.009*i;}
float wire(vec3 p){
    float i=clamp(floor(p.x+3.),0.,5.);
    return length(vec2(p.x-stringX(i,p.y),p.z-1.06))-gauge(i);
}
float scene(vec3 p){return min(map(p).x,wire(p));}
vec3 normAt(vec3 p){
    vec2 e=vec2(.002,0);
    return normalize(vec3(scene(p+e.xyy)-scene(p-e.xyy),scene(p+e.yxy)-scene(p-e.yxy),scene(p+e.yyx)-scene(p-e.yyx))+vec3(0,0,1e-7));
}
// Integrate a strip light's angular width against the projected string.
float visibility(vec3 p,vec3 l,float width){
    float w=1.;
    if(p.z<.91){
        float t=(1.06-p.z)/l.z;
        vec2 q=p.xy+l.xy*t;
        float i=clamp(floor(q.x+3.),0.,5.);
        float size=width*t;
        for(int j=-1;j<=1;j++){
            float k=i+float(j);
            if(k<0.||k>5.) continue;
            float dx=q.x-stringX(k,q.y);
            float r=gauge(k)*length(vec2(1.,l.x/l.z));
            w-=smoothstep(-size,size,dx+r)-smoothstep(-size,size,dx-r);
        }
        w=max(w,0.);
    }
    float t=.009,s=1.;
    for(int i=0;i<42;i++){
        vec3 b=p+t*l;
        if(b.z>.72) break;
        float d=map(b).x;
        s=min(s,d/(width*t));
        if(s<.01) return 0.;
        t+=max(.91*d,.006);
    }
    return w*smoothstep(0.,1.,s);
}
vec3 film(vec2 uv,vec2 lens){
    vec3 eye=vec3(5.4+.28*sin(phase),-8.8,9.5);
    vec3 f=normalize(vec3(0,0,.025)-eye),x=normalize(cross(f,vec3(0,0,1)));
    uv=spin2(-.119)*uv;
    vec3 offset=aperture*(x*lens.x+cross(x,f)*lens.y);
    vec3 v=-normalize(f*4.20+uv.x*x+uv.y*cross(x,f)-offset*(4.20/focusDistance));
    eye+=offset;
    vec3 p=eye-v*((eye.z-1.14)/v.z);
    for(int j=0;j<100;j++){
        float d=scene(p);
        if(d<.0006)break;
        p-=v*(.91*d);
    }
    vec3 n=normAt(p);
    float id=wire(p)<map(p).x?8.:map(p).y;
    vec2 u=p.xy;
    // Curly maple: long pores run through flame bands across the grain.
    vec2 wood=vec2(abs(u.x),u.y);
    float wave=valueNoise(wood*vec2(1.5,.6));
    float fiber=wood.x+.09*wave+.026*valueNoise(wood*vec2(6,1));
    float grain=valueNoise(vec2(86.*fiber,u.y*3.));
    float flame=valueNoise(vec2(wood.x*.54,wood.y*4.1+wave*1.35));
    float stain=smoothstep(.8,5.9,wood.x+.38*wave+.1*u.y);
    vec3 a=mix(vec3(.65,.20,.032),vec3(.085,.011,.009),stain);
    a*=.15+.25*grain+.79*flame+.17*valueNoise(vec2(fiber*31.,u.y));
    float r=.315,m=0.;

    float pore=valueNoise(110.*u);
    float rub=valueNoise(u*vec2(5.,3.));
    float speck=valueNoise(45.*u);
    if(id==2.){
        a=vec3(.057,.042,.036);
        r=.365;
    }
    if(id==3.)a=vec3(.009,.007,.006);
    if(id==4.)a=vec3(.68,.485,.272)*(.89+.13*rub);
    if(id==5.)a=vec3(.027,.026,.029);
    // Hairline pick arcs centred beyond the bass side of the ring.
    float arc=length(u-vec2(-8.,6.));
    float scuff=smoothstep(.77,.99,valueNoise(vec2(arc*64.,u.y*3.7)));
    float scuff2=smoothstep(.82,.99,valueNoise(spin2(-.65)*u*vec2(81.,4.)));
    float scratch=(scuff+.55*scuff2)*smoothstep(.32,.8,rub);
    scratch*=id==1.?.13:id==2.?.34:.52;
    if(id<6.){
        r+=.045*(pore-.5)+.076*(rub-.5)+.24*scratch;
        a+=vec3(.075,.065,.05)*scratch;
        n=normalize(n+vec3(.009*(speck-.5)+scratch*.1,.01*(pore-.5),0));
    }else{
        // Cold nickel slugs, warmer plated screws, continuous winding.
        a=vec3(.56,.55,.52);
        m=1.;
        r=.26;
        if(id!=8.){
            vec2 q=pole(u);
            if(id==7.) q=abs(u)-vec2(3.91,0.);
            if(id==9.) q=abs(u)-vec2(4.01,1.59);
            float rings=valueNoise(vec2(94.*length(q),floor(u.x)+3.));
            float oxide=smoothstep(.55,.94,.36*pore+.32*rub+.32*speck);
            if(u.y<0.||id!=6.)a=vec3(.68,.36,.105);
            a*=1.-.42*oxide;
            r=.206+.14*rings+.235*oxide;
            n=normalize(n+vec3(q/(length(q)+.001)*.097*(rings-.5)+.047*(pore-.5),0));
        }else{
            float i=clamp(floor(u.x+3.),0.,5.);
            if(i<3.){
                float th=cycle*p.y/(.036-.003*i)+atan(n.x,n.z);
                float resolved=smoothstep(.40,1.,iResolution.y/540.);
                n=normalize(n+vec3(0,.37*sin(th)*resolved,0));
                a*=.76+.23*cos(th)*resolved;
                r=.37;
            }else{
                // Broaden the unresolved reflection on the plain steel strings.
                r=.35+.085*clamp(540./iResolution.y-0.5,0.,1.);
            }
        }
    }
    // Moving inspection lamp and a quieter blue strip on the right.
    vec3 l=normalize(vec3(-1.12+.77*cos(phase),.69+.24*sin(phase),.81));
    float shadow=visibility(p+.004*n,l,.215);
    float ao=clamp(.03+map(p+.052*n).x*6.1+map(p+.18*n).x*1.85+map(p+.49*n).x*.73,.08,1.);
    if(id==8.)ao=1.;
    float beam=exp(-.065*pow(abs(u.x-1.95*cos(phase)+u.y*.63),2.)-.085*u.y*u.y);
    vec3 c=shadePBR(n,v,l,a,r,m)*vec3(2.65,2.17,1.78)*shadow*(.24+beam);
    vec3 b=normalize(vec3(.97,.75,.49));
    c+=shadePBR(n,v,b,a,r,m)*vec3(.66,.93,1.49)*visibility(p+.004*n,b,.21);
    vec3 refl=reflect(-v,n);
    vec2 h=refl.xy+.082*u;
    float strip=smoothstep(.04,.24,.29-abs(h.x+.56+.1*h.y))*smoothstep(.03,.4,h.y);
    float cool=smoothstep(.53,.76,h.x-.22*h.y);
    vec3 room=vec3(.055,.064,.08)+vec3(2.7,2.48,2.31)*strip+vec3(.74,1.32,2.)*cool;
    room+=vec3(1.9,.86,.31)*smoothstep(.78,.98,-refl.y);
    c*=mix(.36,1.,ao);
    c+=ao*(vec3(.095,.076,.064)*a*(1.-m)+envBRDFApprox(mix(vec3(.04),a,m),max(dot(n,v),0.),r)*room);
    return tonemapAgXPunchy(c*exp(-.24*dot(uv,uv)));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=cycle*fract(iTime/3.);
    vec3 color=vec3(0.);
    // Additional coverage samples for the subpixel steel strings in thumbnails.
    int count=iResolution.y<400.?AA+3:AA;
    for(int i=0;i<count;i++)for(int j=0;j<count;j++){
        vec2 pt=fragCoord+(vec2(i,j)+.5)/float(count)-.5;
        float k=float(i*count+j);
        vec2 lens=spin2(2.399963*k)*vec2(sqrt((k+.5)/float(count*count)),0);
        color+=film((2.*pt-iResolution.xy)/iResolution.y,lens);
    }
    fragColor=vec4(linearToSrgb(color/float(count*count))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
