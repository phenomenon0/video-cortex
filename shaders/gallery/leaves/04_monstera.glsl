#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-leaves-lib-04-monstera
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
uniform vec2  uResolution;
uniform float uTime;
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

float sdSegment(vec2 p, vec2 a, vec2 b, out float tSeg) {
    vec2 pa = p - a, ba = b - a;
    tSeg = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * tSeg);
}

float sdCapsule2D(vec2 p, vec2 a, vec2 b, float r) {
    float t;
    return sdSegment(p, a, b, t) - r;
}

// A conservative rotated ellipse field; unlike a capsule its ends narrow continuously.
vec2 boxIntersect(vec3 ro, vec3 rd, vec3 bmin, vec3 bmax) {
    vec3 inv = 1.0 / (rd + vec3(lessThan(abs(rd), vec3(1e-7))) * 1e-7);
    vec3 t0 = (bmin - ro) * inv;
    vec3 t1 = (bmax - ro) * inv;
    vec3 tsm = min(t0, t1);
    vec3 tbg = max(t0, t1);
    return vec2(max(max(tsm.x, tsm.y), tsm.z), min(min(tbg.x, tbg.y), tbg.z));
}
vec3 aces(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
precision highp int;
uniform int uCamMode,uLightMode;
uniform float uOpen;
float phase;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float sat(float x){return clamp(x,0.,1.);}
// A common material chart for the margin, vascular fans and windows.
vec2 chart(vec2 p){
    float z=p.y;
    float x=p.x-.049*sq(z+.39)+.013*sin(6.*(z+.39));
    return vec2(abs(x),z-.26*x*x-.045*x-.014*sin(10.*x+4.*z)*x);
}
// Individual development between two lateral veins. Local distances
// are along and across a curved intercostal channel.
void bay(vec2 q,float root,float slope,float start,float width,float r,inout float d){
    float x=q.x;
    float y=(q.y-root-slope*x)*inversesqrt(1.+slope*slope);
    float lip=.012+width*smoothstep(start,.92,x);
    float cut=length(vec2(min(x-start,0.),y))-lip;
    d=smax(d,-cut,.078);
    float u=(x-(start*.48+.016))/(start*.45-.048);
    float v=(y+.008*(u*u-.4))/(r*clamp(1.-.2*u,.72,1.3));
    d=max(d,r*(1.-length(vec2(u,v))));
}
void costa(vec2 q,float root,float slope,float reach,inout vec3 veins){
    float a=(q.y-root-slope*q.x)*inversesqrt(1.+slope*slope);
    float t=sat(q.x/reach);
    float w=mix(.0065,.0011,t);
    veins.x=max(veins.x,bell(a/w)*(1.-.65*t));
    veins.y+=bell(a/.068)*(.8+.2*t);
    if(abs(a)<abs(veins.z)) veins.z=a;
}
void evalMonsteraBlade(vec2 p,out float dPlan,out float veinMask,out float vHeight,out float ribBump){
    vec2 q=chart(p);
    float x=q.x,z=q.y;
    float side=sign(p.x-.049*sq(p.y+.39)+.013*sin(6.*(p.y+.39)));
    q.y+=side*.039*smoothstep(.015,.19,x)*sin(3.5*z+1.2);
    float notch=.41*bell(x/.207)*(1.-smoothstep(-.38,-.12,z));
    float taper=1.-.42*smoothstep(.14,.92,z);
    float d=.68*(length(vec2(x/(.752*taper),(z-notch+.014)/.867))-1.);
    d=smin(d,sdCapsule2D(q,vec2(0,.65),vec2(0,.962),mix(.102,.003,sat((z-.65)/.312))),.063);
    d+=x*(.016*sin(16.*z+side)+.007*sin(37.*z+4.*x)+.003*sin(91.*z));
    bay(q,-.385,-.39,.374+.04*side,.047,.036,d);
    bay(q,-.269,-.077,.279-.042*side,.065,.033,d);
    bay(q,-.092,.106,.365+.055*side,.082,.044,d);
    bay(q,.091,.247,.318-.033*side,.062,.04,d);
    bay(q,.287,.387,.219+.028*side,.047,.03,d);
    bay(q,.475,.61,.161-.019*side,.029,.019,d);
    vec3 veins=vec3(0,0,2);
    costa(q,-.406,-.82,.403,veins);
    costa(q,-.338,-.211,.68,veins);
    costa(q,-.187,.028,.754,veins);
    costa(q,-.004,.18,.73,veins);
    costa(q,.19,.31,.59,veins);
    costa(q,.371,.51,.42,veins);
    costa(q,.555,.92,.234,veins);
    float u=sat((z+.43)/1.4);
    float mid=bell(x/mix(.016,.0016,u))*smoothstep(-.46,-.39,z);
    veinMask=max(mid,veins.x);
    vHeight=mid*.012*(1.-u)+veins.x*.003;
    ribBump=veins.y*smoothstep(.0,.11,x);
    dPlan=d;
}
float surface(vec2 p){
    float x=p.x,z=p.y,u=z+.423;
    float swing=.148*sin(phase-1.4*u)+.031*sin(2.*phase-3.*u);
    return .044+.22*u-.186*u*u-.31*x*x+.156*sqrt(.0006+x*x)
        +x*swing+.084*u*sin(phase-u)
        +x*(.029*sin(13.*z-5.*x+.46*sin(phase-3.*x))+.012*cos(25.*z+7.*x)+.0045*sin(43.*z+12.*x));
}
float petioleSDF(vec3 p){
    float s=clamp(-p.z-.39,0.,1.55);
    vec2 axis=vec2(.136*s*s,.044-.18*s-.235*s*s-.010);
    return length(p-vec3(axis,-.39-s))-.021-.005*bell((s-.058)/.069);
}
vec2 leafSDF(vec3 p,out vec4 attr){
    float d,m,h,b;
    evalMonsteraBlade(p.xz,d,m,h,b);
    float dy=p.y-surface(p.xz)+.021*b+.91*h;
    float thick=.0021+.80*h;
    float blade=smax(d,abs(dy)-thick,.0018);
    float pet=petioleSDF(p);
    attr=vec4(m,sign(dy),2.*thick,sat((p.z+.42)/1.39));
    return vec2(.52*smin(blade,pet,.013),float(pet<blade));
}
vec3 leafNormal(vec3 p,float e){
    vec4 a;vec2 k=vec2(1,-1);
    return normalize(k.xyy*leafSDF(p+e*k.xyy,a).x+k.yyx*leafSDF(p+e*k.yyx,a).x+
        k.yxy*leafSDF(p+e*k.yxy,a).x+k.xxx*leafSDF(p+e*k.xxx,a).x);
}

// Minor lateral bundles and cross connections. Sample in the curved
// rib chart so the fine relief stays stationary on the moving cuticle.
vec3 tissueField(vec2 p){
    vec2 q=chart(p);
    float x=q.x,z=q.y;
    q.y+=sign(p.x-.049*sq(p.y+.39)+.013*sin(6.*(p.y+.39)))*.039*smoothstep(.015,.19,x)*sin(3.5*z+1.2);
    vec3 veins=vec3(0,0,2);
    costa(q,-.406,-.82,.403,veins);
    costa(q,-.338,-.211,.68,veins);
    costa(q,-.187,.028,.754,veins);
    costa(q,-.004,.18,.73,veins);
    costa(q,.19,.31,.59,veins);
    costa(q,.371,.51,.42,veins);
    costa(q,.555,.92,.234,veins);

    float a=veins.z;
    float f=vnoise(14.*p), g=vnoise(49.*p);
    float b=abs(a);
    float path=x-b*(.81+1.25*b)+.026*f+.005*g;
    float line=path*34.+.47*vnoise(vec2(path*17.,b*6.));
    float depth=abs(fract(line)-.5);
    float branch=bell(depth/.094)*(.36+.64*vnoise(vec2(floor(line),7.*b)));
    branch*=smoothstep(.002,.017,b)*(1.-smoothstep(.054,.147,b))*smoothstep(.013,.045,x);
    float net=vnoise(vec2(path*97.,b*163.));
    float cell=vnoise(213.*p+g);
    float bump=.00032*branch+.004*f+.00125*g+.00042*net+.0002*cell;
    return vec3(bump,branch,.46*f+.25*g+.15*net+.14*cell);
}
vec3 shadeLeaf(vec3 ro,vec3 rd,float t,float part,vec4 attr,float pxScale){
    vec3 p=ro+rd*t;
    vec3 n=leafNormal(p,clamp(t*pxScale*.6,.00045,.002));
    n=faceforward(n,rd,n);
    if(uDebugMode==1)return n*.5+.5;
    if(uDebugMode==2)return part>.5?vec3(.85,.55,.2):attr.y>0.?vec3(.1,.72,.35):vec3(.2,.45,.85);
    if(uDebugMode==3)return vec3(attr.x,attr.z*25.,attr.w);
    // Blend the attachment across the geniculum before evaluating material.
    part=1.-smoothstep(-.014,.014,petioleSDF(p));
    vec3 field=tissueField(p.xz);
    float e=clamp(t*pxScale,.00075,.003);
    vec2 grad=vec2(tissueField(p.xz+vec2(e,0)).x-tissueField(p.xz-vec2(e,0)).x,
                   tissueField(p.xz+vec2(0,e)).x-tissueField(p.xz-vec2(0,e)).x)/ (2.*e);
    n=normalize(n-vec3(grad.x,0,grad.y)*n.y*(1.-part)*.63);
    float d,m,h,b;
    evalMonsteraBlade(p.xz,d,m,h,b);
    float edge=exp(min(0.,d)*193.);
    float pigment=field.z;
    vec3 albedo=mix(vec3(.001,.023,.015),vec3(.018,.117,.038),pigment);
    albedo*=1.-.23*b;
    albedo+=vec3(.017,.034,.006)*field.y+vec3(.044,.047,.005)*edge;
    if(attr.y<0.&&n.y<0.)albedo=vec3(.077,.17,.055)*(.72+.5*pigment);
    albedo=mix(albedo,vec3(.134,.227,.052),attr.x*.73);
    float stalk=1.-smoothstep(-.485,-.375,p.z);
    vec3 bark=vec3(.071,.149,.023)*(.74+.52*vnoise(vec2((p.x-.136*sq(p.z+.39))*410.,p.z*9.)));
    albedo=mix(albedo,bark,part*stalk);
    vec3 L=normalize(vec3(-.85,.91,.45));
    if(uLightMode==2||uLightPreset==2)L=normalize(vec3(.94,.21,.27));
    if(uLightMode==3||uLightPreset==1)L=normalize(vec3(-.15,-.65,-.74));
    if(uLightPreset==3)L=normalize(vec3(.45,-.78,.42));
    if(uLightPreset==4&&length(uLightDir)>.01)L=normalize(uLightDir);
    float nl=dot(n,L);
    vec3 R=reflect(rd,n);
    float shine=max(0.,dot(R,L));
    float gloss=mix(.17,.72+.42*pigment,(1.-part)*smoothstep(0.,.3,n.y));
    vec3 light=albedo*(.21+1.22*max(nl,0.));
    light+=vec3(.132,.34,.024)*max(-nl,0.)*exp(-attr.z*47.)*(1.-part);
    light+=vec3(.83,.92,1.)*(.039*pow(shine,14.)+.24*pow(shine,81.))*gloss;
    float window=bell((R.x+.48)/.27)*bell((R.z-.29)/.63);
    light+=vec3(.029,.036,.049)*window*gloss;
    light+=vec3(.012,.038,.008)*(.34+.66*pigment)*(1.-part)*(1.-attr.x);
    // Soft skylight filtered through gaps in overhead foliage.
    vec2 proj=p.xz-L.xz*p.y;
    float canopy=.73*vnoise(proj*2.45+4.6)+.27*vnoise(proj*6.2);
    float openSky=smoothstep(.26,.68,canopy+.16*p.z);
    light*=mix(vec3(.36,.47,.53),vec3(1.18,1.12,1.),openSky);
    light*=1.-.33*part*bell((p.z+.46)/.12);
    return light;
}
vec3 render(vec2 uv,vec2 res){
    vec3 camPos=vec3(1.01,2.81,-.84),camTar=vec3(-.042,0,-.023);
    if(uCamMode==1){camPos=vec3(.73,1.14,-.54);camTar=vec3(.19,.075,.035);}
    if(length(uCamPos)>.001){camPos=uCamPos;camTar=uCamTarget;}
    float fov=uCamFov>1.?uCamFov:34.;
    vec3 ww = normalize(camTar - camPos);
    vec3 up = abs(ww.y) > 0.98 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0);
    vec3 uu = normalize(cross(ww, up));
    vec3 vv = cross(uu, ww);
    float fl = 0.5 / tan(radians(fov) * 0.5);
    vec3 rd = normalize(uu * uv.x + vv * uv.y + ww * fl);
    float pxScale = 1.0 / (res.y * fl);
    vec3 col=mix(vec3(.004,.009,.009),vec3(.048,.075,.061),smoothstep(-.62,.85,uv.y-.51*uv.x))*(1.-.49*dot(uv,uv));
    float haze=vnoise(uv*3.4+2.)+.38*vnoise(uv*7.);
    col*=.42+.86*haze;
    vec2 box=boxIntersect(camPos,rd,vec3(-.89,-.85,-2.),vec3(.9,.35,1.03));
    float t=max(.001,box.x);
    for(int i=0;i<155;i++){
        if(t>box.y)break;
        vec4 a;vec2 hit=leafSDF(camPos+rd*t,a);
        if(hit.x<.00016){col=shadeLeaf(camPos,rd,t,hit.y,a,pxScale);break;}
        t+=hit.x;
    }
    if(uDebugMode==0)col=pow(aces(max(vec3(0),col)*(uExposure>.001?uExposure:1.)),vec3(1./2.2));
    return col;
}
void main(){
    phase=2.*PI*fract(uTime/3.);
    vec2 res=uResolution.y>1.?uResolution:vec2(960,720);
    vec2 uv=(gl_FragCoord.xy-.5*res)/res.y;
    vec2 jitter=vec2(.24,-.19)/res.y;
    vec3 c=.5*(render(uv+jitter,res)+render(uv-jitter,res));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
