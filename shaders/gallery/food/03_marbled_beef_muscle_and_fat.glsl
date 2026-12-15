#version 300 es
precision highp float;
precision highp int;

// ============================================================================
// 03_marbled_beef_muscle_and_fat.glsl
// Prime Wagyu Ribeye / Striploin Cut — Muscle Fascicles, Branching Intramuscular
// Marbling, Outer Fat Cap, Wet Myoglobin Sheen & Deep Red-Amber Subsurface
// Scattering on a Studio Bench.
//
// Uniforms:
//   uResolution : viewport dimensions in pixels
//   uTime       : elapsed time in seconds
//   uOpen       : 0.0 (USDA Choice) .. 1.0 (A5 Wagyu BMS 12 marbling grade)
//   uLightMode  : 0 = Hero studio, 1 = Neutral grayscale, 2 = Grazing raking,
//                 3 = Backlit / rim
//   uCamMode    : 0 = Hero 3/4 framing, 1 = ~2.5x Macro close-up on fibres & fat
// ============================================================================

uniform vec2  uResolution;
uniform float uTime;
uniform float uOpen;
uniform int   uLightMode;
uniform int   uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;

// ----------------------------------------------------------------------------
// Safe math helpers
// ----------------------------------------------------------------------------
float safeSqrt(float x) { return sqrt(max(x, 0.0)); }
float safePow(float x, float y) { return pow(max(x, 1e-6), y); }
vec3  safePow3(vec3 x, vec3 y) { return pow(max(x, vec3(1e-6)), y); }
vec3  safeNorm(vec3 v) {
    float l2 = dot(v, v);
    return (l2 > 1e-12) ? v * inversesqrt(l2) : vec3(0.0, 1.0, 0.0);
}
vec2  safeNorm2(vec2 v) {
    float l2 = dot(v, v);
    return (l2 > 1e-12) ? v * inversesqrt(l2) : vec2(1.0, 0.0);
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / max(k, 1e-5), 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// ----------------------------------------------------------------------------
// Deterministic procedural hashes & noise (zero external assets)
// ----------------------------------------------------------------------------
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

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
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

float vnoise3(vec3 p) {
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

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = m * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 3; i++) {
        v += a * vnoise3(p);
        p = p * 2.05 + vec3(13.7, 29.3, 47.1);
        a *= 0.5;
    }
    return v;
}

// Hash without Sine adapted from David Hoskins. Smooth union and cellular
// distances after Inigo Quilez. ACES fit by Krzysztof Narkowicz.
// See THIRD_PARTY_NOTICES.md and credit.md, food/03.
float sq(float a){return a*a;}
float oval(vec2 q,vec2 r){return (length(q/r)-1.)*min(r.x,r.y);}
float outline(vec2 q){
    q.y+=.046*sin(q.x*5.+.1)+.052*q.x;
    q.x+=.055*sin(q.y*6.);
    float body=oval(q+vec2(.095,0),vec2(.651,.473));
    float tail=oval(rot2(.28)*(q-vec2(.412,-.066)),vec2(.383,.262));
    return smin(body,tail,.105);
}
// Interior margin of the cap muscle
float eye(vec2 q){
    q.y+=.044*sin(q.x*5.)+.073*q.x;
    return oval(q+vec2(.067,-.122),vec2(.555,.342));
}
float steak(vec3 p){
    vec2 q=p.xz;
    float d=outline(q)+.054*(vnoise2(q*6.+21.)-.5)+.024*(vnoise3(p*14.)-.5)
           +.010*(vnoise3(p*39.)-.5)+.016*sq((p.y-.104)*9.);
    float seam=eye(q)+.022*(vnoise2(q*12.)-.5);
    float top=.238+.027*(vnoise2(q*4.)-.5)+.011*(vnoise2(q*16.)-.5)
             +.005*(vnoise2(q*47.)-.5)-.014*exp(-sq(seam/.031))-.019*smoothstep(.47,.78,q.x);
    float b=.022+.022*vnoise2(q*9.);
    vec2 w=vec2(d,max(-p.y,p.y-top))+b;
    return min(max(w.x,w.y),0.)+length(max(w,0.))-b;
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.001;
    return safeNorm(k.xyy*steak(p+k.xyy*e)+k.yyx*steak(p+k.yyx*e)
                  +k.yxy*steak(p+k.yxy*e)+k.xxx*steak(p+k.xxx*e));
}
float shadow(vec3 p,vec3 l){
    float vis=1.,t=.009;
    for(int i=0;i<36;i++){
        float h=steak(p+t*l);
        vis=min(vis,3.4*h/t);
        if(h<.0003||t>.36/l.y)break;
        t+=max(.006,.72*h);
    }
    return smoothstep(0.,1.,vis);
}
float borders(vec2 x){
    vec2 a=floor(x),b=fract(x);
    float near=5.,second=5.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 g=vec2(i,j);
        vec2 r=g+.12+.76*hash22(g+a)-b;
        float d=dot(r,r);
        second=min(second,max(near,d));
        near=min(near,d);
    }
    return sqrt(second)-sqrt(near);
}
vec3 tissue(vec3 p,vec3 n,vec3 v,vec3 l,float vis){
    float grade=clamp(uOpen,0.,1.);
    vec2 q=p.xz;
    float fleck=vnoise3(p*195.);
    float lump=fbm3(p*28.);
    float swell=fbm3(p*9.+42.);
    float rough=.061*(swell-.44)+.032*(lump-.44)+.007*(fleck-.5);
    float seam=eye(q)+rough;
    float kernel=oval(rot2(.23)*(q-vec2(.35,-.16)),vec2(.137,.077))+rough;
    float edgeZone=1.-smoothstep(-.24,.14,q.y-.32*q.x);
    float cap=outline(q)+mix(-.052,.071+.022*grade,edgeZone)+rough;
    float ribbon=.005+.026*sq(swell)+.009*grade;
    float fatD=min(min(abs(seam)-ribbon+.039*smoothstep(.23,.38,q.y),kernel),-cap+.014);
    float mantle=1.-smoothstep(-.004,.005,fatD);
    // Transect obliquely inclined bundles across the short loin.
    float angle=(seam>0.)?-.43+.74*q.x:.48-.33*q.y;
    vec2 uv=rot2(angle)*(q+vec2(.21,-.08)*(p.y-.22));
    uv+=.102*(vec2(fbm3(p*5.),fbm3(p*5.+15.))-.44)
        +.019*(vec2(fbm3(p*29.),lump)-.44);
    // Fat follows the bundle margins only where lobules have accumulated.
    vec3 grain=vec3(uv,p.y);
    float buds=fbm3(grain*vec3(82.,164.,61.));
    float curd=vnoise3(p*477.);
    float small=.22*(buds-.44)+.11*(fleck-.5)+.066*(curd-.5);
    vec2 strands=uv+.012*vec2(buds-.44,fbm3(grain*87.)-.44);
    float mainEdge=borders(strands*vec2(7.,14.));
    float minor=borders(strands*vec2(17.,38.)+12.);
    float depot=fbm3(vec3(uv*vec2(18.,34.),p.y*10.));
    float branch=min(mainEdge-.66*(depot-.47)-.108*grade,
                     minor-.65*(swell+lump*.45-.76)-.123*grade)-small;
    float web=1.-smoothstep(-.054,.081,branch);
    float fat=max(mantle,web);
    float fiber=vnoise3(grain*vec3(195.,593.,74.));
    float bundles=fbm3(grain*vec3(51.,109.,24.));
    float tint=clamp(.48+1.05*(swell-.44)+.82*(bundles-.46)+.39*(fiber-.5)+.29*(buds-.44)+.22*(curd-.5),0.,1.);
    vec3 lean=mix(vec3(.071,.0035,.006),vec3(.53,.054,.046),tint*tint);
    vec3 ivory=mix(vec3(.53,.29,.18),vec3(1.,.85,.65),smoothstep(.05,.74,lump+.36*(buds-.44)+.21*(curd-.5)));
    vec3 albedo=mix(lean,ivory,fat);
    // Slopes in object space avoid 2x2 pixel blocks in wet reflections.
    vec3 u=vec3(cos(angle),0,sin(angle)),w=vec3(-u.z,0,u.x);
    vec3 slope=(vec3(fleck,curd,buds)-vec3(.5,.5,.44))*.29;
    slope+=(u*(bundles-.44)*.34+w*(fiber-.5)*.48)*(1.-.67*fat);
    slope+=.19*(vec3(lump,swell,vnoise3(p*62.))-vec3(.44,.44,.5));
    vec3 m=safeNorm(n+slope-n*dot(n,slope));
    float light=max(0.,dot(m,l));
    float fill=max(0.,dot(m,normalize(vec3(.7,.52,.6))));
    float ao=(.26+.74*smoothstep(0.,.125,p.y))*(1.-.23*exp(-sq(fatD/.007)));
    vec3 col=albedo*(.134+.27*fill+(.19+light*.93)*vis)*ao;
    col+=vec3(.048,.002,.001)*(1.-fat)*smoothstep(.0,.22,p.y)*(1.-light);
    float spec=max(0.,dot(m,safeNorm(l+v)));
    float wet=.29+.84*vnoise3(p*39.);
    col+=vis*light*wet*mix(.46,.34,fat)*(pow(spec,175.)+.084*pow(spec,25.));
    col+=vec3(.04,.046,.057)*pow(max(0.,dot(m,normalize(vec3(.86,.48,.18)))),20.)*ao;
    return col;
}
vec3 render(vec2 pos){
    vec2 uv=(pos-.5*uResolution)/max(1.,uResolution.y);
    bool macro=uCamMode==1;
    vec3 target=macro?vec3(.086,.238,-.035):vec3(.015,.105,-.009);
    vec3 view=normalize(vec3(.34,1.13,1.));
    vec3 right=normalize(cross(vec3(0,1,0),view)),up=cross(view,right);
    vec3 ro=target+view*3.;
    vec3 rd=normalize(-3.*view+(right*uv.x+up*uv.y)*(macro?.495:1.395));
    float floorT=-ro.y/rd.y,t=(.285-ro.y)/rd.y;
    bool hit=false;
    for(int i=0;i<108;i++){
        if(t>=floorT)break;
        float h=steak(ro+t*rd);
        if(h<.00018){hit=true;break;}
        t+=.54*h;
    }
    vec3 p=ro+rd*(hit?t:floorT);
    vec3 n=hit?normalAt(p):vec3(0,1,0);
    float phase=2.*PI*fract(uTime/3.);
    vec3 lamp=vec3(1.36*cos(phase),1.58+.44*sin(phase),-1.25+.34*sin(phase));
    if(uLightMode==2)lamp=vec3(-1.86,.51,-.55+sin(phase));
    if(uLightMode==3)lamp=vec3(.7*cos(phase),.79,-2.);
    vec3 l=normalize(lamp-p);
    float vis=shadow(p+n*.004,l);
    vec3 c=vec3(0);
    if(hit)c=tissue(p,n,-rd,l,vis);
    if(!hit){
        float d=outline(p.xz);
        float stone=.42*fbm2(p.xz*6.)+.36*fbm2(p.xz*48.)+.22*vnoise2(p.xz*360.);
        c=vec3(.054,.061,.066)*(.32+stone*1.44)*(.28+.72*vis)
          *(.22+.78*smoothstep(-.025,.156,d))*(1.-.61*smoothstep(.38,1.45,length(p.xz)));
    }
    c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    return .016+.974*pow(c,vec3(.45455));
}
void main(){
    vec2 p=gl_FragCoord.xy;
    fragColor=vec4(.5*(render(p+vec2(.23,.17))+render(p-vec2(.23,.17))),1.);
}
