#version 300 es
// Urban 03 | Road marking, optical test coupon
// Hoskins hash, Narkowicz ACES fit, Quilez distance blends and normal stencil.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-urban-lib-03-retroreflective-road-paint-beads
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// -----------------------------------------------------------------------------
// Constants & Hashing
// -----------------------------------------------------------------------------
const float PI = 3.14159265359;
const float COUPON_H = 0.156;
const vec2 COUPON_HALF = vec2(0.61, 0.445);
const float STRIPE_ANGLE = 0.16;
const float STRIPE_HALF_W = 0.154;
const float STRIPE_THICK = 0.016;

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

vec3 hash32(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}

float valueNoise(vec2 p) {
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
    mat2 rot = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 4; i++) {
        v += a * valueNoise(p);
        p = rot * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

// Voronoi returning (F1 dist, F2 - F1 edge dist, cell ID hash)
vec3 voronoi(vec2 x) {
    vec2 n = floor(x);
    vec2 f = fract(x);
    float md1 = 8.0;
    float md2 = 8.0;
    float id = 0.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = hash22(n + g);
            vec2 r = g + o - f;
            float d = dot(r, r);
            if (d < md1) {
                md2 = md1;
                md1 = d;
                id = hash12(n + g + vec2(13.7, 7.3));
            } else if (d < md2) {
                md2 = d;
            }
        }
    }
    return vec3(sqrt(md1), sqrt(md2) - sqrt(md1), id);
}

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// -----------------------------------------------------------------------------
float D_GGX(float NdotH, float rough) {
    float a = rough * rough;
    float a2 = a * a;
    float d = NdotH * NdotH * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d + 1e-6);
}

float G_Smith(float NdotV, float NdotL, float rough) {
    float r = rough + 1.0;
    float k = (r * r) * 0.125;
    float gv = NdotV / (NdotV * (1.0 - k) + k);
    float gl = NdotL / (NdotL * (1.0 - k) + k);
    return gv * gl;
}

vec3 F_Schlick(float cosTheta, vec3 F0) {
    return F0 + (1.0 - F0) * pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
}

vec3 evalDirectPBR(vec3 N, vec3 V, vec3 L, vec3 lightCol, vec3 albedo, float rough, vec3 F0) {
    vec3 H = normalize(V + L);
    float NdotL = max(dot(N, L), 0.0);
    float NdotV = max(dot(N, V), 0.001);
    float NdotH = max(dot(N, H), 0.0);
    float HdotV = max(dot(H, V), 0.0);

    float D = D_GGX(NdotH, rough);
    float G = G_Smith(NdotV, NdotL, rough);
    vec3 F = F_Schlick(HdotV, F0);

    vec3 spec = (D * G * F) / (4.0 * NdotV * NdotL + 1e-4);
    vec3 kD = (1.0 - F);
    return (kD * albedo / PI + spec) * lightCol * NdotL;
}

// -----------------------------------------------------------------------------
// ACES Tone Mapping (Safe Hero Lum 12-245, 0% Clipped/Black)
// -----------------------------------------------------------------------------
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    vec3 m = (x * (a * x + b)) / (x * (c * x + d) + e);
    // Smooth highlight rolloff asymptoting below ~0.91 linear (~244/255 sRGB)
    m = m / (1.0 + max(m - 0.80, 0.0) * 0.55);
    return clamp(m, 0.0, 0.915);
}

// -----------------------------------------------------------------------------
// Two grades of fractured aggregate. Fine chips fill voids between coarse chips.
vec3 rock(vec2 p){
    vec2 q=p+.005*vec2(valueNoise(p*138.),valueNoise(p*117.+8.));
    vec3 a=voronoi(q*29.), b=voronoi(rot2(.7)*q*79.);
    float coarse=smoothstep(.035,.20,a.y-.22*a.x+.08*a.z);
    float fine=smoothstep(.025,.21,b.y-.12*b.x);
    float h=mix(.44*fine,.51+.38*a.z,coarse);
    return vec3(h,mix(b.z,a.z,coarse),coarse+.72*fine*(1.-coarse));
}
float edge(vec2 p){
    vec2 q=rot2(STRIPE_ANGLE)*p;
    float w=STRIPE_HALF_W+.010*(valueNoise(q*22.)-.5)+.004*(valueNoise(q*120.)-.5);
    return smax(abs(q.x)-w,abs(p.y)-.428,.009);
}
float film(vec2 p){
    vec2 q=rot2(STRIPE_ANGLE)*p;
    return COUPON_H+STRIPE_THICK+.0016*(valueNoise(q*vec2(76.,12.))-.5)
         +.002*(valueNoise(q*16.)-.5)+.00045*(valueNoise(q*218.)-.5);
}
float sqEdge(float x){return x*x*51000.;}
vec2 scene(vec3 p){
    vec2 q=abs(p.xz)-COUPON_HALF;
    float side=smax(q.x,q.y,.006);
    float y=p.y-COUPON_H;
    float base=smax(side,-p.y,.007);
    if(y<-.028)return vec2(base,0.);
    float h=.008*(rock(p.xz).x-.5)+.002*(valueNoise(p.xz*270.)-.5);
    float d=smax(base,max(y-h,(side+y+.012-h*.52)*.7071),.003);
    if(abs(p.x)<.25 && y>-.014){
        float e=edge(p.xz);
        float cap=film(p.xz)+.0012*exp(-sqEdge(e+.009));
        float paint=smax(e-.006*smoothstep(0.,.018,cap-p.y),p.y-cap,.011);
        if(paint<d)return vec2(paint,1.);
    }
    return vec2(d,0.);
}
vec3 normalAt(vec3 p){
    const vec2 k=vec2(1.,-1.);
    float e=uCamMode==1?.00032:.0006;
    return normalize(k.xyy*scene(p+k.xyy*e).x+k.yyx*scene(p+k.yyx*e).x+
                     k.yxy*scene(p+k.yxy*e).x+k.xxx*scene(p+k.xxx*e).x);
}
float shadow(vec3 p,vec3 l){
    float t=.002,vis=1.;
    for(int i=0;i<42;i++){
        vec3 a=p+l*t;
        if(a.y>.18)break;
        float d=scene(a).x;
        vis=min(vis,6.*d/t);
        if(vis<.01)break;
        t+=max(.001,d*.78);
    }
    return clamp(vis,0.,1.);
}
float sq(float x){return x*x;}
const float pitch=.0145;
vec2 site(vec2 id){return id+.09+.82*hash22(id+12.86);}
// Each disk fits inside its nearest-neighbour half distance.
float radius(vec2 id,vec2 c){
    float r=.19+.26*hash12(id+81.);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        if(i==0 && j==0)continue;
        r=min(r,.487*length(c-site(id+vec2(i,j))));
    }
    return r*pitch;
}
vec3 glass(vec3 n,vec3 v,vec3 l,float energy,float id){
    float nv=max(0.,dot(n,v));
    vec3 r=reflect(-v,n);
    vec3 thru=refract(-v,n,1./1.68);
    vec3 rear=n-2.*dot(n,thru)*thru;
    float focus=exp(-13.*max(0.,1.+dot(rear,l)));
    float pupil=smoothstep(.09,.64,nv);
    vec3 amber=vec3(.92,.43,.038);
    vec3 backing=amber*(.014+.14*pupil+.72*focus)*(.45+.55*n.y);
    vec3 env=mix(amber*.18,vec3(.018,.034,.068),smoothstep(-.3,.04,r.y));
    env+=vec3(.64,.83,1.)*smoothstep(.66,.82,r.y);
    env+=vec3(1.,.96,.82)*12.*smoothstep(.94,.99,dot(r,l));
    env+=vec3(.68,.84,1.)*8.*smoothstep(.86,.94,-r.z)*smoothstep(.05,.18,r.y);
    // A bright band of yellow binder is visible around the internal pupil.
    backing+=amber*.36*exp(-sq((nv-.59)*8.))*smoothstep(.1,.7,n.y);
    env+=vec3(.52,.79,1.)*3.7*smoothstep(.9,.97,r.x)*smoothstep(.0,.25,r.y);
    vec3 f=F_Schlick(nv,vec3(.064));
    // Finite entrance aperture: suppress marginal rays lost to the paint collar.
    float aperture=smoothstep(.05,.82,n.y)*pow(nv,8.);
    // The scanning lamp pivots close to the lens. Compare its axis to
    // both the observer direction and the refracted backing point.
    float swing=sin(2.*PI*(fract(uTime/3.)-.4));
    vec3 lamp=normalize(v+vec3(.073,.0,-.043)*swing);
    float alignment=exp(-160.*max(0.,1.-dot(lamp,v)));
    float returnGain=energy*alignment*exp(-max(0.,1.+dot(rear,lamp))*94.)*(.23+id)*aperture;
    return mix(backing+vec3(1.,.8,.46)*returnGain*pupil,env,f);
}
vec3 shade(vec2 uv){
    bool macro=uCamMode==1;
    vec3 target=macro?vec3(.098,.171,.026):vec3(0.,.021,0.);
    vec3 view=normalize(macro?vec3(.42,.69,.8):vec3(.58,.86,.91));
    vec3 side=normalize(cross(vec3(0,1,0),view));
    vec3 up=cross(view,side);
    vec3 ro=target+view*(macro?.85:3.55);
    vec3 rd=normalize(-view+(side*uv.x+up*uv.y)*(macro?.265:.356));
    vec3 v=-rd;
    float phase=2.*PI*(fract(uTime/3.)-.4);
    float sweep=sin(phase);
    vec3 l=normalize(vec3(-.68,.89,.26));
    if(uLightMode==2)l=normalize(vec3(-1.,.22,.16));
    if(uLightMode==3)l=normalize(vec3(.12,.42,-1.));
    vec3 key=vec3(2.,1.81,1.56);
    vec3 rim=normalize(vec3(.17,.48,-1.));
    float t=(.184-ro.y)/rd.y;
    float floorT=-ro.y/rd.y;
    vec2 hit=vec2(1.);
    for(int i=0;i<100;i++){
        if(t>=floorT)break;
        hit=scene(ro+t*rd);
        if(hit.x<.000055)break;
        t+=hit.x*.48;
    }
    bool floorHit=t>=floorT || hit.x>.00006;
    vec3 p=ro+rd*(floorHit?floorT:t);
    vec3 n=floorHit?vec3(0,1,0):normalAt(p);
    float sh=shadow(p+.0012*n,l);
    float dist=length(max(abs(p.xz)-COUPON_HALF,0.));
    vec2 q=rot2(STRIPE_ANGLE)*p.xz;
    float beam=exp(-sq((q.y-.50*sweep)/.152)-sq(q.x/.41));
    float open=clamp(uOpen,0.,1.);
    float intensity=mix(beam,.8+.65*beam,open);
    if(uLightMode==1)intensity*=.18;
    if(floorHit){
        float pool=exp(-1.55*dot(p.xz+vec2(.42,-.32),p.xz+vec2(.42,-.32)));
        float ao=.18+.82*smoothstep(0.,.19,dist);
        return vec3(.038,.049,.062)*(.44+pool*1.6)*ao*(.26+.74*sh)*(.87+.2*fbm2(p.xz*18.)+.12*valueNoise(p.xz*590.));
    }
    vec3 albedo;
    float rough,ao=1.;
    if(hit.y<.5){
        bool cut=p.y<.145;
        vec2 st=cut?vec2(p.x+p.z,p.y):p.xz;
        vec3 a=rock(st);
        float grain=fbm2(st*170.)+.35*(valueNoise(st*649.)-.5);
        vec3 stone=mix(vec3(.023,.026,.03),vec3(.12,.117,.11),a.y*a.y);
        if(a.y>.92)stone*=vec3(1.22,1.06,.92);
        albedo=mix(vec3(.013,.015,.019),stone,a.z)*(.36+1.35*grain);
        if(cut)albedo*=1.65;
        ao=(cut?.8:.5+.5*a.x)*smoothstep(-.045,.048,p.y);
        rough=.69-.18*a.z;
        n=normalize(n+.25*(hash32(floor(st*880.))-.5));
    }else{
        float grain=fbm2(q*177.);
        albedo=vec3(.76,.328,.008)*(.64+.56*grain+.14*valueNoise(q*910.));
        rough=.34+.22*grain;
        n=normalize(n+.095*(hash32(floor(q*1190.))-.5));
        // Intersect spherical caps exactly, using the paint hit as a local origin.
        float nearT=0.,seed=0.;
        vec3 gn=vec3(0.);
        vec2 cell=floor(p.xz/pitch);
        for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
            vec2 id=cell+vec2(i,j);
            vec2 c=site(id);
            vec2 pos=c*pitch;
            float h=hash12(id+4.39);
            if(h<.11 || edge(pos)>-.018)continue;
            float r=radius(id,c);
            vec3 oc=p-vec3(pos.x,film(pos)-(.045+.23*h)*r,pos.y);
            float b=dot(oc,rd),disc=b*b-dot(oc,oc)+r*r;
            if(disc>0.){
                float s=-b-sqrt(disc);
                if(s<nearT){nearT=s;gn=normalize(oc+s*rd);seed=h;}
            }
            float gap=length(oc.xz)/r;
            ao=min(ao,.26+.74*smoothstep(.91,1.44,gap));
            float shadeGap=length(oc.xz+.53*r*l.xz)/r;
            ao=min(ao,.57+.43*smoothstep(.82,1.28,shadeGap));
        }
        if(nearT<0.)return glass(gn,v,l,3.8*intensity,seed);
    }
    vec3 col=albedo*vec3(.16,.19,.245);
    col+=evalDirectPBR(n,v,l,key,albedo,rough,vec3(.04))*sh;
    col+=evalDirectPBR(n,v,rim,vec3(.61,.76,1.1),albedo,rough,vec3(.04));
    col+=albedo*intensity*.32*max(dot(n,v),0.);
    return col*ao;
}
void main(){
    vec3 c=vec3(0.);
    for(int i=0;i<2;i++){
        vec2 offset=(float(i)-.5)*vec2(.51,.41);
        vec2 uv=(gl_FragCoord.xy+offset-.5*uResolution)/uResolution.y;
        c+=.5*acesToneMap(shade(uv));
    }
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(max(c,vec3(.0016)),vec3(1./2.2)),1.);
}
