#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-minerals-lib-01-agate-slice-with-bands-growing-inward-from-a-cavity
// Agate slice with bands growing inward from a cavity
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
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
uniform int uLightMode, uCamMode;
uniform float uOpen;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float sat(float x){return clamp(x,0.,1.);}
float px;
vec2 lamp, slant;
vec3 lightDir;
// Arrival time of silica from wall segments and projecting host rock.
float joinWall(float a,float b,float width){
    float k=max(width-abs(a-b),0.);
    return min(a,b)-.25*k*k/width;
}
float front(vec2 q){
    vec2 p=q+vec2(stone(q*2.6),stone(q*2.7+18.4))*.185-.0925;
    p.y+=.11*p.x*p.x-.043;
    float f=.982-length(p*vec2(.824,1.032));
    f=joinWall(f,.841-dot(p,vec2(.26,.97)),.08);
    f=joinWall(f,.85-dot(p,vec2(-.55,-.84)),.18);
    f=joinWall(f,.858-dot(p,vec2(-.57,.82)),.14);
    f=joinWall(f,length(p-vec2(-.77,.966))-.375,.085);
    f=joinWall(f,length(p-vec2(.53,-1.18))-.437,.16);
    f=joinWall(f,length(p-vec2(1.47,.24))-.44,.21);
    f=joinWall(f,length(p-vec2(-1.39,-.15))-.337,.22);
    return f;
}
float deposit(vec2 q){
    float f=front(q);
    return f+(.058-.039*smoothstep(.02,.4,f))*(stone(q*17.)-.5)
           +.006*(stone(q*72.)-.5);
}
float strata(float d,float rate,float seed){return field(vec2(d*rate,seed));}
vec3 silica(float d,vec2 q,float cloud){
    // Later episodes pinch out against the silica dome on the left.
    float swell=bell(length((q+vec2(.6,.06))*vec2(3.,1.9)));
    d+=.095*swell*bell((d-.31)*6.)+.028*(stone(q*5.)-.5);
    float vein=stone(q*43.);
    float t=d+.035*(cloud-.5)+.009*(vein-.5);
    float red=smoothstep(.27,.72,strata(t,14.,24.)+.17*(cloud-.5));
    float milk=strata(d,47.,11.);
    float clear=strata(t,23.,3.);
    vec3 c=mix(vec3(.021,.029,.041),vec3(.236,.047,.013),red);
    c*=.12+1.43*clear;
    c+=vec3(.174,.058,.013)*red*milk*milk;
    float silk=strata(d,154.,8.);
    float lamina=smoothstep(.54,.97,silk)*(.18+.82*milk);
    lamina+=smoothstep(.64,.88,milk)*.57;
    lamina+=.28*smoothstep(.69,.92,strata(d,298.,6.))*sat(1.3-225.*px);
    c=mix(c,vec3(.91,.78,.6),sat(lamina)*(.56+.55*cloud));
    float micro=strata(d,386.,42.);
    float inclusions=stone(q*161.);
    float plume=smoothstep(.44,.79,vein*.48+cloud*.35+inclusions*.17);
    c*=.21+.93*cloud+.43*vein+.18*(micro-.5);
    c+=vec3(.13,.093,.054)*plume*(.4+milk)*(.22+inclusions);
    c+=vec3(.018,.016,.017)*strata(d+.009,77.,11.)*(1.-red);
    c*=1.-.68*smoothstep(.65,.83,inclusions*.52+vein*.48);
    return c;
}
// Overlapping quartz terminations. Each winning plane supplies its own normal.
vec3 druse(vec2 p,float f,float cloud){
    float peak=-10.,id=0.,lit=0.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 k=floor(p)+vec2(i,j);
        float a=randCell(k);
        vec2 v=p-k-.1-.8*vec2(a,randCell(k+35.));
        float angle=TAU*randCell(k+4.);
        float sector=floor((atan(v.y,v.x+1.e-7)-angle)*6./TAU+.5);
        float b=angle+sector*TAU/6.;
        vec2 n=vec2(cos(b),sin(b));
        float z=.69*randCell(k+62.)-dot(v,n);
        if(z>peak){
            peak=z;id=a;
            vec3 norm=normalize(vec3(n,.59+1.84*a));
            lit=.35*max(0.,dot(norm,lightDir))+2.65*pow(max(0.,dot(norm,normalize(lightDir+vec3(0,-.55,.84)))),32.);
        }
    }
    return mix(vec3(.56,.37,.24),vec3(.82,.89,.98),cloud)*(.46+.54*id)*(.23+lit)*(.64+.83*cloud)*(.71+.72*peak);
}
vec3 geology(vec2 p){
    vec2 q=rot(-.29)*(p-vec2(.02,.074))/vec2(1.,.84);
    float f=deposit(q), g=stone(q*114.), cloud=stone(q*9.);
    float outer=f+.026*(g-.5);
    float inner=.601-f+.044*(stone(q*25.)-.5)+.012*(g-.5);
    float d=min(outer,inner);
    if(d>=0.){
        vec3 c=silica(f,q,cloud);
        vec3 bark=mix(vec3(.028,.013,.006),vec3(.46,.252,.106),g*g);
        float rind=1.-smoothstep(.044,.056,outer+.095*(cloud-.5)+.043*(g-.5));
        c=mix(c,bark*(.26+1.35*stone(q*39.)),rind);
        float transmission=uLightMode==3?2.8:.83;
        float diffuse=transmission*(.44+.87*bell(length(p-lamp)*.78));
        c*=diffuse;
        float line=dot(p-lamp,vec2(.83,.56));
        float shine=(.066*bell(line*3.)+.069*smoothstep(.12,.145,line)*(1.-smoothstep(.15,.32,line)))*bell(length(p-lamp)*.94);
        c+=vec3(.82,.923,1.)*shine*(.84+.28*g)*(1.-rind*.92);
        c+=.18*bell(d*210.)*g;
        float quartz=smoothstep(.465,.56,f+.075*(cloud-.5)+.027*(g-.5));
        vec3 crystal=druse(q*52.,f,cloud);
        crystal=mix(crystal,druse(q*113.,f,g),.36);
        crystal+=vec3(.21,.18,.14)*smoothstep(.51,.64,f)*cloud;
        return mix(c,crystal*(.5+smoothstep(.0,.07,inner)),quartz);
    }
    bool hole=inner<0.;
    float h=0.;
    if((hole&&inner>-.26)||(!hole&&outer>-.27)){
        for(int i=1;i<=80;i++){
            h=float(i)/80.;
            vec2 w=q+slant*h;
            // The rough fracture changes through the thickness. Fine serrations
            // on the sawn lip do not extrude into matching vertical fins.
            float m=deposit(w);
            float relief=mix(stone(w*114.),g,smoothstep(.0,.1,h));
            if(hole?m<.601+.044*(stone(w*25.+h*.43)-.5)+.012*(relief-.5):m+.026*(relief-.5)>0.){
                if(hole)return druse(q*62.,m,cloud)*(.84-.78*h)+.034*g*(1.-h);
                vec2 rockUV=rot(.68)*q*vec2(47.,73.); float grit=stone(rockUV);
                float rock=stone(q*19.)*.5+.5*grit;
                vec2 grad=vec2(stone(rockUV+vec2(.2,0)),stone(rockUV+vec2(0,.2)))-grit;
                float key=max(0.,dot(normalize(vec3(grad*4.,.46)),lightDir));
                return mix(vec3(.019,.009,.006),vec3(.27,.14,.065),rock*rock)*(.37+key*1.03)*(.55+g)*(.47+.86*cloud)*(1.-.86*h);
            }
        }
    }
    vec2 foot=q+slant;
    float dist=front(foot);if(hole)dist=.60-dist;
    float shadow=front(foot+rot(-.29)*lamp*.18);if(hole)shadow=.60-shadow;
    float shade=(.11+.89*smoothstep(-.04,.18,-dist))*(.29+.71*smoothstep(-.13,.15,-shadow));
    return vec3(.038,.044,.048)*(.46+.72*bell(length(p-lamp)*.74))*(.65+.45*cloud+.25*g)*shade;
}
// ACES fit by Krzysztof Narkowicz
vec3 film(vec3 c){
    c=max(c,vec3(.002));
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
}
void main(){
    float a=TAU*fract(uTime/3.);
    lamp=vec2(.95*cos(a),.48+.49*sin(a));
    lightDir=normalize(vec3(lamp,uLightMode==2?.29:.75));
    slant=rot(-.29)*vec2(0,.136)/vec2(1.,.84);
    px=max(2.72/uResolution.x,2.04/uResolution.y);
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
    if(uCamMode==1){p=p*.4+vec2(-.34,.2);px*=.4;}
    vec2 o=px*vec2(.27,-.19);
    vec3 radiance=.5*(geology(p+o)+geology(p-o));
    if(any(isnan(radiance))||any(isinf(radiance))){fragColor=vec4(1,0,1,1);return;}
    vec3 c=film(radiance);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
