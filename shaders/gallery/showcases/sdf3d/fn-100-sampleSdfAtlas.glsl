#version 300 es
// float sampleSdfAtlas(sampler2D atlas, vec3 p, vec3 bMin, vec3 bMax, vec3 gridDims, float tilesPerRow) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-100-sampleSdfAtlas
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
// Drift • Pacific sea nettle
// Bind the 1024 x 1536 R16F bake with LINEAR filtering for hardware sampling.
#define DEBUG_MODE 0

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
// Maps world position p inside [bMin, bMax] to voxel-center coordinates [0, gridDims - 1]. Clamps to the bounding box so slice-atlas lookups stay inside valid texel centers.
vec3 sdfAtlasWorldToVoxel(vec3 p, vec3 bMin, vec3 bMax, vec3 gridDims) {
    vec3 span = max(bMax - bMin, vec3(1e-6));
    vec3 uvw = clamp((p - bMin) / span, 0.0, 1.0);
    return uvw * max(gridDims - 1.0, vec3(0.0));
}
// Computes normalized 2D atlas UV for voxel-center XY inside Z-slice sliceIdx of a tiled 3D volume atlas. Keeps coordinates within [0.5, sliceDims - 0.5] per tile so hardware bilinear filtering cannot bleed across tiles.
vec2 sdfAtlasSliceUV(vec2 voxelXY, float sliceIdx, vec2 sliceDims, float tilesPerRow, vec2 atlasSize) {
    float tx = mod(sliceIdx, tilesPerRow);
    float ty = floor(sliceIdx / tilesPerRow);
    vec2 localXY = clamp(voxelXY, vec2(0.0), max(sliceDims - 1.0, vec2(0.0))) + 0.5;
    vec2 tileOrigin = vec2(tx * sliceDims.x, ty * sliceDims.y);
    return (tileOrigin + localXY) / max(atlasSize, vec2(1.0));
}
// Trilinearly samples a baked 3D signed distance field stored as a 2D Z-slice tile atlas in channel R. Outside [bMin, bMax], combines the clamped boundary distance with the exterior AABB distance via length(vec2(outDist, max(dBox, 0.0))), which stays a conservative lower bound when the surface lies inside the box.
float sampleSdfAtlas(sampler2D atlas, vec3 p, vec3 bMin, vec3 bMax, vec3 gridDims, float tilesPerRow) {
    vec3 clamped = clamp(p, bMin, bMax);
    float outDist = length(p - clamped);
    vec3 vc = sdfAtlasWorldToVoxel(clamped, bMin, bMax, gridDims);
    float z0 = floor(vc.z);
    float z1 = min(z0 + 1.0, max(gridDims.z - 1.0, 0.0));
    float fz = vc.z - z0;
    vec2 atlasSize = vec2(textureSize(atlas, 0));
    vec2 uv0 = sdfAtlasSliceUV(vc.xy, z0, gridDims.xy, tilesPerRow, atlasSize);
    vec2 uv1 = sdfAtlasSliceUV(vc.xy, z1, gridDims.xy, tilesPerRow, atlasSize);
    float d0 = textureLod(atlas, uv0, 0.0).r;
    float d1 = textureLod(atlas, uv1, 0.0).r;
    float dBox = mix(d0, d1, fz);
    return (outDist > 0.0) ? length(vec2(outDist, max(dBox, 0.0))) : dBox;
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

// ---- shader ----
const vec3 LO=vec3(-1.1,-.3,-1.1), HI=vec3(1.1,1.,1.1);
const vec3 GRID=vec3(128.,96.,128.);
// Begin bake
float bell(vec3 p){
    float r=length(p.xz), a=atan(p.z,p.x+1e-6);
    float lobe=cos(16.*a);
    float rim=.052*lobe+.015*cos(32.*a)+.018*sin(5.*a);
    float shell=length(vec2(r*(1.+.014*lobe*r),p.y*1.22))-.91;
    // Roll the lip where the two faces meet the cut edge.
    vec2 face=vec2(abs(shell)-(.054+.082*max(p.y,0.)),rim-p.y);
    vec2 corner=face+.033;
    return (length(max(corner,0.))+min(max(corner.x,corner.y),0.)-.033)*.74;
}
// End bake
float field(vec3 p){
    if(all(equal(textureSize(iChannel0,0),ivec2(1024,1536))))
        return sampleSdfAtlas(iChannel0,p,LO,HI,GRID,8.);
    // Unbound gallery preview evaluates the source of the bake.
    return bell(p);
}
// @render time=0.85
const float PULSE=.19;
const float FRAME=1.26;
const float EXPOSURE=1.18;
#define AA 2
vec3 water(vec2 uv,float t){
    float shaft=uv.x-.46*uv.y;
    float caustic=valueNoise(vec2(shaft*3.,.2*sin(t)))+.43*valueNoise(vec2(shaft*11.,.16*cos(t)));
    vec3 c=vec3(.0008,.016,.024)*exp(1.38*uv.y-.49*uv.x)*(.24+.65*caustic)*exp(-.38*abs(shaft+.71));
    for(int i=0;i<7;i++){
        float f=float(i);
        vec2 q=uv*(2.+6.*f)+.17*vec2(cos(t+f),sin(t+f));
        vec2 h=hash22(floor(q));
        vec2 d=fract(q)-.19-.62*h;
        c+=vec3(.38,.78,1.)*pow(h.x,9.)*exp(-dot(d,d)*(78.+250.*f))*(.019+.032*f);
    }
    return c;
}
// Project the marginal tentacles from the attachment ring. A delayed
// contraction travels down each filament as the head releases.
vec3 streamers(vec3 c,vec2 q,float t,float w,float px){
    for(int i=0;i<32;i++){
        float a=(float(i)+.19)*.19634954;
        float lobe=cos(16.*a);
        float rim=.052*lobe+.015*cos(32.*a)+.018*sin(5.*a);
        float u=-q.y+.965*rim*(.91+(.96-w)*1.29)-.238*sin(a)*w;
        float l=1.40+.68*cos(7.*a)+.19*sin(a);
        if(u<-.08||u>l)continue;
        float k=max(u,0.);
        float lag=t-3.6*k;
        float x=.91*cos(a)*(w+.5*PULSE*(cos(t)-cos(lag)))*exp(-.61*k);
        x+=.083*k*k+k*(.082*sin(4.6*k+3.*a-t)+.029*sin(10.*k+7.*a-t));
        x+=.014*k*sin(21.*k+5.*a-t)+.012*sin(a*11.)*sin(9.*k);
        float d=abs(q.x-x);
        float fade=smoothstep(-.08,.015,u)*(1.-smoothstep(.54*l,l,u));
        float b=(.004+.002*sin(9.*a))*(1.-.65*k/l);
        float f=max(px*.64,.002)+.002*(1.-sin(a));
        float hit=exp(-d*d/(f*f+b*b))*b/(b+f);
        float bead=.82+.18*sin(144.*u+3.*a);
        c+=vec3(1.,.225,.062)*fade*(hit*bead*(.77+.54*sin(a))+.028*exp(-48.*d));
    }
    return c;
}
// Oral arms. Sample successive folds along the sightline, compositing
// transmitted radiance from back to front.
vec3 lace(vec3 c,vec2 q,float t){
    float s=.45-q.y;
    if(s<0.||s>2.18||abs(q.x-.06*s*s)>.67)return c;
    for(int i=0;i<5;i++){
        float a=float(i)*2.39996;
        float l=1.61+.49*cos(4.*a);
        if(s>l)continue;
        float taper=(1.-smoothstep(.39,l,s))*smoothstep(0.,.3,s);
        float phase=5.*s+a-t;
        float center=.24*sin(a)+.106*sin(phase)+.058*s*s+.021*sin(phase*2.+a);
        float r=(.12+.05*sin(phase+a))*taper;
        float x=q.x-center;
        if(abs(x)>r*1.6+.01)continue;
        float light=(.21+.137*float(i))*(.78+.22*sin(phase+.5));
        float foot=smoothstep(.0,.18,taper);
        float twist=sin(s*32.+phase+2.*sin(s*17.+a));
        float fleck=valueNoise(vec2(x*71.,s*64.+a));
        for(int j=0;j<72;j++){
            float z=float(j)/36.-1.;
            float theta=phase*1.8+z*5.+sin(s*18.+a+z*3.);
            float fold=sin(theta)+.34*sin(2.7*theta+.7*sin(s*41.+z*6.));
            float flounce=sin(4.*theta+twist*3.+z*6.+s*38.);
            float h=x-r*(fold*(.77+.12*twist)+.22*z+.14*flounce+.08*sin(88.*s+z*7.));
            float fall=1.-smoothstep(.7,1.,abs(z));
            float d=abs(h);
            float lum=.31+.32*sin(theta+1.4)+.19*fold+.24*z+.27*flounce+.23*fleck;
            float lip=exp(-d*211.);
            float tissue=exp(-d*85.)*.083+lip*.47;
            vec3 col=mix(vec3(.28,.014,.006),vec3(3.2,1.47,.63),clamp(lum,0.,1.))*light;
            c=mix(c,col,tissue*fall*foot);
        }
    }
    return c;
}
vec3 mantle(vec3 c,vec2 q,float t,float w,float px){
    vec3 ro=vec3(q,1.21),rd=vec3(0.,0.,-1.);
    mat2 turn=mat2(.965,.262,-.262,.965);
    ro.yz=turn*ro.yz;rd.yz=turn*rd.yz;
    vec3 scale=vec3(w,.91+(.96-w)*1.29,w);
    ro/=scale;rd/=scale;
    float ray=0.;
    float nearest=10.;
    vec3 p=ro, closest=ro;
    for(int i=0;i<96;i++){
        p=ro+rd*ray;
        float d=field(p);
        if(d<nearest){ nearest=d; closest=p; }
        if(d<.00065)break;
        ray+=max(.0006,.69*d);
        if(ray>2.42)break;
    }
    if(nearest>.002)return c;
    p=closest;
    vec2 e=vec2(.019,0.);
    vec3 n=normalize(vec3(field(p+e.xyy)-field(p-e.xyy),field(p+e.yxy)-field(p-e.yxy),field(p+e.yyx)-field(p-e.yyx))/scale);
    vec3 v=-normalize(rd);
    float a=atan(p.z,p.x+1e-6);
    float r=length(p.xz);
    float y=p.y;
    float rim=y-(.052*cos(16.*a)+.015*cos(32.*a)+.018*sin(5.*a));
    float cloud=valueNoise(12.*p)+.51*valueNoise(31.*p)+.32*valueNoise(82.*p);
    float grain=valueNoise(p*86.);
    float phi=a*16.+.7*sin(y*9.+a*3.)+.34*(cloud-.8);
    float canal=abs(sin(.5*phi));
    float rib=exp(-canal*canal*5.)*smoothstep(.1,.76,r);
    float vein=exp(-canal*22.)+.58*exp(-abs(canal-.34-.12*sin(10.*y+a*4.))*31.);
    float silk=(.5+.5*cos(7.*phi+cloud*3.))*smoothstep(.24,.66,r);
    float branch=abs(sin(phi*2.+2.4*sin(y*17.+3.*a)+cloud));
    vein+=.27*exp(-branch*9.)*smoothstep(.25,.8,r);
    // Light travels through the wet outer layer before reaching the canals.
    vec3 sun=normalize(vec3(-.81,.55,.17));
    float depth=0.;
    for(int j=1;j<=9;j++){
        float d=field(p+float(j)*.045*sun);
        depth+=1.-smoothstep(-.014,.016,d);
    }
    float shade=exp(-.173*depth);
    float laceEdge=exp(-abs(rim)*29.);
    float ndv=clamp(dot(v,n),0.,1.);
    float edge=pow(1.-ndv,2.4);
    float key=max(0.,dot(n,normalize(vec3(-.76,.54,.36))));
    float back=max(0.,dot(n,normalize(vec3(-.48,.2,-.87))));
    float thickness=1./(.26+.74*ndv);
    float pigment=.081+.95*rib+.17*cloud+.088*silk;
    vec3 transmit=exp(-vec3(.56,1.31,2.2)*pigment*thickness);
    vec3 amber=vec3(1.,.089,.009)*pigment*(.134+1.63*key+.69*back)*(.58+.42*shade);
    vec3 glow=vec3(1.,.36,.086)*(vein*.59*r+laceEdge*1.58+edge*.62)*(.19+cloud)*(.39+.61*shade);
    float stipple=smoothstep(.61,.93,grain)*smoothstep(.69,1.21,cloud);
    vec3 sheen=vec3(.39,.92,1.)*(edge*(.084+2.12*key)+.16*pow(key,9.));
    vec3 halfDir=normalize(sun+v);
    sheen+=vec3(.71,.92,1.)*pow(max(0.,dot(n,halfDir)),86.)*(.41+grain)*shade;
    vec3 body=transmit*c+amber+glow+sheen+vec3(1.,.68,.32)*stipple*.37;
    return mix(c,body,1.-smoothstep(.0008,.002,nearest));
}
vec3 drift(vec2 uv,float t,float px){
    vec3 c=water(uv,t);
    float beat=.5+.5*cos(t), w=.96-PULSE*beat;
    vec2 axis=normalize(vec2(1.,.245+.045*sin(t)));
    vec2 v=uv-vec2(.62+.105*sin(t),.098+.032*sin(t));
    vec2 q=vec2(dot(v,vec2(axis.y,-axis.x)),dot(v,axis));
    c=streamers(c,q,t,w,px);
    c=lace(c,q,t);
    c=mantle(c,q,t,w,px);
    // Out-of-focus marine snow in front of the focal plane.
    for(int j=0;j<3;j++){
        float z=float(j);
        vec2 cell=uv*(1.7+z)+.29*vec2(cos(t+z),sin(t+z));
        vec2 h=hash22(floor(cell)+12.41);
        vec2 d=fract(cell)-.2-.6*h;
        c+=vec3(.24,.58,.64)*pow(h.y,8.)*.073*exp(-dot(d,d)*(130.+84.*z));
    }
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float px=2.*FRAME/iResolution.y;
    vec2 uv=(fragCoord-.5*iResolution.xy)*px;
    vec3 sum=vec3(0.);
    for(int i=0;i<AA;i++) for(int j=0;j<AA;j++){
        vec2 offset=(vec2(i,j)+.5)/float(AA)-.5;
        vec3 c=drift(uv+px*offset,fract(iTime/3.)*6.2831853,px);
        sum+=tonemapAgX(c*EXPOSURE);
    }
    fragColor=vec4(linearToSrgb(sum/float(AA*AA)),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
