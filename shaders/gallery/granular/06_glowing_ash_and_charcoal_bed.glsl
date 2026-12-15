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
// 06 — Glowing Ash & Charcoal Bed
// Shallow hearth/brazier mound of fractured cubic-checkered hardwood charcoal
// chunks partially buried in fluffy powdery white-gray wood ash, with
// sheltered incandescent blackbody ember crevices illuminating adjacent ash.
// ============================================================================

const float PI = 3.14159265359;
const float MAX_DIST = 18.0;

// --- Hashing & Procedural Noise ---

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

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i + vec2(0.0, 0.0));
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float noise3(vec3 p) {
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
        v += a * noise2(p);
        p = m * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 3; i++) {
        v += a * noise3(p);
        p = p * 2.04 + vec3(13.7, 29.3, 7.1);
        a *= 0.5;
    }
    return v;
}

// --- SDF Primitives & Operators ---

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

// David Hoskins hash family, Narkowicz ACES fit, Quilez box distance.
// See THIRD_PARTY_NOTICES.md and credit.md, granular/06.
// Disjoint horizontal envelopes, longest splits placed first.
const int count=31;
const vec4 poses[count]=vec4[](
vec4(-0.1300,-0.0950,0.3400,0.4100),
    vec4(0.5200,-0.0800,-1.0700,0.2800),
    vec4(-0.3600,0.2750,-0.4800,0.2550),
    vec4(0.1600,0.3550,0.1600,0.2170),
    vec4(0.0350,-0.5200,-0.3000,0.3150),
    vec4(-0.6900,-0.0600,1.3100,0.2350),
    vec4(-0.1248,0.8150,0.4258,0.1793),
    vec4(0.9044,0.4547,-1.1832,0.1249),
    vec4(-0.4183,-0.8329,-0.7052,0.1082),
    vec4(-0.0413,-0.9018,-0.3231,0.2443),
    vec4(-0.9298,-0.4371,0.2618,0.1227),
    vec4(-0.9770,0.7831,0.8542,0.2389),
    vec4(1.0012,-0.1710,1.3082,0.0863),
    vec4(0.6399,0.5321,-0.8540,0.0883),
    vec4(0.8369,0.8606,0.7997,0.2033),
    vec4(-0.6045,-0.8964,-1.3230,0.1849),
    vec4(0.7609,-0.9239,-0.1600,0.1318),
    vec4(0.7384,0.2691,0.3805,0.1216),
    vec4(-1.1133,0.2366,-0.9687,0.1875),
    vec4(0.2751,0.6896,0.7547,0.2105),
    vec4(0.3481,-0.3642,-1.3904,0.0975),
    vec4(-0.5522,0.9011,0.8813,0.1690),
    vec4(0.8167,-0.5052,0.4810,0.0686),
    vec4(1.1108,-0.5229,1.2881,0.1341),
    vec4(-1.0526,-0.6609,-0.7013,0.0974),
    vec4(0.3440,-0.8882,1.0523,0.1620),
    vec4(1.1187,-0.8172,-0.3021,0.1366),
    vec4(0.0151,-0.2957,-0.0936,0.1159),
    vec4(-0.7916,0.4551,-0.1432,0.0830),
    vec4(-0.9364,-0.8459,-0.1580,0.0514),
    vec4(0.9785,-0.6975,1.1733,0.0581));
const vec3 sizes[count]=vec3[](
    vec3(0.1330,0.1600,0.0380),
    vec3(0.0980,0.1140,0.0714),
    vec3(0.0970,0.1020,0.1712),
    vec3(0.0850,0.0750,-0.1203),
    vec3(0.1060,0.1020,0.0820),
    vec3(0.0960,0.1140,0.2110),
    vec3(0.0855,0.0685,-0.0021),
    vec3(0.0608,0.0450,-0.1227),
    vec3(0.0460,0.0372,0.0830),
    vec3(0.1802,0.0946,-0.2130),
    vec3(0.0758,0.0424,-0.1682),
    vec3(0.1477,0.1454,0.0971),
    vec3(0.0642,0.0281,-0.2486),
    vec3(0.0334,0.0354,0.1616),
    vec3(0.1534,0.0580,-0.2665),
    vec3(0.0916,0.0738,-0.1336),
    vec3(0.0684,0.0492,0.1214),
    vec3(0.0912,0.0472,0.0810),
    vec3(0.0929,0.0972,0.2513),
    vec3(0.1090,0.1147,-0.0728),
    vec3(0.0717,0.0578,-0.1491),
    vec3(0.0657,0.1025,0.2067),
    vec3(0.0226,0.0291,-0.0188),
    vec3(0.0991,0.0460,-0.0198),
    vec3(0.0421,0.0279,0.1273),
    vec3(0.0660,0.0676,0.0804),
    vec3(0.1000,0.0748,0.2458),
    vec3(0.0407,0.0559,-0.1420),
    vec3(0.0516,0.0372,0.0471),
    vec3(0.0377,0.0279,0.0658),
    vec3(0.0191,0.0163,0.2488));
float sat(float a){return clamp(a,0.,1.);}
float bank(vec2 x){
    return .13*exp(-dot(x,x))+.085*(noise2(x*4.+11.)-.5);
}
float crumbs(vec2 x){
    float ridge=noise2(x*28.+.44*noise2(x*54.));
    return smoothstep(.54,.87,ridge+.14*(noise2(x*101.)-.5));
}
float ash(vec2 x){
    return bank(x)+.105*(fbm2(x*10.)-.45)+.013*(fbm2(x*64.)-.43)+.027*crumbs(x);
}
vec3 local(vec3 p,int i){
    vec4 a=poses[i];
    vec2 q=rot2(a.z)*(p.xz-a.xy);
    return vec3(q.x,p.y-min(bank(a.xy),ash(a.xy)+.08*sizes[i].y)-sizes[i].y*.32-q.x*sizes[i].z,q.y);
}
vec3 extent(int i){return vec3(poses[i].w,sizes[i].yx);}
float shell(vec3 q,vec3 b){
    vec3 v=abs(q)-b;
    return length(max(v,0.))+min(max(v.x,max(v.y,v.z)),0.);
}
// Differential shrinkage leaves long clefts linked by shorter cross checks.
vec2 coal(vec3 q,vec3 b,float id){
    vec3 t=q/b;
    float bevel=max(dot(abs(t.yz),vec2(.71))-1.04,
                     dot(abs(t.xy),vec2(.71))-1.19);
    float d=max(shell(q,b),bevel*min(b.y,b.z));
    d=max(d,abs(q.x+.32*q.z+.17*q.y)-b.x*.93);

    vec3 r=q+id*1.34;
    float splinter=noise3(r*vec3(8.,39.,39.));
    float chip=noise3(r*19.);
    float grit=noise3(r*81.);
    float fray=noise3(r*vec3(36.,145.,145.));
    float crosscut=abs(noise3(r*vec3(26.,10.,10.))-.5+.11*(grit-.5));
    float fiber=abs(noise3(r*vec3(9.,57.,57.))-.5+.09*(fray-.5));
    // Unequal losses at fractured ends where short fibers burn away.
    float tip=smoothstep(.56,1.,abs(t.x));
    d+=min(b.y,.12)*tip*(.41*noise3(r*vec3(9.,26.,26.))+.17*splinter);
    float a=abs(noise3(r*vec3(3.,17.,18.))-.49+.1*(splinter-.5)+.038*(grit-.5));
    float c=abs(noise3(r*vec3(9.,4.,4.))-.52+.09*(chip-.5)+.038*(grit-.5));
    float crack=max(1.-smoothstep(.004,.063,a),(1.-smoothstep(.003,.052,c))*(.38+.62*chip));
    float checks=1.-smoothstep(.002,.076,min(fiber,crosscut));
    d+=min(b.y,.10)*(.17*chip+.09*splinter+.046*grit+.115*crack+.037*checks+.018*fray);
    crack=max(crack,checks*.68);
    return vec2(d,crack);
}
float coarse(vec3 p){
    float d=p.y-bank(p.xz);
    for(int i=0;i<count;i++){
        vec2 x=p.xz-poses[i].xy;
        float r=poses[i].w*1.5+max(d,0.);
        if(dot(x,x)>r*r)continue;
        vec3 b=extent(i);
        d=min(d,shell(local(p,i),b*.85));
    }
    return d;
}
float surface(vec3 p,int i){
    if(i<0)return p.y-ash(p.xz);
    return coal(local(p,i),extent(i),float(i)).x;
}
vec3 normalAt(vec3 p,int i){
    vec2 k=vec2(1,-1);
    float e=.00074;
    return normalize(k.xyy*surface(p+e*k.xyy,i)+k.yyx*surface(p+e*k.yyx,i)
                    +k.yxy*surface(p+e*k.yxy,i)+k.xxx*surface(p+e*k.xxx,i));
}
float trace(vec3 o,vec3 v,out int idx){
    idx=-1;
    float best=(.30-o.y)/v.y,prior=best;
    for(int j=0;j<240;j++){
        float d=surface(o+best*v,-1);
        if(d<.00017){
            if(d<0.)for(int k=0;k<7;k++){
                float mid=.5*(prior+best);
                if(surface(o+mid*v,-1)<0.)best=mid;else prior=mid;
            }
            break;
        }
        prior=best;
        best+=d*.29;
    }
    for(int i=0;i<count;i++){
        vec3 p=local(o,i),r=local(o+v,i)-p,b=extent(i);
        vec3 inv=1./(r+vec3(1e-8));
        vec3 mid=-p*inv,w=b*abs(inv),lo=mid-w,hi=mid+w;
        float t=max(lo.x,max(lo.y,lo.z)),end=min(best,min(hi.x,min(hi.y,hi.z)));
        if(t>=end)continue;
        float last=t;
        for(int j=0;j<155;j++){
            float d=coal(p+r*t,b,float(i)).x;
            if(d<.00016){
                if(d<0.)for(int k=0;k<6;k++){
                    float m=.5*(last+t);
                    if(coal(p+r*m,b,float(i)).x<0.)t=m;else last=m;
                }
                best=t;idx=i;break;
            }
            last=t;
            t+=.32*d;
            if(t>=end)break;
        }
    }
    return best;
}
vec3 film(vec3 x){
    return pow(.002+ .965*clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));
}
vec3 render(vec2 pixel){
    vec2 uv=(pixel-.5*uResolution)/uResolution.y;
    bool macro=uCamMode==1;
    vec3 target=macro?vec3(-.07,.199,.02):vec3(0,.15,.02);
    vec3 o=target+(macro?vec3(-.28,.58,.90):vec3(.34,1.48,2.05));
    vec3 f=normalize(target-o),right=normalize(cross(f,vec3(0,1,0)));
    vec3 ray=normalize(1.59*f+uv.x*right+uv.y*cross(right,f));
    int i;
    float t=trace(o,ray,i);
    vec3 p=o+t*ray,n=normalAt(p,i);
    vec3 L=normalize(uLightMode==2?vec3(-1,.19,.15):uLightMode==3?vec3(.2,.48,-1):vec3(-.72,.85,-.42));
    float visibility=1.;
    for(int j=0;j<9;j++){
        float s=.031*exp(float(j)*.395);
        visibility=min(visibility,sat(5.*coarse(p+.017*n+s*L)/s));
    }
    float ao=.23+.4*sat(coarse(p+n*.065)/.065)+.37*sat(coarse(p+n*.21)/.21);
    float r=length(p.xz);
    float phase=6.2831853*fract(uTime/3.);
    float fan=sat(uOpen);
    float wave=phase-4.8*p.x+2.4*p.z+2.8*noise2(p.xz*3.)-2.6;
    float draft=.54+.4*cos(wave)+.12*sin(2.*wave+1.);
    float core=1.-smoothstep(.19,.91+.24*fan,r);
    float fuel=fbm3(p*8.)+.28*noise3(p*58.);
    float hot=core*(.52+.68*draft+.4*fan);
    float dust=.58*fbm3(p*31.)+.42*fbm3(p*135.);
    float powder=noise3(p*227.);
    float alb=.36*(.35+dust+powder*.55);
    float rubble=crumbs(p.xz);
    float heat=hot*smoothstep(.39,.86,fuel+.31*(rubble-.45)+.32*(powder-.5))*1.08;
    float spec=.024;
    if(i>=0){
        vec3 q=local(p,i),b=extent(i);
        float split=coal(q,b,float(i)).y;
        float grain=fbm3(q*vec3(21.,188.,188.));
        float fibers=fbm3(q*vec3(50.,460.,460.));
        float checks=abs(noise3(q*vec3(51.,21.,21.)+.34*grain)-.5);
        float pores=abs(noise3(q*vec3(17.,127.,127.)+.34*fibers)-.5);
        float line=1.-smoothstep(.0,.057,min(checks,pores));
        float frost=smoothstep(.48,.65,dust+.23*(powder-.5)+.33*(grain-.38))*smoothstep(.0,.85,n.y);
        spec=.135*(.25+grain)*(1.-line);
        split=max(split,line*.51);
        float crust=smoothstep(.29,.62,.4*grain+.31*fibers+.29*dust+.13*(powder-.5));

        alb=mix(.014+.19*grain*grain+.055*fibers*fibers,alb,frost)*(1.-.86*split);
        float depth=1.-smoothstep(-.55,.95,q.y/b.y);
        heat=hot*(.68*depth+.86*split+.83*(fuel-.52)+.37*(grain-.4))*(1.-.88*frost);
        float scab=smoothstep(.31,.62,fbm3(q*vec3(12.,24.,24.)+float(i)*7.)+.15*grain);
        heat*=mix(.13,1.28,crust)+.39*split;
        heat*=mix(1.04,.18,scab*(1.-split));
    }else{
        alb*=1.-.91*smoothstep(.54,.7,dust+.15*powder+.27*rubble);
        heat*=(.52+.54*rubble)*(.58+.84*dust);
    }
    float lit=sat(dot(n,L))*visibility;
    float shine=pow(sat(dot(n,normalize(L-ray))),19.)*visibility;
    vec3 color=vec3(.76,.86,1.)*(alb*(.15+.74*lit)+spec*shine)*ao*ao;
    if(uLightMode==1)return film(vec3((alb+.037)*(.31+lit)*ao));
    float h=max(heat,0.);
    color+=vec3(1.,.118,.012)*hot*(.023+alb)*(.23+1.27*(1.-ao)+.46*(1.-n.y));
    color+=vec3(.027,.003,.0003)*hot*hot;
    color+=vec3(1.82*h*h,.183*h*h*h,.009*h*h*h*h);
    color*=exp(-.64*dot(uv,uv)-.74*r*r);
    return film(color);
}
void main(){
    vec2 offset=vec2(.225,-.245);
    fragColor=vec4(.5*(render(gl_FragCoord.xy+offset)+render(gl_FragCoord.xy-offset)),1.);
}
