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
// 02 — Steel Heat-Tempering Thin-Film Iron-Oxide Band
// Machined chamfered carbon-steel specimen resting on a refractory ceramic
// firebrick plinth and studio bench. Heated at one end to reveal the physically
// ordered iron-oxide interference spectrum (silver -> pale straw -> golden
// bronze -> crimson-purple -> peacock violet-blue -> slate gray) with
// anisotropic brushed reflectance and heat-scale pitting at the hot tip.
// ============================================================================

const float PI = 3.14159265359;
const float INV_PI = 0.31830988618;

// ----------------------------------------------------------------------------
// Deterministic Hashes & Procedural Noise
// ----------------------------------------------------------------------------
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
    return mix(
        mix(hash12(i + vec2(0.0, 0.0)), hash12(i + vec2(1.0, 0.0)), u.x),
        mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x),
        u.y
    );
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = m * p * 2.03 + vec2(13.7, 7.3);
        a *= 0.5;
    }
    return v;
}

float voronoiPit(vec2 p) {
    vec2 n = floor(p);
    vec2 f = fract(p);
    float dMin = 8.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = hash22(n + g);
            vec2 r = g + o - f;
            float d = dot(r, r);
            dMin = min(dMin, d);
        }
    }
    return sqrt(dMin);
}

// ----------------------------------------------------------------------------
// Hoskins hash, Quilez distance formulations, quadratic blends and tetrahedral
// normal, Narkowicz ACES fit. See THIRD_PARTY_NOTICES.md and
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-thermal-lib-02-steel-heat-tempering-oxide-band
float sq(float a){return a*a;}
float gauss(float a){return exp(-a*a);}
float join(float a,float b,float r){
    return max(a,b)+.25/r*sq(max(0.,r-abs(a-b)));
}
float stock(vec3 q,vec3 size,float cut,float r){
    vec3 a=abs(q)-size;
    vec3 b=(a+a.yzx+cut)*.707107;
    return join(max(a.x,max(a.y,a.z)),max(b.x,max(b.y,b.z)),r);
}
vec3 billet(vec3 p){return p-vec3(0,.265,0);}
vec3 base(vec3 p){
    vec3 b=p-vec3(0,.07,0);
    b.xz=mat2(.9982,.059964,-.059964,.9982)*b.xz;
    return b;
}
float steel(vec3 q){
    float d=stock(q,vec3(1.18,.125,.30),.028,.005);
    float bore=length(q.xz-vec2(.946,0))-.068;
    d=join(d,max(-bore,(q.y-.093-bore)*.707107),.003);
    // Five short V-cut witness marks, rounded runout.
    float i=clamp(floor((q.x-.43)/.075+.5),0.,4.);
    float dz=max(.089+.073*mod(i,2.)-q.z,q.z-.24);
    float r=length(vec2(q.x-.43-.075*i,max(0.,dz)));
    return max(d,(q.y-.120-r)*.707107);
}
float brick(vec3 b){
    return stock(b,vec3(1.36,.07,.47),.018,.009);
}
vec2 scene(vec3 p){
    float a=steel(billet(p)),b=brick(base(p));
    return a<b?vec2(a,1):vec2(b,2);
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(1,-1);float h=.00052;
    return normalize(e.xyy*scene(p+e.xyy*h).x+e.yyx*scene(p+e.yyx*h).x+
        e.yxy*scene(p+e.yxy*h).x+e.xxx*scene(p+e.xxx*h).x);
}
float shadow(vec3 p,vec3 l){
    float s=1.,t=.008;
    for(int i=0;i<36;i++){
        float d=scene(p+l*t).x;
        s=min(s,4.*d/t);
        if(d<.0002 || t>1.7)break;
        t+=max(.005,d);
    }
    return smoothstep(0.,1.,s);
}
// Empirical first-order oxide reflectance with refracted path correction.
vec3 film(float heat,float v){
    float t=heat*sqrt(1.-(1.-v*v)/5.76);
    vec3 c=mix(vec3(.60,.635,.66),vec3(.74,.52,.205),smoothstep(.09,.31,t));
    c=mix(c,vec3(.56,.204,.041),smoothstep(.28,.414,t));
    c=mix(c,vec3(.34,.058,.066),smoothstep(.39,.497,t));
    c=mix(c,vec3(.16,.041,.25),smoothstep(.475,.56,t));
    c=mix(c,vec3(.032,.098,.42),smoothstep(.54,.635,t));
    c=mix(c,vec3(.077,.189,.321),smoothstep(.61,.735,t));
    return mix(c,vec3(.15,.185,.227),smoothstep(.72,.89,t));
}
float sweep,tilt;
vec3 metal(vec3 q,vec3 n,vec3 v){
    vec2 uv=q.xz+q.y*vec2(.47,-1.15);
    float clouds=fbm2(uv*9.)-.47;
    float fines=vnoise2(uv*283.)-.5;
    float fleck=fbm2(uv*56.)-.47;
    float coord=q.z-q.y;
    vec2 belt=vec2(q.x,coord);
    float cut=vnoise2(belt*vec2(4,205))-.5;
    float brush=.55*cut+.45*(vnoise2(belt*vec2(13,490))-.5);
    float end=smoothstep(.82,.98,abs(n.x));
    brush=mix(brush,vnoise2(q.zy*vec2(13,325))-.5,end);
    // Intermittent scoring follows the grinding pass, with occasional cross-scuffs.
    float score=0.;
    for(int j=0;j<3;j++){
        float i=float(j);
        vec2 st=vec2(q.x,coord+(.003+i*.013)*q.x)*vec2(3.,47.+23.*i);
        float row=floor(st.y);
        float a=hash12(vec2(row,i+4.));
        float line=gauss((fract(st.y)-.22-.56*a)/.078);
        score+=line*smoothstep(.49,.86,vnoise2(vec2(st.x,row+27.)))*(a-.47);
    }
    brush+=score*.86*(1.-end);
    float radius=length(q.xz-vec2(.946,0));
    float turned=1.-smoothstep(.10,.104,radius);
    float edge=1.-smoothstep(.76,.99,max(abs(n.x),max(abs(n.y),abs(n.z))));
    brush*=1.-.81*edge;
    brush=mix(brush,.33*(vnoise2(vec2(radius*530.,q.y*135.))-.5),turned);
    float h=(.41+.66*clamp(uOpen,0.,1.)-q.x+1.25*q.z*q.z+.16*q.y)/1.47;
    h+=.086*clouds+.041*fleck+.014*brush;
    float scale=smoothstep(.845,1.055,h+.19*clouds+.20*fleck);
    float pit=voronoiPit(uv*32.+.65*fleck);
    float hollow=1.-smoothstep(.05,.30,pit+.23*fleck);
    float erosion=scale*(.62*hollow+.38*smoothstep(.04,.26,fleck));
    vec3 slope=vec3(.008*fines,brush*.066,brush*.066)+scale*.24*vec3(fines,fleck,clouds);
    vec3 ns=normalize(n+slope-n*dot(slope,n));
    vec3 r=reflect(-v,ns);
    vec3 tint=film(h,clamp(dot(n,v),0.,1.));
    tint=mix(tint,vec3(.094,.102,.116),scale);
    float bevel=edge;
    // Intersect reflected rays with a long inspection strip behind the sample.
    float x=q.x+1.2*r.x+.26*q.z;
    float beam=gauss((x+.49-sweep+.45*r.z)/(.205+.15*scale));
    float window=gauss((x+.78+.28*r.z)/.92);
    vec3 env=vec3(.098,.115,.145)+vec3(.44,.46,.51)*window;
    env+=vec3(1.72,1.64,1.52)*beam;
    env+=vec3(.6,.72,.89)*gauss((x-1.11)/.24);
    env*=.61+.39*smoothstep(-.52,.54,r.y);
    env+=vec3(1.32,1.31,1.29)*gauss((r.y-.56)/.11)*(.36+.64*bevel);
    env+=vec3(.7,.81,.95)*gauss((r.x+.57)/.16)*gauss((r.z-.48)/.26);
    env+=vec3(.10,.072,.048)*smoothstep(.0,.65,-r.y);
    // Black flags between the overhead diffuser and low fill.
    float flag=gauss((x+.12-.23*tilt)/.275);
    env*=1.-.83*flag;
    env+=vec3(.46,.49,.55)*gauss((x-.26-.19*tilt)/.089);
    if(uLightMode==2)env=env*.52+vec3(2.1,1.63,1.1)*gauss((r.x+.6+.23*q.x)/.075);
    if(uLightMode==3)env=env*.46+vec3(1.55,1.77,2.)*gauss((r.z+.69+.36*q.z)/.115);
    // Below the horizon the side reflects the dark bench and near ceramic.
    vec3 bounce=vec3(.061,.073,.091)+vec3(.21,.163,.115)*gauss((q.y+.064)/.066);
    bounce+=vec3(.37,.405,.47)*gauss((q.x-.61*sweep+.13)/.3);
    env=mix(env,bounce,smoothstep(.10,.54,-r.y)*.95);
    env+=bevel*vec3(.27,.29,.32)*(.37+gauss((q.x-sweep)/.32));
    float wall=1.-smoothstep(.10,.115,length(q.xz-vec2(.946,0)));
    float cavity=mix(1.,.085+.915*smoothstep(.018,.13,q.y),wall);
    float marks=smoothstep(.413,.43,q.x)*(1.-smoothstep(.74,.755,q.x))*smoothstep(.08,.09,q.y)*smoothstep(.08,.09,q.z)*(1.-smoothstep(.25,.26,q.z));
    cavity*=1.-marks*.89*smoothstep(.00008,.003,.125-q.y);
    float lip=gauss((pit+.23*fleck-.265)/.076)*scale;
    float finish=max(.15,1.+.71*brush+.19*fines+.17*clouds+.13*fleck)*(1.-.83*erosion+.57*lip);
    // The conical cut reflects an arc of the strip instead of axial grinding lines.
    env=mix(env,vec3(.082,.091,.104)+vec3(1.68,1.76,1.89)*gauss((r.x-.26*tilt)/.32),turned*edge);
    vec3 c=tint*mix(env,vec3(.46+.28*fines),scale*.74)*finish;
    return c*cavity*(.07+.93*smoothstep(-.116,-.046,q.y));
}
vec3 render(vec2 pixel){
    vec2 uv=(pixel-.5*uResolution)/uResolution.y;
    vec3 eye=normalize(vec3(.512,.64,.579));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    bool macro=uCamMode==1;
    vec3 target=macro?vec3(-.35+.66*clamp(uOpen,0.,1.),.35,0.):vec3(.067,.061,.0);
    vec3 ro=target+7.8*eye;
    vec3 rd=normalize(-7.8*eye+(right*uv.x+up*uv.y)*(macro?.87:max(2.25,3.04*uResolution.y/uResolution.x)));
    float floorT=-ro.y/rd.y,t=(.391-ro.y)/rd.y;
    vec2 hit=vec2(1);
    for(int i=0;i<112;i++){
        if(t>floorT)break;
        hit=scene(ro+rd*t);
        if(hit.x<.000075)break;
        t+=hit.x;
    }
    bool obj=t<=floorT && hit.x<.000075;
    vec3 p=ro+rd*(obj?t:floorT);
    vec3 n=obj?normalAt(p):vec3(0,1,0);
    if(obj && hit.y==1.)return metal(billet(p),n,-rd);
    vec3 l=normalize(vec3(-.55+.22*sweep,1.,-.66));
    if(uLightMode==2)l=normalize(vec3(-1,.27,.32));
    if(uLightMode==3)l=normalize(vec3(-.18,.55,-1));
    float vis=shadow(p+n*.004,l);
    vec3 b=base(p);
    if(!obj){
        float grain=fbm2(p.xz*4.)+.23*vnoise2(p.xz*190.);
        float pool=exp(-.37*dot(p.xz+vec2(.95,.72),p.xz+vec2(.95,.72)));
        float contact=length(max(abs(b.xz)-vec2(1.34,.45),0.));
        return vec3(.032,.041,.053)*(.71+.39*grain)*(.31+1.01*pool)*(.23+.77*vis)*(.25+.75*smoothstep(0.,.18,contact));
    }
    vec2 u=b.xz+b.y*vec2(.64,-1.14);
    float grain=fbm2(u*19.)-.47, grit=vnoise2(u*214.)-.5;
    float pore=1.-smoothstep(.05,.30,voronoiPit(u*67.+grain*.53)+.43*grit+.39*grain);
    pore*=smoothstep(.2,.68,vnoise2(u*37.));
    pore+=.46*smoothstep(.59,.83,vnoise2(121.*u)+.25*grit);
    float contact=length(max(abs(p.xz)-vec2(1.156,.278),0.));
    float ao=.16+.84*smoothstep(.0,.132,contact);
    float ash=gauss((p.x+.96)/.51)*gauss(p.z/.52);
    vec3 clay=mix(vec3(.295,.216,.154),vec3(.072,.048,.035),ash);
    vec3 nn=normalize(n+vec3(grit,grain,vnoise2(173.*u)-.5)*.48);
    return clay*(1.+.88*grain+.63*grit-.48*pore)*ao*(.18+.14*n.y+max(dot(nn,l),0.)*vis*.83);
}
void main(){
    float a=2.*PI*fract(uTime/3.);
    sweep=1.21*cos(a-1.35);
    tilt=sin(a-1.35);
    vec3 c=.5*(render(gl_FragCoord.xy+vec2(.24,.19))+render(gl_FragCoord.xy-vec2(.24,.19)));
    c=max(vec3(.002),c);
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
