#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-wear-lib-05-copper-verdigris-runoff
// Copper scupper with a rolled lip and a layered verdigris wash down its splash plate.
// WebGL2 fullscreen pass. Set uResolution to drawing-buffer pixels.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform int uCamMode, uLightMode;
uniform float uOpen;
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

float inside(float d) {
    float w=max(fwidth(d)*.65,.00001);
    return 1.-smoothstep(-w,w,d);
}

float sq(float x) { return x*x; }

float gauss(float x) { return exp(-sq(x)); }

// Coordinates relative to the mouth, Z out of the splash plate.
const vec3 mouth=vec3(-.21,.23,.55);
const vec3 axis=normalize(vec3(.216,-.84,.4970151));
const vec3 across=vec3(.968492,.249041,0);
vec2 body(vec3 p){
    vec3 v=p-mouth;
    float s=dot(v,axis), r=length(v-s*axis);
    float shell=max(abs(r-.306)-.008,s);
    float roll=length(vec2(r-.318,s))-.022;
    float rib=length(vec2(r-.317,s+.135))-.014;
    float collar=max(max(r-.354,.310-r),p.z-.052)-.009;
    return vec2(min(min(shell,roll),min(rib,collar)),s);
}
float castShade(vec3 p,vec3 l){
    float t=.009, a=1.;
    for(int i=0;i<34;i++){
        float d=body(p+t*l).x;
        a=min(a,5.*d/t);
        if(a<.005 || t>1.65)break;
        t+=max(d,.003);
    }
    return clamp(a,0.,1.);
}
// Narkowicz ACES fit, see THIRD_PARTY_NOTICES.md
vec3 film(vec3 x){
    return sqrt(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.));
}
void main(){
    float a=6.2831853*fract(uTime/3.);
    float scale=uCamMode==1?.445:1.;
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)*scale/min(uResolution.x,uResolution.y);
    vec3 eye=normalize(vec3(.25,-.12,1.)), right=normalize(cross(vec3(0,1,0),eye));
    vec3 up=cross(eye,right);
    vec3 o=uv.x*right+uv.y*up+eye*1.2;
    if(uCamMode==1)o.xy+=vec2(-.26,.207);
    float end=o.z/eye.z,t=0.;
    for(int i=0;i<96;i++){
        float d=body(o-t*eye).x;
        if(d<.00016 || t>=end)break;
        t+=d;
    }
    bool pipe=t<end;
    vec3 p=o-min(t,end)*eye;
    vec3 v=p-mouth;
    float s=dot(v,axis);
    vec3 radial=v-axis*s;
    float r=length(radial);
    const vec2 k=vec2(1,-1);
    const float h=.00035;
    vec3 n=vec3(0,0,1);
    if(pipe)n=normalize(k.xyy*body(p+h*k.xyy).x+k.yyx*body(p+h*k.yyx).x+
                       k.yxy*body(p+h*k.yxy).x+k.xxx*body(p+h*k.xxx).x);
    float lap=p.x-.76;

    if(!pipe)n=normalize(vec3(.136*lap/.002401*gauss(lap/.049)+.044*(lap-.064)/.000484*gauss((lap-.064)/.022),0,1));
    vec3 front=cross(axis,across);
    float angle=atan(dot(radial,across),dot(radial,front)+1.e-7);
    vec2 q=pipe?vec2(.313*angle,s+.65*(r-.314)):p.xy;
    // Crossfade the two unwraps before the cut on the underside.
    float w=pipe?1.-smoothstep(-3.10,-1.96,angle):0.;
    vec2 b=q+vec2(.313*6.2831853,0);
    float cloud=mix(fbm(q*3.65+3.),fbm(b*3.65+3.),w);
    float grit=mix(fbm(q*103.),fbm(b*103.),w);
    float scalePit=mix(noise(rotate(.43)*q*286.),noise(rotate(.43)*b*286.),w);
    float mottled=mix(fbm(q*22.+cloud*2.),fbm(b*22.+cloud*2.),w);
    float age=.52*cloud+.31*mottled+.17*grit;
    // The lower edge of the flashing is the source of the wall stain.
    float run=.49-p.y;
    float x=p.x+.36+.083*(fbm(p.xy*vec2(3.,2.))-.5)+.013*(mottled-.5);
    float fan=.21+.22*smoothstep(0.,1.68,run);
    float lane=x/fan;
    float channel=fbm(vec2(lane*6.,p.y*.8));
    float fine=fbm(vec2(x*81.,p.y*3.4));
    float wash=smoothstep(-.38,.04,run)*(1.-smoothstep(.62,1.4,abs(lane)+.39*(cloud-.5)));
    float branch=x-.064*(noise(vec2(p.y*3.1,1.))-.5);
    float thread=gauss((branch+.142)/.025)+.84*gauss((branch-.079)/.054)
                 +.71*gauss((lane-.79)/.089)+.56*gauss((lane+.95)/.067);
    float pooling=fbm(vec2(10.*x,3.4*p.y)+3.);
    float water=wash*(.52+1.45*(channel-.5)+.77*(fine-.5)+.39*thread
                      +.87*(pooling-.5)-.105*run);
    // Intermittent seepage also leaves a thin tide mark beyond the main catchment.
    water+=.26*gauss((lane-1.19+.14*(cloud-.5))/.06)*smoothstep(.31,.77,run);
    float joint=gauss((r-.364)/.078)+gauss((lap+.063)/.043)+.55*gauss((lap-.091)/.031);
    float dose=age+.163*joint+.056*(fine-.5)-.023;
    dose=mix(dose,.49+.72*(age-.5),wash*.86)+.304*water;
    float rolled=gauss(s/.033)+gauss((s+.135)/.018);
    if(pipe)dose=age+.125*smoothstep(.25,.7,dot(normalize(radial),vec3(0,-1,-1)))+.064-.083*rolled;
    float patina=smoothstep(.56,.658,dose+.055*(scalePit-.5));
    float salt=smoothstep(.67,.852,dose+.15*(grit-.5)+.08*(scalePit-.5));
    float pit=smoothstep(.69,.91,scalePit+.23*(mottled-.5));
    float relief=.006*cloud+.002*mottled+.00028*grit+.00065*patina+.00045*salt-.000085*pit;
    vec2 grad=clamp(vec2(dFdx(relief),dFdy(relief))/(pixel()*scale),-.32,.32);
    vec3 bump=grad.x*right+grad.y*up;
    vec3 N=normalize(n-(bump-dot(n,bump)*n));
    vec3 l=normalize(vec3(-.62+.56*sin(a),.68+.21*cos(a),1.));
    if(uLightMode==2)l=normalize(vec3(-1.,.28+.29*cos(a),.24+.12*sin(a)));
    if(uLightMode==3)l=normalize(vec3(.89,.58+.38*cos(a),-.26+.2*sin(a)));
    float shadow=castShade(p+.002*n,l);
    if(!pipe && l.x<0.)shadow*=.28+.72*smoothstep(.03,.14,abs(lap-.058)+max(lap,0.)*max(l.z,.0)/(-l.x));
    float ao=pipe?.58+.42*smoothstep(.0,.19,p.z):.25+.75*smoothstep(.0,.31,body(p).x);
    if(!pipe)ao*=1.-.67*gauss((lap-.047)/.025);
    float bore=pipe?(1.-smoothstep(.298,.303,r))*(1.-smoothstep(-.047,-.004,s)):0.;
    ao*=mix(1.,.012+.17*exp(10.*s),bore);
    vec3 R=reflect(-eye,N);
    vec3 lookup=normalize(R+.39*p);
    float box=gauss((lookup.x-l.x)/.32)*gauss((lookup.y-l.y)/.63)*smoothstep(-.1,.5,R.z);
    float strip=gauss((R.x-.74)/.17)*gauss((R.y+.05)/.69);
    float sky=smoothstep(.08,.46,R.y);
    float nl=max(0.,dot(l,N))*shadow;
    vec3 env=vec3(.056,.063,.084)+sky*vec3(.38,.46,.56)+vec3(1.,.91,.81)*box*1.68*shadow+
             vec3(.94,.83,.74)*strip+.34*vec3(.7,.33,.14)*gauss((R.y+.64)/.19);
    float brush=mix(noise(q*vec2(6,411)),noise(b*vec2(6,411)),w);
    float polish=clamp(.81-1.34*age+.35*rolled*float(pipe)+.11*(grit-.5),.065,1.);
    polish*=1.+.27*(brush-.5);
    env*=.48+.52*shadow;
    vec3 metal=vec3(.91,.392,.21)*env*polish+vec3(.081,.024,.013)*(.18+nl);
    vec3 mineral=mix(vec3(.012,.072,.061),vec3(.104,.34,.267),salt);
    mineral=mix(mineral,vec3(.34,.53,.40),smoothstep(.821,.99,dose+.2*(grit-.5)));
    vec3 crust=mineral*(.46+.77*nl+.31*N.y)*(.68+.62*grit)+.024*env;
    vec3 color=mix(metal,crust,patina)*ao*(1.-.24*pit);
    color*=1.-.26*dot(uv,uv)/(1.+dot(uv,uv));
    color=film(color+.002);
    if(uLightMode==1)color=vec3(dot(color,vec3(.2126,.7152,.0722)));
    fragColor=vec4(color,1.);
}
