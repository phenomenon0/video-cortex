#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ice-lib-05-buried-ice-lenses
// Frozen silt core beside a graduated rule. The split face exposes segregated ice.
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;

float hash(vec2 p) {
    vec3 q = fract(p.xyx * vec3(.1031,.11369,.13787));
    q += dot(q,q.yzx+19.19);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f*f*(3.0-2.0*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.0),f.x),f.y);
}
vec2 sceneCoord() {
    return (2.0*gl_FragCoord.xy-uResolution)/max(1.0,min(uResolution.x,uResolution.y));
}

float fbm(vec2 p) {
    mat2 twist = mat2(1.68,1.20,-1.20,1.68);
    float sum = 0.0, amplitude = .53;
    for(int i=0;i<4;i++) {
        sum += amplitude*noise2(p);
        p = twist*p+vec2(3.2,7.1);
        amplitude *= .5;
    }
    return sum;
}
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
uniform float uTime;
uniform int uCamMode, uLightMode;
uniform float uOpen;
float px;
float sq(float v){return v*v;}
float sat(float v){return clamp(v,0.,1.);}
float mask(float v){return 1.-smoothstep(-px*.65,px*.65,v);}
float ridge(float x){return exp(-abs(x));}
// Pinch out an individual segregation front. Inclination is local to each bed.
void lens(inout vec3 bed,vec2 p,float x,float y,float reach,float thickness,float dip){
    float t=(p.x-x)/reach;
    float w=thickness*sat(1.-t*t);
    float h=p.y-y-dip*t;
    float d=abs(h)-w+max(abs(t)-1.,0.)*.12;
    if(d<bed.x) bed=vec3(d,h,w);
}
struct Face{float z,d,h,w,mud,rock,grain;};
Face splitFace(vec2 p){
    float lump=fbm(p*9.);
    float grit=fbm(p*56.);
    float fine=noise2(p*310.);
    float seam=fbm(p*vec2(6.,28.));
    vec2 q=p+vec2(.075*(lump-.5),.078*(lump-.5)+.034*(seam-.5)+.018*(grit-.5)+.005*(fine-.5));
    q.y+=.07*sin(p.x*3.+1.6*p.y)+.035*p.x;
    vec3 b=vec3(1.);
    lens(b,q,-.63,.89,.59,.046,-.07);
    lens(b,q,.49,.72,.74,.072,.04);
    lens(b,q,.73,.59,.51,.016,-.02);
    lens(b,q,-.45,.44,.75,.028,.05);
    lens(b,q,-.35,.38,.32,.012,-.025);
    lens(b,q,.62,.24,.65,.048,.085);
    lens(b,q,-.18,.075,1.14,.131,-.05);
    lens(b,q,-.63,-.108,.6,.025,.066);
    lens(b,q,.42,-.31,.75,.062,.016);
    lens(b,q,.37,-.398,.48,.014,.033);
    lens(b,q,-.8,-.51,.57,.037,-.052);
    lens(b,q,-.26,-.78,.87,.074,.085);
    lens(b,q,.62,-.91,.7,.019,-.04);
    float rock=smoothstep(.55,.78,fbm(p*25.+lump));
    float mud=.46*lump+.34*seam+.2*grit;
    float soil=.35*(.09*(mud-.5)+.026*(grit-.5)+.005*(fine-.5)+.013*rock);
    float ice=.011*(lump-.5)+.002*(grit-.5)+.00045*(fine-.5);
    float z=mix(soil,ice,1.-smoothstep(-.008,.01,b.x))-.006*ridge(b.x/.008);
    return Face(z,b.x,b.y,b.z,mud,rock,grit);
}
// Nearest two sites give crystal boundaries and scattered mineral fragments.
vec4 cells(vec2 p){
    float first=9.,second=9.,id=0.,height=0.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 offset=vec2(i,j),cell=floor(p)+offset;
        vec2 d=fract(p)-offset-.12-.76*vec2(hash(cell),hash(cell+4.1));
        float r=dot(d,d);
        if(r<first){second=first;first=r;id=hash(cell-8.7);height=d.y-d.x;}
        else second=min(second,r);
    }
    return vec4(sqrt(first),sqrt(second)-sqrt(first),id,height);
}
vec3 specimen(vec2 p,float edge,vec3 L){
    Face a=splitFace(p);
    float e=max(.001,px*.53);
    vec2 dx=vec2(e,0.);
    vec2 slope=vec2(splitFace(p+dx).z-splitFace(p-dx).z,splitFace(p+dx.yx).z-splitFace(p-dx.yx).z)/(2.*e);
    float side=exp(min(0.,edge*16.));
    vec3 n=normalize(vec3(-slope+vec2(sign(p.x)*side*2.7,0.),1.));
    float key=max(0.,dot(n,L));
    float spec=max(0.,dot(n,normalize(L+vec3(0,0,1))));
    // Horizon samples on the split face for raking illumination.
    float visibility=1.;
    for(int i=1;i<=4;i++){
        float dist=.003*float(i*i);
        float blocker=splitFace(p+L.xy*dist).z-a.z;
        visibility=min(visibility,1.-smoothstep(-.2,.65,(blocker-.001)/dist-max(0.,L.z)));
    }
    float ao=(.5+.5*visibility)*(1.-.65*side)*(1.-.67*ridge(a.d/.014));
    float v=sat(2.8*(a.mud-.35)+.65*(a.grain-.5));
    vec3 mud=mix(vec3(.027,.016,.012),vec3(.207,.12,.069),v*v);
    mud=mix(mud,vec3(.26,.215,.167),a.rock*.58);
    mud=mud*(vec3(.16,.2,.26)+1.14*key)+.026*pow(spec,28.);
    vec4 sand=cells(p*87.+a.grain*.38);
    float chip=1.-smoothstep(.09,.21,sand.x+.14*abs(sand.w));
    mud=mix(mud,vec3(.41,.32,.235)*(.5+key+1.6*sand.w)*sq(sand.z),chip*(.16+.62*smoothstep(.37,.74,a.grain)));
    mud*=.72+.58*noise2(p*395.);
    vec2 q=vec2(p.x+.11*p.y,p.y)*vec2(35.,12.)+a.grain*.17;
    vec4 crystal=cells(q);
    vec4 air=cells(p*vec2(110.,62.)+a.grain*.3);
    float boundary=ridge(crystal.y/.041)*smoothstep(.34,.67,a.grain);
    float cloud=fbm(p*vec2(16.,70.));
    float bubble=(1.-smoothstep(.035,.14,air.x))*smoothstep(.48,.81,air.z)*smoothstep(.36,.66,cloud);
    vec3 facet=normalize(n+vec3(crystal.z-.5,fract(crystal.z*15.)-.5,0.)*.36);
    spec=max(0.,dot(facet,normalize(L+vec3(0,0,1))));

    float column=fbm(q);

    float frost=sat(.32+.68*(column-.5)+.66*(cloud-.5)+.24*a.h/max(.012,a.w)+.2*(crystal.z-.5)+.32*ridge(a.d/.025));
    vec3 ice=mix(vec3(.029,.087,.103),vec3(.72,.91,.97),frost*frost);
    ice*=.44+.74*key;
    ice+=(.61+.85*boundary)*pow(spec,95.)+.053*pow(spec,8.)+.21*boundary+.34*bubble;
    float dirt=smoothstep(.678,.81,a.grain+.174*ridge(a.d/.022)+.075*(air.z-.5));
    ice=mix(ice,mud,dirt*.88);
    if(uLightMode==3) ice+=vec3(.21,.38,.5)*frost;
    return mix(mud,ice,mask(a.d)*smoothstep(0.,.003,a.w))*ao;
}
// Engraved centimetre figures, constructed from strokes and bowls.
float stroke(vec2 p,vec2 a,vec2 b){
    vec2 t=b-a;
    return length(p-a-t*sat(dot(p-a,t)/dot(t,t)));
}
float ring(vec2 p,float y){return abs(length(p-vec2(0,y))-.5);}
float number(vec2 p,int d){
    if(max(abs(p.x),abs(p.y))>1.3||d<1||d>9)return 0.;
    float r=10.;
    if(d==1)r=min(stroke(p,vec2(-.31,.7),vec2(.05,1)),stroke(p,vec2(.05,1),vec2(.05,-1)));
    if(d==2)r=min(min(p.y>.48||p.x>.4&&p.y>.3?ring(p,.5):10.,stroke(p,vec2(.46,.31),vec2(-.5,-1))),stroke(p,vec2(-.5,-1),vec2(.5,-1)));
    if(d==3)r=p.x>-.38||abs(p.y)>.8?ring(vec2(p.x,abs(p.y)),.5):10.;
    if(d==4)r=min(stroke(p,vec2(.29,1),vec2(.29,-1)),min(stroke(p,vec2(.29,1),vec2(-.54,-.35)),stroke(p,vec2(-.54,-.35),vec2(.55,-.35))));
    if(d==5)r=min(min(stroke(p,vec2(.43,1),vec2(-.4,1)),stroke(p,vec2(-.4,1),vec2(-.49,-.06))),p.y>-.15||p.y<-.76||p.x>0.?abs(length(p+vec2(0,.42))-.58):10.);
    if(d==6||d==9){
        if(d==9)p=-p;
        r=min(ring(p,-.5),stroke(p,vec2(-.45,-.28),vec2(.28,1)));
    }
    if(d==7)r=min(stroke(p,vec2(-.49,1),vec2(.49,1)),stroke(p,vec2(.49,1),vec2(-.22,-1)));
    if(d==8)r=ring(vec2(p.x,abs(p.y)),.5);
    return mask(.028*(r-.095));
}
void main(){
    px=2./min(uResolution.y,uResolution.x);
    vec2 p=sceneCoord();
    if(uCamMode==1){p=p*.4+vec2(-.18,.1);px*=.4;}
    float angle=.095;
    p=mat2(cos(angle),sin(angle),-sin(angle),cos(angle))*p+vec2(.13,0.);
    float phase=6.2831853*fract(uTime/3.);
    vec3 L=normalize(vec3(.99*cos(phase),.53+.32*sin(phase),.65)-vec3(.47*p,0.));
    if(uLightMode==2)L=normalize(vec3(-1.,.24,.16));
    if(uLightMode==3)L=normalize(vec3(.3,.9,-.23));
    float edge=abs(p.x)-.85-.046*(fbm(vec2(17.*p.y,sign(p.x)*6.))-.5)-.017*(noise2(vec2(132.*p.y,1.))-.5);
    float x=p.x-.93;
    float rule=max(-x,x-.217);
    vec3 col=vec3(.033,.047,.057)*(.75+.45*noise2(p*3.)+.1*noise2(p*245.));
    col*=1.-.86*exp(-max(edge,0.)*8.)*(.65-.35*sign(p.x)*L.x);
    col*=1.-.76*exp(-max(rule,0.)*62.);
    if(edge<px)col=mix(col,specimen(p,edge,L),mask(edge));
    float t=(p.y+1.03)/.025;
    float k=floor(t+.5);
    float tick=mod(k,10.)<.5?.113:mod(k,5.)<.5?.084:.053;
    float ink=mask(max(abs(t-k)*.025-.0019,x-tick));
    float cm=floor(t*.1+.5);
    vec2 uv=vec2(x-.163,(t-10.*cm)*.025)/.028;
    ink=max(ink,number(uv,int(cm)));
    float shine=.092+.32*sq(L.z)+.54*exp(-sq((L.x+.55*x)/.35))+.064*(noise2(vec2(x*420.,p.y*5.))-.5);
    vec3 steel=vec3(.9,.95,1.)*(shine+.6*ridge(rule/.002))*(1.-.94*ink);
    col=mix(col,steel,mask(rule));
    col*=1.22;
    col=(col*(2.51*col+.03))/(col*(2.43*col+.59)+.14);
    col=pow(max(col,vec3(.0006)),vec3(.4545));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
