#version 300 es
// Board-formed architectural concrete | dimensions in metres
// Hash after David Hoskins, smooth union after Inigo Quilez,
// ACES filmic fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-urban-lib-02-board-formed-architectural-concrete
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// -----------------------------------------------------------------------------
// Hash & Procedural Noise
// -----------------------------------------------------------------------------

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}


float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = rot * p * 2.04 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

// Returns vec2(minDist, cellId)
vec2 voronoi2(vec2 x) {
    vec2 n = floor(x);
    vec2 f = fract(x);
    float md = 8.0;
    float id = 0.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = hash22(n + g);
            vec2 r = g + o - f;
            float d = dot(r, r);
            if (d < md) {
                md = d;
                id = hash12(n + g + vec2(13.3, 7.1));
            }
        }
    }
    return vec2(sqrt(md), id);
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// -----------------------------------------------------------------------------
// Architectural Concrete Specimen Parameters
// -----------------------------------------------------------------------------

const vec3 SLAB_HALF = vec3(0.86, 0.72, 0.155);
const vec3 SLAB_CENTER = vec3(0.0, 0.72, 0.0);
const float PLANK_H = 0.18; // 8 planks exactly = 1.44m tall


vec2 nearestCone(vec2 uv) {
    float colX = clamp(round(uv.x / 0.54), -1.0, 1.0) * 0.54;
    float rowY = (uv.y < 0.72) ? 0.45 : 0.99;
    return vec2(colX, rowY);
}


float D_GGX(float NoH, float r) {
    float a = r * r;
    float a2 = a * a;
    float d = (NoH * NoH) * (a2 - 1.0) + 1.0;
    return a2 / (3.14159265 * d * d + 1e-6);
}

float V_SmithGGX(float NoV, float NoL, float r) {
    float a = r * r;
    float a2 = a * a;
    float gv = NoL * sqrt(NoV * NoV * (1.0 - a2) + a2);
    float gl = NoV * sqrt(NoL * NoL * (1.0 - a2) + a2);
    return 0.5 / (gv + gl + 1e-5);
}

vec3 F_Schlick(float VoH, vec3 F0) {
    return F0 + (1.0 - F0) * pow(clamp(1.0 - VoH, 0.0, 1.0), 5.0);
}

vec3 evalDirectLight(vec3 N, vec3 V, vec3 L, vec3 lightCol, vec3 albedo, float roughness, float metallic) {
    float NoL = max(dot(N, L), 0.0);
    if (NoL <= 0.0) return vec3(0.0);
    float NoV = max(dot(N, V), 0.001);
    vec3 H = normalize(V + L);
    float NoH = max(dot(N, H), 0.0);
    float VoH = max(dot(V, H), 0.0);

    vec3 F0 = mix(vec3(0.04), albedo, metallic);
    float D = D_GGX(NoH, roughness);
    float Vis = V_SmithGGX(NoV, NoL, roughness);
    vec3 F = F_Schlick(VoH, F0);

    vec3 kD = (1.0 - F) * (1.0 - metallic);
    vec3 diff = kD * albedo / 3.14159265;
    vec3 spec = D * Vis * F;

    return (diff + spec) * lightCol * NoL;
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}


float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float noiseC(vec2 p){return vnoise2(p)-.5;}

// Cast body and six tapered pockets. The tie caps penetrate the seats by 2 mm.
float body(vec3 p){
    vec3 a=abs(p-SLAB_CENTER)-SLAB_HALF;
    float d=max(max(a.x,a.y),a.z);
    d=smax(d,(a.x+a.z+.017)*.707107,.002);
    d=smax(d,(p.y-1.44+max(a.x,a.z)+.017)*.707107,.002);

    float r=length(p.xy-nearestCone(p.xy));
    float z=-a.z;
    float pocket=max((r-.040+.57*z)*.868,z-.035);
    d=smax(d,-pocket,.002);
    float cap=smax(r-.018,abs(z-.033)-.004,.0012);
    return min(d,cap+.0015*(1.-smoothstep(.002,.006,r)));
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);float e=.00022;
    return normalize(k.xyy*body(p+k.xyy*e)+k.yyx*body(p+k.yyx*e)
        +k.yxy*body(p+k.yxy*e)+k.xxx*body(p+k.xxx*e));
}
float shadow(vec3 p,vec3 L){
    float t=.0006,vis=1.;
    for(int i=0;i<42;i++){
        float d=body(p+t*L);
        vis=min(vis,5.5*d/t);
        if(vis<.001 || t>4.)break;
        t+=max(.0001,d*.75);
    }
    return smoothstep(0.,1.,vis);
}

// A negative mould of sawn softwood. A branch deflects the fibres on
// both sides; grain spacing depends on the offset of the cut from the pith.
struct Cast {float h;float tone;float voids;float stone;};
Cast casting(vec2 p,float face,float weather){
    float row=clamp(floor(p.y/.18),0.,7.);
    float y=p.y-.18*(row+.5);
    float joint=row==1.?-.327:row==4.?.392:row==6.?-.196:4.;
    float id=row*2.+step(joint,p.x);
    float seed=hash11(52.7*id+7.3);
    float seam=min(min(abs(p.x-joint),abs(p.y-clamp(round(p.y/.18),1.,7.)*.18)),1.);
    float sand=noiseC(mat2(.8,.6,-.6,.8)*p*523.);
    float leak=noiseC(vec2(p.x*41.,p.y*62.));
    float fin=(1.-smoothstep(.00035,.0029+.001*leak,seam+.0008*sand))*(.76+.46*leak);
    vec2 k=vec2(p.x-.69*(2.*hash11(id*8.78+3.2)-1.),y-.102*(hash11(id*17.3+.8)-.5));
    if(id==3.)k=vec2(p.x+.108,y-.015);
    float rad=length(k*vec2(.68,1.));
    float knot=(id==3.?1.:step(.46,hash11(id*3.81+7.2)))*exp(-sq(rad/.032));
    float x=p.x+seed*26.;
    float g=y+.014*noiseC(vec2(x*1.7,seed))+.006*noiseC(vec2(x*4.,y*8.))
          +.0012*noiseC(p*vec2(18.,40.))+k.y*knot*1.65;
    float ring=length(vec2(g+.26*(seed-.5),.034+.018*noiseC(vec2(x*1.8,2.))));
    float annual=ring*152.+1.5*noiseC(vec2(2.*x,ring*39.));
    float late=smoothstep(.13,.91,sin(6.283185*annual))-.32;
    float fibres=noiseC(vec2(x*10.,g*362.))+.65*noiseC(vec2(x*41.,g*704.));
    float grain=(.41*late+fibres)*(.64+.94*noiseC(vec2(x*4.,g*23.)))*(.78+.55*noiseC(p*38.))-.52*knot+.30*knot*sin(rad*1170.);
    vec2 large=voronoi2(p*24.+3.+.024*sand);
    vec2 small=voronoi2(p*91.-8.+.09*sand);
    float cloud=fbm2(p*5.1+12.);
    float cluster=.21*(cloud-.45)+.13*exp(-seam*79.);
    float pits=(1.-smoothstep(.025,.07+.084*hash11(large.y*83.),large.x))*step(.90-cluster,large.y)
             + (1.-smoothstep(.0,.082+.19*hash11(35.*small.y),small.x))*step(.89-cluster,small.y);
    float h=face*(.00066*grain+.0015*fin+.0018*(seed-.5)*smoothstep(0.,.003,seam));
    float tone=1.+face*(.21*(seed-.5)+.16*grain+.13*fin-.12*exp(-seam*125.));
    float stone=0.;
    if(weather>0. && p.y<.29){
        float mask=smoothstep(.54,.78,cloud+.3*noiseC(p*39.)+.28*(1.-smoothstep(.03,.26,p.y)))*weather*(1.-smoothstep(.22,.28,p.y));
        vec2 gravel=voronoi2(p*53.+.12*sand);
        stone=mask*(1.-smoothstep(.22,.51,gravel.x));
        h+=.0026*stone-.004*mask;
        tone+=stone*(.36+.52*gravel.y)-.61*mask;
    }
    return Cast(h+.00029*sand-.00185*pits,tone-.48*pits,pits,stone);
}

vec3 render(vec2 uv){
    float phase=6.28318530718*fract(uTime/3.);
    bool closeUp=uCamMode==1;
    vec3 target=closeUp?vec3(-.012,.356,.155):vec3(.035,.684,0);
    vec3 eye=closeUp?vec3(.27,.56,1.14):vec3(2.48,1.97,4.58);
    vec3 fw=normalize(target-eye),rt=normalize(cross(fw,vec3(0,1,0)));
    float focus=closeUp?2.65:2.52;
    vec3 ray=normalize(focus*fw+rt*uv.x+cross(rt,fw)*uv.y);
    float floorT=ray.y<-.0001?-eye.y/ray.y:100.;
    float t=closeUp?.92:4.15;
    bool hit=false;
    for(int i=0;i<96;i++){
        float d=body(eye+t*ray);
        if(d<.000032){hit=true;break;}
        t+=d*.93;
        if(t>min(floorT,6.5))break;
    }
    vec3 p=eye+ray*(hit?t:min(floorT,25.));
    vec3 N=hit?normalAt(p):vec3(0,1,0);
    vec3 n=N;
    float ao=1.,rough=.83;
    vec3 base;
    if(hit){
        bool side=p.x>.846;
        bool top=p.y>1.427;
        vec2 a=top?p.xz+2.:side?vec2(2.-p.z,p.y):p.xy;
        float r=length(p.xy-nearestCone(p.xy));
        float depth=.155-p.z;
        float pocket=(1.-smoothstep(.038,.042,r))*smoothstep(.0001,.002,depth);
        float castMask=(1.-pocket)*(top?0.:smoothstep(.72,.98,max(N.x,N.z)));
        float w=clamp(uOpen,0.,1.)*(top?0.:1.);
        float e=closeUp?.00038:.0012;
        Cast c=casting(a,castMask,w);
        vec2 grad=vec2(casting(a+vec2(e,0),castMask,w).h-casting(a-vec2(e,0),castMask,w).h,
                       casting(a+vec2(0,e),castMask,w).h-casting(a-vec2(0,e),castMask,w).h)/ (2.*e);
        vec3 slope=top?vec3(grad.x,0,grad.y):side?vec3(0,grad.y,-grad.x):vec3(grad,0);
        n=normalize(N-(slope-dot(N,slope)*N)*(1.-.84*pocket));
        float cloud=fbm2(a*4.2+5.)-.47;
        float lime=fbm2(a*23.+8.)-.47;
        float grit=noiseC(a*287.)+.74*noiseC(a*683.)+.77*noiseC(a*1591.);
        base=mix(vec3(.245,.247,.243),vec3(.42,.39,.342),sat(.54+cloud*1.34+lime));
        base*=max(.12,c.tone+.36*lime+.36*grit+.21*noiseC(a*102.));
        base=mix(base,vec3(.255,.221,.18)*(1.+.42*grit),pocket*smoothstep(.027,.029,depth)*(1.-smoothstep(.017,.019,r)));
        rough-=.19*pocket+.12*c.stone;
        ao=(1.-.48*pocket*sat(depth/.029))*(1.-.4*c.voids)*(1.-.63*exp(-p.y*18.));
        if(w>0.){
            float drip=0.;
            for(int i=0;i<2;i++){
                vec2 k=a-vec2(.54*clamp(round(a.x/.54),-1.,1.),.45+float(i)*.54);
                float strength=hash12(round((a-k)*100.)+4.);
                float width=.008+.012*strength+.032*abs(k.y);
                drip+=(.43+.65*strength)*exp(-sq((k.x+.014*noiseC(a*17.))/width))
                     *smoothstep(.033,.040,-k.y)*(1.-smoothstep(.06,.24+.25*strength,-k.y));
            }
            float streak=fbm2(a*vec2(24.,2.));
            float rain=sat(drip*(.6+streak)+smoothstep(.32,.76,streak)*smoothstep(.91,1.44,p.y)+.6*exp(-p.y*12.));
            base*=1.-.64*w*rain;
            base+=w*.085*smoothstep(.15,.36,rain)*(1.-smoothstep(.36,.48,rain))*sat(.5+3.*lime);
        }
    }else{
        float dist=length(max(abs(p.xz)-SLAB_HALF.xz,0.));
        ao=(1.-.93*exp(-dist*23.))*(1.-.58*exp(-dist*3.));
        base=vec3(.073,.087,.102)*(.80+.43*fbm2(p.xz*3.)+.11*noiseC(p.xz*154.));
    }
    vec3 lamp=vec3(2.32*cos(phase),3.4+.62*sin(phase),1.28+.45*sin(phase));
    if(uLightMode==2)lamp=vec3(-3.,2.7+sin(phase),.61+.19*cos(phase));
    if(uLightMode==3)lamp=vec3(2.*cos(phase),3.,-1.8+.5*sin(phase));
    vec3 L=normalize(lamp-p);
    float visibility=dot(N,L)>0.?shadow(p+N*.00035,L):0.;
    float power=5.65/(1.+.065*dot(lamp-p,lamp-p));
    visibility*=smoothstep(0.,.11,dot(N,L));
    vec3 col=evalDirectLight(n,-ray,L,vec3(1.08,1.,.87)*power,base,rough,0.)*visibility;
    col*=hit?1.:sqrt(ao);
    col+=base*vec3(.13,.152,.185)*ao*(.86+.33*n.y);
    col+=evalDirectLight(n,-ray,normalize(vec3(.65,.42,-.54)),vec3(.36,.47,.56),base,rough,0.)*ao;
    if(!hit)col=mix(col,vec3(.015,.021,.029)*(1.+.55*ray.y-.44*ray.x),smoothstep(.75,4.5,length(p.xz)));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return pow(acesToneMap(max(col,0.)),vec3(1./2.2));
}
void main(){
    vec2 uv=gl_FragCoord.xy-.5*uResolution;
    float h=min(uResolution.y,uResolution.x*.81);
    vec2 d=vec2(.23,-.24);
    fragColor=vec4(.5*(render((uv+d)/h)+render((uv-d)/h)),1.);
}
