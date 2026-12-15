#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// -----------------------------------------------------------------------------
// Natural cork | Hoskins hash, Quilez tetrahedral normal, Narkowicz filmic curve.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-foams-lib-05-natural-cork-lenticels-and-cells
// Hash & Procedural Noise (Zero External Assets)
// -----------------------------------------------------------------------------

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float noise3D(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);

    float nxy0 = mix(nx00, nx10, f.y);
    float nxy1 = mix(nx01, nx11, f.y);

    return mix(nxy0, nxy1, f.z);
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * noise3D(p);
        p = p * 2.04 + vec3(13.7, 7.3, 19.1);
        a *= 0.5;
    }
    return v;
}

// 3D Worley / Voronoi: returns vec2(F1, F2 - F1) for closed-cell suberin matrix
vec2 voronoi3D(vec3 x) {
    vec3 n = floor(x);
    vec3 f = fract(x);
    float d1 = 8.0;
    float d2 = 8.0;
    for (int k = -1; k <= 1; k++) {
        for (int j = -1; j <= 1; j++) {
            for (int i = -1; i <= 1; i++) {
                vec3 g = vec3(float(i), float(j), float(k));
                vec3 o = hash33(n + g);
                vec3 r = g + o - f;
                float d = dot(r, r);
                if (d < d1) {
                    d2 = d1;
                    d1 = d;
                } else if (d < d2) {
                    d2 = d;
                }
            }
        }
    }
    return vec2(sqrt(d1), sqrt(d2) - sqrt(d1));
}

// -----------------------------------------------------------------------------
// Cork Microstructure & Lenticel Field
// -----------------------------------------------------------------------------

float sdChamferCylinder(vec3 p, float r, float halfH, float ch) {
    vec2 d = vec2(length(p.xz) - r, abs(p.y) - halfH);
    float dBox = min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
    float dChamfer = (d.x + d.y + ch) * 0.70710678;
    float k = 0.018;
    float h = clamp(0.5 + 0.5 * (dChamfer - dBox) / k, 0.0, 1.0);
    return mix(dBox, dChamfer, h) + k * h * (1.0 - h);
}

float orenNayarDiffuse(vec3 N, vec3 V, vec3 L, float roughness) {
    float NdotL = max(dot(N, L), 0.0);
    float NdotV = max(dot(N, V), 0.0);
    float sigma2 = roughness * roughness;
    float A = 1.0 - 0.5 * (sigma2 / (sigma2 + 0.33));
    float B = 0.45 * (sigma2 / (sigma2 + 0.09));

    vec3 Lperp = L - N * NdotL;
    vec3 Vperp = V - N * NdotV;
    float lenL = length(Lperp);
    float lenV = length(Vperp);
    float cosPhi = (lenL > 1e-4 && lenV > 1e-4) ? max(0.0, dot(Lperp, Vperp) / (lenL * lenV)) : 0.0;

    float sinAlpha = sqrt(max(0.0, 1.0 - min(NdotL, NdotV) * min(NdotL, NdotV)));
    float tanBeta = sqrt(max(0.0, 1.0 - max(NdotL, NdotV) * max(NdotL, NdotV))) / max(max(NdotL, NdotV), 0.05);

    return NdotL * (A + B * cosPhi * sinAlpha * tanBeta);
}

float ggxSpecular(vec3 N, vec3 V, vec3 L, float roughness, float f0) {
    vec3 H = normalize(V + L);
    float NdotH = max(dot(N, H), 0.0);
    float NdotV = max(dot(N, V), 0.001);
    float NdotL = max(dot(N, L), 0.001);
    float VdotH = max(dot(V, H), 0.0);

    float a = max(roughness * roughness, 0.04);
    float a2 = a * a;
    float denom = NdotH * NdotH * (a2 - 1.0) + 1.0;
    float D = a2 / (3.14159265 * denom * denom);

    float k = (roughness + 1.0);
    k = (k * k) / 8.0;
    float Gv = NdotV / (NdotV * (1.0 - k) + k);
    float Gl = NdotL / (NdotL * (1.0 - k) + k);

    float F = f0 + (1.0 - f0) * pow(1.0 - VdotH, 5.0);
    return (D * Gv * Gl * F) / (4.0 * NdotV * NdotL + 0.001);
}

// ACES Filmic Tone Mapping
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// Scale: 1 unit = 25 mm. X follows bark thickness through the punch.
float blank(vec3 p){
    return sdChamferCylinder(p-vec3(0,.865,0),.48,.865,.033);
}
float n(vec3 p){return noise3D(p)-.5;}
vec3 tissue(vec3 p){
    vec3 q=p;
    q.y+=.046*n(p*3.7)+.011*n(p*18.)+.021*p.x;
    q.z+=.043*n(p*4.+13.)+.054*p.x;
    float rough=n(p*82.);
    float a=n(q*vec3(4.,26.,22.)+3.17)+.29*n(q*vec3(18,56,50))+.215*rough+.083*n(p*178.)+.085*n(p*6.);
    float b=n(q*vec3(11,63,57)+8.5)+.31*rough;
    return vec3(a,b,rough);
}
float relief(vec3 f){
    return .014*smoothstep(.286,.47,f.x)+.005*smoothstep(.34,.5,f.y)+.00083*f.z;
}
float shape(vec3 p){
    float d=blank(p);
    if(d>.001)return d-.00045;
    return d+smoothstep(.0,.036,p.y)*relief(tissue(p));
}
vec3 normalAt(vec3 p,float e){
    const vec2 k=vec2(1,-1);
    return normalize(k.xyy*shape(p+e*k.xyy)+k.yyx*shape(p+e*k.yyx)+
                     k.yxy*shape(p+e*k.yxy)+k.xxx*shape(p+e*k.xxx));
}
float shadeFloor(vec3 p,vec3 l){
    float t=.003,vis=1.;
    for(int i=0;i<40;i++){
        float d=blank(p+l*t);
        vis=min(vis,4.7*d/t);
        if(vis<.001||t>6.)break;
        t+=max(.002,d);
    }
    return smoothstep(0.,1.,vis);
}
vec3 render(vec2 uv){
    bool close=uCamMode==1;
    vec3 target=close?vec3(.09,.89,.415):vec3(0,.853,0);
    vec3 eye=target+normalize(vec3(.27,close?.15:.415,1.))*(close?2.3:5.);
    vec3 w=normalize(target-eye),u=normalize(cross(w,vec3(0,1,0))),v=cross(u,w);
    vec3 ray=normalize(uv.x*u+uv.y*v+w*(close?3.27:2.19));
    float t=length(eye)-2.,prev=t;
    bool hit=false;
    for(int i=0;i<196;i++){
        vec3 x=eye+ray*t;
        float d=shape(x);
        if(d<.00010){
            if(d<0.){
                for(int k=0;k<6;k++){
                    float m=.5*(prev+t);
                    if(shape(eye+ray*m)<0.)t=m;else prev=m;
                }
            }
            hit=true;break;
        }
        if(t>7.||x.y<0.)break;
        prev=t; t+=blank(x)>.001?d*.99:d*.21;
    }
    float phase=6.2831853*fract(uTime/3.);
    float az=1.25*cos(phase);
    vec3 L=normalize(vec3(sin(az),.79+.25*sin(phase),cos(az)));
    if(uLightMode==2)L=normalize(vec3(-1,.23+.135*sin(phase),.21+.31*cos(phase)));
    if(uLightMode==3)L=normalize(vec3(.81*cos(phase),.61+.2*sin(phase),-1));
    if(!hit){
        vec3 p=eye+ray*(-eye.y/min(ray.y,-.0001));
        float r=length(p.xz);
        float contact=max(0.,r-.45);
        float ao=(1.-.83*exp(-contact*24.))*(1.-.46*exp(-3.*contact));
        float beam=exp(-.31*dot(p.xz+vec2(.68,.16),p.xz+vec2(.68,.16)));
        float grain=fbm3(p*6.)+.23*n(p*164.);
        return vec3(.073,.087,.085)*(.8+.36*grain)*ao*(.23+beam*(.16+1.58*shadeFloor(p,L)*L.y))+.003;
    }
    vec3 p=eye+t*ray,V=-ray;
    vec3 f=tissue(p);
    vec3 N=normalAt(p,close?.00055:.0012);
    // The torn lining varies more strongly than the sanded outer skin.
    float grain=n(p*205.);
    vec3 flakes=vec3(grain,n(p*211.+31.),n(p*197.+16.));
    N=normalize(N+flakes*(.18+.79*smoothstep(.23,.42,max(f.x,f.y))));
    float grit=n(p*419.);
    vec2 cell=voronoi3D(p*350.);
    float wall=1.-smoothstep(.035,.20,cell.y);
    float bark=p.x+.09*p.z*p.z+.071*n(p*2.3)+.011*n(p*10.)+.002*f.z;
    float late=smoothstep(.22,.49,n(vec3(bark*16.,p.yz*1.8))+.14*n(vec3(bark*52.,p.yz*3.)));
    float seam=abs(n(vec3(bark*8.+3.,p.yz*.65))+.04*f.z+.018*grain);
    float fibre=n(vec3(bark*125.,p.yz*13.));
    float mottling=fbm3(p*10.)-.47;
    float split=max(f.x,f.y-.055)+.101*grain+.044*grit;
    float pit=smoothstep(.234,.366,split);
    float dust=smoothstep(.19,.32,split);
    float value=.52+1.02*mottling+.29*f.z+.52*grain+.39*grit+.22*(wall-.32)-.27*late+.34*fibre-.21*exp(-seam*34.);
    vec3 albedo=mix(vec3(.235,.095,.036),vec3(.77,.509,.268),smoothstep(-.36,1.36,value));
    albedo*=1.-.34*dust;
    albedo=mix(albedo,vec3(.112,.039,.015)*(.9+.72*grain+.65*grit+.44*wall),pit);
    // Fragments of pale tissue interrupt the darker channel infill.
    float chip=smoothstep(.21,.43,n(p*119.)+.52*grain+.31*grit);
    albedo+=vec3(.18,.092,.037)*chip*pit;
    float depth=max(0.,relief(f));
    float ao=exp(-depth*86.)*(1.-.58*exp(-p.y*21.));
    float level=clamp(uOpen,0.,1.)*(.82+.19*mottling+.035*f.z+.073*pit+.034*late);
    float wine=(1.-smoothstep(level-.041,level+.018,p.y))*smoothstep(0.,.04,uOpen);
    float wet=wine*smoothstep(.0,.19,level-p.y);
    albedo=mix(albedo,albedo*vec3(.38,.068,.195)+vec3(.016,.003,.006),wine);
    vec3 rim=normalize(vec3(.64,.53,-.71));
    // Horizon of the pore lip across the finite key.
    float aperture=1.;
    if(depth>.0003){
        for(int i=1;i<=4;i++){
            float h=.0015*float(i*i);
            aperture=min(aperture,smoothstep(-.42,.29,(shape(p+h*L)+.0006)/h));
        }
    }
    float key=orenNayarDiffuse(N,V,L,.69)*mix(.22,1.,aperture);
    vec3 env=vec3(.18,.19,.207)+vec3(.12,.079,.049)*exp(-p.y*3.);
    vec3 light=env+vec3(1.34,1.22,1.08)*key+vec3(.62,.66,.7)*max(0.,dot(N,rim));
    float gloss=ggxSpecular(N,V,L,mix(.88,.38,wet),.028)*max(dot(N,L),0.);
    return (albedo*light+gloss*aperture)*ao+.003;
}
void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec2 h=vec2(.375,.125)/uResolution.y;
    vec3 c=.25*(render(uv+h)+render(uv-h)+render(uv+vec2(-h.y,h.x))+render(uv+vec2(h.y,-h.x)));
    c=acesToneMap(c*.87);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(c,vec3(1./2.2)),1.);
}
