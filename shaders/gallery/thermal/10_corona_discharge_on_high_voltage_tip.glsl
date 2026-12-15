#version 300 es
// Corona discharge | https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-thermal-lib-10-corona-discharge-on-high-voltage-tip
// Hash: David Hoskins. Distance functions, smooth union and tetrahedral normal:
// Inigo Quilez. ACES fit: Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// Constants & Geometry Parameters
// ============================================================================
const float PI = 3.14159265359;
const float TAU = 6.28318530718;
const vec3 TIP_POS = vec3(0.0, 2.18, 0.0);

// Material IDs
const int MAT_BENCH     = 0;
const int MAT_BASE      = 1; // Dark gunmetal machined base & hex bolts
const int MAT_PORCELAIN = 2; // Glazed ribbed HV porcelain insulator
const int MAT_STEEL     = 3; // Polished machined stainless steel (cap, toroid, needle)

// ============================================================================
// Hash & Procedural Noise
// ============================================================================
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

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 4; i++) {

        vec2 f = fract(p);
        f = f * f * (3.0 - 2.0 * f);
        vec2 i2 = floor(p);
        float n = mix(
            mix(hash12(i2), hash12(i2 + vec2(1.0, 0.0)), f.x),
            mix(hash12(i2 + vec2(0.0, 1.0)), hash12(i2 + vec2(1.0, 1.0)), f.x),
            f.y
        );
        v += a*n;
        p = m * p * 2.07;
        a *= 0.5;
    }
    return v;
}

// ============================================================================
// SDF Primitives & Smooth Booleans
// ============================================================================
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float sdCylinder(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float sdCappedCone(vec3 p, float h, float r1, float r2) {
    vec2 q = vec2(length(p.xz), p.y);
    vec2 k1 = vec2(r2, h);
    vec2 k2 = vec2(r2 - r1, 2.0 * h);
    vec2 ca = vec2(q.x - min(q.x, (q.y < 0.0) ? r1 : r2), abs(q.y) - h);
    vec2 cb = q - k1 + k2 * clamp(dot(k1 - q, k2) / dot(k2, k2), 0.0, 1.0);
    float s = (cb.x < 0.0 && ca.y < 0.0) ? -1.0 : 1.0;
    return s * sqrt(min(dot(ca, ca), dot(cb, cb)));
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

float sdHexPrism(vec3 p, vec2 h) {
    const vec3 k = vec3(-0.8660254, 0.5, 0.57735);
    p = abs(p);
    p.xz -= 2.0 * min(dot(k.xy, p.xz), 0.0) * k.xy;
    vec2 d = vec2(
        length(p.xz - vec2(clamp(p.x, -k.z * h.x, k.z * h.x), h.x)) * sign(p.z - h.x),
        p.y - h.y
    );
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

// ============================================================================
vec2 sector(vec2 p,float count){
    float a=mod(atan(p.y,p.x+1e-8)+PI/count,TAU/count)-PI/count;
    return length(p)*vec2(cos(a),sin(a));
}
float disk(vec3 p,float y,float r,float h,float b){
    return sdCylinder(p-vec3(0,y,0),r-b,h-b)-b;
}
vec2 mapHeroMat(vec3 p){
    float r=length(p.xz), y=p.y;
    if(r>.78)return vec2(r-.72,1.);
    float base=1e3,cer=1e3,steel=1e3,bronze=1e3;
    if(y<.55){
        base=min(disk(p,.057,.706,.057,.012),disk(p,.157,.405,.043,.009));
        base=min(base,sdCappedCone(p-vec3(0,.225,0),.033,.361,.302)-.008);
        base=max(base,-sdTorus(p-vec3(0,.048,0),vec2(.706,.006)));
        vec2 uv=sector(p.xz,6.)-vec2(.563,0);
        vec3 b=vec3(uv.x,y-.154,uv.y);
        steel=disk(b,-.031,.077,.009,.003);
        float nut=sdHexPrism(b,vec2(.051,.021))-.003;
        nut=max(nut,-sdHexPrism(b-vec3(0,.026,0),vec2(.024,.019)));
        steel=min(steel,nut);
    }else base=y-.27;
    cer=sdCappedCone(p-vec3(0,.697,0),.444,.235,.179)-.015;
    if(y<1.55){
        for(int i=0;i<5;i++){
            float k=float(i),h=.36+.169*k,R=.433-.012*k;
            vec3 q=p-vec3(0,h,0);
            // Arc of the glazed skirt from the thick throat to rolled drip edge.
            vec2 a=vec2(.191,.057), b=vec2(R,0.);
            vec2 v=b-a, rel=vec2(r,q.y)-a;
            float u=clamp(dot(rel,v)/dot(v,v),0.,1.);
            float shed=(length(rel-v*u)-mix(.046,.019,u))*.88;
            shed=smin(shed,sdTorus(q+vec3(0,.011,0),vec2(R-.004,.021)),.015);
            cer=smin(cer,shed,.043);
        }
    }
    if(y>.75){
        steel=min(steel,disk(p,1.194,.253,.064,.016));
        steel=min(steel,sdCappedCone(p-vec3(0,1.285,0),.03,.231,.174)-.009);
        steel=min(steel,disk(p,1.359,.164,.049,.012));
        vec2 uv=sector(mat2(.8,.6,-.6,.8)*p.xz,3.);
        float arms=sdCapsule(vec3(uv.x,y,uv.y),vec3(.145,1.341,0),vec3(.476,1.381,0),.022);
        float torus=sdTorus(p-vec3(0,1.381,0),vec2(.48,.053));
        steel=smin(steel,smin(arms,torus,.015),.007);
        bronze=disk(p,1.425,.123,.022,.005);
        bronze=min(bronze,sdHexPrism(p-vec3(0,1.489,0),vec2(.095,.04))-.004);
        bronze=min(bronze,sdCappedCone(p-vec3(0,1.557,0),.027,.087,.052)-.005);
        steel=min(steel,disk(p,1.748,.04,.168,.003));
        steel=min(steel,sdCappedCone(p-vec3(0,2.046,0),.132,.038,.001)-.002);
    }else steel=min(steel,1.13-y);
    vec2 h=base<cer?vec2(base,1):vec2(cer,2);
    if(steel<h.x)h=vec2(steel,3);
    if(bronze<h.x)h=vec2(bronze,4);
    return h;
}
float mapHero(vec3 p) {
    return mapHeroMat(p).x;
}

// ============================================================================
// Normals, Soft Shadow & AO (Zero-Bug Rules Enforced)
// ============================================================================
// Rule 1: Unit-weight tetrahedral normals
vec3 calcHeroNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.00032;
    return normalize(
        k.xyy * mapHero(p + k.xyy * e) +
        k.yyx * mapHero(p + k.yyx * e) +
        k.yxy * mapHero(p + k.yxy * e) +
        k.xxx * mapHero(p + k.xxx * e)
    );
}

// Rule 3: Clean hero-only soft shadow (no ph), tMin=0.025, step max(h, 0.015)
float calcSoftShadow(vec3 ro, vec3 rd, float tMax, float k) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 48; i++) {
        float h = mapHero(ro + rd * t);
        if (h < 0.001) return 0.0;
        res = min(res, k * h / t);
        t += max(h, 0.015);
        if (t > tMax) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.02 + 0.055 * float(i);
        float d = min(p.y + h * n.y, mapHero(p + n * h));
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.1 * occ, 0.08, 1.0);
}

// ============================================================================
float D_GGX(float NoH, float a) {
    float a2 = a * a;
    float d = (NoH * NoH) * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d + 1e-6);
}

float G_Smith(float NoV, float NoL, float rough) {
    float k = (rough + 1.0);
    k = (k * k) * 0.125;
    float gV = NoV / (NoV * (1.0 - k) + k);
    float gL = NoL / (NoL * (1.0 - k) + k);
    return gV * gL;
}

vec3 F_Schlick(float VoH, vec3 F0) {
    return F0 + (1.0 - F0) * pow(clamp(1.0 - VoH, 0.0, 1.0), 5.0);
}

vec3 shadeLight(vec3 N, vec3 V, vec3 L, vec3 radiance, vec3 albedo, float metallic, float rough, float clearcoat) {
    float NoL = max(dot(N, L), 0.0);
    if (NoL <= 0.0) return vec3(0.0);
    float NoV = max(dot(N, V), 0.001);
    vec3 H = normalize(V + L);
    float NoH = max(dot(N, H), 0.0);
    float VoH = max(dot(V, H), 0.0);

    vec3 F0 = mix(vec3(0.04), albedo, metallic);
    float a = max(rough * rough, 0.004);
    float D = D_GGX(NoH, a);
    float G = G_Smith(NoV, NoL, rough);
    vec3 F = F_Schlick(VoH, F0);

    vec3 spec = (D * G * F) / (4.0 * NoV * NoL + 0.001);
    vec3 kD = (1.0 - F) * (1.0 - metallic);
    vec3 diff = kD * albedo / PI;

    // Optional glazed porcelain clearcoat lobe
    vec3 ccSpec = vec3(0.0);
    if (clearcoat > 0.01) {
        float ccD = D_GGX(NoH, 0.025);
        float ccG = G_Smith(NoV, NoL, 0.14);
        vec3 ccF = F_Schlick(VoH, vec3(0.055));
        ccSpec = clearcoat * (ccD * ccG * ccF) / (4.0 * NoV * NoL + 0.001);
    }

    return (diff + spec + ccSpec) * radiance * NoL;
}

// ============================================================================
// ACES Filmic Tone Mapping
// ============================================================================
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// ============================================================================
float phase,energy,volt,pix;
vec3 violet=vec3(.34,.17,1.);
float sq(float x){return x*x;}
// Project each optically thin emitting segment into the ray's normal plane.
float channel(vec3 ro,vec3 rd,vec3 a,vec3 b,float width,float stop){
    vec3 v=b-a,h=a-ro;
    vec3 axis=v-rd*dot(v,rd),offset=h-rd*dot(h,rd);
    float u=clamp(-dot(axis,offset)/max(dot(axis,axis),1e-10),0.,1.);
    if(dot(h+u*v,rd)>stop)return 0.;
    float d=length(offset+u*axis);
    float w=sqrt(width*width+pix*pix*.36);
    return width/w*exp(-sq(d/w))+.18*exp(-d/(width*3.8));
}
vec3 discharge(vec3 ro,vec3 rd,float stop){
    ro-=TIP_POS;
    float r=length(cross(rd,ro));
    vec3 glow=energy*(vec3(.15,.049,.51)*exp(-8.6*r)+vec3(.48,.53,1.)*2.4*exp(-44.*r));
    if(r>1.18 || rd.y*length(ro)+ro.y<-.46)return glow;
    float sum=0.;
    for(int i=0;i<22;i++){
        float f=float(i),s=f*7.47+5.23;
        float freq=2.+mod(f,3.);
        float clock=phase*freq+hash11(s);
        float age=fract(clock);
        float burst=mod(floor(clock),freq);
        float front=smoothstep(0.,.44,age);
        float amp=smoothstep(0.,.18,age)*(1.-smoothstep(.46,1.,age));
        float angle=f*2.4+.45*(hash11(s+burst*8.)-.5);
        float elev=.19+1.31*hash11(s+2.+burst);
        vec3 dir=vec3(cos(angle)*cos(elev),sin(elev),sin(angle)*cos(elev));
        float span=(.33+.42*hash11(s+4.+burst))*(.85+.115*volt);
        if(r>span*1.45+.10)continue;
        vec3 a=vec3(0);
        float trunk=0.,forks=0.;
        s+=burst*17.;
        float split=2.+floor(hash11(s+5.2)*3.);
        for(int j=0;j<21;j++){
            float k=float(j),u=(k+.5)/21.;
            float n=s+k*2.75;
            vec3 b=a+span/21.*(dir+.78*(vec3(hash11(n),hash11(n+1.),hash11(n+2.))-.5));
            float intensity=amp*(1.-smoothstep(front-.19,front+.07,u))*(1.-.84*u);
            float width=.0046-.003*u;
            trunk=max(trunk,intensity*channel(ro,rd,a,b,width,stop));
            if(k==split || k==split+4. || k==split+8. || k==split+11.){
                vec3 side=normalize(dir+1.55*(vec3(hash11(n+3.),hash11(n+6.),hash11(n+7.))-.5));
                vec3 c=b;
                float fork=0.;
                float stride=.021+.034*hash11(n+4.7);
                for(int m=0;m<8;m++){
                    float z=n+float(m)*6.;
                    vec3 endPt=c+span*stride*(side+.65*(vec3(hash11(z+2.),hash11(z+4.),hash11(z+8.))-.5));
                    fork=max(fork,intensity*.65*(1.-float(m)*.12)*smoothstep(u,u+stride*float(m+1),front)*channel(ro,rd,c,endPt,width*.56,stop));
                    c=endPt;
                }
                forks+=fork;
            }
            a=b;
        }
        sum+=trunk+forks;
    }
    return glow+energy*sum*mix(vec3(.30,.52,1.65),vec3(.50,.23,1.45),smoothstep(.08,.46,r));
}
vec3 studio(vec3 r,float blur){
    float a=atan(r.x,r.z+1e-7);
    float h=r.y;
    float strip=1.-smoothstep(.19,.19+blur,abs(a+.98));
    float edge=exp(-sq((a-2.12)/(.14+blur)));
    float top=exp(-sq((h-.82)/.115));
    vec3 c=vec3(.018,.024,.039)+vec3(.08,.12,.19)*exp(-sq((h+.14)/.13));
    c+=vec3(1.42,1.35,1.23)*strip*(1.-smoothstep(.48,.72,abs(h)));
    c+=vec3(.68,1.22,2.)*edge+vec3(.42,.49,.71)*top;
    c+=vec3(.69,.71,.85)*exp(-sq((a-.56)/(.045+blur)));
    return c;
}
// Finite key and rim apertures cast penumbrae across the sloping glaze.
// Project the obscuring rim onto the receiving shed in light space.
float skirtLight(vec3 p,vec3 l){
    float visibility=1.;
    for(int i=0;i<5;i++){
        float height=.36+.169*float(i)-p.y;
        float radius=.433-.012*float(i);
        float along=height/l.y;
        float clearance=length(p.xz+l.xz*along)-radius-.018;
        float blur=.016+.32*max(along,0.);
        visibility*=mix(1.,smoothstep(-blur,blur,clearance),smoothstep(.04,.083,height));
    }
    float t=max(0.,1.174-p.y)/l.y;
    visibility*=smoothstep(-.07-.22*t,.07+.22*t,length(p.xz+l.xz*t)-.254);
    return visibility;
}
vec3 render(vec2 uv){
    bool closeUp=uCamMode==1;
    vec3 ta=vec3(0,closeUp?2.34:1.34,0);
    vec3 ro=closeUp?vec3(-1.4,2.72,2.65):vec3(2.27,3.08,5.32);
    vec3 w=normalize(ta-ro),right=normalize(cross(w,vec3(0,1,0)));
    float lens=closeUp?1.94:1.72;
    vec3 rd=normalize(w*lens+uv.x*right+uv.y*cross(right,w));
    pix=length(ro-TIP_POS)/(lens*uResolution.y);
    vec3 key=normalize(vec3(-.68,.78,.29));
    if(uLightMode==2)key=normalize(vec3(1,.17,.19));
    if(uLightMode==3)key=normalize(vec3(-.25,.44,-1));
    vec3 rim=normalize(vec3(.6,.43,-.68));
    float t=length(ro-ta)-1.95;
    float floorT=rd.y<-.0001?-ro.y/rd.y:10000.;
    float stop=min(floorT,length(ro-ta)+1.55);
    vec2 h=vec2(1);
    for(int i=0;i<135;i++){
        if(t>stop)break;
        h=mapHeroMat(ro+t*rd);
        if(h.x<.00023)break;
        t+=.92*h.x;
    }
    bool obj=t<=stop && h.x<.00023;
    if(!obj)t=floorT;
    vec3 p=ro+rd*t;
    vec3 col=vec3(.003,.005,.012)+vec3(.009,.021,.042)*exp(-5.*dot(uv-vec2(-.33,-.15),uv-vec2(-.33,-.15)));
    if(obj || t<13.){
        vec3 n=obj?calcHeroNormal(p):vec3(0,1,0);
        float ao=obj?calcAO(p,n):smoothstep(.62,1.13,length(p.xz))*.83+.17;
        float shadow=calcSoftShadow(p+n*.008,key,4.,3.5);
        float edge=calcSoftShadow(p+n*.008,rim,4.,8.);
        if(!obj){
            float grain=fbm2(p.xz*31.)+.3*hash12(floor(p.xz*311.));
            vec3 slate=vec3(.025,.037,.059)*(.57+.67*grain);
            vec3 ground=slate*ao*(.21+shadow*.86+edge*.43)*exp(-.18*dot(p.xz,p.xz));
            col=mix(ground,col,smoothstep(1.3,6.,length(p.xz)));
        }else{
            bool glaze=h.y==2.;
            if(glaze){
                shadow=skirtLight(p,key);
                edge=skirtLight(p,rim);
            }
            vec3 tint=glaze?vec3(.81,.82,.76):h.y==1.?vec3(.106,.134,.18):h.y==4.?vec3(.79,.44,.18):vec3(.64,.72,.8);
            float rough=glaze?.24:h.y==1.?.36:.22;
            float cut=mix(p.y,length(p.xz),smoothstep(.67,.95,abs(n.y)));
            float grind=fbm2(vec2(cut*135.,p.z*4.))-.48;
            float fleck=fbm2((p.xy+p.z*.61)*164.)-.48;
            vec3 ns=normalize(n+vec3(fleck,grind,-fleck)*(glaze?.009:.034));
            vec3 R=reflect(rd,ns);
            vec3 env=studio(R,rough*.48);
            float reach=.012;
            for(int j=0;j<24;j++){
                vec3 point=p+.004*n+reach*R;
                vec2 nearby=mapHeroMat(point);
                if(nearby.x<.001){
                    vec3 nr=calcHeroNormal(point);
                    vec3 bounce=nearby.y==2.?vec3(.24,.31,.36):vec3(.08,.09,.13);
                    bounce*=.26+.7*max(dot(nr,key),0.);
                    env=mix(env,bounce+.24*studio(reflect(R,nr),.23),.88*(1.-smoothstep(.32,1.,reach)));
                    break;
                }
                reach+=nearby.x;
                if(reach>1.)break;
            }
            float metal=glaze?0.:.94;
            vec3 spec=F_Schlick(max(dot(-rd,ns),0.),mix(vec3(.045),tint,metal));
            col=(env*spec*(glaze?1.65:1.)+(.069+.046*ns.y)*tint)*ao;
            col+=shadeLight(ns,-rd,key,vec3(1.32,1.31,1.28)*shadow,tint,metal,rough,0.);
            col+=shadeLight(ns,-rd,rim,vec3(.48,.87,1.55)*edge,tint,metal,rough,0.);
            vec3 L=TIP_POS-p;
            float d=length(L);
            L/=max(.00001,d);
            float vis=glaze?.03:calcSoftShadow(p+n*.006,L,max(.03,d-.06),5.);
            col+=energy*violet*(.09+.91*vis)*(.008+.22*max(dot(n,L),0.)*(glaze?1.:.24)+1.6*exp(-9.*(1.-dot(R,L))))/(.055+d*d);
            col*=1.+(glaze?.045:.24)*(fleck+grind);
        }
    }
    if(uLightMode!=1)col+=discharge(ro,rd,t);
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return .018+.964*pow(acesToneMap(max(col,vec3(0))),vec3(.45455));
}
void main(){
    phase=fract(uTime/3.);
    volt=clamp(uOpen,0.,1.);
    energy=uLightMode==1?0.:(.88+.5*volt+.24*cos(TAU*(phase-.4))+.08*sin(5.*TAU*phase));
    vec2 uv=gl_FragCoord.xy-uResolution*.5;
    vec2 off=vec2(.23,-.26);
    fragColor=vec4(.5*(render((uv+off)/uResolution.y)+render((uv-off)/uResolution.y)),1.);
}
