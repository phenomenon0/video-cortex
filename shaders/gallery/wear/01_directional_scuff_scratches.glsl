#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-wear-lib-01-directional-scuff-scratches
// Scoured satin steel, with raised plough lips and late cross-cuts on a pressed tray.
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

mat2 rotate(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }

float pixel() { return 2./max(1.,min(uResolution.x,uResolution.y)); }

float sq(float x) { return x*x; }

float gauss(float x) { return exp(-sq(x)); }

// ACES fitted curve by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
uniform float uTime, uOpen;
uniform int uCamMode, uLightMode;
float px;

// xy = surface slope, z = sheltered trough, w = freshly sheared area
void drag(inout vec4 wear,vec2 p,float angle,float bend,float span,float width,float strength){
    vec2 s=rotate(-angle)*p;
    float y=s.y+bend*s.x*s.x+.004*sin(7.*s.x);
    if(abs(y)>width*2.9 || abs(s.x)>span*1.25)return;
    vec2 normal=rotate(angle)*vec2(2.*bend*s.x+.028*cos(7.*s.x),1.);
    float pitch=.018*sqrt(strength);
    float row=floor(y/pitch);
    vec4 cut=vec4(0.);
    for(int i=-1;i<=1;i++){
        vec2 id=vec2(row+float(i),floor(angle*400.));
        float size=hash(id+31.);
        float center=(id.x+hash(id))*pitch;
        float reach=span*(.33+.69*hash(id+7.));
        float x=s.x+span*.41*(hash(id+61.)-.5);
        float load=gauss(center/width)*smoothstep(0.,.035+.19*hash(id+46.),reach-abs(x));
        if(load<.002)continue;
        float chatter=noise(vec2(24.*s.x,id.x+id.y));
        float chip=noise(vec2(129.*s.x,id.x*18.+id.y));
        load*=.58+.42*chip;
        load*=.29+.71*smoothstep(.16,.55,chatter+.18*chip);
        load*=smoothstep(.06,.56,.51*chatter+.49*noise(vec2(6.*s.x,id.x-id.y))+.18*size);
        float w=strength*(.00042+.00455*size*size)*sqrt(load);
        float d=y-center+.0015*(chatter-.5)+.00048*(chip-.5);
        float f=sqrt(w*w+sq(px*.63));
        float t=d/f, a=w/f;
        float core=gauss(t), left=gauss((t+1.47)*1.43),right=gauss((t-1.47)*1.43);
        float slope=2.*t*core-.89*(t+1.47)*left-1.39*(t-1.47)*right;
        cut.xy+=normal*slope*.36*a*a*sqrt(load);
        cut.zw=max(cut.zw,min(vec2(1.),vec2(core,core+left+right)*a*sqrt(load)));
    }
    wear=wear*(1.-cut.w)+cut;
    wear.zw=min(vec2(1.),wear.zw);
}

vec3 study(vec2 p){
    float phase=6.2831853*fract(uTime/3.);
    vec2 v=(p-vec2(-1.13,.68))*vec2(.78,1.);
    float radius=length(v);
    vec2 radial=v*vec2(.78,1.)/max(.0001,radius);
    float rim=radius-1.93;
    float shoulder=smoothstep(-.11,.04,rim);
    vec2 grain=rotate(-.13)*p;
    float fine=noise(grain*vec2(15.,530.))-.5;
    float brush=noise(grain*vec2(3.,191.))-.5;
    float grit=.62*noise(p*390.)+.38*noise(p*990.)-.5;
    float patina=.55*noise(p*3.)+.3*noise(p*17.)+.15*noise(p*71.);
    vec4 wear=vec4(0.);
    drag(wear,p-vec2(-.15,-.04),.36,.118,.89,.095,1.);
    drag(wear,p-vec2(-.12,-.17),.46,.064,.72,.048,.57);
    drag(wear,p-vec2(.04,.12),.22,.21,.78,.055,.69);
    drag(wear,p-vec2(.28,.11),-.62,.095,.73,.048,.92);
    drag(wear,p-vec2(-.34,-.064),.316,.18,.78,.126,.41);
    drag(wear,p-vec2(-.22,-.227),.39,.14,.65,.049,.39);
    drag(wear,p-vec2(.13,.32),-.41,.21,.47,.023,.32);
    // Fine rubbing between grit paths locally frosts the rolled finish.
    vec2 uv=rotate(-.36)*(p+vec2(.15,.04));
    uv.y+=.118*uv.x*uv.x;
    float dust=noise(uv*vec2(11.,270.));
    float rub=gauss(uv.x/.69)*gauss((uv.y+.012)/.146)
             *smoothstep(.16,.81,.42*noise(uv*vec2(4.,46.))+.58*dust);
    wear*=1.-smoothstep(-.24,-.113,rim);
    rub*=1.-smoothstep(-.24,-.113,rim);
    float slope=.77*gauss((rim+.012)/.067)-.24*gauss((rim-.129)/.026);
    vec2 grad=radial*slope+.023*p+wear.xy;
    grad+=rub*vec2(-.36,1.)*(.21*(dust-.5)+.16*grit);
    grad+=vec2(-.15,1.)*(fine*.052+brush*.028)+grit*.016;
    vec3 n=normalize(vec3(-grad,1.));
    vec3 r=reflect(normalize(vec3(p*.19,-1.)),n);
    vec2 h=r.xy+p*.22;
    float sweep=.48*sin(phase+1.36);
    float spot=h.x+.38*h.y-sweep;
    float blur=.119+.055*patina+.08*rub-.065*wear.w-.05*shoulder;
    float key=gauss(spot/blur)*gauss((h.y-.18*cos(phase))/.83);
    float edge=gauss((h.y-.29*h.x+.42)/(.07+blur*.48));
    float window=gauss((h.x+.51*h.y+.49)/.39);
    vec3 light=vec3(.035,.046,.063)+vec3(.105,.146,.19)*window;
    light+=vec3(.64,.69,.75)*key+vec3(.29,.211,.14)*edge;
    light+=vec3(.38,.44,.52)*gauss((r.z-.23)/.18);
    if(uLightMode==2)light=light*.37+vec3(1.6,1.28,.82)*gauss((r.y+.69)/.21);
    if(uLightMode==3)light=light*.28+vec3(.72,1.,1.4)*gauss((h.y-.54)/.29);
    light=mix(light,vec3(.39,.405,.43),rub*.34);
    float ao=1.-.74*wear.z-.34*gauss((rim+.091)/.055);
    vec3 c=light*ao*(.88+.22*brush+.28*fine+.099*grit-.26*patina+.85*wear.w);
    c=clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
    return pow(c,vec3(.454545));
}
void main(){
    px=pixel()*(uCamMode==1?.4:1.);
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
    if(uCamMode==1)p+=vec2(.21,.07);
    vec3 c=vec3(0.);
    for(int i=0;i<8;++i){
        vec2 offset=(vec2(i,(i*3)%8)-3.5)/8.;
        c+=study(p+px*offset)*.125;
    }
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
