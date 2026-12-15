#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-leaves-lib-10-grass-blade
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;

precision highp int;
uniform int uLightMode, uCamMode;
uniform float uOpen, uLoop;
uniform vec2  uResolution;
uniform float uTime;
uniform float uWindStrength; // 0 = original still study, 1 = full gust
uniform vec3 uWindDirection; // object-space direction; zero selects the showcase wind
uniform vec3 uWindWaveVector; // world-space cycles per unit; zero = simultaneous arrival
uniform vec3 uWindAnchorWorld; // world position of the planted blade
uniform highp uint uWindID; // persistent instance ID
uniform vec3  uCamPos;
uniform vec3  uCamTarget;
uniform float uCamFov;
uniform int   uLightPreset;
uniform vec3  uLightDir;
uniform float uExposure;
uniform int   uDebugMode;

out vec4 fragColor;

const float PI = 3.14159265359;

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
        mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
        f.y
    );
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

vec2 boxIntersect(vec3 ro, vec3 rd, vec3 bmin, vec3 bmax) {
    vec3 inv = 1.0 / (rd + vec3(lessThan(abs(rd), vec3(1e-7))) * 1e-7);
    vec3 t0 = (bmin - ro) * inv;
    vec3 t1 = (bmax - ro) * inv;
    vec3 tsm = min(t0, t1);
    vec3 tbg = max(t0, t1);
    return vec2(max(max(tsm.x, tsm.y), tsm.z), min(min(tbg.x, tbg.y), tbg.z));
}

float windTrait(highp uint id, highp uint stream) {
    highp uint x = id * 747796405u + stream * 2891336453u + 1u;
    x ^= x >> 16u;
    x *= 2246822519u;
    x ^= x >> 13u;
    x *= 3266489917u;
    x ^= x >> 16u;
    return float(x >> 8u) / 16777216.;
}
vec3 aces(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
// A constant-length arc unwinds from a fixed sheath. The local frame
// turns about the stem and rolls about the midrib independently.
const float span=2.06;
const vec3 base=vec3(0,-.78,-.35);
vec3 forward,across;
float bend,radius,roll,phase;
void prepareGrassWind(){
    phase=2.*PI*(fract(uTime/3.)-dot(uWindWaveVector,uWindAnchorWorld)+.05*windTrait(uWindID,0u));
    vec3 flow=length(uWindDirection)>.001?normalize(uWindDirection):vec3(.82,0,.57);
    float force=.66+.29*clamp(uWindStrength,0.,1.);
    float load=force*(sin(phase-.6)+.25*sin(2.*phase-1.7));
    float yaw=.23*load*flow.x;
    forward=vec3(sin(yaw),0,cos(yaw));
    across=vec3(forward.z,0,-forward.x);
    bend=2.05+.30*load*(flow.z-.5*flow.y);
    radius=span/bend;
    roll=force*(.26*sin(phase-1.05)+.085*sin(3.*phase-.8))*flow.x;
}
void evalGrassArch(float s,out vec3 pos,out vec3 tang,out vec3 norm,out vec3 bino){
    float a=s*bend;
    tang=forward*sin(a)+vec3(0,cos(a),0);
    pos=base+forward*(radius*(1.-cos(a)))+vec3(0,radius*sin(a),0);
    vec3 n=cross(tang,across);
    float r=.32*sin(5.9*s)+roll*s+.10*sin(11.*s);
    norm=cos(r)*n-sin(r)*across;
    bino=cross(norm,tang);
}
float halfWidth(float s){
    return .116*(.175+.825*smoothstep(.014,.178,s))*(1.-.31*s-.69*s*s*s*s);
}
vec2 leafSDF(vec3 p,out vec4 attr){
    vec3 d=p-base;
    float s=clamp(atan(max(0.,d.y),radius-dot(d,forward)+1.e-7)/bend,0.,1.);
    vec3 c,t,n,b;
    evalGrassArch(s,c,t,n,b);
    float u=dot(p-c,b),v=dot(p-c,n);
    float w=halfWidth(s);
    float f=max(0.,(s-.755)/.245);
    float gap=.034*f*f;
    // Inside the cleft, extend each half to its inner edge for the
    // distance estimate. This also bounds steps across the mid-plane.
    float x=sign(u)*max(0.,abs(u)-gap);
    float q=x/max(.0002,w);
    float fold=.43-.22*s+.13*cos(7.*s);
    float h=fold*length(vec2(x,.003))-.017*sign(u)*f*f;
    float thick=(.0026*(1.-.65*s)+.004*exp(-abs(x)*185.))*(1.-.94*smoothstep(.74,1.,s));
    float plan=max(abs(x)-w,max(-d.y,dot(p-c,t)-.0001));
    if(s>.755)plan=max(plan,gap-abs(u));
    if(u<0. && s>.755)plan=max(plan,(s-.969)*.45+abs(x)*.54);
    float blade=max(plan,abs(v-h)-thick);
    if(s>.755)blade=min(blade,abs(u)+gap+.0004);
    float sheath=smax(length(d.xz+vec2(0,.006))-(.034-.009*d.y+.006*smoothstep(.0,.054,d.y)),d.y-.068+.72*d.z+abs(d.x)*.34,.014);
    attr=vec4(q,sign(v-h),thick*2.,s);
    return vec2(smin(blade,sheath,.009),step(sheath,blade));
}
vec3 leafNormal(vec3 p,float eps){
    vec4 a;vec2 e=vec2(eps,0);
    return normalize(vec3(leafSDF(p+e.xyy,a).x-leafSDF(p-e.xyy,a).x,
                          leafSDF(p+e.yxy,a).x-leafSDF(p-e.yxy,a).x,
                          leafSDF(p+e.yyx,a).x-leafSDF(p-e.yyx,a).x));
}
float sq(float x){return x*x;}
// Dew beads pinned to a bank of the fold. Centre offset is smaller
// than the sphere radius so the contact patch follows the moving lamina.
vec4 dew(int i){
    float s=i==0?.446:i==1?.482:i==2?.335:i==3?.548:.425;
    float x=i==0?.052:i==1?.042:i==2?-.064:i==3?.031:.078;
    float r=i==0?.021:i==1?.008:i==2?.012:i==3?.006:.004;
    vec3 c,t,n,b;
    evalGrassArch(s,c,t,n,b);
    float slope=.43-.22*s+.13*cos(7.*s);
    vec3 outward=normalize(sign(x)*slope*b-n);
    return vec4(c+b*x+n*slope*length(vec2(x,.003))+outward*(.002+.54*r),r);
}
vec3 keyLight(){
    vec3 L=normalize(vec3(-.37,.8,-.63));
    if(uLightPreset==1||uLightMode==3)L=normalize(vec3(-.85,.25,-.68));
    if(uLightPreset==2||uLightMode==2)L=normalize(vec3(.92,.24,.30));
    if(uLightPreset==3)L=normalize(vec3(.45,-.78,.42));
    if(uLightPreset==4&&length(uLightDir)>.01)L=normalize(uLightDir);
    return L;
}
vec3 shadeLeaf(vec3 ro,vec3 rd,float t,float part,vec4 attr,float pxScale){
    vec3 p=ro+rd*t;
    vec3 N=leafNormal(p,.00052);
    float s=attr.w,q=attr.x;
    if(part>.5)q=atan(p.x,p.z+.356)*.46;
    float x=q*(1.-.48*s*s);
    float rib=exp(-sq(q/.059));
    float lane=x*8.7+.46*vnoise(vec2(x*5.,s*2.));
    float vein=exp(-sq((fract(lane)-.5)/.145));
    float fade=1.-smoothstep(.12,.68,t*pxScale*9./max(.001,halfWidth(s)*abs(dot(N,rd))));
    float grain=vnoise(vec2(x*44.,s*65.));
    float tissue=.6*vnoise(vec2(x*6.,s*11.))+.4*vnoise(vec2(x*18.,s*43.));
    if(uDebugMode==1)return .5+.5*N;
    if(uDebugMode==2)return part>.5?vec3(.85,.62,.25):attr.y>0.?vec3(.18,.78,.28):vec3(.22,.48,.85);
    if(uDebugMode==3)return vec3(max(rib,vein),attr.z*45.,s);
    vec3 L=keyLight();
    float cells=vnoise(vec2(x*88.,s*404.));
    float speck=vnoise(vec2(x*117.,s*1080.));
    float fibres=vnoise(vec2(x*31.,s*22.));
    float mineral=smoothstep(.76,.92,cells)*smoothstep(.45,.85,fibres);
    vec3 green=mix(vec3(.002,.037,.014),vec3(.088,.248,.022),.27+.42*tissue+.25*fibres);
    green*=1.+fade*(.22*(cells-.5)+.13*(speck-.5)+.27*mineral);
    vec3 cp,ta,no,bi;
    evalGrassArch(s,cp,ta,no,bi);
    if(part<.5)N=normalize(N+bi*fade*(.17*sin(lane*6.283)*vein+.084*(cells-.5)));

    green*=1.+fade*(.28*(grain-.5)+.49*(vein-.3));
    green=mix(green,vec3(.26,.39,.09),.60*rib+.32*(1.-smoothstep(.02,.19,s)));
    float dry=smoothstep(.90,1.02,s+.054*(tissue-.5));
    green=mix(green,vec3(.46,.24,.053),dry);
    float light=dot(N,L);
    float edge=smoothstep(.955,1.,abs(q))*(1.-part);
    vec3 sky=vec3(.25,.39,.48)*(.7+.4*N.y);
    vec3 transmission=vec3(1.85,1.42,.46)*max(0.,-light)*exp(-attr.z*58.)*(1.-.88*part);
    vec3 col=green*(sky+max(0.,light)+transmission);
    col+=vec3(.41,.39,.094)*edge*(.4+.6*abs(light));
    col+=vec3(.065,.096,.112)*pow(max(0.,reflect(rd,N).y),8.)*(.45+grain);
    if(part>.5)col+=vec3(.056,.078,.018)*(.62+.38*grain)*(.4+.6*abs(N.z));
    for(int j=0;j<5;j++){
        vec4 D=dew(j);
        float dist=length(p-D.xyz)/D.w;
        col*=1.-.86*exp(-sq(dist*.69));
        col+=vec3(.14,.22,.04)*exp(-sq((dist-.88)*4.))*max(0.,dot(normalize(p-D.xyz),-L));
    }
    return col*(.44+.56*smoothstep(-.88,.06,p.y));
}
vec3 meadow(vec2 uv){
    float haze=vnoise(uv*3.+4.)+.48*vnoise(uv*6.);
    vec3 c=mix(vec3(.002,.011,.014),vec3(.104,.138,.052),smoothstep(.1,1.65,haze+uv.y));
    for(int i=0;i<16;i++){
        float k=float(i);
        vec2 a=vec2(hash21(vec2(k,1.))*1.8-.9,hash21(vec2(k,7.))-.5);
        float dx=uv.x-a.x+(uv.y+.5)*(a.y+.36*uv.y);
        c=mix(c,vec3(.007,.028,.017)+.075*hash21(a)*vec3(.7,1,.14),.64*exp(-sq(dx/(.025+.08*abs(a.y))))*(.6-uv.y));
        c+=vec3(.17,.17,.08)*smoothstep(.2,.46,a.y)*(1.-smoothstep(.02,.086,length(uv-a)));
    }
    for(int i=1;i<14;i++){
        float k=float(i);
        vec2 a=vec2(.51,.27)+vec2(.52,.47)*(vec2(hash21(vec2(k,8.)),hash21(vec2(k,6.)))-.5);
        float r=.022+.066*hash21(a);
        c+=vec3(.098,.087,.046)*(1.-smoothstep(.52,1.2,length(uv-a)/r));
    }
    return c*(.66-.36*dot(uv,uv));
}
vec3 sampleBlade(vec2 xy){
    vec2 uv=(xy-.5*uResolution)/uResolution.y;
    vec3 target=vec3(.0,-.29,.395);
    vec3 ro=target+vec3(2.16,.62,1.39);
    float fov=31.;
    if(uCamMode==1){target=base+vec3(0,.68,.27);ro=target+vec3(1.75,.38,1.95);fov=12.;}
    if(length(uCamPos)>.001){ro=uCamPos;target=uCamTarget;fov=36.;}
    if(uCamFov>1.)fov=uCamFov;
    vec3 view=normalize(target-ro),right=normalize(cross(view,abs(view.y)>.98?vec3(0,0,1):vec3(0,1,0)));
    float fl=.5/tan(radians(fov)*.5);
    vec3 rd=normalize(view*fl+right*uv.x+cross(right,view)*uv.y);
    vec3 col=meadow(uv);
    vec2 bounds=boxIntersect(ro,rd,vec3(-.65,-4.,-.51),vec3(.65,.65,1.38));
    float t=max(.001,bounds.x);
    for(int i=0;i<140;i++){
        if(t>bounds.y)break;
        vec4 attr;
        vec2 hit=leafSDF(ro+rd*t,attr);
        if(hit.x<.00029){
            col=shadeLeaf(ro,rd,t,hit.y,attr,1./(fl*uResolution.y));
            break;
        }
        t+=hit.x*.59;
    }
    for(int j=0;j<5;j++){
        vec4 D=dew(j);
        vec3 v=D.xyz-ro;
        float h=dot(rd,v);
        vec3 perp=h*rd-v;
        float z=D.w*D.w-dot(perp,perp);
        if(z>0. && h>0. && h-sqrt(z)<t){
            t=h-sqrt(z);
            vec3 n=(perp-rd*sqrt(z))/D.w;
            vec3 R=reflect(rd,n);
            float sky=smoothstep(.01,.58,R.y)*(.46+.54*vnoise(R.xy*3.));
            float glint=pow(max(0.,dot(R,normalize(vec3(.32,.9,-.26)))),105.);
            float reeds=smoothstep(-.2,.36,R.y+.25*sin(R.x*8.+R.z*4.));
            float sun=pow(max(0.,dot(R,keyLight())),74.);
            float rim=pow(1.-clamp(dot(n,-rd),0.,1.),3.);
            float caustic=exp(-sq((n.y+.72+.09*n.x)/.14))*smoothstep(-.68,.36,n.z);
            vec3 through=refract(rd,n,.75);
            float field=vnoise(through.xz*12.);
            col=col*(.07+.26*field)+vec3(.015,.043,.003)*(.5+field)
                +vec3(.28,.37,.46)*sky*(.35+rim)*(.22+.78*reeds)
                +sun*2.4+glint*.94+vec3(.52,.71,.14)*caustic
                +rim*vec3(.12,.18,.12);
            if(uDebugMode==1)col=.5+.5*n;
        }
    }
    if(uDebugMode==0)col=pow(aces(max(vec3(0),col)*(uExposure>.001?uExposure:1.)),vec3(1./2.2));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return col;
}
void main(){
    prepareGrassWind();
    vec2 p=gl_FragCoord.xy;
    vec2 o=vec2(.125,.375);
    fragColor=vec4(.25*(sampleBlade(p+o)+sampleBlade(p-o)
        +sampleBlade(p+vec2(o.y,-o.x))+sampleBlade(p+vec2(-o.y,o.x))),1.);
}
