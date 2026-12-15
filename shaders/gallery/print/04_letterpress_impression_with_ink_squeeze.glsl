#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-print-lib-04-letterpress-impression-with-ink-squeeze
// Letterpress impression with ink squeeze
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uOpen;
uniform int uCamMode,uLightMode;
out vec4 fragColor;

float hash2(vec2 cell) {
    uvec2 v = uvec2(ivec2(floor(cell)));
    uint n = (v.x * 1597334677u) ^ (v.y * 3812015801u);
    n = (n ^ (n >> 16u)) * 2246822519u;
    return float(n ^ (n >> 13u)) / 4294967296.;
}

float noise2(vec2 p) {
    vec2 cell = floor(p), f = fract(p);
    f = f*f*(3.-2.*f);
    return mix(mix(hash2(cell),hash2(cell+vec2(1,0)),f.x),
               mix(hash2(cell+vec2(0,1)),hash2(cell+1.),f.x), f.y);
}

float cloud(vec2 p) {
    return .52*noise2(p)+.27*noise2(p*2.13+5.)+.14*noise2(p*4.37-9.)+.07*noise2(p*9.17);
}

mat2 rot(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }

vec2 frame() {
    return (2.*gl_FragCoord.xy-uResolution.xy)/min(uResolution.y,uResolution.x*.9);
}

// An original drawn ampersand. A wide oblique nib follows connected cubic strokes.
// The die depresses the sheet. A thin film drains toward a raised ink meniscus
// at the perimeter while isolated fibre peaks break through the printed interior.
vec2 bezier(vec2 a,vec2 b,vec2 c,vec2 d,float t){
    vec2 e=mix(a,b,t),f=mix(b,c,t),g=mix(c,d,t);
    return mix(mix(e,f,t),mix(f,g,t),t);
}
float stroke(vec2 p,vec2 a,vec2 b,vec2 c,vec2 d,float wa,float wb){
    float best=6.,metric=.62;vec2 start=a;
    // Work in the nib frame; its round cross-section maps to a slanted ellipse on paper.
    mat2 twist=rot(-.39);
    vec2 scale=vec2(1.0,2.54);
    for(int j=1;j<=24;j++){
        float t=float(j)/24.;
        vec2 finish=bezier(a,b,c,d,t);
        vec2 v=(twist*(finish-start))*scale,q=(twist*(p-start))*scale;
        float u=clamp(dot(v,q)/max(.000001,dot(v,v)),0.,1.);
        float w=mix(wa,wb,t+(u-1.)/24.);
        // Convert ellipse-space gaps to paper units in the boundary layer.
        vec2 r=q-u*v;
        float l=length(r);
        float gap=l-w;
        float conversion=max(l,.00001)/max(length(r*scale),.00001);
        if(gap<best){best=gap;metric=conversion;}
        start=finish;
    }
    return best*mix(metric,.62,smoothstep(.03,.085,abs(best)));
}
float mark(vec2 p){
    float d=stroke(p,vec2(.69,-.411),vec2(.58,-.63),vec2(.412,-.649),vec2(.268,-.418),.034,.102);
    d=min(d,stroke(p,vec2(.268,-.418),vec2(.114,-.17),vec2(-.23,.128),vec2(-.239,.385),.102,.116));
    d=min(d,stroke(p,vec2(-.239,.385),vec2(-.254,.657),vec2(.077,.749),vec2(.160,.552),.116,.069));
    d=min(d,stroke(p,vec2(.160,.552),vec2(.259,.336),vec2(-.022,.247),vec2(-.225,.104),.069,.040));
    d=min(d,stroke(p,vec2(-.225,.104),vec2(-.548,-.096),vec2(-.558,-.426),vec2(-.319,-.546),.040,.118));
    d=min(d,stroke(p,vec2(-.319,-.546),vec2(-.089,-.670),vec2(.190,-.464),vec2(.348,-.207),.118,.041));
    d=min(d,stroke(p,vec2(.348,-.207),vec2(.525,.087),vec2(.509,.193),vec2(.678,.163),.041,.058));
    return d;
}
// Cotton stock. Each tapered fibre contributes a crown and a transverse slope.
vec3 strands(vec2 p,float a,float freq,float px){
    mat2 basis=rot(a);
    vec2 q=(basis*p)*vec2(freq,8.*freq);
    vec2 cell=floor(q);
    vec3 sum=vec3(0);
    for(int i=-1;i<=1;i++){
        vec2 id=cell+vec2(i,0);
        float seed=hash2(id);
        vec2 v=q-id-vec2(.5,.5)-.39*(vec2(seed,hash2(id+42.))-.5);
        float x=v.x/(.47+.30*seed);
        float y=v.y-.085*sin(x*3.+seed*7.)-.07*x;
        float w=.064+.081*hash2(id-71.)+min(.1,px*freq*1.6);
        float z=y/w;
        float f=max(0.,1.-x*x)*exp(-z*z*2.);
        sum+=vec3(f,(vec2(0.,1.)*basis)*z*f);
    }
    return sum;
}
float bell(float x){return exp(-x*x);}
float profile(float d){
    return -.012*(1.-smoothstep(-.006,.017,d))+.00125*bell((d-.020)/.010);
}
// ACES fit by Krzysztof Narkowicz
vec3 displayRGB(vec3 x){
    return pow(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.),vec3(.454545));
}
void main(){
    bool macro=uCamMode==1;
    vec2 uv=rot(-.19)*(frame()*vec2(.79,.93)*(macro?.39:1.))+
            (macro?vec2(-.136,.123):vec2(.116,-.008));
    float px=length(dFdx(uv));
    vec2 tilt=rot(-.19)*vec2(0.,-.535);
    vec2 p=uv;
    for(int i=0;i<4;i++){
        float d0=mark(p);
        p=mix(p,uv+tilt*profile(d0),.84);
    }
    float d=mark(p);
    vec2 gx=dFdx(p),gy=dFdy(p);
    mat2 J=mat2(gy.y,-gy.x,-gx.y,gx.x)/(gx.x*gy.y-gx.y*gy.x);
    vec2 outward=J*vec2(dFdx(d),dFdy(d));
    outward/=max(1.,length(outward));
    float formation=cloud(p*8.);
    float tooth=cloud(p*69.);
    float grain=noise2(p*354.);
    float fleck=noise2(p*728.);
    vec3 fiber=vec3(0);
    for(int i=0;i<7;i++){
        float k=float(i);
        fiber+=strands(p+13.17*k,k*1.367+.14,27.+k*6.,px);
    }
    // Longer loose ends are pressed flush inside the die footprint.
    vec3 ends=vec3(0);
    for(int i=0;i<5;i++){
        float k=float(i);
        ends+=strands(p+4.4*k,k*1.90+.7,15.+k*2.,px);
    }
    fiber+=ends;
    float rough=tooth-.5+.48*(grain-.5)+.29*(fleck-.5);
    float edge=d+.0022*(tooth-.5)+.00078*(grain-.5)+.00048*(fiber.x-.68)-.0012;
    float ink=1.-smoothstep(-px*.69,px*.69,edge);
    float compact=1.-smoothstep(-.004,.016,d);
    float bead=bell((edge+.0026)/(.0033+.002*tooth));
    float drain=bell((edge+.011)/.005);
    float depth=profile(d+.00086*(tooth-.5));
    float lift=.0011*bead*ink;
    float pulp=.0021*tooth+.00045*grain+.00015*fleck;
    float h=depth+lift+(pulp-.0015)*(1.-.73*compact);
    vec2 grad=J*vec2(dFdx(h),dFdy(h))-.225*fiber.yz*(1.-.74*compact);
    vec3 N=normalize(vec3(-grad,1));
    float phase=6.2831853*fract(uTime/3.);
    float angle=phase+.23;
    float elevation=.57+.18*cos(phase+.7);
    if(uLightMode==2)elevation=.19;
    if(uLightMode==3)angle=1.54+.5*sin(phase);
    vec2 axis=vec2(cos(angle),sin(angle));
    vec3 ray=vec3(2.9*axis-p,2.9*elevation);
    vec3 L=normalize(ray);
    vec3 V=normalize(vec3(tilt,1));
    vec3 H=normalize(L+V);
    float nl=dot(N,L);
    float incidence=.5*(nl+sqrt(nl*nl+.045));
    float horizon=max(0.,dot(outward,L.xy))*.013/max(.013,.019-d);
    float shadow=mix(1.,smoothstep(-.21,.21,L.z-horizon),1.-smoothstep(-.005,.014,d));
    float ao=1.-.42*bell((d-.001)/.012)-.09*compact;
    float falloff=clamp(11./dot(ray,ray),.34,1.78);
    float light=.184*ao+1.16*incidence*shadow*falloff;
    vec3 paper=vec3(1.,.858,.668)*(.93+.23*(formation-.5)+.17*rough+.047*fiber.x+.071*ends.x);
    float density=.78+.23*rough+.22*(formation-.5)+.36*bead-.10*drain;
    vec3 pigment=exp(-density*vec3(2.63,6.32,5.57));
    float skip=smoothstep(.24,.61,-rough+.12*(.4-fiber.x))*smoothstep(.004,.028,-edge);
    vec3 color=mix(paper,pigment,ink*(1.-.117*skip))*light;
    color+=ink*vec3(.008,.003,.0035)*ao;
    float gloss=pow(max(0.,dot(N,H)),27.);
    color+=ink*shadow*falloff*(.068+.18*bead)*gloss;
    if(uLightMode==3)color+=paper*(1.-ink)*(.26-.26*formation);
    color=displayRGB(color);
    if(uLightMode==1)color=vec3(dot(color,vec3(.2126,.7152,.0722)));
    fragColor=vec4(color,1);
}
