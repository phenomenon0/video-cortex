#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ice-lib-09-refrozen-granular-crust
// Melt–freeze crust | fractured edge of a thin glaze on a granular snow bank.
// uResolution: viewport in pixels. Three-second raking light inspection.
precision highp float;
precision highp int;
uniform float uTime;
uniform int uCamMode, uLightMode;
uniform vec2 uResolution;
out vec4 fragColor;

const float PI=3.14159265;
const float TAU=6.28318531;
float sat(float x){return clamp(x,0.,1.);}
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fbm(vec2 p){
    mat2 turn=mat2(.8,.6,-.6,.8);
    return .55*noise2(p)+.27*noise2(turn*p*2.13+5.)
         +.13*noise2(p*4.57-9.)+.05*noise2(turn*p*9.12);
}
// Coordinates in the snow bed, Z up. The break has long angular steps
// with much smaller chips, continuous across grain boundaries.
float ridge(float x){
    float i=floor(x);
    return mix(hash(vec2(i,17)),hash(vec2(i+1.,17)),fract(x))-.5;
}
float edge(float x){
    return -.14+.27*x+.41*ridge(x*2.7)+.17*ridge(x*6.5)+.059*ridge(x*17.)+.021*ridge(x*48.)+.007*ridge(x*120.);
}
vec3 random3(vec2 p){
    vec3 q=fract(p.xyx*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.xxy+q.yzz)*q.zyx);
}
float grains(vec2 p){
    vec2 c=floor(p),f=p-c;
    float v=0.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 k=vec2(i,j);
        vec3 r=random3(c+k);
        vec2 d=k+.06+.88*r.xy-f;
        v=max(v,.25+.75*r.z-2.55*dot(d,d));
    }
    return v;
}
const mat2 rot=mat2(.8,.6,-.6,.8);
vec3 bed(vec2 p){
    float e=p.y-edge(p.x);
    float base=.162*(fbm(rot*p*2.6)-.5)+.024*(noise2(p*13.)-.5);
    float wet=smoothstep(.27,.69,fbm(p*4.+14.));
    float coarse=grains(rot*p*15.+.27*vec2(noise2(p*29.),noise2(p*25.+6.)));
    float fine=grains(p*38.);
    float layer=base+.115+.012*wet+(.022-.018*wet)*coarse+.004*fine+.003*noise2(81.*p);
    float face=layer+min(0.,e*3.3+.009*(noise2(p*94.)-.5));
    float snow=base+.012*coarse+.006*fine+.069*(fbm(p*5.)-.5)+.0035*noise2(p*103.)+.093*exp(-abs(e+.085)*9.)*noise2(p*8.);
    return vec3(max(face,snow),face-snow,layer);
}
vec3 lightDir;
const vec2 drift=vec2(0.,1.34);
vec3 shade(vec2 uv){
    float hi=.35,lo=hi;
    for(int i=0;i<105;i++){
        float gap=lo-bed(uv-drift*lo).x;
        if(gap<0.)break;
        hi=lo;
        lo-=clamp(.35*gap,.0014,.012);
    }
    for(int i=0;i<9;i++){
        float mid=.5*(lo+hi);
        if(mid>bed(uv-mid*drift).x)hi=mid;else lo=mid;
    }
    vec2 p=uv-drift*lo;
    vec3 b=bed(p);
    float ice=smoothstep(.0,.006,b.y);
    float depth=max(0.,b.z-b.x);
    float wall=ice*smoothstep(.0,.002,depth);
    vec2 s=vec2(.002,0);
    vec3 n=normalize(vec3(bed(p-s).x-bed(p+s).x,bed(p-s.yx).x-bed(p+s.yx).x,.004));
    vec2 q=vec2(p.x,b.x+.17*p.x);
    float bubbles=grains(q*vec2(188.,157.))*smoothstep(.29,.6,fbm(q*24.));
    // Hairline splits taper inland from the free edge, one with a fork.
    float y=p.y;
    float split=p.x-.37+.56*y-.13*ridge(7.*y)-.034*ridge(27.*y)-.009*ridge(93.*y);
    float fork=split-1.27*(y-.137)+.04*(ridge(y*19.)-ridge(.137*19.));
    float fissure=min(abs(split)+max(0.,y-.57),abs(fork)+max(0.,abs(y-.245)-.108));
    float crack=exp(-fissure*285.)*(1.-smoothstep(.28,.58,y))*ice*(1.-wall);
    float glint=exp(-abs(fissure-.004)*490.)*ice*(1.-wall)*(1.-smoothstep(.2,.57,y));
    float track=depth-.024-.013*(noise2(p*31.)-.5);
    float trapped=exp(-abs(track)*173.)*(.28+.72*bubbles);
    vec2 site=wall>.5?q:p;
    float frost=fbm(site*90.);
    float wet=smoothstep(.27,.69,fbm(p*4.+14.));
    vec2 micro=vec2(noise2(site*286.),noise2(site*306.+31.))-.5;
    n=normalize(n+mix(vec3(micro,0),vec3(micro.x,0,micro.y),wall)*mix(.52,.09+.25*(1.-wet)+.3*wall,ice));
    float vis=1.,d=.009;
    for(int i=0;i<25;i++){
        float gap=b.x+lightDir.z*d-bed(p+d*lightDir.xy).x;
        vis=min(vis,smoothstep(-.23,.18,(gap+.003)/d));
        d*=1.21;
    }
    float valley=exp(-abs(p.y-edge(p.x))*10.)*(1.-ice);
    float pore=grains(site*138.);
    float cloudy=smoothstep(.34,.8,frost+.26*pore);
    vec3 snow=vec3(.89,.95,1.);
    vec3 rind=mix(vec3(.55,.66,.75),vec3(.12,.236,.29),wet);
    vec3 band=mix(vec3(.034,.119,.16),vec3(.43,.62,.68),.22*cloudy+.51*trapped+.46*smoothstep(.54,.89,bubbles));
    vec3 albedo=mix(snow,mix(rind,band,wall),ice);
    float key=sat(dot(lightDir,n));
    float scatter=mix(.2,.37,ice);
    float horizon=exp(-depth*28.)*wall;
    float recess=exp(-abs(b.y)*48.);
    vec3 ambient=vec3(.085,.169,.28)*(.8+.2*n.z)*(1.-.63*valley);
    vec3 sun=vec3(.95,.78,.58);
    vec3 c=albedo*(ambient+sun*mix(key*vis,lightDir.z*(.24+.76*vis),scatter));
    c*=.56+.66*frost+.26*pore;
    c+=vec3(.104,.186,.23)*(horizon+.53*exp(-depth*145.)*ice*(1.-wall))*(.21+.96*frost)*(.76+.29*n.x);
    c+=vec3(.017,.039,.054)*wall*(.3+cloudy);
    c*=1.-.49*recess;
    c*=1.-.81*crack;
    c+=vec3(.32,.47,.55)*glint*(.2+key);
    vec3 eye=normalize(vec3(-drift,1));
    float h=sat(dot(n,normalize(eye+lightDir)));
    c+=sun*vis*(pow(h,32.)*.105+pow(h,235.)*(.48+2.45*ice));
    c+=ice*vec3(.3,.53,.8)*pow(1.-sat(dot(n,eye)),4.);
    // Filmic curve by Krzysztof Narkowicz.
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
}
void main(){
    float phase=TAU*fract(uTime/3.);
    float angle=1.33+.94*cos(phase);
    float height=.49+.15*sin(phase);
    if(uLightMode==2)height=.18;
    if(uLightMode==3)angle=1.53+.24*cos(phase);
    lightDir=normalize(vec3(-cos(angle),sin(angle),height));
    float px=(uCamMode==1?.82:2.)/uResolution.y;
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)*px;
    uv.y=uv.y*1.67+.024;
    vec2 offset=px*vec2(.24,.34);
    vec3 c=.5*(shade(uv-offset)+shade(uv+offset));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
