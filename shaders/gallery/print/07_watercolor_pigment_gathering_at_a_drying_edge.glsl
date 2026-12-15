#version 300 es
// Watercolor pigment gathering at a drying edge
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-print-lib-07-watercolor-pigment-gathering-at-a-drying-edge
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;

float hashCell(ivec2 p) {
    uint h = uint(p.x)*2246822519u + uint(p.y)*3266489917u + 1597334677u;
    h ^= h >> 16u;
    h *= 2246822519u;
    return float(h ^ (h >> 13u)) / 4294967295.;
}

float noise2(vec2 p) {
    ivec2 i=ivec2(floor(p));
    vec2 f=fract(p);
    f *= f*(3.-2.*f);
    return mix(mix(hashCell(i),hashCell(i+ivec2(1,0)),f.x),
               mix(hashCell(i+ivec2(0,1)),hashCell(i+ivec2(1)),f.x),f.y);
}

float cloud(vec2 p) {
    float n=0., weight=.53;
    for(int i=0;i<5;i++) {
        n+=weight*noise2(p);
        p=mat2(1.67,1.21,-1.21,1.67)*p+vec2(5.1,7.6);
        weight*=.48;
    }
    return n;
}

float inside(float d) {
    float w=max(.0001,.65*fwidth(d));
    return 1.-smoothstep(-w,w,d);
}

vec2 coord() {
    return (gl_FragCoord.xy-.5*uResolution)/min(uResolution.x,uResolution.y);
}

mat2 rotate(float a) {
    return mat2(cos(a),sin(a),-sin(a),cos(a));
}

float pulpHeight(vec2 p) {
    vec2 warp=vec2(noise2(p*45.),noise2(p*43.+4.))*.007;
    vec2 q=rotate(.51)*(p+warp);
    float pits=noise2(q*vec2(148.,213.));
    float hills=cloud((p+warp)*63.);
    return .49*hills+.31*pits+.20*noise2(q*vec2(326.,558.));
}

float strands(vec2 p) {
    vec2 q=p*112.;
    ivec2 cell=ivec2(floor(q));
    float fiber=0.;
    for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++){
        ivec2 id=cell+ivec2(x,y);
        vec2 v=q-vec2(id)-vec2(hashCell(id),hashCell(id+19));
        float angle=6.28*hashCell(id+53);
        vec2 local=rotate(angle)*v;
        local.y+=.16*local.x*local.x;
        float d=length(vec2(max(abs(local.x)-.46,0.),local.y));
        fiber=max(fiber,(1.-smoothstep(.018,.083,d))*(.2+.8*hashCell(id+73)));
    }
    return fiber;
}

uniform float uTime;
uniform int uCamMode;
uniform int uLightMode;
float bell(float x){return exp(-x*x);}
vec2 drift(vec2 p){return vec2(cloud(p),cloud(p+35.1))-.51;}
void main(){
    float scale=uCamMode==1?.4:1.;
    vec2 p=coord()*scale+(uCamMode==1?vec2(.008,-.092):vec2(0.));
    float px=scale/min(uResolution.x,uResolution.y);
    float t=6.28318530718*fract(uTime/3.);
    float dry=.5-.5*cos(t+.51*p.x);
    vec2 pulp=p+.003*drift(p*64.);
    float h=pulpHeight(p*1.5),f=strands(p);
    float grain=noise2(rotate(.73)*p*641.);
    float crossGrain=noise2(rotate(-.4)*pulp*vec2(172.,748.));
    float paper=.62*h+.08*f+.17*grain+.18*crossGrain;
    vec2 slope=vec2(dFdx(paper),dFdy(paper))*.00122/px;
    vec2 q=rotate(.26)*p;
    vec2 v=q+.17*drift(q*4.2);
    vec2 a=v+.062*drift(v*13.)+.018*drift(q*54.);
    float load=cloud(v*3.6+7.);
    float pool=smoothstep(.24,.75,cloud(a*6.5-3.));
    float pit=smoothstep(.37,.76,1.-paper+.25*(.5-grain));
    float wick=.013*(.5-paper)+.002*f;
    float d=a.y+.055+.117*bell((a.x-.17)/.24)-.09*bell((a.x+.29)/.16)+wick;
    float mask=mix(smoothstep(-.004,.003,d),inside(-d),.62);
    float old=q.y+.105+.153*bell((v.x-.28)/.34)+.12*(cloud(q*6.4)-.5)+wick;
    float trace=smoothstep(-.003,.002,old)*(.032+.065*pool+.095*pit+(.13+.47*pool)*exp(-abs(old-.001)*320.));
    // Fresh water drives a branching backrun into the concentrated wash.
    vec2 r=a+.116*drift(a*9.)+.036*drift(a*38.);
    float b=min(length((r-vec2(-.38,.36))*vec2(.68,1.)),
                length((r-vec2(-.155,.235))*vec2(1.18,1.))+.076);
    b=min(b,length(r-vec2(-.045,.275))+.099);
    float feed=.5+.5*cos(t-.78);
    b-=.157+.047*feed;
    float bloom=(1.-smoothstep(-.042,.009,b))*(.54+.44*pool);
    float rim=exp(-abs(b)/.008)*(.19+.54*pool);
    float depth=smoothstep(.0,.24,d);
    float wetEdge=d-(.004+.105*dry)*(.37+pool);
    float film=smoothstep(-.015,.027,wetEdge)*(1.-.82*dry);
    float band=exp(-abs(d-.003)/(.005+.024*pool));
    float bead=(.19+1.26*dry)*band+.55*exp(-abs(wetEdge)/.016)*(.18+pool);
    float body=(.045+.47*load+.26*depth+.24*pool)*(1.-.73*bloom)+rim;
    float settle=(.06+.63*pit*pit)*(.18+pool)*(.38+.76*dry);
    float blue=mask*(body*(.17+settle+.74*smoothstep(.39,.72,load))+bead*(.63+pit));
    float cyan=mask*(body*(.35+1.15*(1.-load))+.46*bead);
    vec3 density=vec3(1.72,.36,.39)*cyan+vec3(1.02,1.4,.70)*blue+vec3(.58,.37,.19)*trace;
    film*=mask;
    vec3 n=normalize(vec3(-slope*(1.-.79*film),1.));
    vec3 L=normalize(uLightMode==2?vec3(.91,.24,.12):vec3(-.63,.76,1.2));
    float light=.93+(dot(n,L)-L.z)*(uLightMode==2?.78:.51)+.12*(paper-.5);
    vec3 base=vec3(.99,.962,.901)*light;
    if(uLightMode==3){base=vec3(.99,.94,.82)*(.96+.32*(.5-paper));density*=.82;}
    vec3 c=base*(.071+.929*exp(-density));
    c+=.085*film*bell(wetEdge/.028)*(.34+grain);
    c+=film*(.028+.066*bell((q.x+.2)/.28))*vec3(.76,.9,1.);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(min(c,vec3(.993)),1.);
}
