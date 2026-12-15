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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-08-dust-devil
// Dust Devil
const float anisotropy = 0.35;
const vec3 albedo = vec3(0.89, 0.59, 0.32), ambient = vec3(0.16, 0.105, 0.065);
const vec3 skyLow = vec3(0.0768, 0.0504, 0.0312), skyHigh = vec3(0.128, 0.084, 0.052);
uniform int uCamMode, uLightMode;
const float TAU=6.283185307;
float cycle(){return fract(uTime/3.);}
mat2 spin(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
vec3 domainExtent(){return vec3(2.5,1.68,2.2);}
vec2 drift(float y,float t){
    return vec2(-.09+.18*sin(y*2.5)-.078*y*y,.08*y)
         + (.035+.027*y)*vec2(sin(t-4.*y),cos(t-3.*y));
}
// Back-trace two overlapping cohorts, each replaced only at zero weight.
float plume(vec3 p,float age){
    p.y-=age*3.2;
    vec3 w=vec3(grain(p),grain(p+7.2),grain(p-5.6))-.5;
    p+=.66*w;
    return .48*grain(p*1.7)+.28*grain(p.zxy*3.7)+.16*grain(p*8.3)+.08*grain(p*18.4);
}
float dust(vec3 p,bool coarse){
    float y=p.y+1., t=TAU*cycle();
    vec2 q=p.xz-drift(y,t);
    float r=length(q);
    float radius=.086+.037*y+.047*y*y+.09*exp(-9.*y);
    float width=.041+.04*y+.032*y*y;
    if(r>radius+5.*width && (y>.72 || r>1.42))return 0.;
    vec2 s=spin(-t+1.35*y-1.28*r)*q;
    vec3 v=vec3(s.x,y*.73,s.y)*5.2;
    float f=cycle(), a=fract(f+.5);
    float n=coarse ? billow(v) : mix(plume(v,f),plume(v,a),.5+.5*cos(t));
    float k=grain(v*.83+1.7)-.5;
    float layer=(r-radius)/width-1.6*k-2.3*(n-.5);
    float top=1.-smoothstep(1.22,2.27,y-.32*k-.32*(n-.5));
    float body=(gaussianProfile(layer)+.24*gaussianProfile(layer*.52))*
        (8.6/(1.+1.4*y))*top;
    float skirt=4.3*exp(-r*r*3.4-y*(4.+r*6.))*smoothstep(.04,.24,r);
    float shred=coarse?0.:billow(v*vec3(5.,2.2,5.))-.5;
    float cloud=max(.04,.79+5.1*(n-.5)+1.45*k+1.75*shred);
    body*=1.-smoothstep(3.1,5.,(r-radius)/width);
    skirt*=(1.-smoothstep(.42,.72,y))*(1.-smoothstep(1.,1.42,r));
    return (body+skirt)*cloud*cloud;
}
float density(vec3 p){return dust(p,false);}
Lamp lighting(vec3 p){
    if(uLightMode==3)return distant(vec3(-.16,.23,-1.),vec3(10.,7.,4.4));
    if(uLightMode==2)return distant(vec3(.94,.13,-.3),vec3(22.,13.,7.));
    return distant(vec3(-.74,.44,-.74),vec3(11.,7.65,5.2));
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-render
out vec4 fragColor;
float extinction(vec3 p){return density(p)*envelope(p);}
float marchLight(vec3 p,Lamp lamp,int count){
    float end=min(lamp.reach,volumeSpan(p,lamp.dir).y);
    if(end<=0.)return 1.;
    float ds=end/float(count),tau=0.;
    for(int j=0;j<count;j++){
        vec3 q=p+lamp.dir*((float(j)+.5)*ds);
        tau+=dust(q,false)*envelope(q)*ds;
    }
    return exp(-tau);
}
float lightTransmission(vec3 p,Lamp lamp){
    return marchLight(p,lamp,uReference!=0?32:16);
}
float strata(vec2 p){
    float h=0.,w=.5;
    for(int i=0;i<7;i++){
        h+=w*grain(vec3(p,2.3));
        p=spin(.61)*p*2.07+3.8;
        w*=.53;
    }
    return h;
}
float relief(float x,float z){
    vec2 p=vec2(5.*x,3.3*z+7.);
    return (.216-.086*z)*strata(p)-.058*z-.085*smoothstep(.74,1.,z);
}
vec3 vista(vec3 d,Lamp sun){
    float h=max(d.y,0.), x=d.x/(-d.z);
    float glare=pow(max(dot(d,sun.dir),0.),8.);
    vec3 c=mix(vec3(.85,.69,.49),vec3(.056,.19,.36),1.-exp(-5.5*h));
    c+=glare*vec3(.63,.42,.22);
    float cirrus=strata(vec2(x*3.,h*17.));
    c+=smoothstep(.57,.86,cirrus)*.16;
    if(d.y<.21){
        float nearZ=1.,farZ=0.;
        for(int j=1;j<=54;j++){
            float z=1.-float(j)/54.;
            if(relief(x,z)>d.y){
                farZ=z;
                for(int k=0;k<8;k++){
                    float m=.5*(farZ+nearZ);
                    if(relief(x,m)>d.y)farZ=m;
                    else nearZ=m;
                }
                float dx=relief(x+.001,nearZ)-relief(x-.001,nearZ);
                float dz=relief(x,nearZ+.001)-relief(x,nearZ-.001);
                vec3 norm=normalize(vec3(-dx,.0017,-dz));
                float light=max(0.,dot(norm,sun.dir));
                float shelter=1.;
                for(int k=1;k<=5;k++){
                    float r=.003*float(k*k);
                    float excess=relief(x+r*sun.dir.x,nearZ+r*sun.dir.z)-d.y-r*sun.dir.y;
                    shelter*=1.-.8*smoothstep(0.,.006,excess);
                }
                vec3 stone=vec3(.041,.039,.056)+vec3(.28,.132,.058)*light*shelter;
                vec3 haze=vec3(.47,.41,.415)+glare*.28;
                c=mix(stone,haze,.12+.73*(1.-nearZ)*(1.-nearZ));
                float mist=.037+.033*strata(vec2(x*7.,d.y*40.));
                c=mix(vec3(.39,.24,.145),c,smoothstep(-.026,mist,d.y));
                break;
            }
            nearZ=z;
        }
    }
    return c;
}
float grit(vec2 p){
    return .68*grain(vec3(p*23.,1.))+.32*grain(vec3(p*85.,7.));
}
// Nearest two drying centres delimit fissures in the silt.
float crust(vec2 q){
    q+=.34*vec2(grain(vec3(q*1.4,0.)),grain(vec3(q*1.4,5.)));
    vec2 b=floor(q);
    float a=9.,c=9.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 k=b+vec2(i,j);
        vec2 d=k+.08+.84*vec2(lattice(vec3(k,0)),lattice(vec3(k,2)))-q;
        float r=dot(d,d);
        c=min(c,max(r,a));a=min(a,r);
    }
    return sqrt(c)-sqrt(a);
}
vec3 playa(vec3 p,Lamp sun,float dist){
    vec2 path=volumeSpan(p,sun.dir);
    float enter=max(0.,path.x),sh=1.;
    if(path.y>enter)sh=marchLight(p+sun.dir*(enter+.0001),Lamp(sun.dir,path.y-enter,sun.irradiance),32);
    vec2 q=p.xz;
    float g=grit(q);
    float edge=crust(q*6.8);
    float wash=strata(q*vec2(1.2,3.6));
    float fissure=(1.-smoothstep(.0,.055,edge))*smoothstep(.32,.62,wash);
    vec3 n=normalize(vec3(g-grit(q+vec2(.009,0)),1.95,g-grit(q+vec2(0,.009))));
    vec3 soil=mix(vec3(.125,.046,.021),vec3(.54,.31,.16),smoothstep(.16,.88,wash));
    vec3 c=soil*(.64+.65*g-.51*fissure)*(.24+max(0.,dot(n,sun.dir))*sh*sun.irradiance*.15);
    c=mix(c,vec3(.39,.24,.145),smoothstep(3.5,18.,dist));
    return c;
}
// Narkowicz ACES fit, see THIRD_PARTY_NOTICES.md
vec3 film(vec3 x){return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));}
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    bool macro=uCamMode==1;
    vec3 eye=macro?vec3(-1.04,-.56,2.25):vec3(.15,-.36,4.);
    vec3 f=normalize((macro?vec3(.04,-.55,0.):vec3(-.095,.22,0.))-eye);
    vec3 right=normalize(cross(f,vec3(0,1,0)));
    vec3 rd=normalize((macro?4.1:2.48)*f+uv.x*right+uv.y*cross(right,f));
    vec2 span=volumeSpan(eye,rd);
    float floorT=rd.y<-.0001?(-1.-eye.y)/rd.y:1.e4;
    Lamp sun=lighting(eye);
    vec3 bg=vista(rd,sun);
    if(floorT<60.)bg=mix(playa(eye+floorT*rd,sun,floorT),bg,smoothstep(13.,60.,floorT));
    float lo=max(0.,span.x),hi=min(floorT,span.y),T=1.;
    vec3 scatter=vec3(0.);
    int count=uReference!=0?240:164;
    float offset=.5+.19*(lattice(vec3(gl_FragCoord.xy,1.))-.5);
    float ds=(hi-lo)/float(count);
    vec3 beam=sun.irradiance*phaseHG(dot(rd,sun.dir),anisotropy);
    for(int i=0;i<count;i++){
        if(ds<=0. || T<.02)break;
        vec3 p=eye+rd*(lo+(float(i)+offset)*ds);
        float sigma=extinction(p);
        if(sigma<.00001)continue;
        float st=segmentTransmission(sigma,ds);
        float sky=marchLight(p,distant(vec3(-.23,.94,.27),vec3(1.)),uReference!=0?16:6);
        vec3 source=vec3(.118,.148,.194)*(.45+.55*sky)+beam*lightTransmission(p,sun);
        scatter+=T*(1.-st)*albedo*source;
        T*=st;
    }
    vec3 color=film(scatter+T*bg);
    if(uLightMode==1)color=vec3(dot(color,vec3(.2126,.7152,.0722)));
    fragColor=vec4(uDebug==1?vec3(T):color,1.);
}
