#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-minerals-lib-03-splitting-mica-sheets
// Splitting mica sheets
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
out vec4 fragColor;

const float TAU = 6.28318530718;
mat2 rot(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }
// randCell uses the two multiply/xorshift rounds of Austin Appleby’s public-domain
// fmix32 from MurmurHash3: https://github.com/aappleby/smhasher/blob/master/src/MurmurHash3.cpp
float randCell(vec2 id) {
    uvec2 k=uvec2(ivec2(floor(id)));
    uint b=(k.x*1664525u+1013904223u) ^ (k.y*747796405u);
    b=(b^(b>>16u))*2246822519u;
    b=(b^(b>>13u))*3266489917u;
    return float(b>>8u)*(1./16777216.);
}
float field(vec2 p) {
    vec2 k=floor(p), s=fract(p);
    s=s*s*(3.-2.*s);
    return mix(mix(randCell(k),randCell(k+vec2(1,0)),s.x),
               mix(randCell(k+vec2(0,1)),randCell(k+1.),s.x),s.y);
}
float stone(vec2 p) {
    mat2 octave=mat2(1.82,1.07,-1.07,1.82);
    float v=.55*field(p);
    p=octave*p+8.3; v+=.26*field(p);
    p=octave*p+5.7; v+=.13*field(p);
    return v+.06*field(octave*p);
}
uniform int uCamMode,uLightMode;
float px,liftAmount;
float sq(float a){return a*a;}
float mask(float d,float w){return 1.-smoothstep(-w,w,d);}
// Broken pseudohexagonal book with shared fractures and packet-specific losses.
float facet(vec2 p);
float outline(vec2 p,float k){
    vec2 q=p+vec2(.024,.032)*(field(vec2(k,8.))-.5);
    float a=max(abs(q.y+.038*q.x)-.555,abs(q.x+.07*q.y)-1.01);
    a=max(a,max(abs(q.x+.73*q.y)-1.125,abs(q.x-.51*q.y)-1.124));
    a=max(a,-q.x+.97*q.y-1.18);
    a=max(a,min(q.x-.87+.51*q.y,q.x-1.08-1.75*q.y));
    a=max(a,min(-q.y-.477-.38*q.x,-q.y-.692+.71*q.x));
    return a+.044*(stone(p*8.)-.5)+.017*(stone(p*34.+k)-.5)+.046*(facet(p*5.+k)-.5);
}
// Linear interpolation across triangles gives planar fracture facets.
float facet(vec2 p){
    p.x+=p.y*.49;
    vec2 i=floor(p),f=fract(p);
    float h=1.-f.x-f.y;
    return h>0.? h*randCell(i)+f.x*randCell(i+vec2(1,0))+f.y*randCell(i+vec2(0,1)):
       -h*randCell(i+1.)+(1.-f.y)*randCell(i+vec2(1,0))+(1.-f.x)*randCell(i+vec2(0,1));
}
vec3 plate(vec3 under,vec2 uv,float angle,float d,float k,float gap,bool leaf){
    vec2 p=uv+vec2(.13,.47)*k;
    float grit=stone(p*108.)-.5;
    vec2 v=rot(.21)*p;
    float vein=facet(v*vec2(3.,8.)+.035*grit)+.17*facet(v*26.)+.026*grit;
    float zone=facet(rot(-.72)*p*4.)+.16*facet(p*14.)+.012*grit;
    float stepA=smoothstep(.56,.574,vein),stepB=smoothstep(.68,.69,zone);
    float crack=exp(-abs(vein-.566)*175.)+.7*exp(-abs(zone-.685)*220.);
    float haze=stone(v*vec2(6.,23.));
    float tilt=.042*(haze-.5)+.056*stepA-.044*stepB+.01*grit;
    vec3 n=normalize(vec3(-sin(angle+tilt),.028*(zone-.5),cos(angle+tilt)));
    vec3 eye=vec3(0,-.8660254,.5);
    vec3 r=reflect(-eye,n);
    float fres=.047+.953*pow(max(0.,1.-dot(n,eye)),5.);
    float s=r.x+.54*uv.x-.28*uv.y+.14*r.z;
    s+=uLightMode==2?.4:uLightMode==3?-.29:0.;
    float soft=exp(-sq((s+.355)/.083));
    float strip=exp(-sq((s-.19)/.039));
    vec3 sky=vec3(.047,.068,.088)+vec3(1.36,1.57,1.79)*soft+vec3(1.5,1.37,1.14)*strip
       +vec3(.38,.29,.18)*smoothstep(.18,.43,-r.z);
    float rim=exp(-abs(d)*170.);
    float film=stepB*smoothstep(.46,.78,haze);
    vec3 tint=1.+film*.42*cos(vec3(0.,2.,4.)+zone*26.+vein*4.);
    float stain=smoothstep(.68,.9,stone(p*17.)+.19*stepB+.13*grit);
    vec3 base=vec3(.112,.072,.033)*(.19+.65*haze+.32*stepA)*(1.-.69*stain);
    vec3 transmitted=under*exp(-vec3(.048,.082,.14)/max(.27,dot(n,eye)));
    vec3 c=leaf?transmitted*(1.-fres)+base*.041:base;
    float freeSurface=smoothstep(0.,.065,gap);
    if(leaf)c+=freeSurface*vec3(.021,.027,.029)*(.36+.64*zone);
    c+=sky*(fres+.024*stepA+.043*stepB)*tint;
    // Entrained oxide grains collect in thin discontinuous seams.
    float grains=field(v*vec2(147.,229.));
    float flecks=smoothstep(.74,.97,grains+.23*stain+.15*grit);
    float seam=abs(facet(v*vec2(2.,29.))+.23*zone-.57);
    float lines=.39*exp(-36.*seam)*smoothstep(.46,.75,haze);
    c*=1.+.16*grit-.57*flecks*stain;
    c+=vec3(.55,.42,.23)*(.32*lines+.066*flecks*stepB*smoothstep(.38,.71,haze));
    // Occlusion of the book under the lifting fan.
    float exposure=smoothstep(-.46,.87,uv.x)*liftAmount;
    c*=leaf?1.:.44+.34*exposure+.29*smoothstep(.25,.56,abs(uv.y));


    c+=vec3(.69,.55,.33)*(crack*(.024+.16*haze)+rim*(.18+.42*zone));
    return c;
}
vec3 study(vec2 screen,float lift){
    vec2 q=rot(.18)*screen+vec2(0,.222);
    vec2 ground=q*vec2(1,2);
    float dist=outline(ground,0.);
    float shadowD=outline(ground+vec2(-.08,.19)*(uLightMode==2?1.8:1.),0.);
    float light=.39+.61*exp(-dot(ground+.55,ground+.55)*.47);
    vec3 c=vec3(.043,.054,.064)*light*(.76+.35*stone(ground*7.)+.17*field(ground*280.));
    c*=1.-.71*mask(shadowD,.22);
    float penumbra=smoothstep(-.45,1.,ground.x)*lift;
    c*=1.-.30*mask(shadowD-.31*penumbra,.18+.38*penumbra);

    c*=1.-.84*mask(dist-.02,.085);
    if(abs(q.x)>1.09||q.y<-.35)return c;
    float z=0.;
    for(int i=0;i<27;i++){
        float k=float(i),seed=randCell(vec2(k,5.));
        bool leaf=i>=24;
        float thick=leaf?.003:.003+.009*seed;
        z+=thick;
        float x=q.x,h=0.,a=0.;
        if(leaf){
            float curve=(i==24?.235:i==25?.505:.83)*lift;
            float sn=max(x+.49,0.)*curve;
            if(sn>=.9999)continue;
            a=asin(sn);
            x=min(x,-.49)+a/curve;
            h=(1.-cos(a))/curve;
        }
        vec2 p=vec2(x,2.*(q.y-.8660254*(z+h)));
        if(abs(p.y)>.68||abs(x)>1.09)continue;
        float packet=leaf?k:floor(k*.29);
        float d=outline(p,packet)+.011*(seed-.5);
        float w=px*(1.22+.8*tan(a));
        float side=mask(d-thick*1.73,w);
        if(side<.001)continue;
        float glint=field(vec2(x*47.,k));
        vec3 edge=vec3(.10,.069,.035)*(.09+.86*seed)*(.3+1.4*glint);
        c=mix(c,edge,max(0.,side-mask(d,w)));
        if(d<w){
            vec3 b=plate(c,p,a,d,packet,h,leaf);
            c=mix(c,b,mask(d,w));
        }
    }
    return c;
}
// ACES approximation by Krzysztof Narkowicz.
void main(){
    px=(uCamMode==1?.90:1.98)/min(uResolution.x,uResolution.y);
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
    if(uCamMode==1)p+=vec2(.52,.27);
    float lift=.71-.31*cos(TAU*fract(uTime/3.))+.06*clamp(uOpen,-1.,1.);
    liftAmount=lift;
    vec2 j=px*vec2(.26,-.19);
    vec3 c=.5*(study(p+j,lift)+study(p-j,lift));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
