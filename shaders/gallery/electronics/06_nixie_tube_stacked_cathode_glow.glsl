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

// electronics/06 | Nixie tube stacked cathode glow
// Original study and attribution: credit.md#shader-electronics-lib-06-nixie-tube-stacked-cathode-glow
// IQ distance primitives, smooth union and tetrahedral gradient; Hoskins hash;
// Narkowicz ACES fit. See THIRD_PARTY_NOTICES.md.
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float sdSegment2D(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}

float sdArc2D(vec2 p, vec2 center, float radius, float aStart, float aEnd) {
    vec2 q = p - center;
    float a = atan(q.y, q.x+1e-9);
    float mid = 0.5 * (aStart + aEnd);
    float halfSpan = 0.5 * (aEnd - aStart);
    float da = mod(a - mid + PI, TAU) - PI;
    if (abs(da) <= halfSpan) {
        return abs(length(q) - radius);
    }
    vec2 p1 = center + radius * vec2(cos(aStart), sin(aStart));
    vec2 p2 = center + radius * vec2(cos(aEnd), sin(aEnd));
    return min(length(p - p1), length(p - p2));
}

float sdCappedCylinder(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float sdTorus(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}

float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float noise2D(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// -----------------------------------------------------------------------------
// Nixie Numeral 2D Centerline SDFs (centered at (0, 1.04))
// -----------------------------------------------------------------------------

// Numeral "7" (front cathode, z = +0.105)
float sdDigit7_2D(vec2 p) {
    float d = sdSegment2D(p, vec2(-0.175, 0.33), vec2(0.185, 0.33));
    // Subtle left serif drop typical of IN-14/IN-18 tubes
    d = min(d, sdSegment2D(p, vec2(-0.175, 0.33), vec2(-0.175, 0.255)));
    // Slight curved stem down-left
    d = min(d, sdSegment2D(p, vec2(0.185, 0.33), vec2(0.02, 0.02)));
    d = min(d, sdSegment2D(p, vec2(0.02, 0.02), vec2(-0.075, -0.34)));
    return d;
}

// Numeral "3" (middle cathode, z = 0.000) - iconic flat-top Nixie "3"
float sdDigit3_2D(vec2 p) {
    float d = sdSegment2D(p, vec2(-0.155, 0.33), vec2(0.165, 0.33));
    d = min(d, sdSegment2D(p, vec2(0.165, 0.33), vec2(0.010, 0.065)));
    // Lower circular bowl sweeping clockwise from top-center around right to lower-left
    float arc = sdArc2D(p, vec2(0.0, -0.135), 0.20, -2.55, 1.52);
    d = min(d, arc);
    return d;
}

// Numeral "8" (rear cathode, z = -0.105)
float sdDigit8_2D(vec2 p) {
    vec2 qTop = (p - vec2(0.0, 0.143)) * vec2(1.05, 1.0);
    float dTop = abs(length(qTop) - 0.127) / 1.05;
    vec2 qBot = (p - vec2(0.0, -0.155)) * vec2(1.02, 1.0);
    float dBot = abs(length(qBot) - 0.182) / 1.02;
    return min(dTop, dBot);
}

float hexEdgeDist(vec2 uv, float sx) {
    vec2 r = vec2(sx, sx * 1.7320508);
    vec2 h = r * 0.5;
    vec2 a = mod(uv, r) - h;
    vec2 b = mod(uv - h, r) - h;
    vec2 gv = (dot(a, a) < dot(b, b)) ? a : b;
    vec2 q = abs(gv);
    float dCenter = max(dot(q, vec2(0.5, 0.8660254)), q.x);
    return max(0.0, h.x - dCenter);
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// -----------------------------------------------------------------------------
vec3 drive;
float px;
const vec3 amber=vec3(1,.115,.012);
float sq(float a){return a*a;}
float bell(float x){return exp(-x*x);}
vec2 joinM(vec2 a,float d,float id){return d<a.x?vec2(d,id):a;}
float disc(vec3 p,float y,float r,float h,float b){
    return sdCappedCylinder(p-vec3(0,y,0),r-b,h-b)-b;
}
// Insulated feedthroughs descend from each wire to the sealed foot.
vec2 scene(vec3 p){
    float r=length(p.xz);
    vec2 m=vec2(max(r-.593,p.y-.331),0);
    if(m.x<.045){
        float a=atan(p.z,p.x+1e-9);
        float rib=.005*cos(68.*a)*smoothstep(.119,.136,p.y)*(1.-smoothstep(.215,.232,p.y));
        float base=min(disc(p,.044,.588,.044,.016),disc(p,.164,.544+rib,.094,.017));
        base=min(base,disc(p,.291,.52,.039,.012));
        m=vec2(base,1);
        m=joinM(m,disc(p,.099,.554,.015,.005),2.);
        m=joinM(m,disc(p,.255,.542,.012,.004),2.);
    }
    vec3 q=p-vec3(0,1.04,0);
    float bound=max(r-.427,abs(q.y)-.718);
    if(bound>min(.05,m.x))return joinM(m,bound,0.);
    m=joinM(m,disc(p,.365,.417,.039,.009),3.);
    vec3 rod=vec3(abs(p.x)-.317,q.y,p.z);
    m=joinM(m,sdCappedCylinder(rod,.011,.685),4.);
    float h=abs(q.y);
    vec3 end=vec3(p.x,h,p.z);
    m=joinM(m,disc(end,.531,.398,.012,.004),3.);
    m=joinM(m,max(.36-r,disc(end,.504,.392,.014,.004)),4.);
    m=joinM(m,disc(vec3(rod.x,h,rod.z),.558,.03,.024,.006),3.);
    m=joinM(m,disc(vec3(rod.x,h,rod.z),.59,.023,.009,.002),2.);
    m=joinM(m,sdTorus(p-vec3(0,1.71,0),vec2(.317,.012)),4.);
    m=joinM(m,sdTorus(p-vec3(0,.433,0),vec2(.316,.012)),4.);
    m=joinM(m,sdCappedCylinder(vec3(abs(p.x)-.378,p.y-.98,p.z),.009,.593),4.);
    // Crimped rear screen between the two mica decks.
    vec3 d=abs(q-vec3(0,0,-.208))-vec3(.252,.524,.006);
    m=joinM(m,length(max(d,0.))-.005,5.);
    vec2 v=q.xy/1.13;
    float w7=length(vec2(sdDigit7_2D(v)*1.13,p.z-.105));
    float w3=length(vec2(sdDigit3_2D(v+vec2(0,.042))*1.13,p.z));
    float w8=length(vec2(sdDigit8_2D(v+vec2(0,.036))*1.13,p.z+.105));
    m=joinM(m,min(w7,min(w3,w8))-.007,6.);
    vec3 leads=vec3(length(p.xz-vec2(-.08475,.105)),r,length(p.xz-vec2(.072,-.105)));
    m=joinM(m,min(max(abs(p.y-.508)-.149,leads.x-.007),min(max(abs(p.y-.49)-.126,leads.y-.007),max(abs(p.y-.50)-.138,leads.z-.007))),4.);
    return m;
}
float shell(vec3 p){
    float r=length(p.xz);
    float dome=length(vec2(r,max(p.y-1.571,0.)*1.45))-.476;
    float t=clamp((p.y-1.88)/.155,0.,1.);
    float pip=length(vec2(r-.008*t*t,p.y-clamp(p.y,1.86,2.018)))-(.008+.064*(1.-t)*(.72+.28*(1.-t)));
    return max(.31-p.y,smin(dome,pip,.05))*.67;
}
float field(vec3 p,bool glass){return glass?shell(p):scene(p).x;}
vec3 normalAt(vec3 p,bool glass){
    const vec2 k=vec2(1,-1);
    float e=glass?.001:.00048;
    return normalize(k.xyy*field(p+k.xyy*e,glass)+k.yyx*field(p+k.yyx*e,glass)
        +k.yxy*field(p+k.yxy*e,glass)+k.xxx*field(p+k.xxx*e,glass));
}
vec3 cards(vec3 r,float blur){
    float a=atan(r.x,r.z+1e-8),y=r.y;
    float key=uLightMode==2?2.16:-1.87;
    float l=bell((a-key)/(.135+blur))*bell((y-.17)/.58);
    float b=bell((a-2.39)/(.073+blur))*bell((y-.04)/.64);
    float strip=bell((a+2.48)/(.038+blur))*bell((y+.05)/.58);
    float sky=bell((y-.81)/(.095+blur))*bell((a+.6)/1.45)*smoothstep(.01,.23,1.-abs(y));
    return vec3(.028,.038,.055)*(.8+.55*y)+
      (vec3(1,.85,.67)*l*2.45+vec3(.52,.77,1)*(b*3.4+strip*2.+sky*2.2)
       +vec3(.65,.82,1.)*bell((abs(a)-3.12)/(.24+blur))*(uLightMode==3?3.:.065))/(1.+6.*blur);
}
vec3 distances(vec3 p){
    vec2 v=(p.xy-vec2(0,1.04))/1.13;
    return 1.13*vec3(sdDigit7_2D(v),sdDigit3_2D(v+vec2(0,.042)),sdDigit8_2D(v+vec2(0,.036)));
}
float spill(vec3 p){
    vec3 d=distances(p),z=p.z-vec3(.105,0,-.105);
    return dot(drive,1./(1.+46.*(d*d+z*z)));
}
vec3 shade(vec3 p,vec3 rd,float id){
    vec3 n=normalAt(p,false);
    vec2 uv=vec2(atan(p.x,p.z+1e-9),p.y);
    float grain=noise2D((p.xy+p.z*.45)*320.)-.5;
    float lathe=noise2D(vec2(uv.x*4.,(p.y+length(p.xz)*.36)*328.))-.5;
    float patina=noise2D(uv*vec2(16,61))-.5;
    float occ=1.;
    for(int k=1;k<=4;k++){
        float s=.008*float(k*k);
        occ-=.23*max(0.,1.-scene(p+n*s).x/s);
    }
    occ=clamp(occ,.16,1.);
    vec3 light=normalize(uLightMode==2?vec3(1,.16,.1):uLightMode==3?vec3(.12,.51,-1):vec3(-.83,.87,.54));
    float shadow=1.;
    for(float s=.008;s<.72;s*=1.55)shadow=min(shadow,clamp(scene(p+n*.004+light*s).x*3./s,0.,1.));
    float diffuse=.18+.82*max(dot(n,light),0.)*(.24+.76*shadow);
    vec3 metal=vec3(.41,.46,.5),body=metal*.09;
    float blur=.13;
    if(id==1.){metal=vec3(.044);body=vec3(.028,.017,.014);blur=.105;}
    if(id==2.){metal=vec3(.83,.41,.13);body=metal*.13;blur=.08;}
    if(id==3.){metal=vec3(.066);body=vec3(.45,.371,.245);blur=.19;}
    if(id==5.){metal=vec3(.042);body=vec3(.018,.021,.026);blur=.28;}
    if(id==6.){metal*=.82;blur=.17;}
    vec3 ns=normalize(n+vec3(grain,lathe,patina)*(id==2.?.098:.047));
    vec3 ref=reflect(rd,ns);
    vec3 spec=cards(normalize(ref+.23*p.xzy),blur)*mix(metal,vec3(.8),pow(clamp(1.+dot(rd,ns),0.,1.),5.));
    vec3 c=body*diffuse+spec*(.29+.71*shadow);
    c+=amber*spill(p)*(.035+body*.53+metal*(.15+.54*max(0.,-ref.z)));
    return c*occ*(1.+.21*grain+.32*patina+.24*lathe);
}
// Closed-form chord through a hollow discharge sheath near each wire.
// Terminate at the visible solid. A separate broad optical halo survives occlusion.
vec3 neon(vec3 o,vec3 d,float stop,out vec3 flare){
    vec3 sum=vec3(0);
    flare=vec3(0);
    for(int i=0;i<3;i++){
        if(drive[i]<.0001)continue;
        float t=(.105*float(1-i)-o.z)/d.z;
        vec3 p=o+t*d;
        float r=distances(p)[i];
        float end=stop-t;
        float chord=sqrt(max(0.,.000484-r*r));
        float inner=sqrt(max(0.,.00011-r*r));
        float path=clamp(end+chord,0.,2.*chord)-clamp(end+inner,0.,2.*inner);
        float strength=drive[i]*(.93+.15*noise2D(p.xy*41.));
        sum+=strength*(vec3(3.65,.56,.056)*path*36.+amber*1.24*bell(r/.031)*smoothstep(-.069,-.01,end));
        flare+=strength*vec3(1.,.068,.006)*(.27*exp(-r*22.)+.047*exp(-r*7.));
    }
    return sum;
}
// Intersect both sides of the etched foil, with a periodic seam and filtered edges.
void screenLayer(inout vec3 c,vec3 o,vec3 d,float stop,float side){
    float a=dot(d.xz,d.xz),b=dot(o.xz,d.xz);
    float det=b*b-a*(dot(o.xz,o.xz)-sq(.378));
    if(det<=0.)return;
    float t=(-b+side*sqrt(det))/a;
    vec3 p=o+d*t;
    if(t<0.||t>stop||abs(p.y-1.04)>.502)return;
    float angle=atan(p.x,p.z+1e-8);
    float dist=hexEdgeDist(vec2(angle*.378,p.y-1.04),TAU*.378/34.);
    float f=clamp(sqrt(det)/.378,.08,1.);
    float w=px*.53/f;
    float mask=clamp((.00153+w-dist)/(2.*w),0.,1.)-clamp((w-.00153-dist)/(2.*w),0.,1.);
    vec3 n=vec3(p.x,0,p.z)/.378;
    vec3 wire=vec3(.025,.026,.029)+.19*cards(reflect(d,n),.21)+amber*spill(p)*.21;
    wire*=.72+.42*noise2D(p.xy*194.)+.7*bell((dist-.0011)/.00048);
    c=mix(c,wire,mask*(side>0.?.53:1.));
}
vec3 render(vec2 uv){
    bool macro=uCamMode==1;
    vec3 eye=macro?vec3(.83,1.18,2.37):vec3(.923,1.54,4.91);
    vec3 fw=normalize(vec3(0,macro?1.055:.949,0)-eye);
    vec3 right=normalize(cross(fw,vec3(0,1,0)));
    vec3 d=normalize(fw*(macro?2.36:2.065)+right*uv.x+cross(right,fw)*uv.y);
    vec3 bg=vec3(.008,.014,.024)*(.39+1.85*bell((uv.x-.29)/.45)*bell((uv.y-.04)/.36));
    if(uLightMode==3)bg+=vec3(.15,.23,.34)*bell(length(uv)/.49);
    if(uLightMode==1)bg+=vec3(.08);
    vec3 c=bg;
    float floorT=eye.y/max(-d.y,.0001);
    vec3 g=eye+floorT*d;
    if(floorT<16.){
        float range=length(g.xz);
        float ao=smoothstep(.57,.85,range);
        float grain=.7+.35*noise2D(g.xz*87.)+.2*noise2D(g.xz*vec2(15,305));
        float shadow=smoothstep(.39,.95,length((g.xz-vec2(.45,-.24))*vec2(.56,1.)));
        vec3 ground=vec3(.021,.028,.04)*(.27+.73*shadow);
        ground+=amber*dot(drive,vec3(.055,.068,.094))*exp(-range*1.38)*smoothstep(.62,.93,range);
        ground+=vec3(.032,.038,.045)*bell((g.x+.73)/.27);
        c=mix(ground*grain*(.12+.88*ao),bg,smoothstep(5.3,10.,floorT));
    }
    if(abs(uv.x)>(macro?.67:.307))return c;
    float t=length(eye.xz)-.7;
    vec3 o=eye+t*d;
    float limit=min(1.8,floorT-t);
    float s=0.;
    bool glass=false;
    vec2 hit=vec2(0);
    for(int i=0;i<102;i++){
        if(s>=limit)break;
        vec3 p=o+s*d;
        vec2 m=scene(p);
        float h=shell(p);
        if(min(m.x,h)<.00032){glass=h<m.x;hit=m;break;}
        s+=min(m.x*.86,h);
    }
    if(glass){
        vec3 p=o+s*d;
        vec3 n=normalAt(p,true);
        float mu=clamp(-dot(n,d),0.,1.);
        float F=.042+.958*pow(1.-mu,5.);
        vec3 r=reflect(d,n);
        float wobble=noise2D(p.xy*vec2(37,6))-.5;
        vec3 env=cards(normalize(r+.21*vec3(p.x,p.y-1.,p.z)+.012*wobble),.009);
        // Secondary glints from the wall and finite rectangular light panels.
        vec3 rr=normalize(r+.58*vec3(p.x,p.y-1.12,p.z));
        float az=atan(rr.x,rr.z+1e-8);
        float panel=(1.-smoothstep(.038,.066,abs(az+1.29)))*(1.-smoothstep(.36,.43,abs(rr.y-.18)));
        float edge=bell((az-2.16)/.025)*bell((rr.y-.21)/.57);
        env+=vec3(.71,.84,1.)*(.85*panel+2.1*edge+4.2*bell(length(rr-normalize(vec3(-.43,.87,.23)))/.21));
        env+=vec3(.49,.66,.85)*bell((mu-.145)/.046)*.55;
        vec3 inside=refract(d,n,1./1.47);
        o=p+inside*.019;
        d=normalize(mix(d,inside,.048));
        s=0.;
        for(int i=0;i<152;i++){
            vec3 q=o+s*d;
            hit=scene(q);
            if(hit.x<.00028||s>1.28)break;
            s+=hit.x*.92;
        }
        if(hit.x<.00028)c=shade(o+s*d,d,hit.y);
        vec3 flare;
        c+=neon(o,d,s,flare);
        screenLayer(c,o,d,s,1.);
        screenLayer(c,o,d,s,-1.);
        float rim=bell((mu-.26)/.081);
        vec3 ghost=amber*spill(vec3(p.x*.64,p.y,.05))*(.018+rim*.23);
        c=c*exp(-vec3(.11,.066,.048)/max(.13,mu))*(1.-F)+env*F+ghost+flare;
    }else if(hit.y>.5)c=shade(o+s*d,d,hit.y);
    return c;
}
vec3 sampleTube(vec2 q){
    vec3 c=render((q-.5*uResolution)/uResolution.y);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722))*1.84);
    return .019+.963*pow(acesToneMap(max(c,vec3(0))),vec3(1./2.2));
}
void main(){
    float phase=3.*fract(uTime/3.);
    vec3 dt=abs(mod(phase-vec3(1.2,2.2,.2)+1.5,3.)-1.5);
    drive=1.-smoothstep(vec3(.432),vec3(.568),dt);
    drive=mix(drive,drive.zxy,smoothstep(.12,.88,uOpen));
    if(uLightMode==1)drive=vec3(0.);
    px=(uCamMode==1?1.06:2.42)/uResolution.y;
    fragColor=vec4(.5*(sampleTube(gl_FragCoord.xy+vec2(.24,.18))+sampleTube(gl_FragCoord.xy-vec2(.24,.18))),1.);
}
