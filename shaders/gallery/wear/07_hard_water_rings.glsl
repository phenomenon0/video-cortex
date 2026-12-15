#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-wear-lib-07-hard-water-rings
// Hard tap-water residues on midnight-blue glaze, from a pinned rim to inner crystal rafts.
// WebGL2 fullscreen pass. Set uResolution to drawing-buffer pixels.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform int uCamMode;
uniform int uLightMode;
out vec4 fragColor;

float hash(vec2 p) {
    uvec2 cell=uvec2(ivec2(floor(p)));
    uint h=(cell.x+731u)*15485863u ^ (cell.y+1871u)*32452843u;
    h=(h^(h>>13u))*49979687u;
    h=(h^(h>>16u))*67867967u;
    return float((h^(h>>11u))>>8u)/16777216.;
}

float noise(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}

mat2 rotate(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }

float fbm(vec2 p) {
    mat2 m=mat2(1.73,1.12,-1.12,1.73);
    vec2 a=m*p+11., b=m*a+7.;
    return .53*noise(p)+.265*noise(a)+.135*noise(b)+.07*noise(m*b);
}

float pixel() { return 2./max(1.,min(uResolution.x,uResolution.y)); }

float sq(float x) { return x*x; }

float gauss(float x) { return exp(-sq(x)); }

float px;
float sat(float v){return clamp(v,0.,1.);}
float edge(float x,float w){return smoothstep(-w,w,x);}
// Deposited mass, surface height, and dilute wash
vec3 drop(vec2 p,vec2 center,float radius,float seed,float load){
    vec2 q=(p-center)/radius;
    float r=length(q);
    if(r>1.19+px/radius)return vec3(0);
    vec2 dir=q/max(.001,r);
    vec2 uv=p+seed;
    float grain=(.54*noise(rotate(.63)*uv*314.)+.46*noise(rotate(-.31)*uv*517.));
    float flock=fbm(rotate(.48)*uv*31.);
    float anchor=fbm(q*3.2+seed);
    float grit=fbm(rotate(-.81)*uv*98.);
    float d=radius*(1.-r+.085*(anchor-.5)+.026*dir.x*dir.y)
        +min(radius*.023,.008)*(flock-.5)+.003*(grit-.5)+.0013*(grain-.5);
    float wet=edge(d,.75*px);
    if(wet<=0.)return vec3(0);
    float pool=sat(.48+dot(dir,vec2(.34,-.32))+.64*(anchor-.5));
    float w=radius*(.006+.083*pool)*(.17+1.62*flock)+.0018;
    float ridge=exp(-max(d,0.)/w);
    float cliff=smoothstep(.31,.61,ridge+.59*(flock-.5)+.39*(grain-.5)+.62*(grit-.5));
    float rim=cliff*(.13+1.01*pool)+.18*ridge;
    float line=gauss(d/(.0015+.65*px))*.44;
    float step1=radius*(.042+.088*pool+.032*(anchor-.5));
    float step2=step1+radius*(.018+.124*(1.-anchor));
    float ledge=gauss((d-step1)/(.002+.003*flock+px*.44))*smoothstep(.26,.61,flock)
              +.64*gauss((d-step2)/(.0015+.002*pool+px*.44))*smoothstep(.42,.6,anchor);
    float veil=(.026+.15*gauss(d/(.31*radius)))*flock;
    float islands=.42*flock+.32*grit+.26*grain;
    float cluster=smoothstep(.607,.728,islands+.076*ridge+.061*ledge-.048*sat(d/radius*2.)+.052*(anchor-.5));
    float porous=smoothstep(.245,.53,.51*grain+.49*grit);
    rim*=.16+.84*porous;
    float mass=load*wet*((line+rim+.69*ledge*(.27+.92*porous)*smoothstep(.19,.54,grit))*(.18+.78*grain+.6*grit)+cluster*.73);
    return vec3(mass,wet*load*(cliff*.19+rim*.49+ledge*.23+cluster*.51)*(.2+grain+.55*grit),veil*wet*load);
}
vec3 scaleLayer(vec2 p){
    vec3 h=drop(p,vec2(-.32,.03),.695,2.,1.);
    h+=drop(p,vec2(.76,-.52),.36,7.,.77);
    h+=drop(p,vec2(-1.09,.95),.39,4.,.61);
    h+=drop(p,vec2(.57,.51),.175,8.,.94);
    // Trailing splashes from separate wettings
    h+=drop(p,vec2(.34,.82),.076,11.,.46);
    h+=drop(p,vec2(.236,.763),.019,14.,.74);
    h+=drop(p,vec2(.262,.352),.078,13.,.47);
    h+=drop(p,vec2(.876,.185),.102,18.,.59);
    h+=drop(p,vec2(1.06,.144),.041,19.,.76);
    h+=drop(p,vec2(-.89,-.68),.092,16.,.5);
    h+=drop(p,vec2(-1.07,-.722),.033,21.,.45);
    h+=drop(p,vec2(-.816,-.856),.022,22.,.68);
    h+=drop(p,vec2(-.595,-.787),.014,23.,.72);
    h+=drop(p,vec2(.081,.135),.028,25.,.48);
    h+=drop(p,vec2(.484,-.013),.018,27.,.58);
    h+=drop(p,vec2(-.721,.833),.121,29.,.69);
    h+=drop(p,vec2(-.56,.982),.032,30.,.6);
    return h;
}
// Narkowicz ACES fit, see THIRD_PARTY_NOTICES.md
vec3 expose(vec3 c){
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.4545));
}
void main(){
    float phase=6.28318530718*fract(uTime/3.);
    px=pixel()*(uCamMode==1?.387:1.);
    vec2 frame=(gl_FragCoord.xy-.5*uResolution)*px;
    vec2 p=frame*vec2(1.,1.22)+(uCamMode==1?vec2(.245,-.265):vec2(0));
    vec3 h=scaleLayer(p);
    float s=sin(phase), c=cos(phase);
    vec3 L=normalize(vec3(.92*c-.23,.96+.6*s,.72+.38*c));
    if(uLightMode==2)L=normalize(vec3(-1.,.32,.13));
    if(uLightMode==3)L=normalize(vec3(.21,1.,.28));
    float radial=length(p+vec2(1.38,1.63));
    float lip=.024*gauss((radial-3.23)/.135);
    vec2 slope=vec2(noise(rotate(.77)*p*57.),noise(rotate(-.39)*p*61.))-.5;
    slope+=1.6*(vec2(fbm(p*12.),fbm(p*14.+9.))-.5);
    vec3 normal=normalize(vec3(-dFdx(lip)/px,-dFdy(lip)/(px*1.22),1.)+vec3(.015*slope,0.));
    float e=max(px*.63,.00078);
    vec2 ex=vec2(e,0.);
    vec2 dh=vec2(scaleLayer(p+ex).y-scaleLayer(p-ex).y,
                 scaleLayer(p+ex.yx).y-scaleLayer(p-ex.yx).y);
    vec3 crystal=normalize(vec3(-dh,2.*e/.0031));
    float occlusion=scaleLayer(p+L.xy*.0034).y;
    vec2 R=p-normal.xy*4.;
    float u=R.x-.48*R.y-.94*c;
    if(uLightMode==2)u=R.x+.29*R.y+1.32;
    if(uLightMode==3)u=R.y-1.12;
    float light=gauss((u+.3)/.61)*.067+.16*gauss(u/.17)+.067*gauss((u-.24)/.045);
    light*=gauss((R.y-.68-.4*s)/1.13);
    float side=gauss((R.y+.44*R.x+1.11)/.14);
    float mottling=fbm(p*5.);
    vec3 glaze=vec3(.005,.021,.046)*(.58+.83*mottling+.17*normal.y);
    glaze+=vec3(.68,.86,1.)*light+vec3(1.,.66,.35)*side*.024;
    glaze*=1.-.53*sat(occlusion-h.y);
    float ndl=max(0.,dot(crystal,L));
    float sparkle=pow(max(0.,dot(crystal,normalize(L+vec3(0.,-.58,.82)))),48.);
    vec3 chalk=mix(vec3(.56,.45,.32),vec3(.92,.91,.83),fbm(p*66.));
    chalk*=vec3(.155,.187,.235)+vec3(1.,.94,.83)*ndl*.99*(1.-.61*sat(occlusion-h.y));
    chalk+=.36*sparkle;
    vec3 result=expose(mix(glaze,chalk,1.-exp(-1.41*h.x-h.z)));
    if(uLightMode==1)result=vec3(dot(result,vec3(.2126,.7152,.0722)));
    fragColor=vec4(result,1.);
}
