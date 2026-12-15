#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Tactile paving | 250 mm polymer insert. Dimensions in millimetres.
// Hash without Sine (David Hoskins), polynomial smooth minimum (Inigo Quilez),
// ACES fit (Krzysztof Narkowicz). See THIRD_PARTY_NOTICES.md and
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-urban-lib-07-tactile-paving-truncated-domes
const float PI=3.14159265;
float age,px;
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

float noise2D(vec2 p) {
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
    for (int i = 0; i < 5; i++) {
        v += a * noise2D(p);
        p = rot * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}


float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float D_GGX(float NoH, float a) {
    float a2 = a * a;
    float d = (NoH * NoH) * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d + 1e-6);
}

float G_Smith(float NoV, float NoL, float rough) {
    float r = rough + 1.0;
    float k = (r * r) / 8.0;
    float gv = NoV / (NoV * (1.0 - k) + k);
    float gl = NoL / (NoL * (1.0 - k) + k);
    return gv * gl;
}

vec3 F_Schlick(float VoH, vec3 F0) {
    return F0 + (1.0 - F0) * pow(clamp(1.0 - VoH, 0.0, 1.0), 5.0);
}

vec3 evalDirectLight(vec3 N, vec3 V, vec3 L, vec3 lightCol, vec3 albedo, float rough, vec3 F0) {
    float NoL = max(dot(N, L), 0.0);
    if (NoL <= 0.0) return vec3(0.0);

    vec3 H = normalize(V + L);
    float NoV = max(dot(N, V), 0.001);
    float NoH = max(dot(N, H), 0.0);
    float VoH = max(dot(V, H), 0.0);

    float a = max(rough * rough, 0.004);
    float D = D_GGX(NoH, a);
    float G = G_Smith(NoV, NoL, rough);
    vec3 F = F_Schlick(VoH, F0);

    vec3 spec = (D * G * F) / (4.0 * NoV * NoL + 1e-5);
    vec3 kD = (1.0 - F);
    vec3 diff = kD * albedo / PI;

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

float bell(float x){return exp(-x*x);}
float edge(vec2 x){
    vec2 q=abs(x)-120.;
    return length(max(q,0.))+min(max(q.x,q.y),0.)-5.;
}
vec2 cell(vec2 x){return clamp(round(x/50.),-2.,2.);}
vec2 fastener(vec2 x){return abs(x)-117.;}
float hexagon(vec2 q){
    q=abs(q);
    return max(q.y,dot(q,vec2(.8660254,.5)));
}
// Rounded roots, flattened crown and three shallow concentric grip channels.
float surface(vec2 x){
    float e=edge(x);
    if(e>3.)return -.85;
    if(e>-3.)return -.85+.85*smoothstep(0.,2.8,-e)-1.22*bell((e-1.1)/1.1);
    vec2 a=fastener(x);
    float d=length(a);
    if(d<5.9)return -.23*(1.-smoothstep(4.,4.8,d))-.55*bell((d-4.42)/.53)
        -.89*(1.-smoothstep(1.13,1.87,hexagon(a)))-.22*smoothstep(3.55,4.23,d)*(1.-smoothstep(4.3,5.,d));
    vec2 id=cell(x);
    float r=length(x-50.*id);
    float wear=age*(.36+.64*hash12(id+9.));
    float crest=5.1-.21*wear;
    float h=smax(0.,smin(crest,(12.8-r)*1.03,.82),.78);
    float groove=abs(r-clamp(round(r/1.85),1.,3.)*1.85);
    return h-.145*(1.-.7*wear)*bell(groove/.36)-.38*bell((r-14.)/.78)
         -.42*bell((e+6.)/.76)*smoothstep(6.,9.,d);
}
float field(vec3 p){return p.y-surface(p.xz);}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1),s=k*max(.043,.32*px);
    return normalize(k.xyy*field(p+s.xyy)+k.yyx*field(p+s.yyx)+
                     k.yxy*field(p+s.yxy)+k.xxx*field(p+s.xxx));
}
float shadow(vec3 p,vec3 l){
    float v=1.,t=.18;
    for(int i=0;i<58;i++){
        vec3 q=p+l*t;
        if(q.y>5.12)break;
        float d=field(q);
        v=min(v,9.*d/t);
        if(v<.001)break;
        t+=max(.085,.67*d);
    }
    return smoothstep(0.,1.,v);
}
// Moulded traction diamonds, masked out around the rolled roots.
float tread(vec2 x){
    vec2 f=abs(fract(x/3.125)-.5);
    return 1.-smoothstep(.16,.49,f.x+f.y);
}
float stone(vec2 x){
    return noise2D(x*.57)+.48*noise2D(x*1.48)+.22*noise2D(x*3.2);
}
vec3 render(vec2 uv){
    bool macro=uCamMode==1;
    float angle=macro?.64:.48, elevation=macro?.46:.80;
    vec3 V=vec3(sin(angle)*cos(elevation),sin(elevation),cos(angle)*cos(elevation));
    vec3 U=normalize(cross(vec3(0,1,0),V)),W=cross(V,U);
    float span=macro?93.:290.;
    px=span/uResolution.y;
    vec3 target=macro?vec3(34,2,37):vec3(0,1,0)-W*7.-U*4.;
    vec3 ro=target+V*(span*3.6);
    vec3 rd=normalize(uv.x*U+uv.y*W-3.6*V);
    V=-rd;
    float t=(ro.y-5.12)/V.y;
    vec3 p=ro+t*rd;
    for(int i=0;i<100;i++){
        float h=field(p);
        if(h<.003)break;
        t+=.55*h;
        p=ro+t*rd;
    }
    vec2 x=p.xz;
    vec3 N=normalAt(p);
    float e=edge(x),r=length(x-50.*cell(x)),d=length(fastener(x));
    float n=fbm2(.078*x+7.), grit=noise2D(x*2.15), chip=stone(x);
    float coarse=fbm2(.027*x);
    vec3 base,f0=vec3(.038);
    float rough,ao;
    vec2 bump=vec2(0.);
    if(e>0.){
        float aggregate=smoothstep(.92,1.31,chip);
        base=mix(vec3(.037,.046,.053),vec3(.098,.105,.11),aggregate);
        base*= (.47+coarse)*(.62+.76*grit)*(.4+n);
        base*=.58+.42*smoothstep(.34,.67,chip);
        bump=vec2(chip-stone(x+vec2(.29,0)),chip-stone(x+vec2(0,.29)))*.41;
        float seal=1.-smoothstep(2.1,3.1,e);
        base=mix(base,vec3(.018,.016,.015),seal);
        bump*=1.-.85*seal;
        ao=1.-.66*exp(-e*.56);
        rough=.82;
    } else if(d<4.38){
        float socket=1.-smoothstep(1.35,1.84,hexagon(fastener(x)));
        base=vec3(.048,.045,.038);
        f0=vec3(.54,.54,.51);
        rough=.33+.17*grit;
        ao=(1.-.93*socket)*(1.-.72*smoothstep(3.7,4.5,d));
    } else {
        float crown= smoothstep(3.5,5.,p.y);
        float groove=abs(r-clamp(round(r/1.85),1.,3.)*1.85);
        float trap=bell((r-14.)/1.54)+bell((e+6.)/1.02)*smoothstep(6.,9.,d)+bell((d-4.5)/.56);
        float dirt=clamp((.36+.58*age)*trap*(.22+1.45*n)+age*(1.-crown)*smoothstep(.47,.83,n),0.,.95);
        float abrasion=noise2D(mat2(.13,.96,-.04,2.4)*x);
        float wear=crown*(.07+age*.74)*(.24+abrasion)*(.5+coarse);
        base=vec3(.88,.435,.009)*(.81+.21*grit+.14*n);
        base=mix(base,vec3(.9,.66,.28),wear);
        base*=1.-.26*crown*bell(groove/.43);
        base=mix(base,vec3(.049,.033,.019),dirt);
        base*=1.-age*.6*smoothstep(.72,.98,abrasion)*smoothstep(.45,.68,coarse);
        rough=.59-.13*crown-.11*wear+.16*dirt;
        ao=clamp(1.-.42*trap-.22*bell((r-12.9)/2.3)-.27*bell(e/2.),.29,1.);
        float mask=smoothstep(15.,16.5,r)*smoothstep(7.2,9.,-e)*smoothstep(6.,8.,d)*(1.-smoothstep(.32,.76,px));
        float stepSize=max(.13,.57*px);
        vec2 dx=vec2(stepSize,0);
        bump=vec2(tread(x-dx)-tread(x+dx),tread(x-dx.yx)-tread(x+dx.yx))*.115*mask/stepSize;
        base*=1.-.105*mask*(1.-tread(x));
        vec2 grainUV=mat2(3.7,2.1,-2.1,3.7)*x+vec2(.73,-1.22)*p.y;
        bump+=(vec2(noise2D(grainUV),noise2D(grainUV+38.))-.5)*(.11-.05*crown);
        base*=.94+.09*noise2D(grainUV)+.035*chip;
    }
    float phase=6.2831853*fract(uTime/3.);
    float az=-1.44+1.32*sin(phase-2.51);
    float lift=.36+.115*cos(phase-2.51);
    if(uLightMode==2)lift=.185;
    if(uLightMode==3)az+=3.8;
    vec3 L=normalize(vec3(sin(az),lift,cos(az)));
    float vis=shadow(p+.047*N,L);
    N=normalize(N+vec3(bump.x,0.,bump.y));
    vec3 diffuse=base*(vec3(.125,.145,.19)*(.58+.42*N.y)+vec3(.065,.029,.004)*(1.-N.y))*ao;
    vec3 R=reflect(rd,N);
    float sky=smoothstep(-.15,.88,R.y);
    vec3 env=vec3(.035,.05,.075)*sky+vec3(.48,.59,.76)*smoothstep(.79,.99,dot(R,normalize(vec3(.16,.65,-.8))));
    vec3 c=diffuse+env*F_Schlick(max(0.,dot(N,V)),f0)*ao;
    c+=evalDirectLight(N,V,L,vec3(4.7,4.32,3.72),base,rough,f0)*vis;
    return c;
}
void main(){
    age=clamp(uOpen,0.,1.);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec3 col=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(float(i%2),float(i/2))-.5;
        col+=render(uv+mat2(.5,.25,-.25,.5)*offset/uResolution.y)*.25;
    }
    col=acesToneMap(col*(1.-.28*dot(uv,uv)));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(max(col,vec3(0)),vec3(1./2.2)),1.);
}
