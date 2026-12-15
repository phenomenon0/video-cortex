#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-wear-lib-09-rain-cleaned-tracks-through-dust
// Rain on a dusty window, with merged drainage paths, dragged silt and refracting drops.
// WebGL2 fullscreen pass. Set uResolution to drawing-buffer pixels.
precision highp float;
precision highp int;
uniform vec2 uResolution;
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

float fbm(vec2 p) {
    mat2 m=mat2(1.73,1.12,-1.12,1.73);
    vec2 a=m*p+11., b=m*a+7.;
    return .53*noise(p)+.265*noise(a)+.135*noise(b)+.07*noise(m*b);
}

float inside(float d) {
    float w=max(fwidth(d)*.65,.00001);
    return 1.-smoothstep(-w,w,d);
}

float sq(float x) { return x*x; }

float gauss(float x) { return exp(-sq(x)); }

uniform float uTime, uOpen;
uniform int uCamMode,uLightMode;
const float tau=6.2831853;
float px,phase;
vec3 courtyard(vec2 p){
    float sky=smoothstep(-.22,.6,p.y+.14*p.x);
    vec3 c=mix(vec3(.011,.025,.042),vec3(.37,.57,.74),sky);
    float roof=.16+.19*noise(vec2(p.x*4.,31.))-.15*p.x;
    c*=.22+.78*smoothstep(roof-.12,roof+.12,p.y);
    c+=vec3(.023,.04,.055)*fbm(p*3.);
    for(int i=0;i<14;i++){
        vec2 k=vec2(i,9);
        vec2 pos=vec2(3.*hash(k)-1.5,.53*hash(k+3.)-.43);
        float r=length(pos-p)/(.036+.106*hash(k+2.));
        c+=(i%4==0?vec3(.18,.52,.71):vec3(1.,.36,.084))*
           (.12+.8*hash(k+5.))*(1.-smoothstep(.62,1.19,r)+.32*exp(-.48*r*r));
    }
    return c;
}
float path(float y,float seed){
    return .103*(noise(vec2(y*2.3,seed))-.5)+.044*(noise(vec2(y*5.6,seed+4.))-.5)
          +.011*(noise(vec2(y*14.,seed+7.))-.5)-.042*y;
}
float glint=0.;
float dist=4., bank=0., wake=0., best=10.,rad=.01;
vec2 uv=vec2(5.);
void bead(vec2 q,float size){
    float d=length(q);
    if(d<best){best=d;uv=q;rad=size;}
}
// bottom, upper limit, capture width and incoming side branch
vec2 speck; float margin=4.;
void run(vec2 p,float x,float seed,float bottom,float top,float width,float joinY,float arm,float offset){
    if(abs(p.x-x)>.2+abs(arm)+width*2.)return;
    float y=clamp(p.y,bottom,top);
    float cx=x+path(y,seed);
    float above=smoothstep(joinY-.02,joinY+.48,y);
    float w=width*(.67+.51*noise(vec2(y*6.,seed+13.))+.13*noise(vec2(y*28.,seed)));
    w*=1.-.31*above*step(.01,abs(arm));
    float d=length(vec2(p.x-cx,p.y-y))-w;
    if(arm!=0.){
        float branch=cx+arm*above+.56*above*path(y,seed+51.);
        d=min(d,length(vec2(p.x-branch,p.y-y))-w*.49);
    }
    dist=min(dist,d);
    // Exclude whole spray footprints from the wash, testing their centres.
    float sy=clamp(speck.y,bottom,top);
    float sx=x+path(sy,seed);
    float split=smoothstep(joinY-.02,joinY+.48,sy);
    float clearance=length(speck-vec2(sx,sy))-1.32*width;
    if(arm!=0.)clearance=min(clearance,length(speck-vec2(sx+split*(arm+.56*path(sy,seed+51.)),sy))-.68*width);
    margin=min(margin,clearance);
    bank=max(bank,gauss((abs(p.x-cx)-w*.78)/.003)*smoothstep(.0,.06,p.y-bottom));
    bool moving=offset>=0.;
    float t=fract(phase+offset);
    float h=moving?1.32-2.64*(t-.055*sin(tau*2.*t)/2.-.014*sin(tau*4.*t)):bottom;
    float b=width*(moving?.98:1.15)*(1.-.27*smoothstep(joinY-.02,joinY+.48,h)*step(.01,abs(arm)));
    float dy=(p.y-h)/b;
    float dx=(p.x-x-path(h,seed))/b;
    float tail=smoothstep(-.3,2.4,dy);
    dx=mix(dx,(p.x-cx)/b,tail);
    float stretch=moving?1.44-.26*cos(2.*tau*t):1.01+.16*hash(vec2(seed,3.));
    vec2 q=vec2(dx*(1.+(moving?.23:.11)*clamp(dy,-.55,1.5)+.15*tail),dy/stretch);
    q.x+=.032*sin(seed+dy*3.)+.016*sin(seed+dy*6.);
    bead(q,b);
    if(moving){
        float age=mod(p.y-h,2.64);
        float film=exp(-age*3.3)*smoothstep(0.,.022,age)*(1.-smoothstep(1.8,2.6,age));
        float ribbon=(p.x-cx)/(.26*w+.004);
        wake=max(wake,film*gauss(ribbon));
        glint=max(glint,film*gauss((ribbon+.82)/.21));
    }
}
void spray(vec2 p,float scale,float seed){
    vec2 id=floor(p*scale)+seed;
    float r=.034+.157*pow(hash(id),3.);
    vec2 f=fract(p*scale)-.5+(.84-2.*r)*(vec2(hash(id+8.),hash(id+12.))-.5);
    if(hash(id+3.)>.59)
        {
            vec2 q=f/vec2(r,r*(1.+.36*r));
            if(length(q)<best){speck=p-f/scale;bead(q,r/scale);}
        }
}
vec3 lens(vec2 q,vec2 p){
    float r=min(1.,length(q));
    float z=sqrt(max(.001,1.-r*r));
    vec3 c=courtyard(.64*p-q*(.91+.68*(1.-z)));
    c*=.29+.32*z;
    c+=vec3(.34,.53,.69)*gauss((r-.86)/.079)*max(0.,-q.y);
    vec2 light=uLightMode==2?vec2(-.73,.14):vec2(-.32,.49);
    c+=vec3(1.6,1.9,2.)*gauss(length((q-light)*vec2(8.,15.)));
    c+=vec3(.26,.38,.47)*gauss((r-.80)/.046)*max(0.,q.y-.21);
    c+=vec3(.6,.72,.81)*gauss(length((q-light-vec2(.18,.025))*vec2(19.,24.)));
    c+=vec3(.58,.73,.87)*gauss((r-.945)/.023)*max(.0,-q.x-.24);
    c*=.53+.47*smoothstep(.002,.016,rad);
    return c*(1.-.88*smoothstep(.88,1.,r));
}
void main(){
    px=2./max(uResolution.y,1.);
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
    if(uCamMode==1){p=p*.4+vec2(-.18,.14);px*=.4;}
    phase=fract(uTime/3.);
    speck=p;
    spray(p,9.,3.);spray(p,19.,28.);spray(p,43.,17.);
    vec2 spr=uv; float sprRad=rad; best=10.;
    run(p,-1.18,17.,-.29,1.3,.023,.6,.0,-1.);
    run(p,-.94,32.,-1.4,1.4,.051,.04,.0,.24);
    run(p,-.71,51.,.31,1.4,.018,.6,.0,-1.);
    run(p,-.54,43.,-.85,-.34,.014,.6,.0,-1.);
    run(p,-.18,26.,-1.4,1.4,.075,.24,-.31,.0);
    run(p,.046,12.,-.46,1.3,.026,.53,.118,-1.);
    run(p,.315,63.,.29,.81,.032,.6,.0,-1.);
    run(p,.74,8.,-1.4,1.4,.041,-.43,-.265,.63);
    run(p,1.03,91.,-.64,.43,.023,.6,.0,-1.);
    run(p,1.24,23.,.36,1.4,.016,.6,.0,-1.);
    if(margin>sprRad*1.9+.006)bead(spr,sprRad);
    float cloud=fbm(p*vec2(3.8,2.4));
    float flakeWarp=3.*noise(p*83.);
    float grit=(.57*noise(mat2(361.,221.,-221.,361.)*p+flakeWarp)+.43*noise(p*716.));
    float streak=fbm(p*vec2(146.,9.));
    float silt=fbm(p*vec2(38.,5.));
    float fine=fbm(p*112.);
    float flake=fbm(p*38.);
    float d=dist+.022*(flake-.5)+.008*(fine-.5)+.004*(grit-.5);
    float clear=1.-smoothstep(-px,px,d);
    float sediment=gauss((d-.004)/.008)*(.4+fine);
    float depth=max(.03,.87+1.24*(cloud-.5)+.64*(flake-.5)+.96*(fine-.5)+.53*(grit-.5)+.58*(silt-.5));
    vec3 bg=courtyard(p+vec2(.045,-.06)*wake);
    vec3 sand=vec3(.255,.169,.097)*(.34+.64*cloud+.18*p.y+.27*(streak-.5)+.37*(fine-.5));
    if(uLightMode==2)sand*=vec3(1.4,1.,.76);
    if(uLightMode==3){sand*=.53;bg*=1.7;}
    float alpha=1.-exp(-depth*1.9);
    vec3 c=mix(bg,sand,alpha*(1.-clear));
    c*=1.-.74*sediment;
    float residue=clear*(.045+.27*gauss(d/.018))*(.3+streak+fine);
    c=mix(c,sand,residue);
    c+=vec3(.12,.17,.21)*bank*clear*smoothstep(.34,.71,streak);
    c+=vec3(.085,.073,.059)*smoothstep(.64,.87,grit)*alpha*(1.-clear);
    c+=vec3(.12,.19,.24)*wake+vec3(.35,.49,.62)*glint;
    c*=1.-.46*gauss((best-1.)/.23);
    float aa=min(.9,.65*px/rad);
    c=mix(c,lens(uv,p),1.-smoothstep(1.-aa,1.+aa,best));
    // Narkowicz ACES fit
    c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),.0,1.);
    c=pow(c,vec3(.45455));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
