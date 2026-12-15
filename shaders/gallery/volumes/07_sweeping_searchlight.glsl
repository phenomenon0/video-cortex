#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-00-common
// Volume scene coordinates: floor y=-1, medium bounded by an ellipsoid.
// Light direction points from the sample toward the source.
uniform float uTime;
uniform vec2 uResolution;
uniform int uReference, uDebug;
vec3 domainExtent();
struct Lamp {
    vec3 dir;
    float reach;
    vec3 irradiance;
};
Lamp distant(vec3 direction, vec3 power) {
    return Lamp(normalize(direction), 8., power);
}
float segmentTransmission(float extinctionCoefficient, float distance) {
    return exp(-extinctionCoefficient * distance);
}
float phaseHG(float mu, float g) {
    float d = 1. + g * g - 2. * g * clamp(mu, -1., 1.);
    return (1. - g * g) / (12.5663706 * d * sqrt(d));
}
float lattice(vec3 cell) {
    uvec3 c = uvec3(ivec3(cell));
    uint h = c.x * 1597334677u + c.y * 3812015801u + c.z * 2798796415u;
    h = (h ^ (h >> 16u)) * 2246822519u;
    return float((h ^ (h >> 13u)) >> 8u) / 16777216.;
}
float grain(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    f = f * f * (3. - 2. * f);
    vec4 a = vec4(lattice(i), lattice(i + vec3(0, 1, 0)), lattice(i + vec3(0, 0, 1)),
                  lattice(i + vec3(0, 1, 1)));
    i.x += 1.;
    vec4 b = vec4(lattice(i), lattice(i + vec3(0, 1, 0)), lattice(i + vec3(0, 0, 1)),
                  lattice(i + vec3(0, 1, 1)));
    vec4 v = mix(a, b, f.x);
    return mix(mix(v.x, v.y, f.y), mix(v.z, v.w, f.y), f.z);
}
float billow(vec3 p) {
    return .56 * grain(p) + .29 * grain(p * 2.07 + 3.1) + .15 * grain(p * 4.19 - 2.8);
}
vec2 volumeSpan(vec3 o, vec3 d) {
    vec3 extent = domainExtent();
    vec3 a = o / extent, b = d / extent;
    float v = dot(a, b), q = dot(b, b);
    float h = v * v - q * (dot(a, a) - 1.);
    if (h <= 0.)
        return vec2(1., 0.);
    return (-v + vec2(-1., 1.) * sqrt(h)) / q;
}
float envelope(vec3 p) {
    return 1. - smoothstep(.77, 1., length(p / domainExtent()));
}

// Coefficients per unit length for the component-resolved studies.
struct Medium {
    vec3 extinction;
    vec3 scattering;
    vec3 emission;
    float g;
};
// Integral of exp(-sigma*x) over a constant segment, including the vacuum limit.
vec3 segmentWeight(vec3 sigma, float ds) {
    vec3 x = sigma * ds;
    vec3 exact = (1. - exp(-x)) / max(sigma, vec3(1.e-20));
    return mix(exact, ds * (1. - .5 * x + x * x / 6.), lessThan(x, vec3(.002)));
}

float gaussianProfile(float offset) {
    return exp(-offset * offset);
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-07-sweeping-searchlight
// Sweeping Searchlight
const float anisotropy = 0.32;
const vec3 albedo = vec3(0.83, 0.92, 0.98), ambient = vec3(0.022, 0.03, 0.045);
const vec3 skyLow = vec3(0.01056, 0.0144, 0.0216), skyHigh = vec3(0.0176, 0.024, 0.036);
// Filmic fit by Krzysztof Narkowicz (see THIRD_PARTY_NOTICES.md).
uniform int uCamMode,uLightMode,uLoop;
out vec4 fragColor;
const vec3 origin=vec3(-1.34,.63,0.);
const vec3 ice=vec3(.58,.81,1.);
const vec3 fire=vec3(1.,.38,.085);
float clockAngle(){return 6.2831853*fract(uTime/3.);}
vec3 axis(){
    float a=clockAngle();
    return normalize(vec3(1.,-.722+.098*sin(a),.36*cos(a)+.018));
}
float density(vec3 p){
    float a=clockAngle();
    vec3 q=p*vec3(2.8,5.6,3.4)+vec3(.15*sin(a),.06*cos(a),.1*cos(a));
    q.y+=.91*grain(q*.64);
    float n=billow(q)+.075*grain(q*8.2);
    return .052+(.44+.44*exp(-3.*abs(p.y+.89)))*smoothstep(.28,.81,n);
}
Lamp lighting(vec3 p){
    vec3 v=p-origin;
    float r=max(.0001,length(v)),s=dot(v,axis());
    float w=.065+.109*max(0.,s);
    float x=length(v-s*axis())/w;
    float beam=(1.-smoothstep(.81,1.12,x))*(.64+.36*exp(-3.*x*x))+.062*exp(-x*x*.48);
    return Lamp(-v/r,r,ice*6.8*beam*smoothstep(.125,.165,s)/(w*w));
}
vec3 domainExtent(){return vec3(5.,2.5,4.5);}
float extinction(vec3 p) {
    return max(0., density(p)) * envelope(p);
}
float marchLight(vec3 p, Lamp lamp, int count) {
    float end = min(lamp.reach, volumeSpan(p, lamp.dir).y);
    if (end <= 0.)
        return 1.;
    float ds = end / float(count), tau = 0.;
    for (int j = 0; j < count; j++)
        tau += extinction(p + lamp.dir * ((float(j) + .5) * ds)) * ds;
    return exp(-tau);
}
float lightTransmission(vec3 p, Lamp lamp) {
    return marchLight(p, lamp, uReference != 0 ? 32 : 12);
}
// Local coordinates centered on the trunnion.
vec2 joinD(vec2 a,float d,float m){return d<a.x?vec2(d,m):a;}
float disk(float r,float y,float R,float h){
    vec2 q=vec2(r-R,abs(y)-h);
    return min(max(q.x,q.y),0.)+length(max(q,0.));
}
vec2 tower(vec3 p){
    float r=length(p.xz),y=p.y+.195;
    vec2 h=vec2(max((r-.265+.078*(y+.34))*.99,y+.33),1.);
    h=joinD(h,max(disk(r,y+.323,.39,.024)-.005,p.x-.31),2.);
    h=joinD(h,max(r-.309-(y+.35)*.48,abs(y+.393)-.044),3.);
    h=joinD(h,disk(r,y+.455,.31,.019),2.);
    h=joinD(h,disk(r,y+.245,.205,.058),3.);
    h=joinD(h,disk(r,y+.142,.074,.059),2.);
    h=joinD(h,disk(r,y+1.391,.40,.102)-.009,6.);
    h=joinD(h,disk(r,y+1.274,.378,.018)-.005,2.);
    float ang=atan(p.z,p.x+1.e-8);
    // Nearest post over the closed part of each arc, including its two ends.
    float sector=max(3.,floor(abs(ang)/.39269908+.5))*.39269908;
    h=joinD(h,disk(length(p.xz-vec2(cos(sector),(ang<0.?-1.:1.)*sin(sector))*.368),y+.204,.006,.095),2.);
    h=joinD(h,max(length(vec2(r-.368,abs(y+.152)-.043))-.006,p.x-.141),2.);
    float b=max(2.,floor(abs(ang)/.78539816+.5))*.78539816;
    h=joinD(h,disk(length(p.xz-vec2(cos(b),(ang<0.?-1.:1.)*sin(b))*.223),p.y+.130,.009,.365),2.);
    h=joinD(h,disk(r,p.y+.30,.057,.11),2.);
    h=joinD(h,disk(r,p.y+.211,.082,.015),4.);
    vec3 lateral=normalize(cross(axis(),vec3(0,1,0)));
    vec2 arm=vec2(abs(dot(p,lateral))-.139,dot(p.xz,lateral.zx*vec2(1,-1)));
    h=joinD(h,disk(length(arm),p.y+.102,.017,.103),4.);
    h=joinD(h,disk(length(vec2(p.y,arm.y)),abs(dot(p,lateral))-.13,.033,.036),2.);
    h=joinD(h,disk(length(vec2(arm.y,max(arm.x,0.))),p.y+.20,.025,.012),2.);
    y=p.y-.035;
    h=joinD(h,disk(r,y-.196,.27,.016)-.004,2.);
    h=joinD(h,max((y-.346+r*.53)*.88,.21-y),3.);
    h=joinD(h,disk(r,y-.35,.044,.031),2.);
    h=joinD(h,disk(r,y-.428,.006,.067),2.);
    h=joinD(h,length(p-vec3(0,.423,0))-.024,3.);
    float s=dot(p,axis()),rad=length(p-axis()*s);
    h=joinD(h,disk(rad,s,.103,.112)-.008,2.);
    for(int i=0;i<4;i++) h=joinD(h,disk(rad,s+.094-.028*float(i),.119,.006),2.);
    h=joinD(h,disk(rad,s-.106,.117,.016),4.);
    h=joinD(h,disk(rad,s-.123,.096,.003),5.);
    return h;
}
vec3 sky(vec3 d){
    vec2 st=vec2(d.x,d.y)/max(.3,-d.z);
    vec3 q0=vec3(st*vec2(3.,18.),2.);
    q0.y+=2.2*grain(q0*.57);
    float cloud=billow(q0)+.24*billow(q0*4.);

    vec3 c=mix(vec3(.108,.153,.193),vec3(.009,.023,.055),smoothstep(-.12,.28,st.y+.15*(cloud-.5)));
    c*=.27+1.27*cloud;
    c+=vec3(.22,.09,.04)*exp(-14.*abs(st.y+.035))*cloud;

    for(int i=0;i<3;i++){
        float k=float(i);
        vec3 q=vec3(st.x*5.,k*8.,3.);
        float ridge=-.049-.019*k+.18*(billow(q)-.38)+.02*(billow(q*14.)-.5);
        if(st.y<ridge)c=vec3(.05,.086,.12)*(1.1-.37*k);
    }
    float towns=grain(vec3(st.x*17.,3.,8.));
    for(int i=0;i<3;i++){
        float x=floor(st.x*132.+float(i)*.33);
        float intensity=lattice(vec3(x,i,0))*towns;
        vec2 pt=vec2((x+.5-float(i)*.33)/132.,-.078-.007*float(i)+.009*lattice(vec3(x,1,i)));
        c+=fire*exp(-710.*length(st-pt))*smoothstep(.36,.72,intensity)*1.3;
    }
    return c;
}
float wave(vec2 p){
    float a=clockAngle();
    vec3 q=vec3(p*vec2(5.,17.),.36*sin(a));
    q.y+=.38*cos(a)+1.6*grain(q*.46);
    return grain(q)+.46*grain(q*2.72+sin(a*2.))+.21*grain(q*6.7+cos(3.*a));
}
vec3 sea(vec3 p,vec3 rd){
    vec2 q=p.xz;
    float h=wave(q);
    vec3 n=normalize(vec3(h-wave(q+vec2(.01,0)),.47,h-wave(q+vec2(0,.01))));
    vec3 refl=reflect(rd,n);
    vec2 delta=q-origin.xz;
    float r=length(delta);
    float foam=billow(vec3(q*25.,sin(clockAngle())*.38));

    vec3 c=mix(vec3(.004,.015,.022),vec3(.09,.16,.23),.58*pow(1.-clamp(dot(n,-rd),0.,1.),3.));
    c*=.37+.79*h;
    c+=ice*.12*(1.-smoothstep(3.,7.,length(q)))*pow(max(0.,dot(refl,normalize(vec3(.43,.58,-1.)))),23.);
    float wall=1.-smoothstep(.18,.42,abs(delta.x+refl.x*.6));
    c*=1.-.56*wall*smoothstep(.3,.6,delta.y);
    c+=fire*.29*wall*exp(-16.*abs(delta.x+.07+refl.x*.49))*smoothstep(.56,.8,h)*smoothstep(.4,.77,delta.y);
    c+=ice*.48*smoothstep(.49,.67,foam-.83*(r-.42))*exp(-4.*max(r-.42,0.));

    Lamp l=lighting(p);
    if(l.irradiance.b>.0001){
        float spec=pow(max(0.,dot(n,normalize(l.dir-rd))),68.);
        c+=l.irradiance*lightTransmission(p,l)*(.076*max(0.,dot(n,l.dir))*(.4+h)+.42*spec);
    }
    c*=.35+.65*smoothstep(.36,.74,length(q-origin.xz));
    return mix(c,vec3(.026,.049,.072),smoothstep(6.,18.,length(q)));
}
vec3 paint(vec3 p,float m,vec3 rd){
    vec2 k=vec2(1,-1);
    float e=.001;
    vec3 n=normalize(k.xyy*tower(p+k.xyy*e).x+k.yyx*tower(p+k.yyx*e).x+
                     k.yxy*tower(p+k.yxy*e).x+k.xxx*tower(p+k.xxx*e).x);
    vec3 key=normalize(uLightMode==2?vec3(-1,.12,.12):uLightMode==3?vec3(.4,.5,-1):vec3(.85,.62,.36));
    float diffuse=max(0.,dot(n,key)),shine=max(0.,dot(reflect(rd,n),key));
    float dirt=billow(p*vec3(35,6,35));
    vec3 base=m==1.?vec3(.32,.33,.32):m==3.?vec3(.27,.036,.014):m==4.?vec3(.44,.21,.059):vec3(.034,.052,.067);
    float y=p.y;
    if(m==1.){
        float x=atan(p.x,p.z+1.e-7);
        float dy=abs(y+1.019)-.209;
        vec2 w=vec2(abs(x+.29)*length(p.xz),abs(dy));
        if(max(w.x-.049,w.y-.083)<0.)base=vec3(.013);
        if(w.x<.038&&w.y<.071&&w.x>.004&&w.y>.005)return fire*(.9+.4*dirt);
        if(abs(y+1.019)<.095)base=vec3(.23,.031,.01);
        base*=.34+.66*smoothstep(.59,.83,-y);
        float row=(y+1.487)*13.;
        float mortar=min(abs(fract(row)-.5),2.*abs(fract(3.82*x+.5*floor(row+.5))-.5));
        base*=.72+.28*smoothstep(.0,.052,mortar+.025*(dirt-.5));
        base+=fire*.39*exp(-11.*length(w));
    }
    if(m==6.){
        base=vec3(.075,.085,.091)*(.35+grain(p*47.));

    }
    if(m==5.)return ice*2.;
    vec3 c=base*(.55+.69*dirt+.18*grain(p*230.))*(vec3(.061,.108,.18)+ice*.72*diffuse);
    c+=ice*(m==1.?.02:.52)*pow(shine,32.);
    c+=ice*.038*max(0.,dot(n,normalize(-p)))/(.06+dot(p,p));
    return c;
}
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 eye=vec3(.05,.68,4.95);
    vec3 f=normalize((uCamMode==1?origin+vec3(.43,-.21,0):vec3(.06,-.061,0))-eye);
    vec3 side=normalize(cross(f,vec3(0,1,0)));
    vec3 rd=normalize((uCamMode==1?6.1:2.66)*f+uv.x*side+uv.y*cross(side,f));
    float t=rd.y<-.001?(-1.-eye.y)/rd.y:1.e4;
    vec3 c=t<21.?sea(eye+rd*t,rd):sky(rd);
    float d=max(0.,(.48-eye.z)/rd.z);
    for(int j=0;j<150 && d<t;j++){
        vec3 p=eye+rd*d-origin;
        if(p.z<-.46)break;
        vec2 hit=tower(p);
        if(hit.x<.00045){t=d;c=paint(p,hit.y,rd);break;}
        d+=hit.x*.91;
    }
    vec2 span=volumeSpan(eye,rd);
    float lo=max(span.x,0.),hi=min(span.y,t),T=1.;
    int count=uReference!=0?144:80;
    float ds=(hi-lo)/float(count);
    vec3 sum=vec3(0);
    for(int i=0;i<count&&hi>lo&&T>.02;i++){
        vec3 p=eye+rd*(lo+(float(i)+.5)*ds);
        float dt=segmentTransmission(extinction(p),ds);
        Lamp l=lighting(p);
        vec3 src=ambient*.58;
        if(l.irradiance.b>.0001)src+=l.irradiance*phaseHG(dot(rd,l.dir),anisotropy)*lightTransmission(p,l);
        sum+=T*(1.-dt)*albedo*src;
        T*=dt;
    }
    c=c*T+sum;
    vec3 lens=origin+.124*axis()-eye;
    float dist=length(cross(lens,rd));
    c+=ice*(.37*exp(-11.*dist)+3.*exp(-28.*dist));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722))*.62);
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    fragColor=vec4(uDebug==1?vec3(T):pow(clamp(c,0.,1.),vec3(1./2.2)),1.);
}
