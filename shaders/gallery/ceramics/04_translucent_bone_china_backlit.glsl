#version 300 es
// Thin-walled fluted bone-china cup/vessel specimen with 3D carved botanical
// and geometric lithophane relief grounded on a studio bench.
// Thickness-modulated Beer-Lambert warm ivory-amber subsurface transmission
// glows vividly where the porcelain wall is carved thinnest.
// uOpen (0..1) increases internal and rear backlight intensity to highlight
// the carved porcelain thickness map.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265;




// ---------- Safe Math & Noise ----------
float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
float safePow(float x, float e) { return pow(max(x, 0.0), e); }
vec3 safeNorm(vec3 v) { return v * inversesqrt(max(dot(v, v), 1e-12)); }

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-6);
    return min(a, b) - h * h * k * 0.25;
}
float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float hash21(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}


float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
        mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
        u.y
    );
}

// David Hoskins hash, Inigo Quilez quadratic blends and tetrahedral normal,
// Krzysztof Narkowicz filmic curve. See THIRD_PARTY_NOTICES.md and
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ceramics-lib-04-translucent-bone-china-backlit
float bell(float x){return exp(-x*x);}
float band(float x,float a,float b,float w){return smoothstep(a,a+w,x)*(1.-smoothstep(b-w,b,x));}
float profile(float y){
    float t=sat((y-.055)/.865);
    return .243+.258*sqrt(.009+t*1.7-t*t*.92)+.034*sq(smoothstep(.68,1.,t));
}
float wall(float y){return .034-.008*smoothstep(.13,.68,y)-.011*smoothstep(.77,.92,y);}
// Tapered gouge stroke, curved along its chord. Carve down either side of the midrib.
float petal(vec2 q,vec2 a,vec2 b,float width,float bend){
    vec2 axis=b-a;
    vec2 d=q-a;
    float t=sat(dot(d,axis)/dot(axis,axis));
    float envelope=4.*t*(1.-t);
    float x=dot(d,normalize(vec2(axis.y,-axis.x)))-bend*envelope;
    float w=width*envelope*(1.23-.56*t);
    float carve=smoothstep(-.002,.017,w-abs(x));
    float vein=bell(x/.005)*envelope;
    // Nested cuts follow the taper of each leaf and die out at its ends.
    float arc=abs(x)/max(.007,w);
    float fluting=bell((arc-.51-.14*t)/.105)*envelope;
    float strokes=bell((arc-.29+.12*t)/.061)*envelope;
    float edge=bell((abs(x)-w)/.005);
    return smoothstep(.0,.19,envelope)*((.011+.004*t)*carve
           -.006*vein-.0024*fluting-.0014*strokes-.002*edge);
}
float relief(vec3 p){
    float y=p.y;
    if(y<.09 || y>.907)return 0.;
    float a=atan(p.x,p.z+1.e-7);
    float flute=.5+.5*cos(32.*a);
    float h=.009*(sq(flute)-.41)*(band(y,.09,.255,.052)+.68*band(y,.763,.907,.035));
    float border=abs(y-.506)-.252;
    h+=.005*bell(border/.006)+.0024*bell((border-.013)/.003);
    if(y<.25 || y>.762)return h;
    float x=abs(mod(a+PI*.25,PI*.5)-PI*.25)*.45;
    vec2 q=vec2(x,y);
    float arch=smax(x-.295,y-.734+.16*sq(x/.295),.053);
    float frame=.004*bell(arch/.008)-.003*(1.-smoothstep(-.018,-.004,arch));
    // Beaded lower border and a second, recessed line inside the arch
    frame+=.0027*bell((arch+.016)/.004)*smoothstep(.29,.32,y);
    vec2 pearl=vec2(mod(x+.353429,.706858/30.)-.706858/60.,y-.278);
    frame+=.0032*bell(length(pearl)/.007);
    float cut=petal(q,vec2(0,.46),vec2(0,.695),.057,0.);
    cut=max(cut,petal(q,vec2(.012,.464),vec2(.142,.652),.042,.009));
    cut=max(cut,petal(q,vec2(.018,.459),vec2(.233,.561),.038,.012));
    cut=max(cut,petal(q,vec2(.0,.342),vec2(.246,.431),.034,-.033));
    cut=max(cut,petal(q,vec2(.00,.323),vec2(.228,.346),.018,.009));
    float stem=.004*bell(x/.009)*band(y,.257,.48,.016);
    // Small rolled calyx joins the five blades to the stem.
    float cupY=.449+.020*sq(x/.059);
    stem+=.004*bell((y-cupY)/.006)*(1.-smoothstep(.039,.064,x));
    stem+=.0045*bell(length((q-vec2(0,.452))*vec2(.64,1.))/.013);
    float axil=y-.342-.92*x;
    stem+=.003*bell(axil/.005)*(1.-smoothstep(.006,.025,x));
    vec2 bud=(q-vec2(.353429,.677))*vec2(1.24,.89);
    float jewel=length(bud);
    float star=jewel*(1.+.15*cos(6.*atan(bud.y,bud.x+.000001)));
    frame+=.006*bell(jewel/.009)+.003*bell((star-.043)/.006);
    return h+band(y,.254,.758,.024)*(frame+stem-cut-.013*bell(star/.029));
}
float mapDist(vec3 p){
    float r=length(p.xz),y=p.y;
    float outer=r-profile(y);
    if(y>.907){
        float halfWall=.5*wall(min(y,.9125));
        return length(vec2(outer+halfWall,max(0.,y-.9125)))-halfWall;
    }
    float foot=smax(abs(r-.236)-.025,abs(y-.036)-.036,.012);
    float shell=max(outer-.014,max(y-.92,.055-y));
    if(shell>.035)return min(foot,shell*.47);
    float carve=outer<.016 && outer>-.033?relief(p):0.;
    float solid=smax(outer-carve,y-.92,.013);
    solid=smax(solid,.055-y,.035);
    float cavity=smax(outer+wall(y),.112-y,.063);
    return smin(foot,smax(solid,-cavity,.012),.018);
}
vec3 calcNormal(vec3 p) {
    const float e = 0.0010;
    vec2 k = vec2(1.0, -1.0);
    return safeNorm(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}
float trace(vec3 eye,vec3 ray,float end){
    float t=max(0.,(eye.z-.56)/(-ray.z)),prev=t;
    for(int i=0;i<520;i++){
        if(t>end || eye.z+t*ray.z<-.56) break;
        vec3 pos=eye+t*ray;
        if(pos.y>.9201 && ray.y<-.001){t+=(pos.y-.92005)/(-ray.y);continue;}
        float d=mapDist(pos);
        if(d<.000095){
            if(d<0.)for(int j=0;j<6;j++){
                float m=.5*(t+prev);
                if(mapDist(eye+m*ray)>0.)prev=m;else t=m;
            }
            return t;
        }
        prev=t;t+=d*(pos.y>.8?.76:.48);
    }
    return -1.;
}
vec3 lamp;
float power;
vec3 key;
float card(vec3 r,float a,float w,float height){
    float v=dot(r.xz,vec2(sin(a),cos(a)));
    float u=dot(r.xz,vec2(cos(a),-sin(a)));
    return smoothstep(.05,.3,v)*(1.-smoothstep(w-.047,w+.047,abs(u)/max(.01,v)))
           *band(r.y,height-.55,height+.55,.145);
}
vec3 porcelain(vec3 p,vec3 ray){
    vec3 n=calcNormal(p);
    float y=p.y;
    vec2 uv=vec2(atan(p.x,p.z+1.e-7)*.46,y);
    float peel=vnoise2(uv*133.)-.5;
    float throwing=vnoise2(uv*vec2(3.,92.))-.5;
    vec3 ns=normalize(n+vec3(.022*peel,.019*throwing+.018*(vnoise2(uv*124.+42.)-.5),0));
    float facing=sat(dot(ns,-ray));
    float inner=smoothstep(-.08,.14,-dot(n.xz,p.xz));
    float clay=.58*vnoise2(uv*18.)+.29*vnoise2(uv*49.)+.13*vnoise2(uv*161.);
    float thick=max(.009,wall(y)+relief(p))+.032*(1.-smoothstep(.06,.23,y))+.0022*(clay-.5);
    vec3 dl=lamp-p;
    float flux=power/(.048+dot(dl,dl));
    float cosine=sat(dot(normalize(dl),vec3(-normalize(p.xz).x,0,-normalize(p.xz).y)));
    vec3 transmitted=vec3(1.,.68,.395)*flux*(.32+.68*cosine)*exp(-vec3(100.,123.,150.)*thick);
    vec3 inside=vec3(1.,.63,.32)*flux*(.13+.32*sat(dot(n,normalize(dl))));
    // Broad rear diffuser illuminates the back of the inner wall.
    float rear=sat(-p.z*2.)*smoothstep(.43,.92,y);
    inside+=power*rear*vec3(.38,.33,.24)*exp(-thick*47.);
    vec3 light=mix(transmitted,inside,inner);
    float occ=sat(.70+27.*relief(p));
    // Local occlusion below raised mouldings and within intaglio cuts.
    float shelter=0.;
    for(int j=1;j<=3;j++){
        float d=.006*float(j*j);
        shelter+=max(0.,1.-mapDist(p+n*d)/d)*.16;
    }
    occ*=1.-clamp(shelter,0.,.48);
    float k=sat(dot(ns,key));
    vec3 c=vec3(.043,.056,.076)*(.7+.5*n.y)+vec3(.88,.91,.99)*k*(uLightMode==2?.82:uLightMode==1?.54:uLightMode==3?.05:.32);
    c+=vec3(.16,.23,.34)*sat(dot(n,normalize(vec3(1.,.6,-.8))));
    c*=mix(.47,1.,occ)*(1.-.58*inner);
    vec3 r=reflect(ray,ns);
    vec3 env=vec3(.11,.13,.17)+vec3(3.6,3.9,4.4)*card(r,-1.32,.195,.23)
            +vec3(1.8,2.4,3.3)*card(r,2.12,.12,.21)+vec3(1.7,1.5,1.2)*smoothstep(.85,.97,r.y);
    env+=vec3(2.8,2.65,2.32)*card(r,-1.65,.042,.22);
    float F=.043+.957*safePow(1.-facing,5.);
    c+=light;
    c=mix(c,env,F*smoothstep(.024,.06,y)*(.55+.45*occ));
    return c*(.26+.74*smoothstep(0.,.035,y));
}
vec3 bench(vec3 p){
    float r=length(p.xz);
    float grain=.65*vnoise2(p.xz*21.)+.35*vnoise2(p.xz*165.);
    float pool=exp(-.52*sq(p.x+.76)-.22*sq(p.z+.8));
    vec3 c=vec3(.009,.014,.024)+vec3(.024,.04,.06)*pool;
    float shadow=length(p.xz+key.xz*clamp(-dot(p.xz,key.xz),0.,1.));
    c*=.36+.64*smoothstep(.21,.68,shadow);
    c+=power*vec3(.25,.115,.039)*exp(-4.*length(p.xz-lamp.xz));
    return c*(.18+.82*smoothstep(.25,.46,r))*(1.+(grain-.5)*.29);
}
vec3 renderSample(vec2 off){
    bool macro=uCamMode==1;
    vec3 eye=macro?vec3(.13,.73,1.65):vec3(.36,1.41,3.15);
    vec3 target=macro?vec3(.035,.508,.445):vec3(0,.47,0);
    vec3 f=normalize(target-eye),right=normalize(cross(f,vec3(0,1,0))),up=cross(right,f);
    vec2 uv=(2.*(gl_FragCoord.xy+off)-uResolution)/max(1.,min(uResolution.y,uResolution.x*.85));
    vec3 ray=normalize(f*(macro?4.9:5.18)+right*uv.x+up*uv.y);
    float floorT=-eye.y/min(-.001,ray.y);
    float t=trace(eye,ray,floorT);
    if(t>0.)return porcelain(eye+t*ray,ray);
    return bench(eye+floorT*ray);
}
void main(){
    float a=2.*PI*fract(uTime/3.);
    lamp=vec3(.225*sin(a),.514+.104*sin(a+.55),-.136*cos(a));
    power=(uLightMode==1?.018:uLightMode==2?.15:uLightMode==3?1.35:.73)*(1.+1.45*sat(uOpen));
    key=normalize(uLightMode==2?vec3(-1.,.12,.09):vec3(-1.,.64,.43));
    vec3 c=.5*(renderSample(vec2(-.24,.18))+renderSample(vec2(.24,-.18)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
    c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
    fragColor=vec4(pow(c,vec3(1./2.2)),1.);
}
