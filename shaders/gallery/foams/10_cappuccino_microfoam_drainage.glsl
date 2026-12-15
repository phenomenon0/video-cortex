#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// -----------------------------------------------------------------------------
// Hash & Procedural Noise Utilities
// -----------------------------------------------------------------------------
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

float fbm2D(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2D(p);
        p = rot * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

// Cappuccino microfoam drainage. Original study and attribution:
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-foams-lib-10-cappuccino-microfoam-drainage
// David Hoskins hash, Inigo Quilez tetrahedral normals and cellular
// construction, Krzysztof Narkowicz filmic fit (THIRD_PARTY_NOTICES.md).
float age,phi;
vec3 light;
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float ga(float x){return exp(-x*x);}
float joinMax(float a,float b,float k){
    return max(a,b)+.25*k*sq(max(0.,1.-abs(a-b)/k));
}
float radius(float y){
    float t=clamp(y/1.18,0.,1.);
    return .478+.30*t+.047*sin(3.14159*t);
}
float wall(vec3 p){
    vec2 q=vec2(length(p.xz),p.y);
    float side=(q.x-radius(q.y))*.93;
    float body=joinMax(side,-q.y,.145);
    // Open lip. The cavity flares into the same radius as the meniscus.
    float outer=joinMax(body,q.y-1.18,.029);
    return joinMax(outer,min(.748-q.x,q.y-1.126),.021);
}
float cap(vec2 x){
    float r=length(x);
    return 1.163+(.109-.074*age)*(1.-smoothstep(.06,.75,length(x-vec2(-.052,.03))))+
        .009*(fbm2D(x*6.)-.48)+.008*ga((r-.747)*100.);
}
float contents(vec3 p){
    float r=length(p.xz);
    float gap=.029+.066*(1.-smoothstep(.12,1.17,p.y));
    float inner=mix(radius(p.y)-gap,.748,smoothstep(1.08,1.143,p.y));
    float bowl=joinMax((r-inner)*.93,.154-p.y,.31);
    return max(bowl,p.y>1.13?p.y-cap(p.xz):p.y-1.25);
}
float field(vec3 p,bool glass){
    return glass?wall(p):contents(p);
}
vec3 normalAt(vec3 p,bool glass){
    vec2 k=vec2(1,-1);
    float e=.00032;
    return normalize(k.xyy*field(p+k.xyy*e,glass)+k.yyx*field(p+k.yyx*e,glass)+
                     k.yxy*field(p+k.yxy*e,glass)+k.xxx*field(p+k.xxx*e,glass));
}
bool trace(inout vec3 p,vec3 d,bool glass){
    for(int i=0;i<105;i++){
        float h=field(p,glass);
        if(h<.00012)return true;
        p+=.84*h*d;
        if(p.y<-.001||p.z< -1.)break;
    }
    return false;
}
vec3 room(vec3 r){
    float a=atan(r.x,r.z+1.e-7);
    float h=r.y;
    float w=1.-smoothstep(.25,.32,abs(a+1.09));
    w*=1.-smoothstep(.48,.54,abs(h-.31));
    w*=1.-.89*ga((a+1.19)*65.);
    w*=1.-.84*ga((h-.34)*48.);
    return vec3(.024,.019,.017)+vec3(1.05,1.15,1.24)*(w*3.4+ga((a+1.92)*13.)*2.)+
       vec3(1.,.8,.57)*(2.*ga((a-1.98)*7.)+ga((a-1.59)*39.)*4.+.27*ga((a-.84)*5.))+
       vec3(2.2)*ga((h-.93)*14.)+vec3(.8)*ga((h+.63)*26.);
}
vec3 stone(vec2 x){
    vec2 q=mat2(.92,.39,-.39,.92)*x;
    float grain=fbm2D(q*vec2(6,29)+fbm2D(q*3.)*3.);
    float s=fbm2D(q*3.)+.55*grain+.36*noise2D(q*310.);
    float sh=smoothstep(.36,.66,length(x))*(.26+.74*smoothstep(.39,1.38,length(x+.65*light.xz)));
    float l=.32+1.15*ga(length(x-light.xz*1.7)*.58);
    return vec3(.062,.074,.077)*l*(.3+.83*s*s)*(.087+.913*sh)+vec3(.17,.093,.031)*ga((length(x)-.54)*23.)*sh*ga((x.y-.22)*3.);
}
// Weighted wet caps round off at their contacts. f2 limits their reach.
vec2 bubbles(vec2 x,float dry){
    vec2 n=floor(x),f=fract(x),v=vec2(0);
    float a=8.,b=8.,id=0.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 g=vec2(i,j),o=hash22(n+g);
        vec2 r=f-g-.09-.82*o;
        float d=length(r);
        if(d<a){b=a;a=d;v=r;id=fract(11.7*o.x+7.3*o.y);}
        else b=min(b,d);
    }
    float rad=.065+.35*id*id+.257*dry;
    float edge=min(rad-a,(b-a)*.54-.015);
    float mask=smoothstep(-.03,.033,edge);
    float shine=ga(length(v/rad-vec2(-.38,.44))*5.);
    return vec2(mask*(.50+.58*ga(edge*19.)+.19*v.y/rad),mask*shine);
}
vec3 drink(vec3 p,vec3 n,vec3 v){
    float top=smoothstep(1.145,1.16,p.y)*smoothstep(.4,.85,n.y);
    vec2 uv=top>.5?p.xz:vec2(.70*atan(p.x,p.z),p.y);
    float r=length(p.xz);
    float cloud=fbm2D(uv*6.+5.);
    float micro=fbm2D(uv*145.);
    float wet=fbm2D(uv*vec2(14,3)+cloud*2.);
    float level=.785+.085*age+.11*(cloud-.5)+.028*(micro-.5);
    float z=p.y-level;
    float froth=smoothstep(-.021,.062,z+.058*(wet-.5));
    vec3 coffee=mix(vec3(.063,.016,.006),vec3(.75,.322,.105),
       sat(.08+.48*smoothstep(.26,.84,p.y)+.53*(wet-.5)+.24*(cloud-.5)+.22*ga(z*10.)));
    vec3 milk=vec3(1.43,1.24,.943);
    float stain=.13+.65*exp(-max(0.,z)*13.)+.38*(wet-.5)+.33*ga((p.y-1.16)*49.);
    if(top>.5){
        vec2 q=uv+vec2(.025,-.045);
        q=mat2(.96,.28,-.28,.96)*q;
        q+=.054*vec2(cloud-.5,wet-.5);
        q.x+=.034*sin(6.*q.y+.84)+.013*sin(15.*q.y);
        q.y+=.104*ga(q.x*16.)*smoothstep(-.2,.38,-q.y);
        q.x*=1.+.064*sin(q.y*9.);
        float angle=atan(q.y,q.x+1.e-7);
        float ring=r+.049*sin(3.*angle+5.*r)+.097*(cloud-.5)+.014*(micro-.5);
        float heart=length(vec2(q.x*1.05,q.y-.19+.38*sqrt(abs(q.x))))+.018*(cloud-.5);
        float fold=heart+.016*sin(31.*q.y+11.*q.x)+.013*wet;
        stain=smoothstep(.345,.37,heart)*(.86+.14*sin(32.*ring+5.*cloud)+.24*(wet-.5));
        stain-=(.20+.58*cloud)*ga((fold-.397)*83.)+.49*wet*ga((fold-.442)*105.);
        stain+=.25*wet*ga((fold-.31)*84.)+.17*cloud*ga((fold-.26)*72.);
        stain=mix(stain,.96,smoothstep(.64,.75,r));
    }
    vec3 foam=mix(milk,vec3(.39,.112,.023),sat(stain));
    float dry=sat(.054+.72*age+.48*(cloud-.5)+.22*top*r-.19*(1.-top)*ga(z*8.));
    vec2 big=bubbles(uv*43.,dry);
    vec2 fine=bubbles(uv*123.+6.,dry*.64);
    float cluster=smoothstep(.35,.74,wet+.24*dry)*mix(1.,.12+.88*sat(stain),top);
    fine*=1.-smoothstep(.01,.28,big.x*cluster);
    foam*=1.+.26*(micro-.5)-(.54*big.x*cluster+.26*fine.x);
    foam+=vec3(1.3)*(big.y*cluster+fine.y*.23);
    vec3 c=mix(coffee,foam,froth);
    float diff=sat(.42+.58*dot(n,light));
    if(top>.5)diff*=.82+.23*dot(p.xz,light.xz)+.17*cloud;
    c*=.19+.85*diff;
    c*=.75+.25*smoothstep(0.,.62,dot(n,v));
    c+=vec3(.17,.059,.013)*ga((z+.043)*23.)*(.48+.52*wet);
    c*=.53+.47*smoothstep(.15,.36,p.y);
    c*=1.-.35*ga((r-.75)*56.);
    if(top>.5)c+=.17*vec3(1.,.93,.8)*pow(sat(dot(n,normalize(light+v))),32.);
    return c;
}
vec3 render(vec2 xy){
    float az=.16*sin(phi),el=.529+.074*cos(phi);
    vec3 target=vec3(0,.665,0);
    float dist=3.74,focal=1.87;
    if(uCamMode==1){target=vec3(.29,1.065,.49);dist=1.65;el+=.12;focal=2.14;}
    vec3 dir=vec3(sin(az)*cos(el),sin(el),cos(az)*cos(el));
    vec3 ro=target+dist*dir,rt=vec3(cos(az),0,-sin(az));
    vec3 d=normalize(rt*xy.x+cross(dir,rt)*xy.y-dir*focal);
    vec3 p=ro+d*(dist-(uCamMode==1?1.25:1.46));
    vec3 q=p;
    bool hit=trace(p,d,true);
    bool full=trace(q,d,false);
    if(full&&(!hit||dot(q-p,d)<0.))return drink(q,normalAt(q,false),-d);
    if(!hit)return stone((ro-d*ro.y/min(d.y,-.001)).xz);
    vec3 n=normalAt(p,true);
    float nv=sat(dot(n,-d));
    vec3 refl=room(reflect(d,n));
    float F=.045+.94*pow(1.-nv,4.);
    vec3 c;
    if(full){
        vec3 m=normalAt(q,false);
        c=drink(q,m,-d);
        c=mix(c,room(reflect(d,m)),.027+.34*pow(1.-sat(dot(m,-d)),4.));
    }else{
        vec3 t=refract(d,n,.67);
        vec2 floorHit=(p-t*p.y/min(t.y,-.16)).xz;
        c=stone(floorHit*.68+p.xz*.55)*1.28+.09*room(reflect(t,vec3(0,1,0)));
        c+=vec3(.20,.14,.086)*ga((p.y-.073)*45.)*(.3+.7*nv);
        c+=.36*room(reflect(t,n));
        // The rear heel is seen across the hollow foot through both skins.
        float heel=p.y+.57*length(p.xz)*d.y/max(.4,length(d.xz))+.12*p.x*p.x;
        c+=vec3(.23,.22,.20)*ga((heel-.029)*61.)*(.32+.68*abs(p.x));
        c+=vec3(.15,.103,.066)*ga((heel-.09)*21.);
    }
    c*=mix(vec3(.64,.82,.81),vec3(1),smoothstep(.05,.76,nv));
    if(p.y>1.143){
        float roll=smoothstep(1.143,1.176,p.y);
        c=mix(c,vec3(.074,.051,.036)+room(reflect(d,normalize(n+vec3(0,.45,0))))*.47,roll*.81);
        F=mix(F,.57+.38*F,roll);
    }
    return mix(c,refl,F)*(.32+.68*smoothstep(0.,.035,p.y));
}
void main(){
    phi=6.2831853*fract(uTime/3.);
    age=mix(.36*(1.-cos(phi)),1.,sat(uOpen));
    light=normalize(uLightMode==3?vec3(.34,.58,-1):uLightMode==2?vec3(1,.14,.15):vec3(-.88,1,.25));
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 s=vec2(i%2,i/2)-.5;
        vec2 xy=(gl_FragCoord.xy+mat2(.4,.2,-.2,.4)*s-.5*uResolution)/uResolution.y;
        c+=.25*render(xy);
    }
    c*=.83;
    c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
    c=pow(.002+.966*clamp(c,0.,1.),vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
