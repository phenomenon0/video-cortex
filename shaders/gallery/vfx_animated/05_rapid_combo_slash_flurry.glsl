#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;
float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}
vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}
float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}
float fbm3(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 3; i++) {
        v += a * vnoise(p);
        p = rot * p * 2.05 + vec2(13.7, 29.3);
        a *= 0.5;
    }
    return v;
}
vec3 acesFilm(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
// Rapid combo slash flurry | original study f3d2025, vfx_animated/05.
// David Hoskins hashes and Krzysztof Narkowicz filmic curve retained.
// See credit.md and THIRD_PARTY_NOTICES.md in glsl-studies.
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
mat2 spin(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float px;
struct Cut {float angle,span,bend; vec3 hue,fire;};
Cut score(int i){
    if(i==0)return Cut(3.39,1.10,-.36,vec3(1,.044,.012),vec3(.49,.002,.026));
    if(i==1)return Cut(2.51,.96,-.16,vec3(1,.042,.31),vec3(.38,.004,.29));
    if(i==2)return Cut(.49,1.13,.215,vec3(.013,.66,1),vec3(.003,.084,.75));
    if(i==3)return Cut(3.04,1.16,.405,vec3(1,.45,.028),vec3(.91,.067,.005));
    return Cut(-.72,.97,.145,vec3(.04,.36,1),vec3(.093,.016,.68));
}
// Project a bowed sweep onto its tangent and signed cross section.
// Arrival time is inverted analytically so old marks stay where deposited.
vec3 stroke(vec2 p,Cut s,float age,float seed,bool mirror){
    vec2 q=spin(-s.angle)*p;
    float x=q.x/s.span;
    float y=(q.y-s.bend*x*x)*sign(s.bend);
    float grad=2.*s.bend*x/s.span;
    y*=inversesqrt(1.+grad*grad);
    float arrival=.32+.24*x+.08*x*x*x;
    float dt=age-arrival;
    float gate=smoothstep(.0,.024,age)*smoothstep(-.01,.014,dt)*(1.-smoothstep(.74,1.65,dt))
               *(1.-smoothstep(.77,1.,abs(x)));
    // Soft forward spill extends beyond the tapered luminous filament.
    float lead=bell(dt/.048)*bell(y/.075)*smoothstep(.0,.09,age)
               *(1.-smoothstep(.79,1.,abs(x)));
    vec3 glow=s.hue*lead*(mirror?.06:.29)*(uLightMode==1?0.:1.);
    if(gate<=0. || abs(y)>.54)return glow;
    float decay=exp(-1.42*dt);
    float w=(.017+.212*smoothstep(0.,.24,dt))*(1.-x*x)*(.66+.34*decay);
    float roll=fbm3(vec2(7.*x-dt,seed+14.*y))-.47;
    y+=roll*.052*smoothstep(.06,.65,dt)*smoothstep(.0,.32,abs(y)/max(w,.018));
    float v=y/max(.023,w);
    float u=seed+4.*x-1.65*dt;
    float eddy=fbm3(vec2(u,3.*v+seed))-.47;
    float cloud=fbm3(vec2(1.25*u,4.*v)+eddy*2.);
    float strand=vnoise(vec2(2.*u,16.*v+eddy*4.7+roll*3.));
    float fire=fbm3(vec2(u*3.,7.*v)+vec2(eddy*2.,4.*roll+cloud*3.));
    float tear=fire*.45+cloud*.31+strand*.24;
    float erosion=smoothstep(.09,.64,tear+.15-.33*dt);
    float front=bell(dt/.074);
    float core=bell(y/(.004+px*.65+.008*front*smoothstep(.0,.06,dt)));
    float edge=exp(-abs(y)*95.)*smoothstep(.0,.042,dt);
    float body=smoothstep(-.06,.025,v)*exp(-max(0.,v)*1.65)
              *smoothstep(.14,.58,tear+.13-.23*v-.16*dt);
    float curl=bell((v-.57-.28*eddy)/.045)*smoothstep(.4,.65,cloud);
    float split=bell((y+.026*(1.-x*x)+.012*roll)/(.0018+px))*
                smoothstep(.38,.65,vnoise(vec2(u*1.8,seed)));
    float lace=bell((y+.058*(1.-x*x)+.047*roll)/(.0018+.88*px))
              *smoothstep(.38,.74,fire);
    float hot=lace*.86+(core*1.6+edge*.42+split*.86)*erosion;
    float plasma=body*(.18+2.7*strand)*smoothstep(.21,.57,fire)+curl;
    float aura=exp(-abs(y)*11.)*(.19+front*.23)*(.55+cloud)*smoothstep(.0,.092,dt);
    vec3 hue=mix(s.hue,s.fire,smoothstep(.22,1.3,dt+.7*max(0.,v)));
    vec3 light=hue*(plasma+edge*.94)+s.fire*aura+
        mix(s.hue,vec3(1),.76)*(hot+front*bell(y/(.003+.024*smoothstep(.0,.085,dt)))*1.4);
    if(uLightMode==1)light=vec3(.44*hot+.51*plasma);
    if(uLightMode==2)light+=vec3(1,.48,.12)*plasma*.36;
    if(uLightMode==3)light=light*.68+s.hue*(split+edge)*.75;
    return glow+light*smoothstep(-.72,-.64,p.y)*(1.-smoothstep(.805,.91,p.y))*gate*decay*(mirror?.22:1.);
}
// Individual ejecta follow ballistic paths from the common crossing.
vec3 burst(vec2 p,Cut s,float t,float id){
    float hit=bell(t/.098)*smoothstep(-.32,-.27,t);
    float r=length(p);
    vec3 pale=mix(s.hue,vec3(1),.72);
    vec3 c=hit*(s.hue*.44*exp(-r*9.)+pale*3.*exp(-r*37.));
    if(t<=0.||t>=1.1)return c;
    float life=smoothstep(0.,.07,t)*(1.-smoothstep(.2,1.1,t));
    for(int i=0;i<68;i++){
        vec2 h=hash22(vec2(i,id+2.));
        float a=s.angle+(h.x-.5)*(i<42?1.85:TAU);
        vec2 vel=vec2(cos(a),sin(a))*(.24+1.41*h.y);
        vec2 pos=vel*(t/(1.+.86*t))-vec2(0,.45*t*t);
        vec2 d=p-pos;
        if(dot(d,d)>.022)continue;
        vec2 axis=normalize(vel/sq(1.+.86*t)-vec2(0,.9*t)+vec2(.00001,0));
        float along=dot(d,axis), side=dot(d,vec2(-axis.y,axis.x));
        float size=.00055+.0019*h.x+px*.39;
        float streak=bell(side/size)*bell(along/(.003+.037*h.y*h.y*life));
        c+=mix(vec3(1,.34,.043),pale,h.x)*life*smoothstep(-.71,-.61,pos.y)*(1.-smoothstep(.78,.89,pos.y))
           *(streak*1.9+.21*exp(-length(d)*104.));
    }
    return c;
}
void main(){
    px=max(2./uResolution.y,2.66/uResolution.x)*(uCamMode==1?.42:1.);
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px-vec2(0,uCamMode==1?0.:.065);
    float phase=fract(uTime/3.);
    float floorY=-.72;
    bool mirror=p.y<floorY;
    float ripple=fbm3(p*vec2(27,280));
    float z=max(0.,floorY-p.y);
    float rip=fbm3(vec2(p.x*9.,125.*z)/(1.+z*4.));
    vec2 q=mirror?vec2(p.x/(1.+.74*z),floorY+z*2.95+(ripple-.47)*.19+(rip-.47)*.24):p;
    float mist=fbm3(p*3.+fbm3(p*5.+vec2(cos(phase*TAU),sin(phase*TAU))));
    vec3 bg=vec3(.004,.006,.016)+vec3(.016,.029,.068)*mist*exp(-dot(p,p));
    if(uLightMode==3)bg+=vec3(.036,.075,.16)*exp(-dot(p,p)*2.);
    vec3 c=vec3(0),spill=vec3(0);
    for(int i=0;i<5;i++){
        Cut s=score(i);
        float age=mod(phase*3.-float(i)*.6+.32,3.);
        c+=stroke(q,s,age,17.3*float(i),mirror);
        if(!mirror)c+=burst(p,s,age-.32,float(i));
        spill+=s.hue*smoothstep(.0,.31,age)*exp(-1.85*age)*(1.-smoothstep(2.,2.9,age));
    }
    if(mirror){

        bg=vec3(.006,.009,.018)+spill*(.032+.27*ripple*ripple+.034*rip)*exp(-sq(p.x*1.7));
        c*=.24+1.9*ripple*ripple;
        bg+=spill*.04*exp(-z*70.);
    }
    if(!mirror)bg+=spill*(.009+.029*mist)*exp(-sq(p.x*1.6)-sq((p.y-floorY)*4.));
    c+=bg;
    c=pow(acesFilm(c/(1.+.16*max(c.r,max(c.g,c.b))))*.965,vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
