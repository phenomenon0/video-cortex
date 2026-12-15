#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;
const float TAU = 6.28318530718;

// -----------------------------------------------------------------------------
// Hash & Procedural Noise
// -----------------------------------------------------------------------------
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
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
    float a = hash12(i + vec2(0.0, 0.0));
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = rot * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

// urban/08 | Cast iron cover, seating ring and rolled aggregate
// Hoskins hash, Quilez distance blends & tetrahedral normal, Narkowicz ACES.
// See THIRD_PARTY_NOTICES.md and credit.md#shader-urban-lib-08-cast-iron-manhole-tread-pattern
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdBox2D(vec2 p, vec2 b) {
    vec2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

float sdRoundBox2D(vec2 p, vec2 b, float r) {
    return sdBox2D(p, b - vec2(r)) - r;
}

// -----------------------------------------------------------------------------
float D_GGX(float NoH, float a) {
    float a2 = a * a;
    float d = (NoH * NoH) * (a2 - 1.0) + 1.0;
    return a2 / max(PI * d * d, 1e-5);
}

float V_SmithGGX(float NoV, float NoL, float a) {
    float a2 = a * a;
    float gv = NoL * sqrt(NoV * NoV * (1.0 - a2) + a2);
    float gl = NoV * sqrt(NoL * NoL * (1.0 - a2) + a2);
    return 0.5 / max(gv + gl, 1e-5);
}

vec3 F_Schlick(float VoH, vec3 F0) {
    return F0 + (1.0 - F0) * pow(clamp(1.0 - VoH, 0.0, 1.0), 5.0);
}

vec3 evalDirectLight(vec3 N, vec3 V, vec3 L, vec3 lightCol, vec3 albedo, float metallic, float roughness, float clearcoat, float clearRough) {
    float NoL = max(dot(N, L), 0.0);
    if (NoL <= 0.0) return vec3(0.0);
    float NoV = max(dot(N, V), 1e-4);
    vec3 H = normalize(V + L);
    float NoH = max(dot(N, H), 0.0);
    float VoH = max(dot(V, H), 0.0);

    vec3 F0 = mix(vec3(0.04), albedo, metallic);
    float a = max(roughness * roughness, 0.008);

    float D = D_GGX(NoH, a);
    float Vis = V_SmithGGX(NoV, NoL, a);
    vec3 F = F_Schlick(VoH, F0);

    vec3 kD = (1.0 - F) * (1.0 - metallic);
    vec3 diff = kD * albedo / PI;
    vec3 spec = D * Vis * F;

    // Rainwater clearcoat specular lobe (when damp/wet)
    if (clearcoat > 0.01) {
        float ac = max(clearRough * clearRough, 0.004);
        float Dc = D_GGX(NoH, ac);
        float Vc = V_SmithGGX(NoV, NoL, ac);
        vec3 Fc = F_Schlick(VoH, vec3(0.025)) * clearcoat;
        spec = mix(spec, spec * (1.0 - Fc) + Dc * Vc * Fc, clearcoat);
    }

    return (diff + spec) * lightCol * NoL;
}

// ACES Filmic Tone Mapping (Narkowicz)
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// All dimensions in radii of approximately 300 mm.
float keyway(vec2 p){
    return sdRoundBox2D(vec2(abs(p.x)-.78,p.y),vec2(.03,.078),.022);
}
// Lay out whole lozenges in individual arcs between the spokes.
// The two arcs containing keyways reserve a central ungrooved land.
float treads(vec2 p,float r){
    if(r<.195 || r>.937)return .024;
    float mid=.27, count=3., span=.041;
    if(r>.35){mid=.433;count=5.;span=.039;}
    if(r>.485){mid=.54;count=6.;}
    if(r>.61){mid=.682;count=8.;span=.038;}
    if(r>.7315){mid=.781;count=9.;}
    if(r>.8305){mid=.88;count=10.;}
    float a=atan(min(p.x,p.y),max(p.x,p.y));
    float end=PI*.25-.024/mid;
    float start=0.;
    if(mid>.6 && p.x>p.y){
        start=.155;
        count=mid<.72?3.:4.;
    }else{
        count*=.5;
    }
    float pitch=(end-start)/count;
    float center=end-(clamp(floor((end-a)/pitch),0.,ceil(count)-1.)+.5)*pitch;
    vec2 q=abs(vec2((a-center)*mid,r-mid));
    return max((q.x*.75+q.y)*.8-span*.95,max(.78*q.x,q.y)-span);
}
float pattern(vec2 p,float r,float hole){
    p=abs(p);
    float ring=min(abs(r-.174)-.016,min(abs(r-.361)-.015,abs(r-.611)-.015));
    float spoke=max(.707107*abs(p.x-p.y)-.014,.17-r);
    float web=smin(ring,spoke,.012);
    web=smin(web,.94-r,.012);
    float mark=max(dot(abs(p-.058),vec2(.707107))-.035,max(p.x,p.y)-.100);
    mark=min(mark,r-.022);
    return min(min(mark,web),min(hole-.035,treads(p,r)));
}
float scene(vec3 p){
    float r=length(p.xz), y=p.y;
    // Separate socket with a supporting shelf below the running clearance.
    float frame=sdRoundBox2D(vec2(r-1.064,y+.048),vec2(.040,.066),.006);
    float road=max(1.100-r,y-.014);
    float shelf=max(.96-r,y+.108);
    float d=min(min(frame,road),min(shelf,y+.14));
    if(r>1.04)return d;
    float h=keyway(p.xz);
    float body=sdRoundBox2D(vec2(r,y+.054),vec2(1.012,.054),.005);
    float edge=pattern(p.xz,r,h);
    float flank=(edge+.32*clamp(y,0.,.019))*.95;
    float relief=smax(flank,y-.019,.006);
    body=smin(body,relief,.005);
    body=smax(body,r-1.012,.006);
    float bore=h-.72*max(y-.010,0.);
    return min(d,smax(body,-bore,.004));
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1.,-1.);
    float e=uCamMode==1?.00042:.00095;
    return normalize(k.xyy*scene(p+k.xyy*e)+k.yyx*scene(p+k.yyx*e)+
                     k.yxy*scene(p+k.yxy*e)+k.xxx*scene(p+k.xxx*e));
}
float shadow(vec3 p,vec3 l){
    float t=.002, vis=1.;
    for(int i=0;i<26;i++){
        vec3 q=p+t*l;
        if(q.y>.021)break;
        float h=scene(q);
        vis=min(vis,6.*h/t);
        if(vis<.01)break;
        t+=max(.001,h*.92);
    }
    return clamp(vis,0.,1.);
}
float occlusion(vec3 p,vec3 n){
    float a=scene(p+n*.012)/.012;
    float b=scene(p+n*.036)/.036;
    float c=scene(p+n*.088)/.088;
    return clamp(.32*a+.38*b+.30*c,.09,1.);
}
// Angular chips with aggregate colour and cleaved top faces
vec4 stones(vec2 p){
    vec2 cell=floor(p);
    float best=10.,second=10.,id=0.;
    vec2 v=vec2(0);
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 q=cell+vec2(i,j);
        vec2 w=p-q-.16-.68*vec2(hash12(q),hash12(q+15.7));
        float d=dot(w,w);
        if(d<best){second=best;best=d;id=hash12(q-9.4);v=w;}
        else second=min(second,d);
    }
    return vec4(v,id,smoothstep(.01,.24,second-best));
}
vec3 render(vec2 pixel){
    vec2 uv=(pixel-.5*uResolution)/uResolution.y;
    bool macro=uCamMode==1;
    vec3 focus=macro?vec3(.673,.01,.065):vec3(.035,0.,.150);
    vec3 eye=macro?vec3(1.09,.78,1.09):vec3(1.18,3.04,2.84);
    vec3 f=normalize(focus-eye),right=normalize(cross(f,vec3(0,1,0)));
    vec3 ray=normalize(f*(macro?1.74:2.23)+uv.x*right+uv.y*cross(right,f));
    float t=(.020-eye.y)/ray.y;
    for(int i=0;i<100;i++){
        float d=scene(eye+ray*t);
        if(d<.00007)break;
        t+=.88*d;
    }
    vec3 p=eye+t*ray,n=normalAt(p),v=-ray;
    float r=length(p.xz);
    float ao=occlusion(p,n);
    float phase=TAU*fract(uTime/3.)-2.51327412;
    float az=-.96+1.26*sin(phase);
    float slope=.73+.29*cos(phase);
    if(uLightMode==2){az=-1.65+.42*sin(phase);slope=.225;}
    if(uLightMode==3){az=.15+.65*sin(phase);slope=.46;}
    vec3 lamp=vec3(sin(az),slope,-cos(az))*2.55-p;
    vec3 l=normalize(lamp);
    float sun=shadow(p+n*.00085,l);
    vec2 st=p.xz+vec2(.54,-.78)*p.y;
    // Break projection streaks on vertical draft and inside keyways.
    st+=.0035*(1.-abs(n.y))*vec2(vnoise2(p.xy*280.),vnoise2(p.yz*251.));
    float blend=fbm2(st*5.5+4.);
    float crust=fbm2(st*38.);
    float sand=vnoise2(st*260.);
    float grain=vnoise2(st*535.+1.);
    float wet=clamp(uOpen,0.,1.);
    float high=smoothstep(.012,.019,p.y);
    float dirt=1.-smoothstep(.001,.008,p.y);
    float oxide=smoothstep(.565,.69,.51*blend+.31*crust+.18*sand+.044*dirt+.18*wet);
    float scuff=fbm2(vec2(st.x*30.,(st.y+.35*st.x)*410.));
    float wear=high*smoothstep(.28,.68,.45*crust+.33*scuff+.22*blend+.079-.13*wet);
    oxide*=1.-.97*wear;
    vec3 base=mix(vec3(.044,.049,.055),vec3(.14,.129,.116),crust);
    base=mix(base,mix(vec3(.089,.029,.013),vec3(.32,.105,.031),crust*sand*1.45),oxide);
    base=mix(base,vec3(.26,.266,.27)*(.61+.64*scuff),wear);
    base*=.48+.62*sand+.42*grain;
    float metal=mix(.57*(1.-oxide),.94,wear);
    float rough=mix(.72+.13*(sand-.5),.345+.17*scuff,wear);
    float pool=dirt*wet*smoothstep(-.002,.0,p.y);
    float bump=mix(.38,.09,wear)*(1.-.84*pool);
    vec2 slopes=vec2(sand-.5,grain-.5)*bump;
    if(r>1.101){
        vec4 chip=stones(st*72.+.51*crust+.28*sand);
        float fines=vnoise2(st*334.+3.);
        float rock=chip.w*smoothstep(.27,.69,chip.z*.48+.32*crust+.20*grain);
        float bitumen=.28+.60*blend+.54*crust;
        base=mix(vec3(.034,.038,.044),vec3(.058,.060,.063)+.032*chip.z,rock);
        base*=bitumen*(.12+.67*sand+.60*grain+.51*fines);
        metal=0.;rough=.91;pool=0.;
        slopes+=chip.xy*rock*.52+vec2(fines-.5,crust-.5)*.45;
        ao*=.75+.14*rock+.11*sand;
        ao*=mix(.42,1.,smoothstep(1.102,1.123+.03*crust,r));
    }
    vec3 N=normalize(n+vec3(slopes.x,0.,slopes.y));
    base*=1.-wet*(.41-.27*wear);
    rough=mix(rough,.22,.78*pool+.14*wet);
    vec3 R=reflect(ray,N);
    vec3 sky=mix(vec3(.046,.039,.036),vec3(.32,.407,.53),smoothstep(-.1,.8,R.y));
    vec3 F=mix(vec3(.04),base,metal);
    vec3 ambient=sky*F*(1.-.49*rough)+base*vec3(.24,.29,.36)*(1.-metal);
    vec3 key=vec3(2.94,2.74,2.50)*clamp(10.0/dot(lamp,lamp),.65,1.45);
    vec3 direct=evalDirectLight(N,v,l,key,base,metal,rough,pool*.65,.19);
    vec3 rim=normalize(vec3(.92,.49,-.29));
    vec3 fill=evalDirectLight(N,v,rim,vec3(.52,.67,.88),base,metal,rough,0.,.5);
    vec3 col=(ambient+fill*.69)*ao*ao+direct*sun*(.35+.65*ao);
    col*=mix(.08,1.,smoothstep(-.075,.001,p.y));
    col+=vec3(.0017);
    col=acesToneMap(col*(1.-.37*dot(uv,uv)));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return col;
}
void main(){
    vec3 c=render(gl_FragCoord.xy+vec2(-.23,.26))+render(gl_FragCoord.xy+vec2(.23,-.26));
    fragColor=vec4(pow(max(c*.5,vec3(0)),vec3(1./2.2)),1.);
}
