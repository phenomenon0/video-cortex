#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// 01_sourdough_open_crumb_alveoli.glsl
// Artisan Sourdough Boule Half-Loaf: Maillard Blistered Crust, Flour-Dusted
// Scoring Ear (Grigne), and Gelatinized Open-Crumb 3D Voronoi Alveoli Network
// ============================================================================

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

float vnoise(vec3 p) {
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
    const mat3 m = mat3(
         0.00,  0.80,  0.60,
        -0.80,  0.36, -0.48,
        -0.60, -0.48,  0.64
    );
    for (int i = 0; i < 3; i++) {
        v += a * vnoise(p);
        p = m * p * 2.03 + vec3(13.1, 7.7, 5.3);
        a *= 0.5;
    }
    return v;
}

float fbm4(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    const mat3 m = mat3(
         0.00,  0.80,  0.60,
        -0.80,  0.36, -0.48,
        -0.60, -0.48,  0.64
    );
    for (int i = 0; i < 4; i++) {
        v += a * vnoise(p);
        p = m * p * 2.02 + vec3(9.2, 5.4, 11.7);
        a *= 0.5;
    }
    return v;
}
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-6);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// ----------------------------------------------------------------------------
// Scene response and model
vec3 acesFilm(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, 1e-5), 0.0, 1.0);
}
// Original study and credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-food-lib-01-sourdough-open-crumb-alveoli
// Hoskins hashes, Quilez smooth blend & tetrahedral gradient, Narkowicz filmic curve.
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float dough(vec3 p,out float lip,out float split){

    float r=length(p.xz*vec2(1.,1.08));
    float crown=p.y-.143+.048*p.x;
    float d=(length(vec2(r,crown*1.78))-.96)*.56;
    float w=fbm3(p*5.1)-.44;
    float s=-p.z-.285+.27*p.x+.24*p.x*p.x+.15*w+.024*(vnoise(p*29.)-.5);
    float mask=smoothstep(.4,.62,p.y)*(1.-smoothstep(.31,.69,abs(p.x+.015)+w*.21));
    lip=mask*exp(-sq((s-.09)/.074));
    split=mask*exp(-sq((s+.087)/.145));
    d+=.063*w+.008*(vnoise(p*41.)-.5)-(.074+.094*w)*lip+.025*split+.043*split*(fbm3(p*vec3(53.,31.,18.)+3.*w)-.43);
    d-=.0037*smoothstep(.57,.91,vnoise(p*83.))*mask;
    return smax(d,-p.y,.092);
}
// Gas domains in coordinates compressed against the hearth.
float air(vec3 p){
    vec3 q=p;
    q.y+=.40*p.x*p.x*smoothstep(.01,.65,p.y)-.14*exp(-p.y*10.);
    q+=.052*vec3(vnoise(q*6.),vnoise(6.*q+17.),vnoise(6.*q-23.));
    q+=.006*(vnoise(q*57.)-.5);
    vec3 a=q*vec3(9.,10.,11.)+8.;
    float d=-1.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++)for(int k=-1;k<=1;k++){
        vec3 g=vec3(i,j,k), id=floor(a)+g;
        vec3 delta=g+.1+.8*hash33(id)-fract(a);
        float radius=.15+.49*sq(hash13(id+14.))+.085*sat(uOpen);
        d=max(d,radius-length(delta));
    }
    float medium=vnoise(mat3(.8,.6,0.,-.48,.64,.6,.36,-.48,.8)*q*38.+11.)+.32*(vnoise(q*74.)-.5);
    return smax(d*.078,(medium-.616+.04*sat(uOpen))*.026,.002);
}
float field(vec3 p){
    float a,b;
    float h=dough(p,a,b);
    float cut=p.z-.0023*(vnoise(p*75.)-.5)-.00085*(vnoise(p*342.)-.5);
    float f=smax(h,cut,.003);
    if(h<-.012 && cut<.008 && p.z>-.22){
        // Fine cut-face pores stop short of the main cavity depth.
        float pore=air(p);
        if(p.z>-.026){
            vec3 micro=p*vec3(98.,121.,112.)+vec3(9.,19.,14.);
            micro.y+=.55*micro.x*p.x;
            float small=vnoise(micro+.52*vnoise(p*76.))+.31*(vnoise(p*235.)-.5);
            pore=smax(pore,min((small-.68)*.009,p.z+.022),.0006);
        }
        pore=min(pore,min(-h-.026,p.z+.2));
        f=smax(f,pore,.0011);
    }
    return f;
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=uCamMode==1?.00036:.00077;
    return normalize(k.xyy*field(p+k.xyy*e)+k.yyx*field(p+k.yyx*e)
        +k.yxy*field(p+k.yxy*e)+k.xxx*field(p+k.xxx*e)+vec3(0,0,1e-9));
}
float shadow(vec3 p,vec3 l){
    float t=.003, v=1.;
    for(int i=0;i<38;i++){
        vec3 q=p+t*l;
        if(q.z>.003 && l.z>0. || q.y>1.)break;
        float h=field(q);
        v=min(v,4.*h/t);
        if(v<=0.)return 0.;
        t+=max(.001,h*.68);
    }
    return smoothstep(.0,1.,v);
}
vec3 render(vec2 xy){
    // A travelling inspection light sweeps across the stationary cut.
    float phase=6.2831853*fract(uTime/3.);
    float angle=1.29*cos(phase);
    vec3 l=normalize(vec3(sin(angle),.77+.33*sin(phase),cos(angle)));
    if(uLightMode==2)l=normalize(vec3(-1.,.22,.14));
    if(uLightMode==3)l=normalize(vec3(.44,.78,-.9));
    bool macro=uCamMode==1;
    vec3 aim=macro?vec3(-.06,.36,0):vec3(0,.29,-.20);
    vec3 eye=normalize(macro?vec3(.16,.15,1):vec3(.39,.59,1));
    vec3 right=normalize(cross(vec3(0,1,0),eye));
    vec3 rd=normalize(xy.x*right+xy.y*cross(eye,right)-2.1*eye);
    vec3 ro=aim+eye*(macro?1.20:3.66);
    float t=(.002-ro.z)/rd.z;
    vec3 p;
    float lastStep=0.;
    bool hit=false;
    for(int i=0;i<228;i++){
        p=ro+t*rd;
        if(p.y<0. || p.z< -1.1)break;
        float d=field(p);
        if(d<0.){
            float low=t-lastStep,high=t;
            for(int j=0;j<5;j++){
                float mid=(low+high)*.5;
                if(field(ro+mid*rd)>0.)low=mid;else high=mid;
            }
            p=ro+high*rd;
        }
        if(d<.000115){hit=true;break;}
        lastStep=d*.51;
        t+=lastStep;
    }
    if(!hit){
        p=ro+rd*min(16.,ro.y/max(.001,-rd.y));
        // Project the solid envelope for a broad penumbra on the stone.
        float dist=max(0.,max(length(p.xz*vec2(1,1.08))-.855,p.z));
        float sh=1.;
        for(int i=1;i<=22;i++){
            float d=.004*float(i*i);
            vec3 v=p+d*l;
            float a,b;
            float edge=max(v.z,dough(v,a,b)+.014-v.y*.04);
            sh=min(sh,smoothstep(-.32,.43,edge/d));
        }
        float grain=fbm4(p*7.)+.24*vnoise(p*163.);
        float dust=smoothstep(.62,.8,grain)*smoothstep(.6,.98,vnoise(p*320.))*exp(-dist*4.);
        vec3 slate=vec3(.045,.049,.051)*(.56+.78*grain)+dust*vec3(.16,.128,.087);
        return mix(slate*(.22+sh*l.y)*(.12+.88*(1.-exp(-dist*12.))),vec3(.012,.015,.019),smoothstep(1.,3.6,length(p)));
    }
    float lip,split;
    float skin=-dough(p,lip,split);
    vec3 n=normalAt(p);
    float fine=vnoise(p*603.);
    float flake=fbm4(p*32.);
    float blister=smoothstep(.62,.86,vnoise(p*83.)+.10*(fine-.5));
    float crack=1.-smoothstep(.0,.066,abs(fbm3(p*vec3(14.,14.,23.))-.41));
    float bake=fbm4(p*7.)+.51*(flake-.45)+.15*blister+.125*crack+lip*.30-split*.21;
    vec3 crust=mix(vec3(.46,.164,.034),vec3(.074,.012,.003),smoothstep(.18,.67,bake));
    float flour=smoothstep(.42,.63,fbm4(p*10.+21.)+.19*(fine-.5))*smoothstep(.06,.47,p.y)*(1.-split)*(1.-lip);
    crust=mix(crust,vec3(.73,.62,.48),flour*.67*(1.-.8*blister));
    float inside=smoothstep(.005,.03,skin+.004*(flake-.5));
    float depth=max(0.,-p.z);
    float cavity=smoothstep(.001,.006,depth);
    vec3 crumb=mix(vec3(.88,.735,.54),vec3(.66,.497,.31),cavity*.83);
    vec3 albedo=mix(crust,crumb,inside)*(.42+.61*flake+.58*fine);
    float sh=shadow(p+n*.0015,l);
    // Bran fragments caught in the walls of the cut.
    float bran=smoothstep(.735,.893,vnoise(p*vec3(173.,392.,208.)+9.*flake));
    albedo*=1.-inside*bran*vec3(.40,.52,.62);
    float ambient=mix(1.,exp(-depth*23.),inside);
    float ao=1.;
    for(int i=1;i<=4;i++){
        float b=.003*float(i*i);
        ao-=.16*sat(1.-field(p+n*b)/b);
    }
    vec3 grainSlope=vec3(fine,vnoise(p*350.+34.),vnoise(p*340.-63.))-.5;
    n=normalize(n+grainSlope*mix(.96,.6,inside));
    float key=max(0.,dot(n,l));
    vec3 fill=vec3(.21,.207,.205)*(.72+.28*n.y);
    vec3 rim=normalize(vec3(.55,.66,-.8));
    float spec=pow(max(0.,dot(n,normalize(l-rd))),26.);
    vec3 color=albedo*(fill*ambient+vec3(1.12,1.,.88)*key*sh+
        .37*max(0.,dot(n,rim))*ambient+vec3(.07,.041,.019))*ao;
    return (color+(.055+.11*inside*cavity)*spec*sh)*(.39+.61*smoothstep(0.,.093,p.y));
}
void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/max(1.,min(uResolution.y,.75*uResolution.x));
    vec2 pixel=vec2(.23,-.28)/uResolution.y;
    vec3 c=pow(.002+.96*acesFilm((render(uv+pixel)+render(uv-pixel))*.5),vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
