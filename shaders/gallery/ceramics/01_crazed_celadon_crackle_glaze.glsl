#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265;
const float FAR = 18.0;

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }
mat2 rot2(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }

// Register-only hashes (no sine, no local arrays)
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

float hash13(vec3 p) {
    uvec3 k = uvec3(ivec3(floor(p)));
    uint v = (k.x * 2246822519u) ^ (k.y * 3266489917u) ^ (k.z * 668265263u);
    v = (v ^ (v >> 13u)) * 2246822519u;
    return float(v >> 8u) / 16777216.0;
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float s = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        s += a * vnoise(p);
        p = m * p * 2.03 + vec2(13.7, 29.1);
        a *= 0.5;
    }
    return s;
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-5);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// Smooth circular jittered dot field (zero grid-square artifacts)
float roundSpeck(vec2 p, float density, float rad) {
    vec2 ip = floor(p);
    vec2 fp = p - ip;
    float h = hash12(ip);
    vec2 ctr = 0.22 + 0.56 * hash22(ip + vec2(17.3, 9.1));
    float d = length(fp - ctr);
    return (1.0-smoothstep(rad*0.25,rad,d)) * smoothstep(1.0 - density, 1.0 - density + 0.08, h);
}

vec3 voronoiCrack(vec2 x) {
    vec2 n = floor(x);
    vec2 f = x - n;

    vec2 mr = vec2(0.0);
    vec2 mg = vec2(0.0);
    float md = 8.0;

    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = hash22(n + g);
            vec2 r = g + 0.14 + 0.72 * o - f;
            float d = dot(r, r);
            if (d < md) {
                md = d;
                mr = r;
                mg = g;
            }
        }
    }

    float edge = 8.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = mg + vec2(float(i), float(j));
            vec2 o = hash22(n + g);
            vec2 r = g + 0.14 + 0.72 * o - f;
            vec2 dr = r - mr;
            float dr2 = dot(dr, dr);
            if (dr2 > 1e-5) {
                float d = 0.5 * (dot(r, r) - md) * inversesqrt(dr2);
                edge = min(edge, d);
            }
        }
    }

    float cid = hash12(n + mg);
    return vec3(max(edge, 0.0), cid, sqrt(max(md, 0.0)));
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return sat((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)));
}
// Study 01 | Crazed celadon crackle glaze, section through Guan / Longquan stoneware.
// Hoskins hashes, Quilez distance blends, Voronoi border and tetrahedral normal,
// Narkowicz filmic curve. See THIRD_PARTY_NOTICES.md and credit.md for original credits.
// uOpen deepens the staining and reveals progressively finer fractures.
float cut(vec3 p){return p.z-.29;}
// Swept taper with a flat foot bed tangent to the arc. x = shell distance,
// y = distance along the meridian, z = signed offset from the mid-surface.
vec3 profile(vec3 p){
    float r=length(p.xz);
    vec2 q=vec2(max(0.,r-.22),1.04-p.y);
    float a=clamp(atan(q.x,max(.00001,q.y)),0.,1.12);
    float s=min(r,.22)+.9*a;
    float t=smoothstep(.24,1.32,s);
    float h=.054-.027*t;
    vec2 delta=q-.9*vec2(sin(a),cos(a));
    float d=length(delta)-h;
    return vec3(d,s,length(q)-.9);
}
float foot(vec3 p){
    vec2 b=abs(vec2(length(p.xz)-.425+.045*p.y,p.y-.079))-vec2(.036,.070);
    return length(max(b,0.))+min(max(b.x,b.y),0.)-.009;
}
float vessel(vec3 p){return smin(profile(p).x,foot(p),.026);}
float scene(vec3 p){return smax(vessel(p),cut(p),.004);}
vec3 normalAt(vec3 p){
    const vec2 k=vec2(1,-1);
    const float e=.00032;
    return normalize(k.xyy*scene(p+k.xyy*e)+k.yyx*scene(p+k.yyx*e)
      +k.yxy*scene(p+k.yxy*e)+k.xxx*scene(p+k.xxx*e));
}
float shadow(vec3 p,vec3 L){
    float t=.006,vis=1.;
    for(int i=0;i<62;i++){
        float d=scene(p+t*L);
        vis=min(vis,3.9*d/t);
        if(vis<.001 || t>4.5)break;
        t+=max(d*.60,.006);
    }
    return smoothstep(0.,1.,vis);
}
float card(vec3 r,vec3 l,vec2 size,float blur){
    vec3 x=normalize(cross(l,vec3(0,1,0)));
    vec2 uv=vec2(dot(x,r),dot(cross(x,l),r));
    vec2 edge=abs(uv)-size*dot(l,r);
    return 1.-smoothstep(-blur,blur,max(edge.x,edge.y));
}
vec3 key,windowDir;
vec3 studio(vec3 r,vec3 p,float blur){
    r=normalize(r+.14*p);
    float window=card(r,windowDir,vec2(.086,.32),blur);
    float strip=card(r,normalize(vec3(.93,.42,-.41)),vec2(.054,.68),blur);
    return vec3(.022,.025,.023)+vec3(.21,.25,.29)*smoothstep(.05,.95,r.y)
      +vec3(8.,8.6,9.)*window+vec3(5.,4.,3.)*strip
      +vec3(6.,5.7,5.2)*card(r,key,vec2(.42,.23),blur+.09);
}
vec2 unfold(vec3 p){
    vec3 f=profile(p);
    vec2 q=vec2(length(p.xz)-.22,1.04-p.y);
    float across=dot(q,vec2(cos(1.12),-sin(1.12)));
    float s=f.y;
    if(across>0.)s+=.027*atan(across,-dot(q,vec2(sin(1.12),cos(1.12)))+.9);
    else if(f.z>0.)s=2.*1.228+.027*PI-s;
    return p.xz*s/max(.0001,length(p.xz));
}
vec2 disturb(vec2 x){return vec2(vnoise(x),vnoise(x+21.3))-.5;}
vec4 cracks(vec2 uv){
    vec2 q=uv+.047*disturb(uv*7.)+.008*disturb(uv*29.)+.002*disturb(uv*95.);
    vec3 a=voronoiCrack(q*5.7);
    vec3 b=voronoiCrack(rot2(.7)*q*13.+a.y*11.);
    return vec4(a.x/5.7,b.x/13.,a.y,b.y);
}
float layer(vec3 f,float cloud){
    return (.014+.006*(1.-smoothstep(.2,.8,f.y))+.006*(cloud-.5))
        *mix(1.,.35,smoothstep(1.16,1.23,f.y));
}
vec3 pottery(vec3 p,vec3 n,vec3 v,float px){
    vec3 f=profile(p);
    vec2 uv=unfold(p);
    float open=sat(uOpen);
    float cloud=fbm2(uv*8.);
    float h=layer(f,cloud);
    if(f.z>0.)h*=smoothstep(.55,.63,f.y);
    float ao=.48+.52*smoothstep(0.,.135,p.y);
    ao*=1.-.24*(1.-smoothstep(.15,.92,f.y));
    float sh=shadow(p+n*.004,key);
    float nl=dot(n,key);
    vec3 irradiance=vec3(.115,.15,.155)*(.8+.4*n.y)
       +vec3(1.06,.95,.76)*max(nl,0.)*sh
       +vec3(.19,.23,.28)*max(dot(n,windowDir),0.);
    if(uLightMode==3 || uLightMode==2)irradiance*=.88;
    bool section=cut(p)>vessel(p)-.001;
    float endLine=.55+.028*(fbm2(p.xz*10.)-.5);
    bool fired=f.z>0. && f.y<endLine;
    if(section||fired){
        vec2 st=section?p.xy:vec2(p.x+.8*p.z,p.y);
        float flecks=roundSpeck(st*74.,.32,.204);
        float grit=.57*vnoise(st*240.)+.43*vnoise(st*477.);
        vec3 clay=mix(vec3(.22,.165,.127),vec3(.68,.55,.415),.54*grit+.46*fbm2(st*55.));
        clay*=1.-.59*flecks;
        clay*=1.-.26*exp(-sq((p.y-.047)/.047));
        if(!section)clay*=vec3(.62,.42,.25);
        float depth=-f.x;
        if(fired)depth=1.;
        float border=depth-h+.0015*(grit-.5);
        clay*=1.-.6*exp(-sq(border/.0026));
        vec3 glass=mix(vec3(.065,.21,.17),vec3(.235,.55,.43),sat(depth/max(.0001,h)));
        float skin=1.-smoothstep(-px,px,border);
        float bevel=smoothstep(.04,.38,abs(n.y));
        return ao*(irradiance*mix(clay,glass,skin)+skin*(.04+.088*bevel)*vec3(.71,1.,.89));
    }
    float nv=sat(dot(n,v));
    vec3 ray=refract(-v,n,1./1.52);
    vec3 offset=(ray+n*abs(dot(ray,n)))*h/max(.5,abs(dot(ray,n)));
    vec2 shift=unfold(p+offset)-uv;
    float fw=px*(.75+.34/max(nv,.12));
    vec4 top=cracks(uv);
    float stain=0.,fine=0.;
    for(int i=0;i<13;i++){
        float t=float(i)/12.;
        vec4 c=i==0?top:cracks(uv+shift*t);
        float w=.00088+.00063*open;
        float a=exp(-sq(c.x/(w+fw*.45)))*w/(w+fw*.25);
        float b=exp(-sq(c.y/(.00072+fw*.5)))*(.17+.74*smoothstep(.18,.86,c.z+open));
        stain+=(i==0?.83:.34)*a*exp(-2.6*t);
        fine+=(i==0?.82:.34)*b*exp(-2.9*t);
    }
    float micro=voronoiCrack(uv*31.+top.w*5.).x;
    fine+=(.1+open*.44)*exp(-sq(micro/.032));
    float iron=roundSpeck((uv+shift)*39.,.145,.133);
    float bubbles=roundSpeck((uv+shift*.5)*90.,.29,.185);
    vec3 trans=exp(-vec3(55.,21.,26.)*h*(1.85+.65*(1.-nv)));
    vec3 body=mix(vec3(.039,.15,.154),vec3(.72,.67,.57),trans);
    float pool=fbm2(uv*26.+5.);
    float rim=smoothstep(1.182,1.228,f.y);
    body*=.54+.55*cloud+.31*pool+.095*top.z+.085*vnoise(uv*259.);
    body=mix(body,vec3(.33,.173,.074),rim*rim*(.42+.48*pool));
    body*=1.-.19*exp(-top.x*142.)*(.5+cloud);
    float edge=exp(-sq((top.x-.0021)/.0012));
    body+=vec3(.082,.093,.083)*edge*smoothstep(.25,.7,top.z);
    body=body*(1.-.6*iron)+.07*bubbles;
    body=mix(body,vec3(.123,.065,.027),1.-exp(-fine*(.49+.5*open)));
    body=mix(body,vec3(.033,.018,.009),1.-exp(-stain*(1.48+open)));
    // Low-frequency throwing undulation and fine orange peel in the clear coat.
    vec2 slope=.019*disturb(uv*34.)+.007*disturb(uv*166.);
    slope+=uv*(.009*sin(f.y*54.+cloud*4.)+.013*sin(f.y*31.+pool));
    float lip=exp(-sq(top.x/.0026));
    vec3 m=normalize(n+vec3(slope.x,0,slope.y)+.085*lip*vec3(disturb(uv*20.),0.));
    float F=.043+.957*pow(1.-sat(dot(m,v)),5.);
    vec3 R=reflect(-v,m);
    vec3 env=studio(R,p,.028+.055*lip);
    return ao*(body*irradiance*(1.-.7*F)+F*env);
}
vec3 render(vec2 jitter){
    bool close=uCamMode==1;
    vec3 target=close?vec3(-.39,.34,-.014):vec3(.044,.343,-.19);
    vec3 v=normalize(close?vec3(-.32,1.12,1.):vec3(-.52,.85,1.));
    vec3 x=normalize(cross(vec3(0,1,0),v)),y=cross(v,x);
    float px=(close?.69:1.83)/min(uResolution.y,uResolution.x*.75);
    vec2 uv=(gl_FragCoord.xy+jitter-.5*uResolution)*px;
    vec3 ro=target+v*2.+x*uv.x+y*uv.y;
    float floorT=ro.y/v.y;
    float t=max(0.,(ro.y-.69)/v.y);
    for(int i=0;i<145;i++){
        vec3 p=ro-t*v;
        float d=scene(p);
        if(t>=floorT)break;
        if(d<.000065)return pottery(p,normalAt(p),v,px);
        t+=.86*d;
    }
    vec3 p=ro-floorT*v;
    float contact=smoothstep(-.005,.086,max(abs(length(p.xz)-.425)-.04,cut(p)));
    contact*=.39+.61*smoothstep(-.21,.3,max(length(p.xz)-.67,cut(p)));
    float shade=shadow(p,key);
    float grain=fbm2(p.xz*18.)+.24*vnoise(p.xz*239.);
    return vec3(.098,.092,.082)*(.71+.43*grain)*(.22+.78*shade)*(.19+.81*contact)
       *(.23+.94*exp(-.56*dot(p.xz+.42,p.xz+.42)));
}
void main(){
    float a=2.*PI*fract(uTime/3.);
    windowDir=normalize(vec3(1.46*sin(a),1.43+.13*cos(a),-.57));
    key=normalize(vec3(-1.4+.24*sin(a),.94,.48));
    if(uLightMode==2)key=normalize(vec3(-1.,.19,.18));
    if(uLightMode==3)key=normalize(vec3(.15,.6,-1.));
    vec3 c=.5*(render(vec2(-.23,.16))+render(vec2(.23,-.16)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.213,.715,.072)));
    fragColor=vec4(pow(acesToneMap(c*.81),vec3(1./2.2)),1);
}
