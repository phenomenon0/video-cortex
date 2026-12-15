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
// Constants & Math Helpers
// ============================================================================
const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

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

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash12(i + vec2(0.0, 0.0)), hash12(i + vec2(1.0, 0.0)), u.x),
        mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x),
        u.y
    );
}

// Cooling blackbody ember cracks | thermal/06
// Original study credit.md#shader-thermal-lib-06-cooling-blackbody-ember-cracks
// David Hoskins hash, Inigo Quilez distance blend and tetrahedral normal,
// Krzysztof Narkowicz ACES fit. See THIRD_PARTY_NOTICES.md.
float sat(float x){return clamp(x,0.,1.);}
float n(vec2 p){return noise2(p)-.5;}
float field(vec2 p){
    mat2 m=mat2(1.67,1.32,-1.32,1.67);
    return n(p)+.52*n(m*p)+.28*n(m*m*p)+.15*n(m*m*m*p);
}
vec3 wood(vec3 p){
    p.y-=.354+.025*sin(p.x*3.);
    p.z-=.038*p.x*p.x;
    p.y*=1.05;
    return p;
}
float joint(float a,float b,float k){
    float h=max(0.,k-abs(a-b));
    return max(a,b)+.25*h*h/k;
}
// Jittered boundaries. The two distances share exactly the same joint
// with the adjoining piece. Return signed offsets to the closer split.
vec3 checks(float x,float row,float count){
    float id=floor(x+.5);
    float lo=mod(id,count),hi=mod(id+1.,count);
    float a=x-id+.5-.70*(hash12(vec2(lo,row))-.5);
    float b=1.-(x-id+.5)+.70*(hash12(vec2(hi,row))-.5);
    if(a<0.)return vec3(-a,mod(lo-1.,count),lo);
    if(b<0.)return vec3(-b,hi,hi);
    return vec3(min(a,b),lo,a<b?lo:hi);
}
// plate data: depth below skin, shoulder clearance, plate id, end grain
float logDist(vec3 p,out vec4 data){
    vec3 q=wood(p);
    float r=length(q.yz);
    float bound=max(abs(q.x)-1.08,r-.56);
    data=vec4(0.);
    if(bound>.01)return bound*.88;
    float a=atan(-q.y,q.z+1.e-8)+PI*.5;
    vec2 s=vec2(q.x,a*.42);
    float scale=n(s*vec2(3.,7.));
    float jag=n(s*47.+r*12.)+.45*n(s*102.+r*27.);
    float erosion=field(s*vec2(4.,11.));
    float ribbon=n(s*vec2(9.,72.)+erosion*1.5);
    float roll=.035*sin(3.*a+q.x)+.017*cos(5.*a-1.4*q.x);
    float skin=r-(.408+roll-.021*q.x+.047*erosion+.019*ribbon+.011*jag);
    float end=abs(q.x)-.967+.03*q.z+.058*n(q.yz*7.)+.014*n(q.yz*36.);
    float shell=joint(skin,end,.085);
    float along=a*20./TAU+.57*n(s*vec2(2.3,3.4))+.26*erosion+.095*jag;
    vec3 band=checks(along,34.,20.);
    float strength=hash11(band.z+19.);
    float width=.004+.018*strength*strength+.020*erosion+.010*jag+.003*ribbon;
    float axial=band.x*.13-width;
    float across=q.x*(2.2+2.*hash11(band.y))+hash11(band.y+7.)+.26*n(s*6.)+.096*jag+.036*ribbon;
    vec3 block=checks(across,band.y,93.);
    float id=hash12(vec2(block.y,band.y));
    float transverse=block.x*.22-.001-.016*hash12(vec2(block.z,band.y))-.012*jag-.014*scale;
    float gap=min(axial,max(transverse,-skin-.067));
    // End checks taper inward as the unburnt core restrains shrinkage.
    gap=max(gap,.37-.29*strength-r);
    float split=abs(ribbon+.23*erosion)-.075;
    float cleft=max(.048*split,.026-.041*abs(erosion)-.017*id);
    gap=min(gap,max(cleft,end+.033));
    // Unequal radial shrinkage opens a branching check through the pith.
    float seam=abs(q.z-.32*q.y+.038*n(q.xy*12.)+.012*jag);
    float branch=abs(q.z+.86*q.y+.015*n(q.xy*25.))+.44*max(-q.y,0.);
    gap=min(gap,max(min(seam-.024,branch-.011),.77-q.x));
    float depth=-shell;
    float face=shell+.022*(id-.5)*smoothstep(.0,.05,-end);
    float plates=joint(face,-gap-.19*depth,.009);
    float core=shell+.042+.019*erosion+.013*jag;
    data=vec4(depth,gap,id,smoothstep(-.045,.045,end-skin));
    return max(-p.y-.001,min(plates,core))*.84;
}
float dist(vec3 p){vec4 v;return logDist(p,v);}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.0012;
    return normalize(k.xyy*dist(p+k.xyy*e)+k.yyx*dist(p+k.yyx*e)+
                     k.yxy*dist(p+k.yxy*e)+k.xxx*dist(p+k.xxx*e));
}
float visibility(vec3 p,vec3 l){
    float t=.013,vis=1.;
    for(int i=0;i<28;i++){
        float h=dist(p+l*t);
        vis=min(vis,6.*h/t);
        if(vis<.01||t>1.7)break;
        t+=max(.009,h*.76);
    }
    return sat(vis);
}
float phase;
float gust(vec3 q){
    float t=phase-2.32-q.x*2.7+q.y*2.+n(q.xz*4.);
    return .5+.41*cos(t)+.09*cos(2.*t+.8);
}
// Planck radiance at three visible wavelengths, normalized to red at 1600 K
vec3 radiation(float t){
    vec3 l=vec3(.645,.538,.460);
    return pow(.645/l,vec3(5.))*(exp(14387.77/(.645*1600.))-1.)/
           (exp(14387.77/(l*clamp(t,650.,2000.)))-1.);
}
vec3 render(vec2 uv){
    bool macro=uCamMode==1;
    vec3 eye=macro?vec3(.62,.91,1.45):vec3(2.89,1.94,3.04);
    vec3 target=macro?vec3(.05,.5,.33):vec3(.065,.325,0.);
    vec3 f=normalize(target-eye),right=normalize(cross(f,vec3(0,1,0)));
    vec3 ray=normalize(f*(macro?1.76:2.51)+uv.x*right+uv.y*cross(right,f));
    float ground=-eye.y/min(-.001,ray.y);
    float t=0.,prev=0.;
    vec4 d;
    bool hit=false;
    for(int i=0;i<204;i++){
        float h=logDist(eye+ray*t,d);
        if(h<.00042){
            if(h<0.){
                for(int j=0;j<5;j++){
                    float mid=(prev+t)*.5;
                    if(dist(eye+ray*mid)>0.)prev=mid;else t=mid;
                }
            }
            hit=true;break;
        }
        prev=t;t+=h*(h>.085?.88:.34);
        if(t>=ground)break;
    }
    vec3 p=eye+ray*(hit?t:ground),q=wood(p);
    vec3 L=normalize(uLightMode==2?vec3(1,.16,.27):uLightMode==3?vec3(-.1,.48,-1):vec3(-.48,.82,.25));
    bool grey=uLightMode==1;
    float fan=sat(uOpen);
    vec3 c;
    if(hit){
        logDist(p,d);
        vec3 N=normalAt(p);
        float a=atan(-q.y,q.z+1.e-8)+PI*.5;
        vec2 s=vec2(q.x,.42*a)+.25*length(q.yz);
        float r=length(q.yz);
        float ring=r+.018*field(q.yz*6.);
        float grain=field(vec2(s.x*12.,s.y*128.+4.*n(s*6.)));
        grain=mix(grain,n(vec2(ring*130.,a*2.)),d.w);
        float grit=field(vec2(s.x+r*.4,s.y+r*.8)*269.);
        float endPores=n(q.yz*237.)+.4*n(q.yz*425.);
        grit=mix(grit,endPores,d.w);
        float pores=field(vec2(q.x*36.,a*116.+7.*n(s*5.)+r*41.));
        float fibre=field(vec2(q.x*51.,a*271.+r*43.+pores*1.7));
        float split=smoothstep(.24,.62,pores+.16*grit);
        grain+=(.83*pores-1.12*split+.77*fibre)*(1.-d.w);
        float flake=field(s*13.)+.39*grain+.38*grit+.46*q.y+.2*d.z;
        float ash=smoothstep(.38,.74,flake+.18*grit-.2*d.w)*(1.-smoothstep(.005,.03,d.x));
        ash*=.74+.26*smoothstep(-.24,.26,grit+fibre);
        float ao=(1.-.8*smoothstep(.0,.055,d.x))*smoothstep(-.02,.12,p.y);
        vec3 B=normalize(N+vec3(grit,grain,-grain)*.36);
        float shadow=visibility(p+.006*N,L);
        float key=max(0.,dot(B,L))*shadow;
        float rim=max(0.,dot(B,normalize(vec3(.4,.5,-.8))));
        float sheen=pow(max(dot(B,normalize(L-ray)),0.),14.);
        float mat=(.016+.171*ash+.012*d.z+.022*d.w)*max(.09,1.+grain+1.08*grit);
        c=vec3(.81,.90,1.)*ao*(mat*(.22+key+rim*.7)+.022*sheen*shadow);
        if(grey)return vec3(ao*(.12+mat)*(.32+key+rim));
        float pulse=gust(q);
        float pocket=field(s*3.)+.61*field(s*13.)+.33*field(s*64.);
        float wall=1.-smoothstep(-.005,.014,d.y);
        float exposed=sat(.29*wall+smoothstep(.0,.046,d.x)*.73+.12*grain+.19*grit);
        exposed=max(exposed,d.w*(.65*wall+.33*smoothstep(.0,.022,d.x)));
        float temp=590.+exposed*(675.+315.*pulse+245.*fan+390.*pocket)+d.w*wall*85.;
        c+=radiation(temp)*2.9;
        c+=vec3(1,.092,.012)*exp(-max(d.y,0.)*95.)*(.01+.081*pulse+.09*fan)*sat(.65+pocket);
    }else{
        float edge=length(max(abs(p.xz)-vec2(.91,.205),0.));
        float dust=field(p.xz*7.)+.55*field(p.xz*76.);
        float sh=visibility(p+vec3(0,.004,0),L);
        float chips=0.;
        for(int i=0;i<3;i++){
            vec2 cell=p.xz*(12.+19.*float(i));
            vec2 id=floor(cell);
            vec2 v=fract(cell)-.5-.4*(hash22(id)-.5);
            vec2 b=rot2(hash12(id)*6.)*v;
            float size=.30*hash12(id+21.)*sat(dust+.43)*exp(-edge);
            chips+=smoothstep(.0,.035,size-abs(b.x)-1.85*abs(b.y))*(.1+hash12(id+51.));
        }
        float ash=smoothstep(.39,.98,dust)*exp(-edge*2.);
        float contact=smoothstep(.0,.26,edge);
        float mat=(.017+.082*ash+.28*chips)*max(.15,1.+.9*field(p.xz*167.));
        c=vec3(.73,.84,1.)*mat*contact*(.25+L.y*sh)*exp(-.57*length(p.xz));
        if(grey)return vec3(.014+contact*(.07+mat));
        c+=vec3(1,.117,.019)*(.055+.32*gust(q)+.35*fan)*exp(-6.*edge)*contact*(.6+dust*.56+ash*2.+chips*7.);
    }
    return c;
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
void main(){
    phase=TAU*fract(uTime/3.);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/min(uResolution.y,uResolution.x*.75);
    vec2 off=vec2(.24,-.21)/uResolution.y;
    vec3 col=.5*(render(uv+off)+render(uv-off));
    fragColor=vec4(.026+.947*pow(acesToneMap(max(col,0.)),vec3(.45455)),1.);
}
