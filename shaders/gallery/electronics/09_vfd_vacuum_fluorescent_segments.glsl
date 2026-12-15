#version 300 es
// VFD | Schlick reflectance, Beer-Lambert transmission.
// Inigo Quilez distance formulas and tetrahedral normals, Narkowicz ACES.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-electronics-lib-09-vfd-vacuum-fluorescent-segments
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;

// VFD envelope geometry constants (in local VFD coordinates)
const vec3  ENV_HALF   = vec3(1.28, 0.46, 0.102);

const float PIN_Y_BOT=-.78, PIN_RAD=.011;
float px,phase;
float inside(float d){return 1.-smoothstep(-px,px,d);}
float sq(float x){return x*x;}
float hash21(vec2 p) {
    p = fract(p * vec2(234.34, 435.345));
    p += dot(p, p + 34.23);
    return fract(p.x * p.y);
}

float valueNoise(vec2 p) {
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
// SDF Primitives
// -----------------------------------------------------------------------------
float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float sdBox2D(vec2 p, vec2 b) {
    vec2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float sdTaperedCapsule(vec3 p, vec3 a, vec3 b, float r1, float r2) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - mix(r1, r2, h);
}

// -----------------------------------------------------------------------------
// Hero SDF (VFD Glass Envelope, Frit Seal, Exhaust Pip, Metallic Solder Pins)
// -----------------------------------------------------------------------------
vec2 mapHeroMat(vec3 p) {
    vec3 q = p;

    // 1. Flat glass envelope with subtle fused-glass perimeter seam
    float dGlass = sdRoundBox(q, ENV_HALF, 0.013);
    // Subtle perimeter seal flange around the midplane (z = 0)
    float dFlange = sdRoundBox(q, vec3(ENV_HALF.x + 0.012, ENV_HALF.y + 0.012, 0.024), 0.010);
    dGlass = min(dGlass, dFlange);

    // Glass vacuum exhaust pip protruding from the right edge (+x)
    float dPip = sdTaperedCapsule(
        q,
        vec3(ENV_HALF.x - 0.02, 0.02, -0.01),
        vec3(ENV_HALF.x + 0.14, 0.02, -0.01),
        0.042, 0.016
    );
    dGlass = min(dGlass, dPip);

    vec2 res = vec2(dGlass, 1.0); // mat 1 = glass envelope

    // 2. Dark ceramic frit seal strip along bottom edge where pins emerge
    float dFrit = sdRoundBox(
        q - vec3(0.0, -ENV_HALF.y - 0.018, 0.0),
        vec3(1.16, 0.026, 0.036),
        0.008
    );
    if (dFrit < res.x) res = vec2(dFrit, 3.0); // mat 3 = dark ceramic frit

    // 3. Row of 17 metallic solder-pin legs along bottom edge
    const float pinPitch = 0.138;
    float pinIdx = clamp(round(q.x / pinPitch), -8.0, 8.0);
    vec3 qp = q;
    qp.x -= pinIdx * pinPitch;

    // Upper pin shoulder emerging from frit seal
    float dPinShoulder = sdRoundBox(
        qp - vec3(0.0, -ENV_HALF.y - 0.048, 0.0),
        vec3(0.021, 0.036, 0.015),
        0.005
    );
    // Main vertical solder-pin leg tapering slightly toward tip
    float pinMidY = 0.5 * (-ENV_HALF.y - 0.06 + PIN_Y_BOT);
    float pinHalfH = 0.5 * ((-ENV_HALF.y - 0.06) - PIN_Y_BOT);
    float dPinBody = sdRoundBox(
        qp - vec3(0.0, pinMidY, 0.0),
        vec3(0.011, pinHalfH, 0.011),
        0.004
    );
    // Rounded foot contact tip right at PIN_Y_BOT
    float dPinTip = sdCapsule(
        qp,
        vec3(0.0, PIN_Y_BOT + 0.02, 0.0),
        vec3(0.0, PIN_Y_BOT, 0.0),
        PIN_RAD
    );
    float dPins = min(min(dPinShoulder, dPinBody), dPinTip);

    if (dPins < res.x) res = vec2(dPins, 2.0); // mat 2 = tinned metallic solder pins

    return res;
}

float mapHero(vec3 p) {
    return mapHeroMat(p).x;
}

float mapScene(vec3 p) {
    return min(p.z+.102, mapHero(p));
}

// Unit-weight tetrahedral normal (QA rule 1)
vec3 calcNormalHero(vec3 p) {
    const float h = 0.0008;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapHero(p + k.xyy * h) +
        k.yyx * mapHero(p + k.yyx * h) +
        k.yxy * mapHero(p + k.yxy * h) +
        k.xxx * mapHero(p + k.xxx * h)
    );
}

// Clean hero-only soft shadow (QA rule 3: no ph, tMin=0.025, step max(h,0.015))
float calcSoftShadow(vec3 ro, vec3 rd, float tMax, float k) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 52; i++) {
        float h = mapHero(ro + rd * t);
        res = min(res, k * h / t);
        t += max(h, 0.015);
        if (res < 0.004 || t > tMax) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.02 + 0.045 * float(i);
        float d = mapScene(p + h * n);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 2.4 * occ, 0.15, 1.0);
}

// -----------------------------------------------------------------------------
float sdHexSeg(vec2 p, float halfLen, float halfThick) {
    p = abs(p);
    // Straight section + 45-degree mitered tip
    float dRect = max(p.y - halfThick, p.x - halfLen);
    float dMiter = (p.x - (halfLen - halfThick) + p.y) * 0.70710678 - halfThick * 0.70710678;
    return max(dRect, dMiter);
}

// Returns bitmask for 7 segments: bit 0=top(a), 1=TR(b), 2=BR(c), 3=bot(d), 4=BL(e), 5=TL(f), 6=mid(g)
int digitMask(int d) {
    if (d == 0) return 0x3F; // 0111111
    if (d == 1) return 0x06; // 0000110
    if (d == 2) return 0x5B; // 1011011
    if (d == 3) return 0x4F; // 1001111
    if (d == 4) return 0x66; // 1100110
    if (d == 5) return 0x6D; // 1101101
    if (d == 6) return 0x7D; // 1111101
    if (d == 7) return 0x07; // 0000111
    if (d == 8) return 0x7F; // 1111111
    return 0x6F;             // 1101111 (9)
}

vec3 acesToneMap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    vec3 mapped = clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
    // Gentle linear range guard so 0% clips to 255 and 0% crushes to 0
    return 0.0045 + mapped * 0.945;
}

// -----------------------------------------------------------------------------
// Four accumulators: printed pad, driven area, short and wide scatter.
vec4 pad(float d,float drive){
    float a=inside(d);
    return vec4(a,drive*vec3(a,exp(-max(d,0.)*98.),exp(-max(d,0.)*22.)));
}
vec4 digit(vec2 p,int a,int b,float state){
    p.x-=.085*p.y;
    vec4 ink=vec4(0);
    for(int i=0;i<7;++i){
        float drive=mix(float((a>>i)&1),float((b>>i)&1),state);
        bool h=i==0||i==3||i==6;
        float y=i==0?.194:(i==3?-.194:0.);
        vec2 uv=h?p-vec2(0,y):p.yx-vec2(i==1||i==5?.097:-.097,i<3?.096:-.096);
        float d=sdHexSeg(uv,h?.090:.091,.022);
        vec4 v=pad(d,drive);
        ink.xy=max(ink.xy,v.xy);
        ink.zw+=v.zw;
    }
    return ink;
}
// Two correlated detector outputs. Integer harmonics share a three-second period.
float level(float side){
    float a=phase-.29*side;
    float signal=4.85+1.65*sin(2.*a+2.4)+1.45*sin(5.*a+1.5)
                 +.94*sin(7.*a+.7+side)+.86*cos(3.*a+side*2.);
    return clamp(signal+2.35*uOpen,1.,9.);
}
vec3 phosphor(vec4 m,vec3 pigment,float powder){
    float gain=uLightMode==1?.065:1.;
    return pigment*gain*(m.y*powder+.092*m.z+.023*m.w);
}
vec3 chamber(vec3 q,vec3 rd){
    // Parallel wall: ray resumes its incident direction after the cover.
    vec3 r=refract(rd,vec3(0,0,1),1./1.52);
    vec2 cover=q.xy+r.xy*(-.027/r.z);
    vec2 slope=rd.xy/rd.z;
    vec2 p=cover-.099*slope, g=cover-.051*slope, w=cover-.019*slope;
    float state=smoothstep(.32,.68,uOpen);
    float grain=valueNoise(p*397.);
    float light=uLightMode==1?2.:(uLightMode==3?.57:1.);
    vec3 c=vec3(.009,.013,.019)*(.8+.35*grain)*light;
    float pin=clamp(round(p.x/.138),-8.,8.);
    vec2 lead=p-vec2(pin*.138,-.337);
    float lug=sdBox2D(lead+vec2(0,.016),vec2(.015,.025));
    lead.x+=sign(pin)*.022*smoothstep(.012,.043,lead.y);
    float trace=min(lug,sdBox2D(lead-vec2(0,.045),vec2(.004,.039)));
    c+=vec3(.13,.104,.073)*inside(trace)*(.45+.55*grain)*light;
    c+=vec3(.11)*inside(length(lead)-.008);
    c+=vec3(.093,.087,.073)*inside(abs(length(lead-vec2(0,.084))-.006)-.003);
    vec4 aqua=vec4(0),hot=vec4(0);
    for(int i=0;i<4;i++){
        float x=float(i)*.312-.89+step(1.5,float(i))*.094;
        int a=i==0?1:i==1?2:i==2?4:8;
        int b=i==0?0:i==1?9:i==2?3:5;
        aqua+=digit(p-vec2(x,-.014),digitMask(a),digitMask(b),state);
        if(i<3)aqua+=pad(sdBox2D(p-vec2(x,.261),vec2(.066,.010)),i==0?1.-state:i==1?state:0.);
    }
    vec2 dotUV=p-vec2(-.375,-.014);
    dotUV.x-=dotUV.y*.105;
    aqua+=pad(length(vec2(dotUV.x,abs(dotUV.y)-.081))-.022,.015+.985*smoothstep(-.4,.45,cos(3.*phase)));
    for(int i=0;i<9;i++){
        float y=float(i)*.051-.216;
        for(int j=0;j<2;j++){
            vec2 uv=p-vec2(.588+.264*float(j),y);
            float drive=smoothstep(-.49,.49,level(float(j))-float(i)-.5);
            vec4 m=pad(sdBox2D(uv,vec2(.091,.014))-.002,drive);
            if(i>5)hot+=m;else aqua+=m;
        }
        aqua+=pad(sdBox2D(p-vec2(.72,y),vec2(i%3==0?.018:.009,.003)),.23);
    }
    // L and R channel legends, etched from the same phosphor.
    vec2 l=p-vec2(.588,.259),b=p-vec2(.852,.259);
    float letter=min(sdBox2D(l+vec2(.014,0),vec2(.004,.022)),sdBox2D(l+vec2(0,.018),vec2(.018,.004)));
    letter=min(letter,sdBox2D(b+vec2(.014,0),vec2(.004,.022)));
    letter=min(letter,abs(sdBox2D(b-vec2(0,.009),vec2(.013,.010)))-.0038);
    letter=min(letter,sdBox2D(vec2(b.x+.68*b.y-.003,b.y+.011),vec2(.004,.011)));
    aqua+=pad(letter,.65);
    float powder=.7+.56*grain;
    c=mix(c,vec3(.054,.073,.075)*light*powder,clamp(aqua.x+hot.x,0.,1.));
    vec3 emission=phosphor(aqua,vec3(.102,2.38,1.54),powder)+phosphor(hot,vec3(2.6,.39,.04),powder);
    c+=emission;
    // Fine etched control mesh with individual welded frames.
    float gate=sdBox2D(g,vec2(1.058,.305));
    float rail=min(abs(gate),min(abs(g.x-.38),min(abs(g.x+.734),min(abs(g.x+.015),abs(abs(g.x+.375)-.048)))));
    float metal=.035+.105*sq(sin(4.*g.x+g.y))+.055*grain;
    vec2 mesh=g/.013;
    vec2 period=vec2(1,1.73205);
    vec2 v=mod(mesh,period)-.5*period,t=mod(mesh+.5*period,period)-.5*period;
    v=abs(dot(v,v)<dot(t,t)?v:t);
    float d=.5-max(v.x,dot(v,vec2(.5,.866025)));
    float wire=inside(d*.013-.00049)*min(1.,.00078/px);
    c=mix(c,vec3(metal*.35)*light,wire*inside(gate)*.76);
    c=mix(c,vec3(.87,.96,1.)*metal*light,inside(rail-.0034)*inside(gate-.004)*.82);
    // Tensioned cathodes and folded end clamps.
    float row=clamp(round(w.y/.121),-2.,2.);
    vec2 end=vec2(abs(w.x)-1.102,w.y-row*.121);
    float tab=sdBox2D(end,vec2(.035,.015));
    float anchor=sdBox2D(vec2(end.x-.03,w.y),vec2(.012,.287));
    c=mix(c,vec3(.28,.22,.153)*(.22+.63*exp(-sq((abs(end.y)-.011)*311.))+.33*exp(-sq((end.x-.034)*211.))+.13*grain),inside(min(tab,anchor)));
    c=mix(c,vec3(.045,.029,.024),inside(max(abs(end.y)-.0008,end.x))*min(1.,.0011/px));
    c+=vec3(.31,.26,.2)*inside(length(end)-.007);
    c+=emission*.045;
    float border=sdBox2D(cover,vec2(1.174,.375))-.017;
    vec3 seal=vec3(.017,.021,.025)*(.58+.76*valueNoise(cover*165.));
    seal+=vec3(.055,.084,.081)*exp(-abs(border-.026)*270.);
    seal+=vec3(.023,.039,.036)*smoothstep(.032,.061,border);
    // A second reflected image appears inside the front wall at the seal.
    float edge=sdBox2D(q.xy,vec2(1.201,.405))-.021;
    seal+=vec3(.094,.124,.116)*exp(-abs(edge)*370.);
    seal+=vec3(.056,.067,.058)*exp(-abs(edge-.012)*580.);
    c=mix(c,seal,inside(-border));
    return c*exp(-vec3(.44,.25,.28)/abs(r.z));
}
vec3 studio(vec3 r,vec3 p){
    vec3 c=vec3(.024,.031,.044);
    float a=r.x+.34*p.x+.29*r.y+.13*p.y;
    c+=vec3(.82,.93,1.1)*smoothstep(.59,.74,a)*smoothstep(.12,.44,r.z);
    c+=vec3(.27,.34,.39)*exp(-sq((a-.53)/.009))*smoothstep(.15,.45,r.z);
    c+=vec3(2.5,2.22,1.91)*smoothstep(.66,.76,-r.x-.22*r.y);
    c+=vec3(2.1,2.39,2.7)*smoothstep(.68,.82,r.y+.25*r.x);
    c+=vec3(1.4,1.24,.99)*exp(-sq((r.z-.09)*14.));
    return c;
}
vec3 render(vec2 frag){
    vec2 uv=(frag-.5*uResolution)/min(uResolution.y,uResolution.x*.75);
    bool macro=uCamMode==1;
    vec3 target=macro?vec3(.45,-.025,.0):vec3(.035,-.159,0);
    vec3 ro=target+(macro?vec3(.58,-.85,1.95):vec3(-1.38,-2.64,4.68));
    vec3 f=normalize(target-ro),x=normalize(cross(f,vec3(0,1,0))),y=cross(x,f);
    uv=(macro?mat2(.998,-.063,.063,.998):mat2(.945,-.327,.327,.945))*uv;
    vec3 rd=normalize(f*2.35+x*uv.x+y*uv.y);
    float floorT=(-.102-ro.z)/rd.z;
    float t=(.103-ro.z)/rd.z;
    vec2 hit=vec2(0);
    for(int i=0;i<96;i++){
        hit=mapHeroMat(ro+t*rd);
        if(hit.x<.00015||t>=floorT)break;
        t+=hit.x;
    }
    vec3 key=normalize(uLightMode==2?vec3(.96,.15,.23):uLightMode==3?vec3(.16,1.,.39):vec3(-.68,.78,.94));
    vec3 c;
    px=t/(2.35*min(uResolution.y,uResolution.x*.75))*.64;
    if(t>=floorT||hit.x>.00015){
        vec3 p=ro+floorT*rd;
        float shadow=calcSoftShadow(p+vec3(0,0,.003),key,1.8,7.);
        float ao=1.-.85*exp(-max(0.,sdBox2D(p.xy,ENV_HALF.xy))*16.);
        float grain=.75+.26*valueNoise(p.xy*361.)+.14*valueNoise(p.xy*72.)+.18*valueNoise(p.xy*7.);
        c=vec3(.033,.046,.061)*grain*ao*(.24+shadow*.83)*exp(-.41*dot(p.xy,p.xy));
        c+=vec3(.003,.004,.006);
    }else{
        vec3 p=ro+t*rd,n=calcNormalHero(p);
        vec3 r=reflect(rd,n);
        float fres=pow(clamp(1.+dot(n,rd),0.,1.),5.);
        vec3 env=studio(r,p);
        float light=max(0.,dot(n,key));
        if(hit.y==1.){
            vec3 side=vec3(.018,.046,.041)*(.28+light+.58*sq(cos(72.*p.z)));
            side+=vec3(.048,.084,.073)*exp(-sq((abs(p.z)-.073)/.006));
            if(p.x>1.28)side+=vec3(.06,.1,.09)*sq(sin(106.*p.y));
            bool front=n.z>.94&&p.z>.098;
            c=front?chamber(p,rd):side;
            c=mix(c,env,(front?.043:.14)+.8*fres);
            if(uLightMode==2)c+=vec3(.09,.07,.04)*exp(-sq((p.x-.24*p.y-1.)*6.));
            if(uLightMode==3)c+=vec3(.12,.16,.21)*light*light+vec3(.04,.067,.088)*smoothstep(.17,.5,p.y);
        }else if(hit.y==2.){
            float brush=.75+.39*valueNoise(p.xy*vec2(514,46));
            float shine=.5+.5*cos(26.*p.y+2.6*p.x);
            c=vec3(.98,.92,.81)*brush*(env*.29+.014+.072*light+.58*shine*shine);
            c*=smoothstep(.45,.59,-p.y)*.79+.21;
        }else c=vec3(.032,.026,.024)*(.32+light)*(.65+.55*valueNoise(p.xz*182.))+env*.044;
    }
    if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
    return pow(acesToneMap(c),vec3(1./2.2));
}
void main(){
    phase=2.*PI*fract(uTime/3.);
    vec2 d=vec2(.23,.24);
    fragColor=vec4(.5*(render(gl_FragCoord.xy+d)+render(gl_FragCoord.xy-d)),1.);
}
