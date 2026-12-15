#version 300 es
// Jacob's ladder | thermal/05 | original study 095539c
// Hoskins hash, Quilez distances, smooth union and normal, Narkowicz filmic curve.
// See credit.md and THIRD_PARTY_NOTICES.md in glsl-studies.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// Constants & Material IDs
// ============================================================================
const float PI = 3.14159265359;
const float TAU = 6.28318530718;

const int MAT_BENCH      = 0;
const int MAT_BASEPLATE  = 1;
const int MAT_CERAMIC    = 2;
const int MAT_BRASS      = 3;
const int MAT_COPPER     = 4;

// ============================================================================
// Hash & Procedural Noise
// ============================================================================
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

float noise2D(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i + vec2(0.0, 0.0));
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float noise3D(vec3 p) {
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
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2D(p);
        p = m * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

// ============================================================================
// SDF Primitives
// ============================================================================
float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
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

float sdHexPrism(vec3 p, vec2 h) {
    const vec3 k = vec3(-0.8660254, 0.5, 0.57735027);
    p = abs(p);
    p.xz -= 2.0 * min(dot(k.xy, p.xz), 0.0) * k.xy;
    vec2 d = vec2(
        length(p.xz - vec2(clamp(p.x, -k.z * h.x, k.z * h.x), h.x)) * sign(p.z - h.x),
        p.y - h.y
    );
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

// One continuous centerline shared by the copper, roots and contact light.
const float rod=.027, throat=1.03;
float axis(float y){
    float h=max(y-throat,0.);
    return .067+.21*(1.-smoothstep(.70,throat,y))+.54*h*h-.104*h*h*h;
}
float slope(float y){
    float b=clamp((y-.70)/.33,0.,1.),h=max(y-throat,0.);
    return -(.21*6./.33)*b*(1.-b)+h*(1.08-.312*h);
}
float age,clockAngle,powerArc;
vec3 leftRoot,rightRoot;
vec3 root(float side){
    float y=throat+1.19*age+.028*side*sin(3.*clockAngle+.4)*age;
    return vec3(side*(axis(y)-rod*sqrt(1.+slope(y)*slope(y))+.001),y,0.);
}
void discharge(){
    clockAngle=TAU*fract(uTime/3.);
    float t=fract(uTime/3.+.287);
    age=min(t/.956,1.);
    powerArc=smoothstep(0.,.026,t)*(1.-smoothstep(.913,.965,t));
    if(uOpen>.0001){age=clamp(uOpen,0.,1.);powerArc=1.;}
    leftRoot=root(-1.); rightRoot=root(1.);
}
// Heated air entrains the center of the channel while metal cools the feet.
vec3 channel(float f){
    float u=f*2.-1.,e=4.*f*(1.-f),a=clockAngle;
    vec3 p=mix(leftRoot,rightRoot,f);
    float swirl=sin(5.*u+3.*a)+.54*sin(12.*u-5.*a+.8*sin(4.*u+a));
    float fine=sin(24.*u+8.*a+swirl)+.55*sin(49.*u-7.*a+swirl*2.);
    float k=e*age;
    p.y+=e*(.008+.28*age)+k*(.047*swirl+.012*fine*smoothstep(.06,.55,age));
    p.x+=k*(.048*cos(6.*u-3.*a)+.012*sin(17.*u+5.*a));
    p.z+=k*(.045*sin(8.*u+4.*a)+.009*fine);
    return p;
}
float sq(float x){return x*x;}
// Closest projected segment supplies radial coordinate for an optically thin
// Gaussian filament. Its line-of-sight integral is Gaussian as well.
vec3 radiation(vec3 ro,vec3 rd,float stop){
    if(powerArc<=0.)return vec3(0);
    vec3 q=ro-rd*(ro.z/rd.z);
    float bound=length(vec2(max(abs(q.x)-rightRoot.x-.09,0.),max(abs(q.y-leftRoot.y-.15)-.31,0.)));
    if(bound>.64)return vec3(0);
    float best=1.e4,f=0.,z=0.;
    vec3 haze=vec3(0);
    vec2 wind=q.xy*vec2(12.,6.)+vec2(.55*sin(clockAngle),-8.*age);
    float eddy=fbm2(wind+2.4*fbm2(wind*.74));
    vec3 plume=vec3((eddy-.5)*.103,.047+.06*eddy,0.);
    plume-=rd*dot(plume,rd);
    vec3 prev=leftRoot-ro;
    for(int i=1;i<=96;i++){
        vec3 curr=channel(float(i)/96.)-ro;
        vec3 v=curr-prev;
        vec3 d=v-dot(v,rd)*rd,b=prev-dot(prev,rd)*rd;
        float t=clamp(-dot(b,d)/max(dot(d,d),1.e-12),0.,1.);
        vec3 mid=b+.5*d;
        float dl=length(d);
        float rho=length(mid);
        haze.x+=dl*exp(-rho*7.);
        haze.y+=dl*exp(-rho*31.);
        haze.z+=dl*exp(-length(mid+plume)*26.);
        float r=dot(b+t*d,b+t*d);
        if(r<best){best=r;f=(float(i-1)+t)/96.;z=dot(prev+t*v,rd);}
        prev=curr;
    }
    float r=sqrt(best);
    float tex=fbm2(q.xy*vec2(32,16)+vec2(sin(clockAngle),-4.*age));
    float w=.0023+.0035*tex+.0011*smoothstep(.15,.68,age)*sin(f*42.+clockAngle*5.);
    float core=exp(-sq(r/w))*smoothstep(-.002,.003,stop-z);
    float feet=min(length(cross(leftRoot-ro,rd)),length(cross(rightRoot-ro,rd)));
    float halo=1.-smoothstep(.36,.62,bound);
    vec3 c=vec3(4.7,5.6,7.)*core+vec3(.31,.21,1.25)*exp(-r*86.)
          +halo*(vec3(.095,.125,.56)*haze.x+vec3(1.8,.68,4.3)*haze.y
          +vec3(.77,.54,3.1)*haze.z*smoothstep(.32,.72,eddy));
    c+=vec3(1.,.255,.021)*3.3*exp(-feet*77.);
    if(uLightMode==1)c=vec3(.32*core+.04*exp(-r*55.));
    return powerArc*c;
}
float sdInsulatorColumn(vec3 p) {
    // Central cylindrical porcelain core (y = 0.09..0.58)
    float core = sdCylinder(p - vec3(0.0, 0.335, 0.0), 0.088, 0.245);

    // 5 overhanging glazed ceramic petticoat ribs/sheds
    float sheds = 1e5;
    for (int i = 0; i < 5; i++) {
        float fi = float(i);
        float cy = 0.165 + fi * 0.088;
        float rOuter = 0.161 - fi * 0.004;
        float rTop = 0.091;
        // Asymmetric rain-shed profile: sloped top cone + undercut lower lip
        float topCone = sdCappedCone(p - vec3(0.0, cy + 0.012, 0.0), 0.024, rOuter, rTop) - 0.012;
        float dripLip = sdCappedCone(p - vec3(0.0, cy - 0.012, 0.0), 0.010, rOuter * 0.84, rOuter) - 0.009;
        float shed = smin(topCone, dripLip, 0.010);
        sheds = min(sheds, shed);
    }

    // Bottom ceramic mounting skirt
    float skirt = sdCappedCone(p - vec3(0.0, 0.115, 0.0), 0.028, 0.141, 0.102) - 0.007;

    float d = smin(core, sheds, 0.012);
    d = smin(d, skirt, 0.010);
    return d;
}

float wire(vec3 p){
    float y=clamp(p.y,.665,2.34);
    float x=p.x-axis(y);
    if(abs(x)>.14)return length(vec2(.72*abs(x),p.z))-rod;
    for(int i=0;i<3;i++){
        float m=slope(y);
        y=clamp(y+((p.x-axis(y))*m+p.y-y)/(1.+m*m),.665,2.34);
    }
    return .84*(length(p-vec3(axis(y),y,0.))-rod);
}
float mapHeroMat(vec3 p,out int id){
    vec3 q=vec3(abs(p.x),p.y,p.z);
    float d=wire(q); id=MAT_COPPER;
    if(p.y-.72>d)return d;
    float base=min(sdRoundBox(p-vec3(0,.047,0),vec3(.68,.031,.32),.016),
                   sdRoundBox(p-vec3(0,.097,0),vec3(.647,.011,.29),.007));
    // Insulator foot rings and the seam between the two plinth castings
    base=min(base,sdCylinder(q-vec3(.277,.125,0),.143,.009)-.002);
    if(base<d){id=MAT_BASEPLATE;d=base;}
    vec3 a=q-vec3(.277,0,0);
    float pot=sdInsulatorColumn(a);
    if(pot<d){id=MAT_CERAMIC;d=pot;}
    float brass=sdCylinder(a-vec3(0,.592,0),.083,.014)-.004;
    brass=min(brass,sdHexPrism(a-vec3(0,.637,0),vec2(.061,.025))-.004);
    brass=min(brass,sdCylinder(a-vec3(0,.677,0),.043,.013)-.003);
    vec3 screw=a-vec3(.083,.637,0);
    brass=min(brass,sdCylinder(screw.yxz,.016,.026)-.002);
    brass=min(brass,sdCylinder((screw-vec3(.023,0,0)).yxz,.032,.012)-.003);
    vec3 slot=screw-vec3(.038,.0,.0);
    brass=max(brass,-sdRoundBox(slot,vec3(.006,.004,.04),.001));
    vec3 b=vec3(q.x-.561,p.y-.124,abs(p.z)-.212);
    brass=min(brass,min(sdCylinder(b,.046,.007)-.002,sdHexPrism(b-vec3(0,.018,0),vec2(.029,.012))-.002));
    if(brass<d){id=MAT_BRASS;d=brass;}
    return d;
}
float mapHero(vec3 p) {
    int dummy;
    return mapHeroMat(p, dummy);
}

// ============================================================================
// Normals, Soft Shadow, Ambient Occlusion (Zero-Bug Rules)
// ============================================================================
// Rule (1): Unit-weight tetrahedral normals
vec3 calcHeroNormal(vec3 p) {
    const float e = 0.0008;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapHero(p + k.xyy * e) +
        k.yyx * mapHero(p + k.yyx * e) +
        k.yxy * mapHero(p + k.yxy * e) +
        k.xxx * mapHero(p + k.xxx * e)
    );
}

// Rule (3): Clean hero-only soft shadow (no ph), bias p+N*0.014, tMin=0.025, step max(h,0.015)
float calcSoftShadow(vec3 p, vec3 N, vec3 L, float tMax, float k) {
    vec3 ro = p + N * 0.014;
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 48; i++) {
        float h = mapHero(ro + L * t);
        if (h < 0.0005) return 0.0;
        res = min(res, k * h / t);
        t += max(h, 0.015);
        if (t > tMax) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 N) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.022 * float(i);
        float d = min(p.y + N.y * h, mapHero(p + N * h));
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.6 * occ, 0.15, 1.0);
}

// ============================================================================
float D_GGX(float NoH, float a) {
    float a2 = a * a;
    float d = (NoH * NoH) * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d + 1e-6);
}

float G_SchlickGGX(float NoV, float NoL, float rough) {
    float k = (rough + 1.0);
    k = (k * k) * 0.125;
    float gv = NoV / (NoV * (1.0 - k) + k + 1e-6);
    float gl = NoL / (NoL * (1.0 - k) + k + 1e-6);
    return gv * gl;
}

vec3 F_Schlick(float VoH, vec3 F0) {
    return F0 + (1.0 - F0) * pow(clamp(1.0 - VoH, 0.0, 1.0), 5.0);
}

vec3 evalPBR(vec3 N, vec3 V, vec3 L, vec3 lightCol, vec3 albedo, float rough, float metallic) {
    float NoL = max(dot(N, L), 0.0);
    if (NoL <= 0.0) return vec3(0.0);
    float NoV = max(dot(N, V), 0.001);
    vec3 H = normalize(V + L);
    float NoH = max(dot(N, H), 0.0);
    float VoH = max(dot(V, H), 0.0);

    vec3 F0 = mix(vec3(0.04), albedo, metallic);
    float a = max(rough * rough, 0.008);
    float D = D_GGX(NoH, a);
    float G = G_SchlickGGX(NoV, NoL, rough);
    vec3 F = F_Schlick(VoH, F0);

    vec3 spec = (D * G * F) / (4.0 * NoV * NoL + 1e-5);
    vec3 kd = (1.0 - F) * (1.0 - metallic);
    return (kd * albedo / PI + spec) * lightCol * NoL;
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    vec3 mapped = (x * (a * x + b)) / (x * (c * x + d) + e);
    // Gentle shoulder so peak plasma never hard-clips to 255 while preserving crisp brilliance
    mapped = mapped / (1.0 + 0.042 * mapped);
    return clamp(mapped, 0.0, 0.977);
}

vec3 cards(vec3 r,float rough){
    float m=rough*.66;
    vec3 c=vec3(.024,.029,.047)*(.9+.45*r.y);
    c+=vec3(1.45,1.21,.93)*exp(-sq((r.x+.82)/(.14+m))-.9*sq(r.y))*smoothstep(-.1,.32,r.z);
    c+=vec3(.56,.82,1.36)*exp(-sq((r.z+.37)/(.09+m))-sq(r.y/.86))*smoothstep(.0,.5,r.x);
    c+=vec3(.5,.57,.77)*smoothstep(.79-m,.96,r.y);
    c+=vec3(.54,.38,.27)*exp(-sq((r.x-.57)/(.04+m*.6)))*smoothstep(.1,.6,r.z);
    return c;
}
vec3 shade(vec3 p,vec3 n,vec3 v,int id){
    float ao=calcAO(p,n);
    vec3 l=normalize(uLightMode==2?vec3(.96,.14,.1):uLightMode==3?vec3(-.4,.5,-1.):vec3(-.85,.95,.38));
    float shadow=calcSoftShadow(p,n,l,4.,id==MAT_CERAMIC?3.:7.);
    if(id==MAT_CERAMIC){
        vec3 lo=normalize(l-vec3(0,.45,0));
        vec3 hi=normalize(l+vec3(0,.47,0));
        shadow=.4*shadow+.30*calcSoftShadow(p,n,lo,2.,3.)+.30*calcSoftShadow(p,n,hi,2.,3.);
    }
    vec3 rim=normalize(vec3(.85,.62,-.62));
    float back=calcSoftShadow(p,n,rim,4.,11.);
    float grain=noise3D(p*185.)-.5;
    vec3 tint=vec3(.042,.055,.068);
    float metal=.62,rough=.42;
    if(id==MAT_BASEPLATE && p.y>.114 && length(vec2(abs(p.x)-.277,p.z))<.15){
        tint=vec3(.023,.02,.019);metal=.19;rough=.49;
    }
    if(id==MAT_BENCH){
        tint=vec3(.026,.041,.064)*(.8+.4*fbm2(p.xz*4.)+.28*grain);
        metal=.02;rough=.58;
        ao*=.35+.65*smoothstep(.0,.29,length(max(abs(p.xz)-vec2(.69,.33),0.)));
    }else if(id==MAT_CERAMIC){
        tint=mix(vec3(.165,.122,.087),vec3(.80,.73,.57),.46+.32*n.y+.2*noise3D(p*23.));
        metal=.0;rough=.21;
        ao*=.39+.61*smoothstep(-.52,.55,n.y);
    }else if(id==MAT_BRASS){
        tint=vec3(.78,.441,.122)*(.71+.43*noise3D(p*vec3(20,228,20)));
        metal=.91;rough=.27;
    }else if(id==MAT_COPPER){
        float a=atan(p.z,abs(p.x)-axis(p.y)+1.e-7);
        float brush=noise2D(vec2(a*29.,p.y*15.));
        float oxide=fbm2(vec2(a*2.4,p.y*14.))+.19*grain;
        float hot=smoothstep(.37,1.06,oxide+.51*smoothstep(1.33,2.37,p.y)+.36*max(0.,-n.x*sign(p.x)));
        tint=mix(vec3(.94,.342,.138),vec3(.078,.044,.075),hot)*(.69+.43*brush);
        metal=.96-.28*hot;rough=.19+.15*hot+.074*brush;
        n=normalize(n+vec3((.04+.17*hot)*(brush-.5),(.04+.16*hot)*grain,.0));
    }else tint*=.94+.45*grain;
    vec3 r=reflect(-v,n);
    vec3 env=cards(r,rough);
    if(id==MAT_CERAMIC){
        env+=vec3(2.7,3.,3.8)*exp(-sq((r.x+.64)/.105)-sq((r.y-.25)/.62))*smoothstep(-.2,.35,r.z);
        env+=vec3(.7,.82,1.4)*exp(-sq((r.x-.91)/.045)-sq((r.y-.15)/.75));
    }
    if(id==MAT_BENCH)env*=.15;
    if(id==MAT_BRASS && p.y>.595 && abs(p.x)>.367){
        float flute=sin(27.*atan(p.z,p.y-.637+1.e-7));
        env*=.79+.21*flute;
    }
    vec3 c=(tint*(1.-metal)*.105+env*F_Schlick(max(dot(n,v),0.),mix(vec3(.044),tint,metal)))*ao;
    c+=evalPBR(n,v,l,vec3(1.22,1.04,.86)*shadow,tint,rough,metal);
    c+=evalPBR(n,v,rim,vec3(.47,.73,1.16)*back,tint,rough,metal);
    if(uLightMode!=1){
        for(int i=0;i<7;i++){
            vec3 delta=channel(float(i)/6.)-p;
            float dist=length(delta);
            vec3 dir=delta/max(dist,.00001);
            float vis=id==MAT_COPPER?1.:calcSoftShadow(p,n,dir,dist,6.);
            vec3 energy=vec3(.42,.38,1.)*(.059+.15*age)*powerArc*vis/(.013+dist*dist);
            c+=evalPBR(n,v,dir,energy,tint,max(.38,rough),metal);
        }
        if(id==MAT_COPPER){
            float d=min(length(p-leftRoot),length(p-rightRoot));
            c+=vec3(1.,.165,.027)*powerArc*exp(-d*53.)*2.;
            float stripe=exp(-sq((r.y-.18)/.46))*max(0.,-r.x*sign(p.x));
            c+=vec3(.22,.24,1.)*stripe*powerArc*exp(-d*8.)*2.4;
        }
    }
    return c;
}
vec3 render(vec2 uv){
    vec3 target=vec3(0,1.26,0),ro=vec3(1.27,2.05,5.35);
    float lens=1.815;
    if(uCamMode==1){
        target=vec3(0,1.76,0);
        ro=target+vec3(-.52,.18,2.34);lens=1.36;
    }
    vec3 f=normalize(target-ro),right=normalize(cross(f,vec3(0,1,0)));
    vec3 rd=normalize(f*lens+right*uv.x+cross(right,f)*uv.y);
    float floorT=ro.y/max(.00001,-rd.y);
    float t=(-.4+ro.z)/(-rd.z),limit=min(floorT,(.4+ro.z)/(-rd.z));
    vec3 c=vec3(.003,.005,.012)+vec3(.018,.028,.044)*exp(-sq(1.38*uv.x+.51)-sq(uv.y*2.5+.48));
    int id=0;
    bool hit=false;
    for(int i=0;i<110;i++){
        if(t>limit)break;
        float d=mapHeroMat(ro+t*rd,id);
        if(d<.00019){hit=true;break;}
        t+=d;
    }
    if(hit){
        vec3 p=ro+t*rd;
        c=shade(p,calcHeroNormal(p),-rd,id);
    }else{
        t=floorT;
        if(t<10.)c=mix(shade(ro+t*rd,vec3(0,1,0),-rd,0),c,smoothstep(6.,10.,t));
    }
    c+=radiation(ro,rd,t);
    if(uLightMode==1)c=vec3(dot(c,vec3(.3,.59,.11))*1.7+.032);
    return pow(acesToneMap(max(vec3(.003),c)),vec3(1./2.2));
}
void main(){
    discharge();
    vec2 p=gl_FragCoord.xy-.5*uResolution;
    float h=min(uResolution.x,uResolution.y);
    fragColor=vec4(.5*(render((p+vec2(.23,.24))/h)+render((p-vec2(.23,.24))/h)),1);
}
