#version 300 es
// Hoskins hashes, Quilez smooth blends and tetrahedral normal, Narkowicz filmic curve.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-foams-lib-04-volcanic-pumice-vesicles
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// 04_volcanic_pumice_vesicles.glsl
// Angular fractured chunk of pale gray-cream rhyolitic volcanic pumice
// resting on a dark studio bench: multi-scale directional stretched gas
// vesicles, razor-thin vitreous bubble walls with micro-glints, dusty-dark
// interior cavities, and uOpen geological cross-section slicing.
// ============================================================================



// --- Fast deterministic 3D hashes ---
float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

// Integer cell keys keep site and radius invariant across neighbour lookups.
vec3 hash33(vec3 p){
    uvec3 k=uvec3(ivec3(p)+ivec3(4096));
    k*=uvec3(2654435761u,1013904223u,2246822519u);
    k=(k^k.zxy^(k.yzx>>9u))*3266489917u;
    k=(k^(k>>16u)^k.yzx)*2246822519u;
    return vec3(k>>8u)/16777216.;
}

// --- Smooth 3D value noise ---
float vnoise(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    vec3 u = f * f * (3.0 - 2.0 * f);

    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);

    float nxy0 = mix(nx00, nx10, u.y);
    float nxy1 = mix(nx01, nx11, u.y);
    return mix(nxy0, nxy1, u.z);
}

float site(vec3 p){
    uvec3 v=uvec3(ivec3(p)+ivec3(4096));
    uint a=v.x*73856093u ^ v.y*19349663u ^ v.z*83492791u;
    a=(a^(a>>15u))*2246822519u;
    a=(a^(a>>13u))*3266489917u;
    return float(a>>8u)/16777216.;
}
float fineNoise(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    vec3 u = f * f * (3.0 - 2.0 * f);

    float n000 = site(i + vec3(0.0, 0.0, 0.0));
    float n100 = site(i + vec3(1.0, 0.0, 0.0));
    float n010 = site(i + vec3(0.0, 1.0, 0.0));
    float n110 = site(i + vec3(1.0, 1.0, 0.0));
    float n001 = site(i + vec3(0.0, 0.0, 1.0));
    float n101 = site(i + vec3(1.0, 0.0, 1.0));
    float n011 = site(i + vec3(0.0, 1.0, 1.0));
    float n111 = site(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);

    float nxy0 = mix(nx00, nx10, u.y);
    float nxy1 = mix(nx01, nx11, u.y);
    return mix(nxy0, nxy1, u.z);
}

// --- Smooth boolean operators ---
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}


vec3 flow(vec3 p){
    vec3 q=p;
    q.y-=.29*p.x+.086*sin(3.7*p.x+2.*p.z)+.15*p.z;
    q.z+=.10*sin(p.x*3.+p.y*2.)-.18*p.x;
    q.yz+=.038*vec2(fineNoise(q*5.),fineNoise(q*5.+17.));
    return q;
}
// --- Angular fractured pumice outer hull (before vesicle carving) ---
float mapRockHull(vec3 p) {
    vec3 q = p - vec3(0.0, 0.58, 0.0);

    // Conchoidal fracture displacement (low + medium angular ridges)
    q*=vec3(.79,1.13,1.);
    q.y+=.065;
    float nLow=vnoise(q*2.9+1.3)-.5;
    float nRidge = abs(vnoise(q * 3.8 + vec3(5.2, 2.9, 1.4)) - 0.5);
    float disp = nLow * 0.255 + (0.25 - nRidge) * 0.045;

    // 12 tilted fracture planes forming an asymmetric angular specimen
    float d = -1e5;
    d = smax(d, dot(q, normalize(vec3( 0.00,  0.96,  0.28))) - 0.54, 0.055); // upper-front roof
    d = smax(d, dot(q, normalize(vec3( 0.35,  0.88, -0.32))) - 0.50, 0.055); // upper-back slope
    d = smax(d, dot(q, normalize(vec3(-0.78,  0.56,  0.26))) - 0.56, 0.048); // left upper facet
    d = smax(d, dot(q, normalize(vec3( 0.86,  0.34,  0.38))) - 0.62, 0.048); // right front facet
    d = smax(d, dot(q, normalize(vec3( 0.72,  0.22, -0.66))) - 0.58, 0.050); // right rear facet
    d = smax(d, dot(q, normalize(vec3(-0.88, -0.18, -0.44))) - 0.56, 0.048); // left rear cliff
    d = smax(d, dot(q, normalize(vec3(-0.62, -0.22,  0.75))) - 0.58, 0.045); // front-left face
    d = smax(d, dot(q, normalize(vec3( 0.18, -0.12,  0.98))) - 0.55, 0.045); // front cleavage face
    d = smax(d, dot(q, normalize(vec3(-0.14,  0.08, -0.98))) - 0.54, 0.050); // rear face
    d = smax(d, dot(q, normalize(vec3( 0.58, -0.68,  0.44))) - 0.56, 0.050); // lower-right chamfer
    d = smax(d, dot(q, normalize(vec3(-0.55, -0.72, -0.42))) - 0.56, 0.050); // lower-left chamfer

    d=max(d,dot(q,normalize(vec3(-.3,-.78,.6)))-.656);
    d+=disp+.069*(vnoise(p*8.)-.5)+.032*(vnoise(p*19.)-.5)+.014*(fineNoise(p*43.)-.5);

    // Grounded flat-ish base resting cleanly on studio bench y = 0
    float basePlane = -p.y + max(0.,.045*(vnoise(p*9.)-.57));
    d = smax(d, basePlane, 0.022);
    return d;
}

// --- Geological cross-section slice plane controlled by uOpen (0..1) ---
float mapSlicePlane(vec3 p) {
    float openAmt = clamp(uOpen, 0.0, 1.0);
    if (openAmt <= 0.0001) return -10.0;
    vec3 nSlice = normalize(vec3(0.28, 0.18, 0.943));
    float offset = mix(1.1, -0.06, openAmt);
    float microSaw = (vnoise(p * 18.0) - 0.5) * 0.003;
    return dot(p - vec3(0.0, 0.56, 0.0), nSlice) - offset + microSaw;
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// Bubble radius is bounded by the minimum omitted centre distance (.67 cells).
float bubbles(vec3 p,float growth){
    vec3 b=floor(p-.5);
    float d=.086;
    for(int i=0;i<8;i++){
        vec3 c=b+vec3(i&1,(i>>1)&1,i>>2);
        vec3 h=hash33(c);
        float r=fract(dot(h,vec3(6.3,13.9,2.8)));
        d=min(d,length(p-c-.17-.66*h)-growth*(.19+.36*r));
    }
    return d;
}
float skin(vec3 p){return max(mapRockHull(p),mapSlicePlane(p));}
float stone(vec3 p){
    float d=skin(p);
    if(d>.095)return d;
    vec3 q=flow(p);
    float band=fineNoise(q*vec3(2.,8.,6.));
    float a=-bubbles(q*vec3(3.7,10.8,10.8)+7.,.52+.46*band)/10.8;
    float b=-bubbles(q*vec3(10.2,26.,26.)+13.,.81+.25*band)/26.;
    float c=-bubbles(q*vec3(24.,57.,57.)+3.,1.)/57.;
    float wall=smax(smax(a,b,.002),c,.001);
    // Late fine froth perforates weaker lamellae along the draw direction.
    float froth=fineNoise(q*vec3(39,97,97)+21.);
    float tear=(froth+.12*band-.757)*.011;
    float etched=wall+.0024*(fineNoise(q*vec3(27,60,60))-.5);
    return smax(d,max(etched,tear),.00075);
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.00054;
    return normalize(k.xyy*stone(p+k.xyy*e)+k.yyx*stone(p+k.yyx*e)+
                     k.yxy*stone(p+k.yxy*e)+k.xxx*stone(p+k.xxx*e));
}
float shadow(vec3 p,vec3 l,bool floorHit){
    float t=.003, shade=1.;
    for(int i=0;i<55;i++){
        vec3 x=p+l*t;
        if(x.y>1.24||t>3.)break;
        float h=floorHit?skin(x):stone(x);
        shade=min(shade,5.*h/t);
        if(shade<.002)break;
        t+=max(.003+t*.054,.64*h);
    }
    return smoothstep(0.,1.,shade);
}
float grain(vec3 p){
    vec3 u=flow(p)*vec3(56.,134.,128.);
    return .58*fineNoise(u)+.29*fineNoise(u*2.14)+.13*fineNoise(u*4.31);
}
vec3 render(vec2 xy){
    float phase=6.2831853*fract(uTime/3.);
    float a=-.26+.91*cos(phase-.39);
    float elev=.81+.26*sin(phase);
    if(uLightMode==2){a-=.49;elev=.23;}
    if(uLightMode==3){a+=3.14;elev=.56;}
    vec3 l=normalize(vec3(sin(a),elev,cos(a)));
    bool closeUp=uCamMode==1;
    vec3 at=closeUp?vec3(.152,.665,.46-.5*uOpen):vec3(.067,.44,-.02);
    vec3 eye=at+vec3(1.47,1.42,3.84);
    vec3 f=normalize(at-eye),r=normalize(cross(f,vec3(0,1,0)));
    vec2 uv=(xy-.5*uResolution)/uResolution.y;
    vec3 rd=normalize(f*(closeUp?6.6:2.29)+r*uv.x+cross(r,f)*uv.y);
    float end=-eye.y/rd.y;
    float t=2.75,prev=t;
    bool hit=false;
    for(int i=0;i<225;i++){
        if(t>min(end,5.95))break;
        float d=stone(eye+rd*t);
        if(d<.00019){
            if(d<0.)for(int j=0;j<5;j++){
                float mid=(t+prev)*.5;
                if(stone(eye+rd*mid)>0.)prev=mid;else t=mid;
            }
            hit=true;break;
        }
        prev=t;
        t+=(d>.12?.52:.34)*d;
    }
    if(!hit){
        vec3 p=eye+rd*end;
        float s=shadow(p+vec3(0,.001,0),l,true);
        float occ=smoothstep(0.,.36,max(0.,skin(p)));
        float pool=exp(-.34*dot(p.xz,p.xz));
        float g=fineNoise(p*165.);
        return vec3(.047,.057,.069)*(.36+.64*pool)*(.47+.53*s)*(.048+.952*occ)*(.85+.30*g);
    }
    vec3 p=eye+rd*t;
    vec3 n=normalAt(p),q=flow(p);
    float depth=max(0.,-skin(p));
    float sky=exp(-depth*43.);
    float ao=0.;
    for(int i=0;i<5;i++){
        float h=.004*exp2(float(i));
        ao+=.2*clamp(stone(p+n*h)/h,0.,1.);
    }
    ao=(.34+.66*ao)*(.21+.79*sky)*(.32+.68*smoothstep(0.,.14,p.y));
    float g=grain(p);
    // Fine crushed glass on exposed webs and sparse entrained dark grains.
    float chips=fineNoise(q*vec3(129.,327.,327.));
    float fleck=smoothstep(.78,.94,fineNoise(p*62.+8.2));
    float cut=1.-smoothstep(.0003,.001,abs(mapSlicePlane(p)));
    vec3 e=vec3(.0013,0,0);
    vec3 grad=vec3(grain(p+e)-g,grain(p+e.yxy)-g,grain(p+e.yyx)-g);
    vec3 m=normalize(n-(5.7-3.*cut)*(grad-n*dot(n,grad)));
    float s=shadow(p+n*.0012,l,false);
    float band=fineNoise(q*vec3(1.7,8.,8.)+13.);
    vec3 base=mix(vec3(.31,.232,.167),vec3(.86,.79,.66),band);
    base=mix(base,vec3(.74,.67,.55),.50*cut);
    base*=(.46+.96*g)*(.68+.70*chips)*(1.-.76*fleck);
    float key=max(0.,dot(m,l))*s;
    // Diffuse return from the opposite wall decays inside the pore.
    float bounce=exp(-depth*53.)*smoothstep(.0003,.009,depth);
    key+=.145*bounce*(.56+.44*m.y);
    vec3 c=base*(vec3(.26,.28,.32)*ao*(.77+.39*m.y)+vec3(1.,.92,.81)*key*.94);
    c+=base*vec3(.58,.67,.78)*ao*max(0.,dot(m,normalize(vec3(.58,.55,-.78))));
    c+=.29*s*pow(max(0.,dot(m,normalize(l-rd))),64.);
    return c;
}
void main(){
    vec2 x=gl_FragCoord.xy;
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=i<2?vec2(.125,.375):vec2(.375,-.125);
        c+=.25*render(x+offset*((i&1)==0?1.:-1.));
    }
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(.0016+.9984*acesToneMap(c),vec3(1./2.2)),1.);
}
