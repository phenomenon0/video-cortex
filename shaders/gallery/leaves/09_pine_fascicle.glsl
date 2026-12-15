#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-leaves-lib-09-pine-fascicle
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

vec2 boxIntersect(vec3 ro, vec3 rd, vec3 bmin, vec3 bmax) {
    vec3 inv = 1.0 / (rd + vec3(lessThan(abs(rd), vec3(1e-7))) * 1e-7);
    vec3 t0 = (bmin - ro) * inv;
    vec3 t1 = (bmax - ro) * inv;
    vec3 tsm = min(t0, t1);
    vec3 tbg = max(t0, t1);
    return vec2(max(max(tsm.x, tsm.y), tsm.z), min(min(tbg.x, tbg.y), tbg.z));
}

uniform int uCamMode;
uniform int uLightMode;
float phase;
vec2 polar(float a){return vec2(cos(a),sin(a));}
float bladeLength(int id){return id==0?1.52:id==1?1.31:id==2?1.44:id==3?1.39:1.25;}
vec2 axis(int id){return polar(1.67-1.25663706*float(id));}
float height[5];
vec3 curve(int id,float s,float wind){
    float i=float(id),h=s*bladeLength(id);
    float a=id==0?.35:id==1?.59:id==2?.285:id==3?.49:.54;

    vec2 d=axis(id);
    float spread=a*s*s*(1.76-.76*s);
    vec2 flex=h*h*vec2(.036*sin(phase-1.2*h+.09*i)+.007*sin(2.*phase+i-.8*h),.014*cos(phase-h));
    vec2 q=d*(.016+spread)+wind*flex+vec2(.085*h*h*(.75-h),0);
    return vec3(q.x,-.63+h,q.y);
}
// Measure chord lengths before and after the gust, then correct axial rise.
void fitHeight(int id){
    float rest=0.,current=0.,slope=0.;
    vec3 p=curve(id,0.,0.),q=p;
    for(int j=1;j<=6;j++){
        float s=float(j)/6.;
        vec3 a=curve(id,s,0.),b=curve(id,s,1.);
        rest+=distance(a,p);
        current+=distance(b,q);
        slope+=(b.y-q.y)/distance(b,q)/6.;
        p=a;q=b;
    }
    height[id]=bladeLength(id)+(rest-current)/slope;
}
vec3 evalNeedlePos(int id,float s){
    vec3 q=curve(id,s,1.);
    q.y=-.63+s*height[id];
    return q;
}
float sdCapsule3D(vec3 p, vec3 a, vec3 b, float ra, float rb, out float tSeg) {
    vec3 pa = p - a, ba = b - a;
    tSeg = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * tSeg) - mix(ra, rb, tSeg);
}
// Each fifth of the bud separates along its own radius.
void evalFascicle(vec3 p,out float dTotal,out float part,out vec4 attr){
    float h=p.y+.63;
    dTotal=10.;
    part=6.;attr=vec4(0.);
    for(int id=0;id<5;id++){
        float i=float(id),len=height[id],s=clamp(h/len,0.,1.);
        vec2 q=p.xz-evalNeedlePos(id,s).xz;
        float r=.026*(1.-.21*s-.78*pow(s,14.));
        float dist=length(q)-r;
        if(dist>dTotal)continue;
        vec2 dir=polar(1.67-1.25663706*i+smoothstep(.07,.35,s)*s*(.86*sin(i*4.+1.)+.26*sin(5.*s)));
        vec2 f=vec2(dot(q,dir),dot(q,vec2(-dir.y,dir.x)))+vec2(.6*r,0.);
        float side=.809017*abs(f.y)-.587785*f.x;
        float b=max(length(f)-r,side);
        float k=.21*r;
        b+=.25*k*pow(max(0.,1.-abs(length(f)-r-side)/k),2.);
        b=max(b,max(-h-.08,h-len));
        if(b<dTotal){
            dTotal=b; part=i;
            attr=vec4(s,f.x/r,r,f.y/r);
        }
    }
    if(h<.12){
        float v=length(p.xz);
        vec2 n=p.xz/max(v,.00001);
        float grain=.0011*sin(13.*n.x+6.*n.y+h*22.)+.0005*sin(n.y*31.-n.x*13.);
        float rip=.003*sin(n.y*13.-n.x*17.+h*21.)+.0017*cos(n.y*41.+n.x*16.);
        float wood=max(v-.027-.010*exp(-1800.*(h+.15)*(h+.15))-grain,max(-h-.207+.006*n.x+grain*2.,h+.068));
        if(wood<dTotal){part=6.;dTotal=wood;attr=vec4(h,grain,v,0.);}
        for(int j=0;j<5;j++){
            float i=float(j);
            float edge=.011-.029*i+.047*dot(n,polar(2.4*i+1.9))+rip+grain;
            float rad=.028+.0026*i+(.006+.003*sin(i+11.*n.x))*exp(-max(edge-h,0.)*61.)+grain;
            rad=mix(.029,rad,smoothstep(-.171,-.104,h));
            float scale=max(abs(v-rad)-.00145,max((h-edge)*.49,-h-.177+.006*i));
            if(scale<dTotal){part=5.;dTotal=scale;attr=vec4(edge-h,i,v,grain);}
        }
    }
}
vec3 leafNormal(vec3 p, float eps) {
    float d0, d1, d2, d3, pt;
    vec4 a;
    vec2 e = vec2(eps, -eps);
    evalFascicle(p + e.xyy, d0, pt, a);
    evalFascicle(p + e.yyx, d1, pt, a);
    evalFascicle(p + e.yxy, d2, pt, a);
    evalFascicle(p + e.xxx, d3, pt, a);
    return normalize(e.xyy * d0 + e.yyx * d1 + e.yxy * d2 + e.xxx * d3);
}

float softShadow(vec3 ro, vec3 rd, float mint, float maxt) {
    float res = 1.0;
    float t = mint;
    float h, pt;
    vec4 a;
    for (int i = 0; i < 18; i++) {
        evalFascicle(ro + rd * t, h, pt, a);
        if (h < 0.0005) return 0.0;
        res = min(res, 12.0 * h / t);
        t += min(.7*h, .11);
        if (t > maxt) break;
    }
    return clamp(res, 0.0, 1.0);
}

vec3 aces(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

void getLighting(out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 backDir, out vec3 backCol, out vec3 bgTop, out vec3 bgBot) {
    bgTop = vec3(0.10, 0.115, 0.11);
    bgBot = vec3(0.038, 0.044, 0.042);
    if (uLightMode==3 || uLightPreset == 1) {
        keyDir  = normalize(vec3(-0.15, -0.35, -0.92));
        keyCol  = vec3(3.6, 3.3, 2.7);
        fillDir = normalize(vec3(0.4, 0.8, 0.45));
        fillCol = vec3(0.45, 0.52, 0.58);
        backDir = keyDir;
        backCol = keyCol * 1.25;
    } else if (uLightMode==2 || uLightPreset == 2) {
        keyDir  = normalize(vec3(0.92, 0.24, 0.30));
        keyCol  = vec3(2.9, 2.75, 2.4);
        fillDir = normalize(vec3(-0.6, 0.55, -0.55));
        fillCol = vec3(0.32, 0.38, 0.44);
        backDir = normalize(vec3(-0.7, -0.25, -0.65));
        backCol = vec3(0.7, 0.65, 0.5);
    } else if (uLightPreset == 3) {
        keyDir  = normalize(vec3(0.45, -0.78, 0.42));
        keyCol  = vec3(2.4, 2.3, 2.05);
        fillDir = normalize(vec3(-0.5, 0.6, -0.4));
        fillCol = vec3(0.55, 0.62, 0.68);
        backDir = normalize(vec3(-0.2, 0.85, -0.45));
        backCol = vec3(1.1, 1.05, 0.85);
    } else if (uLightPreset == 4 && length(uLightDir) > 0.01) {
        keyDir  = normalize(uLightDir);
        keyCol  = vec3(2.5, 2.4, 2.15);
        fillDir = normalize(vec3(-0.5, 0.65, 0.55));
        fillCol = vec3(0.45, 0.52, 0.58);
        backDir = -keyDir;
        backCol = vec3(0.9, 0.85, 0.7);
    } else {
        keyDir  = normalize(vec3(0.58, 0.68, 0.45));
        keyCol  = vec3(2.6, 2.48, 2.24);
        fillDir = normalize(vec3(-0.74, 0.42, 0.52));
        fillCol = vec3(0.50, 0.58, 0.64);
        backDir = normalize(vec3(-0.22, -0.25, -0.94));
        backCol = vec3(1.55, 1.48, 1.18);
    }
}

vec3 shadeLeaf(vec3 ro,vec3 rd,float t,float part,vec4 a,float pxScale){
    vec3 p=ro+rd*t,N=leafNormal(p,clamp(t*pxScale*.32,.00008,.00055)),V=-rd;
    vec3 L,K,F,C,B,R,top,bot;
    getLighting(L,K,F,C,B,R,top,bot);
    float s=a.x,face=(1.-smoothstep(.46,.72,a.y));
    float footprint=t*pxScale;
    float resolved=1.-smoothstep(.0004,.0022,footprint);
    float row=a.y*6.3+.09*vnoise(vec2(21.*s,part));
    float lines=mix(.44,(1.-smoothstep(.07,.32,abs(fract(row)-.5)))*
        (.45+.55*vnoise(vec2(floor(row)+part*13.,s*490.))),resolved);
    face*=smoothstep(.06,.22,s);
    float pores=face*smoothstep(.35,.66,lines);
    if(uDebugMode==1)return .5+.5*N;
    if(uDebugMode==2)return .5+.42*cos(vec3(0.,2.1,4.2)+part*1.25);
    if(uDebugMode==3)return vec3(pores,s,2.*a.z*25.);
    float sun=softShadow(p+.0014*N,L,.002,1.3);
    float nl=dot(N,L),nv=clamp(dot(N,V),0.,1.);
    float rim=pow(1.-nv,2.);
    vec3 base;
    float gloss=.0,ao=1.;
    if(part<4.5){
        float pigment=vnoise(vec2(s*9.,part*71.));
        base=mix(vec3(.012,.075,.033),vec3(.179,.302,.021),pigment*.65+.3*s);
        base=mix(base,vec3(.38,.52,.37),pores*.19);
        base*=.7+.53*vnoise(vec2(a.w*7.,s*17.));
        base+=vec3(.026,.05,.041)*face;
        base*=.67+.42*smoothstep(.05,.45,s);
        base=mix(base,vec3(.61,.30,.054),smoothstep(.955,1.,s));
        gloss=.17;
        ao=.27+.73*smoothstep(.0,.26,s);
    }else{
        float u=atan(p.z,p.x+.000001);
        float fiber=vnoise(vec2(56.*u,p.y*76.))+vnoise(vec2(15.*u,p.y*26.));
        base=mix(vec3(.058,.016,.006),vec3(.51,.245,.086),fiber*.39);
        if(part<5.5){
            base*=.57+.78*vnoise(vec2(u*10.+p.y*33.,p.y*92.));
            base=mix(base,vec3(.68,.49,.24),.58*exp(-max(a.x,0.)*110.));
            ao=.27+.73*exp(-max(a.x,0.)*36.);
        }else base*=.18+.29*vnoise(vec2(16.*u,185.*p.y));
        gloss=.035;
    }
    float spec=pow(max(0.,dot(N,normalize(L+V))),36.);
    return ao*(base*(vec3(.12,.16,.19)+.5*C*max(dot(N,F),0.)+
      K*sun*(max(nl,0.)*.53+max(-nl,0.)*.26)+R*rim*.29)+
      gloss*(K*spec*sun+rim*vec3(.25,.39,.46)));
}
vec3 background(vec2 uv){
    float sky=.64*vnoise(uv*3.+8.)+.27*vnoise(uv*7.)+.09*vnoise(uv*14.);
    vec3 c=mix(vec3(.003,.007,.009),vec3(.056,.107,.091),sky*sky);
    for(int j=0;j<30;j++){
        float f=float(j);
        vec2 center=(vec2(hash21(vec2(f,29.)),hash21(vec2(11.,f)))-.5)*vec2(1.56,1.19);
        float radius=.021+.096*hash21(vec2(f,52.));
        float blur=.013+.54*radius*hash21(vec2(f,6.));
        float glow=1.-smoothstep(radius-blur,radius+blur,length(uv-center));
        c+=vec3(.085,.09,.039)*glow*sky*(.14+.86*hash21(vec2(f,3.)));
    }
    return c*(1.-.75*dot(uv,uv));
}
void main(){
    phase=6.2831853*fract(uTime/3.);
    for(int i=0;i<5;i++)fitHeight(i);
    vec2 res=uResolution.x>1.?uResolution:vec2(960,720);
    vec2 uv=(gl_FragCoord.xy-.5*res)/res.y;
    bool custom=length(uCamPos)>.001,closeup=uCamMode==1;
    vec3 tar=custom?uCamTarget:closeup?vec3(0,-.624,0):vec3(.065,.105,0);
    vec3 ro=custom?uCamPos:tar+vec3(0.,.06,closeup?.84:2.85);
    vec3 w=normalize(tar-ro),x=normalize(cross(w,abs(w.y)>.98?vec3(0,0,1):vec3(0,1,0))),y=cross(x,w);
    vec2 r=polar(custom?0.:closeup?.51:.84);
    vec3 result=vec3(0.);
    for(int j=0;j<4;j++){
    vec2 sampleUv=uv+vec2(.39,.15)/res.y;
    if(j==1)sampleUv=uv+vec2(-.15,.39)/res.y;
    if(j==2)sampleUv=uv+vec2(-.39,-.15)/res.y;
    if(j==3)sampleUv=uv+vec2(.15,-.39)/res.y;
    vec2 v=mat2(r.x,r.y,-r.y,r.x)*sampleUv;
    float fl=.5/tan(radians(uCamFov>1.?uCamFov:38.)*.5);
    vec3 rd=normalize(w*fl+x*v.x+y*v.y);
    vec3 col=background(uv);
    vec2 box=boxIntersect(ro,rd,vec3(-.97,-.87,-.63),vec3(.88,.91,.58));
    float t=max(.001,box.x);
    for(int i=0;i<96;i++){
        if(t>box.y)break;
        float d,id;vec4 a;
        evalFascicle(ro+t*rd,d,id,a);
        if(d<.00018){col=shadeLeaf(ro,rd,t,id,a,1./(res.y*fl));break;}
        t+=.75*d;
    }
    if(uDebugMode==0)col=pow(aces(max(col,0.)*(uExposure>.001?uExposure:1.)),vec3(1./2.2));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    result+=clamp(col,0.,1.);
    }
    fragColor=vec4(result*.25,1.);
}
